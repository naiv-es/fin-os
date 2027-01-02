import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/ips_rebalance_engine.dart';
import '../../domain/ledger_engine.dart';
import '../../domain/models.dart';
import '../../domain/portfolio_engine.dart';
import '../../domain/portfolio_grouping.dart';
import '../mascot/naives_mascot.dart';
import '../motion/naives_motion.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../widgets/household_lens_switcher.dart';
import '../widgets/naives_charts.dart';
import 'crud_sheets.dart';
import 'fixed_asset_crud_sheet.dart';
import 'portfolio_trade_sheets.dart';
import 'quick_record_sheet.dart';

/// Tab 3: Complete Wealth & Balance Sheet (`Neraca Keluarga` | `Investments` | `Fixed Assets`).
/// Defaults to `Investments` (index `1`) so portfolio flows are immediately 1 tap away.
class PortfolioTab extends StatefulWidget {
  const PortfolioTab({
    super.key,
    required this.store,
    required this.onToast,
    this.scrollController,
    this.onRefresh,
  });

  final NaivesStore store;
  final ToastCallback onToast;
  final ScrollController? scrollController;
  final Future<void> Function()? onRefresh;

  @override
  State<PortfolioTab> createState() => _PortfolioTabState();
}

class _PortfolioTabState extends State<PortfolioTab> {
  bool _heroDetailsExpanded = false;
  bool _showDonutChart = false;
  PortfolioGroupMode _groupMode = PortfolioGroupMode.assetClass;
  PortfolioSortMode _sortMode = PortfolioSortMode.valueDesc;
  String? _selectedClassFilter;
  final Set<String> _collapsedGroups = {};

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final onToast = widget.onToast;
    final c = NaivesColors.of(context);
    final masked = store.settings.privacyMode;
    final sub = store.wealthSubIndex;

