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
import '../widgets/ios_pwa_install_hint.dart';
import '../widgets/kakeibo_pickers.dart';
import '../widgets/naives_charts.dart';
import '../widgets/naives_wordmark.dart';
import 'mastery_sheets.dart';
import 'quick_record_sheet.dart';

/// Tab 1: Overview — Tokyo Kakeibo Craft (v5.0):
/// - Greeting & Grade *Hanko* Ribbon + `54dp` floating persona mascot
/// - Unified Net Worth Ledger Card (`30sp` tabular hero, hairline 3-col KPI strip, Sparkline)
/// - Compact 4-Action Utility Bar (`OCR | Move | Pay CC | Close`)
/// - Combined Safe-to-Spend Pace & Monthly Cashflow *Kakeibo* ledger card + `MonthDropdownPill`
/// - Minimalist Spending Breakdown Ring & FIRE Progress card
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
    final palette = c.isDark
        ? InteractiveDonutChart.darkPalette
        : InteractiveDonutChart.palette;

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
    final budgetUsedPct =
        ((comp.coreExpenseIdr / coreCap) * 100).round().clamp(0, 100);
    final onPace = budgetUsedPct <= monthElapsedPct + 5;

    final sortedClosings =
        List<MonthlyClosing>.from(store.snapshot.monthlyClosings)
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
    final firstNw = sparkPoints.isNotEmpty
        ? sparkPoints.first.valueIdr
        : comp.investableNetWorthIdr;
    final growthPct = firstNw > 0
        ? (((comp.investableNetWorthIdr / firstNw) - 1.0) * 100.0)
        : 0.0;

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

    return NaivesTabStage(
      key: ValueKey('overview_${store.selectedYm}_${store.activeLens.name}'),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 100),
        children: [
          const IosPwaInstallHint(),
          HouseholdLensSwitcher(
            activeLens: store.activeLens,
            onChanged: store.setLens,
            eliminatedSpouseTransferIdr: comp.eliminatedSpouseTransferIdr,
            meLabel: store.identity.selfName,
            partnerLabel: store.identity.partnerName,
          ),
          const SizedBox(height: 12),

          // 1. Greeting & Grade Ribbon (lightweight open *Ma* layout)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              children: [
                HankoSeal(
                  glyph: comp.grade,
                  size: 32,
                  color: isAlert ? c.vermilion : c.sage,
                  borderWidth: 1.4,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAlert
                            ? 'Check CC util or Flip rail'
                            : 'Good rhythm, ${store.effectiveActorName}.',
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
                        isAlert
                            ? 'Peak CC ${comp.maxCcUtilizationPct}% • Flip ${IdrFormatters.formatCompactRp(comp.flipClearingBalanceIdr, masked: masked)}'
                            : 'Tracing ${IdrFormatters.formatBpsPercent(comp.tracingAccuracyBps)} • ${comp.runwayMonths.toStringAsFixed(1)} mo runway',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.uiText(
                          context,
                          fontSize: 11,
                          color: c.ink2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                NaivesMascot(
                  mood: isAlert ? MascotMood.cashAlert : MascotMood.overviewCalm,
                  persona: store.activeMascotPersona,
                  size: 54,
                  enableFloat: true,
                  preferLineSticker: store.settings.preferLineSticker,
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

          // 2. Unified Net Worth Ledger Card (ZERO nested boxes — hairline 3-col KPI strip!)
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
                              store.showFullFamilyNetWorth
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
                    const SizedBox(width: 8),
                    KakeiboPressScale(
                      onTap: () async {
                        await store.stampSnapshotUnlocked();
                        onToast(
                          'Snapshot saved (${IdrFormatters.formatCompactRp(comp.investableNetWorthIdr)})',
                        );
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
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    IdrFormatters.formatRp(
                      store.showFullFamilyNetWorth
                          ? comp.totalFamilyNetWorthIdr
                          : comp.investableNetWorthIdr,
                      masked: masked,
                    ),
                    style: NaivesTypography.money(
                      context,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.9,
                    ),
                  ),
                ),
                if (comp.fixedAssetsIdr > 0 || comp.netFixedAssetEquityIdr != 0) ...[
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      GestureDetector(
                        onTap: () => store.setShowFullFamilyNetWorth(false),
                        child: NaivesPill(
                          text: '🔥 FIRE',
                          color: !store.showFullFamilyNetWorth ? c.sage : c.ink2,
                          background: !store.showFullFamilyNetWorth
                              ? c.sageBg
                              : c.elevated,
                        ),
                      ),
                      GestureDetector(
                        onTap: () => store.setShowFullFamilyNetWorth(true),
                        child: NaivesPill(
                          text:
                              '🏡 Family (+${IdrFormatters.formatCompactRp(comp.netFixedAssetEquityIdr, masked: masked)})',
                          color: store.showFullFamilyNetWorth ? c.indigo : c.ink2,
                          background: store.showFullFamilyNetWorth
                              ? c.indigoBg
                              : c.elevated,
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
                      child: _FlatKpiCol(
                        label: 'Liquid',
                        value: IdrFormatters.formatCompactRp(
                          comp.liquidCashIdr,
                          masked: masked,
                        ),
                        valueColor: c.sage,
                      ),
                    ),
                    Container(width: 1, height: 32, color: c.border),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: _FlatKpiCol(
                          label: 'CC & Cicilan',
                          value: comp.shortTermDebtIdr > 0
                              ? IdrFormatters.formatCompactRp(
                                  -comp.shortTermDebtIdr,
                                  masked: masked,
                                )
                              : IdrFormatters.formatCompactRp(0, masked: masked),
                          valueColor: c.vermilion,
                        ),
                      ),
                    ),
                    Container(width: 1, height: 32, color: c.border),
                    Expanded(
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
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Excl. Fixed ${IdrFormatters.formatCompactRp(comp.fixedAssetsIdr, masked: masked)}',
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

          // 3. Compact 4-Action Utility Bar (44dp tall, hairline border)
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
                icon: Icons.credit_card_outlined,
                label: 'Pay CC',
                onTap: () {
                  final activeCc = store.snapshot.accounts
                      .where(
                          (a) => !a.isArchived && a.accountType == AccountType.cc)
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

          // 3b. v5.4 Safe to Spend Today + 50/30/20 + Upcoming Bills Strip
          Builder(
            builder: (ctx) {
              final safe = DailyMasteryEngine.computeSafeToSpend(
                computed: comp,
                rules: store.snapshot.recurringRules,
                loans: store.visibleLoanPayables,
                goals: store.visibleSavingsGoals,
                transactions: store.visibleTransactions,
                periodYm: store.selectedYm,
                todayIso: store.clock.todayIso(),
              );
              final b50 = DailyMasteryEngine.compute503020(
                computed: comp,
                categories: store.snapshot.categories,
                goals: store.visibleSavingsGoals,
              );
              final upcoming = DailyMasteryEngine.buildUpcomingBills(
                rules: store.snapshot.recurringRules,
                loans: store.visibleLoanPayables,
                transactions: store.visibleTransactions,
                periodYm: store.selectedYm,
              ).where((b) => !b.isPosted).take(3).toList();
              final nFlex = b50.needsPct.round().clamp(0, 100);
              final wFlex = b50.wantsPct.round().clamp(0, 100);
              final fFlex = b50.futurePct.round().clamp(0, 100);
              final hasBar = (nFlex + wFlex + fFlex) > 0;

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
                      'After ${IdrFormatters.formatCompactRp(safe.upcomingUnpaidBillsIdr, masked: masked)} unpaid bills & ${IdrFormatters.formatCompactRp(safe.monthlyGoalReservesIdr, masked: masked)} goal reserves',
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
                            NaivesPill(
                              text:
                                  'D${b.dueDay} ${b.title} • ${IdrFormatters.formatCompactRp(b.amountIdr, masked: masked)}',
                              color: c.ink2,
                              background: c.elevated,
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

          // 4. Combined Safe-to-Spend Pace & Monthly Cashflow Kakeibo Ledger Card
          NaivesSemanticCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Monthly Kakeibo',
                      style: NaivesTypography.display(
                        context,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    MonthDropdownPill(
                      selectedYm: store.selectedYm,
                      currentYm: store.clock.currentYm(),
                      lockedPeriods: lockedPeriods,
                      onSelectedYm: store.setSelectedYm,
                      onShiftMonth: store.shiftMonth,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Core Living Pace',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.uiText(
                          context,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: c.ink2,
                        ),
                      ),
                    ),
                    NaivesPill(
                      text: onPace ? 'On Pace' : 'Over Pace',
                      color: onPace ? c.sage : c.vermilion,
                      background: onPace ? c.sageBg : c.vermilionBg,
                    ),
                  ],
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
                  label: 'RDN Funding (Neutral)',
                  value: IdrFormatters.formatRp(
                    comp.investedIdr,
                    masked: masked,
                  ),
                  valueColor: c.indigo,
                ),
                if (comp.eliminatedSpouseTransferIdr > 0)
                  _CfLine(
                    label: 'Spouse Transfers (Net Rp 0)',
                    value: IdrFormatters.formatRp(
                      comp.eliminatedSpouseTransferIdr,
                      masked: masked,
                    ),
                    valueColor: c.indigo,
                  ),
                if (comp.lens != HouseholdLens.household &&
                    comp.spouseTransferInIdr > 0)
                  _CfLine(
                    label: '↳ Spouse Transfer In',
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
                    label: '↳ Spouse Transfer Out',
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

          // 5. Minimalist Spending Ring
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
              ],
            ),
          ),

          const SizedBox(height: 12),

          // 6. FIRE Progress (*Kinpaku* Gold)
          NaivesSemanticCard(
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
      ),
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
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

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
            color: c.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.border),
            boxShadow: c.subtleShadow,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: c.sage),
                const SizedBox(width: 4),
                Text(
                  label,
                  maxLines: 1,
                  style: NaivesTypography.uiText(
                    context,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: c.ink,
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
        ],
      ),
    );
  }
}
