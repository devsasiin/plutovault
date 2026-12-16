import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/storage/vault_backup_destination.dart';

class VaultBackupPicker {
  const VaultBackupPicker();

  Future<File?> pickBackup() async {
    // Do not ask the picker to load unbounded bytes into Dart memory. The
    // storage layer checks the file size before reading or authenticating it.
    final selection = await FilePicker.pickFiles(allowMultiple: false);
    final path = selection?.files.single.path;
    return path == null ? null : File(path);
  }

  Future<bool> saveBackup(Uint8List encrypted) async {
    if (Platform.isMacOS) {
      final directory = await FilePicker.getDirectoryPath();
      if (directory == null) return false;
      await writeBackupCopy(Directory(directory), encrypted);
      return true;
    }
    if (Platform.isIOS) {
      // The plugin first stages bytes in the app's Documents directory using
      // the supplied name. Use a fresh name, then remove that private stage.
      final random = Random.secure();
      final suffix = List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      final name = 'PlutoVault-backup-$suffix.pluto';
      final documents = await getApplicationDocumentsDirectory();
      final stage = File('${documents.path}/$name');
      await stage.create(exclusive: true);
      try {
        return await FilePicker.saveFile(fileName: name, bytes: encrypted) !=
            null;
      } finally {
        try {
          if (await stage.exists()) await stage.delete();
        } on FileSystemException {
          // An interrupted export may leave an encrypted stage. It is not a vault.
        }
      }
    }
    // Android uses ACTION_CREATE_DOCUMENT, which creates a new document rather
    // than replacing an existing namesake. No Dart filesystem path is needed.
    return await FilePicker.saveFile(
          fileName: portableBackupName,
          bytes: encrypted,
        ) !=
        null;
  }
}