    final scrollView = ListView(
      controller: widget.scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 100),
      children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Wealth & Portfolio',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NaivesTypography.display(
                    context,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (!store.isReadOnlyPartnerView) ...[
                if (sub == 2)
                  TextButton(
                    onPressed: () => showFixedAssetCrudSheet(
                      context,
                      store: store,
                      onToast: onToast,
                    ),
                    child: Text(
                      '+ Fixed Asset',
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: c.sage,
                      ),
                    ),
                  )
                else
                  TextButton(
                    onPressed: () => showHoldingCrudSheet(
                      context,
                      store: store,
                      onToast: onToast,
                    ),
                    child: Text(
                      '+ Holding',
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: c.sage,
                      ),
                    ),
                  ),
              ],
            ],
          ),
          if (store.isReadOnlyPartnerView) ...[
            const SizedBox(height: 8),
            PartnerReadOnlyBanner(
              partnerName: store.identity.partnerName,
              selfName: store.identity.selfName,
              onSwitchToMe: () => store.setLens(HouseholdLens.me),
              onSwitchToHousehold: () => store.setLens(HouseholdLens.household),
            ),
          ] else
            const SizedBox(height: 8),
          NaivesSegmentBar(
            labels: const ['Balance Sheet', 'Investments', 'Fixed Assets'],
            selectedIndex: sub,
            onChanged: store.setWealthSub,
          ),
          const SizedBox(height: 12),
          if (sub == 0)
            _buildBalanceSheetView(context, masked)
          else if (sub == 1)
            _buildInvestmentsView(context, masked)
          else
            _buildFixedAssetsView(context, masked),
      ],
    );
    return NaivesTabStage(
      key: ValueKey('wealth_${sub}_${store.activeLens.name}'),
      child: widget.onRefresh != null
          ? RefreshIndicator(
              color: c.sage,
              backgroundColor: c.surface,
              onRefresh: widget.onRefresh!,
              child: scrollView,
            )
          : scrollView,
    );
  }

  Widget _buildBalanceSheetView(BuildContext context, bool masked) {
    final store = widget.store;
    final comp = store.computed;
    final c = NaivesColors.of(context);
    final isFamily = store.showFullFamilyNetWorth;
    final activeNw =
        isFamily ? comp.totalFamilyNetWorthIdr : comp.investableNetWorthIdr;
    final swrPct = store.settings.fireSwrBps / 100.0;
    final ipsTargets =
        IpsRebalanceEngine.parseTargetsJson(store.settings.ipsTargetsJson);
    final inflowPlanIdr = store.settings.ipsInflowPlanIdr;
    final ipsPlan = IpsRebalanceEngine.computeInflowPlan(
      allocationByClassIdr: comp.allocationByClass,
      targetsPct: ipsTargets,
      newCashInflowIdr: inflowPlanIdr,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Hero Neraca Keluarga Card
        NaivesSemanticCard(
          stripColor: isFamily ? c.indigo : c.sage,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  GestureDetector(
                    onTap: () => store.setShowFullFamilyNetWorth(false),
                    child: NaivesPill(
                      text: '🔥 FIRE (Investable)',
                      color: !isFamily ? c.sage : c.ink2,
                      background: !isFamily ? c.sageBg : c.elevated,
                    ),
                  ),
                  GestureDetector(
                    onTap: () => store.setShowFullFamilyNetWorth(true),
                    child: NaivesPill(
                      text: '🏡 Full Family (SPT)',
                      color: isFamily ? c.indigo : c.ink2,
                      background: isFamily ? c.indigoBg : c.elevated,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                isFamily
                    ? 'TOTAL FAMILY NET WORTH (NERACA)'
                    : 'INVESTABLE NET WORTH (FIRE)',
                style: NaivesTypography.uiText(
                  context,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: c.ink2,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  IdrFormatters.formatRp(activeNw, masked: masked),
                  style: NaivesTypography.money(
                    context,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: activeNw >= 0 ? c.ink : c.vermilion,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Divider(height: 1, color: c.border),
              const SizedBox(height: 8),
              Text(
                'Family = Investable (${IdrFormatters.formatCompactRp(comp.investableNetWorthIdr, masked: masked)}) + Net Fixed Asset Equity (${IdrFormatters.formatCompactRp(comp.netFixedAssetEquityIdr, masked: masked)})',
                style: NaivesTypography.uiText(
                  context,
                  fontSize: 10.5,
                  color: c.ink2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 11),

        // Assets vs Contra Payables sheet
        KakeiboPaperSheet(
          children: [
            _NeracaRow(
              label: '💧 Cash Pool (Liquid)',
              value: IdrFormatters.formatRp(comp.pooledCashIdr, masked: masked),
              valueColor: c.sage,
            ),
            if (comp.reserveCashIdr > 0)
              _NeracaRow(
                label: '🛡 Protected Reserves',
                value: IdrFormatters.formatRp(comp.reserveCashIdr, masked: masked),
                valueColor: c.indigo,
              ),
            _NeracaRow(
              label: '💼 RDN / RDL Custody',
              value: IdrFormatters.formatRp(comp.rdnCashIdr, masked: masked),
              valueColor: c.indigo,
            ),
            _NeracaRow(
              label: '📈 Portfolio Investments',
              value: IdrFormatters.formatRp(
                comp.holdingsMarketValueIdr,
                masked: masked,
              ),
              valueColor: c.sage,
            ),
            if (isFamily)
              _NeracaRow(
                label: '🏡 Fixed Assets (Fair Value)',
                value:
                    IdrFormatters.formatRp(comp.fixedAssetsIdr, masked: masked),
                valueColor: c.indigo,
              ),
            _NeracaRow(
              label: '− CC & Unbilled Cicilan',
              value: IdrFormatters.formatRp(
                -comp.shortTermDebtIdr,
                masked: masked,
              ),
              valueColor: c.vermilion,
            ),
            if (comp.unsecuredLongTermDebtIdr > 0)
              _NeracaRow(
                label: '− Unsecured Long-Term Loans',
                value: IdrFormatters.formatRp(
                  -comp.unsecuredLongTermDebtIdr,
                  masked: masked,
                ),
                valueColor: c.vermilion,
              ),
            if (isFamily && comp.assetBackedDebtIdr > 0)
              _NeracaRow(
                label: '− Asset-Backed Loans (KKB/KPR)',
                value: IdrFormatters.formatRp(
                  -comp.assetBackedDebtIdr,
                  masked: masked,
                ),
                valueColor: c.vermilion,
              )
            else if (!isFamily && comp.underwaterAssetDebtIdr > 0)
              _NeracaRow(
                label: '− Underwater Collateral Gap',
                value: IdrFormatters.formatRp(
                  -comp.underwaterAssetDebtIdr,
                  masked: masked,
                ),
                valueColor: c.vermilion,
              ),
          ],
        ),
        const SizedBox(height: 11),

        // Configurable FIRE SWR Card (3.0% - 4.0%)
        NaivesSemanticCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'FIRE Safe Withdrawal Rate (SWR)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  NaivesPill(
                    text: '${swrPct.toStringAsFixed(1)}%',
                    color: c.ochre,
                    background: c.ochreBg,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Target ${IdrFormatters.formatRp(comp.fireTargetIdr, masked: masked)} • Progress ${comp.fireProgressPct.toStringAsFixed(1)}%',
                style: NaivesTypography.money(
                  context,
                  fontSize: 11,
                  color: c.ink2,
                ),
              ),
              Slider(
                value: store.settings.fireSwrBps.toDouble().clamp(300, 400),
                min: 300,
                max: 400,
                divisions: 10,
                activeColor: c.ochre,
                label: '${swrPct.toStringAsFixed(1)}%',
                onChanged: (v) => store.setFireSwrBps(v.round()),
              ),
            ],
          ),
        ),
        const SizedBox(height: 11),

        // Tax-Aware IPS Rebalancing Hint Card
        NaivesSemanticCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'IPS Rebalance Hint (Next Inflow)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => _showIpsTargetEditorSheet(
                      context,
                      store: store,
                      currentTargets: ipsTargets,
                      onToast: widget.onToast,
                    ),
                    child: Text(
                      'Edit Targets',
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: c.indigo,
                      ),
                    ),
                  ),
                  DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: const [
                        5000000,
                        10000000,
                        25000000,
                        50000000,
                      ].contains(inflowPlanIdr)
                          ? inflowPlanIdr
                          : 10000000,
                      isDense: true,
                      style: NaivesTypography.money(
                        context,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: c.sage,
                      ),
                      items: const [
                        DropdownMenuItem(value: 5000000, child: Text('Rp 5 Jt')),
                        DropdownMenuItem(value: 10000000, child: Text('Rp 10 Jt')),
                        DropdownMenuItem(value: 25000000, child: Text('Rp 25 Jt')),
                        DropdownMenuItem(value: 50000000, child: Text('Rp 50 Jt')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          store.setIpsConfig(inflowPlanIdr: v);
                        }
                      },
                    ),
                  ),
                ],
              ),
              Text(
                'Direct new cash to underweight classes first — zero taxable sells.',
                style: TextStyle(fontSize: 10.5, color: c.ink2),
              ),
              const SizedBox(height: 8),
              for (final row in ipsPlan.take(6))
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${row.bucketKey} (${row.currentPct.toStringAsFixed(0)}% / ${row.targetPct.toStringAsFixed(0)}%)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 11,
                            color: c.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        row.suggestedInflowIdr > 0
                            ? 'Buy ${IdrFormatters.formatCompactRp(row.suggestedInflowIdr, masked: masked)}'
                            : 'Hold',
                        style: NaivesTypography.money(
                          context,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: row.suggestedInflowIdr > 0 ? c.sage : c.ink3,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showIpsTargetEditorSheet(
    BuildContext context, {
    required NaivesStore store,
    required Map<String, double> currentTargets,
    required ToastCallback onToast,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _IpsTargetEditorBody(
        store: store,
        initialTargets: currentTargets,
        onToast: onToast,
      ),
    );
  }

  Widget _buildInvestmentsView(BuildContext context, bool masked) {
    final store = widget.store;
    final onToast = widget.onToast;
    final c = NaivesColors.of(context);
    final comp = store.computed;
    final summary = comp.portfolioSummary;
    final palette = c.isDark
        ? InteractiveDonutChart.darkPalette
        : InteractiveDonutChart.palette;

    final totalPnl = summary?.totalReturnIdr ??
        (comp.holdingsMarketValueIdr - comp.costBasisFrozenIdr);
    final totalPct = comp.costBasisFrozenIdr > 0
        ? (totalPnl / comp.costBasisFrozenIdr) * 100.0
        : 0.0;

    final totalCur = comp.idrExposureIdr + comp.usdExposureIdr;
    final idrPct = totalCur > 0
        ? ((comp.idrExposureIdr / totalCur) * 100).round().clamp(0, 100)
        : 100;
    final usdPct = 100 - idrPct;

    // Live RDN custody cash entries reconciled directly into Hero total.
    final rdnEntries = store.visibleAccounts
        .where((a) => !a.isArchived && a.accountType == AccountType.rdn)
        .map(
          (a) => PortfolioRdnEntry(
            account: a,
            balanceIdr: comp.positions[a.id]?.balanceIdr ?? 0,
          ),
        )
        .toList();

    final allocEntries = comp.allocationByClass.entries
        .where((e) => e.value > 0)
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final allocSum = allocEntries.fold<int>(0, (s, e) => s + e.value);

    // Clear stale filter if lens switched and filtered class no longer exists.
    final activeFilter = _selectedClassFilter != null &&
            (allocEntries.any((e) => e.key == _selectedClassFilter) ||
                comp.holdingValuations.any(
                  (hv) => hv.holding.assetClass.dbValue == _selectedClassFilter,
                ) ||
                (_selectedClassFilter == PortfolioGrouper.rdnCashBucketKey &&
                    rdnEntries.isNotEmpty))
        ? _selectedClassFilter
        : null;

    final allocSlices = List.generate(allocEntries.length, (i) {
      final e = allocEntries[i];
      return DonutSlice(
        key: e.key,
        label: e.key,
        valueIdr: e.value,
        color: _bucketColor(c, e.key, fallback: palette[i % palette.length]),
      );
    });

    final ipsTargets =
        IpsRebalanceEngine.parseTargetsJson(store.settings.ipsTargetsJson);
    final ipsPlan = IpsRebalanceEngine.computeInflowPlan(
      allocationByClassIdr: comp.allocationByClass,
      targetsPct: ipsTargets,
      newCashInflowIdr: store.settings.ipsInflowPlanIdr,
    );
    final topUnderweight = ipsPlan
        .where((r) => r.targetPct > 0 && r.driftPct < -1.0)
        .toList()
      ..sort((a, b) => a.driftPct.compareTo(b.driftPct));

    final groups = PortfolioGrouper.buildGroups(
      valuations: comp.holdingValuations,
      summary: summary,
      rdnEntries: rdnEntries,
      portfolioTotalIdr: comp.portfolioTotalIdr,
      groupMode: _groupMode,
      sortMode: _sortMode,
      filterAssetClassKey: activeFilter,
    );

    final hasEventAttribution = summary != null &&
        (summary.totalRealizedPnlIdr != 0 ||
            summary.totalDividendsIdr != 0 ||
            summary.totalFeesIdr != 0 ||
            summary.totalTaxesIdr != 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Balanced thumb-friendly action strip
        if (!store.isReadOnlyPartnerView) ...[
          Row(
            children: [
              Expanded(
                child: _PortfolioActionPill(
                  label: '+ Trade',
                  icon: Icons.swap_vert_rounded,
                  color: c.sage,
                  onTap: () => showTradeLoggerSheet(
                    context,
                    store: store,
                    onToast: onToast,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _PortfolioActionPill(
                  label: summary != null && summary.staleHoldingsCount > 0
                      ? 'Update Prices (${summary.staleHoldingsCount} stale)'
                      : 'Update Prices',
                  icon: Icons.price_change_outlined,
                  color: summary != null && summary.staleHoldingsCount > 0
                      ? c.ochre
                      : c.indigo,
                  onTap: () => showBatchPriceUpdateSheet(
                    context,
                    store: store,
                    onToast: onToast,
                  ),
                ),
              ),
            ],
          ),
        ],

        if (summary != null && summary.hasRdnCashWarning) ...[
          const SizedBox(height: 9),
          NaivesSemanticCard(
            stripColor: c.vermilion,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: c.vermilion,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Negative RDN Cash (${summary.negativeRdnAccounts.map((a) => a.name).join(', ')}). Check top-up transfer or reconcile RDN balance.',
                    style: NaivesTypography.uiText(
                      context,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: c.vermilion,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 11),

        // Calm 2-Line Executive Hero Card with collapsible Details drawer
        NaivesSemanticCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'INVESTMENT CAPITAL',
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.9,
                            color: c.ink2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: KakeiboRollingMoney(
                            valueIdr: comp.portfolioTotalIdr,
                            masked: masked,
                            style: NaivesTypography.money(
                              context,
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.7,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${IdrFormatters.formatRp(totalPnl, masked: masked, showPlus: true)} (${IdrFormatters.formatPercent(totalPct, showPlus: true)})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NaivesTypography.money(
                                context,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: totalPnl >= 0 ? c.sage : c.vermilion,
                              ),
                            ),
                            if (summary?.portfolioXirrPct != null)
                              NaivesPill(
                                text:
                                    'XIRR ${IdrFormatters.formatPercent(summary!.portfolioXirrPct!, showPlus: true)}',
                                color: summary.portfolioXirrPct! >=
                                        summary.benchmarkSbnPct
                                    ? c.sage
                                    : c.ochre,
                                background: summary.portfolioXirrPct! >=
                                        summary.benchmarkSbnPct
                                    ? c.sageBg
                                    : c.ochreBg,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  NaivesMascot(
                    mood: MascotMood.portfolioGrow,
                    persona: store.activeMascotPersona,
                    size: 50,
                    preferLineSticker: store.settings.preferLineSticker,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Divider(color: c.border, height: 1),
              InkWell(
                key: const ValueKey('portfolio_hero_details_toggle'),
                onTap: () => setState(
                  () => _heroDetailsExpanded = !_heroDetailsExpanded,
                ),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'IDR $idrPct% • USD $usdPct%${summary?.portfolioXirrPct != null ? ' • SBN ${IdrFormatters.formatPercent(summary!.benchmarkSbnPct)}' : ''}',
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
                      const SizedBox(width: 6),
                      Text(
                        _heroDetailsExpanded ? 'Hide' : 'Details',
                        style: NaivesTypography.uiText(
                          context,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: c.indigo,
                        ),
                      ),
                      Icon(
                        _heroDetailsExpanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: c.indigo,
                      ),
                    ],
                  ),
                ),
              ),
              if (_heroDetailsExpanded) ...[
                const SizedBox(height: 9),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Asset Market P&L',
                            style: NaivesTypography.uiText(
                              context,
                              fontSize: 10.5,
                              color: c.ink2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            IdrFormatters.formatCompactRp(
                              comp.marketPnlIdr,
                              masked: masked,
                              showPlus: true,
                            ),
                            style: NaivesTypography.money(
                              context,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: comp.marketPnlIdr >= 0
                                  ? c.sage
                                  : c.vermilion,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(width: 1, height: 32, color: c.border),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'FX Translation P&L',
                              style: NaivesTypography.uiText(
                                context,
                                fontSize: 10.5,
                                color: c.ink2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              IdrFormatters.formatCompactRp(
                                comp.fxPnlIdr,
                                masked: masked,
                                showPlus: true,
                              ),
                              style: NaivesTypography.money(
                                context,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: comp.fxPnlIdr >= 0
                                    ? c.indigo
                                    : c.vermilion,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (hasEventAttribution) ...[
                  const SizedBox(height: 9),
                  Divider(color: c.border, height: 1),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 14,
                    runSpacing: 4,
                    children: [
                      _MiniStat(
                        label: 'Realized',
                        value: IdrFormatters.formatCompactRp(
                          summary.totalRealizedPnlIdr,
                          masked: masked,
                          showPlus: true,
                        ),
                        color: summary.totalRealizedPnlIdr >= 0
                            ? c.sage
                            : c.vermilion,
                      ),
                      _MiniStat(
                        label: 'Dividends',
                        value: IdrFormatters.formatCompactRp(
                          summary.totalDividendsIdr,
                          masked: masked,
                          showPlus: true,
                        ),
                        color: c.indigo,
                      ),
                      _MiniStat(
                        label: 'Fees & Tax',
                        value: IdrFormatters.formatCompactRp(
                          -(summary.totalFeesIdr + summary.totalTaxesIdr),
                          masked: masked,
                        ),
                        color: c.ochre,
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'IDR ${IdrFormatters.formatCompactRp(comp.idrExposureIdr, masked: masked)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.money(
                          context,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: c.sage,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'USD ${IdrFormatters.formatCompactRp(comp.usdExposureIdr, masked: masked)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.money(
                          context,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: c.indigo,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: SizedBox(
                    height: 6,
                    child: Row(
                      children: [
                        if (idrPct > 0)
                          Expanded(
                            flex: idrPct,
                            child: Container(color: c.sage),
                          ),
                        if (usdPct > 0)
                          Expanded(
                            flex: usdPct,
                            child: Container(color: c.indigo),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Unified Allocation Card: Proportional Bar (default) / Donut toggle + Tap-to-Filter
        NaivesSemanticCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Allocation',
                      style: NaivesTypography.display(
                        context,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: c.elevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _MiniToggleChip(
                          key: const ValueKey('portfolio_alloc_bar'),
                          label: 'Bar',
                          active: !_showDonutChart,
                          onTap: () => setState(() => _showDonutChart = false),
                        ),
                        _MiniToggleChip(
                          key: const ValueKey('portfolio_alloc_donut'),
                          label: 'Donut',
                          active: _showDonutChart,
                          onTap: () => setState(() => _showDonutChart = true),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (allocEntries.isEmpty || allocSum <= 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    'Add a holding or fund your RDN to visualize asset mix.',
                    style: NaivesTypography.uiText(
                      context,
                      fontSize: 11.5,
                      color: c.ink2,
                    ),
                  ),
                )
              else if (_showDonutChart)
                InteractiveDonutChart(
                  slices: allocSlices,
                  totalIdr: comp.portfolioTotalIdr,
                  masked: masked,
                  showCompactValue: false,
                )
              else ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: SizedBox(
                    height: 12,
                    child: Row(
                      children: [
                        for (var i = 0; i < allocEntries.length; i++)
                          if (allocEntries[i].value > 0)
                            Expanded(
                              flex: allocEntries[i].value,
                              child: Opacity(
                                opacity: activeFilter == null ||
                                        activeFilter == allocEntries[i].key
                                    ? 1.0
                                    : 0.25,
                                child: Container(
                                  margin: EdgeInsets.only(
                                    right:
                                        i == allocEntries.length - 1 ? 0 : 1.5,
                                  ),
                                  color: _bucketColor(
                                    c,
                                    allocEntries[i].key,
                                    fallback: palette[i % palette.length],
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < allocEntries.length; i++)
                      () {
                        final entry = allocEntries[i];
                        final pct = (entry.value / allocSum) * 100.0;
                        final selected = activeFilter == entry.key;
                        final dotColor = _bucketColor(
                          c,
                          entry.key,
                          fallback: palette[i % palette.length],
                        );
                        return InkWell(
                          key: ValueKey('portfolio_filter_${entry.key}'),
                          onTap: () => setState(() {
                            _selectedClassFilter =
                                selected ? null : entry.key;
                          }),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? dotColor.withValues(alpha: 0.16)
                                  : c.elevated,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: selected ? dotColor : c.border,
                                width: selected ? 1.4 : 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: dotColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  '${_shortBucketLabel(entry.key)} ${pct.toStringAsFixed(0)}%',
                                  style: NaivesTypography.money(
                                    context,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: selected ? dotColor : c.ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }(),
                  ],
                ),
              ],
              if (topUnderweight.isNotEmpty) ...[
                const SizedBox(height: 10),
                Divider(color: c.border, height: 1),
                InkWell(
                  onTap: () => store.setWealthSub(0),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 2),
                    child: Row(
                      children: [
                        Icon(
                          Icons.balance_rounded,
                          size: 13,
                          color: c.sage,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            'IPS drift: ${topUnderweight.first.bucketKey} ${topUnderweight.first.driftPct.toStringAsFixed(1)}% vs target',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NaivesTypography.uiText(
                              context,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: c.ink2,
                            ),
                          ),
                        ),
                        Text(
                          'Plan',
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: c.sage,
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 14,
                          color: c.sage,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 13),

        // Group Mode Bar (Class | Tier | Broker)
        NaivesSegmentBar(
          key: const ValueKey('portfolio_group_bar'),
          labels: [for (final m in PortfolioGroupMode.values) m.label],
          selectedIndex: _groupMode.index,
          onChanged: (idx) => setState(() {
            _groupMode = PortfolioGroupMode.values[idx];
            _collapsedGroups.clear();
          }),
        ),
        const SizedBox(height: 8),

        // Utility row: group count / active filter + 1-tap Sort pill
        Row(
          children: [
            Expanded(
              child: activeFilter != null
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: InkWell(
                        onTap: () =>
                            setState(() => _selectedClassFilter = null),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: c.indigoBg,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: c.indigo.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  'Filter: $activeFilter',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NaivesTypography.uiText(
                                    context,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: c.indigo,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(Icons.close_rounded,
                                  size: 13, color: c.indigo),
                            ],
                          ),
                        ),
                      ),
                    )
                  : Text(
                      'HOLDINGS • ${groups.length} ${groups.length == 1 ? 'GROUP' : 'GROUPS'}',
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
            const SizedBox(width: 8),
            InkWell(
              key: const ValueKey('portfolio_sort_pill'),
              onTap: () => setState(() => _sortMode = _sortMode.next),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: c.elevated,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.borderStrong),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.sort_rounded, size: 13, color: c.ink2),
                    const SizedBox(width: 4),
                    Text(
                      _sortMode.label,
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Grouped Collapsible Kakeibo Holding Cards (+ visible RDN Custody Cash)
        if (groups.isEmpty)
          NaivesSemanticCard(
            padding: const EdgeInsets.all(22),
            child: Center(
              child: Text(
                activeFilter != null
                    ? 'No items in $activeFilter. Tap the filter chip above to show all.'
                    : 'No holdings yet. Tap + Holding to add Deposito, SBN, Reksadana, IDX, US, Gold, or Crypto.',
                textAlign: TextAlign.center,
                style: NaivesTypography.uiText(context, color: c.ink2),
              ),
            ),
          )
        else
          for (var gi = 0; gi < groups.length; gi++) ...[
            if (gi > 0) const SizedBox(height: 10),
            () {
              final g = groups[gi];
              final isCollapsed = _collapsedGroups.contains(g.key);
              final accent = _bucketColor(
                c,
                g.colorKey,
                fallback: palette[gi % palette.length],
              );
              return NaivesSemanticCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      key: ValueKey('portfolio_group_${g.key}'),
                      onTap: () => setState(() {
                        if (isCollapsed) {
                          _collapsedGroups.remove(g.key);
                        } else {
                          _collapsedGroups.add(g.key);
                        }
                      }),
                      borderRadius: isCollapsed
                          ? BorderRadius.circular(16)
                          : const BorderRadius.vertical(
                              top: Radius.circular(16),
                            ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
                        child: Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Icon(
                                _bucketIcon(g.colorKey),
                                size: 16,
                                color: accent,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          g.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: NaivesTypography.uiText(
                                            context,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        '${g.itemCount}',
                                        style: NaivesTypography.money(
                                          context,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: c.ink2,
                                        ),
                                      ),
                                      if (g.staleCount > 0) ...[
                                        const SizedBox(width: 5),
                                        Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            color: c.vermilion,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  Text(
                                    g.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: NaivesTypography.uiText(
                                      context,
                                      fontSize: 10,
                                      color: c.ink2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  IdrFormatters.formatRp(
                                    g.totalIdr,
                                    masked: masked,
                                  ),
                                  style: NaivesTypography.money(
                                    context,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: g.totalIdr < 0 ? c.vermilion : c.ink,
                                  ),
                                ),
                                Text(
                                  g.isRdnCash
                                      ? '${g.weightPct.toStringAsFixed(1)}% • Cash'
                                      : '${g.weightPct.toStringAsFixed(1)}% • ${IdrFormatters.formatPercent(g.returnPct, showPlus: true)}',
                                  style: NaivesTypography.money(
                                    context,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: g.isRdnCash
                                        ? c.ink2
                                        : (g.returnPct >= 0
                                            ? c.sage
                                            : c.vermilion),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              isCollapsed
                                  ? Icons.expand_more_rounded
                                  : Icons.expand_less_rounded,
                              size: 18,
                              color: c.ink3,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (!isCollapsed) ...[
                      for (final hv in g.holdings) ...[
                        Divider(height: 1, color: c.border),
                        _buildHoldingRow(
                          context,
                          hv: hv,
                          summary: summary,
                          masked: masked,
                          accent: _bucketColor(
                            c,
                            hv.holding.assetClass.dbValue,
                            fallback: accent,
                          ),
                        ),
                      ],
                      for (final rdn in g.rdnEntries) ...[
                        Divider(height: 1, color: c.border),
                        _buildRdnCashRow(
                          context,
                          entry: rdn,
                          masked: masked,
                        ),
                      ],
                    ],
                  ],
                ),
              );
            }(),
          ],
      ],
    );
  }

  Widget _buildHoldingRow(
    BuildContext context, {
    required HoldingValuation hv,
    required PortfolioSummary? summary,
    required bool masked,
    required Color accent,
  }) {
    final store = widget.store;
    final c = NaivesColors.of(context);
    final h = hv.holding;
    final replay = summary?.holdingResults[h.id];
    final isStale = replay?.priceStaleness == PriceStaleness.stale;
    final shortSym = h.symbol.length > 4 ? h.symbol.substring(0, 4) : h.symbol;
    final canEditHolding = store.canEditOwnedRecord(h.ownerUserId);
    final ownerName = store.resolveAuthorName(
      createdByName: h.createdByName,
      createdByUserId: h.createdByUserId,
      ownerUserId: h.ownerUserId,
    );
    final qtyText = h.assetClass.isSingleUnitFixedValue && h.quantity == 1.0
        ? h.assetClass.shortLabel
        : 'Qty ${h.quantity == h.quantity.truncateToDouble() ? IdrFormatters.formatInt(h.quantity.round()) : h.quantity}';
    final subMeta =
        '${h.broker} • $qtyText${h.currency == Currency.usd ? ' • USD' : ''}';

    return InkWell(
      onTap: () => showHoldingHistorySheet(
        context,
        store: store,
        holding: h,
        onToast: widget.onToast,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: accent.withValues(alpha: 0.25)),
              ),
              child: Text(
                shortSym,
                style: NaivesTypography.money(
                  context,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '${h.symbol} • ${h.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (isStale) ...[
                        const SizedBox(width: 5),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: c.vermilion,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(
                      text: subMeta,
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 10.5,
                        color: c.ink2,
                      ),
                      children: [
                        if (!canEditHolding && ownerName.isNotEmpty)
                          TextSpan(
                            text: ' • $ownerName',
                            style: NaivesTypography.uiText(
                              context,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: c.sakura,
                            ),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  IdrFormatters.formatRp(hv.marketValueIdr, masked: masked),
                  style: NaivesTypography.money(
                    context,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  IdrFormatters.formatPercent(
                    hv.nativeReturnPct,
                    showPlus: true,
                  ),
                  style: NaivesTypography.money(
                    context,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: hv.nativeReturnPct >= 0 ? c.sage : c.vermilion,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 2),
            Icon(
              canEditHolding
                  ? Icons.chevron_right_rounded
                  : Icons.lock_outline_rounded,
              color: canEditHolding ? c.ink3 : c.sakura,
              size: canEditHolding ? 17 : 14,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRdnCashRow(
    BuildContext context, {
    required PortfolioRdnEntry entry,
    required bool masked,
  }) {
    final c = NaivesColors.of(context);
    final a = entry.account;
    final neg = entry.balanceIdr < 0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: neg ? c.vermilionBg : c.sageBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.account_balance_wallet_outlined,
              size: 16,
              color: neg ? c.vermilion : c.sage,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NaivesTypography.uiText(
                    context,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  '${a.institution} • Settlement Cash',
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
            IdrFormatters.formatRp(entry.balanceIdr, masked: masked),
            style: NaivesTypography.money(
              context,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: neg ? c.vermilion : c.ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFixedAssetsView(BuildContext context, bool masked) {
    final store = widget.store;
    final onToast = widget.onToast;
    final c = NaivesColors.of(context);
    final comp = store.computed;
    final assets =
        store.visibleFixedAssets.where((a) => !a.isArchived).toList();
    final totalFairValue =
        assets.fold<int>(0, (s, a) => s + a.currentValueIdr);
    final totalLinkedDebt = assets.fold<int>(
      0,
      (s, a) =>
          s + (comp.fixedAssetPositions[a.id]?.linkedLoanPrincipalIdr ?? 0),
    );
    final netEquity = totalFairValue - totalLinkedDebt;
    final todayIso = store.clock.todayIso();

    final grouped = <FixedAssetCategory, List<FixedAsset>>{};
    for (final a in assets) {
      grouped.putIfAbsent(a.assetCategory, () => <FixedAsset>[]).add(a);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NaivesSemanticCard(
          stripColor: c.indigo,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'NET FIXED ASSET EQUITY (SPT HARTA)',
                style: NaivesTypography.uiText(
                  context,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: c.ink2,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  IdrFormatters.formatRp(netEquity, masked: masked),
                  style: NaivesTypography.money(
                    context,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _MiniStat(
                    label: 'Fair Value',
                    value: IdrFormatters.formatCompactRp(
                      totalFairValue,
                      masked: masked,
                    ),
                    color: c.indigo,
                  ),
                  _MiniStat(
                    label: 'Linked Loans',
                    value: IdrFormatters.formatCompactRp(
                      -totalLinkedDebt,
                      masked: masked,
                    ),
                    color: totalLinkedDebt > 0 ? c.vermilion : c.ink2,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (assets.isEmpty)
          NaivesSemanticCard(
            padding: const EdgeInsets.all(22),
            onTap: () => store.isReadOnlyPartnerView
                ? onToast(store.partnerReadOnlyMessage)
                : showFixedAssetCrudSheet(
                    context,
                    store: store,
                    onToast: onToast,
                  ),
            child: Column(
              children: [
                const Text('🏡', style: TextStyle(fontSize: 26)),
                const SizedBox(height: 8),
                Text(
                  'No fixed assets tracked yet',
                  style: NaivesTypography.uiText(
                    context,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  store.isReadOnlyPartnerView
                      ? 'Switch to your ledger or Household to add fixed assets.'
                      : 'Tap + Fixed Asset to add Vehicles, Tech, Property, or Valuables (Owned, Cash/CC CapEx, or Loan + DP).',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, color: c.ink2),
                ),
              ],
            ),
          )
        else
          for (final entry in grouped.entries) ...[
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 6, top: 4),
              child: Text(
                '${entry.key.emoticon} ${entry.key.label.toUpperCase()}',
                style: NaivesTypography.uiText(
                  context,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: c.ink2,
                  letterSpacing: 0.85,
                ),
              ),
            ),
            KakeiboPaperSheet(
              children: [
                for (final fa in entry.value)
                  Builder(
                    builder: (_) {
                      final pos = comp.fixedAssetPositions[fa.id];
                      final linkedDebt = pos?.linkedLoanPrincipalIdr ?? 0;
                      final equity = pos?.netEquityIdr ?? fa.currentValueIdr;
                      final code = (fa.sptCode != null && fa.sptCode!.isNotEmpty)
                          ? fa.sptCode!
                          : fa.assetCategory.defaultSptCode;
                      final suggested =
                          IpsRebalanceEngine.suggestedDepreciatedValue(
                        fa,
                        todayIso,
                      );
                      final canEditAsset =
                          store.canEditOwnedRecord(fa.ownerUserId);
                      final ownerName = store.resolveAuthorName(
                        createdByName: fa.createdByName,
                        createdByUserId: fa.createdByUserId,
                        ownerUserId: fa.ownerUserId,
                      );
                      final hasDepDelta =
                          canEditAsset &&
                          fa.depreciationRateBps > 0 &&
                          suggested < fa.currentValueIdr;
                      return InkWell(
                        onTap: () => canEditAsset
                            ? showFixedAssetCrudSheet(
                                context,
                                store: store,
                                onToast: onToast,
                                editing: fa,
                              )
                            : onToast(store.partnerReadOnlyMessage),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              Text(
                                fa.assetCategory.emoticon,
                                style: const TextStyle(fontSize: 20),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      fa.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NaivesTypography.uiText(
                                        context,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Wrap(
                                      spacing: 5,
                                      runSpacing: 2,
                                      children: [
                                        NaivesPill(text: 'SPT $code'),
                                        if (!canEditAsset && ownerName.isNotEmpty)
                                          NaivesPill(
                                            text: 'View only • $ownerName',
                                            color: c.sakura,
                                            background: c.sakuraBg,
                                          ),
                                        if (linkedDebt > 0)
                                          NaivesPill(
                                            text:
                                                'Loan ${IdrFormatters.formatCompactRp(linkedDebt, masked: masked)}',
                                            color: c.vermilion,
                                            background: c.vermilionBg,
                                          ),
                                        if (hasDepDelta)
                                          GestureDetector(
                                            onTap: () async {
                                              await store.saveFixedAsset(
                                                fa.copyWith(
                                                  currentValueIdr: suggested,
                                                  updatedAt: store.clock
                                                      .nowIsoTimestamp(),
                                                ),
                                              );
                                              onToast(
                                                'Updated ${fa.name} fair value to ${IdrFormatters.formatRp(suggested)}',
                                                onUndo: () =>
                                                    store.saveFixedAsset(fa),
                                              );
                                            },
                                            child: NaivesPill(
                                              text:
                                                  'Deprec. → ${IdrFormatters.formatCompactRp(suggested, masked: masked)}',
                                              color: c.ochre,
                                              background: c.ochreBg,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    IdrFormatters.formatRp(
                                      fa.currentValueIdr,
                                      masked: masked,
                                    ),
                                    style: NaivesTypography.money(
                                      context,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'Eq ${IdrFormatters.formatCompactRp(equity, masked: masked)}',
                                    style: NaivesTypography.money(
                                      context,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: equity >= 0 ? c.sage : c.vermilion,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(width: 3),
                              Icon(
                                canEditAsset
                                    ? Icons.chevron_right_rounded
                                    : Icons.lock_outline_rounded,
                                color: canEditAsset ? c.ink3 : c.sakura,
                                size: canEditAsset ? 18 : 15,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}

class _NeracaRow extends StatelessWidget {
  const _NeracaRow({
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NaivesTypography.uiText(
                context,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.ink,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: NaivesTypography.money(
              context,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _PortfolioActionPill extends StatelessWidget {
  const _PortfolioActionPill({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.65)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NaivesTypography.uiText(
                  context,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniToggleChip extends StatelessWidget {
  const _MiniToggleChip({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active ? c.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          border: active ? Border.all(color: c.borderStrong) : null,
        ),
        child: Text(
          label,
          style: NaivesTypography.uiText(
            context,
            fontSize: 10.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? c.ink : c.ink2,
          ),
        ),
      ),
    );
  }
}

Color _bucketColor(NaivesColors c, String key, {required Color fallback}) {
  return switch (key) {
    'Deposito' || 'cashYield' =>
      c.isDark ? const Color(0xFF56B6A9) : const Color(0xFF1F7A6E),
    'Reksadana' || 'Reksadana & SBN' || 'fixedIncome' || 'RDN / RDL Cash' =>
      c.sage,
    'SBN / Obligasi' =>
      c.isDark ? const Color(0xFF7CA4CE) : const Color(0xFF39638E),
    'IDX Stocks' || 'growth' => c.indigo,
    'US / Global' =>
      c.isDark ? const Color(0xFF8B9FE8) : const Color(0xFF3E52A4),
    'Gold' => c.ochre,
    'Crypto' || 'alternatives' =>
      c.isDark ? const Color(0xFFB38BD4) : const Color(0xFF6B4691),
    'P2P Lending' =>
      c.isDark ? const Color(0xFFD98A6C) : const Color(0xFF9F4D2F),
    _ => fallback,
  };
}

IconData _bucketIcon(String key) {
  return switch (key) {
    'Deposito' || 'cashYield' => Icons.savings_outlined,
    'Reksadana' || 'Reksadana & SBN' => Icons.pie_chart_outline_rounded,
    'SBN / Obligasi' || 'fixedIncome' => Icons.verified_outlined,
    'IDX Stocks' || 'growth' => Icons.trending_up_rounded,
    'US / Global' => Icons.public_rounded,
    'Gold' => Icons.workspace_premium_outlined,
    'Crypto' => Icons.currency_bitcoin_rounded,
    'P2P Lending' => Icons.handshake_outlined,
    'alternatives' => Icons.auto_awesome_mosaic_outlined,
    'RDN / RDL Cash' => Icons.account_balance_wallet_outlined,
    _ => Icons.business_center_outlined,
  };
}

String _shortBucketLabel(String key) {
  for (final cls in PortfolioAssetClass.values) {
    if (cls.dbValue == key) return cls.shortLabel;
  }
  if (key == PortfolioGrouper.rdnCashBucketKey) return 'RDN Cash';
  return key;
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return RichText(
      text: TextSpan(
        style: NaivesTypography.money(
          context,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
        children: [
          TextSpan(
            text: '$label ',
            style: TextStyle(color: c.ink2, fontWeight: FontWeight.w500),
          ),
          TextSpan(text: value),
        ],
      ),
    );
  }
}

class _IpsTargetEditorBody extends StatefulWidget {
  const _IpsTargetEditorBody({
    required this.store,
    required this.initialTargets,
    required this.onToast,
  });

  final NaivesStore store;
  final Map<String, double> initialTargets;
  final ToastCallback onToast;

  @override
  State<_IpsTargetEditorBody> createState() => _IpsTargetEditorBodyState();
}

class _IpsTargetEditorBodyState extends State<_IpsTargetEditorBody> {
  late final Map<String, TextEditingController> _controllers;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _controllers = {
      for (final key in IpsRebalanceEngine.defaultTargetsPct.keys)
        key: TextEditingController(
          text: (widget.initialTargets[key] ??
                  IpsRebalanceEngine.defaultTargetsPct[key] ??
                  0.0)
              .toStringAsFixed(1),
        ),
    };
  }

  @override
  void dispose() {
    for (final ctrl in _controllers.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  double _parse(String raw) {
    final normalized = raw.trim().replaceAll(',', '.');
    final parsed = double.tryParse(normalized);
    if (parsed == null || !parsed.isFinite || parsed < 0) return 0.0;
    return parsed.clamp(0.0, 100.0);
  }

  double get _totalPct => _controllers.values
      .fold<double>(0.0, (sum, ctrl) => sum + _parse(ctrl.text));

  void _resetDefaults() {
    setState(() {
      for (final entry in IpsRebalanceEngine.defaultTargetsPct.entries) {
        _controllers[entry.key]?.text = entry.value.toStringAsFixed(1);
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final updated = <String, double>{
      for (final entry in _controllers.entries)
        entry.key: _parse(entry.value.text),
    };
    final sum = updated.values.fold<double>(0.0, (s, v) => s + v);
    if (sum <= 0) {
      widget.onToast('Target percentages must total greater than 0%.');
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.store.setIpsConfig(targetsPct: updated);
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onToast(
        (sum - 100.0).abs() > 0.05
            ? 'Saved IPS targets (${sum.toStringAsFixed(1)}% — auto-normalized to 100%).'
            : 'Saved IPS targets (100.0%).',
      );
    } catch (e) {
      if (mounted) widget.onToast('Failed to save IPS targets: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final sum = _totalPct;
    final balanced = (sum - 100.0).abs() <= 0.05;

    return Container(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottom),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(top: BorderSide(color: c.borderStrong)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.borderStrong,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'IPS Target Allocation',
                      style: NaivesTypography.display(context, fontSize: 18),
                    ),
                  ),
                  TextButton(
                    onPressed: _saving ? null : _resetDefaults,
                    child: Text(
                      'Reset Defaults',
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: c.indigo,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: balanced ? c.sageBg : c.ochreBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: balanced ? c.sage : c.ochre,
                    width: 0.9,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      balanced
                          ? 'Target sum balanced'
                          : 'Will auto-normalize to 100%',
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: balanced ? c.sage : c.ochre,
                      ),
                    ),
                    Text(
                      '${sum.toStringAsFixed(1)}%',
                      style: NaivesTypography.money(
                        context,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: balanced ? c.sage : c.ochre,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              for (final key in IpsRebalanceEngine.defaultTargetsPct.keys) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          key,
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 96,
                        child: TextField(
                          controller: _controllers[key],
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          textAlign: TextAlign.end,
                          style: NaivesTypography.money(
                            context,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: const InputDecoration(
                            suffixText: '%',
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              SizedBox(
                height: 46,
                child: ElevatedButton(
                  onPressed: _saving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: c.indigo,
                    foregroundColor: c.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    _saving ? 'Saving...' : 'Save IPS Targets',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

