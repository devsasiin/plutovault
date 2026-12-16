import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../data/models/vault/vault_envelope.dart';
import '../../data/models/vault_data.dart';
import '../security/password_validator.dart';
import '../security/vault_format.dart';
import '../security/vault_manager.dart';
import 'vault_file_reader.dart';
import 'vault_recovery_service.dart';

enum VaultStorageFailure { alreadyExists, missing, conflict, invalidPassword }

class VaultStorageException implements Exception {
  const VaultStorageException(this.failure);

  final VaultStorageFailure failure;
}

/// The revision identifies the exact committed encrypted file that was opened.
/// Callers must reopen after a conflict instead of retrying with stale edits.
class VaultSnapshot {
  const VaultSnapshot._(this.data, this.revision);

  final VaultData data;
  final String revision;
}

/// Atomic primary storage for the macOS/iOS/Android app sandbox. Use one writer
/// isolate; instances in that isolate serialize, and processes take an advisory
/// lock on a stable sidecar. Reads need no lock because publication is a rename.
class VaultFileService {
  VaultFileService({
    required Future<File> Function() resolvePrimary,
    VaultManager? manager,
  }) : _resolvePrimary = resolvePrimary,
       _manager = manager ?? VaultManager();

  final Future<File> Function() _resolvePrimary;
  final VaultManager _manager;
  static final _writes = <String, Future<void>>{};

  Future<VaultInspection> inspectPrimary() => _inspect(previous: false);

  Future<VaultInspection> inspectPrevious() => _inspect(previous: true);

  Future<VaultInspection> _inspect({required bool previous}) async {
    try {
      final primary = await _resolvePrimary();
      return await VaultRecoveryService().inspect(
        previous ? _previous(primary) : primary,
      );
    } on Exception {
      return VaultInspection.unreadable;
    }
  }

  Future<VaultSnapshot?> open({required String password}) async {
    final raw = await readVaultFile(await _resolvePrimary());
    return raw == null ? null : _authenticate(raw, password);
  }

  /// No implicit fallback: a wrong password, corruption, and an unknown format
  /// must not look like an older but successfully opened primary vault.
  Future<VaultSnapshot?> openPrevious({required String password}) async {
    final raw = await readVaultFile(_previous(await _resolvePrimary()));
    return raw == null ? null : _authenticate(raw, password);
  }

  Future<VaultSnapshot> create({
    required VaultData data,
    required String password,
  }) async {
    if (!PasswordValidator.isValid(password)) {
      throw const VaultStorageException(VaultStorageFailure.invalidPassword);
    }
    return _write((primary) async {
      await _requireAbsent(primary);
      await _requireAbsent(_previous(primary));
      return _commit(primary, jsonEncode(data.toJson()), password);
    });
  }

  Future<VaultSnapshot> save({
    required VaultData data,
    required String password,
    required String expectedRevision,
  }) => _write((primary) async {
    final raw = await readVaultFile(primary);
    if (raw == null) {
      throw const VaultStorageException(VaultStorageFailure.missing);
    }
    if (_revision(raw) != expectedRevision) {
      throw const VaultStorageException(VaultStorageFailure.conflict);
    }
    await _authenticate(raw, password);
    return _commit(
      primary,
      jsonEncode(data.toJson()),
      password,
      previousRaw: raw,
    );
  });

  /// Creates an independently sealed portable copy of the exact committed
  /// revision the user unlocked. The current vault passphrase is required.
  Future<Uint8List> createBackup({
    required String expectedRevision,
    required String password,
  }) async {
    final primary = await _resolvePrimary();
    final raw = await readVaultFile(primary);
    if (raw == null) {
      throw const VaultStorageException(VaultStorageFailure.missing);
    }
    if (_revision(raw) != expectedRevision) {
      throw const VaultStorageException(VaultStorageFailure.conflict);
    }
    final payload = await _manager.openPayload(
      envelope: _parse(raw),
      password: password,
    );
    final envelope = await _manager.sealBackupPayload(
      payload: payload,
      password: password,
    );
    final encoded = jsonEncode(envelope.toJson());
    final verified = await _manager.openBackupPayload(
      envelope: _parseEnvelope(encoded),
      password: password,
    );
    if (verified != payload) {
      throw const FormatException('Backup verification failed.');
    }
    if (await readVaultFile(primary) != raw) {
      throw const VaultStorageException(VaultStorageFailure.conflict);
    }
    return utf8.encode(encoded);
  }

  /// Reads a portable backup without modifying it. Imported data is resealed
  /// as a new primary only where neither generation exists.
  Future<VaultSnapshot> importBackup({
    required File source,
    required String password,
  }) async {
    if (!PasswordValidator.isValid(password)) {
      throw const VaultStorageException(VaultStorageFailure.invalidPassword);
    }
    return _write((primary) async {
      await _requireAbsent(primary);
      await _requireAbsent(_previous(primary));
      final raw = await readVaultFile(source);
      if (raw == null) {
        throw const FileSystemException('Backup file is unavailable.');
      }
      final payload = await _manager.openBackupPayload(
        envelope: _parseEnvelope(raw),
        password: password,
      );
      return _commit(primary, payload, password);
    });
  }

