import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../mascot/naives_mascot.dart';
import '../motion/naives_motion.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../widgets/household_lens_switcher.dart';
import '../widgets/naives_charts.dart';
import 'crud_sheets.dart';
import 'quick_record_sheet.dart';

/// Tab 3: Wealth & Portfolio — Tokyo Kakeibo Craft (v5.0):
/// - Capital Hero with active persona `NaivesMascot(mood: portfolioGrow)`
/// - Hairline 2-column Market P&L vs FX Translation P&L readout (zero nested heavy boxes)
/// - IDR vs USD Exposure Bar + Allocation Ring + hairline-divided Holdings `KakeiboPaperSheet`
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
    final masked = store.settings.privacyMode;
    final palette = c.isDark
        ? InteractiveDonutChart.darkPalette
        : InteractiveDonutChart.palette;

    final totalPnl = comp.holdingsMarketValueIdr - comp.costBasisFrozenIdr;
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
          const SizedBox(height: 8),
          HouseholdLensSwitcher(
            activeLens: store.activeLens,
            onChanged: store.setLens,
            eliminatedSpouseTransferIdr: comp.eliminatedSpouseTransferIdr,
            meLabel: store.identity.selfName,
            partnerLabel: store.identity.partnerName,
          ),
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
                      final shortSym = h.symbol.length > 4
                          ? h.symbol.substring(0, 4)
                          : h.symbol;
                      return InkWell(
                        onTap: () => showHoldingCrudSheet(
                          context,
                          store: store,
                          onToast: onToast,
                          editing: h,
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
