import 'dart:convert';

import '../../data/models/vault/vault_envelope.dart';
import 'argon2_key_service.dart';

class UnsupportedVaultFormat implements Exception {
  const UnsupportedVaultFormat();
}

/// Disk-format policy shared by inspection, encryption and persistence.
abstract final class VaultFormat {
  static const int legacyVersion = 1;
  static const int version = 2;
  static const primary = 'primary';
  static const recovery = 'recovery';
  static const backup = 'backup';
  static const kdf = 'Argon2id';
  static const cipher = 'AES-256-GCM';
  static const maxFileBytes = 16 * 1024 * 1024;
  // Leave room for Base64 expansion plus the JSON envelope.
  static const maxPayloadBytes = (maxFileBytes - 1024) ~/ 4 * 3;

  static VaultEnvelope parse(Object? json) {
    if (json is! Map<String, dynamic> || json['formatVersion'] is! int) {
      throw const FormatException('Invalid vault envelope structure.');
    }
    final version = json['formatVersion'];
    if (version != VaultFormat.version && version != legacyVersion) {
      throw const UnsupportedVaultFormat();
    }
    final envelope = VaultEnvelope.fromJson(json);
    validate(envelope);
    return envelope;
  }

  /// Fail before deriving a key. Each supported format pins its KDF profile.
  static void validate(VaultEnvelope envelope) {
    if (!(envelope.formatVersion == version &&
                (envelope.purpose == primary ||
                    envelope.purpose == recovery ||
                    envelope.purpose == backup) ||
            envelope.formatVersion == legacyVersion &&
                envelope.purpose == null) ||
        envelope.kdfAlgorithm != kdf ||
        envelope.encryptionAlgorithm != cipher ||
        envelope.kdfMemory != Argon2KeyService.memory ||
        envelope.kdfIterations != Argon2KeyService.iterations ||
        envelope.kdfParallelism != Argon2KeyService.parallelism) {
      throw const UnsupportedVaultFormat();
    }
    _validateBase64(envelope.salt, length: Argon2KeyService.saltLength);
    _validateBase64(envelope.nonce, length: 12);
    _validateBase64(envelope.authenticationTag, length: 16);
    _validateBase64(
      envelope.cipherText,
      maxLength: envelope.formatVersion == legacyVersion
          ? maxFileBytes ~/ 4 * 3
          : maxPayloadBytes,
    );
  }

  static void _validateBase64(
    String value, {
    int? length,
    int maxLength = maxPayloadBytes,
  }) {
    final limit = ((length ?? maxLength) + 2) ~/ 3 * 4;
    if (value.isEmpty ||
        value.length > limit ||
        (length != null && value.length != limit)) {
      throw const FormatException('Invalid vault binary field length.');
    }
    try {
      final bytes = base64Decode(value);
      if ((length == null
              ? bytes.length > maxLength
              : bytes.length != length) ||
          base64Encode(bytes) != value) {
        throw const FormatException('Invalid vault binary field.');
      }
    } on FormatException {
      // The Base64 decoder's exception can include the input itself.
      throw const FormatException('Invalid vault binary field.');
    }
  }

  /// Fixed-order typed fields, domain separated from all legacy ciphertexts.
  /// GCM binds the nonce and authentication tag as part of its operation.
  static List<int> header({required String purpose, required String salt}) =>
      utf8.encode(
        jsonEncode([
          'PlutoVault',
          version,
          purpose,
          kdf,
          Argon2KeyService.memory,
          Argon2KeyService.iterations,
          Argon2KeyService.parallelism,
          salt,
          cipher,
        ]),
      );
}
