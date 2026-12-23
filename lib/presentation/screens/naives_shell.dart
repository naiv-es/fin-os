import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../mascot/naives_mascot.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import 'cash_tab.dart';
import 'crud_sheets.dart';
import 'overview_tab.dart';
import 'portfolio_tab.dart';
import 'quick_record_sheet.dart';
import 'reconcile_sheet.dart';
import 'splash_screen.dart';
import 'tools_tab.dart';

/// Main Naives Accountant v3.0 Shell:
/// - Animated 3D Splash overlay
/// - Biometric Lock Gate
/// - Header with brand lockup, Live editable USD/IDR chip, Privacy Eye `👁`, and Sumi/Washi toggle
/// - 5-slot ergonomic bottom bar with Docked Center `+` Capture Button (zero floating FAB overlaps!)
class NaivesShell extends StatefulWidget {
  const NaivesShell({super.key, required this.store});

  final NaivesStore store;

  @override
  State<NaivesShell> createState() => _NaivesShellState();
}

class _NaivesShellState extends State<NaivesShell> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.store.onAppResumed();
    }
  }

  void _showToast(String message, {VoidCallback? onUndo}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 5),
        action: onUndo != null
            ? SnackBarAction(
                label: 'Undo',
                onPressed: onUndo,
              )
            : null,
      ),
    );
  }

  void _openQuickRecord({
    TxType presetType = TxType.expense,
    LedgerTransaction? editing,
    String? targetCcId,
  }) {
    showQuickRecordSheet(
      context,
      store: widget.store,
      onToast: _showToast,
      presetType: presetType,
      editing: editing,
      targetCcId: targetCcId,
    );
  }

  void _checkDeepLink() {
    final link = widget.store.consumePendingDeepLink();
    if (link == null || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (link.startsWith('pay_cc:')) {
        final ccId = link.substring('pay_cc:'.length);
        _openQuickRecord(presetType: TxType.ccPayment, targetCcId: ccId);
      } else if (link.startsWith('reconcile:')) {
        final accId = link.substring('reconcile:'.length);
        showReconcileSheet(
          context,
          store: widget.store,
          accountId: accId,
          onToast: _showToast,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final st = widget.store;
        final c = NaivesColors.of(context);

        if (!st.ready) {
          return Scaffold(
            backgroundColor: c.canvas,
            body: Center(
              child: CircularProgressIndicator(color: c.sage),
            ),
          );
        }

        if (st.showSplash) {
          return NaivesSplashScreen(
            persona: st.activeMascotPersona,
            onEnter: st.dismissSplash,
          );
        }

        if (st.locked) {
          return Scaffold(
            backgroundColor: c.canvas,
            body: WashiPaperGrain(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      NaivesMascot(
                        mood: MascotMood.vaultZen,
                        persona: st.activeMascotPersona,
                        size: 92,
                        preferLineSticker: st.settings.preferLineSticker,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'naives accountant',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Biometric lock enabled',
                        style: TextStyle(fontSize: 12.5, color: c.ink2),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: 220,
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: () => st.unlockBiometric(),
                          icon: const Icon(Icons.fingerprint_rounded),
                          label: const Text(
                            'Unlock Books',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.sage,
                            foregroundColor: const Color(0xFF101412),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        _checkDeepLink();

        final Widget bodyTab = switch (st.tabIndex) {
          0 => OverviewTab(
              store: st,
              onToast: _showToast,
              onOpenQuickRecord: ({
                TxType presetType = TxType.expense,
                String? targetCcId,
              }) =>
                  _openQuickRecord(
                presetType: presetType,
                targetCcId: targetCcId,
              ),
            ),
          1 => CashTab(
              store: st,
              onToast: _showToast,
              onOpenQuickRecord: _openQuickRecord,
            ),
          2 => PortfolioTab(store: st, onToast: _showToast),
          _ => ToolsTab(
              store: st,
              onToast: _showToast,
              onOpenQuickRecord: ({TxType presetType = TxType.expense}) =>
                  _openQuickRecord(presetType: presetType),
            ),
        };

        return Scaffold(
          backgroundColor: c.canvas,
          body: WashiPaperGrain(
            child: Column(
              children: [
                // Header
                Container(
                  color: c.barBg,
                  child: SafeArea(
                    bottom: false,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: c.border)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: st.openSplash,
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF14161A),
                                        border:
                                            Border.all(color: c.borderStrong),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: NaivesMascot(
                                        mood: MascotMood.appIcon,
                                        persona: st.activeMascotPersona,
                                        size: 34,
                                        preferLineSticker: false,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'naives accountant',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.3,
                                            color: c.ink,
                                          ),
                                        ),
                                        Text(
                                          'We trace every rupiah',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: c.ink2,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          _HeaderChip(
                            label:
                                'USD ${IdrFormatters.formatInt(st.settings.usdIdr)}',
                            trailingIcon: Icons.edit_outlined,
                            onTap: () => showFxRateSheet(
                              context,
                              store: st,
                              onToast: _showToast,
                            ),
                          ),
                          const SizedBox(width: 5),
                          _HeaderChip(
                            icon: st.settings.privacyMode
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            tooltip: 'Toggle Privacy Mask',
                            onTap: () {
                              HapticFeedback.selectionClick();
                              st.togglePrivacy();
                            },
                          ),
                          const SizedBox(width: 5),
                          _HeaderChip(
                            icon: st.settings.isSumiDark
                                ? Icons.light_mode_outlined
                                : Icons.dark_mode_outlined,
                            tooltip: 'Toggle Sumi Dark / Washi Light',
                            onTap: () {
                              HapticFeedback.selectionClick();
                              st.toggleTheme();
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Active Tab Body
                Expanded(child: bodyTab),
              ],
            ),
          ),

          // Ergonomic 5-Slot Bottom Bar with Docked Center (+) — ZERO Floating FAB Overlaps!
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              color: c.barBg,
              border: Border(top: BorderSide(color: c.border)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: SizedBox(
                  height: 52,
                  child: Row(
                    children: [
                      _NavSlot(
                        icon: Icons.pie_chart_outline_rounded,
                        label: 'Overview',
                        active: st.tabIndex == 0,
                        onTap: () => st.setTab(0),
                      ),
                      _NavSlot(
                        icon: Icons.credit_card_rounded,
                        label: 'Cash',
                        active: st.tabIndex == 1,
                        onTap: () => st.setTab(1),
                      ),
                      Expanded(
                        child: Center(
                          heightFactor: 1.0,
                          child: Semantics(
                            button: true,
                            label: 'Quick Record',
                            child: Material(
                              color: c.sage,
                              borderRadius: BorderRadius.circular(16),
                              elevation: 0,
                              child: InkWell(
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  _openQuickRecord();
                                },
                                borderRadius: BorderRadius.circular(16),
                                child: const SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: Icon(
                                    Icons.add_rounded,
                                    size: 28,
                                    color: Color(0xFF101412),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      _NavSlot(
                        icon: Icons.trending_up_rounded,
                        label: 'Portfolio',
                        active: st.tabIndex == 2,
                        onTap: () => st.setTab(2),
                      ),
                      _NavSlot(
                        icon: Icons.shield_outlined,
                        label: 'Tools',
                        active: st.tabIndex == 3,
                        onTap: () => st.setTab(3),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HeaderChip extends StatelessWidget {
  const _HeaderChip({
    this.label,
    this.icon,
    this.trailingIcon,
    required this.onTap,
    this.tooltip,
  });

  final String? label;
  final IconData? icon;
  final IconData? trailingIcon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final child = Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          height: 31,
          padding: EdgeInsets.symmetric(horizontal: label != null ? 9 : 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) Icon(icon, size: 15, color: c.ink),
              if (label != null)
                Text(
                  label!,
                  style: NaivesTheme.tabular(
                    context,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              if (trailingIcon != null) ...[
                const SizedBox(width: 4),
                Icon(trailingIcon, size: 12, color: c.ink2),
              ],
            ],
          ),
        ),
      ),
    );
    return tooltip != null ? Tooltip(message: tooltip!, child: child) : child;
  }
}

class _NavSlot extends StatelessWidget {
  const _NavSlot({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final color = active ? c.sage : c.ink3;
    return Expanded(
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 48,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: active ? 18 : 0,
                height: 2.5,
                margin: const EdgeInsets.only(bottom: 3),
                decoration: BoxDecoration(
                  color: c.sage,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Icon(icon, size: 20, color: color),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