  /// Explicitly restores a verified previous generation, only into a missing
  /// primary path. Leave an unreadable primary in place until it is preserved
  /// and moved aside by the operator; this operation never replaces it.
  Future<VaultSnapshot> restorePrevious({required String password}) =>
      _write((primary) async {
        await _requireAbsent(primary);
        final raw = await readVaultFile(_previous(primary));
        if (raw == null) {
          throw const VaultStorageException(VaultStorageFailure.missing);
        }
        final snapshot = await _authenticate(raw, password);
        await _publish(
          primary,
          raw,
          verifyNew: (staged) async {
            if (await readVaultFile(staged) != raw) {
              throw const FileSystemException('Staged recovery did not match.');
            }
            await _requireAbsent(primary);
          },
        );
        return snapshot;
      });

  Future<VaultSnapshot> _commit(
    File primary,
    String payload,
    String password, {
    String? previousRaw,
  }) async {
    final envelope = await _manager.sealPrimaryPayload(
      payload: payload,
      password: password,
    );
    final raw = jsonEncode(envelope.toJson());
    late VaultSnapshot verified;
    await _publish(
      primary,
      raw,
      previousRaw: previousRaw,
      verifyNew: (staged) async {
        final reread = await readVaultFile(staged);
        if (reread == null || reread != raw) {
          throw const FileSystemException('Staged vault did not match.');
        }
        final parsed = _parse(reread);
        final reopened = await _manager.openPayload(
          envelope: parsed,
          password: password,
        );
        if (reopened != payload) {
          throw const FormatException('Staged vault payload did not match.');
        }
        verified = VaultSnapshot._(
          VaultData.fromJson(jsonDecode(reopened) as Map<String, dynamic>),
          _revision(reread),
        );
        if (previousRaw == null) {
          await _requireAbsent(_previous(primary));
          await _requireAbsent(primary);
        } else if (await readVaultFile(primary) != previousRaw) {
          throw const VaultStorageException(VaultStorageFailure.conflict);
        }
      },
    );
    return verified;
  }

  Future<void> _publish(
    File primary,
    String raw, {
    required Future<void> Function(File) verifyNew,
    String? previousRaw,
  }) async {
    final staging = await primary.parent.createTemp('.pluto-stage-');
    final next = File('${staging.path}${Platform.pathSeparator}next');
    final previous = File('${staging.path}${Platform.pathSeparator}previous');
    try {
      await next.writeAsString(raw, flush: true);
      await verifyNew(next);
      if (previousRaw != null) {
        final previousTarget = _previous(primary);
        final type = await FileSystemEntity.type(
          previousTarget.path,
          followLinks: false,
        );
        if (type != FileSystemEntityType.notFound &&
            type != FileSystemEntityType.file) {
          throw const FileSystemException('Invalid previous vault path.');
        }
        await previous.writeAsString(previousRaw, flush: true);
        if (await readVaultFile(previous) != previousRaw) {
          throw const FileSystemException(
            'Staged previous vault did not match.',
          );
        }
        await previous.rename(previousTarget.path);
      }
      // Never unlink the primary first. Staging is on the same filesystem.
      await next.rename(primary.path);
    } finally {
      // A killed process may leave encrypted staging files. They are never
      // considered committed or eligible for automatic recovery.
      try {
        await staging.delete(recursive: true);
      } on FileSystemException {
        // Cleanup failure does not invalidate a completed atomic rename.
      }
    }
  }

  Future<VaultSnapshot> _authenticate(String raw, String password) async {
    final data = await _manager.openVault(
      envelope: _parse(raw),
      password: password,
    );
    return VaultSnapshot._(data, _revision(raw));
  }

  static String _revision(String raw) =>
      sha256.convert(utf8.encode(raw)).toString();

  static File _previous(File primary) => File('${primary.path}.previous');

  static VaultEnvelope _parse(String raw) {
    final envelope = _parseEnvelope(raw);
    if (envelope.formatVersion != VaultFormat.version ||
        envelope.purpose != VaultFormat.primary) {
      throw const UnsupportedVaultFormat();
    }
    return envelope;
  }

  static VaultEnvelope _parseEnvelope(String raw) {
    try {
      return VaultFormat.parse(jsonDecode(raw));
    } on FormatException {
      throw const FormatException('Malformed vault envelope.');
    }
  }

  static Future<void> _requireAbsent(File file) async {
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw const VaultStorageException(VaultStorageFailure.alreadyExists);
    }
    // Stat may report notFound for I/O errors: confirm this with a read-only
    // open, which distinguishes PathNotFound from other errors.
    try {
      final handle = await file.open();
      await handle.close();
    } on PathNotFoundException {
      return;
    }
    throw const VaultStorageException(VaultStorageFailure.alreadyExists);
  }

  Future<T> _write<T>(Future<T> Function(File) action) async {
    final file = await _resolvePrimary();
    final parent = await file.parent.resolveSymbolicLinks();
    final primary = File(
      '$parent${Platform.pathSeparator}${file.uri.pathSegments.last}',
    );
    final path = primary.path;
    final entry = (_writes[path] ?? Future<void>.value()).then((_) async {
      final lockFile = File('$path.lock');
      final type = await FileSystemEntity.type(
        lockFile.path,
        followLinks: false,
      );
      if (type != FileSystemEntityType.file &&
          type != FileSystemEntityType.notFound) {
        throw const FileSystemException('Invalid vault lock file.');
      }
      final handle = await lockFile.open(mode: FileMode.append);
      try {
        await handle.lock(FileLock.exclusive);
        return await action(primary);
      } finally {
        await handle.close();
      }
    });
    final tail = entry.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _writes[path] = tail;
    try {
      return await entry;
    } finally {
      if (identical(_writes[path], tail)) _writes.remove(path);
    }
  }
}
