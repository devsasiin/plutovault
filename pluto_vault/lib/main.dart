import 'package:flutter/material.dart';

import 'core/storage/vault_file_service.dart';
import 'core/theme/vault_theme.dart';
import 'features/vault/vault_backup_picker.dart';
import 'features/vault/vault_gate.dart';

void main() {
  runApp(const PlutoVaultApp());
}

class PlutoVaultApp extends StatelessWidget {
  const PlutoVaultApp({
    super.key,
    this.store,
    this.backupPicker = const VaultBackupPicker(),
    this.inactivity = const Duration(minutes: 5),
  });

  final VaultFileService? store;
  final VaultBackupPicker backupPicker;
  final Duration inactivity;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pluto Vault',
      debugShowCheckedModeBanner: false,
      theme: VaultTheme.light(),
      home: VaultGate(
        key: ObjectKey(store),
        store: store,
        backupPicker: backupPicker,
        inactivity: inactivity,
      ),
    );
  }
}
