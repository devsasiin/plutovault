import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'vault_file_service.dart';

/// Resolves the primary path in the app sandbox.
class VaultStorageService {
  static const String vaultFileName = 'Vault.pluto';

  Future<File> getVaultFile() async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}${Platform.pathSeparator}$vaultFileName');
  }

  VaultFileService primaryStore() =>
      VaultFileService(resolvePrimary: getVaultFile);
}
