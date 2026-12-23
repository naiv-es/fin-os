import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../../domain/wib_clock.dart';
import '../mascot/naives_mascot.dart';
import '../motion/naives_motion.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../widgets/household_lens_switcher.dart';
import '../widgets/ios_pwa_install_hint.dart';
import '../widgets/naives_charts.dart';
import 'quick_record_sheet.dart';

/// Tab 1: Overview — Companion Strip, Pending Inbox Banner, Net Worth Hero + Sparkline,
/// 4-Pill Quick Strip, Safe-to-Spend Pace Bar, Monthly Cashflow + 6M Bars, Category Donut, FIRE Progress.
class OverviewTab extends StatelessWidget {
  const OverviewTab({
    super.key,
    required this.store,
    required this.onToast,
    required this.onOpenQuickRecord,
  });

  final NaivesStore store;
  final ToastCallback onToast;
  final void Function({TxType presetType, String? targetCcId}) onOpenQuickRecord;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final comp = store.computed;
    final masked = store.settings.privacyMode;
    final pendingCount = store.activePendingCaptures.length;

    final isAlert = comp.surplusIdr < 0 ||
        comp.maxCcUtilizationPct >= 60 ||
        comp.flipClearingBalanceIdr != 0;

    final daysTotal = WibClock.daysInMonth(store.selectedYm);
    final dom = store.selectedYm == store.clock.currentYm()
        ? store.clock.dayOfMonth()
        : daysTotal;
    final monthElapsedPct = ((dom / daysTotal) * 100).round().clamp(1, 100);
    final coreCap = store.settings.coreMonthlyBudgetIdr > 0
        ? store.settings.coreMonthlyBudgetIdr
        : 1;
    final budgetUsedPct = ((comp.coreExpenseIdr / coreCap) * 100).round().clamp(0, 100);
    final onPace = budgetUsedPct <= monthElapsedPct + 5;

    // Sparkline points from monthly_closings + live current net worth.
    final sortedClosings = List<MonthlyClosing>.from(store.snapshot.monthlyClosings)
      ..sort((a, b) => a.periodYm.compareTo(b.periodYm));
    final sparkPoints = <SparklinePoint>[
      for (final mc in sortedClosings)
        SparklinePoint(
          label: WibClock.formatMonthLabel(mc.periodYm),
          valueIdr: mc.investableNetWorthIdr,
        ),
      if (sortedClosings.isEmpty ||
          sortedClosings.last.periodYm != store.selectedYm)
        SparklinePoint(
          label: store.clock.todayIso(),
          valueIdr: comp.investableNetWorthIdr,
        ),
    ];
    final firstNw =
        sparkPoints.isNotEmpty ? sparkPoints.first.valueIdr : comp.investableNetWorthIdr;
    final growthPct = firstNw > 0
        ? (((comp.investableNetWorthIdr / firstNw) - 1.0) * 100.0)
        : 0.0;

    // 6-month grouped bars (up to 5 prior closings + active selected month).
    final prior5 = sortedClosings
        .where((m) => m.periodYm.compareTo(store.selectedYm) < 0)
        .toList();
    final recentPrior =
        prior5.length > 5 ? prior5.sublist(prior5.length - 5) : prior5;
    final barMonths = <CashflowMonthBarData>[
      for (final m in recentPrior)
        CashflowMonthBarData(
          label: WibClock.shortMonthName(m.periodYm),
          incomeIdr: m.incomeIdr,
          expenseIdr: m.coreExpenseIdr + m.familySupportIdr,
          investedIdr: m.investedIdr,
        ),
      CashflowMonthBarData(
        label: WibClock.shortMonthName(store.selectedYm),
        incomeIdr: comp.incomeIdr,
        expenseIdr: comp.totalExpenseIdr,
        investedIdr: comp.investedIdr,
        isCurrent: true,
      ),
    ];

