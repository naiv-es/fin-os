import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/csv_dedupe_engine.dart';
import '../../domain/idr_formatters.dart';
import '../../domain/models.dart';
import '../../domain/uuid_v7.dart';
import '../mascot/naives_mascot.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../widgets/idr_input_formatter.dart';

typedef ToastCallback = void Function(String message, {VoidCallback? onUndo});

/// Opens the < 3-second Quick Record / Edit bottom sheet with built-in calculator numpad (`000` key),
/// exact CC `Pay Bill` card routing, `+ Split Tender` leg, `Bank Fee`, Scope toggle, and BYOK OCR.
Future<void> showQuickRecordSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
  TxType presetType = TxType.expense,
  LedgerTransaction? editing,
  String? targetCcId,
}) {
  if (editing != null) {
    final ym = editing.txDate.length >= 7
        ? editing.txDate.substring(0, 7)
        : store.selectedYm;
    if (store.isPeriodLocked(ym)) {
      onToast('Period $ym is closed & locked. Unlock in Tools -> Close first.');
      return Future.value();
    }
  }

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _QuickRecordSheetBody(
      store: store,
      onToast: onToast,
      presetType: presetType,
      editing: editing,
      targetCcId: targetCcId,
    ),
  );
}

class _QuickRecordSheetBody extends StatefulWidget {
  const _QuickRecordSheetBody({
    required this.store,
    required this.onToast,
    required this.presetType,
    this.editing,
    this.targetCcId,
  });

  final NaivesStore store;
  final ToastCallback onToast;
  final TxType presetType;
  final LedgerTransaction? editing;
  final String? targetCcId;

  @override
  State<_QuickRecordSheetBody> createState() => _QuickRecordSheetBodyState();
}

class _QuickRecordSheetBodyState extends State<_QuickRecordSheetBody> {
  late TxType _mode;
  late String _expr;
  late String _fromAccId;
  String? _toAccId;
  late String _catId;
  late String _dateIso;
  late OwnerScope _scope;
  late RecordVisibility _visibility;
  late bool _useSplit;
  late String _split2AccId;
  bool _ocrBusy = false;

  late final TextEditingController _merchCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _feeCtrl;
  late final TextEditingController _split2AmtCtrl;

  static const _modes = [
    (TxType.expense, 'Spend'),
    (TxType.income, 'Income'),
    (TxType.transfer, 'Transfer'),
    (TxType.spouseTransfer, 'Spouse'),
    (TxType.ccPayment, 'CC Pay'),
    (TxType.investmentFunding, 'Invest RDN'),
  ];

  @override
  void initState() {
    super.initState();
    final st = widget.store;
    final ed = widget.editing;
    final accounts = st.snapshot.accounts.where((a) => !a.isArchived).toList();
    final cNow = st.computed;

    _mode = ed?.txType ?? widget.presetType;
    if (!_modes.any((m) => m.$1 == _mode) && ed == null) {
      _mode = TxType.expense;
    }

    // Exact CC card routing: NEVER hardcode 'bca'!
    final defaultTo = widget.targetCcId ??
        (_mode == TxType.ccPayment
            ? _firstOfType(accounts, AccountType.cc)
            : _mode == TxType.investmentFunding
                ? _firstOfType(accounts, AccountType.rdn)
                : _firstOfType(accounts, AccountType.bank));
    _toAccId = ed?.toAccountId ?? defaultTo;

    if (ed != null) {
      _fromAccId = ed.accountId;
    } else if (_mode == TxType.ccPayment && _toAccId != null) {
      final cc = st.accountById(_toAccId!);
      _fromAccId = cc?.defaultFundingAccountId ??
          _firstOfType(accounts, AccountType.bank) ??
          accounts.first.id;
    } else if (_mode == TxType.expense) {
      _fromAccId = _firstOfIdOrType(accounts, 'cc_bri', AccountType.bank);
    } else if (_mode == TxType.income) {
      _fromAccId = _firstOfIdOrType(accounts, 'mandiri', AccountType.bank);
    } else {
      _fromAccId = _firstOfIdOrType(accounts, 'krom', AccountType.bank);
    }

    if (ed != null) {
      _expr = ed.amountIdr.toString();
    } else if (_mode == TxType.ccPayment && widget.targetCcId != null) {
      final stmt = cNow.positions[widget.targetCcId!]?.statementDebtIdr ?? 0;
      _expr = stmt > 0 ? stmt.toString() : '';
    } else {
      _expr = '';
    }

    _catId = ed?.categoryId ??
        CsvDedupeEngine.autoCategorize(
          merchant: '',
          txType: _mode,
          categories: st.snapshot.categories,
        );
    _dateIso = ed?.txDate ?? st.clock.todayIso();
    _scope = ed?.ownerScope ?? OwnerScope.personal;
    _visibility = ed?.visibility ?? RecordVisibility.shared;

    final initMerch = ed?.merchant ??
        (_mode == TxType.ccPayment && widget.targetCcId != null
            ? 'Pay ${st.accountById(widget.targetCcId!)?.name ?? 'CC'}'
            : '');
    _merchCtrl = TextEditingController(text: initMerch);
    _noteCtrl = TextEditingController(text: ed?.note ?? '');
    _feeCtrl = TextEditingController(
      text: (ed != null && ed.feeIdr > 0)
          ? IdrFormatters.formatInt(ed.feeIdr)
          : '',
    );

    _useSplit = ed != null && ed.splits.length > 1;
    _split2AccId = (ed != null && ed.splits.length > 1)
        ? ed.splits.first.accountId
        : _firstOfIdOrType(accounts, 'gplay', AccountType.ewallet);
    _split2AmtCtrl = TextEditingController(
      text: (ed != null && ed.splits.length > 1)
          ? IdrFormatters.formatInt(ed.splits.first.amountIdr)
          : '',
    );
  }

