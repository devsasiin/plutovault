import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pluto_vault/core/security/vault_manager.dart';
import 'package:pluto_vault/core/storage/vault_recovery_service.dart';
import 'package:pluto_vault/data/models/vault/vault_envelope.dart';

// Synthetic CBC fixtures generated independently with OpenSSL against the
// shipped Phase 14 configuration. The damaged version has invalid PKCS#7.
const cbcFixture =
    '15o8InGHXl9mXKB1DocSUs0ChjYxNqAY3/WsTlt/+h2xFJBldE3xraE2hvyfMrG8'
    'NgNMuZUE8WR5DP7oMCwDK8ckKZmew/7w2PTan4Ao5nQWgSly6JgMNMU/3HY2xDXT';
const damagedCbcFixture =
    '15o8InGHXl9mXKB1DocSUs0ChjYxNqAY3/WsTlt/+h2xFJBldE3xraE2hvyfMrG8'
    'NgNMuZUE8WR5DP7oMCwDK8ckKZmew/7w2PTan4Ao5nUWgSly6JgMNMU/3HY2xDXT';
const cbcPayload =
    '{"version":1,"portfolios":[{"name":"Synthetic legacy"}],'
    '"sips":[{"units":"12.34567890"}]}';
// No schema marker: matches the earliest writer. Includes a field and numeric
// representation that must not be normalized or discarded on recovery.
const oldPayload =
    '{"portfolios":[{"name":"Synthetic legacy"}],"sips":[], '
    '"additional":{"amount":9007199254740993.123456789}}';
const password = 'synthetic vault passphrase';

class _MismatchedPayloadManager extends VaultManager {
  @override
  Future<String> openPayload({
    required VaultEnvelope envelope,
    required String password,
  }) async => 'unexpected payload';
}

