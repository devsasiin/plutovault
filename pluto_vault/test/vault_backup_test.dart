import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pluto_vault/core/security/vault_format.dart';
import 'package:pluto_vault/core/security/vault_manager.dart';
import 'package:pluto_vault/core/storage/vault_backup_destination.dart';
import 'package:pluto_vault/core/storage/vault_file_reader.dart';
import 'package:pluto_vault/core/storage/vault_file_service.dart';
import 'package:pluto_vault/core/storage/vault_recovery_service.dart';

const _password = 'synthetic portable backup passphrase';
const _wrong = 'different synthetic backup passphrase';
// Deliberately use a number whose text would change when decoded and encoded.
const _payload =
    '{"version":1,"portfolios":[{"name":"Synthetic holding",'
    '"amount":0.100000000000000001}],"sips":[{"units":"12.34"}]}';

void main() {
  final manager = VaultManager();
  late Directory sandbox;
  late File origin;
  late File primary;
  late File previous;
  late File source;
  late VaultFileService originStore;
  late VaultFileService destinationStore;
  late Uint8List sample;

  setUpAll(() async {
    sample = utf8.encode(
      jsonEncode(
        (await manager.sealBackupPayload(
          payload: _payload,
          password: _password,
        )).toJson(),
      ),
    );
  });

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('pluto_backup_test_');
    origin = File('${sandbox.path}/Origin.pluto');
    primary = File('${sandbox.path}/Vault.pluto');
    previous = File('${primary.path}.previous');
    source = File('${sandbox.path}/Transfer.pluto');
    originStore = VaultFileService(resolvePrimary: () async => origin);
    destinationStore = VaultFileService(resolvePrimary: () async => primary);
    await source.writeAsBytes(sample);
  });
  tearDown(() => sandbox.delete(recursive: true));

  test(
    'backup and import preserve exact payload and reseal into a new primary',
    () async {
      final original = await manager.sealPrimaryPayload(
        payload: _payload,
        password: _password,
      );
      final raw = jsonEncode(original.toJson());
      await origin.writeAsString(raw);
      final revision = (await originStore.open(password: _password))!.revision;
      final bytes = await originStore.createBackup(
        expectedRevision: revision,
        password: _password,
      );
      final exported = utf8.decode(bytes);
      expect(exported, isNot(contains('Synthetic holding')));
      expect(exported, isNot(contains(_password)));
      final backup = VaultFormat.parse(jsonDecode(exported));
      expect(backup.purpose, VaultFormat.backup);
      expect(backup.salt, isNot(original.salt));
      expect(backup.nonce, isNot(original.nonce));
      await source.writeAsBytes(bytes);
      final imported = await destinationStore.importBackup(
        source: source,
        password: _password,
      );
      expect(imported.revision, isNot(revision));
      final restored = VaultFormat.parse(
        jsonDecode(await primary.readAsString()),
      );
      expect(restored.purpose, VaultFormat.primary);
      expect(restored.salt, isNot(backup.salt));
      expect(
        await manager.openPayload(envelope: restored, password: _password),
        _payload,
      );
      expect(
        (await destinationStore.open(password: _password))?.revision,
        imported.revision,
      );
      expect(await origin.readAsString(), raw);
      expect(await source.readAsBytes(), bytes);
      expect(await previous.exists(), isFalse);
    },
  );

  test('wrong passphrase and tag tampering do not publish a primary', () async {
    await expectLater(
      destinationStore.importBackup(source: source, password: _wrong),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
    expect(await source.readAsBytes(), sample);
    final json = jsonDecode(utf8.decode(sample)) as Map<String, dynamic>;
    final encryption = json['encryption'] as Map<String, dynamic>;
    final tag = base64Decode(encryption['authenticationTag'] as String);
    tag[0] ^= 1;
    encryption['authenticationTag'] = base64Encode(tag);
    final tampered = jsonEncode(json);
    await source.writeAsString(tampered);
    await expectLater(
      destinationStore.importBackup(source: source, password: _password),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
    expect(await source.readAsString(), tampered);
    expect(await primary.exists(), isFalse);
    expect(await previous.exists(), isFalse);
  });

  test(
    'existing primary and previous paths block import without changing either',
    () async {
      const preserved = '{unreadable';
      for (final file in [primary, previous]) {
        await file.writeAsString(preserved);
        await expectLater(
          destinationStore.importBackup(source: source, password: _password),
          throwsA(
            isA<VaultStorageException>().having(
              (error) => error.failure,
              'failure',
              VaultStorageFailure.alreadyExists,
            ),
          ),
        );
        expect(await file.readAsString(), preserved);
        await file.delete();
      }
      expect(await source.readAsBytes(), sample);
    },
  );

  test(
    'backup, primary and legacy recovery envelopes are not interchangeable',
    () async {
      await primary.writeAsBytes(sample);
      expect(
        await destinationStore.inspectPrimary(),
        VaultInspection.backupEnvelope,
      );
      await expectLater(
        destinationStore.open(password: _password),
        throwsA(isA<UnsupportedVaultFormat>()),
      );
      await primary.delete();

      final primaryEnvelope = await manager.sealPrimaryPayload(
        payload: _payload,
        password: _password,
      );
      final recoveryEnvelope = await manager.sealPayload(
        payload: _payload,
        password: _password,
      );
      for (final envelope in [primaryEnvelope, recoveryEnvelope]) {
        await source.writeAsString(jsonEncode(envelope.toJson()));
        await expectLater(
          destinationStore.importBackup(source: source, password: _password),
          throwsA(isA<UnsupportedVaultFormat>()),
        );
        expect(await primary.exists(), isFalse);
      }
      await expectLater(
        originStore.createBackup(
          expectedRevision: 'stale',
          password: _password,
        ),
        throwsA(isA<VaultStorageException>()),
      );
      await origin.writeAsString(jsonEncode(primaryEnvelope.toJson()));
      await expectLater(
        originStore.createBackup(
          expectedRevision: 'stale',
          password: _password,
        ),
        throwsA(
          isA<VaultStorageException>().having(
            (error) => error.failure,
            'failure',
            VaultStorageFailure.conflict,
          ),
        ),
      );
    },
  );

  test(
    'oversized input is rejected and malformed data is not exported',
    () async {
      final oversized = await source.open(mode: FileMode.write);
      try {
        await oversized.truncate(VaultFormat.maxFileBytes + 1);
      } finally {
        await oversized.close();
      }
      await expectLater(
        destinationStore.importBackup(source: source, password: _password),
        throwsA(isA<VaultFileTooLarge>()),
      );
      expect(await primary.exists(), isFalse);
      await expectLater(
        writeBackupCopy(sandbox, utf8.encode('plaintext private data')),
        throwsFormatException,
      );
      expect(
        await sandbox.list().where((file) => file is Directory).toList(),
        isEmpty,
      );
    },
  );

  test(
    'saving twice writes separate verified exports without replacing files',
    () async {
      final existing = File('${sandbox.path}/$portableBackupName');
      await existing.writeAsString('unrelated file');
      await Future.wait([
        writeBackupCopy(sandbox, sample),
        writeBackupCopy(sandbox, sample),
      ]);
      expect(await existing.readAsString(), 'unrelated file');
      final folders = await sandbox
          .list()
          .where((file) => file is Directory)
          .toList();
      expect(folders, hasLength(2));
      for (final folder in folders) {
        expect(await Directory(folder.path).list().toList(), hasLength(1));
        expect(
          await File('${folder.path}/$portableBackupName').readAsBytes(),
          sample,
        );
      }
    },
  );
}
