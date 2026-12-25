import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/idr_formatters.dart';
import '../../domain/ips_rebalance_engine.dart';
import '../../domain/models.dart';
import '../../domain/uuid_v7.dart';
import '../../domain/wib_clock.dart';
import '../motion/naives_motion.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../widgets/idr_input_formatter.dart';
import '../widgets/kakeibo_pickers.dart';
import 'quick_record_sheet.dart';

/// 3-Mode `+ Add Fixed Asset` / `Edit Fixed Asset` modal sheet:
/// - `Already Owned` (historical balance sheet entry only)
/// - `Cash / CC (CapEx)` (atomically posts `asset_purchase` out of living burn)
/// - `Loan + DP` (atomically creates `FixedAsset` + linked `LoanPayable` + DP leg)
///
/// Editing an existing asset preserves `purchasePriceIdr` as historical SPT cost
/// basis and offers a 1-tap `Apply Suggested Depreciation` chip.
Future<void> showFixedAssetCrudSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
  FixedAsset? editing,
}) {
  if (editing == null && store.isReadOnlyPartnerView) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  if (editing != null && !store.canEditOwnedRecord(editing.ownerUserId)) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _FixedAssetCrudBody(
      store: store,
      onToast: onToast,
      editing: editing,
    ),
  );
}

class _FixedAssetCrudBody extends StatefulWidget {
  const _FixedAssetCrudBody({
    required this.store,
    required this.onToast,
    this.editing,
  });

  final NaivesStore store;
  final ToastCallback onToast;
  final FixedAsset? editing;

  @override
  State<_FixedAssetCrudBody> createState() => _FixedAssetCrudBodyState();
}

class _FixedAssetCrudBodyState extends State<_FixedAssetCrudBody> {
  late FixedAssetAcquisitionMode _mode;
  late FixedAssetCategory _category;
  late String _purchaseDate;
  late RecordVisibility _visibility;
  String? _paymentAccountId;
  String? _sourceTag;
  LoanType _loanType = LoanType.autoLoan;
  bool _saving = false;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _valueCtrl;
  late final TextEditingController _depCtrl;
  late final TextEditingController _sptCodeCtrl;
  late final TextEditingController _noteCtrl;

  // Loan + DP fields
  late final TextEditingController _dpCtrl;
  late final TextEditingController _lenderCtrl;
  late final TextEditingController _monthlyCtrl;
  late final TextEditingController _tenorCtrl;
  late final TextEditingController _dueCtrl;
  late final TextEditingController _aprCtrl;

  @override
  void initState() {
    super.initState();
    final ed = widget.editing;
    _mode = FixedAssetAcquisitionMode.alreadyOwned;
    _category = ed?.assetCategory ?? FixedAssetCategory.vehicle;
    _purchaseDate = ed?.purchaseDate ?? widget.store.clock.todayIso();
    _visibility = ed?.visibility ?? RecordVisibility.shared;

    final accounts = widget.store.writableAccounts
        .where((a) => !a.isArchived && (a.accountType.isLiquid || a.accountType == AccountType.cc))
        .toList();
    _paymentAccountId = widget.store.ownPoolMaster?.id ??
        (accounts.isNotEmpty ? accounts.first.id : null);

    _nameCtrl = TextEditingController(text: ed?.name ?? '');
    _priceCtrl = TextEditingController(
      text: ed != null && ed.purchasePriceIdr > 0
          ? IdrFormatters.formatInt(ed.purchasePriceIdr)
          : '',
    );
    _valueCtrl = TextEditingController(
      text: ed != null && ed.currentValueIdr > 0
          ? IdrFormatters.formatInt(ed.currentValueIdr)
          : '',
    );
    _depCtrl = TextEditingController(
      text: ed != null && ed.depreciationRateBps > 0
          ? (ed.depreciationRateBps / 100.0).toStringAsFixed(1)
          : '',
    );
    _sptCodeCtrl = TextEditingController(
      text: ed?.sptCode ?? _category.defaultSptCode,
    );
    _noteCtrl = TextEditingController(text: ed?.note ?? '');

    _dpCtrl = TextEditingController(text: '0');
    _lenderCtrl = TextEditingController();
    _monthlyCtrl = TextEditingController();
    _tenorCtrl = TextEditingController(text: '36');
    _dueCtrl = TextEditingController(text: '10');
    _aprCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _priceCtrl.dispose();
    _valueCtrl.dispose();
    _depCtrl.dispose();
    _sptCodeCtrl.dispose();
    _noteCtrl.dispose();
    _dpCtrl.dispose();
    _lenderCtrl.dispose();
    _monthlyCtrl.dispose();
    _tenorCtrl.dispose();
    _dueCtrl.dispose();
    _aprCtrl.dispose();
    super.dispose();
  }

