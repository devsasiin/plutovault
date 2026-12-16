import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

import '../encryption/encryption_service.dart';
import '../security/password_validator.dart';
import '../security/vault_format.dart';
import '../security/vault_manager.dart';
import 'vault_file_reader.dart';

/// A format check, not proof of integrity or a successful password unlock.
enum VaultInspection {
  missing,
  unreadable,
  malformed,
  unsupported,
  tooLarge,
  legacyPlaintext,
  legacyBase64,
  legacyCbc,
  primaryEnvelope,
  backupEnvelope,
  encryptedEnvelope;

  bool get isRecoverable => switch (this) {
    legacyPlaintext || legacyBase64 || legacyCbc => true,
    _ => false,
  };
}

enum VaultRecoveryFailure {
  invalidPassword,
  sourceNotRecoverable,
  verificationFailed,
  outputTooLarge,
  outputUnavailable,
}

class VaultRecoveryException implements Exception {
  const VaultRecoveryException(this.failure, {this.inspection});

  final VaultRecoveryFailure failure;
  final VaultInspection? inspection;
}

/// Reads a legacy vault and writes a verified, separate encrypted export on
/// explicit request. It never installs an export over a primary vault.
class VaultRecoveryService {
  VaultRecoveryService({VaultManager? manager}) : _manager = manager;

  static const int maxInputBytes = VaultFormat.maxFileBytes;
  static const String recoveredFileName = 'Recovered.pluto';
  final VaultManager? _manager;

  Future<VaultInspection> inspect(File source) async {
    final result = await _read(source);
    return result.inspection;
  }

  Future<File> recover({
    required File source,
    required Directory outputDirectory,
    required String password,
  }) async {
    if (!PasswordValidator.isValid(password)) {
      throw const VaultRecoveryException(VaultRecoveryFailure.invalidPassword);
    }
    final result = await _read(source);
    final payload = result.payload;
    if (payload == null) {
      throw VaultRecoveryException(
        VaultRecoveryFailure.sourceNotRecoverable,
        inspection: result.inspection,
      );
    }

    if (utf8.encode(payload).length > VaultFormat.maxPayloadBytes) {
      throw const VaultRecoveryException(VaultRecoveryFailure.outputTooLarge);
    }
    final manager = _manager ?? VaultManager();
    final envelope = await manager.sealPayload(
      payload: payload,
      password: password,
    );
    final encoded = jsonEncode(envelope.toJson());
    // Envelope JSON contains only ASCII; its string length is its byte length.
    if (encoded.length > maxInputBytes) {
      throw const VaultRecoveryException(VaultRecoveryFailure.outputTooLarge);
    }
    Directory? exportDirectory;
    File? staged;
    var committed = false;
    try {
      // A fresh directory avoids collisions even with concurrent recovery and
      // never reuses a user-supplied path as a file destination.
      exportDirectory = await outputDirectory.createTemp('pluto-recovery-');
      final path = '${exportDirectory.path}${Platform.pathSeparator}';
      staged = File('$path$recoveredFileName.partial');
      await staged.writeAsString(encoded, flush: true);
      try {
        final saved = await readVaultFile(staged);
        if (saved == null || saved != encoded) {
          throw const VaultRecoveryException(
            VaultRecoveryFailure.verificationFailed,
          );
        }
        final parsed = VaultFormat.parse(jsonDecode(saved));
        final reopened = await manager.openPayload(
          envelope: parsed,
          password: password,
        );
        if (reopened != payload) {
          throw const VaultRecoveryException(
            VaultRecoveryFailure.verificationFailed,
          );
        }
      } on SecretBoxAuthenticationError {
        throw const VaultRecoveryException(
          VaultRecoveryFailure.verificationFailed,
        );
      } on FormatException {
        throw const VaultRecoveryException(
          VaultRecoveryFailure.verificationFailed,
        );
      }
      final export = await staged.rename('$path$recoveredFileName');
      committed = true;
      return export;
    } on FileSystemException {
      throw const VaultRecoveryException(
        VaultRecoveryFailure.outputUnavailable,
      );
    } finally {
      if (!committed && exportDirectory != null) {
        // Best-effort cleanup of only the export we created. Any staged bytes
        // left after an interruption are encrypted, not a completed vault.
        try {
          if (staged != null && await staged.exists()) await staged.delete();
          await exportDirectory.delete();
        } on FileSystemException {
          // Preserve the original failure if cleanup itself fails.
        }
      }
    }
  }

