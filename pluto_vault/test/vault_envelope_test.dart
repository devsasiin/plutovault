import 'package:flutter_test/flutter_test.dart';

import 'package:pluto_vault/core/encryption/aes_gcm_service.dart';
import 'package:pluto_vault/core/security/argon2_key_service.dart';
import 'package:pluto_vault/data/models/vault/vault_envelope.dart';

void main() {
  final keyService = Argon2KeyService();
  final encryptionService = AesGcmService();

  test(
    'VaultEnvelope converts to JSON and back',
    () async {
      final salt =
          await keyService.generateSalt();

      final key =
          await keyService.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      final encrypted =
          await encryptionService.encrypt(
        plainText:
            '{"version":1,"portfolios":[],"sips":[]}',
        keyBytes: key,
      );

      final envelope = VaultEnvelope(
        formatVersion: 1,
        kdfAlgorithm: 'Argon2id',
        kdfMemory: 64 * 1000,
        kdfIterations: 3,
        kdfParallelism: 2,
        salt: keyService.encodeSalt(salt),
        encryptionAlgorithm: 'AES-256-GCM',
        nonce: encrypted.nonce,
        authenticationTag: encrypted.mac,
        cipherText: encrypted.cipherText,
      );

      final json = envelope.toJson();

      final restored =
          VaultEnvelope.fromJson(json);

      expect(
        restored.formatVersion,
        equals(1),
      );

      expect(
        restored.kdfAlgorithm,
        equals('Argon2id'),
      );

      expect(
        restored.encryptionAlgorithm,
        equals('AES-256-GCM'),
      );

      expect(
        restored.salt,
        equals(envelope.salt),
      );

      expect(
        restored.nonce,
        equals(envelope.nonce),
      );

      expect(
        restored.authenticationTag,
        equals(
          envelope.authenticationTag,
        ),
      );

      expect(
        restored.cipherText,
        equals(envelope.cipherText),
      );
    },
  );

  test(
    'VaultEnvelope JSON contains required sections',
    () {
      const envelope = VaultEnvelope(
        formatVersion: 1,
        kdfAlgorithm: 'Argon2id',
        kdfMemory: 64 * 1000,
        kdfIterations: 3,
        kdfParallelism: 2,
        salt: 'test-salt',
        encryptionAlgorithm: 'AES-256-GCM',
        nonce: 'test-nonce',
        authenticationTag: 'test-tag',
        cipherText: 'test-data',
      );

      final json = envelope.toJson();

      expect(
        json['formatVersion'],
        equals(1),
      );

      expect(
        json['kdf'],
        isA<Map<String, dynamic>>(),
      );

      expect(
        json['encryption'],
        isA<Map<String, dynamic>>(),
      );
    },
  );
}