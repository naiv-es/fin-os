import 'package:material_ui/material_ui.dart';
import '../../core/models/finance_models.dart';
import '../../core/money/money_math.dart';
import '../../core/state/fin_os_store.dart';
import '../../core/theme/fin_theme.dart';

class PortfolioScreen extends StatelessWidget {
  const PortfolioScreen({super.key, required this.store});

  final FinOsStore store;

  @override
  Widget build(BuildContext context) {
    final holdings = store.holdings;
    final nw = store.netWorth;
    final totalCostIdr =
        holdings.fold<int>(0, (sum, h) => sum + h.costBasisIdr);
    final totalUnrealizedIdr = nw.portfolioIdr - totalCostIdr;
    final totalReturnPct =
        totalCostIdr > 0 ? (totalUnrealizedIdr / totalCostIdr) * 100 : 0.0;

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          floating: true,
          title: const Text(
            'Portfolio',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          actions: [
            IconButton(
              tooltip: 'Refresh online prices & USD/IDR',
              onPressed: store.isRefreshingPrices
                  ? null
                  : () async {
                      final report = await store.refreshMarketPrices();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Updated ${report.updatedAssets} quotes${report.usdIdrUpdated ? ' + USD/IDR ${report.newUsdIdrRate}' : ''}',
                            ),
                          ),
                        );
                      }
                    },
              icon: store.isRefreshingPrices
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_rounded),
            ),
            TextButton.icon(
              onPressed: () => _showAddAssetSheet(context, store),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Asset'),
            ),
          ],
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'TOTAL PORTFOLIO VALUE',
                        style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 0.6,
                          color: FinColors.muted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        MoneyMath.format(nw.portfolioIdr, CurrencyCode.idr),
                        style: FinTextStyles.monoAmount(
                          26,
                          weight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(
                            '${totalUnrealizedIdr >= 0 ? '+' : ''}${MoneyMath.format(totalUnrealizedIdr, CurrencyCode.idr)}',
                            style: FinTextStyles.monoAmount(
                              13,
                              color: totalUnrealizedIdr >= 0
                                  ? FinColors.emerald
                                  : FinColors.coral,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '(${totalReturnPct >= 0 ? '+' : ''}${totalReturnPct.toStringAsFixed(1)}%)',
                            style: FinTextStyles.monoAmount(
                              13,
                              color: totalUnrealizedIdr >= 0
                                  ? FinColors.emerald
                                  : FinColors.coral,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              ...holdings.map((h) {
                final a = h.asset;
                final positive = h.unrealizedPnlMinor >= 0;
                final pnlColor = positive ? FinColors.emerald : FinColors.coral;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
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
                                      '${a.symbol} • ${a.name}',
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      '${a.assetClass.label} • ${a.broker}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: FinColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    MoneyMath.format(
                                      h.marketValueIdr,
                                      CurrencyCode.idr,
                                    ),
                                    style: FinTextStyles.monoAmount(14),
                                  ),
                                  Text(
                                    '${positive ? '+' : ''}${h.returnPercent.toStringAsFixed(1)}%',
                                    style: FinTextStyles.monoAmount(
                                      12,
                                      color: pnlColor,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Qty ${QuantityScale.format(h.quantityMicro)}  •  Avg ${MoneyMath.format(h.avgCostMinor, a.currency)}  •  Now ${MoneyMath.format(a.currentPriceMinor, a.currency)}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: FinColors.muted,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              OutlinedButton(
                                onPressed: () =>
                                    _showEditPriceDialog(context, store, a),
                                child: const Text('Update Price'),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                onPressed: () =>
                                    _showLogActivitySheet(context, store, a),
                                child: const Text('+ Trade / Div'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ]),
          ),
        ),
      ],
    );
  }

  Future<void> _showEditPriceDialog(
    BuildContext context,
    FinOsStore store,
    InvestmentAsset asset,
  ) async {
    final initial = asset.currency == CurrencyCode.idr
        ? asset.currentPriceMinor.toString()
        : (asset.currentPriceMinor / 100.0).toStringAsFixed(2);
    final ctrl = TextEditingController(text: initial);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Update ${asset.symbol} Price'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Price (${asset.currency.name.toUpperCase()})',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final minor = MoneyMath.parseToMinor(ctrl.text, asset.currency);
              if (minor != null && minor > 0) {
                store.updateAssetPrice(asset.id, minor);
                Navigator.pop(ctx);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _showLogActivitySheet(
    BuildContext context,
    FinOsStore store,
    InvestmentAsset asset,
  ) async {
    final qtyCtrl = TextEditingController();
    final priceCtrl = TextEditingController(
      text: asset.currency == CurrencyCode.idr
          ? asset.currentPriceMinor.toString()
          : (asset.currentPriceMinor / 100.0).toStringAsFixed(2),
    );
    final feeCtrl = TextEditingController(text: '0');
    var actType = ActivityType.buy;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Log Activity — ${asset.symbol}',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<ActivityType>(
                isExpanded: true,
                initialValue: actType,
                decoration: const InputDecoration(labelText: 'Type'),
                items: ActivityType.values
                    .map(
                      (t) => DropdownMenuItem(
                        value: t,
                        child: Text(t.name.toUpperCase()),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setModalState(() => actType = v);
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Quantity (units/shares)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: priceCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText:
                            'Unit Price (${asset.currency.name.toUpperCase()})',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: feeCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Broker Fee (${asset.currency.name.toUpperCase()})',
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () {
                  final qty = QuantityScale.parseDecimal(qtyCtrl.text);
                  final price =
                      MoneyMath.parseToMinor(priceCtrl.text, asset.currency) ??
                          0;
                  final fee =
                      MoneyMath.parseToMinor(feeCtrl.text, asset.currency) ?? 0;
                  if (actType != ActivityType.dividend && qty <= 0) return;
                  store.addInvestmentActivity(
                    assetId: asset.id,
                    type: actType,
                    quantityMicro: qty,
                    unitPriceMinor: price,
                    feeMinor: fee,
                  );
                  Navigator.pop(ctx);
                },
                child: const Text('Save Activity'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAddAssetSheet(
    BuildContext context,
    FinOsStore store,
  ) async {
    final symCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final brokerCtrl = TextEditingController(text: 'Stockbit');
    final priceCtrl = TextEditingController();
    var cls = AssetClass.idxStock;
    var cur = CurrencyCode.idr;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Add Investment Asset',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<AssetClass>(
                      isExpanded: true,
                      initialValue: cls,
                      decoration:
                          const InputDecoration(labelText: 'Asset Class'),
                      items: AssetClass.values
                          .map(
                            (c) => DropdownMenuItem(
                              value: c,
                              child: Text(c.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() {
                            cls = v;
                            cur = (v == AssetClass.usEquity ||
                                    v == AssetClass.crypto)
                                ? CurrencyCode.usd
                                : CurrencyCode.idr;
                          });
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<CurrencyCode>(
                      isExpanded: true,
                      initialValue: cur,
                      decoration: const InputDecoration(labelText: 'Currency'),
                      items: CurrencyCode.values
                          .map(
                            (c) => DropdownMenuItem(
                              value: c,
                              child: Text(c.name.toUpperCase()),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setModalState(() => cur = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: symCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Symbol (e.g. BMRI.JK)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: brokerCtrl,
                      decoration: const InputDecoration(labelText: 'Broker'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Asset Name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Current Price (${cur.name.toUpperCase()})',
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () {
                  final price = MoneyMath.parseToMinor(priceCtrl.text, cur);
                  if (symCtrl.text.trim().isEmpty ||
                      nameCtrl.text.trim().isEmpty ||
                      price == null ||
                      price <= 0) {
                    return;
                  }
                  store.addAsset(
                    InvestmentAsset(
                      id: 'ast_${DateTime.now().microsecondsSinceEpoch}',
                      symbol: symCtrl.text.trim().toUpperCase(),
                      name: nameCtrl.text.trim(),
                      assetClass: cls,
                      broker: brokerCtrl.text.trim(),
                      currency: cur,
                      currentPriceMinor: price,
                      lastPriceUpdatedAt: DateTime.now(),
                    ),
                  );
                  Navigator.pop(ctx);
                },
                child: const Text('Add Asset'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
