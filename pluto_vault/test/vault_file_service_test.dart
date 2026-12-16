import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pluto_vault/core/security/vault_format.dart';
import 'package:pluto_vault/core/security/vault_manager.dart';
import 'package:pluto_vault/core/storage/vault_file_reader.dart';
import 'package:pluto_vault/core/storage/vault_file_service.dart';
import 'package:pluto_vault/data/models/vault/vault_envelope.dart';
import 'package:pluto_vault/data/models/vault_data.dart';

const password = 'synthetic storage passphrase';
const incorrect = 'wrong synthetic passphrase';
const initial = VaultData(
  portfolios: [
    {'name': 'Synthetic record'},
  ],
  sips: [
    {'units': '25.333333'},
  ],
);
const updated = VaultData(
  portfolios: [
    {'name': 'Updated synthetic record'},
  ],
  sips: [
    {'units': '25.333333'},
  ],
);
const stale = VaultData(
  portfolios: [
    {'name': 'Stale update'},
  ],
  sips: [],
);

Matcher storageFailure(VaultStorageFailure reason) =>
    isA<VaultStorageException>().having(
      (error) => error.failure,
      'failure',
      reason,
    );

class _RejectStagedVault extends VaultManager {
  @override
  Future<String> openPayload({
    required VaultEnvelope envelope,
    required String password,
  }) {
    if (reject) throw SecretBoxAuthenticationError();
    return super.openPayload(envelope: envelope, password: password);
  }

  bool reject = false;

  @override
  Future<VaultEnvelope> sealPrimaryPayload({
    required String payload,
    required String password,
  }) async {
    final value = await super.sealPrimaryPayload(
      payload: payload,
      password: password,
    );
    reject = true;
    return value;
  }
}

