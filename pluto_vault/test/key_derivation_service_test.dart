import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:pluto_vault/core/security/key_derivation_service.dart';

void main() {
  final service = KeyDerivationService();

  group('KeyDerivationService', () {
    test('generates a 16-byte salt', () {
      final salt = service.generateSalt();

      expect(salt, isA<Uint8List>());
      expect(salt.length, 16);
    });

    test('generates different salts', () {
      final salt1 = service.generateSalt();
      final salt2 = service.generateSalt();

      expect(
        salt1,
        isNot(equals(salt2)),
      );
    });

    test('derives a 32-byte key', () {
      final salt = service.generateSalt();

      final key = service.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      expect(key.length, 32);
    });

    test('same password and salt produce same key', () {
      final salt = service.generateSalt();

      final key1 = service.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      final key2 = service.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      expect(key1, equals(key2));
    });

    test('different passwords produce different keys', () {
      final salt = service.generateSalt();

      final key1 = service.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      final key2 = service.deriveKey(
        password: 'DifferentPassword456',
        salt: salt,
      );

      expect(key1, isNot(equals(key2)));
    });

    test('different salts produce different keys', () {
      final salt1 = service.generateSalt();
      final salt2 = service.generateSalt();

      final key1 = service.deriveKey(
        password: 'MyTestPassword123',
        salt: salt1,
      );

      final key2 = service.deriveKey(
        password: 'MyTestPassword123',
        salt: salt2,
      );

      expect(key1, isNot(equals(key2)));
    });

    test('salt can be encoded and decoded', () {
      final salt = service.generateSalt();

      final encoded = service.encodeSalt(salt);
      final decoded = service.decodeSalt(encoded);

      expect(decoded, equals(salt));
    });
  });
}