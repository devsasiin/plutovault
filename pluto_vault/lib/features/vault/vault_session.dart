import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import '../../core/security/password_validator.dart';
import '../../core/security/vault_format.dart';
import '../../core/storage/vault_file_reader.dart';
import '../../core/storage/vault_file_service.dart';
import '../../core/storage/vault_recovery_service.dart';
import '../../data/models/vault_data.dart';

enum VaultAccessMode { create, unlock, restore, blocked }

/// Owns the unlocked snapshot, never persists a passphrase, and discards a
/// result that completes after the app leaves the foreground.
class VaultSession extends ChangeNotifier {
  VaultSession(this._store, {this.inactivity = const Duration(minutes: 5)});

  final VaultFileService _store;
  final Duration inactivity;
  VaultAccessMode? _mode;
  VaultSnapshot? _snapshot;
  VaultInspection? _blockedReason;
  bool _blockedPrevious = false;
  String? _error;
  bool _busy = false;
  bool _foreground = false;
  bool _disposed = false;
  int _epoch = 0;
  Timer? _idle;

  VaultAccessMode? get mode => _mode;
  VaultSnapshot? get snapshot => _snapshot;
  VaultInspection? get blockedReason => _blockedReason;
  bool get blockedPrevious => _blockedPrevious;
  String? get error => _error;
  bool get busy => _busy;
  bool get foreground => _foreground;

  void setForeground(bool foreground) {
    if (_disposed || _foreground == foreground) return;
    _foreground = foreground;
    if (!foreground) {
      _mode = null;
      lock();
    } else if (!_busy) {
      unawaited(check());
    } else {
      notifyListeners();
    }
  }

  Future<void> check() async {
    if (_disposed || !_foreground || _busy || _snapshot != null) return;
    final epoch = _epoch;
    _busy = true;
    _mode = null;
    _error = null;
    _blockedReason = null;
    _blockedPrevious = false;
    notifyListeners();
    try {
      final primary = await _store.inspectPrimary();
      if (!_isCurrent(epoch)) return;
      switch (primary) {
        case VaultInspection.missing:
          final previous = await _store.inspectPrevious();
          if (!_isCurrent(epoch)) return;
          switch (previous) {
            case VaultInspection.missing:
              _mode = VaultAccessMode.create;
            case VaultInspection.primaryEnvelope:
              _mode = VaultAccessMode.restore;
            default:
              _block(previous, previous: true);
          }
        case VaultInspection.primaryEnvelope:
          _mode = VaultAccessMode.unlock;
        default:
          _block(primary);
      }
    } on Exception {
      if (_isCurrent(epoch)) _block(VaultInspection.unreadable);
    } finally {
      _finish();
    }
  }

  Future<void> submit(String password, {String? confirmation}) =>
      _submit(password, confirmation: confirmation);

  Future<void> importBackup(File source, String password) =>
      _submit(password, backup: source);

