import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pluto_vault/core/encryption/aes_gcm_service.dart';
import 'package:pluto_vault/core/security/argon2_key_service.dart';
import 'package:pluto_vault/core/security/vault_format.dart';
import 'package:pluto_vault/core/security/vault_manager.dart';
import 'package:pluto_vault/data/models/vault/vault_envelope.dart';
import 'package:pluto_vault/data/models/vault_data.dart';

const password = 'Synthetic test passphrase';
const data = VaultData(
  portfolios: [
    {'name': '🪐 Synthetic'},
  ],
  sips: [
    {'units': '0.000001'},
  ],
);
const legacyPayload = '{"portfolios":[],"sips":[],"extra":1.000000000000001}';

class _DoNotDerive extends Argon2KeyService {
  @override
  Future<Uint8List> deriveKey({
    required String password,
    required Uint8List salt,
  }) => throw StateError('Invalid metadata reached expensive KDF');
}

void main() {
  final manager = VaultManager();

  test(
    'creates and opens a version 2 primary vault with nonempty records',
    () async {
      final envelope = await manager.createVault(
        vaultData: data,
        password: password,
      );
      expect(envelope.formatVersion, 2);
      expect(envelope.purpose, 'primary');
      final restored = await manager.openVault(
        envelope: envelope,
        password: password,
      );
      expect(restored.toJson(), data.toJson());
    },
  );

  test('wrong password fails authentication', () async {
    final envelope = await manager.createVault(
      vaultData: data,
      password: password,
    );
    await expectLater(
      manager.openVault(
        envelope: envelope,
        password: 'another wrong passphrase',
      ),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('each seal gets a fresh salt and nonce', () async {
    final first = await manager.createVault(
      vaultData: data,
      password: password,
    );
    final second = await manager.createVault(
      vaultData: data,
      password: password,
    );
    expect(first.salt, isNot(second.salt));
    expect(first.nonce, isNot(second.nonce));
    expect(first.cipherText, isNot(second.cipherText));
  });

  test(
    'changing a supported purpose fails authentication; downgrading cannot bypass it',
    () async {
      final sealed = await manager.sealPayload(
        payload: legacyPayload,
        password: password,
      );
      final json = sealed.toJson()..['purpose'] = VaultFormat.primary;
      final tampered = VaultEnvelope.fromJson(json);
      await expectLater(
        manager.openVault(envelope: tampered, password: password),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      json
        ..remove('purpose')
        ..['formatVersion'] = VaultFormat.legacyVersion;
      final downgraded = VaultEnvelope.fromJson(json);
      await expectLater(
        manager.openPayload(envelope: downgraded, password: password),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    },
  );

  test(
    'invalid KDF profile and binary lengths are rejected before derivation',
    () async {
      final sealed = await manager.createVault(
        vaultData: data,
        password: password,
      );
      final validatingManager = VaultManager(keyService: _DoNotDerive());
      for (final (section, key, value, expectation) in [
        ('kdf', 'memory', 1000000000, throwsA(isA<UnsupportedVaultFormat>())),
        ('kdf', 'iterations', 999, throwsA(isA<UnsupportedVaultFormat>())),
        ('kdf', 'parallelism', 999, throwsA(isA<UnsupportedVaultFormat>())),
        ('kdf', 'algorithm', 'unknown', throwsA(isA<UnsupportedVaultFormat>())),
        ('kdf', 'salt', 'AA==', throwsFormatException),
        ('encryption', 'nonce', 'AA==', throwsFormatException),
        ('encryption', 'authenticationTag', 'AA==', throwsFormatException),
        ('encryption', 'cipherText', '%%%', throwsFormatException),
      ]) {
        final json = sealed.toJson();
        (json[section] as Map<String, dynamic>)[key] = value;
        final envelope = VaultEnvelope.fromJson(json);
        await expectLater(
          validatingManager.openVault(envelope: envelope, password: password),
          expectation,
        );
      }
    },
  );

  test(
    'byte-level changes to nonce, ciphertext and tag fail authentication',
    () async {
      final sealed = await manager.createVault(
        vaultData: data,
        password: password,
      );
      for (final field in ['nonce', 'cipherText', 'authenticationTag']) {
        final json = sealed.toJson();
        final encryption = json['encryption'] as Map<String, dynamic>;
        final bytes = base64Decode(encryption[field] as String);
        bytes[0] ^= 1;
        encryption[field] = base64Encode(bytes);
        final tampered = VaultEnvelope.fromJson(json);
        await expectLater(
          manager.openVault(envelope: tampered, password: password),
          throwsA(isA<SecretBoxAuthenticationError>()),
        );
      }
    },
  );

  test(
    'reads the milestone 1 no-AAD export explicitly, but not as primary',
    () async {
      final keys = Argon2KeyService();
      final salt = Uint8List.fromList(List.generate(16, (i) => i));
      final encrypted = await AesGcmService().encrypt(
        plainText: legacyPayload,
        keyBytes: await keys.deriveKey(password: password, salt: salt),
      );
      final envelope = VaultFormat.parse({
        'formatVersion': 1,
        'kdf': {
          'algorithm': 'Argon2id',
          'memory': 64000,
          'iterations': 3,
          'parallelism': 2,
          'salt': base64Encode(salt),
        },
        'encryption': {
          'algorithm': 'AES-256-GCM',
          'nonce': encrypted.nonce,
          'authenticationTag': encrypted.mac,
          'cipherText': encrypted.cipherText,
        },
      });
      expect(
        await manager.openPayload(envelope: envelope, password: password),
        legacyPayload,
      );
      await expectLater(
        manager.openVault(envelope: envelope, password: password),
        throwsA(isA<UnsupportedVaultFormat>()),
      );
    },
  );

  test('strict primary schema rejects missing, unknown and extra fields', () {
    for (final payload in [
      '{"portfolios":[],"sips":[]}',
      '{"version":2,"portfolios":[],"sips":[]}',
      '{"version":1,"portfolios":[]}',
      '{"version":1,"portfolios":[],"sips":[],"extra":1}',
      '{"version":1,"portfolios":{},"sips":[]}',
      'malformed private data',
    ]) {
      expect(
        () => manager.sealPrimaryPayload(payload: payload, password: password),
        throwsFormatException,
      );
    }
  });

  test('encrypted primary payload is also schema checked on open', () async {
    final salt = base64Encode(Uint8List(16));
    final encrypted = await AesGcmService().encrypt(
      plainText: legacyPayload,
      keyBytes: await Argon2KeyService().deriveKey(
        password: password,
        salt: base64Decode(salt),
      ),
      aad: VaultFormat.header(purpose: VaultFormat.primary, salt: salt),
    );
    final envelope = VaultEnvelope(
      formatVersion: VaultFormat.version,
      purpose: VaultFormat.primary,
      kdfAlgorithm: VaultFormat.kdf,
      kdfMemory: Argon2KeyService.memory,
      kdfIterations: Argon2KeyService.iterations,
      kdfParallelism: Argon2KeyService.parallelism,
      salt: salt,
      encryptionAlgorithm: VaultFormat.cipher,
      nonce: encrypted.nonce,
      authenticationTag: encrypted.mac,
      cipherText: encrypted.cipherText,
    );
    await expectLater(
      manager.openVault(envelope: envelope, password: password),
      throwsFormatException,
    );
  });
}
