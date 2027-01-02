import 'package:material_ui/material_ui.dart';

import '../../domain/daily_mastery_engine.dart';
import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../../domain/wib_clock.dart';
import '../mascot/naives_mascot.dart';
import '../motion/naives_motion.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../widgets/household_lens_switcher.dart';
import '../widgets/idr_input_formatter.dart';
import '../widgets/ios_pwa_install_hint.dart';
import '../widgets/kakeibo_pickers.dart';
import '../widgets/naives_charts.dart';
import '../widgets/naives_wordmark.dart';
import 'mastery_sheets.dart';
import 'quick_record_sheet.dart';

/// Tab 1: Overview — Tokyo Kakeibo Craft (v5.5 Audit Redesign):
/// - Partner read-only banner when viewing partner's ledger
/// - Truthful Health & Grade *Hanko* Ribbon (no fake `'D'` pre-payday, real alert causes)
/// - Mathematically exact Net Worth Ledger Card (FIRE vs Full Family KPI strips, tappable,
///   lens-consistent sparkline reconstructed from transactions when needed)
/// - Guarded 4-Action Utility Bar (`OCR | Move | Pay CC | Close`)
/// - Budget-aware Safe-to-Spend Today + 50/30/20 + lens-filtered tappable Upcoming Bills
/// - Complete Monthly Kakeibo cashflow breakdown (Economic Surplus, Principal, Net Invested,
///   CapEx, Free Cash Flow) + editable `Cap ✎` + interactive 6-month bars
/// - Spending Breakdown Ring with `"View <cat> in Ledger →"` drill-down & top 2 MoM drift callouts
/// - Tappable FIRE Progress card → Wealth Balance Sheet
class OverviewTab extends StatelessWidget {
  const OverviewTab({
    super.key,
    required this.store,
    required this.onToast,
    required this.onOpenQuickRecord,
    this.onOpenLoanPayment,
    this.scrollController,
    this.onRefresh,
    this.onLaunchOcr,
    this.onEditTransaction,
  });

  final NaivesStore store;
  final ToastCallback onToast;
  final void Function({TxType presetType, String? targetCcId}) onOpenQuickRecord;
  final ValueChanged<String>? onOpenLoanPayment;
  final ScrollController? scrollController;
  final Future<void> Function()? onRefresh;
  final VoidCallback? onLaunchOcr;
  final ValueChanged<LedgerTransaction>? onEditTransaction;

