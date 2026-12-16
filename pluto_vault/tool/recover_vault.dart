import 'dart:io';

import 'package:pluto_vault/core/security/password_validator.dart';
import 'package:pluto_vault/core/storage/vault_recovery_service.dart';

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln(
      'Usage: dart run tool/recover_vault.dart <legacy-file> <output-directory>',
    );
    exitCode = 64;
    return;
  }
  if (!stdin.hasTerminal) {
    stderr.writeln('Run in a terminal to enter the password without echo.');
    exitCode = 64;
    return;
  }

  final source = File(args[0]);
  final output = Directory(args[1]);
  final recovery = VaultRecoveryService();
  try {
    final inspection = await recovery.inspect(source);
    if (!inspection.isRecoverable) {
      stderr.writeln(
        'Source not recoverable by this tool: ${inspection.name}.',
      );
      exitCode = 1;
      return;
    }
    stdout.writeln(
      'Detected ${inspection.name}. The original will not change.',
    );
    final password = _readPassword('New recovery export password: ');
    if (password == null || !PasswordValidator.isValid(password)) {
      stderr.writeln('Use a passphrase of 15–128 characters, not all spaces.');
      exitCode = 1;
      return;
    }
    if (_readPassword('Confirm password: ') != password) {
      stderr.writeln('Passwords do not match. No export was written.');
      exitCode = 1;
      return;
    }
    final export = await recovery.recover(
      source: source,
      outputDirectory: output,
      password: password,
    );
    stdout.writeln('Encrypted export reopened and verified: ${export.path}');
  } on VaultRecoveryException catch (error) {
    stderr.writeln(
      'Recovery failed: ${error.failure.name}. The original was not changed.',
    );
    exitCode = 1;
  } catch (_) {
    stderr.writeln('Recovery could not finish. The original was not changed.');
    exitCode = 1;
  }
}

String? _readPassword(String prompt) {
  final previousEchoMode = stdin.echoMode;
  stdin.echoMode = false;
  try {
    stdout.write(prompt);
    return stdin.readLineSync();
  } finally {
    stdin.echoMode = previousEchoMode;
    stdout.writeln();
  }
}