  @override
  void dispose() {
    _merchCtrl.dispose();
    _noteCtrl.dispose();
    _feeCtrl.dispose();
    _split2AmtCtrl.dispose();
    super.dispose();
  }

  String? _firstOfType(List<Account> list, AccountType type) {
    for (final a in list) {
      if (a.accountType == type) return a.id;
    }
    return list.isNotEmpty ? list.first.id : null;
  }

  String _firstOfIdOrType(List<Account> list, String id, AccountType fallback) {
    for (final a in list) {
      if (a.id == id) return a.id;
    }
    return _firstOfType(list, fallback) ?? list.first.id;
  }

  bool get _needsTo =>
      _mode == TxType.transfer ||
      _mode == TxType.spouseTransfer ||
      _mode == TxType.ccPayment ||
      _mode == TxType.investmentFunding ||
      _mode == TxType.rdnWithdrawal;

  List<Account> _fromList() {
    final active = widget.store.snapshot.accounts
        .where((a) => !a.isArchived && a.accountType != AccountType.fixedAsset)
        .toList();
    if (_mode == TxType.ccPayment) {
      return active
          .where((a) =>
              a.accountType == AccountType.bank ||
              a.accountType == AccountType.ewallet)
          .toList();
    }
    return active.where((a) => a.accountType != AccountType.loan).toList();
  }

  List<Account> _toList() {
    final active = widget.store.snapshot.accounts
        .where((a) => !a.isArchived && a.accountType != AccountType.fixedAsset)
        .toList();
    if (_mode == TxType.ccPayment) {
      return active.where((a) => a.accountType == AccountType.cc).toList();
    }
    if (_mode == TxType.investmentFunding) {
      return active.where((a) => a.accountType == AccountType.rdn).toList();
    }
    return active.where((a) => a.id != _fromAccId).toList();
  }

  void _onNumpadKey(String key) {
    HapticFeedback.selectionClick();
    if (key == '⌫') {
      if (_expr.isNotEmpty) {
        setState(() => _expr = _expr.substring(0, _expr.length - 1));
      }
      return;
    }
    if (key == 'C') {
      setState(() => _expr = '');
      return;
    }
    if (key == '✓') {
      _submit();
      return;
    }
    if (_expr.length < 18) {
      setState(() => _expr += key);
    }
  }

  Future<void> _pickDate() async {
    final initial = DateTime.tryParse(_dateIso) ?? widget.store.clock.nowWib();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() {
        _dateIso =
            '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      });
    }
  }

