import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../../domain/portfolio_engine.dart';
import '../../domain/uuid_v7.dart';
import '../../domain/wib_clock.dart';
import '../motion/naives_motion.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../widgets/idr_input_formatter.dart';
import 'crud_sheets.dart';
import 'quick_record_sheet.dart';

/// Dead-simple `+ Trade` Logger sheet supporting `BUY | SELL | DIVIDEND | FEE | TAX | SPLIT`,
/// IDX `1 Lot = 100 Shares` toggle, 1-tap Indonesian tax/fee presets, frozen trade FX,
/// and optional atomic RDN cash sync.
Future<void> showTradeLoggerSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
  PortfolioHolding? initialHolding,
  PortfolioActivity? editingActivity,
}) {
  if (store.isReadOnlyPartnerView) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  if (initialHolding != null &&
      !store.canEditOwnedRecord(initialHolding.ownerUserId)) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  if (editingActivity != null &&
      !store.canEditOwnedRecord(editingActivity.ownerUserId)) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  final holdings = store.writableHoldings.where((h) => !h.isDeleted).toList();
  if (holdings.isEmpty) {
    onToast('Add a holding first using + Holding');
    return Future.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _TradeLoggerSheetBody(
      store: store,
      onToast: onToast,
      holdings: holdings,
      initialHolding: initialHolding,
      editingActivity: editingActivity,
    ),
  );
}

class _TradeLoggerSheetBody extends StatefulWidget {
  const _TradeLoggerSheetBody({
    required this.store,
    required this.onToast,
    required this.holdings,
    this.initialHolding,
    this.editingActivity,
  });

  final NaivesStore store;
  final ToastCallback onToast;
  final List<PortfolioHolding> holdings;
  final PortfolioHolding? initialHolding;
  final PortfolioActivity? editingActivity;

  @override
  State<_TradeLoggerSheetBody> createState() => _TradeLoggerSheetBodyState();
}

class _TradeLoggerSheetBodyState extends State<_TradeLoggerSheetBody> {
  late String _holdingId;
  late PortfolioActivityType _type;
  late String _activityDate;
  late bool _lotMode;
  TradeTaxPreset _preset = TradeTaxPreset.none;
  late bool _syncRdn;
  String? _rdnAccountId;
  bool _saving = false;

  late final TextEditingController _qtyCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _feeCtrl;
  late final TextEditingController _taxCtrl;
  late final TextEditingController _fxCtrl;
  late final TextEditingController _noteCtrl;

  PortfolioHolding get _selectedHolding => widget.holdings.firstWhere(
        (h) => h.id == _holdingId,
        orElse: () => widget.holdings.first,
      );