  Future<void> _submit(
    String password, {
    String? confirmation,
    File? backup,
  }) async {
    final mode = _mode;
    final importing = backup != null;
    if (_disposed ||
        !_foreground ||
        _busy ||
        _snapshot != null ||
        mode == null ||
        mode == VaultAccessMode.blocked ||
        (importing && mode != VaultAccessMode.create)) {
      return;
    }
    if (mode == VaultAccessMode.create &&
        !PasswordValidator.isValid(password)) {
      _fail(
        importing
            ? 'Enter the backup passphrase (15–128 characters).'
            : 'Use a passphrase of 15–128 characters, not all spaces.',
      );
      return;
    }
    if (!importing &&
        mode == VaultAccessMode.create &&
        confirmation != password) {
      _fail('The passphrases do not match.');
      return;
    }
    if (password.isEmpty ||
        password.runes.length > PasswordValidator.maximumLength) {
      _fail('Enter your vault passphrase.');
      return;
    }

    final epoch = _epoch;
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      final result = backup != null
          ? await _store.importBackup(source: backup, password: password)
          : switch (mode) {
              VaultAccessMode.create => await _store.create(
                data: const VaultData(portfolios: [], sips: []),
                password: password,
              ),
              VaultAccessMode.unlock => await _store.open(password: password),
              VaultAccessMode.restore => await _store.restorePrevious(
                password: password,
              ),
              VaultAccessMode.blocked => null,
            };
      if (!_isCurrent(epoch)) return;
      if (result == null) {
        _changed();
        return;
      }
      _snapshot = result;
      _mode = VaultAccessMode.unlock;
      activity();
    } on SecretBoxAuthenticationError {
      if (_isCurrent(epoch)) {
        _error = importing
            ? 'Incorrect passphrase or the backup could not be authenticated.'
            : 'Incorrect passphrase or the vault could not be authenticated.';
      }
    } on VaultStorageException {
      if (_isCurrent(epoch)) _changed();
    } on UnsupportedVaultFormat {
      if (_isCurrent(epoch)) {
        _fileFailure(
          mode,
          importing,
          VaultInspection.unsupported,
          'Select a portable Pluto Vault backup, not a local vault or legacy recovery export.',
        );
      }
    } on FormatException {
      if (_isCurrent(epoch)) {
        _fileFailure(
          mode,
          importing,
          VaultInspection.malformed,
          'The backup is malformed or its data format is not supported.',
        );
      }
    } on VaultFileTooLarge {
      if (_isCurrent(epoch)) {
        _fileFailure(
          mode,
          importing,
          VaultInspection.tooLarge,
          'The backup exceeds the size limit.',
        );
      }
    } on Exception {
      if (_isCurrent(epoch)) {
        _error = importing
            ? 'The backup could not be imported. Check the file and try again.'
            : 'The vault operation could not finish. Check the file and try again.';
      }
    } finally {
      _finish();
    }
  }

  void _fileFailure(
    VaultAccessMode mode,
    bool importing,
    VaultInspection reason,
    String message,
  ) {
    if (importing) {
      _error = message;
    } else {
      _block(reason, previous: mode == VaultAccessMode.restore);
    }
  }

  /// Returns only encrypted bytes, and only if the same session is still open.
  Future<Uint8List?> prepareBackup(String password) async {
    final revision = _snapshot?.revision;
    if (_disposed || !_foreground || _busy || revision == null) return null;
    if (password.isEmpty ||
        password.runes.length > PasswordValidator.maximumLength) {
      _fail('Enter your vault passphrase.');
      return null;
    }
    final epoch = _epoch;
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      final encrypted = await _store.createBackup(
        expectedRevision: revision,
        password: password,
      );
      return _isCurrent(epoch) ? encrypted : null;
    } on SecretBoxAuthenticationError {
      if (_isCurrent(epoch)) {
        _error =
            'Incorrect passphrase or the vault could not be authenticated.';
      }
    } on VaultStorageException {
      if (_isCurrent(epoch)) {
        _error =
            'The saved vault changed. Lock and reopen it before exporting.';
      }
    } on Exception {
      if (_isCurrent(epoch)) _error = 'The backup could not be prepared.';
    } finally {
      _finish();
    }
    return null;
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    notifyListeners();
  }

  void activity() {
    if (_snapshot == null || !_foreground) return;
    _idle?.cancel();
    _idle = Timer(inactivity, lock);
  }

  void lock() {
    _epoch++;
    if (_busy && _snapshot == null) _mode = null;
    _idle?.cancel();
    _idle = null;
    _snapshot = null;
    _error = null;
    if (!_disposed) notifyListeners();
  }

  bool _isCurrent(int epoch) => !_disposed && _foreground && _epoch == epoch;

  void _finish() {
    _busy = false;
    if (_disposed) return;
    if (_foreground && _mode == null) {
      unawaited(check());
    } else {
      notifyListeners();
    }
  }

  void _block(VaultInspection reason, {bool previous = false}) {
    _mode = VaultAccessMode.blocked;
    _blockedReason = reason;
    _blockedPrevious = previous;
  }

  void _changed() {
    _block(VaultInspection.unreadable);
    _error = 'The vault location changed. Check it again before continuing.';
  }

  void _fail(String message) {
    _error = message;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _idle?.cancel();
    _snapshot = null;
    super.dispose();
  }
}
