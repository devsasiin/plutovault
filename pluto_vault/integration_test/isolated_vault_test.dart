import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pluto_vault/core/security/vault_format.dart';
import 'package:pluto_vault/core/security/vault_manager.dart';
import 'package:pluto_vault/core/storage/vault_file_service.dart';
import 'package:pluto_vault/data/models/vault_data.dart';
import 'package:pluto_vault/features/vault/vault_backup_picker.dart';
import 'package:pluto_vault/main.dart';

const _password = 'synthetic device passphrase';

class _IsolatedPicker extends VaultBackupPicker {
  Uint8List? exported;

  @override
  Future<bool> saveBackup(Uint8List encrypted) async {
    exported = encrypted;
    return true;
  }
}

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 300 && !ready(); attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await tester.pump();
  }
  expect(ready(), isTrue, reason: 'Timed out waiting for the vault UI.');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('isolated create, lock, reopen, export and failure paths', (
    tester,
  ) async {
    // Never resolve the app's installed vault location. The test owns only its
    // uniquely named temporary directory and does not invoke the native picker.
    final directory = await Directory.systemTemp.createTemp('pluto_device_');
    final primary = File('${directory.path}/Vault.pluto');
    final store = VaultFileService(resolvePrimary: () async => primary);
    final picker = _IsolatedPicker();
    try {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        PlutoVaultApp(store: store, backupPicker: picker),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Create vault'), findsOneWidget);

      final fields = find.byType(TextField);
      await tester.enterText(fields.first, 'short phrase');
      await tester.enterText(fields.last, 'short phrase');
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Create vault'),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create vault'));
      await tester.pumpAndSettle();
      expect(find.textContaining('15–128 characters'), findsWidgets);
      expect(await primary.exists(), isFalse);

      await tester.enterText(fields.first, _password);
      await tester.enterText(fields.last, _password);
      await tester.tap(find.widgetWithText(FilledButton, 'Create vault'));
      await tester.pumpAndSettle();
      expect(find.text('Vault unlocked'), findsOneWidget);
      expect(await primary.exists(), isTrue);
      final before = await primary.readAsBytes();

      await tester.tap(find.text('Export encrypted backup'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), _password);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        _password,
      );
      await tester.tap(
        find.widgetWithText(FilledButton, 'Choose backup destination'),
      );
      await _waitFor(tester, () => picker.exported != null);
      final exported = picker.exported;
      final payload = await VaultManager().openBackupPayload(
        envelope: VaultFormat.parse(jsonDecode(utf8.decode(exported!))),
        password: _password,
      );
      expect(payload, contains('portfolios'));
      expect(await primary.readAsBytes(), before);

      await tester.pumpAndSettle();
      await tester.tap(find.text('Export encrypted backup'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        'incorrect synthetic phrase',
      );
      await tester.tap(
        find.widgetWithText(FilledButton, 'Choose backup destination'),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Incorrect passphrase'), findsOneWidget);
      expect(identical(picker.exported, exported), isTrue);
      expect(await primary.readAsBytes(), before);

      await tester.tap(find.byTooltip('Lock vault'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Unlock vault'), findsOneWidget);
      await tester.enterText(find.byType(TextField), _password);
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock vault'));
      await _waitFor(
        tester,
        () => find.text('Vault unlocked').evaluate().isNotEmpty,
      );
      expect(find.text('Vault unlocked'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(find.text('Vault locked'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Unlock vault'), findsOneWidget);
      expect(await primary.readAsBytes(), before);

      await tester.enterText(
        find.byType(TextField),
        'incorrect synthetic phrase',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock vault'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Incorrect passphrase'), findsOneWidget);
      expect(find.text('Vault unlocked'), findsNothing);
      expect(await primary.readAsBytes(), before);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await directory.delete(recursive: true);
    }
  });

  testWidgets('corrected passphrase works after failed export and unlock', (
    tester,
  ) async {
    final directory = await Directory.systemTemp.createTemp('pluto_retry_');
    final primary = File('${directory.path}/Vault.pluto');
    final store = VaultFileService(resolvePrimary: () async => primary);
    final picker = _IsolatedPicker();
    try {
      await store.create(
        data: const VaultData(portfolios: [], sips: []),
        password: _password,
      );
      final before = await primary.readAsBytes();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        PlutoVaultApp(store: store, backupPicker: picker),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), _password);
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock vault'));
      await _waitFor(
        tester,
        () => find.text('Vault unlocked').evaluate().isNotEmpty,
      );

      await tester.tap(find.text('Export encrypted backup'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        'incorrect synthetic phrase',
      );
      await tester.tap(
        find.widgetWithText(FilledButton, 'Choose backup destination'),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Incorrect passphrase'), findsOneWidget);
      expect(picker.exported, isNull);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
      // Integration tests use the native IME. After busy disables the field,
      // explicitly tap it to establish a fresh text input connection.
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), _password);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        _password,
        reason: 'Corrected export entry should reach the field.',
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        _password,
        reason: 'Corrected export entry was cleared while settling.',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Choose backup destination'),
      );
      await tester.tap(
        find.widgetWithText(FilledButton, 'Choose backup destination'),
      );
      await _waitFor(tester, () => picker.exported != null);
      expect(await primary.readAsBytes(), before);

      await tester.tap(find.byTooltip('Lock vault'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        'incorrect synthetic phrase',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock vault'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Incorrect passphrase'), findsOneWidget);
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), _password);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        _password,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock vault'));
      await _waitFor(
        tester,
        () => find.text('Vault unlocked').evaluate().isNotEmpty,
      );
      expect(await primary.readAsBytes(), before);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await directory.delete(recursive: true);
    }
  });
}