    // Category spending donut slices.
    final catEntries = comp.categorySpendIdr.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final donutSlices = List.generate(catEntries.length, (i) {
      final e = catEntries[i];
      final cat = store.categoryById(e.key);
      return DonutSlice(
        key: e.key,
        label: '${cat.emoticon} ${cat.name}',
        valueIdr: e.value,
        color: InteractiveDonutChart.palette[i % InteractiveDonutChart.palette.length],
      );
    });

    final lensPillLabel = switch (store.activeLens) {
      HouseholdLens.me => store.identity.selfName,
      HouseholdLens.partner => store.identity.partnerName,
      HouseholdLens.household => 'Household',
    };

    return NaivesTabStage(
      key: ValueKey('overview_${store.selectedYm}_${store.activeLens.name}'),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(15, 13, 15, 100),
        children: [
          const IosPwaInstallHint(),
          HouseholdLensSwitcher(
            activeLens: store.activeLens,
            onChanged: store.setLens,
            eliminatedSpouseTransferIdr: comp.eliminatedSpouseTransferIdr,
            meLabel: store.identity.selfName,
            partnerLabel: store.identity.partnerName,
          ),
          const SizedBox(height: 10),

          // 1. Dynamic LINE-Sticker Companion Strip
          NaivesSemanticCard(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAlert
                            ? 'Whoa—check CC util or Flip rail!'
                            : 'Grade ${comp.grade} • Tracing Accuracy ${IdrFormatters.formatBpsPercent(comp.tracingAccuracyBps)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isAlert
                            ? 'Peak CC ${comp.maxCcUtilizationPct}% • Flip ${IdrFormatters.formatCompactRp(comp.flipClearingBalanceIdr, masked: masked)}'
                            : 'Surplus traced. Iced coffee authorized. (${comp.runwayMonths.toStringAsFixed(1)} mo runway)',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, color: c.ink2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                NaivesMascot(
                  mood: isAlert ? MascotMood.cashAlert : MascotMood.overviewCalm,
                  persona: store.activeMascotPersona,
                  size: 56,
                  enableFloat: true,
                  preferLineSticker: store.settings.preferLineSticker,
                ),
              ],
            ),
          ),

