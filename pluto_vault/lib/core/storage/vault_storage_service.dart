import 'dart:io';
import 'package:path_provider/path_provider.dart';


class VaultStorageService {
  Future<File> getVaultFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/Vault.pluto');
  }

  Future<bool> exists() async {
    final file = await getVaultFile();
    return file.exists();
  }

  Future<void> saveVault(String encryptedData) async {
    final file = await getVaultFile();
    await file.writeAsString(encryptedData, flush: true);
  }

  Future<String?> loadVault() async {
    final file = await getVaultFile();
    if (!await file.exists()) { return null; }
    return file.readAsString();
  }
}
