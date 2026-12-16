import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pluto_vault/core/storage/vault_file_service.dart';
import 'package:pluto_vault/data/models/vault_data.dart';
import 'package:pluto_vault/features/vault/vault_backup_picker.dart';

const _password = 'synthetic native picker passphrase';
const _data = VaultData(portfolios: [], sips: []);
const _enabled = bool.fromEnvironment('PLUTO_NATIVE_PICKER_TEST');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android native picker export and import in isolation', (
    tester,
  ) async {
    // Host-driven: run only on a disposable emulator with explicit opt-in.
    // It invokes the real Documents UI and leaves a synthetic encrypted file.
    if (!Platform.isAndroid || !_enabled) return;
    final sandbox = await Directory.systemTemp.createTemp('pluto_picker_');
    final source = File('${sandbox.path}/source/Vault.pluto');
    final imported = File('${sandbox.path}/imported/Vault.pluto');
    await source.parent.create();
    await imported.parent.create();
    final sourceStore = VaultFileService(resolvePrimary: () async => source);
    final importedStore = VaultFileService(
      resolvePrimary: () async => imported,
    );
    const picker = VaultBackupPicker();
    try {
      final snapshot = await sourceStore.create(
        data: _data,
        password: _password,
      );
      final original = await source.readAsBytes();
      final backup = await sourceStore.createBackup(
        expectedRevision: snapshot.revision,
        password: _password,
      );

      // The host drives the OS picker with adb. Never grant access to a user
      // vault, and never pass the synthetic password or plaintext to adb.
      developer.log('NATIVE_PICKER_SAVE_EXPORT');
      expect(await picker.saveBackup(backup), isTrue);
      expect(await source.readAsBytes(), original);

      developer.log('NATIVE_PICKER_SELECT_IMPORT');
      final selection = await picker.pickBackup();
      expect(selection, isNotNull);
      expect(await selection!.readAsBytes(), backup);
      final result = await importedStore.importBackup(
        source: selection,
        password: _password,
      );
      expect(result.data.toJson(), _data.toJson());
      expect(await selection.readAsBytes(), backup);
      expect(await source.readAsBytes(), original);
      expect(await imported.exists(), isTrue);
      developer.log('NATIVE_PICKER_VERIFIED');
    } finally {
      await sandbox.delete(recursive: true);
    }
  });

  testWidgets('Android native picker cancellation leaves files untouched', (
    tester,
  ) async {
    if (!Platform.isAndroid || !_enabled) return;
    final sandbox = await Directory.systemTemp.createTemp('pluto_cancel_');
    final source = File('${sandbox.path}/Vault.pluto');
    final store = VaultFileService(resolvePrimary: () async => source);
    const picker = VaultBackupPicker();
    try {
      final snapshot = await store.create(data: _data, password: _password);
      final original = await source.readAsBytes();
      final backup = await store.createBackup(
        expectedRevision: snapshot.revision,
        password: _password,
      );
      developer.log('NATIVE_PICKER_CANCEL_EXPORT');
      expect(await picker.saveBackup(backup), isFalse);
      expect(await source.readAsBytes(), original);

      developer.log('NATIVE_PICKER_CANCEL_IMPORT');
      expect(await picker.pickBackup(), isNull);
      expect(await source.readAsBytes(), original);
      developer.log('NATIVE_PICKER_CANCEL_VERIFIED');
    } finally {
      await sandbox.delete(recursive: true);
    }
  });
}