          if (pendingCount > 0) ...[
            const SizedBox(height: 11),
            NaivesSemanticCard(
              stripColor: c.ochre,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              onTap: () {
                store.setTab(3);
                store.setToolsSub(1);
              },
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.elevated,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.border),
                    ),
                    child: Icon(
                      Icons.inbox_rounded,
                      size: 17,
                      color: c.ochre,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$pendingCount Pending Auto-Capture Ready',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        NaivesPill(
                          text: 'Tap to Approve in 3s',
                          color: c.ochre,
                          background: c.ochreBg,
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.ink3, size: 20),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),

          // 2. Investable Net Worth Hero + 3 KPIs + Touch-Scrub Sparkline
          NaivesSemanticCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              'INVESTABLE NET WORTH',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: c.ink2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          NaivesPill(
                            text: lensPillLabel,
                            color: store.activeLens == HouseholdLens.household
                                ? c.sage
                                : store.activeLens == HouseholdLens.partner
                                    ? c.indigo
                                    : c.ink2,
                            background:
                                store.activeLens == HouseholdLens.household
                                    ? c.sageBg
                                    : store.activeLens == HouseholdLens.partner
                                        ? c.indigoBg
                                        : c.elevated,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () async {
                        await store.stampSnapshotUnlocked();
                        onToast(
                          'Snapshot saved (${IdrFormatters.formatCompactRp(comp.investableNetWorthIdr)})',
                        );
                      },
                      child: Text(
                        '+ Snapshot',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: c.sage,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    IdrFormatters.formatRp(
                      comp.investableNetWorthIdr,
                      masked: masked,
                    ),
                    style: NaivesTheme.tabular(
                      context,
                      fontSize: 27,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: NaivesKpiBox(
                        label: 'Liquid Cash',
                        value: IdrFormatters.formatCompactRp(
                          comp.liquidCashIdr,
                          masked: masked,
                        ),
                        stripColor: c.sage,
                        valueColor: c.sage,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: NaivesKpiBox(
                        label: 'CC & Cicilan',
                        value: comp.shortTermDebtIdr > 0
                            ? IdrFormatters.formatCompactRp(
                                -comp.shortTermDebtIdr,
                                masked: masked,
                              )
                            : IdrFormatters.formatCompactRp(0, masked: masked),
                        stripColor: c.vermilion,
                        valueColor: c.vermilion,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: NaivesKpiBox(
                        label: 'Portfolio',
                        value: IdrFormatters.formatCompactRp(
                          comp.portfolioTotalIdr,
                          masked: masked,
                        ),
                        stripColor: c.indigo,
                        valueColor: c.indigo,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 11),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Net Worth Trend (Excl. Fixed ${IdrFormatters.formatCompactRp(comp.fixedAssetsIdr, masked: masked)})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, color: c.ink2),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      IdrFormatters.formatPercent(growthPct, showPlus: true),
                      style: NaivesTheme.tabular(
                        context,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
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

          const SizedBox(height: 11),

          // 3. 4-Pill Quick Action Strip
          Row(
            children: [
              _QuickPill(
                icon: Icons.document_scanner_outlined,
                label: 'OCR',
                onTap: () {
                  store.setTab(3);
                  store.setToolsSub(1);
                },
              ),
              const SizedBox(width: 6),
              _QuickPill(
                icon: Icons.swap_horiz_rounded,
                label: 'Move',
                onTap: () => onOpenQuickRecord(presetType: TxType.transfer),
              ),
              const SizedBox(width: 6),
              _QuickPill(
                icon: Icons.credit_card_rounded,
                label: 'Pay CC',
                onTap: () {
                  final activeCc = store.snapshot.accounts
                      .where((a) => !a.isArchived && a.accountType == AccountType.cc)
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

          const SizedBox(height: 12),

          // 4. Safe-to-Spend Daily Pace Bar
          NaivesSemanticCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Safe-to-Spend Pace (Core Living)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    NaivesPill(
                      text: onPace ? 'Ahead of Pace' : 'Over Pace',
                      color: onPace ? c.sage : c.vermilion,
                      background: onPace ? c.sageBg : c.vermilionBg,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SafeToSpendPaceBar(
                  spentFraction: comp.coreExpenseIdr / coreCap,
                  monthElapsedFraction: dom / daysTotal,
                  isOnPace: onPace,
                ),
                const SizedBox(height: 7),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'Spent ${IdrFormatters.formatCompactRp(comp.coreExpenseIdr, masked: masked)} ($budgetUsedPct%)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTheme.tabular(
                          context,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: c.ink2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Month $monthElapsedPct% • Cap ${IdrFormatters.formatCompactRp(store.settings.coreMonthlyBudgetIdr, masked: masked)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTheme.tabular(
                          context,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: c.ink2,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // 5. Monthly Cashflow + Period Navigation + 6-Month Bars
          NaivesSemanticCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Monthly Cashflow',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                    ),
                    _MonthNavBtn(
                      label: '‹',
                      onTap: () => store.shiftMonth(-1),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        WibClock.formatMonthLabel(store.selectedYm),
                        style: NaivesTheme.tabular(
                          context,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    _MonthNavBtn(
                      label: '›',
                      onTap: () => store.shiftMonth(1),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _CfLine(
                  label: 'Income & Dividends',
                  value: IdrFormatters.formatRp(comp.incomeIdr, masked: masked),
                  valueColor: c.sage,
                ),
                _CfLine(
                  label: 'Core Living (+ Fees & Cicilan)',
                  value: IdrFormatters.formatRp(
                    comp.coreExpenseIdr,
                    masked: masked,
                  ),
                  valueColor: c.vermilion,
                ),
                _CfLine(
                  label: 'Family Support (Separated)',
                  value: IdrFormatters.formatRp(
                    comp.familySupportIdr,
                    masked: masked,
                  ),
                  valueColor: c.ochre,
                ),
                _CfLine(
                  label: 'RDN Funding (Balance-Sheet Neutral)',
                  value: IdrFormatters.formatRp(
                    comp.investedIdr,
                    masked: masked,
                  ),
                  valueColor: c.indigo,
                ),
                if (comp.eliminatedSpouseTransferIdr > 0)
                  _CfLine(
                    label: 'Spouse Transfers Eliminated (Net Rp 0)',
                    value: IdrFormatters.formatRp(
                      comp.eliminatedSpouseTransferIdr,
                      masked: masked,
                    ),
                    valueColor: c.indigo,
                  ),
                if (comp.lens != HouseholdLens.household &&
                    comp.spouseTransferInIdr > 0)
                  _CfLine(
                    label: '↳ Incl. Spouse Transfer In',
                    value: IdrFormatters.formatRp(
                      comp.spouseTransferInIdr,
                      masked: masked,
                      showPlus: true,
                    ),
                    valueColor: c.sage,
                  ),
                if (comp.lens != HouseholdLens.household &&
                    comp.spouseTransferOutIdr > 0)
                  _CfLine(
                    label: '↳ Incl. Spouse Transfer Out',
                    value: IdrFormatters.formatRp(
                      comp.spouseTransferOutIdr,
                      masked: masked,
                    ),
                    valueColor: c.ochre,
                  ),
                Divider(color: c.border, height: 16),
                _CfLine(
                  label: 'Net Monthly Surplus',
                  value: IdrFormatters.formatRp(comp.surplusIdr, masked: masked),
                  valueColor: comp.surplusIdr >= 0 ? c.sage : c.vermilion,
                  boldLabel: true,
                ),
                const SizedBox(height: 10),
                CashflowSixMonthBars(months: barMonths),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // 6. Interactive Category Spending Donut
          NaivesSemanticCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Spending Breakdown',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      IdrFormatters.formatCompactRp(
                        comp.totalExpenseIdr,
                        masked: masked,
                      ),
                      style: NaivesTheme.tabular(
                        context,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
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
              ],
            ),
          ),

          const SizedBox(height: 12),

          // 7. FIRE Progress
          NaivesSemanticCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'FIRE Progress (4% SWR • Savings ${IdrFormatters.formatBpsPercent(comp.savingsRateBps)})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      IdrFormatters.formatPercent(comp.fireProgressPct),
                      style: NaivesTheme.tabular(
                        context,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: c.ochre,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: (comp.fireProgressPct / 100.0).clamp(0.0, 1.0),
                    minHeight: 7,
                    backgroundColor: c.elevated,
                    color: c.sage,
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
                        style: NaivesTheme.tabular(
                          context,
                          fontSize: 10.5,
                          color: c.ink2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Target ${IdrFormatters.formatCompactRp(comp.fireTargetIdr, masked: masked)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTheme.tabular(
                          context,
                          fontSize: 10.5,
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
      ),
    );
  }
}

class _QuickPill extends StatelessWidget {
  const _QuickPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Expanded(
      child: Material(
        color: c.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 44,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.border),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 14, color: c.sage),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: c.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MonthNavBtn extends StatelessWidget {
  const _MonthNavBtn({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: Container(
        width: 28,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: c.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: c.ink,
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
  });

  final String label;
  final String value;
  final Color valueColor;
  final bool boldLabel;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: boldLabel ? 13 : 12,
                fontWeight: boldLabel ? FontWeight.w800 : FontWeight.w500,
                color: boldLabel ? c.ink : c.ink2,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: NaivesTheme.tabular(
              context,
              fontSize: boldLabel ? 13 : 12,
              fontWeight: boldLabel ? FontWeight.w800 : FontWeight.w700,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}
