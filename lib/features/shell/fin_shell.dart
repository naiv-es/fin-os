import 'package:material_ui/material_ui.dart';
import '../../core/state/fin_os_store.dart';
import '../../core/theme/fin_theme.dart';
import '../capture/quick_capture_sheet.dart';
import '../cashflow/cashflow_screen.dart';
import '../overview/overview_screen.dart';
import '../portfolio/portfolio_screen.dart';
import '../settings/settings_screen.dart';
import '../tools/tools_screen.dart';

class FinShell extends StatefulWidget {
  const FinShell({super.key, required this.store});

  final FinOsStore store;

  @override
  State<FinShell> createState() => _FinShellState();
}

class _FinShellState extends State<FinShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        if (widget.store.isLocked) {
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.fingerprint_rounded,
                        size: 64,
                        color: FinColors.cyan,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'FinOS Locked',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Verify with Fingerprint or Face ID to access your ledger.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: FinColors.muted),
                      ),
                      const SizedBox(height: 24),
                      SizedBox(
                        height: 48,
                        child: FilledButton.icon(
                          onPressed: widget.store.unlockWithBiometrics,
                          icon: const Icon(Icons.lock_open_rounded),
                          label: const Text('Unlock FinOS'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final pages = [
          OverviewScreen(
            store: widget.store,
            onJumpToTab: (i) => setState(() => _index = i),
          ),
          CashflowScreen(store: widget.store),
          PortfolioScreen(store: widget.store),
          ToolsScreen(store: widget.store),
          SettingsScreen(store: widget.store),
        ];

        return Scaffold(
          body: SafeArea(
            child: IndexedStack(index: _index, children: pages),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => showQuickCaptureModal(context, widget.store),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Log'),
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.pie_chart_outline_rounded),
                selectedIcon: Icon(Icons.pie_chart_rounded),
                label: 'Overview',
              ),
              NavigationDestination(
                icon: Icon(Icons.account_balance_wallet_outlined),
                selectedIcon: Icon(Icons.account_balance_wallet_rounded),
                label: 'Cash',
              ),
              NavigationDestination(
                icon: Icon(Icons.trending_up_rounded),
                selectedIcon: Icon(Icons.show_chart_rounded),
                label: 'Portfolio',
              ),
              NavigationDestination(
                icon: Icon(Icons.document_scanner_outlined),
                selectedIcon: Icon(Icons.document_scanner_rounded),
                label: 'Import',
              ),
              NavigationDestination(
                icon: Icon(Icons.shield_outlined),
                selectedIcon: Icon(Icons.shield_rounded),
                label: 'Vault',
              ),
            ],
          ),
        );
      },
    );
  }
}
