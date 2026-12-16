import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:pluto_vault/core/security/argon2_key_service.dart';

void main() {
  final service = Argon2KeyService();

  group('Argon2KeyService', () {
    test('generates a 16-byte salt', () async {
      final salt = await service.generateSalt();

      expect(salt, isA<Uint8List>());
      expect(salt.length, 16);
    });

    test('generates different salts', () async {
      final salt1 = await service.generateSalt();
      final salt2 = await service.generateSalt();

      expect(
        salt1,
        isNot(equals(salt2)),
      );
    });

    test('derives a 32-byte key', () async {
      final salt = await service.generateSalt();

      final key = await service.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      expect(key.length, 32);
    });

    test('same password and salt produce same key', () async {
      final salt = await service.generateSalt();

      final key1 = await service.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      final key2 = await service.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      expect(key1, equals(key2));
    });

    test('different passwords produce different keys', () async {
      final salt = await service.generateSalt();

      final key1 = await service.deriveKey(
        password: 'MyTestPassword123',
        salt: salt,
      );

      final key2 = await service.deriveKey(
        password: 'DifferentPassword456',
        salt: salt,
      );

      expect(key1, isNot(equals(key2)));
    });

    test('different salts produce different keys', () async {
      final salt1 = await service.generateSalt();
      final salt2 = await service.generateSalt();

      final key1 = await service.deriveKey(
        password: 'MyTestPassword123',
        salt: salt1,
      );

      final key2 = await service.deriveKey(
        password: 'MyTestPassword123',
        salt: salt2,
      );

      expect(key1, isNot(equals(key2)));
    });

    test('salt can be encoded and decoded', () async {
      final salt = await service.generateSalt();

      final encoded = service.encodeSalt(salt);
      final decoded = service.decodeSalt(encoded);

      expect(decoded, equals(salt));
    });
  });
}