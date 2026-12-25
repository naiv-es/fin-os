import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../mascot/naives_mascot.dart';
import '../motion/naives_motion.dart';
import '../state/naives_store.dart';
import '../theme/kakeibo_canvas.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../theme/web_safe_area.dart';
import '../widgets/kakeibo_pickers.dart';
import '../widgets/naives_wordmark.dart';
import 'cash_tab.dart';
import 'crud_sheets.dart';
import 'overview_tab.dart';
import 'portfolio_tab.dart';
import 'quick_record_sheet.dart';
import 'reconcile_sheet.dart';
import 'splash_screen.dart';
import 'tools_tab.dart';

/// Main Naives Accountant v5.5 "Tokyo Kakeibo" Shell:
/// - `KakeiboCanvas` with Washi dot-grid + kozo grain / Sumi lens-tinted ambient wash
/// - Fixed `56dp` header extending edge-to-edge behind Dynamic Island (`barBg`)
/// - 5-slot ergonomic bottom dock extending edge-to-edge behind Home Indicator (`barBg`)
class NaivesShell extends StatefulWidget {
  const NaivesShell({super.key, required this.store});

  final NaivesStore store;

  @override
  State<NaivesShell> createState() => _NaivesShellState();
}

class _NaivesShellState extends State<NaivesShell> with WidgetsBindingObserver {
  WebSafeAreaInsets _webInsets = readWebSafeAreaInsets();
  final List<Timer> _webInsetTimers = [];
  final List<bool> _mountedTabs = [true, false, false, false];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (kIsWeb) {
      for (final ms in const [300, 900]) {
        _webInsetTimers.add(
          Timer(Duration(milliseconds: ms), _refreshWebInsets),
        );
      }
    }
  }

  @override
  void dispose() {
    for (final t in _webInsetTimers) {
      t.cancel();
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _refreshWebInsets() {
    if (!kIsWeb || !mounted) return;
    final next = readWebSafeAreaInsets();
    if (next != _webInsets) {
      setState(() => _webInsets = next);
    }
  }

  @override
  void didChangeMetrics() {
    if (kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _refreshWebInsets());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (kIsWeb) _refreshWebInsets();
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

  Future<void> _openQuickRecord({
    TxType presetType = TxType.expense,
    LedgerTransaction? editing,
    String? targetCcId,
    String? targetLoanId,
    bool autoLaunchOcr = false,
  }) async {
    if (widget.store.isReadOnlyPartnerView && editing == null) {
      _showToast(widget.store.partnerReadOnlyMessage);
      return;
    }
    if (editing != null && !widget.store.canEditTransaction(editing)) {
      _showToast(widget.store.partnerReadOnlyMessage);
      return;
    }
    if (editing == null && widget.store.writableAccounts.isEmpty) {
      await widget.store.ensureOwnCashPoolIfNeeded();
      if (!mounted) return;
    }
    showQuickRecordSheet(
      context,
      store: widget.store,
      onToast: _showToast,
      presetType: presetType,
      editing: editing,
      targetCcId: targetCcId,
      targetLoanId: targetLoanId,
      autoLaunchOcr: autoLaunchOcr,
    );
  }

  void _openFabSpeedMenu() {
    final st = widget.store;
    if (st.isReadOnlyPartnerView) {
      _showToast(st.partnerReadOnlyMessage);
      return;
    }
    final c = NaivesColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Material(
            key: const ValueKey('fab_speed_menu'),
            color: c.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: c.borderStrong),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Quick Actions',
                    style: NaivesTypography.display(
                      ctx,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final act in [
                    (
                      Icons.document_scanner_outlined,
                      'Scan Receipt (OCR)',
                      'Auto-fill merchant & amount from photo',
                      c.sage,
                      () => _openQuickRecord(autoLaunchOcr: true),
                    ),
                    (
                      Icons.south_west_rounded,
                      'Log Income',
                      'Salary, freelance, dividend, or yield',
                      c.sage,
                      () => _openQuickRecord(presetType: TxType.income),
                    ),
                    (
                      Icons.favorite_outline_rounded,
                      'Spouse Transfer',
                      'Net Rp 0 in Consolidated Household view',
                      c.indigo,
                      () => _openQuickRecord(presetType: TxType.spouseTransfer),
                    ),
                    (
                      Icons.credit_card_outlined,
                      'Pay Card / Loan',
                      'Settle CC bill or split P+I installment',
                      c.ochre,
                      () => _openQuickRecord(presetType: TxType.ccPayment),
                    ),
                  ])
                    ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      leading: Icon(act.$1, color: act.$4, size: 20),
                      title: Text(
                        act.$2,
                        style: NaivesTypography.uiText(
                          ctx,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        act.$3,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.uiText(
                          ctx,
                          fontSize: 10.5,
                          color: c.ink2,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        act.$5();
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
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
      } else if (link.startsWith('pay_loan:')) {
        final loanId = link.substring('pay_loan:'.length);
        _openQuickRecord(presetType: TxType.loanPayment, targetLoanId: loanId);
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

  Color _lensAccent(NaivesColors c, NaivesStore st) {
    if (st.activeLens == HouseholdLens.household) return c.indigo;
    return st.activeMascotPersona == MascotPersona.marshella
        ? c.sakura
        : c.sage;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final st = widget.store;
        final c = NaivesColors.of(context);
        final lensAccent = _lensAccent(c, st);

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
            body: KakeiboCanvas(
              ambientTint: lensAccent,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      NaivesMascot(
                        mood: MascotMood.vaultZen,
                        persona: st.activeMascotPersona,
                        size: 96,
                        preferLineSticker: st.settings.preferLineSticker,
                      ),
                      const SizedBox(height: 14),
                      const NaivesWordmark(
                        fontSize: 22,
                        showSeal: true,
                        sealGlyph: '印',
                        centered: true,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Biometric lock enabled',
                        style: NaivesTypography.uiText(
                          context,
                          fontSize: 12.5,
                          color: c.ink2,
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: 224,
                        height: 50,
                        child: ElevatedButton.icon(
                          onPressed: () => st.unlockBiometric(),
                          icon: const Icon(Icons.fingerprint_rounded),
                          label: Text(
                            'Unlock Books',
                            style: NaivesTypography.uiText(
                              context,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: c.onPrimary,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.sage,
                            foregroundColor: c.onPrimary,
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

        final safeTab = st.tabIndex.clamp(0, 3);
        _mountedTabs[safeTab] = true;

        final Widget bodyTab = IndexedStack(
          index: safeTab,
          children: [
            _mountedTabs[0]
                ? OverviewTab(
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
                    onOpenLoanPayment: (loanId) => _openQuickRecord(
                      presetType: TxType.loanPayment,
                      targetLoanId: loanId,
                    ),
                  )
                : const SizedBox.shrink(),
            _mountedTabs[1]
                ? CashTab(
                    store: st,
                    onToast: _showToast,
                    onOpenQuickRecord: _openQuickRecord,
                  )
                : const SizedBox.shrink(),
            _mountedTabs[2]
                ? PortfolioTab(store: st, onToast: _showToast)
                : const SizedBox.shrink(),
            _mountedTabs[3]
                ? ToolsTab(
                    store: st,
                    onToast: _showToast,
                    onOpenQuickRecord: ({TxType presetType = TxType.expense}) =>
                        _openQuickRecord(presetType: presetType),
                  )
                : const SizedBox.shrink(),
          ],
        );

        final mediaPad = MediaQuery.paddingOf(context);
        final effectiveTop = math.max(mediaPad.top, _webInsets.top);
        var effectiveBottom = math.max(mediaPad.bottom, _webInsets.bottom);
        if (_webInsets.isIosStandalone &&
            effectiveBottom == 0 &&
            _webInsets.screenH >= 800) {
          effectiveBottom = 20.0;
        }

        return Scaffold(
          backgroundColor: c.canvas,
          body: KakeiboCanvas(
            ambientTint: lensAccent,
            child: Column(
              children: [
                // Fixed 56dp Minimalist Header (background extends behind Dynamic Island)
                Container(
                  color: c.barBg,
                  padding: EdgeInsets.only(top: effectiveTop),
                  child: Container(
                    height: 56,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: c.border)),
                    ),
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap: st.openSplash,
                          onLongPress: () async {
                            HapticFeedback.mediumImpact();
                            final report = await st.syncHouseholdNow();
                            if (!mounted) return;
                            _showToast(
                              report.errorMessage == null && report.failedOps == 0
                                  ? 'Household synced (${st.pendingOpsCount} pending)'
                                  : (report.errorMessage ?? 'Sync pending (${report.failedOps} failed)'),
                            );
                          },
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: c.elevated,
                                    border: Border.all(
                                      color: lensAccent.withValues(alpha: 0.55),
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: NaivesLensAvatar(
                                    persona: st.activeMascotPersona,
                                    size: 34,
                                  ),
                                ),
                              ),
                              Positioned(
                                right: -2,
                                bottom: -2,
                                child: ValueListenableBuilder<SyncBadgeState>(
                                  valueListenable: st.syncBadgeNotifier,
                                  builder: (ctx, badge, _) {
                                    if (!badge.enabled) {
                                      return const SizedBox.shrink();
                                    }
                                    final dotColor = badge.failedOps > 0
                                        ? c.vermilion
                                        : badge.pendingOps > 0
                                            ? c.ochre
                                            : c.sage;
                                    return Container(
                                      key: const ValueKey('header_sync_dot'),
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: dotColor,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: c.barBg,
                                          width: 1.4,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: LensDropdownPill(
                              activeLens: st.activeLens,
                              selfName: st.identity.selfName,
                              partnerName: st.identity.partnerName,
                              onChanged: st.setLens,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _FxHeaderPill(
                          usdIdr: st.settings.usdIdr,
                          onTap: () => showFxRateSheet(
                            context,
                            store: st,
                            onToast: _showToast,
                          ),
                        ),
                        const SizedBox(width: 2),
                        _HeaderIconBtn(
                          icon: st.settings.privacyMode
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          tooltip: 'Toggle Privacy Mask',
                          active: st.settings.privacyMode,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            st.togglePrivacy();
                          },
                        ),
                        _HeaderIconBtn(
                          icon: st.settings.isSumiDark
                              ? Icons.light_mode_outlined
                              : Icons.contrast_rounded,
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

                // Active Tab Body
                Expanded(child: bodyTab),
              ],
            ),
          ),

          // Ergonomic 5-Slot Bottom Navigation Dock (extends behind Home Indicator)
          bottomNavigationBar: Container(
            padding: EdgeInsets.only(bottom: effectiveBottom),
            decoration: BoxDecoration(
              color: c.barBg,
              border: Border(top: BorderSide(color: c.border)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: SizedBox(
                height: 52,
                child: Row(
                  children: [
                    _NavSlot(
                      icon: Icons.donut_large_outlined,
                      label: 'Overview',
                      active: st.tabIndex == 0,
                      accent: lensAccent,
                      onTap: () => st.setTab(0),
                    ),
                    _NavSlot(
                      icon: Icons.account_balance_wallet_outlined,
                      label: 'Cash',
                      active: st.tabIndex == 1,
                      accent: lensAccent,
                      onTap: () => st.setTab(1),
                    ),
                    Expanded(
                      child: Center(
                        heightFactor: 1.0,
                        child: Semantics(
                          button: true,
                          label: st.isReadOnlyPartnerView
                              ? 'Quick Record locked (read-only partner view)'
                              : 'Quick Record',
                          child: KakeiboPressScale(
                            scale: 0.94,
                            onTap: () => _openQuickRecord(),
                            onLongPress: _openFabSpeedMenu,
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: st.isReadOnlyPartnerView
                                    ? c.elevated
                                    : c.sage,
                                borderRadius: BorderRadius.circular(15),
                                border: st.isReadOnlyPartnerView
                                    ? Border.all(
                                        color: c.sakura.withValues(alpha: 0.55),
                                      )
                                    : null,
                                boxShadow: st.isReadOnlyPartnerView
                                    ? null
                                    : [
                                        BoxShadow(
                                          color: c.sage.withValues(alpha: 0.25),
                                          blurRadius: 10,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                              ),
                              child: Icon(
                                st.isReadOnlyPartnerView
                                    ? Icons.lock_outline_rounded
                                    : Icons.add_rounded,
                                size: st.isReadOnlyPartnerView ? 22 : 26,
                                color: st.isReadOnlyPartnerView
                                    ? c.sakura
                                    : c.onPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    _NavSlot(
                      icon: Icons.show_chart_rounded,
                      label: 'Portfolio',
                      active: st.tabIndex == 2,
                      accent: lensAccent,
                      onTap: () => st.setTab(2),
                    ),
                    _NavSlot(
                      icon: Icons.tune_rounded,
                      label: 'Tools',
                      active: st.tabIndex == 3,
                      accent: lensAccent,
                      onTap: () => st.setTab(3),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FxHeaderPill extends StatelessWidget {
  const _FxHeaderPill({
    required this.usdIdr,
    required this.onTap,
  });

  final int usdIdr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return KakeiboPressScale(
      onTap: onTap,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'USD ${IdrFormatters.formatInt(usdIdr)}',
              style: NaivesTypography.money(
                context,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: c.ink,
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.keyboard_arrow_down_rounded, size: 14, color: c.ink2),
          ],
        ),
      ),
    );
  }
}

class _HeaderIconBtn extends StatelessWidget {
  const _HeaderIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Icon(
              icon,
              size: 19,
              color: active ? c.sage : c.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _NavSlot extends StatelessWidget {
  const _NavSlot({
    required this.icon,
    required this.label,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final color = active ? accent : c.ink3;
    return Expanded(
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 50,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: NaivesMotion.fast,
                curve: NaivesMotion.curve,
                width: active ? 20 : 0,
                height: 2.5,
                margin: const EdgeInsets.only(bottom: 3),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Icon(icon, size: 21, color: color),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NaivesTypography.uiText(
                  context,
                  fontSize: 10,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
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
