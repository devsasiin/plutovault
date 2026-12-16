import 'package:flutter_test/flutter_test.dart';

import 'package:pluto_vault/core/encryption/aes_gcm_service.dart';
import 'package:pluto_vault/core/security/argon2_key_service.dart';

void main() {
  final keyService = Argon2KeyService();
  final encryptionService = AesGcmService();

  group('AesGcmService', () {
    test('encrypts and decrypts successfully', () async {
      final salt = await keyService.generateSalt();

      final key = await keyService.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      const originalText =
          '{"version":1,"portfolios":[],"sips":[]}';

      final result = await encryptionService.encrypt(
        plainText: originalText,
        keyBytes: key,
      );

      final decrypted =
          await encryptionService.decrypt(
        cipherText: result.cipherText,
        nonce: result.nonce,
        mac: result.mac,
        keyBytes: key,
      );

      expect(decrypted, equals(originalText));
    });

    test('generates a nonce and authentication tag', () async {
      final salt = await keyService.generateSalt();

      final key = await keyService.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      final result = await encryptionService.encrypt(
        plainText: 'Pluto Vault',
        keyBytes: key,
      );

      expect(result.nonce, isNotEmpty);
      expect(result.mac, isNotEmpty);
      expect(result.cipherText, isNotEmpty);
    });

    test('same plaintext produces different encryption', () async {
      final salt = await keyService.generateSalt();

      final key = await keyService.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      final result1 = await encryptionService.encrypt(
        plainText: 'Pluto Vault',
        keyBytes: key,
      );

      final result2 = await encryptionService.encrypt(
        plainText: 'Pluto Vault',
        keyBytes: key,
      );

      expect(
        result1.cipherText,
        isNot(equals(result2.cipherText)),
      );

      expect(
        result1.nonce,
        isNot(equals(result2.nonce)),
      );
    });

    test('wrong key cannot decrypt', () async {
      final salt = await keyService.generateSalt();

      final correctKey = await keyService.deriveKey(
        password: 'CorrectPassword123',
        salt: salt,
      );

      final wrongKey = await keyService.deriveKey(
        password: 'WrongPassword456',
        salt: salt,
      );

      final result = await encryptionService.encrypt(
        plainText: 'Private Pluto Data',
        keyBytes: correctKey,
      );

      expect(
        () => encryptionService.decrypt(
          cipherText: result.cipherText,
          nonce: result.nonce,
          mac: result.mac,
          keyBytes: wrongKey,
        ),
        throwsA(anything),
      );
    });

    test('modified ciphertext cannot be decrypted', () async {
      final salt = await keyService.generateSalt();

      final key = await keyService.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      final result = await encryptionService.encrypt(
        plainText: 'Private Pluto Data',
        keyBytes: key,
      );

      final modifiedCipherText =
          '${result.cipherText.substring(
            0,
            result.cipherText.length - 2,
          )}AA';

      expect(
        () => encryptionService.decrypt(
          cipherText: modifiedCipherText,
          nonce: result.nonce,
          mac: result.mac,
          keyBytes: key,
        ),
        throwsA(anything),
      );
    });

    test('modified authentication tag cannot be accepted',
        () async {
      final salt = await keyService.generateSalt();

      final key = await keyService.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      final result = await encryptionService.encrypt(
        plainText: 'Private Pluto Data',
        keyBytes: key,
      );

      final modifiedMac =
          '${result.mac.substring(
                0,
                result.mac.length - 2,
              )}AA';

      expect(
        () => encryptionService.decrypt(
          cipherText: result.cipherText,
          nonce: result.nonce,
          mac: modifiedMac,
          keyBytes: key,
        ),
        throwsA(anything),
      );
    });
  });
}