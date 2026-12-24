import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../../domain/portfolio_engine.dart';
import '../mascot/naives_mascot.dart';
import '../motion/naives_motion.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../widgets/household_lens_switcher.dart';
import '../widgets/naives_charts.dart';
import 'crud_sheets.dart';
import 'portfolio_trade_sheets.dart';
import 'quick_record_sheet.dart';

/// Tab 3: Wealth & Portfolio — Tokyo Kakeibo Craft (v5.2):
/// - Capital Hero with active persona `NaivesMascot(mood: portfolioGrow)` + XIRR vs 6% SBN
/// - Hairline Total Return Attribution (Market, FX, Realized, Dividends, Fees & Tax)
/// - Negative RDN Cash alert + Stale Price callout -> 1-screen Batch Price Updater
/// - Holdings `KakeiboPaperSheet` tapping into Trade History & `+ Trade` Logger
class PortfolioTab extends StatelessWidget {
  const PortfolioTab({
    super.key,
    required this.store,
    required this.onToast,
  });

  final NaivesStore store;
  final ToastCallback onToast;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final comp = store.computed;
    final summary = comp.portfolioSummary;
    final masked = store.settings.privacyMode;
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

    final allocEntries = comp.allocationByClass.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final allocSlices = List.generate(allocEntries.length, (i) {
      final e = allocEntries[i];
      return DonutSlice(
        key: e.key,
        label: e.key,
        valueIdr: e.value,
        color: palette[i % palette.length],
      );
    });

    final hasEventAttribution = summary != null &&
        (summary.totalRealizedPnlIdr != 0 ||
            summary.totalDividendsIdr != 0 ||
            summary.totalFeesIdr != 0 ||
            summary.totalTaxesIdr != 0);