  int _readDepBps() {
    final pct = double.tryParse(_depCtrl.text.trim().replaceAll(',', '.'));
    if (pct == null || pct < 0) return 0;
    return (pct * 100).round().clamp(0, 9000);
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final ed = widget.editing;
    final payAccounts = widget.store.writableAccounts
        .where((a) => !a.isArchived && (a.accountType.isLiquid || a.accountType == AccountType.cc))
        .toList();
    final purchasePrice = IdrFormatters.readFormattedInt(_priceCtrl.text);
    final dpAmount = IdrFormatters.readFormattedInt(_dpCtrl.text);
    final autoLoanPrincipal = math.max(0, purchasePrice - dpAmount);
    final linkedLoanBal = ed != null
        ? (widget.store.computed.fixedAssetPositions[ed.id]?.linkedLoanPrincipalIdr ?? 0)
        : 0;

    final depPreview = ed != null
        ? IpsRebalanceEngine.suggestedDepreciatedValue(
            ed.copyWith(
              purchasePriceIdr: purchasePrice > 0 ? purchasePrice : ed.purchasePriceIdr,
              purchaseDate: _purchaseDate,
              depreciationRateBps: _readDepBps(),
            ),
            widget.store.clock.todayIso(),
          )
        : null;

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
                    ed != null ? 'Edit Fixed Asset' : 'Add Fixed Asset',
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
            if (ed == null) ...[
              const SizedBox(height: 6),
              NaivesSegmentBar(
                labels: const ['Owned', 'Cash/CC', 'Loan + DP'],
                selectedIndex: _mode.index,
                onChanged: (i) =>
                    setState(() => _mode = FixedAssetAcquisitionMode.values[i]),
              ),
            ],
            const SizedBox(height: 10),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Asset Name',
                        hintText: 'e.g. Honda HR-V / MacBook Pro / Rumah BSD',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          flex: 6,
                          child: DropdownButtonFormField<FixedAssetCategory>(
                            isExpanded: true,
                            initialValue: _category,
                            decoration:
                                const InputDecoration(labelText: 'Category'),
                            items: FixedAssetCategory.values
                                .map(
                                  (cat) => DropdownMenuItem(
                                    value: cat,
                                    child: Text(
                                      '${cat.emoticon} ${cat.label}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() {
                                _category = v;
                                _sptCodeCtrl.text = v.defaultSptCode;
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 4,
                          child: TextField(
                            controller: _sptCodeCtrl,
                            decoration: const InputDecoration(
                              labelText: 'SPT Kode',
                              hintText: '043',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _priceCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [IdrThousandsInputFormatter()],
                            decoration: const InputDecoration(
                              labelText: 'Purchase Price (SPT)',
                            ),
                            onChanged: (_) => setState(() {
                              if (ed == null && _valueCtrl.text.isEmpty) {
                                _valueCtrl.text = _priceCtrl.text;
                              }
                            }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _valueCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [IdrThousandsInputFormatter()],
                            decoration: const InputDecoration(
                              labelText: 'Fair Value Today',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: DateTime.tryParse(_purchaseDate) ??
                                    widget.store.clock.nowWib(),
                                firstDate: DateTime(1990),
                                lastDate: DateTime(2040),
                              );
                              if (picked != null) {
                                setState(() {
                                  _purchaseDate =
                                      WibClock.formatIsoDate(picked);
                                });
                              }
                            },
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Acquisition Date',
                              ),
                              child: Text(
                                _purchaseDate,
                                style: NaivesTypography.money(
                                  context,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 5,
                          child: TextField(
                            controller: _depCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Deprec. %/yr (opt)',
                              hintText: '15.0',
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                      ],
                    ),

                    if (ed != null &&
                        _readDepBps() > 0 &&
                        depPreview != null &&
                        depPreview != ed.currentValueIdr) ...[
                      const SizedBox(height: 8),
                      InkWell(
                        onTap: () => setState(() {
                          _valueCtrl.text = IdrFormatters.formatInt(depPreview);
                        }),
                        borderRadius: BorderRadius.circular(11),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: c.ochreBg,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: c.ochre.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            'Apply Suggested Fair Value: ${IdrFormatters.formatRp(depPreview)} (preserves SPT cost basis)',
                            style: NaivesTypography.uiText(
                              context,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: c.ochre,
                            ),
                          ),
                        ),
                      ),
                    ],

                    if (ed != null && linkedLoanBal > 0) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: c.indigoBg,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: c.indigo.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          'Linked Contra-Loan: ${IdrFormatters.formatRp(linkedLoanBal)} remaining',
                          style: NaivesTypography.money(
                            context,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: c.indigo,
                          ),
                        ),
                      ),
                    ],

                    if (ed == null &&
                        _mode != FixedAssetAcquisitionMode.alreadyOwned &&
                        payAccounts.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      AccountDropdownField(
                        accounts: payAccounts,
                        selectedId: _paymentAccountId ?? payAccounts.first.id,
                        positions: widget.store.computed.positions,
                        masked: widget.store.settings.privacyMode,
                        label: _mode == FixedAssetAcquisitionMode.boughtCashOrCc
                            ? 'Pay From (CapEx, excluded from burn)'
                            : 'Down Payment Account',
                        height: 48,
                        onSelected: (id) =>
                            setState(() => _paymentAccountId = id),
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: PaymentSourceTagDropdownField(
                          tags: widget.store.availablePaymentSourceTags,
                          selectedTag: _sourceTag,
                          compact: true,
                          onSelected: (t) => setState(() => _sourceTag = t),
                        ),
                      ),
                    ],

                    if (ed == null &&
                        _mode == FixedAssetAcquisitionMode.financedWithLoan) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _dpCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: [IdrThousandsInputFormatter()],
                              decoration: const InputDecoration(
                                labelText: 'Down Payment (Rp)',
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Loan Principal',
                              ),
                              child: Text(
                                IdrFormatters.formatRp(autoLoanPrincipal),
                                style: NaivesTypography.money(
                                  context,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: c.ochre,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _lenderCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Lender',
                                hintText: 'BCA Finance / KPR',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: DropdownButtonFormField<LoanType>(
                              isExpanded: true,
                              initialValue: _loanType,
                              decoration:
                                  const InputDecoration(labelText: 'Loan Type'),
                              items: LoanType.values
                                  .map(
                                    (t) => DropdownMenuItem(
                                      value: t,
                                      child: Text(
                                        t.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11.5),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => _loanType = v);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            flex: 5,
                            child: TextField(
                              controller: _monthlyCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: [IdrThousandsInputFormatter()],
                              decoration: const InputDecoration(
                                labelText: 'Monthly (Rp)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _tenorCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Tenor',
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _dueCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Due',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _aprCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Loan APR % (optional)',
                          hintText: 'e.g. 6.5 (auto-splits P+I on payment)',
                        ),
                      ),
                    ],

                    const SizedBox(height: 8),
                    TextField(
                      controller: _noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Note (optional)',
                        hintText: 'Plate / serial / certificate ref',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Visibility:',
                          style: TextStyle(fontSize: 11.5, color: c.ink2),
                        ),
                        for (final v in RecordVisibility.values)
                          ChoiceChip(
                            label: Text(
                              v.label,
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: _visibility == v,
                            onSelected: (_) => setState(() => _visibility = v),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (ed != null) ...[
                  OutlinedButton(
                    onPressed: _saving
                        ? null
                        : () async {
                            await widget.store.deleteFixedAsset(ed.id);
                            if (!context.mounted) return;
                            Navigator.of(context).pop();
                            widget.onToast(
                              'Removed ${ed.name}',
                              onUndo: () => widget.store.saveFixedAsset(ed),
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
                    onPressed: _saving ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: c.sage,
                      foregroundColor: c.onPrimary,
                    ),
                    child: Text(
                      ed != null ? 'Save Asset' : 'Create Asset',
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

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      widget.onToast('Asset name required');
      return;
    }
    final price = IdrFormatters.readFormattedInt(_priceCtrl.text);
    final rawVal = IdrFormatters.readFormattedInt(_valueCtrl.text);
    final fairValue = rawVal > 0 ? rawVal : price;
    if (fairValue <= 0 && price <= 0) {
      widget.onToast('Enter purchase price or fair value > 0');
      return;
    }
    final nowTs = widget.store.clock.nowIsoTimestamp();
    final ed = widget.editing;
    final asset = FixedAsset(
      id: ed?.id ?? UuidV7.generate(),
      name: name,
      assetCategory: _category,
      purchaseDate: _purchaseDate,
      purchasePriceIdr: price > 0 ? price : fairValue,
      currentValueIdr: fairValue,
      depreciationRateBps: _readDepBps(),
      sptCode: _sptCodeCtrl.text.trim().isNotEmpty
          ? _sptCodeCtrl.text.trim()
          : _category.defaultSptCode,
      note: _noteCtrl.text.trim(),
      isArchived: ed?.isArchived ?? false,
      createdAt: ed?.createdAt ?? nowTs,
      updatedAt: nowTs,
      householdId: ed?.householdId,
      ownerUserId: ed?.ownerUserId,
      visibility: _visibility,
      createdByUserId: ed?.createdByUserId,
      createdByName: ed?.createdByName ?? '',
    );

    setState(() => _saving = true);
    try {
      if (ed != null || _mode == FixedAssetAcquisitionMode.alreadyOwned) {
        await widget.store.saveFixedAsset(asset);
        if (!mounted) return;
        Navigator.of(context).pop();
        widget.onToast('${ed != null ? 'Updated' : 'Added'} ${asset.name}');
        return;
      }

      if (_mode == FixedAssetAcquisitionMode.boughtCashOrCc) {
        if (_paymentAccountId == null) {
          setState(() => _saving = false);
          widget.onToast('Pick a payment account');
          return;
        }
        await widget.store.createFixedAssetWithAcquisition(
          asset: asset,
          mode: _mode,
          paymentAccountId: _paymentAccountId,
          paymentSourceTag: _sourceTag,
        );
        if (!mounted) return;
        Navigator.of(context).pop();
        widget.onToast('Added ${asset.name} + CapEx debit (out of burn)');
        return;
      }

      // Financed with Loan + DP
      final dp = IdrFormatters.readFormattedInt(_dpCtrl.text);
      final principal = math.max(0, asset.purchasePriceIdr - dp);
      if (principal <= 0) {
        setState(() => _saving = false);
        widget.onToast('Loan principal must be > 0 (or use Cash/CC tab)');
        return;
      }
      final aprPct = double.tryParse(_aprCtrl.text.trim().replaceAll(',', '.'));
      final aprBps = aprPct != null && aprPct >= 0
          ? (aprPct * 100).round().clamp(0, 10000)
          : 0;
      final loan = LoanPayable(
        id: UuidV7.generate(),
        name: '$name Loan',
        lender: _lenderCtrl.text.trim(),
        loanType: _loanType,
        maturityTier: MaturityTier.longTerm,
        initialPrincipalIdr: principal,
        monthlyPaymentIdr: IdrFormatters.readFormattedInt(_monthlyCtrl.text),
        interestRateBps: aprBps,
        totalMonths: (int.tryParse(_tenorCtrl.text.trim()) ?? 36).clamp(1, 600),
        dueDay: (int.tryParse(_dueCtrl.text.trim()) ?? 10).clamp(1, 31),
        startDate: _purchaseDate,
        linkedAssetId: asset.id,
        createdAt: nowTs,
        updatedAt: nowTs,
        visibility: _visibility,
      );
      await widget.store.createFixedAssetWithAcquisition(
        asset: asset,
        mode: _mode,
        paymentAccountId: dp > 0 ? _paymentAccountId : null,
        paymentSourceTag: _sourceTag,
        loan: loan,
        downPaymentIdr: dp,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onToast('Added ${asset.name} + linked loan ${loan.name}');
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      widget.onToast('Save failed: $e');
    }
  }
}