void main() {
  late Directory sandbox;
  late File primary;
  late File previous;
  late VaultFileService service;

  VaultFileService newService({VaultManager? manager}) =>
      VaultFileService(resolvePrimary: () async => primary, manager: manager);

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('pluto_atomic_test_');
    primary = File('${sandbox.path}/Vault.pluto');
    previous = File('${primary.path}.previous');
    service = newService();
  });
  tearDown(() => sandbox.delete(recursive: true));

  test('missing opens do not create a vault or filesystem sidecar', () async {
    expect(await service.open(password: password), isNull);
    expect(await service.openPrevious(password: password), isNull);
    expect(await sandbox.list().toList(), isEmpty);
  });

  test(
    'round trips nonempty content across instances and keeps the last commit',
    () async {
      final first = await service.create(data: initial, password: password);
      final firstBytes = await primary.readAsBytes();
      expect(await previous.exists(), isFalse);
      expect(await primary.readAsString(), isNot(contains('Synthetic record')));
      final second = await service.save(
        data: updated,
        password: password,
        expectedRevision: first.revision,
      );
      expect(await previous.readAsBytes(), firstBytes);
      expect(second.revision, isNot(first.revision));

      final restarted = newService();
      final reopened = await restarted.open(password: password);
      expect(reopened?.revision, second.revision);
      expect(reopened?.data.toJson(), updated.toJson());
      expect(
        (await restarted.openPrevious(password: password))?.data.toJson(),
        initial.toJson(),
      );
      final third = await restarted.save(
        data: stale,
        password: password,
        expectedRevision: second.revision,
      );
      expect(
        (await newService().openPrevious(password: password))?.revision,
        second.revision,
      );
      expect(
        (await newService().open(password: password))?.revision,
        third.revision,
      );
    },
  );

  test('invalid create password leaves the filesystem untouched', () async {
    await expectLater(
      service.create(data: initial, password: 'short'),
      throwsA(storageFailure(VaultStorageFailure.invalidPassword)),
    );
    expect(await sandbox.list().toList(), isEmpty);
  });

  test('concurrent creates are serialized across instances', () async {
    Future<bool> create(VaultFileService writer) async {
      try {
        await writer.create(data: initial, password: password);
        return true;
      } on VaultStorageException catch (error) {
        expect(error.failure, VaultStorageFailure.alreadyExists);
        return false;
      }
    }

    expect(
      await Future.wait([create(service), create(newService())]),
      unorderedEquals([true, false]),
    );
    expect(
      (await service.open(password: password))?.data.toJson(),
      initial.toJson(),
    );
  });

  test(
    'concurrent saves reject stale updates instead of losing edits',
    () async {
      final base = await service.create(data: initial, password: password);
      Future<VaultSnapshot?> save(
        VaultFileService writer,
        VaultData data,
      ) async {
        try {
          return await writer.save(
            data: data,
            password: password,
            expectedRevision: base.revision,
          );
        } on VaultStorageException catch (error) {
          expect(error.failure, VaultStorageFailure.conflict);
          return null;
        }
      }

      final results = await Future.wait([
        save(service, updated),
        save(newService(), stale),
      ]);
      final winner = results.whereType<VaultSnapshot>().single;
      expect(
        (await service.open(password: password))?.revision,
        winner.revision,
      );
      expect(
        (await service.openPrevious(password: password))?.revision,
        base.revision,
      );
    },
  );

  test('wrong password cannot save or open a committed generation', () async {
    final base = await service.create(data: initial, password: password);
    final before = await primary.readAsBytes();
    await expectLater(
      service.open(password: incorrect),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
    await expectLater(
      service.save(
        data: updated,
        password: incorrect,
        expectedRevision: base.revision,
      ),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
    expect(await primary.readAsBytes(), before);
    expect(await previous.exists(), isFalse);
  });

  test(
    'corrupt primary is not silently replaced, even with a valid previous',
    () async {
      final base = await service.create(data: initial, password: password);
      await service.save(
        data: updated,
        password: password,
        expectedRevision: base.revision,
      );
      final corrupt = [0xff, 0xfe, 0x01];
      await primary.writeAsBytes(corrupt);
      await expectLater(
        service.open(password: password),
        throwsFormatException,
      );
      await expectLater(
        service.create(data: stale, password: password),
        throwsA(storageFailure(VaultStorageFailure.alreadyExists)),
      );
      await expectLater(
        service.restorePrevious(password: password),
        throwsA(storageFailure(VaultStorageFailure.alreadyExists)),
      );
      expect(
        (await service.openPrevious(password: password))?.revision,
        base.revision,
      );
      expect(await primary.readAsBytes(), corrupt);
    },
  );

  test(
    'restore requires an absent primary and reuses the verified bytes',
    () async {
      final base = await service.create(data: initial, password: password);
      await service.save(
        data: updated,
        password: password,
        expectedRevision: base.revision,
      );
      final older = await previous.readAsBytes();
      await primary.rename('${primary.path}.preserved');
      expect(await newService().open(password: password), isNull);
      await expectLater(
        service.create(data: stale, password: password),
        throwsA(storageFailure(VaultStorageFailure.alreadyExists)),
      );
      await expectLater(
        service.restorePrevious(password: incorrect),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      expect(await primary.exists(), isFalse);
      final restored = await newService().restorePrevious(password: password);
      expect(restored.revision, base.revision);
      expect(await primary.readAsBytes(), older);
      expect(await previous.readAsBytes(), older);
    },
  );

  test('uncommitted stages left after interruption are ignored', () async {
    final base = await service.create(data: initial, password: password);
    final stage = await sandbox.createTemp('.pluto-stage-');
    final pending = await VaultManager().createVault(
      vaultData: updated,
      password: password,
    );
    await File(
      '${stage.path}/next',
    ).writeAsString(jsonEncode(pending.toJson()), flush: true);
    // Simulate an interruption after the old generation was published as the
    // previous copy, but before the staged primary was renamed into place.
    await primary.copy(previous.path);
    final reopened = await newService().open(password: password);
    expect(reopened?.revision, base.revision);
    expect(
      (await newService().openPrevious(password: password))?.revision,
      base.revision,
    );
    expect(await File('${stage.path}/next').exists(), isTrue);
  });

  test(
    'failed stage verification leaves primary and previous untouched',
    () async {
      final first = await service.create(data: initial, password: password);
      final second = await service.save(
        data: updated,
        password: password,
        expectedRevision: first.revision,
      );
      final primaryBytes = await primary.readAsBytes();
      final previousBytes = await previous.readAsBytes();
      final rejecting = newService(manager: _RejectStagedVault());
      await expectLater(
        rejecting.save(
          data: stale,
          password: password,
          expectedRevision: second.revision,
        ),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      expect(await primary.readAsBytes(), primaryBytes);
      expect(await previous.readAsBytes(), previousBytes);
      expect(
        await sandbox.list().where((entry) => entry is Directory).toList(),
        isEmpty,
      );
    },
  );

  test('oversized and unrecognized vaults are not overwritten', () async {
    final handle = await primary.open(mode: FileMode.write);
    await handle.truncate(VaultFormat.maxFileBytes + 1);
    await handle.close();
    await expectLater(
      service.open(password: password),
      throwsA(isA<VaultFileTooLarge>()),
    );
    await expectLater(
      service.create(data: initial, password: password),
      throwsA(storageFailure(VaultStorageFailure.alreadyExists)),
    );
    expect(await primary.length(), VaultFormat.maxFileBytes + 1);
    const unknown = '{"formatVersion":99}';
    await primary.writeAsString(unknown);
    await expectLater(
      service.open(password: password),
      throwsA(isA<UnsupportedVaultFormat>()),
    );
    expect(await primary.readAsString(), unknown);
  });

  test('recovery export cannot be installed by simply renaming it', () async {
    final envelope = await VaultManager().sealPayload(
      payload: jsonEncode(initial.toJson()),
      password: password,
    );
    await primary.writeAsString(jsonEncode(envelope.toJson()));
    await expectLater(
      service.open(password: password),
      throwsA(isA<UnsupportedVaultFormat>()),
    );
  });
}