  Future<_ReadResult> _read(File source) async {
    try {
      final text = await readVaultFile(source);
      if (text == null) {
        return (inspection: VaultInspection.missing, payload: null);
      }
      return _inspectText(text);
    } on VaultFileTooLarge {
      return (inspection: VaultInspection.tooLarge, payload: null);
    } on FormatException {
      return (inspection: VaultInspection.malformed, payload: null);
    } on FileSystemException {
      return (inspection: VaultInspection.unreadable, payload: null);
    }
  }

  _ReadResult _inspectText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return (inspection: VaultInspection.malformed, payload: null);
    }
    if (_looksLikeJson(trimmed)) {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic> &&
          (decoded.containsKey('formatVersion') ||
              decoded.containsKey('kdf') ||
              decoded.containsKey('encryption'))) {
        return (inspection: _inspectEnvelope(decoded), payload: null);
      }
      return _inspectLegacyJson(decoded, text, VaultInspection.legacyPlaintext);
    }

    final List<int> decoded;
    try {
      decoded = base64Decode(trimmed);
    } on FormatException {
      return (inspection: VaultInspection.unsupported, payload: null);
    }
    String? decodedText;
    try {
      decodedText = utf8.decode(decoded);
    } on FormatException {
      // CBC ciphertext need not decode as UTF-8.
    }
    if (decodedText != null && _looksLikeJson(decodedText.trimLeft())) {
      return _inspectLegacyJson(
        jsonDecode(decodedText),
        decodedText,
        VaultInspection.legacyBase64,
      );
    }
    if (decoded.isEmpty || decoded.length % 16 != 0) {
      return (inspection: VaultInspection.malformed, payload: null);
    }
    try {
      final payload = LegacyCbcDecoder().decrypt(trimmed);
      return _inspectLegacyJson(
        jsonDecode(payload),
        payload,
        VaultInspection.legacyCbc,
      );
    } on ArgumentError {
      return (inspection: VaultInspection.unreadable, payload: null);
    } on FormatException {
      return (inspection: VaultInspection.unreadable, payload: null);
    }
  }

  bool _looksLikeJson(String text) =>
      text.startsWith('{') || text.startsWith('[');

  _ReadResult _inspectLegacyJson(
    Object? json,
    String payload,
    VaultInspection format,
  ) {
    if (json is! Map<String, dynamic> ||
        (!json.containsKey('portfolios') && !json.containsKey('sips'))) {
      return (inspection: VaultInspection.unsupported, payload: null);
    }
    if (json['portfolios'] is! List || json['sips'] is! List) {
      return (inspection: VaultInspection.malformed, payload: null);
    }
    final version = json['version'];
    if (json.containsKey('version') || format == VaultInspection.legacyCbc) {
      if (version is! int) {
        return (inspection: VaultInspection.malformed, payload: null);
      }
      if (version != 1) {
        return (inspection: VaultInspection.unsupported, payload: null);
      }
    }
    return (inspection: format, payload: payload);
  }

  VaultInspection _inspectEnvelope(Map<String, dynamic> json) {
    try {
      final envelope = VaultFormat.parse(json);
      return switch (envelope.purpose) {
        VaultFormat.primary => VaultInspection.primaryEnvelope,
        VaultFormat.backup => VaultInspection.backupEnvelope,
        _ => VaultInspection.encryptedEnvelope,
      };
    } on UnsupportedVaultFormat {
      return VaultInspection.unsupported;
    } on FormatException {
      return VaultInspection.malformed;
    }
  }
}

typedef _ReadResult = ({VaultInspection inspection, String? payload});