  Future<void> _runOcr() async {
    final apiKey = await widget.store.security.readOcrApiKey();
    if (apiKey == null || apiKey.trim().isEmpty) {
      // Friendly local preview fallback when no BYOK key is saved yet.
      setState(() {
        _mode = TxType.expense;
        _expr = '27000';
        _merchCtrl.text = 'Fore Coffee QRIS (OCR Demo)';
        final hasCoffee = widget.store.snapshot.categories.any((cat) => cat.id == 'coffee');
        _catId = hasCoffee
            ? 'coffee'
            : widget.store.snapshot.categories.first.id;
      });
      widget.onToast(
        'Demo OCR filled Rp 27.000 (Add Gemini 2.5 Flash key in Vault for live scans)',
      );
      return;
    }

    try {
      setState(() => _ocrBusy = true);
      final picker = ImagePicker();
      final img = await picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
      );
      if (img == null) return;
      final bytes = await img.readAsBytes();
      final parsed = await widget.store.ocr.scanReceipt(
        imageBytes: bytes,
        mimeType: 'image/jpeg',
        settings: widget.store.settings,
        apiKey: apiKey,
        categories: widget.store.snapshot.categories,
      );
      if (!mounted) return;
      setState(() {
        _mode = TxType.expense;
        _expr = parsed.amountIdr.toString();
        _merchCtrl.text = parsed.merchant;
        _catId = parsed.categoryId;
        _dateIso = parsed.txDateIso;
      });
      widget.onToast(
        'OCR (${widget.store.settings.ocrModel}): ${parsed.merchant} • ${IdrFormatters.formatRp(parsed.amountIdr)}',
      );
    } catch (e) {
      widget.onToast('OCR error: $e');
    } finally {
      if (mounted) setState(() => _ocrBusy = false);
    }
  }

  Future<void> _submit() async {
    final amt = IdrFormatters.evalCalculatorExpression(_expr);
    if (amt <= 0) {
      widget.onToast('Enter an amount greater than Rp 0');
      return;
    }
    final ym = _dateIso.length >= 7 ? _dateIso.substring(0, 7) : widget.store.selectedYm;
    if (widget.store.isPeriodLocked(ym)) {
      widget.onToast('Period $ym is closed & locked. Unlock in Tools -> Close.');
      return;
    }

    final toList = _toList();
    String? resolvedTo;
    if (_needsTo) {
      resolvedTo = toList.any((a) => a.id == _toAccId)
          ? _toAccId
          : (toList.isNotEmpty ? toList.first.id : null);
      if (resolvedTo == null) {
        widget.onToast('Select a destination account');
        return;
      }
    }

    final feeIdr = _mode == TxType.transfer
        ? IdrFormatters.readFormattedInt(_feeCtrl.text)
        : 0;

    final nowTs = widget.store.clock.nowIsoTimestamp();
    final txId = widget.editing?.id ?? UuidV7.generate();

    final splits = <TransactionSplit>[];
    if (_mode == TxType.expense && _useSplit) {
      final s2 = IdrFormatters.readFormattedInt(_split2AmtCtrl.text);
      if (s2 <= 0 || s2 >= amt) {
        widget.onToast('2nd split amount must be between Rp 1 and total amount');
        return;
      }
      splits.add(TransactionSplit(
        id: UuidV7.generate(),
        transactionId: txId,
        accountId: _split2AccId,
        amountIdr: s2,
        householdId: widget.editing?.householdId,
        ownerUserId: widget.editing?.ownerUserId,
        visibility: _visibility,
      ));
      splits.add(TransactionSplit(
        id: UuidV7.generate(),
        transactionId: txId,
        accountId: _fromAccId,
        amountIdr: amt - s2,
        householdId: widget.editing?.householdId,
        ownerUserId: widget.editing?.ownerUserId,
        visibility: _visibility,
      ));
    }

    final catObj = widget.store.categoryById(_catId);
    final merch = _merchCtrl.text.trim().isNotEmpty
        ? _merchCtrl.text.trim()
        : (_needsTo
            ? (_mode == TxType.ccPayment
                ? 'Pay CC'
                : _mode == TxType.spouseTransfer
                    ? 'Spouse Transfer'
                    : 'Transfer')
            : catObj.name);

    final compactId = txId.replaceAll('-', '');
    final refSuffix = compactId.length >= 10
        ? compactId.substring(compactId.length - 10).toUpperCase()
        : compactId.toUpperCase();
    final actorName = widget.store.effectiveActorName;
    final entry = LedgerTransaction(
      id: txId,
      txDate: _dateIso,
      txType: _mode,
      accountId: _fromAccId,
      toAccountId: resolvedTo,
      amountIdr: amt,
      feeIdr: feeIdr,
      categoryId: _needsTo ? 'transfer' : _catId,
      merchant: merch,
      note: _noteCtrl.text.trim(),
      refNo: widget.editing?.refNo ?? 'MAN$refSuffix',
      source: widget.editing?.source ?? TxSource.manual,
      sourceHash: widget.editing?.sourceHash,
      linkedCicilanId: widget.editing?.linkedCicilanId,
      installmentNo: widget.editing?.installmentNo,
      ownerScope: _scope,
      isUntraced: widget.editing?.isUntraced ?? false,
      isReconciled: widget.editing?.isReconciled ?? false,
      isLocked: widget.editing?.isLocked ?? false,
      createdAt: widget.editing?.createdAt ?? nowTs,
      updatedAt: nowTs,
      splits: splits,
      householdId: widget.editing?.householdId,
      ownerUserId: widget.editing?.ownerUserId,
      visibility: _visibility,
      createdByUserId: widget.editing?.createdByUserId,
      createdByName: widget.editing?.createdByName ?? actorName,
      updatedByName: actorName,
    );

    final prevBackup = widget.editing;
    await widget.store.saveTransaction(entry);
    if (!mounted) return;
    Navigator.of(context).pop();
    if (prevBackup != null) {
      widget.onToast(
        'Updated ${entry.merchant} (${IdrFormatters.formatRp(amt)})',
        onUndo: () => widget.store.saveTransaction(prevBackup),
      );
    } else {
      widget.onToast(
        'Logged ${IdrFormatters.formatRp(amt)} • ${entry.merchant}',
        onUndo: () => widget.store.deleteTransaction(entry),
      );
    }
  }

  Future<void> _deleteEditing() async {
    final ed = widget.editing;
    if (ed == null) return;
    await widget.store.deleteTransaction(ed);
    if (!mounted) return;
    Navigator.of(context).pop();
    widget.onToast(
      'Deleted "${ed.merchant}"',
      onUndo: () => widget.store.saveTransaction(ed),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final val = IdrFormatters.evalCalculatorExpression(_expr);
    final fromList = _fromList();
    final toList = _toList();
    if (_needsTo &&
        toList.isNotEmpty &&
        !toList.any((a) => a.id == _toAccId)) {
      _toAccId = toList.first.id;
    }
    final cats = widget.store.snapshot.categories
        .where((cat) =>
            !cat.isArchived &&
            cat.id != 'transfer' &&
            cat.id != 'reconcile')
        .toList();

    final amtColor = _mode.isInflow
        ? c.sage
        : _mode == TxType.expense
            ? c.vermilion
            : c.indigo;

    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.92,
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
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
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
                  NaivesMascot(
                    mood: MascotMood.quickLog,
                    persona: widget.store.activeMascotPersona,
                    size: 36,
                    preferLineSticker: widget.store.settings.preferLineSticker,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.editing != null ? 'Edit Entry' : 'Quick Record',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: c.ink,
                          ),
                        ),
                        Text(
                          widget.editing != null
                              ? () {
                                  final ed = widget.editing!;
                                  final creator = widget.store.resolveAuthorName(
                                    createdByName: ed.createdByName,
                                    createdByUserId: ed.createdByUserId,
                                    ownerUserId: ed.ownerUserId,
                                  );
                                  final editor = ed.updatedByName.trim();
                                  if (creator.isEmpty) {
                                    return 'WIB ${widget.store.clock.todayIso()} • Editing as ${widget.store.effectiveActorName}';
                                  }
                                  if (editor.isNotEmpty && editor != creator) {
                                    return 'Logged by $creator • Edited by $editor';
                                  }
                                  return 'Logged by $creator';
                                }()
                              : 'Logging as ${widget.store.effectiveActorName} • WIB ${widget.store.clock.todayIso()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, color: c.ink2),
                        ),
                      ],
                    ),
                  ),
                  if (widget.editing == null)
                    TextButton(
                      onPressed: _ocrBusy ? null : _runOcr,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(52, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        backgroundColor: c.elevated,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                          side: BorderSide(color: c.border),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.document_scanner_outlined,
                            size: 14,
                            color: c.sage,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _ocrBusy ? '...' : 'OCR',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: c.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: c.ink2, size: 20),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Mode chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _modes.map((m) {
                    final active = _mode == m.$1;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _PickChip(
                        label: m.$2,
                        active: active,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _mode = m.$1;
                            _catId = CsvDedupeEngine.autoCategorize(
                              merchant: _merchCtrl.text,
                              txType: _mode,
                              categories: widget.store.snapshot.categories,
                            );
                            if (_mode == TxType.ccPayment) {
                              _toAccId = widget.targetCcId ??
                                  _firstOfType(
                                    widget.store.snapshot.accounts,
                                    AccountType.cc,
                                  );
                              final cc = _toAccId != null
                                  ? widget.store.accountById(_toAccId!)
                                  : null;
                              final fundId = cc?.defaultFundingAccountId;
                              if (fundId != null &&
                                  widget.store.snapshot.accounts.any(
                                      (a) => a.id == fundId && !a.isArchived)) {
                                _fromAccId = fundId;
                              }
                            } else if (_mode == TxType.investmentFunding) {
                              _fromAccId = _firstOfIdOrType(
                                widget.store.snapshot.accounts,
                                'krom',
                                AccountType.bank,
                              );
                              _toAccId = _firstOfIdOrType(
                                widget.store.snapshot.accounts,
                                'rdn_bca',
                                AccountType.rdn,
                              );
                            }
                          });
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 8),

              // Calculator Display
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: BoxDecoration(
                  color: c.inputBg,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: c.border),
                ),
                child: Column(
                  children: [
                    Text(
                      RegExp(r'[+\-]').hasMatch(_expr)
                          ? _expr
                          : (_mode == TxType.ccPayment && _toAccId != null
                              ? 'Settling ${widget.store.accountById(_toAccId!)?.name ?? 'CC'}'
                              : 'Exact Integer IDR'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NaivesTheme.tabular(
                        context,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: c.ink2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        IdrFormatters.formatRp(val),
                        style: NaivesTheme.tabular(
                          context,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: amtColor,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // Merchant + Date row
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _merchCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Merchant (Fore Coffee, SPBU, Indomaret...)',
                      ),
                      onChanged: (txt) {
                        if (!_needsTo) {
                          final sug = CsvDedupeEngine.autoCategorize(
                            merchant: txt,
                            txType: _mode,
                            categories: widget.store.snapshot.categories,
                          );
                          if (sug != _catId) {
                            setState(() {
                              _catId = sug;
                              if (sug == 'family') {
                                _scope = OwnerScope.familySupport;
                              }
                            });
                          }
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 7),
                  InkWell(
                    onTap: _pickDate,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.inputBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: c.border),
                      ),
                      child: Text(
                        _dateIso,
                        style: NaivesTheme.tabular(
                          context,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Primary Account + Split toggle
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _needsTo ? 'From Account' : 'Primary Account',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: c.ink2,
                    ),
                  ),
                  if (_mode == TxType.expense)
                    GestureDetector(
                      onTap: () => setState(() => _useSplit = !_useSplit),
                      child: Text(
                        _useSplit ? '− Remove Split' : '+ Split Tender',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: c.sage,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: fromList.map((a) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _PickChip(
                        label: a.name,
                        active: _fromAccId == a.id,
                        onTap: () => setState(() => _fromAccId = a.id),
                      ),
                    );
                  }).toList(),
                ),
              ),

              if (_mode == TxType.expense && _useSplit) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: c.elevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 6,
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: widget.store.snapshot.accounts
                                  .any((a) => a.id == _split2AccId)
                              ? _split2AccId
                              : null,
                          decoration: const InputDecoration(
                            labelText: '2nd Source',
                          ),
                          items: widget.store.snapshot.accounts
                              .where((a) =>
                                  !a.isArchived &&
                                  a.id != _fromAccId &&
                                  a.accountType != AccountType.fixedAsset &&
                                  a.accountType != AccountType.clearing)
                              .map((a) => DropdownMenuItem(
                                    value: a.id,
                                    child: Text(
                                      a.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _split2AccId = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 5,
                        child: TextField(
                          controller: _split2AmtCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [IdrThousandsInputFormatter()],
                          decoration: const InputDecoration(
                            labelText: '2nd Amount',
                            hintText: '3.330',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 8),
              if (_needsTo) ...[
                Text(
                  'To Destination',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: c.ink2,
                  ),
                ),
                const SizedBox(height: 5),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: toList.map((a) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _PickChip(
                          label: a.name,
                          active: _toAccId == a.id,
                          onTap: () {
                            setState(() {
                              _toAccId = a.id;
                              if (_mode == TxType.ccPayment &&
                                  a.defaultFundingAccountId != null &&
                                  widget.store.snapshot.accounts.any((x) =>
                                      x.id == a.defaultFundingAccountId &&
                                      !x.isArchived)) {
                                _fromAccId = a.defaultFundingAccountId!;
                              }
                            });
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
                if (_mode == TxType.transfer) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _feeCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [IdrThousandsInputFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'Bank Transfer Fee (Rp, optional)',
                      hintText: '0 (e.g. 2.500 or 6.500)',
                    ),
                  ),
                ],
              ] else ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Category',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: c.ink2,
                      ),
                    ),
                    GestureDetector(
                      onTap: () {
                        const order = OwnerScope.values;
                        setState(() {
                          _scope =
                              order[(order.indexOf(_scope) + 1) % order.length];
                        });
                      },
                      child: Text(
                        'Scope: ${_scope.dbValue}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: c.sage,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: cats.map((cat) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _PickChip(
                          label: '${cat.emoticon} ${cat.name}',
                          active: _catId == cat.id,
                          onTap: () {
                            setState(() {
                              _catId = cat.id;
                              if (cat.id == 'family') {
                                _scope = OwnerScope.familySupport;
                              }
                            });
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],

              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _noteCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Optional note...',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text(
                      _visibility == RecordVisibility.shared ? 'Shared' : 'Private',
                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
                    ),
                    selected: _visibility == RecordVisibility.private,
                    onSelected: (_) => setState(() {
                      _visibility = _visibility == RecordVisibility.shared
                          ? RecordVisibility.private
                          : RecordVisibility.shared;
                    }),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Calculator Numpad (7-9 ⌫ | 4-6 + | 1-3 - | 000 0 C ✓)
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                childAspectRatio: 2.0,
                children: const [
                  '7', '8', '9', '⌫',
                  '4', '5', '6', '+',
                  '1', '2', '3', '-',
                  '000', '0', 'C', '✓',
                ].map((k) {
                  final isOk = k == '✓';
                  final is000 = k == '000';
                  final isOp = k == '⌫' || k == '+' || k == '-' || k == 'C';
                  return Material(
                    color: isOk ? c.sage : c.elevated,
                    borderRadius: BorderRadius.circular(11),
                    child: InkWell(
                      onTap: () => _onNumpadKey(k),
                      borderRadius: BorderRadius.circular(11),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(11),
                          border: isOk ? null : Border.all(color: c.border),
                        ),
                        child: k == '⌫'
                            ? Icon(
                                Icons.backspace_outlined,
                                size: 18,
                                color: c.indigo,
                              )
                            : isOk
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.check_rounded,
                                        size: 16,
                                        color: Color(0xFF101412),
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        widget.editing != null ? 'Save' : 'Log',
                                        style: NaivesTheme.tabular(
                                          context,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: const Color(0xFF101412),
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(
                                    k,
                                    style: NaivesTheme.tabular(
                                      context,
                                      fontSize: is000 ? 13 : 15,
                                      fontWeight: FontWeight.w800,
                                      color: is000
                                          ? c.sage
                                          : isOp
                                              ? c.indigo
                                              : c.ink,
                                    ),
                                  ),
                      ),
                    ),
                  );
                }).toList(),
              ),

              if (widget.editing != null) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    onPressed: _deleteEditing,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: c.vermilion,
                      backgroundColor: c.vermilionBg,
                      side: BorderSide(color: c.vermilion),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Delete Entry',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PickChip extends StatelessWidget {
  const _PickChip({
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
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: active ? c.sageBg : c.elevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? c.sage : c.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active ? c.ink : c.ink2,
          ),
        ),
      ),
    );
  }
}