    return NaivesTabStage(
      key: ValueKey('portfolio_tab_${store.activeLens.name}'),
      child: ListView(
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
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              _PortfolioActionPill(
                label: '+ Trade',
                icon: Icons.swap_vert_rounded,
                color: c.sage,
                onTap: () => showTradeLoggerSheet(
                  context,
                  store: store,
                  onToast: onToast,
                ),
              ),
              _PortfolioActionPill(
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
            ],
          ),
          const SizedBox(height: 8),
          HouseholdLensSwitcher(
            activeLens: store.activeLens,
            onChanged: store.setLens,
            eliminatedSpouseTransferIdr: comp.eliminatedSpouseTransferIdr,
            meLabel: store.identity.selfName,
            partnerLabel: store.identity.partnerName,
          ),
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
          const SizedBox(height: 12),

          // Hero Card with hairline 2-column Market vs FX P&L + IDR/USD Bar
          NaivesSemanticCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TOTAL CAPITAL (+ RDN CASH)',
                            style: NaivesTypography.uiText(
                              context,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.85,
                              color: c.ink2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              IdrFormatters.formatRp(
                                comp.portfolioTotalIdr,
                                masked: masked,
                              ),
                              style: NaivesTypography.money(
                                context,
                                fontSize: 26,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.7,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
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
                          if (summary?.portfolioXirrPct != null) ...[
                            const SizedBox(height: 5),
                            NaivesPill(
                              text:
                                  'XIRR ${IdrFormatters.formatPercent(summary!.portfolioXirrPct!, showPlus: true)} p.a. vs ${IdrFormatters.formatPercent(summary.benchmarkSbnPct)} SBN',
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
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    NaivesMascot(
                      mood: MascotMood.portfolioGrow,
                      persona: store.activeMascotPersona,
                      size: 62,
                      preferLineSticker: store.settings.preferLineSticker,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(color: c.border, height: 1),
                const SizedBox(height: 10),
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
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: comp.marketPnlIdr >= 0
                                  ? c.sage
                                  : c.vermilion,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(width: 1, height: 34, color: c.border),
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
                                fontSize: 13.5,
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
                const SizedBox(height: 12),
                Divider(color: c.border, height: 1),
                const SizedBox(height: 9),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'IDR $idrPct% (${IdrFormatters.formatCompactRp(comp.idrExposureIdr, masked: masked)})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.money(
                          context,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: c.sage,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'USD $usdPct% (${IdrFormatters.formatCompactRp(comp.usdExposureIdr, masked: masked)})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NaivesTypography.money(
                          context,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: c.indigo,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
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
            ),
          ),

          const SizedBox(height: 12),

          // Allocation Ring
          NaivesSemanticCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Asset Allocation',
                  style: NaivesTypography.display(
                    context,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                InteractiveDonutChart(
                  slices: allocSlices,
                  totalIdr: comp.portfolioTotalIdr,
                  masked: masked,
                  showCompactValue: false,
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 7),
            child: Text(
              'HOLDINGS • FROZEN TRADE-FX BASIS',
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

          if (comp.holdingValuations.isEmpty)
            NaivesSemanticCard(
              padding: const EdgeInsets.all(22),
              child: Center(
                child: Text(
                  'No holdings yet. Tap + Holding to add IDX, US, SBN, or Crypto positions.',
                  textAlign: TextAlign.center,
                  style: NaivesTypography.uiText(context, color: c.ink2),
                ),
              ),
            )
          else
            KakeiboPaperSheet(
              children: [
                for (final hv in comp.holdingValuations)
                  Builder(
                    builder: (_) {
                      final h = hv.holding;
                      final replay = summary?.holdingResults[h.id];
                      final st = replay?.priceStaleness ?? PriceStaleness.unknown;
                      final days = replay?.daysSincePriceUpdate;
                      final stColor = switch (st) {
                        PriceStaleness.fresh => c.sage,
                        PriceStaleness.aging => c.ochre,
                        PriceStaleness.stale => c.vermilion,
                        PriceStaleness.unknown => c.ink3,
                      };
                      final shortSym = h.symbol.length > 4
                          ? h.symbol.substring(0, 4)
                          : h.symbol;
                      return InkWell(
                        onTap: () => showHoldingHistorySheet(
                          context,
                          store: store,
                          holding: h,
                          onToast: onToast,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: c.indigoBg,
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: c.indigo.withValues(alpha: 0.25),
                                  ),
                                ),
                                child: Text(
                                  shortSym,
                                  style: NaivesTypography.money(
                                    context,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: c.indigo,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${h.symbol} • ${h.name}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NaivesTypography.uiText(
                                        context,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Wrap(
                                      spacing: 5,
                                      runSpacing: 2,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        NaivesPill(text: h.broker),
                                        if (days != null)
                                          NaivesPill(
                                            text: '${days}d',
                                            color: stColor,
                                            background:
                                                stColor.withValues(alpha: 0.12),
                                          ),
                                        if (replay?.xirrPct != null)
                                          NaivesPill(
                                            text:
                                                'XIRR ${IdrFormatters.formatPercent(replay!.xirrPct!, showPlus: true)}',
                                            color: replay.xirrPct! >= 6.0
                                                ? c.sage
                                                : c.ochre,
                                            background: replay.xirrPct! >= 6.0
                                                ? c.sageBg
                                                : c.ochreBg,
                                          ),
                                        Text(
                                          'Qty ${h.quantity == h.quantity.truncateToDouble() ? IdrFormatters.formatInt(h.quantity.round()) : h.quantity}${h.currency == Currency.usd ? ' • FX ${IdrFormatters.formatInt(h.tradeFxRate)}' : ''}',
                                          style: NaivesTypography.money(
                                            context,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w500,
                                            color: c.ink2,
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
                                      hv.marketValueIdr,
                                      masked: masked,
                                    ),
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
                                      color: hv.nativeReturnPct >= 0
                                          ? c.sage
                                          : c.vermilion,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(width: 3),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: c.ink3,
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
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
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.65)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: NaivesTypography.uiText(
                context,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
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
