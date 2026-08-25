
import 'package:encrypt/encrypt.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pluto_vault/core/encryption/vault_encryption_service.dart';
import 'package:pluto_vault/core/security/key_derivation_service.dart';

void main() {
  final keyService = KeyDerivationService();
  final encryptionService = VaultEncryptionService();

  group('VaultEncryptionService', () {
    test('encrypts and decrypts successfully', () {
      final salt = keyService.generateSalt();

      final key = keyService.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      const originalText =
          '{"version":1,"portfolios":[],"sips":[]}';

      final result = encryptionService.encrypt(
        plainText: originalText,
        keyBytes: key,
      );

      final decrypted = encryptionService.decrypt(
        encryptedData: result.encryptedData,
        iv: result.iv,
        keyBytes: key,
      );

      expect(decrypted, equals(originalText));
    });

    test('encryption generates a 16-byte IV', () {
      final salt = keyService.generateSalt();

      final key = keyService.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      final result = encryptionService.encrypt(
        plainText: 'Hello Pluto Vault',
        keyBytes: key,
      );

      final iv = IV.fromBase64(result.iv);

      expect(iv.bytes.length, 16);
    });

    test('same plaintext produces different ciphertext', () {
      final salt = keyService.generateSalt();

      final key = keyService.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      const text = 'Pluto Vault Test';

      final result1 = encryptionService.encrypt(
        plainText: text,
        keyBytes: key,
      );

      final result2 = encryptionService.encrypt(
        plainText: text,
        keyBytes: key,
      );

      expect(
        result1.encryptedData,
        isNot(equals(result2.encryptedData)),
      );

      expect(
        result1.iv,
        isNot(equals(result2.iv)),
      );
    });

    test('wrong key cannot decrypt the vault', () {
      final salt = keyService.generateSalt();

      final correctKey = keyService.deriveKey(
        password: 'CorrectPassword123',
        salt: salt,
      );

      final wrongKey = keyService.deriveKey(
        password: 'WrongPassword456',
        salt: salt,
      );

      final result = encryptionService.encrypt(
        plainText: 'Secret Pluto Vault Data',
        keyBytes: correctKey,
      );

      expect(
        () => encryptionService.decrypt(
          encryptedData: result.encryptedData,
          iv: result.iv,
          keyBytes: wrongKey,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('encrypted data is not the original plaintext', () {
      final salt = keyService.generateSalt();

      final key = keyService.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      const text = 'Pluto Vault Private Data';

      final result = encryptionService.encrypt(
        plainText: text,
        keyBytes: key,
      );

      expect(
        result.encryptedData,
        isNot(contains(text)),
      );
    });
  });
}