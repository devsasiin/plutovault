import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pluto_vault/core/storage/vault_file_service.dart';
import 'package:pluto_vault/core/storage/vault_recovery_service.dart';
import 'package:pluto_vault/features/vault/vault_session.dart';

const _password = 'synthetic session passphrase';
const _wrong = 'wrong synthetic passphrase';

Future<void> _ready(VaultSession session) async {
  if (!session.busy) return;
  final ready = Completer<void>();
  void onChange() {
    if (!session.busy && !ready.isCompleted) ready.complete();
  }

  session.addListener(onChange);
  try {
    await ready.future.timeout(const Duration(seconds: 5));
  } finally {
    session.removeListener(onChange);
  }
}

void main() {
  late Directory sandbox;
  late File primary;
  late File previous;
  late List<VaultSession> sessions;

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('pluto_session_test_');
    primary = File('${sandbox.path}/Vault.pluto');
    previous = File('${primary.path}.previous');
    sessions = [];
  });

  tearDown(() async {
    for (final session in sessions) {
      session.dispose();
    }
    await sandbox.delete(recursive: true);
  });

  VaultSession newSession({Future<File> Function()? resolve}) {
    final session = VaultSession(
      VaultFileService(resolvePrimary: resolve ?? () async => primary),
    );
    sessions.add(session);
    session.setForeground(true);
    return session;
  }

  test('created vault requires authentication after a fresh session', () async {
    final first = newSession();
    await _ready(first);
    expect(first.mode, VaultAccessMode.create);
    await first.submit('short', confirmation: 'short');
    expect(first.error, contains('15–128'));
    await first.submit(_password, confirmation: _wrong);
    expect(first.error, 'The passphrases do not match.');
    expect(await sandbox.list().toList(), isEmpty);

    await first.submit(_password, confirmation: _password);
    final revision = first.snapshot?.revision;
    expect(revision, isNotNull);
    final bytes = await primary.readAsBytes();
    expect(utf8.decode(bytes), isNot(contains(_password)));
    expect(utf8.decode(bytes), isNot(contains('portfolios')));
    first.lock();
    expect(first.snapshot, isNull);

    final restarted = newSession();
    await _ready(restarted);
    expect(restarted.mode, VaultAccessMode.unlock);
    expect(restarted.snapshot, isNull);
    await restarted.submit(_wrong);
    expect(restarted.snapshot, isNull);
    expect(restarted.error, contains('could not be authenticated'));
    expect(restarted.error, isNot(contains(_wrong)));
    await restarted.submit(_password);
    expect(restarted.snapshot?.revision, revision);
    expect(await primary.readAsBytes(), bytes);
  });

  test('restore is explicit and only offered with a missing primary', () async {
    final first = newSession();
    await _ready(first);
    await first.submit(_password, confirmation: _password);
    final original = await primary.readAsBytes();
    await primary.rename(previous.path);
    final restarted = newSession();
    await _ready(restarted);
    expect(restarted.mode, VaultAccessMode.restore);
    expect(await primary.exists(), isFalse);
    await restarted.submit(_wrong);
    expect(restarted.snapshot, isNull);
    expect(await primary.exists(), isFalse);

    const malformed = '{broken';
    await primary.writeAsString(malformed);
    await restarted.submit(_password);
    expect(restarted.mode, VaultAccessMode.blocked);
    expect(restarted.snapshot, isNull);
    await restarted.check();
    expect(restarted.blockedReason, VaultInspection.malformed);
    expect(await primary.readAsString(), malformed);
    expect(await previous.readAsBytes(), original);

    await primary.delete();
    await restarted.check();
    expect(restarted.mode, VaultAccessMode.restore);
    await restarted.submit(_password);
    expect(restarted.snapshot?.revision, first.snapshot?.revision);
    expect(await primary.readAsBytes(), original);
    expect(await previous.readAsBytes(), original);
  });

  test(
    'legacy, malformed and non-file paths are preserved and block',
    () async {
      final session = newSession();
      await _ready(session);
      const legacy = '{"portfolios":[{"name":"Synthetic"}],"sips":[]}';
      await primary.writeAsString(legacy);
      await session.check();
      expect(session.blockedReason, VaultInspection.legacyPlaintext);
      await session.submit(_password, confirmation: _password);
      expect(await primary.readAsString(), legacy);

      await primary.delete();
      await previous.writeAsString('{broken');
      await session.check();
      expect(session.mode, VaultAccessMode.blocked);
      expect(session.blockedPrevious, isTrue);
      expect(session.blockedReason, VaultInspection.malformed);
      expect(await primary.exists(), isFalse);

      final folder = await Directory(primary.path).create();
      await session.check();
      expect(session.mode, VaultAccessMode.blocked);
      expect(session.blockedPrevious, isFalse);
      expect(session.blockedReason, VaultInspection.unreadable);
      expect(await folder.exists(), isTrue);
    },
  );

  test('a create completing after foreground loss only changes disk', () async {
    Completer<File>? delay;
    final session = newSession(resolve: () async => delay?.future ?? primary);
    await _ready(session);
    delay = Completer<File>();
    final pending = session.submit(_password, confirmation: _password);
    expect(session.busy, isTrue);
    session.setForeground(false);
    session.setForeground(true);
    expect(session.snapshot, isNull);
    expect(session.mode, isNull);
    final resolver = delay;
    delay = null;
    resolver.complete(primary);
    await pending;
    await _ready(session);
    expect(await primary.exists(), isTrue);
    expect(session.mode, VaultAccessMode.unlock);
    expect(session.snapshot, isNull);
  });
}
