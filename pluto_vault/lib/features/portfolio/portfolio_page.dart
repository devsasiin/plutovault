import 'package:flutter/material.dart';

import '../../core/theme/vault_theme.dart';

class PortfolioPage extends StatelessWidget {
  const PortfolioPage({
    super.key,
    required this.onBack,
    required this.lockButton,
  });

  final VoidCallback onBack;
  final Widget lockButton;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Portfolio'),
        leading: BackButton(onPressed: onBack),
        actions: [lockButton],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: VaultPalette.paleBlue),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 52,
                      width: 52,
                      decoration: BoxDecoration(
                        color: VaultPalette.paleBlue,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.account_balance_wallet_outlined,
                        color: VaultPalette.deepBlue,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'No holdings yet',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Portfolio transactions will appear here.',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
