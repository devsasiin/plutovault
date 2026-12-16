import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pluto_vault/core/storage/vault_file_service.dart';
import 'package:pluto_vault/core/storage/vault_recovery_service.dart';
import 'package:pluto_vault/core/theme/vault_theme.dart';
import 'package:pluto_vault/data/models/vault_data.dart';
import 'package:pluto_vault/features/vault/vault_backup_picker.dart';
import 'package:pluto_vault/main.dart';

const _password = 'widget test synthetic passphrase';

class _Store implements VaultFileService {
  VaultInspection primary = VaultInspection.missing;
  VaultInspection previous = VaultInspection.missing;
  VaultSnapshot? snapshot;
  Completer<VaultSnapshot?>? pendingOpen;
  Completer<Uint8List>? pendingBackup;
  File? imported;
  int createCalls = 0;
  int backupCalls = 0;
  int openCalls = 0;
  bool rejectWrongPassphrase = false;

  @override
  Future<VaultSnapshot> create({
    required VaultData data,
    required String password,
  }) async {
    createCalls++;
    return snapshot!;
  }

  @override
  Future<VaultSnapshot> importBackup({
    required File source,
    required String password,
  }) async {
    expect(password, _password);
    imported = source;
    primary = VaultInspection.primaryEnvelope;
    return snapshot!;
  }

  @override
  Future<Uint8List> createBackup({
    required String expectedRevision,
    required String password,
  }) async {
    backupCalls++;
    if (rejectWrongPassphrase && password != _password) {
      throw SecretBoxAuthenticationError();
    }
    expect(password, _password);
    expect(expectedRevision, snapshot!.revision);
    return pendingBackup?.future ?? Uint8List.fromList([1, 2, 3]);
  }

  @override
  Future<VaultInspection> inspectPrimary() async => primary;

  @override
  Future<VaultInspection> inspectPrevious() async => previous;

  @override
  Future<VaultSnapshot?> open({required String password}) async {
    openCalls++;
    if (rejectWrongPassphrase && password != _password) {
      throw SecretBoxAuthenticationError();
    }
    expect(password, _password);
    return pendingOpen?.future ?? snapshot;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Picker extends VaultBackupPicker {
  final selected = Completer<File?>();
  Uint8List? saved;

  @override
  Future<File?> pickBackup() => selected.future;

  @override
  Future<bool> saveBackup(Uint8List encrypted) async {
    saved = encrypted;
    return true;
  }
}

Finder _action(String label) => find.widgetWithText(FilledButton, label);

Future<void> _start(
  WidgetTester tester,
  _Store store, {
  VaultBackupPicker picker = const VaultBackupPicker(),
}) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpWidget(
    PlutoVaultApp(
      store: store,
      backupPicker: picker,
      inactivity: const Duration(seconds: 10),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _unlock(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField), _password);
  await tester.tap(_action('Unlock vault'));
  await tester.pumpAndSettle();
}

void main() {
  late VaultSnapshot fixture;

  setUpAll(() async {
    final sandbox = await Directory.systemTemp.createTemp('pluto_widget_test_');
    try {
      final store = VaultFileService(
        resolvePrimary: () async => File('${sandbox.path}/Vault.pluto'),
      );
      fixture = await store.create(
        data: const VaultData(portfolios: [], sips: []),
        password: _password,
      );
    } finally {
      await sandbox.delete(recursive: true);
    }
  });

  testWidgets('requested blue palette is applied to the access screen', (
    tester,
  ) async {
    await _start(tester, _Store());
    final theme = Theme.of(tester.element(find.byType(TextField).first));
    expect(theme.colorScheme.primary, VaultPalette.deepBlue);
    expect(theme.scaffoldBackgroundColor, VaultPalette.background);
    expect(VaultPalette.navy, const Color(0xFF003366));
    expect(VaultPalette.deepBlue, const Color(0xFF00509E));
    expect(VaultPalette.blue, const Color(0xFF007ACC));
    expect(VaultPalette.sky, const Color(0xFF66A3FF));
    expect(VaultPalette.paleBlue, const Color(0xFFCCE0FF));
    expect(find.text('Create vault'), findsWidgets);
    expect(find.text('Already have a backup?'), findsOneWidget);
    expect(find.text('Portfolio'), findsNothing);
  });

  testWidgets('short create passphrase shows visible red error, no create', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final store = _Store();
    await _start(tester, store);
    const short = 'ForTest@Phrase';
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, short);
    await tester.enterText(fields.last, short);
    await tester.ensureVisible(_action('Create vault'));
    await tester.pumpAndSettle();
    await tester.tap(_action('Create vault'));
    await tester.pumpAndSettle();

    const message = 'Use a passphrase of 15–128 characters, not all spaces.';
    expect(store.createCalls, 0);
    expect(_action('Create vault'), findsOneWidget);
    expect(find.text(message), findsWidgets);
    final errorText = tester.widget<Text>(find.text(message).first);
    expect(errorText.style?.color, const Color(0xFFB42318));
    expect(
      tester
          .getRect(find.text(message).first)
          .overlaps(tester.getRect(find.byType(Scaffold))),
      isTrue,
    );
    expect(tester.widget<TextField>(fields.first).controller!.text, short);
    expect(tester.widget<TextField>(fields.last).controller!.text, short);
    expect(find.byType(TextField), findsNWidgets(2));
    await tester.enterText(fields.first, 'corrected synthetic passphrase');
    await tester.pumpAndSettle();
    expect(find.text(message), findsNothing);
    await tester.tap(_action('Create vault'));
    await tester.pumpAndSettle();
    expect(find.text('The passphrases do not match.'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(message), findsNothing);
    expect(tester.widget<TextField>(fields.first).controller!.text, isEmpty);
    expect(tester.widget<TextField>(fields.last).controller!.text, isEmpty);
  });

  testWidgets(
    'new vault has obscured inputs; mismatched input can be corrected',
    (tester) async {
      await _start(tester, _Store());
      expect(find.text('Pluto Vault'), findsOneWidget);
      expect(_action('Create vault'), findsOneWidget);
      expect(find.text('Portfolio'), findsNothing);
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(2));
      expect(
        tester.widgetList<TextField>(fields).every((w) => w.obscureText),
        isTrue,
      );
      await tester.enterText(fields.first, _password);
      await tester.enterText(fields.last, 'different synthetic passphrase');
      await tester.tap(_action('Create vault'));
      await tester.pumpAndSettle();
      expect(find.text('The passphrases do not match.'), findsOneWidget);
      expect(
        tester.widget<TextField>(fields.first).controller!.text,
        _password,
      );
      expect(
        tester.widget<TextField>(fields.last).controller!.text,
        'different synthetic passphrase',
      );
    },
  );

