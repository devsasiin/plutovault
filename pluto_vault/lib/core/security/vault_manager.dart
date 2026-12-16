import 'dart:convert';

import '../../data/models/vault/vault_envelope.dart';
import '../../data/models/vault_data.dart';
import '../encryption/aes_gcm_service.dart';
import 'argon2_key_service.dart';
import 'vault_format.dart';

class VaultManager {
  final Argon2KeyService _keyService;
  final AesGcmService _encryptionService;

  VaultManager({Argon2KeyService? keyService, AesGcmService? encryptionService})
    : _keyService = keyService ?? Argon2KeyService(),
      _encryptionService = encryptionService ?? AesGcmService();

  Future<VaultEnvelope> createVault({
    required VaultData vaultData,
    required String password,
  }) => sealPrimaryPayload(
    payload: jsonEncode(vaultData.toJson()),
    password: password,
  );

  Future<VaultEnvelope> sealPrimaryPayload({
    required String payload,
    required String password,
  }) {
    _decodePrimary(payload);
    return _seal(
      payload: payload,
      purpose: VaultFormat.primary,
      password: password,
    );
  }

  Future<VaultEnvelope> sealBackupPayload({
    required String payload,
    required String password,
  }) {
    _decodePrimary(payload);
    return _seal(
      payload: payload,
      purpose: VaultFormat.backup,
      password: password,
    );
  }

  Future<String> openBackupPayload({
    required VaultEnvelope envelope,
    required String password,
  }) async {
    if (envelope.formatVersion != VaultFormat.version ||
        envelope.purpose != VaultFormat.backup) {
      throw const UnsupportedVaultFormat();
    }
    final payload = await openPayload(envelope: envelope, password: password);
    _decodePrimary(payload);
    return payload;
  }

  /// Encrypts legacy recovery JSON without reserializing or dropping fields.
  Future<VaultEnvelope> sealPayload({
    required String payload,
    required String password,
  }) => _seal(
    payload: payload,
    purpose: VaultFormat.recovery,
    password: password,
  );

  Future<VaultEnvelope> _seal({
    required String payload,
    required String purpose,
    required String password,
  }) async {
    if (utf8.encode(payload).length > VaultFormat.maxPayloadBytes) {
      throw const FormatException('Vault payload exceeds the size limit.');
    }
    final salt = await _keyService.generateSalt();
    final encodedSalt = _keyService.encodeSalt(salt);
    final key = await _keyService.deriveKey(password: password, salt: salt);
    try {
      final encrypted = await _encryptionService.encrypt(
        plainText: payload,
        keyBytes: key,
        aad: VaultFormat.header(purpose: purpose, salt: encodedSalt),
      );
      return VaultEnvelope(
        formatVersion: VaultFormat.version,
        purpose: purpose,
        kdfAlgorithm: VaultFormat.kdf,
        kdfMemory: Argon2KeyService.memory,
        kdfIterations: Argon2KeyService.iterations,
        kdfParallelism: Argon2KeyService.parallelism,
        salt: encodedSalt,
        encryptionAlgorithm: VaultFormat.cipher,
        nonce: encrypted.nonce,
        authenticationTag: encrypted.mac,
        cipherText: encrypted.cipherText,
      );
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  Future<VaultData> openVault({
    required VaultEnvelope envelope,
    required String password,
  }) async {
    if (envelope.formatVersion != VaultFormat.version ||
        envelope.purpose != VaultFormat.primary) {
      throw const UnsupportedVaultFormat();
    }
    final payload = await openPayload(envelope: envelope, password: password);
    return _decodePrimary(payload);
  }

  /// Explicit recovery readers can also open v1 ciphertext (no header AAD).
  Future<String> openPayload({
    required VaultEnvelope envelope,
    required String password,
  }) async {
    VaultFormat.validate(envelope);
    final salt = _keyService.decodeSalt(envelope.salt);
    final purpose = envelope.purpose;
    final key = await _keyService.deriveKey(password: password, salt: salt);
    try {
      return await _encryptionService.decrypt(
        cipherText: envelope.cipherText,
        nonce: envelope.nonce,
        mac: envelope.authenticationTag,
        keyBytes: key,
        aad: purpose == null
            ? const []
            : VaultFormat.header(purpose: purpose, salt: envelope.salt),
      );
    } on FormatException {
      throw const FormatException('Vault payload is not valid UTF-8.');
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  static VaultData _decodePrimary(String payload) {
    if (payload.length > VaultFormat.maxPayloadBytes) {
      throw const FormatException('Vault payload exceeds the size limit.');
    }
    try {
      final json = jsonDecode(payload);
      if (json is Map<String, dynamic>) return VaultData.fromJson(json);
    } on FormatException {
      // Never expose source JSON via a parsing exception.
    }
    throw const FormatException(
      'Unsupported or malformed primary vault payload.',
    );
  }
}
