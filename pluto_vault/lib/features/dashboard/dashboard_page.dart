import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/encryption/encryption_service.dart';
import '../../core/storage/vault_storage_service.dart';
import '../../data/models/vault_data.dart';
import '../portfolio/portfolio_page.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final _storage = VaultStorageService();
  final _encryption = EncryptionService();

  String _status = 'Vault not checked';
  String _details = 'Create a test vault to begin.';

  Future<void> _createVault() async {
    try {
      final vault = const VaultData(
        portfolios: [],
        sips: [],
      );

      final jsonData = jsonEncode(vault.toJson());
      final encrypted = _encryption.encrypt(jsonData);
      await _storage.saveVault(encrypted);

      final file = await _storage.getVaultFile();

      setState(() {
        _status = 'Vault Saved';
        _details = 'Encrypted Vault.pluto created.\n${file.path}';
      });
    } catch (e) {
      setState(() {
        _status = 'Create failed';
        _details = e.toString();
      });
    }
  }

  Future<void> _loadVault() async {
    try {
      final encrypted = await _storage.loadVault();

      if (encrypted == null) {
        setState(() {
          _status = 'No Vault Found';
          _details = 'Create the vault first.';
        });
        return;
      }

      final jsonString = _encryption.decrypt(encrypted);
      final data = VaultData.fromJson(
        jsonDecode(jsonString) as Map<String, dynamic>,
      );

      setState(() {
        _status = 'Vault Loaded';
        _details =
            'Portfolios: ${data.portfolios.length}\n'
            'SIPs: ${data.sips.length}\n\n'
            'Decrypted JSON:\n$jsonString';
      });
    } catch (e) {
      setState(() {
        _status = 'Load failed';
        _details = e.toString();
      });
    }
  }

  Future<void> _checkVault() async {
    final exists = await _storage.exists();
    final file = await _storage.getVaultFile();

    setState(() {
      _status = exists ? 'Vault Exists' : 'Vault Does Not Exist';
      _details = file.path;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pluto Vault'),
        centerTitle: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your Investments. Your Control.',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Phase 14 test build — encrypted local vault.',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _createVault,
            icon: const Icon(Icons.lock_outline),
            label: const Text('Create / Save Vault'),
          ),
          OutlinedButton.icon(
            onPressed: _loadVault,
            icon: const Icon(Icons.lock_open_outlined),
            label: const Text('Load / Decrypt Vault'),
          ),
          OutlinedButton.icon(
            onPressed: _checkVault,
            icon: const Icon(Icons.folder_outlined),
            label: const Text('Check Vault File'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const PortfolioPage(),
                ),
              );
            },
            icon: const Icon(Icons.account_balance_wallet_outlined),
            label: const Text('Portfolio'),
          ),
          const SizedBox(height: 24),
          Text(
            _status,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          SelectableText(_details),
        ],
      ),
    );
  }
}