  testWidgets('manual lock removes portfolio and its navigation state', (
    tester,
  ) async {
    final store = _Store()
      ..primary = VaultInspection.primaryEnvelope
      ..snapshot = fixture;
    await _start(tester, store);
    await _unlock(tester);
    await tester.tap(find.text('Portfolio'));
    await tester.pumpAndSettle();
    expect(find.text('No holdings yet'), findsOneWidget);
    await tester.tap(find.byTooltip('Lock vault'));
    await tester.pumpAndSettle();
    expect(find.text('No holdings yet'), findsNothing);
    expect(find.text('Portfolio'), findsNothing);
    expect(_action('Unlock vault'), findsOneWidget);
    await _unlock(tester);
    expect(find.text('Vault unlocked'), findsOneWidget);
    expect(find.text('No holdings yet'), findsNothing);
    await tester.tap(find.byTooltip('Lock vault'));
  });

  testWidgets('keyboard activity extends the timer; inactivity locks', (
    tester,
  ) async {
    await _start(
      tester,
      _Store()
        ..primary = VaultInspection.primaryEnvelope
        ..snapshot = fixture,
    );
    await _unlock(tester);
    await tester.pump(const Duration(seconds: 7));
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump(const Duration(seconds: 7));
    expect(find.text('Vault unlocked'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Vault unlocked'), findsNothing);
    expect(_action('Unlock vault'), findsOneWidget);
  });

  testWidgets('foreground loss locks a protected page and clears entry', (
    tester,
  ) async {
    await _start(
      tester,
      _Store()
        ..primary = VaultInspection.primaryEnvelope
        ..snapshot = fixture,
    );
    await _unlock(tester);
    await tester.tap(find.text('Portfolio'));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(find.text('Portfolio'), findsNothing);
    expect(find.text('Vault locked'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), _password);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    expect(find.text('Portfolio'), findsNothing);
  });

  testWidgets('a delayed unlock cannot reopen after background and resume', (
    tester,
  ) async {
    final delayed = Completer<VaultSnapshot?>();
    final store = _Store()
      ..primary = VaultInspection.primaryEnvelope
      ..snapshot = fixture
      ..pendingOpen = delayed;
    await _start(tester, store);
    await tester.enterText(find.byType(TextField), _password);
    await tester.tap(_action('Unlock vault'));
    await tester.pump();
    expect(
      tester.widget<FilledButton>(_action('Unlock vault')).onPressed,
      isNull,
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    delayed.complete(fixture);
    await tester.pumpAndSettle();
    expect(_action('Unlock vault'), findsOneWidget);
    expect(find.text('Vault unlocked'), findsNothing);
    expect(find.text('Portfolio'), findsNothing);
  });

  testWidgets('choosing a backup does not import until passphrase submit', (
    tester,
  ) async {
    final source = File('/synthetic-picked-backup.pluto');
    final picker = _Picker();
    final store = _Store()..snapshot = fixture;
    await _start(tester, store, picker: picker);
    await tester.ensureVisible(find.text('Choose encrypted backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose encrypted backup'));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    picker.selected.complete(source);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(store.imported, isNull);
    expect(_action('Import encrypted backup'), findsOneWidget);
    await tester.enterText(find.byType(TextField), _password);
    await tester.tap(_action('Import encrypted backup'));
    await tester.pumpAndSettle();
    expect(store.imported, same(source));
    expect(find.text('Vault unlocked'), findsOneWidget);
    await tester.tap(find.byTooltip('Lock vault'));
  });

  testWidgets('export reauthenticates before sending bytes to picker', (
    tester,
  ) async {
    final picker = _Picker();
    final store = _Store()
      ..primary = VaultInspection.primaryEnvelope
      ..snapshot = fixture;
    await _start(tester, store, picker: picker);
    await _unlock(tester);
    await tester.tap(find.text('Export encrypted backup'));
    await tester.pumpAndSettle();
    expect(picker.saved, isNull);
    await tester.enterText(find.byType(TextField), _password);
    await tester.tap(_action('Choose backup destination'));
    await tester.pumpAndSettle();
    expect(picker.saved, [1, 2, 3]);
    expect(find.textContaining('Backup exported.'), findsOneWidget);
    await tester.tap(find.byTooltip('Lock vault'));
  });

  testWidgets('failed export authentication accepts corrected passphrase', (
    tester,
  ) async {
    final picker = _Picker();
    final store = _Store()
      ..primary = VaultInspection.primaryEnvelope
      ..snapshot = fixture
      ..rejectWrongPassphrase = true;
    await _start(tester, store, picker: picker);
    await _unlock(tester);
    await tester.tap(find.text('Export encrypted backup'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      'incorrect synthetic phrase',
    );
    await tester.tap(_action('Choose backup destination'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Incorrect passphrase'), findsOneWidget);
    expect(picker.saved, isNull);
    expect(store.backupCalls, 1);

    await tester.enterText(find.byType(TextField), _password);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      _password,
    );
    await tester.tap(_action('Choose backup destination'));
    await tester.pumpAndSettle();
    expect(store.backupCalls, 2);
    expect(picker.saved, [1, 2, 3]);
    await tester.tap(find.byTooltip('Lock vault'));
  });

  testWidgets('failed unlock authentication accepts corrected passphrase', (
    tester,
  ) async {
    final store = _Store()
      ..primary = VaultInspection.primaryEnvelope
      ..snapshot = fixture
      ..rejectWrongPassphrase = true;
    await _start(tester, store);
    await tester.enterText(
      find.byType(TextField),
      'incorrect synthetic phrase',
    );
    await tester.tap(_action('Unlock vault'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Incorrect passphrase'), findsOneWidget);
    expect(store.openCalls, 1);

    await tester.enterText(find.byType(TextField), _password);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      _password,
    );
    await tester.tap(_action('Unlock vault'));
    await tester.pumpAndSettle();
    expect(store.openCalls, 2);
    expect(find.text('Vault unlocked'), findsOneWidget);
    await tester.tap(find.byTooltip('Lock vault'));
  });

  testWidgets('locking during backup preparation never opens the save picker', (
    tester,
  ) async {
    final picker = _Picker();
    final delayed = Completer<Uint8List>();
    final store = _Store()
      ..primary = VaultInspection.primaryEnvelope
      ..snapshot = fixture
      ..pendingBackup = delayed;
    await _start(tester, store, picker: picker);
    await _unlock(tester);
    await tester.tap(find.text('Export encrypted backup'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), _password);
    await tester.tap(_action('Choose backup destination'));
    await tester.pump();
    await tester.tap(find.byTooltip('Lock vault'));
    await tester.pump();
    delayed.complete(Uint8List.fromList([1, 2, 3]));
    await tester.pumpAndSettle();
    expect(_action('Unlock vault'), findsOneWidget);
    expect(picker.saved, isNull);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });

  testWidgets(
    'blocked vault never offers create; recheck can offer previous restore',
    (tester) async {
      final store = _Store()
        ..primary = VaultInspection.legacyCbc
        ..previous = VaultInspection.primaryEnvelope;
      await _start(tester, store);
      expect(find.text('Legacy vault detected'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(TextField), findsNothing);
      store.primary = VaultInspection.missing;
      await tester.tap(find.text('Check again'));
      await tester.pumpAndSettle();
      expect(_action('Restore previous copy'), findsOneWidget);
      expect(_action('Create vault'), findsNothing);
      expect(find.text('Portfolio'), findsNothing);
    },
  );
}