void main() {
  late Directory sandbox;
  late File source;
  final recovery = VaultRecoveryService();
  final manager = VaultManager();

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('pluto_recovery_test_');
    source = File('${sandbox.path}/Vault.pluto');
  });

  tearDown(() => sandbox.delete(recursive: true));

  test('inspection does not create a missing file', () async {
    expect(await recovery.inspect(source), VaultInspection.missing);
    expect(await sandbox.list().toList(), isEmpty);
  });

  test('directories and symlinks are unreadable, not missing', () async {
    await Directory(source.path).create();
    expect(await recovery.inspect(source), VaultInspection.unreadable);
    final other = await File(
      '${sandbox.path}/source',
    ).writeAsString(oldPayload);
    final link = await Link('${sandbox.path}/link').create(other.path);
    expect(await recovery.inspect(File(link.path)), VaultInspection.unreadable);
  });

  test('oversize inputs are rejected before reading', () async {
    final handle = await source.open(mode: FileMode.write);
    await handle.truncate(VaultRecoveryService.maxInputBytes + 1);
    await handle.close();
    expect(await recovery.inspect(source), VaultInspection.tooLarge);
  });

  test('malformed, unreadable and unsupported are distinct', () async {
    final cases = {
      '': VaultInspection.malformed,
      '{': VaultInspection.malformed,
      '{"version":1,"portfolios":[]}': VaultInspection.malformed,
      '{"portfolios":{},"sips":[]}': VaultInspection.malformed,
      '{"version":null,"sips":[],"portfolios":[]}': VaultInspection.malformed,
      '{"version":2,"sips":[],"portfolios":[]}': VaultInspection.unsupported,
      '{"notAVault":true}': VaultInspection.unsupported,
      '{"formatVersion":99}': VaultInspection.unsupported,
      '{"formatVersion":2}': VaultInspection.malformed,
      '{"formatVersion":1}': VaultInspection.malformed,
      'not-a-vault!': VaultInspection.unsupported,
      base64Encode(utf8.encode('{"portfolios":[]}')): VaultInspection.malformed,
      damagedCbcFixture: VaultInspection.unreadable,
    };
    for (final entry in cases.entries) {
      await source.writeAsString(entry.key);
      expect(await recovery.inspect(source), entry.value, reason: entry.key);
      expect(await source.readAsString(), entry.key);
    }
    await source.writeAsBytes([0xff]);
    expect(await recovery.inspect(source), VaultInspection.malformed);
  });

  test(
    'envelope inspection rejects unsupported KDF and malformed tag',
    () async {
      final envelope = await manager.sealPayload(
        payload: oldPayload,
        password: password,
      );
      final json = envelope.toJson();
      final kdf = json['kdf'] as Map<String, dynamic>;
      final encryption = json['encryption'] as Map<String, dynamic>;
      kdf['memory'] = 999999999;
      await source.writeAsString(jsonEncode(json));
      expect(await recovery.inspect(source), VaultInspection.unsupported);
      kdf['memory'] = envelope.kdfMemory;
      encryption['authenticationTag'] = 'AA==';
      await source.writeAsString(jsonEncode(json));
      expect(await recovery.inspect(source), VaultInspection.malformed);
    },
  );

  final fixtures = {
    VaultInspection.legacyPlaintext: (
      contents: oldPayload,
      payload: oldPayload,
    ),
    VaultInspection.legacyBase64: (
      contents: base64Encode(utf8.encode(oldPayload)),
      payload: oldPayload,
    ),
    VaultInspection.legacyCbc: (contents: cbcFixture, payload: cbcPayload),
  };
  for (final entry in fixtures.entries) {
    test(
      'recovers ${entry.key.name} to a verified encrypted copy without changing source',
      () async {
        final fixture = entry.value;
        await source.writeAsString(fixture.contents);
        expect(await recovery.inspect(source), entry.key);
        final export = await recovery.recover(
          source: source,
          outputDirectory: sandbox,
          password: password,
        );
        expect(await source.readAsString(), fixture.contents);
        expect(export.path, isNot(source.path));
        expect(
          export.uri.pathSegments.last,
          VaultRecoveryService.recoveredFileName,
        );
        expect(
          await recovery.inspect(export),
          VaultInspection.encryptedEnvelope,
        );
        final contents = await export.readAsString();
        expect(contents, isNot(contains('Synthetic legacy')));
        final envelope = VaultEnvelope.fromJson(
          jsonDecode(contents) as Map<String, dynamic>,
        );
        expect(
          await manager.openPayload(envelope: envelope, password: password),
          fixture.payload,
        );
        await expectLater(
          manager.openPayload(
            envelope: envelope,
            password: 'incorrect passphrase',
          ),
          throwsA(isA<SecretBoxAuthenticationError>()),
        );
      },
    );
  }

  test('refuses to migrate malformed, unknown or damaged bytes', () async {
    for (final (bytes, status) in [
      ('{"portfolios":[]}', VaultInspection.malformed),
      ('not-a-vault!', VaultInspection.unsupported),
      (damagedCbcFixture, VaultInspection.unreadable),
    ]) {
      await source.writeAsString(bytes);
      await expectLater(
        recovery.recover(
          source: source,
          outputDirectory: sandbox,
          password: password,
        ),
        throwsA(
          isA<VaultRecoveryException>()
              .having(
                (e) => e.failure,
                'failure',
                VaultRecoveryFailure.sourceNotRecoverable,
              )
              .having((e) => e.inspection, 'inspection', status),
        ),
      );
      expect(await source.readAsString(), bytes);
      expect((await sandbox.list().toList()).map((e) => e.path), [source.path]);
    }
  });

  test(
    'short passwords and invalid output paths leave the source alone',
    () async {
      await source.writeAsString(cbcFixture);
      await expectLater(
        recovery.recover(
          source: source,
          outputDirectory: sandbox,
          password: 'short',
        ),
        throwsA(
          isA<VaultRecoveryException>().having(
            (e) => e.failure,
            'failure',
            VaultRecoveryFailure.invalidPassword,
          ),
        ),
      );
      await expectLater(
        recovery.recover(
          source: source,
          outputDirectory: Directory(source.path),
          password: password,
        ),
        throwsA(
          isA<VaultRecoveryException>().having(
            (e) => e.failure,
            'failure',
            VaultRecoveryFailure.outputUnavailable,
          ),
        ),
      );
      expect(await source.readAsString(), cbcFixture);
      expect((await sandbox.list().toList()).map((e) => e.path), [source.path]);
    },
  );

  test('verification mismatch cleans only staged output', () async {
    final mismatchedRecovery = VaultRecoveryService(
      manager: _MismatchedPayloadManager(),
    );
    await source.writeAsString(cbcFixture);
    await expectLater(
      mismatchedRecovery.recover(
        source: source,
        outputDirectory: sandbox,
        password: password,
      ),
      throwsA(
        isA<VaultRecoveryException>().having(
          (e) => e.failure,
          'failure',
          VaultRecoveryFailure.verificationFailed,
        ),
      ),
    );
    expect(await source.readAsString(), cbcFixture);
    expect((await sandbox.list().toList()).map((e) => e.path), [source.path]);
  });

  test(
    'concurrent exports leave both the original and earlier exports intact',
    () async {
      await source.writeAsString(cbcFixture);
      final exports = await Future.wait(
        List.generate(
          2,
          (_) => recovery.recover(
            source: source,
            outputDirectory: sandbox,
            password: password,
          ),
        ),
      );
      expect(exports.map((file) => file.path).toSet(), hasLength(2));
      expect(
        await exports[0].readAsString(),
        isNot(await exports[1].readAsString()),
      );
      for (final file in exports) {
        expect(await recovery.inspect(file), VaultInspection.encryptedEnvelope);
      }
      expect(await source.readAsString(), cbcFixture);
    },
  );
}
