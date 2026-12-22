import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/models/finance_models.dart';
import '../../core/money/money_math.dart';
import '../../core/state/fin_os_store.dart';
import '../../core/theme/fin_theme.dart';

class OverviewScreen extends StatelessWidget {
  const OverviewScreen({
    super.key,
    required this.store,
    required this.onJumpToTab,
  });

  final FinOsStore store;
  final ValueChanged<int> onJumpToTab;

  @override
  Widget build(BuildContext context) {
    final nw = store.netWorth;
    final fire = store.fireProjection;
    final snapshots = store.snapshot.snapshots;

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          floating: true,
          title: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'FinOS',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              Text(
                'Two-Ledger Wealth & Cashflow',
                style: TextStyle(fontSize: 12, color: FinColors.muted),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                await store.recordMonthlyNetWorthSnapshot();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Net-worth rollup snapshot saved to SQLite'),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.bookmark_add_outlined, size: 18),
              label: const Text('Snapshot'),
            ),
          ],
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              // Hero True Net Worth Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'TRUE NET WORTH (ZERO DOUBLE-COUNT)',
                            style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 0.6,
                              fontWeight: FontWeight.w700,
                              color: FinColors.muted,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: FinColors.cyan.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'USD ${NumberFormat('#,##0', 'id_ID').format(store.config.usdIdrRate)}',
                              style: FinTextStyles.monoAmount(
                                11,
                                color: FinColors.cyan,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        MoneyMath.format(nw.trueNetWorthIdr, CurrencyCode.idr),
                        style: FinTextStyles.monoAmount(
                          28,
                          weight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _BridgePill(
                              label: 'Liquid Cash',
                              value: MoneyMath.formatCompact(
                                nw.liquidCashIdr,
                                CurrencyCode.idr,
                              ),
                              color: FinColors.emerald,
                              onTap: () => onJumpToTab(1),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _BridgePill(
                              label: 'CC & Cicilan',
                              value: '-${MoneyMath.formatCompact(nw.shortTermDebtIdr, CurrencyCode.idr)}',
                              color: FinColors.coral,
                              onTap: () => onJumpToTab(1),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _BridgePill(
                              label: 'Portfolio',
                              value: MoneyMath.formatCompact(
                                nw.portfolioIdr,
                                CurrencyCode.idr,
                              ),
                              color: FinColors.violet,
                              onTap: () => onJumpToTab(2),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Monthly Cashflow Separation Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'This Month Cashflow',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _StatRow(
                        label: 'Income',
                        value: MoneyMath.format(
                          nw.monthlyIncomeIdr,
                          CurrencyCode.idr,
                        ),
                        color: FinColors.emerald,
                      ),
                      const SizedBox(height: 8),
                      _StatRow(
                        label: 'Spending (+ Posted Cicilan)',
                        value: MoneyMath.format(
                          nw.monthlyExpenseIdr,
                          CurrencyCode.idr,
                        ),
                        color: FinColors.coral,
                      ),
                      const SizedBox(height: 8),
                      _StatRow(
                        label: 'Investment Funding (Excluded from Spend)',
                        value: MoneyMath.format(
                          nw.monthlyInvestmentFundingIdr,
                          CurrencyCode.idr,
                        ),
                        color: FinColors.cyan,
                      ),
                      const Divider(height: 20),
                      _StatRow(
                        label: 'Net Monthly Surplus',
                        value: MoneyMath.format(
                          nw.monthlySavingsIdr,
                          CurrencyCode.idr,
                        ),
                        color: nw.monthlySavingsIdr >= 0
                            ? FinColors.emerald
                            : FinColors.coral,
                        bold: true,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // FIRE Projection Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'FIRE Progress',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            fire.reached
                                ? 'REACHED'
                                : '~${fire.yearsToFire} yrs at current surplus',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: FinColors.amber,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: fire.progressRatio,
                          minHeight: 9,
                          color: FinColors.emerald,
                          backgroundColor: FinColors.borderDark,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${(fire.progressRatio * 100).toStringAsFixed(1)}% of target',
                            style: const TextStyle(
                              fontSize: 12,
                              color: FinColors.muted,
                            ),
                          ),
                          Text(
                            'Target ${MoneyMath.formatCompact(fire.fireTargetIdr, CurrencyCode.idr)}',
                            style: FinTextStyles.monoAmount(
                              12,
                              color: FinColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Allocation by Asset Class
              if (nw.allocationByClassIdr.isNotEmpty) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Portfolio Allocation',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ...nw.allocationByClassIdr.entries.map((e) {
                          final pct = nw.portfolioIdr > 0
                              ? (e.value / nw.portfolioIdr)
                              : 0.0;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      e.key.label,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                    Text(
                                      '${MoneyMath.formatCompact(e.value, CurrencyCode.idr)} (${(pct * 100).toStringAsFixed(0)}%)',
                                      style: FinTextStyles.monoAmount(12),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: LinearProgressIndicator(
                                    value: pct.clamp(0.0, 1.0),
                                    minHeight: 6,
                                    color: FinColors.violet,
                                    backgroundColor: FinColors.borderDark,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Monthly Net Worth History
              if (snapshots.isNotEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Net Worth History',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...snapshots.reversed.take(5).map((s) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  DateFormat('dd MMM yyyy').format(s.date),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: FinColors.muted,
                                  ),
                                ),
                                Text(
                                  MoneyMath.format(
                                    s.netWorthIdr,
                                    CurrencyCode.idr,
                                  ),
                                  style: FinTextStyles.monoAmount(13),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ],
    );
  }
}

class _BridgePill extends StatelessWidget {
  const _BridgePill({
    required this.label,
    required this.value,
    required this.color,
    required this.onTap,
  });

  final String label;
  final String value;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.28)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: color)),
            const SizedBox(height: 3),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FinTextStyles.monoAmount(13),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.label,
    required this.value,
    required this.color,
    this.bold = false,
  });

  final String label;
  final String value;
  final Color color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ),
        Text(
          value,
          style: FinTextStyles.monoAmount(
            13,
            weight: bold ? FontWeight.w800 : FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}