  Future<void> _showBudgetCapDialog(BuildContext context) async {
    if (store.isReadOnlyPartnerView) {
      onToast(store.partnerReadOnlyMessage);
      return;
    }
    final ctrl = TextEditingController(
      text: store.settings.coreMonthlyBudgetIdr > 0
          ? IdrFormatters.formatInt(store.settings.coreMonthlyBudgetIdr)
          : '',
    );
    final updated = await showKakeiboModalSheet<int>(
      context: context,
      title: 'Core Monthly Budget Cap',
      subtitle: 'Drives Safe-to-Spend & Core Living Pace',
      onDispose: ctrl.dispose,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            inputFormatters: [IdrThousandsInputFormatter()],
            decoration: const InputDecoration(
              labelText: 'Monthly Cap (Rp)',
              prefixText: 'Rp ',
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  onPressed: () {
                    final v = IdrFormatters.readFormattedInt(ctrl.text);
                    Navigator.of(ctx).pop(v);
                  },
                  child: const Text('Save Cap'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (updated != null && updated > 0) {
      await store.setCoreMonthlyBudget(updated);
      onToast('Updated monthly budget cap to ${IdrFormatters.formatRp(updated)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final comp = store.computed;
    final masked = store.settings.privacyMode;
    final pendingCount = store.activePendingCaptures.length;
    final palette = c.isDark
        ? InteractiveDonutChart.darkPalette
        : InteractiveDonutChart.palette;

    final daysTotal = WibClock.daysInMonth(store.selectedYm);
    final dom = store.selectedYm == store.clock.currentYm()
        ? store.clock.dayOfMonth()
        : daysTotal;
    final monthElapsedPct = ((dom / daysTotal) * 100).round().clamp(1, 100);
    final coreCap = store.settings.coreMonthlyBudgetIdr > 0
        ? store.settings.coreMonthlyBudgetIdr
        : 1;
    final budgetUsedPct =
        ((comp.coreExpenseIdr / coreCap) * 100).round().clamp(0, 999);
    final onPace = budgetUsedPct <= monthElapsedPct + 5;

    final health = DailyMasteryEngine.evaluateOverviewHealth(
      computed: comp,
      actorName: store.effectiveActorName,
      isBudgetOverPace: !onPace && comp.coreExpenseIdr > 0,
      formatCompactRp: (v) => IdrFormatters.formatCompactRp(v, masked: masked),
      formatBpsPercent: IdrFormatters.formatBpsPercent,
    );

    final isFamilyMode = store.showFullFamilyNetWorth;
    final activeNw = isFamilyMode
        ? comp.totalFamilyNetWorthIdr
        : comp.investableNetWorthIdr;

    final trendPointsRaw = store.netWorthTrend(isFamilyMode);
    final sparkPoints = [
      for (final p in trendPointsRaw)
        SparklinePoint(label: p.label, valueIdr: p.valueIdr),
    ];
    final firstNw = sparkPoints.isNotEmpty ? sparkPoints.first.valueIdr : activeNw;
    final growthPct =
        firstNw > 0 ? (((activeNw / firstNw) - 1.0) * 100.0) : 0.0;

    final history = store.cashflowHistory6m;
    final barMonths = [
      for (final m in history)
        CashflowMonthBarData(
          label: m.label,
          incomeIdr: m.incomeIdr,
          expenseIdr: m.expenseIdr,
          investedIdr: m.investedIdr,
          periodYm: m.periodYm,
          isCurrent: m.isCurrent,
        ),
    ];

    final catEntries = comp.categorySpendIdr.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final donutSlices = List.generate(catEntries.length, (i) {
      final e = catEntries[i];
      final cat = store.categoryById(e.key);
      return DonutSlice(
        key: e.key,
        label: '${cat.emoticon} ${cat.name}',
        valueIdr: e.value,
        color: palette[i % palette.length],
      );
    });

    final lockedPeriods = {
      for (final mc in store.snapshot.monthlyClosings)
        if (mc.isLocked) mc.periodYm,
    };

    final lensAccent = store.activeLens == HouseholdLens.household
        ? c.indigo
        : store.activeMascotPersona == MascotPersona.marshella
            ? c.sakura
            : c.sage;
    final lensPillLabel = switch (store.activeLens) {
      HouseholdLens.me => store.identity.selfName,
      HouseholdLens.partner => store.identity.partnerName,
      HouseholdLens.household => 'Household',
    };

    final showModeToggle = comp.fixedAssetsIdr > 0 ||
        comp.netFixedAssetEquityIdr != 0 ||
        comp.longTermDebtIdr > 0 ||
        comp.assetBackedDebtIdr > 0 ||
        isFamilyMode;

    final extraInvestableDebt =
        comp.unsecuredLongTermDebtIdr + comp.underwaterAssetDebtIdr;

    final scrollView = ListView(
      controller: scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 100),
      children: [
        const IosPwaInstallHint(),
        if (store.isReadOnlyPartnerView) ...[
          PartnerReadOnlyBanner(
            partnerName: store.identity.partnerName,
            selfName: store.identity.selfName,
            onSwitchToMe: () => store.setLens(HouseholdLens.me),
            onSwitchToHousehold: () => store.setLens(HouseholdLens.household),
          ),
          const SizedBox(height: 8),
        ],

          // 1. Truthful Greeting & Grade Ribbon
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              children: [
                HankoSeal(
                  glyph: health.gradeGlyph,
                  size: 32,
                  color: health.isAlert ? c.vermilion : c.sage,
                  borderWidth: 1.4,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        health.headline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.display(
                          context,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        health.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.uiText(
                          context,
                          fontSize: 11,
                          color: health.isAlert ? c.vermilion : c.ink2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                NaivesMascot(
                  mood: health.isAlert
                      ? MascotMood.cashAlert
                      : MascotMood.overviewCalm,
                  persona: store.activeMascotPersona,
                  size: 54,
                  enableFloat: true,
                  preferLineSticker: store.settings.preferLineSticker,
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),
          Container(
            key: const ValueKey('overview_period_bar'),
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          'ACTIVE PERIOD',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.9,
                            color: c.ink2,
                          ),
                        ),
                      ),
                      if (store.selectedYm != store.clock.currentYm()) ...[
                        const SizedBox(width: 6),
                        InkWell(
                          key: const ValueKey('overview_jump_today_btn'),
                          onTap: () =>
                              store.setSelectedYm(store.clock.currentYm()),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: c.sageBg,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: c.sage.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              'Today',
                              style: NaivesTypography.uiText(
                                context,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: c.sage,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                MonthDropdownPill(
                  selectedYm: store.selectedYm,
                  currentYm: store.clock.currentYm(),
                  lockedPeriods: lockedPeriods,
                  onSelectedYm: store.setSelectedYm,
                  onShiftMonth: store.shiftMonth,
                ),
              ],
            ),
          ),

          if (pendingCount > 0) ...[
            const SizedBox(height: 10),
            NaivesSemanticCard(
              stripColor: c.ochre,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              onTap: () {
                store.setTab(3);
                store.setToolsSub(1);
              },
              child: Row(
                children: [
                  Icon(Icons.inbox_outlined, size: 18, color: c.ochre),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      '$pendingCount pending capture${pendingCount == 1 ? '' : 's'} ready to approve',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.ink3, size: 18),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),

          // 2. Unified Net Worth Ledger Card (mathematically exact KPI strips + lens-consistent sparkline)
          NaivesSemanticCard(
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              isFamilyMode
                                  ? 'TOTAL FAMILY NET WORTH'
                                  : 'INVESTABLE NET WORTH',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NaivesTypography.uiText(
                                context,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.75,
                                color: c.ink2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          NaivesPill(
                            text: lensPillLabel,
                            color: lensAccent,
                            background: lensAccent.withValues(alpha: 0.12),
                          ),
                        ],
                      ),
                    ),
                    if (store.canCloseOrSnapshotInCurrentLens) ...[
                      const SizedBox(width: 8),
                      KakeiboPressScale(
                        onTap: () async {
                          try {
                            await store.stampSnapshotUnlocked();
                            onToast(
                              'Household snapshot saved (${IdrFormatters.formatCompactRp(comp.investableNetWorthIdr)})',
                            );
                          } on StateError catch (e) {
                            onToast(e.message);
                          }
                        },
                        child: Text(
                          '+ Snapshot',
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: c.sage,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: KakeiboRollingMoney(
                    valueIdr: activeNw,
                    masked: masked,
                    style: NaivesTypography.money(
                      context,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.9,
                      color: activeNw >= 0 ? c.ink : c.vermilion,
                    ),
                  ),
                ),
                if (showModeToggle) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      GestureDetector(
                        onTap: () => store.setShowFullFamilyNetWorth(false),
                        child: NaivesPill(
                          text: '🔥 FIRE',
                          color: !isFamilyMode ? c.sage : c.ink2,
                          background: !isFamilyMode ? c.sageBg : c.elevated,
                        ),
                      ),
                      GestureDetector(
                        onTap: () => store.setShowFullFamilyNetWorth(true),
                        child: NaivesPill(
                          text:
                              '🏡 Family (${IdrFormatters.formatCompactRp(comp.netFixedAssetEquityIdr, masked: masked, showPlus: true)})',
                          color: isFamilyMode ? c.indigo : c.ink2,
                          background: isFamilyMode ? c.indigoBg : c.elevated,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                Divider(height: 1, thickness: 1, color: c.border),
                const SizedBox(height: 11),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          store.setTab(1);
                          store.setCashSub(0);
                        },
                        child: _FlatKpiCol(
                          label: 'Liquid',
                          value: IdrFormatters.formatCompactRp(
                            comp.liquidCashIdr,
                            masked: masked,
                          ),
                          valueColor: c.sage,
                        ),
                      ),
                    ),
                    Container(width: 1, height: 32, color: c.border),
                    if (isFamilyMode) ...[
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            store.setTab(2);
                            store.setWealthSub(2);
                          },
                          child: Padding(
                            padding: const EdgeInsets.only(left: 10),
                            child: _FlatKpiCol(
                              label: 'Invest + Fixed',
                              value: IdrFormatters.formatCompactRp(
                                comp.portfolioTotalIdr + comp.fixedAssetsIdr,
                                masked: masked,
                              ),
                              valueColor: c.indigo,
                            ),
                          ),
                        ),
                      ),
                      Container(width: 1, height: 32, color: c.border),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            store.setTab(1);
                            store.setCashSub(0);
                          },
                          child: Padding(
                            padding: const EdgeInsets.only(left: 10),
                            child: _FlatKpiCol(
                              label: 'All Debt',
                              value: comp.totalAllLiabilitiesIdr > 0
                                  ? IdrFormatters.formatCompactRp(
                                      -comp.totalAllLiabilitiesIdr,
                                      masked: masked,
                                    )
                                  : IdrFormatters.formatCompactRp(
                                      0,
                                      masked: masked,
                                    ),
                              valueColor: c.vermilion,
                            ),
                          ),
                        ),
                      ),
                    ] else ...[
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            store.setTab(1);
                            store.setCashSub(0);
                          },
                          child: Padding(
                            padding: const EdgeInsets.only(left: 10),
                            child: _FlatKpiCol(
                              label: extraInvestableDebt > 0
                                  ? 'FIRE Debt'
                                  : 'Short Debt',
                              value: comp.totalInvestableLiabilitiesIdr > 0
                                  ? IdrFormatters.formatCompactRp(
                                      -comp.totalInvestableLiabilitiesIdr,
                                      masked: masked,
                                    )
                                  : IdrFormatters.formatCompactRp(
                                      0,
                                      masked: masked,
                                    ),
                              valueColor: c.vermilion,
                            ),
                          ),
                        ),
                      ),
                      Container(width: 1, height: 32, color: c.border),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            store.setTab(2);
                            store.setWealthSub(1);
                          },
                          child: Padding(
                            padding: const EdgeInsets.only(left: 10),
                            child: _FlatKpiCol(
                              label: 'Portfolio',
                              value: IdrFormatters.formatCompactRp(
                                comp.portfolioTotalIdr,
                                masked: masked,
                              ),
                              valueColor: c.indigo,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isFamilyMode
                            ? 'Fixed Fair Value ${IdrFormatters.formatCompactRp(comp.fixedAssetsIdr, masked: masked)} • Loans ${IdrFormatters.formatCompactRp(comp.assetBackedDebtIdr + comp.unsecuredLongTermDebtIdr, masked: masked)}'
                            : (comp.fixedAssetsIdr > 0
                                ? 'Excl. Fixed ${IdrFormatters.formatCompactRp(comp.fixedAssetsIdr, masked: masked)}'
                                : (extraInvestableDebt > 0
                                    ? 'Incl. LT/underwater debt'
                                    : 'Liquid + Portfolio − Debt')),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.uiText(
                          context,
                          fontSize: 10.5,
                          color: c.ink3,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      IdrFormatters.formatPercent(growthPct, showPlus: true),
                      style: NaivesTypography.money(
                        context,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: growthPct >= 0 ? c.sage : c.vermilion,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                NetWorthSparklineChart(
                  points: sparkPoints,
                  masked: masked,
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // 3. Compact 4-Action Utility Bar (guarded in partner read-only view)
          Row(
            children: [
              _QuickPill(
                icon: Icons.document_scanner_outlined,
                label: 'OCR',
                muted: store.isReadOnlyPartnerView,
                onTap: () {
                  if (store.isReadOnlyPartnerView) {
                    onToast(store.partnerReadOnlyMessage);
                  } else if (onLaunchOcr != null) {
                    onLaunchOcr!();
                  } else {
                    store.setTab(3);
                    store.setToolsSub(1);
                  }
                },
              ),
              const SizedBox(width: 6),
              _QuickPill(
                icon: Icons.swap_horiz_rounded,
                label: 'Move',
                muted: store.isReadOnlyPartnerView,
                onTap: () => store.isReadOnlyPartnerView
                    ? onToast(store.partnerReadOnlyMessage)
                    : onOpenQuickRecord(presetType: TxType.transfer),
              ),
              const SizedBox(width: 6),
              _QuickPill(
                icon: Icons.credit_card_outlined,
                label: 'Pay CC',
                muted: store.isReadOnlyPartnerView,
                onTap: () {
                  if (store.isReadOnlyPartnerView) {
                    onToast(store.partnerReadOnlyMessage);
                    return;
                  }
                  final activeCc = store.writableAccounts
                      .where(
                        (a) => !a.isArchived && a.accountType == AccountType.cc,
                      )
                      .toList();
                  onOpenQuickRecord(
                    presetType: TxType.ccPayment,
                    targetCcId: activeCc.isNotEmpty ? activeCc.first.id : null,
                  );
                },
              ),
              const SizedBox(width: 6),
              _QuickPill(
                icon: Icons.fact_check_outlined,
                label: 'Close',
                onTap: () {
                  store.setTab(3);
                  store.setToolsSub(0);
                },
              ),
            ],
          ),

          const SizedBox(height: 11),

          // 3b. Budget-aware Safe-to-Spend Today + 50/30/20 + Lens-Filtered Upcoming Bills
          Builder(
            builder: (ctx) {
              final safe = DailyMasteryEngine.computeSafeToSpend(
                computed: comp,
                rules: store.visibleRecurringRules,
                loans: store.visibleLoanPayables,
                goals: store.visibleSavingsGoals,
                transactions: store.visibleTransactions,
                periodYm: store.selectedYm,
                todayIso: store.clock.todayIso(),
                accounts: store.visibleAccounts,
                monthlyBudgetCapIdr: store.activeLens == HouseholdLens.household
                    ? store.settings.coreMonthlyBudgetIdr
                    : null,
              );
              final b50 = DailyMasteryEngine.compute503020(
                computed: comp,
                categories: store.snapshot.categories,
                goals: store.visibleSavingsGoals,
              );
              final upcoming = DailyMasteryEngine.buildUpcomingBills(
                rules: store.visibleRecurringRules,
                loans: store.visibleLoanPayables,
                transactions: store.visibleTransactions,
                periodYm: store.selectedYm,
                accounts: store.visibleAccounts,
                positions: comp.positions,
              ).where((b) => !b.isPosted).take(4).toList();
              final nFlex = b50.needsPct.round().clamp(0, 100);
              final wFlex = b50.wantsPct.round().clamp(0, 100);
              final fFlex = b50.futurePct.round().clamp(0, 100);
              final hasBar = (nFlex + wFlex + fFlex) > 0;
              final cashDailyUnbounded =
                  ((safe.spendablePoolIdr) / safe.daysRemainingInMonth).round();

              return NaivesSemanticCard(
                stripColor:
                    safe.safeToSpendTodayIdr >= 0 ? c.sage : c.vermilion,
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'SAFE TO SPEND TODAY (${safe.daysRemainingInMonth}D LEFT)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NaivesTypography.uiText(
                                  ctx,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: c.ink2,
                                  letterSpacing: 0.75,
                                ),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '${IdrFormatters.formatRp(safe.safeToSpendTodayIdr, masked: masked)} / day',
                                  style: NaivesTypography.money(
                                    ctx,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                    color: safe.safeToSpendTodayIdr >= 0
                                        ? c.sage
                                        : c.vermilion,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Wrap(
                          spacing: 5,
                          children: [
                            GestureDetector(
                              onTap: () => showRecurringManagerSheet(
                                ctx,
                                store: store,
                                onToast: onToast,
                              ),
                              child: NaivesPill(
                                text: 'Bills',
                                color: c.ochre,
                                background: c.ochreBg,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => showSavingsGoalsSheet(
                                ctx,
                                store: store,
                                onToast: onToast,
                              ),
                              child: NaivesPill(
                                text: 'Goals',
                                color: c.indigo,
                                background: c.indigoBg,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      safe.isBudgetCapped
                          ? 'Capped by monthly budget (Cash allows ${IdrFormatters.formatCompactRp(cashDailyUnbounded, masked: masked)}/d)'
                          : 'After ${IdrFormatters.formatCompactRp(safe.upcomingUnpaidBillsIdr, masked: masked)} unpaid bills & ${IdrFormatters.formatCompactRp(safe.monthlyGoalReservesIdr, masked: masked)} goal reserves',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, color: c.ink2),
                    ),
                    if (hasBar) ...[
                      const SizedBox(height: 9),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: SizedBox(
                          height: 6,
                          child: Row(
                            children: [
                              if (nFlex > 0)
                                Expanded(
                                  flex: nFlex,
                                  child: Container(color: c.indigo),
                                ),
                              if (wFlex > 0)
                                Expanded(
                                  flex: wFlex,
                                  child: Container(color: c.ochre),
                                ),
                              if (fFlex > 0)
                                Expanded(
                                  flex: fFlex,
                                  child: Container(color: c.sage),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 10,
                        runSpacing: 2,
                        children: [
                          Text(
                            'Needs ${b50.needsPct.toStringAsFixed(0)}%',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: c.indigo,
                            ),
                          ),
                          Text(
                            'Wants ${b50.wantsPct.toStringAsFixed(0)}%',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: c.ochre,
                            ),
                          ),
                          Text(
                            'Future ${b50.futurePct.toStringAsFixed(0)}%',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: c.sage,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (upcoming.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Divider(height: 1, color: c.border),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final b in upcoming)
                            InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () {
                                if (b.isCreditCard) {
                                  if (store.isReadOnlyPartnerView) {
                                    onToast(store.partnerReadOnlyMessage);
                                  } else {
                                    onOpenQuickRecord(
                                      presetType: TxType.ccPayment,
                                      targetCcId: b.id,
                                    );
                                  }
                                } else if (b.isLoan) {
                                  if (store.isReadOnlyPartnerView) {
                                    onToast(store.partnerReadOnlyMessage);
                                  } else {
                                    onOpenLoanPayment?.call(b.id);
                                  }
                                } else {
                                  showRecurringManagerSheet(
                                    ctx,
                                    store: store,
                                    onToast: onToast,
                                  );
                                }
                              },
                              child: NaivesPill(
                                text: b.isOverdue
                                    ? 'OVERDUE ${b.title} • ${IdrFormatters.formatCompactRp(b.amountIdr, masked: masked)}'
                                    : 'D${b.dueDay} ${b.title} • ${IdrFormatters.formatCompactRp(b.amountIdr, masked: masked)}',
                                color: b.isOverdue
                                    ? c.vermilion
                                    : (b.isCreditCard ? c.ochre : c.ink2),
                                background: b.isOverdue
                                    ? c.vermilionBg
                                    : (b.isCreditCard ? c.ochreBg : c.elevated),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            },
          ),

          const SizedBox(height: 12),

          // 3c. Recent Activity Card (max 5 newest-first entries)
          Builder(
            builder: (context) {
              final allLive = store.visibleTransactions
                  .where((t) => !t.isDeleted)
                  .toList();
              final inMonth = allLive
                  .where((t) => t.txDate.startsWith(store.selectedYm))
                  .toList();
              final usedFallbackAllMonths =
                  inMonth.isEmpty && allLive.isNotEmpty;
              final pool = usedFallbackAllMonths ? allLive : inMonth;
              pool.sort((a, b) {
                final dc = b.txDate.compareTo(a.txDate);
                if (dc != 0) return dc;
                return b.createdAt.compareTo(a.createdAt);
              });
              final recentTxs = pool.take(5).toList();
              return NaivesSemanticCard(
                key: const ValueKey('overview_recent_activity_card'),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Recent Activity',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NaivesTypography.display(
                                    context,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (usedFallbackAllMonths) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.elevated,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    'All months',
                                    style: NaivesTypography.uiText(
                                      context,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w600,
                                      color: c.ink2,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          key: const ValueKey('overview_see_all_ledger_btn'),
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => store.openLedgerForOverview(
                            monthOnly: !usedFallbackAllMonths,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 3,
                            ),
                            child: Text(
                              'See all →',
                              style: NaivesTypography.uiText(
                                context,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: c.sage,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (recentTxs.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'No entries yet — tap + below to log your first rupiah',
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 11.5,
                            color: c.ink2,
                          ),
                        ),
                      )
                    else
                      for (var i = 0; i < recentTxs.length; i++) ...[
                        if (i > 0) Divider(height: 1, color: c.border),
                        Builder(
                          builder: (context) {
                            final tx = recentTxs[i];
                            final cat = store.categoryById(tx.categoryId);
                            final isSplit = tx.splits.length > 1;
                            final isOutflow = tx.txType == TxType.expense ||
                                tx.txType == TxType.installmentBill ||
                                tx.txType == TxType.loanPayment ||
                                tx.txType == TxType.assetPurchase;
                            final amountColor = tx.txType.isInflow
                                ? c.sage
                                : isOutflow
                                    ? c.vermilion
                                    : c.indigo;
                            final sign = tx.txType.isInflow
                                ? '+'
                                : isOutflow
                                    ? '-'
                                    : '';
                            final dateShort = tx.txDate.length >= 10
                                ? tx.txDate.substring(5)
                                : tx.txDate;
                            final catLabel = isSplit
                                ? 'Split (${tx.splits.length})'
                                : cat.name;
                            final tag = tx.paymentSourceTag?.trim() ?? '';
                            final meta = tag.isNotEmpty
                                ? '$dateShort • $catLabel • $tag'
                                : '$dateShort • $catLabel';
                            return InkWell(
                              key: ValueKey('overview_recent_tx_${tx.id}'),
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                if (onEditTransaction != null) {
                                  onEditTransaction!(tx);
                                } else if (store.isReadOnlyPartnerView) {
                                  onToast(store.partnerReadOnlyMessage);
                                } else {
                                  store.openLedgerForOverview(
                                    monthOnly: !usedFallbackAllMonths,
                                  );
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 7,
                                  horizontal: 2,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 32,
                                      height: 32,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: c.elevated,
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      child: Text(
                                        isSplit ? '✂️' : cat.emoticon,
                                        style: const TextStyle(fontSize: 15),
                                      ),
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            tx.merchant,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: NaivesTypography.uiText(
                                              context,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: c.ink,
                                            ),
                                          ),
                                          const SizedBox(height: 1),
                                          Text(
                                            meta,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: NaivesTypography.uiText(
                                              context,
                                              fontSize: 10.5,
                                              color: c.ink2,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      masked
                                          ? 'Rp •••'
                                          : '$sign${IdrFormatters.formatRp(tx.amountIdr)}',
                                      style: NaivesTypography.money(
                                        context,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: amountColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                  ],
                ),
              );
            },
          ),

          const SizedBox(height: 12),

          // 4. Complete Monthly Cashflow Kakeibo Ledger Card
          NaivesSemanticCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Monthly Kakeibo',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.display(
                          context,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!store.isReadOnlyPartnerView) ...[
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () => _showBudgetCapDialog(context),
                        child: NaivesPill(
                          text: 'Cap ✎',
                          color: c.indigo,
                          background: c.indigoBg,
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    NaivesPill(
                      text: onPace ? 'On Pace' : 'Over Pace',
                      color: onPace ? c.sage : c.vermilion,
                      background: onPace ? c.sageBg : c.vermilionBg,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Core Living Pace',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NaivesTypography.uiText(
                    context,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: c.ink2,
                  ),
                ),
                const SizedBox(height: 6),
                SafeToSpendPaceBar(
                  spentFraction: comp.coreExpenseIdr / coreCap,
                  monthElapsedFraction: dom / daysTotal,
                  isOnPace: onPace,
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        '${IdrFormatters.formatCompactRp(comp.coreExpenseIdr, masked: masked)} ($budgetUsedPct%)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.money(
                          context,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: c.ink2,
                        ),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        'Month $monthElapsedPct% • Cap ${IdrFormatters.formatCompactRp(store.settings.coreMonthlyBudgetIdr, masked: masked)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.money(
                          context,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: c.ink2,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Divider(color: c.border, height: 1),
                const SizedBox(height: 8),
                Builder(
                  builder: (_) {
                    final pureCoreLiving =
                        comp.coreExpenseIdr - comp.loanInterestPaidIdr;
                    final pureFamilySupport =
                        comp.familySupportIdr - comp.spouseTransferOutIdr;
                    final monthShort = WibClock.formatMonthLabel(
                      store.selectedYm,
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _CfLine(
                          label: 'Income & Dividends',
                          value: IdrFormatters.formatRp(
                            comp.earnedIncomeIdr,
                            masked: masked,
                          ),
                          valueColor: c.sage,
                          onTap: () => store.openLedgerForOverview(
                            txTypeFilter: 'income',
                          ),
                        ),
                        _CfLine(
                          label: 'Core Living (+ Fees & Cicilan)',
                          value: IdrFormatters.formatRp(
                            pureCoreLiving,
                            masked: masked,
                          ),
                          valueColor: c.vermilion,
                          onTap: () => store.openLedgerForOverview(
                            txTypeFilter: 'expense',
                          ),
                        ),
                        if (comp.loanInterestPaidIdr > 0)
                          _CfLine(
                            label: 'Loan Interest Paid',
                            value: IdrFormatters.formatRp(
                              comp.loanInterestPaidIdr,
                              masked: masked,
                            ),
                            valueColor: c.vermilion,
                            onTap: () => store.openLedgerForOverview(
                              txTypeFilter: 'loan_payment',
                            ),
                          ),
                        _CfLine(
                          label: 'Family Support (Separated)',
                          value: IdrFormatters.formatRp(
                            pureFamilySupport,
                            masked: masked,
                          ),
                          valueColor: c.ochre,
                          onTap: pureFamilySupport > 0
                              ? () => store.openLedgerForOverview(
                                    categoryName: 'Household & Family',
                                  )
                              : null,
                        ),
                        Divider(color: c.border, height: 14),
                        _CfLine(
                          label: 'Net Economic Surplus',
                          value: IdrFormatters.formatRp(
                            comp.economicSurplusIdr,
                            masked: masked,
                          ),
                          valueColor: comp.economicSurplusIdr >= 0
                              ? c.sage
                              : c.vermilion,
                          boldLabel: true,
                        ),
                        if (comp.eliminatedSpouseTransferIdr > 0)
                          _CfLine(
                            label: 'Spouse Transfers (Net Rp 0)',
                            value: IdrFormatters.formatRp(
                              comp.eliminatedSpouseTransferIdr,
                              masked: masked,
                            ),
                            valueColor: c.indigo,
                            onTap: () => store.openLedgerForOverview(
                              txTypeFilter: 'spouse_transfer',
                            ),
                          ),
                        if (comp.lens != HouseholdLens.household &&
                            comp.spouseTransferInIdr > 0)
                          _CfLine(
                            label: '+ Spouse Transfer In',
                            value: IdrFormatters.formatRp(
                              comp.spouseTransferInIdr,
                              masked: masked,
                              showPlus: true,
                            ),
                            valueColor: c.sage,
                            onTap: () => store.openLedgerForOverview(
                              txTypeFilter: 'spouse_transfer',
                            ),
                          ),
                        if (comp.lens != HouseholdLens.household &&
                            comp.spouseTransferOutIdr > 0)
                          _CfLine(
                            label: '− Spouse Transfer Out',
                            value: IdrFormatters.formatRp(
                              comp.spouseTransferOutIdr,
                              masked: masked,
                            ),
                            valueColor: c.ochre,
                            onTap: () => store.openLedgerForOverview(
                              txTypeFilter: 'spouse_transfer',
                            ),
                          ),
                        if (comp.debtPrincipalPaidIdr > 0)
                          _CfLine(
                            label: '− Loan Principal Repaid',
                            value: IdrFormatters.formatRp(
                              comp.debtPrincipalPaidIdr,
                              masked: masked,
                            ),
                            valueColor: c.indigo,
                            onTap: () => store.openLedgerForOverview(
                              txTypeFilter: 'loan_payment',
                            ),
                          ),
                        _CfLine(
                          label: '− Net Invested (RDN)',
                          value: IdrFormatters.formatRp(
                            comp.netInvestedIdr,
                            masked: masked,
                          ),
                          valueColor: c.indigo,
                          onTap: comp.netInvestedIdr != 0
                              ? () => store.openLedgerForOverview(
                                    txTypeFilter: 'investment_funding',
                                  )
                              : null,
                        ),
                        if (comp.capExAssetPurchaseIdr > 0)
                          _CfLine(
                            label: '− CapEx Asset Purchase',
                            value: IdrFormatters.formatRp(
                              comp.capExAssetPurchaseIdr,
                              masked: masked,
                            ),
                            valueColor: c.ochre,
                          ),
                        Divider(color: c.border, height: 14),
                        _CfLine(
                          label: 'Free Cash Flow',
                          value: IdrFormatters.formatRp(
                            comp.freeCashFlowIdr,
                            masked: masked,
                          ),
                          valueColor: comp.freeCashFlowIdr >= 0
                              ? c.sage
                              : c.vermilion,
                          boldLabel: true,
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => store.openLedgerForOverview(),
                            child: NaivesPill(
                              text: 'Inspect $monthShort Ledger →',
                              color: c.indigo,
                              background: c.indigoBg,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 10),
                CashflowSixMonthBars(
                  months: barMonths,
                  masked: masked,
                  onJumpToMonth: store.setSelectedYm,
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // 5. Minimalist Spending Ring + Drill-Down + MoM Drift Callouts
          NaivesSemanticCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Spending Breakdown',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.display(
                          context,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      IdrFormatters.formatCompactRp(
                        comp.totalExpenseIdr,
                        masked: masked,
                      ),
                      style: NaivesTypography.money(
                        context,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: c.ink2,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                InteractiveDonutChart(
                  slices: donutSlices,
                  totalIdr: comp.totalExpenseIdr,
                  masked: masked,
                  selectedKey: store.selectedDonutCat,
                  onSelect: store.setSelectedDonutCat,
                ),
                if (store.selectedDonutCat != null &&
                    comp.categorySpendIdr.containsKey(store.selectedDonutCat)) ...[
                  const SizedBox(height: 10),
                  Builder(
                    builder: (_) {
                      final cat = store.categoryById(store.selectedDonutCat!);
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () =>
                              store.openLedgerFilteredByCategory(cat.name),
                          child: NaivesPill(
                            text: 'View "${cat.name}" in Ledger →',
                            color: c.indigo,
                            background: c.indigoBg,
                          ),
                        ),
                      );
                    },
                  ),
                ],
                if (comp.momDriftCallouts.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Divider(height: 1, color: c.border),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final d in comp.momDriftCallouts.take(2))
                        Builder(
                          builder: (_) {
                            final cat = store.categoryById(d.categoryId);
                            return InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () =>
                                  store.openLedgerFilteredByCategory(cat.name),
                              child: NaivesPill(
                                text:
                                    '${cat.emoticon} ${cat.name} +${d.deltaPct.round()}% vs 3M avg',
                                color: c.ochre,
                                background: c.ochreBg,
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 12),

          // 6. Tappable FIRE Progress → Wealth Balance Sheet
          NaivesSemanticCard(
            onTap: () {
              store.setTab(2);
              store.setWealthSub(0);
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'FIRE Progress • Savings ${IdrFormatters.formatBpsPercent(comp.savingsRateBps)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.uiText(
                          context,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      IdrFormatters.formatPercent(comp.fireProgressPct),
                      style: NaivesTypography.money(
                        context,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: c.ochre,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded, color: c.ink3, size: 16),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: (comp.fireProgressPct / 100.0).clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: c.elevated,
                    color: c.ochre,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'Investable ${IdrFormatters.formatCompactRp(comp.investableNetWorthIdr, masked: masked)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.money(
                          context,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: c.ink2,
                        ),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        'Target ${IdrFormatters.formatCompactRp(comp.fireTargetIdr, masked: masked)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.money(
                          context,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: c.ink2,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
    );
    return NaivesTabStage(
      key: ValueKey('overview_${store.selectedYm}_${store.activeLens.name}'),
      child: onRefresh != null
          ? RefreshIndicator(
              color: c.sage,
              backgroundColor: c.surface,
              onRefresh: onRefresh!,
              child: scrollView,
            )
          : scrollView,
    );
  }
}

class _FlatKpiCol extends StatelessWidget {
  const _FlatKpiCol({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NaivesTypography.uiText(
            context,
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: c.ink2,
          ),
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: NaivesTypography.money(
              context,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ),
      ],
    );
  }
}

class _QuickPill extends StatelessWidget {
  const _QuickPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.muted = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Expanded(
      child: KakeiboPressScale(
        onTap: onTap,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: muted ? c.elevated : c.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.border),
            boxShadow: muted ? null : c.subtleShadow,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  muted ? Icons.lock_outline_rounded : icon,
                  size: muted ? 13 : 15,
                  color: muted ? c.ink3 : c.sage,
                ),
                const SizedBox(width: 4),
                Text(
                  label,
                  maxLines: 1,
                  style: NaivesTypography.uiText(
                    context,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: muted ? c.ink3 : c.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CfLine extends StatelessWidget {
  const _CfLine({
    required this.label,
    required this.value,
    required this.valueColor,
    this.boldLabel = false,
    this.onTap,
  });

  final String label;
  final String value;
  final Color valueColor;
  final bool boldLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NaivesTypography.uiText(
                context,
                fontSize: boldLabel ? 12.5 : 12,
                fontWeight: boldLabel ? FontWeight.w700 : FontWeight.w500,
                color: boldLabel ? c.ink : c.ink2,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: NaivesTypography.money(
              context,
              fontSize: boldLabel ? 13 : 12,
              fontWeight: boldLabel ? FontWeight.w700 : FontWeight.w600,
              color: valueColor,
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 2),
            Icon(Icons.chevron_right_rounded, size: 15, color: c.ink3),
          ],
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: content,
    );
  }
}