  @override
  void initState() {
    super.initState();
    final ed = widget.editingActivity;
    final initial = ed != null
        ? widget.holdings.firstWhere(
            (h) => h.id == ed.holdingId,
            orElse: () => widget.holdings.first,
          )
        : (widget.initialHolding ?? widget.holdings.first);

    _holdingId = initial.id;
    _type = ed?.activityType ?? PortfolioActivityType.buy;
    _activityDate = ed?.activityDate ?? widget.store.clock.todayIso();
    _lotMode = initial.assetClass == PortfolioAssetClass.idxStocks &&
        ed == null &&
        (_type == PortfolioActivityType.buy ||
            _type == PortfolioActivityType.sell);

    final rdns = widget.store.writableRdnAccounts;
    _rdnAccountId = (initial.rdnAccountId != null &&
            rdns.any((a) => a.id == initial.rdnAccountId))
        ? initial.rdnAccountId
        : (rdns.isNotEmpty ? rdns.first.id : null);
    _syncRdn = ed != null
        ? (ed.linkedTxId != null && ed.linkedTxId!.isNotEmpty)
        : false;

    _qtyCtrl = TextEditingController(
      text: ed != null && ed.quantity > 0 ? _fmtNum(ed.quantity) : '',
    );
    _priceCtrl = TextEditingController(
      text: ed != null && ed.unitPriceNative > 0
          ? _fmtNum(ed.unitPriceNative)
          : (initial.currentPriceNative > 0
              ? _fmtNum(initial.currentPriceNative)
              : ''),
    );
    _feeCtrl = TextEditingController(
      text: ed != null && ed.feeNative > 0 ? _fmtNum(ed.feeNative) : '0',
    );
    _taxCtrl = TextEditingController(
      text: ed != null && ed.taxNative > 0 ? _fmtNum(ed.taxNative) : '0',
    );
    _fxCtrl = TextEditingController(
      text: IdrFormatters.formatInt(
        ed != null && ed.fxRate > 0
            ? ed.fxRate
            : (initial.currency == Currency.usd
                ? widget.store.settings.usdIdr
                : 1),
      ),
    );
    _noteCtrl = TextEditingController(text: ed?.note ?? '');
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _priceCtrl.dispose();
    _feeCtrl.dispose();
    _taxCtrl.dispose();
    _fxCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  String _fmtNum(double v) =>
      v == v.truncateToDouble() ? v.round().toString() : v.toString();

  double _parseDouble(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.')) ?? 0.0;

  double get _rawQty => _parseDouble(_qtyCtrl.text);

  double get _effectiveShares =>
      (_lotMode &&
              (_type == PortfolioActivityType.buy ||
                  _type == PortfolioActivityType.sell))
          ? _rawQty * 100.0
          : _rawQty;

  double get _unitPrice => _parseDouble(_priceCtrl.text);

  double get _grossNative {
    if (_type == PortfolioActivityType.split) return 0;
    if (_type == PortfolioActivityType.fee ||
        _type == PortfolioActivityType.tax) {
      return _unitPrice;
    }
    if (_type == PortfolioActivityType.dividend && _effectiveShares <= 0) {
      return _unitPrice;
    }
    return _effectiveShares * _unitPrice;
  }

  void _applyPreset(TradeTaxPreset preset) {
    setState(() {
      _preset = preset;
      final res = preset.compute(_grossNative);
      _feeCtrl.text = res.feeNative == res.feeNative.roundToDouble()
          ? res.feeNative.round().toString()
          : res.feeNative.toStringAsFixed(2);
      _taxCtrl.text = res.taxNative == res.taxNative.roundToDouble()
          ? res.taxNative.round().toString()
          : res.taxNative.toStringAsFixed(2);
    });
  }

  void _recalcPresetIfActive() {
    if (_preset == TradeTaxPreset.none) {
      setState(() {});
      return;
    }
    final res = _preset.compute(_grossNative);
    _feeCtrl.text = res.feeNative == res.feeNative.roundToDouble()
        ? res.feeNative.round().toString()
        : res.feeNative.toStringAsFixed(2);
    _taxCtrl.text = res.taxNative == res.taxNative.roundToDouble()
        ? res.taxNative.round().toString()
        : res.taxNative.toStringAsFixed(2);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final h = _selectedHolding;
    final rdns = widget.store.writableRdnAccounts;
    final isUsd = h.currency == Currency.usd;
    final fx = isUsd
        ? (IdrFormatters.readFormattedInt(_fxCtrl.text) > 0
            ? IdrFormatters.readFormattedInt(_fxCtrl.text)
            : widget.store.settings.usdIdr)
        : 1;
    final feeNative = _parseDouble(_feeCtrl.text);
    final taxNative = _parseDouble(_taxCtrl.text);
    final isBuySell = _type == PortfolioActivityType.buy ||
        _type == PortfolioActivityType.sell;
    final isFeeTaxOnly = _type == PortfolioActivityType.fee ||
        _type == PortfolioActivityType.tax;
    final isSplit = _type == PortfolioActivityType.split;

    final estimatedNetNative = switch (_type) {
      PortfolioActivityType.buy => _grossNative + feeNative + taxNative,
      PortfolioActivityType.sell ||
      PortfolioActivityType.dividend =>
        _grossNative - feeNative - taxNative,
      PortfolioActivityType.fee || PortfolioActivityType.tax => _grossNative,
      PortfolioActivityType.split => 0.0,
    };
    final estimatedIdr = (estimatedNetNative * fx).round();

    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.90,
        ),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: c.borderStrong)),
        ),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          18 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: c.borderStrong,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.editingActivity != null ? 'Edit Activity' : 'Log Trade',
                    style: NaivesTypography.display(
                      context,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: c.ink2, size: 20),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Activity type chips (Wrap — zero horizontal overflow)
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final t in PortfolioActivityType.values)
                          ChoiceChip(
                            label: Text(
                              t.dbValue,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            selected: _type == t,
                            onSelected: (_) => setState(() {
                              _type = t;
                              if (t == PortfolioActivityType.buy &&
                                  h.assetClass == PortfolioAssetClass.idxStocks) {
                                _applyPreset(TradeTaxPreset.idxBuy);
                              } else if (t == PortfolioActivityType.sell &&
                                  h.assetClass == PortfolioAssetClass.idxStocks) {
                                _applyPreset(TradeTaxPreset.idxSell);
                              } else if (t == PortfolioActivityType.dividend &&
                                  (h.assetClass ==
                                          PortfolioAssetClass.reksadanaSbn ||
                                      h.assetClass ==
                                          PortfolioAssetClass.sbnObligasi)) {
                                _applyPreset(TradeTaxPreset.sbnCoupon);
                              } else if (t == PortfolioActivityType.dividend &&
                                  h.assetClass == PortfolioAssetClass.deposito) {
                                _applyPreset(TradeTaxPreset.depositoInterest);
                              }
                            }),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Holding + Date row
                    Row(
                      children: [
                        Expanded(
                          flex: 6,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _holdingId,
                            decoration:
                                const InputDecoration(labelText: 'Holding'),
                            items: widget.holdings
                                .map(
                                  (item) => DropdownMenuItem(
                                    value: item.id,
                                    child: Text(
                                      '${item.symbol} (${item.currency.dbValue})',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              final next = widget.holdings.firstWhere(
                                (item) => item.id == v,
                              );
                              setState(() {
                                _holdingId = v;
                                _lotMode = next.assetClass ==
                                        PortfolioAssetClass.idxStocks &&
                                    isBuySell;
                                _fxCtrl.text = IdrFormatters.formatInt(
                                  next.currency == Currency.usd
                                      ? widget.store.settings.usdIdr
                                      : 1,
                                );
                                if (next.rdnAccountId != null &&
                                    rdns.any((a) => a.id == next.rdnAccountId)) {
                                  _rdnAccountId = next.rdnAccountId;
                                }
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 5,
                          child: InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: DateTime.tryParse(_activityDate) ??
                                    widget.store.clock.nowWib(),
                                firstDate: DateTime(2010),
                                lastDate: DateTime(2040),
                              );
                              if (picked != null) {
                                setState(() {
                                  _activityDate =
                                      WibClock.formatIsoDate(picked);
                                });
                              }
                            },
                            child: InputDecorator(
                              decoration:
                                  const InputDecoration(labelText: 'Date'),
                              child: Text(
                                _activityDate,
                                style: NaivesTypography.money(
                                  context,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // IDX Lot toggle for Buy/Sell
                    if (isBuySell &&
                        h.assetClass == PortfolioAssetClass.idxStocks)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Material(
                          type: MaterialType.transparency,
                          child: SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(
                              'IDX Lot Mode (1 Lot = 100 Shares)',
                              style: NaivesTypography.uiText(
                                context,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: _rawQty > 0
                                ? Text(
                                    '${_fmtNum(_rawQty)} ${_lotMode ? 'lot' : 'shares'} = ${_fmtNum(_effectiveShares)} shares',
                                    style: NaivesTypography.uiText(
                                      context,
                                      fontSize: 10.5,
                                      color: c.sage,
                                    ),
                                  )
                                : null,
                            value: _lotMode,
                            activeThumbColor: c.sage,
                            onChanged: (v) {
                              setState(() => _lotMode = v);
                              _recalcPresetIfActive();
                            },
                          ),
                        ),
                      ),

                    // Qty + Price row
                    Row(
                      children: [
                        if (!isFeeTaxOnly) ...[
                          Expanded(
                            child: TextField(
                              controller: _qtyCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: InputDecoration(
                                labelText: isSplit
                                    ? 'Split Ratio (e.g. 2 = 2:1)'
                                    : _type == PortfolioActivityType.dividend
                                        ? 'Shares (opt)'
                                        : _lotMode
                                            ? 'Lots'
                                            : 'Quantity',
                              ),
                              onChanged: (_) => _recalcPresetIfActive(),
                            ),
                          ),
                          if (!isSplit) const SizedBox(width: 8),
                        ],
                        if (!isSplit)
                          Expanded(
                            child: TextField(
                              controller: _priceCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: InputDecoration(
                                labelText: _type ==
                                        PortfolioActivityType.dividend
                                    ? (_rawQty > 0
                                        ? 'Div / Share (${h.currency.dbValue})'
                                        : 'Total Div (${h.currency.dbValue})')
                                    : isFeeTaxOnly
                                        ? 'Amount (${h.currency.dbValue})'
                                        : 'Price (${h.currency.dbValue})',
                              ),
                              onChanged: (_) => _recalcPresetIfActive(),
                            ),
                          ),
                      ],
                    ),

                    // Tax/Fee preset dropdown (not for split)
                    if (!isSplit && !isFeeTaxOnly) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<TradeTaxPreset>(
                        isExpanded: true,
                        initialValue: _preset,
                        decoration: const InputDecoration(
                          labelText: 'Indonesian Tax / Fee Preset',
                        ),
                        items: TradeTaxPreset.values
                            .map(
                              (p) => DropdownMenuItem(
                                value: p,
                                child: Text(
                                  p.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (p) {
                          if (p != null) _applyPreset(p);
                        },
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _feeCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Fee (${h.currency.dbValue})',
                              ),
                              onChanged: (_) =>
                                  setState(() => _preset = TradeTaxPreset.none),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _taxCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Tax (${h.currency.dbValue})',
                              ),
                              onChanged: (_) =>
                                  setState(() => _preset = TradeTaxPreset.none),
                            ),
                          ),
                        ],
                      ),
                    ],

                    if (isUsd && !isSplit) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: _fxCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [IdrThousandsInputFormatter()],
                        decoration: const InputDecoration(
                          labelText: 'Trade-Date FX (1 USD in IDR — frozen)',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ],

                    if (rdns.isNotEmpty && !isSplit) ...[
                      const SizedBox(height: 6),
                      Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text(
                            'Sync RDN Cash Balance',
                            style: NaivesTypography.uiText(
                              context,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            _type == PortfolioActivityType.buy
                                ? 'Deducts total debit from RDN (out of living burn)'
                                : _type == PortfolioActivityType.sell
                                    ? 'Credits net proceeds back to RDN'
                                    : _type == PortfolioActivityType.dividend
                                        ? 'Credits net dividend/coupon to RDN'
                                        : 'Deducts fee/tax from RDN',
                            style: TextStyle(fontSize: 10.5, color: c.ink2),
                          ),
                          value: _syncRdn,
                          activeThumbColor: c.sage,
                          onChanged: (v) => setState(() => _syncRdn = v),
                        ),
                      ),
                      if (_syncRdn)
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: _rdnAccountId ?? rdns.first.id,
                          decoration:
                              const InputDecoration(labelText: 'RDN Account'),
                          items: rdns
                              .map(
                                (r) => DropdownMenuItem(
                                  value: r.id,
                                  child: Text(
                                    r.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setState(() => _rdnAccountId = v),
                        ),
                    ],

                    const SizedBox(height: 8),
                    TextField(
                      controller: _noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Note (optional)',
                        hintText: 'Broker order ref / coupon period',
                      ),
                    ),

                    if (!isSplit && estimatedIdr != 0) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: c.elevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: c.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _type == PortfolioActivityType.buy
                                    ? 'Est. Total Debit'
                                    : _type == PortfolioActivityType.sell
                                        ? 'Est. Net Proceeds'
                                        : _type == PortfolioActivityType.dividend
                                            ? 'Est. Net Dividend'
                                            : 'Est. Charge',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NaivesTypography.uiText(
                                  context,
                                  fontSize: 11.5,
                                  color: c.ink2,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: Text(
                                  IdrFormatters.formatRp(estimatedIdr),
                                  style: NaivesTypography.money(
                                    context,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: (_type == PortfolioActivityType.sell ||
                                            _type ==
                                                PortfolioActivityType.dividend)
                                        ? c.sage
                                        : c.ink,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (widget.editingActivity != null) ...[
                  OutlinedButton(
                    onPressed: _saving
                        ? null
                        : () async {
                            setState(() => _saving = true);
                            await widget.store.deletePortfolioActivityAndReplay(
                              widget.editingActivity!.id,
                            );
                            if (!context.mounted) return;
                            Navigator.of(context).pop();
                            widget.onToast(
                              'Deleted ${widget.editingActivity!.activityType.dbValue} & replayed ${h.symbol}',
                            );
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: c.vermilion,
                      side: BorderSide(color: c.vermilion),
                    ),
                    child: const Text('Delete'),
                  ),
                  const SizedBox(width: 8),
                ] else ...[
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          _saving ? null : () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: _saving
                        ? null
                        : () async {
                            final qty = isFeeTaxOnly
                                ? 0.0
                                : (isSplit ? _rawQty : _effectiveShares);
                            final price = isSplit ? 0.0 : _unitPrice;
                            if (isBuySell && (qty <= 0 || price <= 0)) {
                              widget.onToast('Enter valid quantity and price');
                              return;
                            }
                            if (isSplit && qty <= 0) {
                              widget.onToast('Enter split ratio > 0 (e.g. 2)');
                              return;
                            }
                            if (!isBuySell && !isSplit && price <= 0) {
                              widget.onToast('Enter amount > 0');
                              return;
                            }
                            setState(() => _saving = true);
                            try {
                              final nowTs = widget.store.clock.nowIsoTimestamp();
                              final ed = widget.editingActivity;
                              final act = PortfolioActivity(
                                id: ed?.id ?? UuidV7.generate(),
                                holdingId: h.id,
                                activityDate: _activityDate,
                                activityType: _type,
                                quantity: qty,
                                unitPriceNative: price,
                                feeNative: _type == PortfolioActivityType.fee
                                    ? price
                                    : (isSplit ? 0 : feeNative),
                                taxNative: _type == PortfolioActivityType.tax
                                    ? price
                                    : (isSplit ? 0 : taxNative),
                                fxRate: isUsd ? fx : 1,
                                linkedTxId: ed?.linkedTxId,
                                note: _noteCtrl.text.trim(),
                                createdAt: ed?.createdAt ?? nowTs,
                                householdId: ed?.householdId ?? h.householdId,
                                ownerUserId: ed?.ownerUserId ?? h.ownerUserId,
                                visibility: ed?.visibility ?? h.visibility,
                                createdByUserId: ed?.createdByUserId,
                                createdByName: ed?.createdByName ?? '',
                              );
                              await widget.store.addPortfolioActivity(
                                act,
                                syncRdnCash: _syncRdn && !isSplit,
                                rdnAccountId: _rdnAccountId,
                              );
                              if (!context.mounted) return;
                              Navigator.of(context).pop();
                              widget.onToast(
                                '${ed != null ? 'Updated' : 'Logged'} ${_type.dbValue} ${h.symbol} (replayed)',
                              );
                            } catch (e) {
                              if (mounted) setState(() => _saving = false);
                              widget.onToast('Trade save failed: $e');
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: c.sage,
                      foregroundColor: c.onPrimary,
                    ),
                    child: Text(
                      widget.editingActivity != null
                          ? 'Save & Replay'
                          : 'Save Trade',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Holding detail & chronological trade history sheet showing full
/// Total Return Attribution (`Market + FX + Realized + Div − Fees − Tax = Total Return`),
/// XIRR vs 6.0% SBN benchmark, and 1-tap edit/delete with automatic deterministic replay.
Future<void> showHoldingHistorySheet(
  BuildContext context, {
  required NaivesStore store,
  required PortfolioHolding holding,
  required ToastCallback onToast,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => ListenableBuilder(
      listenable: store,
      builder: (ctx, _) {
        final c = NaivesColors.of(ctx);
        final summary = store.computed.portfolioSummary;
        final replay = summary?.holdingResults[holding.id];
        final h = replay?.holding ?? holding;
        final acts = (replay?.activities ?? const <PortfolioActivity>[])
            .reversed
            .toList();
        final masked = store.settings.privacyMode;

        return SafeArea(
          top: false,
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.88,
            ),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: c.borderStrong)),
            ),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: c.borderStrong,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${h.symbol} • ${h.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NaivesTypography.display(
                              ctx,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${h.broker} • ${h.assetClass.dbValue}${replay?.isEventSourced == true ? ' • Event-Sourced' : ' • Legacy Snapshot'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: c.ink2),
                          ),
                        ],
                      ),
                    ),
                    if (replay?.xirrPct != null)
                      NaivesPill(
                        text:
                            'XIRR ${IdrFormatters.formatPercent(replay!.xirrPct!, showPlus: true)}',
                        color: replay.xirrPct! >= 6.0 ? c.sage : c.ochre,
                        background:
                            replay.xirrPct! >= 6.0 ? c.sageBg : c.ochreBg,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (replay != null)
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: c.elevated,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: c.border),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Total Return Attribution',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: c.ink2,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: Text(
                                  IdrFormatters.formatRp(
                                    replay.totalReturnIdr,
                                    masked: masked,
                                    showPlus: true,
                                  ),
                                  style: NaivesTypography.money(
                                    ctx,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: replay.totalReturnIdr >= 0
                                        ? c.sage
                                        : c.vermilion,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Divider(height: 1, color: c.border),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            _AttrItem(
                              label: 'Market',
                              value: IdrFormatters.formatCompactRp(
                                replay.unrealizedMarketPnlIdr,
                                masked: masked,
                                showPlus: true,
                              ),
                            ),
                            _AttrItem(
                              label: 'FX',
                              value: IdrFormatters.formatCompactRp(
                                replay.unrealizedFxPnlIdr,
                                masked: masked,
                                showPlus: true,
                              ),
                            ),
                            _AttrItem(
                              label: 'Realized',
                              value: IdrFormatters.formatCompactRp(
                                replay.realizedPnlIdr,
                                masked: masked,
                                showPlus: true,
                              ),
                            ),
                            _AttrItem(
                              label: 'Div/Coupon',
                              value: IdrFormatters.formatCompactRp(
                                replay.dividendsIdr,
                                masked: masked,
                                showPlus: true,
                              ),
                            ),
                            _AttrItem(
                              label: 'Fees+Tax',
                              value: IdrFormatters.formatCompactRp(
                                -(replay.feesIdr + replay.taxesIdr),
                                masked: masked,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                Text(
                  'TRADE & ACTIVITY HISTORY (${acts.length})',
                  style: NaivesTypography.uiText(
                    ctx,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: c.ink2,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: acts.isEmpty
                      ? Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: c.elevated,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: c.border),
                          ),
                          child: Text(
                            'No trade events yet. Logging your first trade auto-preserves your opening position (${h.quantity} units) to exact Rp 0 diff.',
                            style: TextStyle(fontSize: 11.5, color: c.ink2),
                          ),
                        )
                      : Material(
                          type: MaterialType.transparency,
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: acts.length,
                            separatorBuilder: (_, _) =>
                                Divider(height: 1, color: c.border),
                          itemBuilder: (_, i) {
                            final a = acts[i];
                            final badgeColor = switch (a.activityType) {
                              PortfolioActivityType.buy => c.sage,
                              PortfolioActivityType.sell => c.vermilion,
                              PortfolioActivityType.dividend => c.indigo,
                              PortfolioActivityType.split => c.ochre,
                              _ => c.ink2,
                            };
                            return ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              leading: NaivesPill(
                                text: a.activityType.dbValue,
                                color: badgeColor,
                                background: badgeColor.withValues(alpha: 0.12),
                              ),
                              title: Text(
                                a.activityType == PortfolioActivityType.split
                                    ? 'Ratio ${a.quantity}×'
                                    : '${a.quantity > 0 ? '${a.quantity == a.quantity.truncateToDouble() ? a.quantity.round() : a.quantity} @ ' : ''}${h.currency.dbValue} ${a.unitPriceNative}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NaivesTypography.money(
                                  ctx,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${a.activityDate}${a.linkedTxId != null ? ' • RDN Synced' : ''}${a.note.isNotEmpty ? ' • ${a.note}' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10.5, color: c.ink2),
                              ),
                              trailing: store.canEditOwnedRecord(h.ownerUserId)
                                  ? IconButton(
                                      icon: Icon(
                                        Icons.delete_outline_rounded,
                                        size: 18,
                                        color: c.vermilion,
                                      ),
                                      onPressed: () async {
                                        await store
                                            .deletePortfolioActivityAndReplay(
                                          a.id,
                                        );
                                        onToast(
                                          'Removed ${a.activityType.dbValue} & replayed ${h.symbol}',
                                        );
                                      },
                                    )
                                  : null,
                              onTap: () {
                                if (!store.canEditOwnedRecord(h.ownerUserId)) {
                                  onToast(store.partnerReadOnlyMessage);
                                  return;
                                }
                                Navigator.of(ctx).pop();
                                showTradeLoggerSheet(
                                  context,
                                  store: store,
                                  onToast: onToast,
                                  initialHolding: h,
                                  editingActivity: a,
                                );
                              },
                            );
                          },
                        ),
                      ),
                ),
                const SizedBox(height: 12),
                if (store.canEditOwnedRecord(h.ownerUserId))
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            showHoldingCrudSheet(
                              context,
                              store: store,
                              onToast: onToast,
                              editing: h,
                            );
                          },
                          child: const Text('Edit Holding'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            showTradeLoggerSheet(
                              context,
                              store: store,
                              onToast: onToast,
                              initialHolding: h,
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.sage,
                            foregroundColor: c.onPrimary,
                          ),
                          child: const Text(
                            '+ Log Trade',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: Icon(Icons.lock_outline_rounded, size: 15, color: c.sakura),
                    label: Text(
                      'View only • Owned by ${store.resolveAuthorName(createdByName: h.createdByName, createdByUserId: h.createdByUserId, ownerUserId: h.ownerUserId)}',
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// 1-Screen Batch Price Updater with staleness badges (`< 7d`, `7–14d`, `> 14d`).
Future<void> showBatchPriceUpdateSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
}) {
  if (store.isReadOnlyPartnerView) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  final holdings = store.writableHoldings.where((h) => !h.isDeleted).toList();
  if (holdings.isEmpty) {
    onToast('No holdings owned by you to update yet');
    return Future.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _BatchPriceSheetBody(
      store: store,
      holdings: holdings,
      onToast: onToast,
    ),
  );
}

class _BatchPriceSheetBody extends StatefulWidget {
  const _BatchPriceSheetBody({
    required this.store,
    required this.holdings,
    required this.onToast,
  });

  final NaivesStore store;
  final List<PortfolioHolding> holdings;
  final ToastCallback onToast;

  @override
  State<_BatchPriceSheetBody> createState() => _BatchPriceSheetBodyState();
}

class _BatchPriceSheetBodyState extends State<_BatchPriceSheetBody> {
  final Map<String, TextEditingController> _ctrls = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    for (final h in widget.holdings) {
      _ctrls[h.id] = TextEditingController(
        text: h.currentPriceNative == h.currentPriceNative.truncateToDouble()
            ? h.currentPriceNative.round().toString()
            : h.currentPriceNative.toString(),
      );
    }
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final summary = widget.store.computed.portfolioSummary;

    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: c.borderStrong)),
        ),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          18 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: c.borderStrong,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            Text(
              'Batch Price Update',
              style: NaivesTypography.display(
                context,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Updates live prices & stamps today (${widget.store.clock.todayIso()}) without touching frozen trade FX.',
              style: TextStyle(fontSize: 11, color: c.ink2),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final h in widget.holdings)
                      Builder(
                        builder: (_) {
                          final r = summary?.holdingResults[h.id];
                          final st = r?.priceStaleness ?? PriceStaleness.unknown;
                          final days = r?.daysSincePriceUpdate;
                          final badgeColor = switch (st) {
                            PriceStaleness.fresh => c.sage,
                            PriceStaleness.aging => c.ochre,
                            PriceStaleness.stale => c.vermilion,
                            PriceStaleness.unknown => c.ink3,
                          };
                          final badgeText = days != null ? '${days}d ago' : st.label;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: c.elevated,
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(color: c.border),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          h.symbol,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: NaivesTypography.uiText(
                                            context,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        NaivesPill(
                                          text: badgeText,
                                          color: badgeColor,
                                          background:
                                              badgeColor.withValues(alpha: 0.12),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 132,
                                    child: TextField(
                                      controller: _ctrls[h.id],
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      textAlign: TextAlign.right,
                                      style: NaivesTypography.money(
                                        context,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                      decoration: InputDecoration(
                                        prefixText: '${h.currency.dbValue} ',
                                        isDense: true,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 9,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed:
                        _saving ? null : () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: _saving
                        ? null
                        : () async {
                            setState(() => _saving = true);
                            final map = <String, double>{};
                            for (final h in widget.holdings) {
                              final raw = (_ctrls[h.id]?.text ?? '')
                                  .trim()
                                  .replaceAll(',', '.');
                              final val = double.tryParse(raw);
                              if (val != null && val >= 0 && val.isFinite) {
                                map[h.id] = val;
                              }
                            }
                            final count =
                                await widget.store.batchUpdateHoldingPrices(map);
                            if (!context.mounted) return;
                            Navigator.of(context).pop();
                            widget.onToast('Updated $count holding prices');
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: c.sage,
                      foregroundColor: c.onPrimary,
                    ),
                    child: const Text(
                      'Update Prices',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AttrItem extends StatelessWidget {
  const _AttrItem({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    return RichText(
      text: TextSpan(
        style: NaivesTypography.money(
          context,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: c.ink,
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
