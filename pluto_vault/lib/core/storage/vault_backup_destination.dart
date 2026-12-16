import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../security/vault_format.dart';
import 'vault_file_reader.dart';

const portableBackupName = 'PlutoVault-backup.pluto';

/// Writes only into a freshly created subdirectory of the selected folder.
/// Cannot replace an existing export (or the user's local vault).
Future<void> writeBackupCopy(Directory parent, Uint8List encrypted) async {
  if (encrypted.length > VaultFormat.maxFileBytes) {
    throw const VaultFileTooLarge();
  }
  final String raw;
  try {
    raw = utf8.decode(encrypted);
    final envelope = VaultFormat.parse(jsonDecode(raw));
    if (envelope.purpose != VaultFormat.backup) {
      throw const UnsupportedVaultFormat();
    }
  } on FormatException {
    throw const FormatException('Malformed portable backup.');
  }
  final directory = await parent.createTemp('pluto-backup-');
  final prefix = '${directory.path}${Platform.pathSeparator}';
  final stage = File('${prefix}backup.partial');
  var committed = false;
  try {
    await stage.writeAsBytes(encrypted, flush: true);
    if (await readVaultFile(stage) != raw) {
      throw const FileSystemException('Backup copy did not match.');
    }
    await stage.rename('$prefix$portableBackupName');
    committed = true;
  } finally {
    if (!committed) {
      try {
        if (await stage.exists()) await stage.delete();
        await directory.delete();
      } on FileSystemException {
        // Cleanup is best effort. A staged backup contains only ciphertext.
      }
    }
  }
}
