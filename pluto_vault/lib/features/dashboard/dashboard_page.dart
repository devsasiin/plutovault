import 'package:flutter/material.dart';

import '../../core/theme/vault_theme.dart';
import '../portfolio/portfolio_page.dart';

/// Exists only while the vault is unlocked. Removing this subtree also resets
/// its navigation, without retaining a protected route in a transition.
class DashboardPage extends StatefulWidget {
  const DashboardPage({
    super.key,
    required this.onLock,
    required this.onActivity,
    required this.onBackup,
    this.backupMessage,
    this.backupError = false,
  });

  final VoidCallback onLock;
  final VoidCallback onActivity;
  final VoidCallback? onBackup;
  final String? backupMessage;
  final bool backupError;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  var _portfolio = false;

  void _showPortfolio(bool show) {
    widget.onActivity();
    setState(() => _portfolio = show);
  }

  @override
  Widget build(BuildContext context) {
    final lock = IconButton(
      onPressed: widget.onLock,
      tooltip: 'Lock vault',
      icon: const Icon(Icons.lock_outline),
    );
    return PopScope(
      canPop: !_portfolio,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _portfolio) _showPortfolio(false);
      },
      child: _portfolio
          ? PortfolioPage(onBack: () => _showPortfolio(false), lockButton: lock)
          : Scaffold(
              appBar: AppBar(title: const Text('Pluto Vault'), actions: [lock]),
              body: ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: VaultPalette.navy,
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.shield_outlined,
                                  color: VaultPalette.paleBlue,
                                  size: 30,
                                ),
                                const SizedBox(height: 24),
                                Text(
                                  'Your Investments. Your Control.',
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(color: Colors.white),
                                ),
                                const SizedBox(height: 12),
                                const Row(
                                  children: [
                                    Icon(
                                      Icons.check_circle_outline,
                                      size: 18,
                                      color: VaultPalette.paleBlue,
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      'Vault unlocked',
                                      style: TextStyle(
                                        color: VaultPalette.paleBlue,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 28),
                          Text(
                            'Your space',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: () => _showPortfolio(true),
                            icon: const Icon(
                              Icons.account_balance_wallet_outlined,
                            ),
                            label: const Text('Portfolio'),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: widget.onBackup,
                            icon: const Icon(Icons.save_alt_outlined),
                            label: const Text('Export encrypted backup'),
                          ),
                          if (widget.backupMessage case final message?) ...[
                            const SizedBox(height: 16),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                message,
                                style: widget.backupError
                                    ? Theme.of(
                                        context,
                                      ).textTheme.bodyMedium?.copyWith(
                                        color: VaultPalette.error,
                                        fontWeight: FontWeight.w600,
                                      )
                                    : Theme.of(context).textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
