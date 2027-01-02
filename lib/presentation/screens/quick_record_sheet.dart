import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/naives_ocr_service.dart';
import '../../domain/csv_dedupe_engine.dart';
import '../../domain/idr_formatters.dart';
import '../../domain/merchant_suggester.dart';
import '../../domain/models.dart';
import '../../domain/uuid_v7.dart';
import '../../domain/wib_clock.dart';
import '../mascot/naives_mascot.dart';
import '../motion/naives_motion.dart';
import '../state/naives_store.dart';
import '../theme/naives_theme.dart';
import '../theme/naives_typography.dart';
import '../widgets/idr_input_formatter.dart';
import '../widgets/kakeibo_pickers.dart';

typedef ToastCallback = void Function(String message, {VoidCallback? onUndo});

/// Opens the < 3-second Quick Record / Edit bottom sheet with built-in calculator numpad (`000` key),
/// Main Cash Pool default + Source Tag pill, exact CC & Loan `Pay Bill` routing with P+I split,
/// `+ Split Tender` leg, `Bank Fee`, Scope toggle, RDN Withdraw, Dividend/Yield, and BYOK OCR.
Future<void> showQuickRecordSheet(
  BuildContext context, {
  required NaivesStore store,
  required ToastCallback onToast,
  TxType presetType = TxType.expense,
  LedgerTransaction? editing,
  String? targetCcId,
  String? targetLoanId,
  bool autoLaunchOcr = false,
}) {
  if (editing == null && store.isReadOnlyPartnerView) {
    onToast(store.partnerReadOnlyMessage);
    return Future.value();
  }
  if (editing != null) {
    if (!store.canEditTransaction(editing)) {
      onToast(store.partnerReadOnlyMessage);
      return Future.value();
    }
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
      targetLoanId: targetLoanId,
      autoLaunchOcr: autoLaunchOcr,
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
    this.targetLoanId,
    this.autoLaunchOcr = false,
  });

  final NaivesStore store;
  final ToastCallback onToast;
  final TxType presetType;
  final LedgerTransaction? editing;
  final String? targetCcId;
  final String? targetLoanId;
  final bool autoLaunchOcr;

  @override
  State<_QuickRecordSheetBody> createState() => _QuickRecordSheetBodyState();
}

class _QuickRecordSheetBodyState extends State<_QuickRecordSheetBody> {
  late TxType _mode;
  late String _expr;
  late String _fromAccId;
  String? _toAccId;
  String? _loanId;
  String? _sourceTag;
  late String _catId;
  late String _dateIso;
  late OwnerScope _scope;
  late RecordVisibility _visibility;
  late bool _useSplit;
  bool _splitAccountsExpanded = false;
  List<_SplitLineDraft> _splitLines = [];
  bool _ocrBusy = false;
  bool _principalTouched = false;
  bool _interestTouched = false;
  bool _categoryTouchedByUser = false;
  bool _sourceTagTouchedByUser = false;
  bool _scopeTouchedByUser = false;
  String? _acceptedMerchantText;
  List<MerchantSuggestion> _merchantSuggestions = const [];
  final Map<TxType, List<MerchantSuggestion>> _merchantIndexCache = {};

  late final TextEditingController _merchCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _feeCtrl;
  late final TextEditingController _principalCtrl;
  late final TextEditingController _interestCtrl;

  static const _supportedModes = <TxType>{
    TxType.expense,
    TxType.income,
    TxType.dividend,
    TxType.p2pYield,
    TxType.transfer,
    TxType.spouseTransfer,
    TxType.ccPayment,
    TxType.investmentFunding,
    TxType.rdnWithdrawal,
    TxType.loanPayment,
  };

  @override
  void initState() {
    super.initState();
    final st = widget.store;
    final ed = widget.editing;
    final writable =
        st.writableAccounts.where((a) => !a.isArchived).toList();
    final accounts = writable.isNotEmpty
        ? writable
        : st.snapshot.accounts.where((a) => !a.isArchived).toList();
    final cNow = st.computed;

    _mode = ed?.txType ??
        (widget.targetLoanId != null ? TxType.loanPayment : widget.presetType);
    if (!_supportedModes.contains(_mode) && ed == null) {
      _mode = TxType.expense;
    }

    final activeLoans =
        st.payableLoansInCurrentLens.where((l) => !l.isPaidOff).toList();
    _loanId = ed?.linkedLoanId ??
        widget.targetLoanId ??
        (activeLoans.isNotEmpty ? activeLoans.first.id : null);

    // Exact CC / RDN / Bank destination routing.
    final defaultTo = widget.targetCcId ??
        (_mode == TxType.ccPayment
            ? _firstOfType(accounts, AccountType.cc)
            : _mode == TxType.investmentFunding
                ? _firstOfType(accounts, AccountType.rdn)
                : _firstOfType(accounts, AccountType.bank));
    _toAccId = ed?.toAccountId ?? defaultTo;

    final poolMasterId = st.ownPoolMaster?.id;
    final lastUsed = st.lastUsedAccountForMode(_mode);
    final validLastUsed = (lastUsed != null &&
            accounts.any((a) => a.id == lastUsed))
        ? lastUsed
        : null;
    final firstPooled = st.ownPooledAccounts.isNotEmpty
        ? st.ownPooledAccounts.first.id
        : (st.visiblePooledAccounts.isNotEmpty
            ? st.visiblePooledAccounts.first.id
            : null);

    if (ed != null) {
      _fromAccId = ed.accountId;
    } else if (_mode == TxType.ccPayment && _toAccId != null) {
      final cc = st.accountById(_toAccId!);
      final ccFund = cc?.defaultFundingAccountId;
      _fromAccId = (ccFund != null && accounts.any((a) => a.id == ccFund))
          ? ccFund
          : (validLastUsed ??
              poolMasterId ??
              _firstOfType(accounts, AccountType.bank) ??
              accounts.first.id);
    } else if (_mode == TxType.rdnWithdrawal) {
      _fromAccId = _firstOfType(accounts, AccountType.rdn) ??
          _firstOfType(accounts, AccountType.bank) ??
          accounts.first.id;
      _toAccId = poolMasterId ??
          firstPooled ??
          _firstOfType(accounts, AccountType.bank);
    } else if (_mode == TxType.loanPayment) {
      _fromAccId = validLastUsed ??
          poolMasterId ??
          firstPooled ??
          _firstOfType(accounts, AccountType.bank) ??
          accounts.first.id;
    } else if (_mode == TxType.expense || _mode.isInflow) {
      _fromAccId = validLastUsed ??
          poolMasterId ??
          firstPooled ??
          _firstOfType(accounts, AccountType.bank) ??
          accounts.first.id;
    } else {
      _fromAccId = validLastUsed ??
          firstPooled ??
          _firstOfType(accounts, AccountType.bank) ??
          accounts.first.id;
    }

    int initPrincipal = ed?.principalIdr ?? 0;
    int initInterest = ed?.interestIdr ?? 0;
    if (ed != null) {
      _expr = ed.amountIdr.toString();
    } else if (_mode == TxType.ccPayment && widget.targetCcId != null) {
      final due = _defaultCcPayAmount(widget.targetCcId!);
      _expr = due > 0 ? due.toString() : '';
    } else if (_mode == TxType.loanPayment && _loanId != null) {
      final loanPos = cNow.loanPositions[_loanId!];
      final loan = loanPos?.loan;
      final rem = loanPos?.remainingPrincipalIdr ?? 0;
      final suggested = loan != null
          ? (loan.monthlyPaymentIdr > 0
              ? (loan.monthlyPaymentIdr < rem ? loan.monthlyPaymentIdr : rem)
              : rem)
          : 0;
      _expr = suggested > 0 ? suggested.toString() : '';
      if (loan != null && suggested > 0) {
        final split = _autoSplitLoan(loan, rem, suggested);
        initPrincipal = split.principal;
        initInterest = split.interest;
      } else {
        initPrincipal = suggested;
        initInterest = 0;
      }
    } else {
      _expr = '';
    }

    _sourceTag = ed?.paymentSourceTag;
    _catId = ed?.categoryId ??
        CsvDedupeEngine.autoCategorize(
          merchant: '',
          txType: _mode,
          categories: st.snapshot.categories,
        );
    _dateIso = ed?.txDate ?? st.clock.todayIso();
    _scope = ed?.ownerScope ??
        (st.activeLens == HouseholdLens.household
            ? OwnerScope.household
            : OwnerScope.personal);
    _visibility = ed?.visibility ?? RecordVisibility.shared;

    final selectedLoan = _loanId != null
        ? st.visibleLoanPayables.where((l) => l.id == _loanId).firstOrNull
        : null;
    final initMerch = ed?.merchant ??
        (_mode == TxType.ccPayment && widget.targetCcId != null
            ? 'Pay ${st.accountById(widget.targetCcId!)?.name ?? 'CC'}'
            : _mode == TxType.loanPayment && selectedLoan != null
                ? 'Pay ${selectedLoan.name}'
                : '');
    _merchCtrl = TextEditingController(text: initMerch);
    _noteCtrl = TextEditingController(text: ed?.note ?? '');
    _feeCtrl = TextEditingController(
      text: (ed != null && ed.feeIdr > 0)
          ? IdrFormatters.formatInt(ed.feeIdr)
          : '',
    );
    _principalCtrl = TextEditingController(
      text: initPrincipal > 0 ? IdrFormatters.formatInt(initPrincipal) : '',
    );
    _interestCtrl = TextEditingController(
      text: initInterest > 0 ? IdrFormatters.formatInt(initInterest) : '',
    );

    final existingActiveSplits = ed != null
        ? ed.splits.where((sp) => !sp.isDeleted).toList()
        : const <TransactionSplit>[];
    _useSplit = existingActiveSplits.length > 1;
    if (_useSplit) {
      _initSplitLines(fromExisting: existingActiveSplits);
    }
    _categoryTouchedByUser = ed != null;
    _sourceTagTouchedByUser = ed != null;
    _scopeTouchedByUser = ed != null;
    if (widget.autoLaunchOcr && ed == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _runOcr();
      });
    }
  }

  @override
  void dispose() {
    _merchCtrl.dispose();
    _noteCtrl.dispose();
    _feeCtrl.dispose();
    _disposeSplitLines();
    _principalCtrl.dispose();
    _interestCtrl.dispose();
    super.dispose();
  }

  int _defaultCcPayAmount(String ccId) {
    final pos = widget.store.computed.positions[ccId];
    if (pos == null) return 0;
    if (pos.billedDueIdr > 0) return pos.billedDueIdr;
    return pos.statementDebtIdr > 0 ? pos.statementDebtIdr : 0;
  }

  List<CategoryItem> _expenseCategories() {
    final usable =
        widget.store.snapshot.categories.where((cat) => !cat.isArchived).toList();
    final exp = usable
        .where((cat) => cat.categoryGroup == CategoryGroup.expense)
        .toList();
    return exp.isNotEmpty ? exp : usable;
  }

  String _nextExpenseCategoryId({Set<String> excluding = const {}}) {
    final exp = _expenseCategories();
    for (final cat in exp) {
      if (!excluding.contains(cat.id)) return cat.id;
    }
    return exp.isNotEmpty ? exp.first.id : _catId;
  }

  int get _splitSum => _splitLines.fold<int>(
        0,
        (sum, line) => sum + IdrFormatters.readFormattedInt(line.amountCtrl.text),
      );

  int _splitRemaining(int totalAmt) => totalAmt - _splitSum;

  void _disposeSplitLines() {
    for (final line in _splitLines) {
      line.amountCtrl.dispose();
    }
    _splitLines = [];
  }

  void _initSplitLines({List<TransactionSplit>? fromExisting}) {
    _disposeSplitLines();
    if (fromExisting != null && fromExisting.length > 1) {
      _splitLines = fromExisting
          .map(
            (sp) => _SplitLineDraft(
              existingId: sp.id,
              categoryId:
                  (sp.categoryId != null && sp.categoryId!.isNotEmpty)
                      ? sp.categoryId!
                      : _catId,
              accountId: sp.accountId,
              amountCtrl: TextEditingController(
                text: IdrFormatters.formatInt(sp.amountIdr),
              ),
            ),
          )
          .toList();
      _splitAccountsExpanded =
          fromExisting.map((sp) => sp.accountId).toSet().length > 1;
      return;
    }
    final total = IdrFormatters.evalCalculatorExpression(_expr);
    final firstAmt = total > 1 ? (total ~/ 2) : 0;
    final secondAmt = total > 1 ? (total - firstAmt) : 0;
    final secondCat = _nextExpenseCategoryId(excluding: {_catId});
    _splitLines = [
      _SplitLineDraft(
        categoryId: _catId,
        accountId: _fromAccId,
        amountCtrl: TextEditingController(
          text: firstAmt > 0 ? IdrFormatters.formatInt(firstAmt) : '',
        ),
      ),
      _SplitLineDraft(
        categoryId: secondCat,
        accountId: _fromAccId,
        amountCtrl: TextEditingController(
          text: secondAmt > 0 ? IdrFormatters.formatInt(secondAmt) : '',
        ),
      ),
    ];
    _splitAccountsExpanded = false;
  }

  void _initSplitLinesFromOcr(List<NaivesReceiptSplitItem> items) {
    _disposeSplitLines();
    _splitLines = items
        .map(
          (item) => _SplitLineDraft(
            categoryId: item.categoryId,
            accountId: _fromAccId,
            amountCtrl: TextEditingController(
              text: item.amountIdr > 0
                  ? IdrFormatters.formatInt(item.amountIdr)
                  : '',
            ),
          ),
        )
        .toList();
    _splitAccountsExpanded = false;
  }

  String? _firstOfType(List<Account> list, AccountType type) {
    for (final a in list) {
      if (a.accountType == type) return a.id;
    }
    return list.isNotEmpty ? list.first.id : null;
  }

  bool get _needsTo =>
      _mode == TxType.transfer ||
      _mode == TxType.spouseTransfer ||
      _mode == TxType.ccPayment ||
      _mode == TxType.investmentFunding ||
      _mode == TxType.rdnWithdrawal;

  bool get _supportsFee => _needsTo || _mode == TxType.loanPayment;

  bool get _supportsSourceTag =>
      _mode == TxType.expense ||
      _mode.isInflow ||
      _mode == TxType.loanPayment;

  Set<String> _validCategoryIdsForMode(TxType mode) {
    final allUsableCats = widget.store.snapshot.categories
        .where((cat) =>
            !cat.isArchived &&
            cat.id != 'transfer' &&
            cat.id != 'reconcile')
        .toList();
    final groupFiltered = mode.isInflow
        ? allUsableCats
            .where((cat) => cat.categoryGroup == CategoryGroup.income)
            .toList()
        : allUsableCats
            .where((cat) => cat.categoryGroup == CategoryGroup.expense)
            .toList();
    final cats = groupFiltered.isNotEmpty ? groupFiltered : allUsableCats;
    return cats.map((cat) => cat.id).toSet();
  }

  List<MerchantSuggestion> _merchantIndexForMode(TxType mode) =>
      _merchantIndexCache.putIfAbsent(
        mode,
        () => MerchantSuggester.buildIndex(
          transactions: widget.store.snapshot.transactions,
          recurringRules: widget.store.snapshot.recurringRules,
          txType: mode,
          currentUserId: widget.store.currentUserId,
          validCategoryIds: _validCategoryIdsForMode(mode),
        ),
      );

  List<MerchantSuggestion> _computeMerchantSuggestions(
    String query,
    TxType mode,
  ) {
    if (query.trim().isEmpty) return const [];
    return MerchantSuggester.suggest(
      query: query,
      index: _merchantIndexForMode(mode),
      limit: 4,
    );
  }

  String _canonicalizeMerchantForSave(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || widget.editing != null) return trimmed;
    final exact = MerchantSuggester.findExactNormalizedMatch(
      query: trimmed,
      index: _merchantIndexForMode(_mode),
    );
    return exact?.canonicalName ?? trimmed;
  }

  void _applyMerchantSuggestion(MerchantSuggestion suggestion) {
    HapticFeedback.lightImpact();
    final validCats = _validCategoryIdsForMode(_mode);
    setState(() {
      _merchCtrl.value = TextEditingValue(
        text: suggestion.canonicalName,
        selection: TextSelection.collapsed(
          offset: suggestion.canonicalName.length,
        ),
      );
      _acceptedMerchantText = suggestion.canonicalName;
      _merchantSuggestions = const [];
      if (!_needsTo && _mode != TxType.loanPayment) {
        if (!_categoryTouchedByUser &&
            suggestion.preferredCategoryId != null &&
            validCats.contains(suggestion.preferredCategoryId!)) {
          _catId = suggestion.preferredCategoryId!;
        }
        if (!_scopeTouchedByUser) {
          _scope = suggestion.preferredScope;
        }
      }
      if (_supportsSourceTag &&
          !_sourceTagTouchedByUser &&
          suggestion.preferredSourceTag != null &&
          suggestion.preferredSourceTag!.isNotEmpty) {
        _sourceTag = suggestion.preferredSourceTag;
      }
    });
  }

  Widget _buildMerchantSuggestionsTray(BuildContext context, NaivesColors c) {
    final queryNorm = CsvDedupeEngine.normalizeMerchant(_merchCtrl.text);
    return Container(
      key: const ValueKey('merchant_suggestions_tray'),
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.borderStrong),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(11, 7, 11, 4),
            child: Text(
              'Previously used • tap to auto-fill',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NaivesTypography.uiText(
                context,
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: c.ink3,
              ),
            ),
          ),
          for (var i = 0; i < _merchantSuggestions.length; i++) ...[
            if (i > 0)
              Divider(height: 1, thickness: 1, color: c.border),
            () {
              final s = _merchantSuggestions[i];
              final cat = s.preferredCategoryId != null
                  ? widget.store.categoryById(s.preferredCategoryId!)
                  : null;
              final metaParts = <String>[
                if (cat != null && !_needsTo && _mode != TxType.loanPayment)
                  cat.name,
                if (_supportsSourceTag &&
                    s.preferredSourceTag != null &&
                    s.preferredSourceTag!.isNotEmpty)
                  s.preferredSourceTag!,
                '×${s.usageCount}',
              ];
              final name = s.canonicalName;
              final matchIdx =
                  queryNorm.isEmpty ? -1 : name.toLowerCase().indexOf(queryNorm);
              final hasMatch = matchIdx >= 0 &&
                  matchIdx + queryNorm.length <= name.length;
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: i == _merchantSuggestions.length - 1
                      ? const BorderRadius.vertical(bottom: Radius.circular(12))
                      : BorderRadius.zero,
                  onTap: () => _applyMerchantSuggestion(s),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      child: Row(
                        children: [
                          Text(
                            cat?.emoticon ?? '🏷️',
                            style: const TextStyle(fontSize: 15),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                RichText(
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  text: hasMatch
                                      ? TextSpan(
                                          style: NaivesTypography.uiText(
                                            context,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w500,
                                            color: c.ink,
                                          ),
                                          children: [
                                            TextSpan(
                                              text: name.substring(0, matchIdx),
                                            ),
                                            TextSpan(
                                              text: name.substring(
                                                matchIdx,
                                                matchIdx + queryNorm.length,
                                              ),
                                              style: TextStyle(
                                                color: c.sage,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            TextSpan(
                                              text: name.substring(
                                                matchIdx + queryNorm.length,
                                              ),
                                            ),
                                          ],
                                        )
                                      : TextSpan(
                                          text: name,
                                          style: NaivesTypography.uiText(
                                            context,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: c.ink,
                                          ),
                                        ),
                                ),
                                if (metaParts.isNotEmpty)
                                  Text(
                                    metaParts.join(' • '),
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
                          Icon(
                            Icons.north_west_rounded,
                            size: 15,
                            color: c.ink3,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }(),
          ],
        ],
      ),
    );
  }

  List<Account> _fromList() {
    final writable = widget.store.writableAccounts
        .where((a) => !a.isArchived && a.accountType != AccountType.fixedAsset)
        .toList();
    final active = writable.isNotEmpty
        ? writable
        : widget.store.snapshot.accounts
            .where(
              (a) => !a.isArchived && a.accountType != AccountType.fixedAsset,
            )
            .toList();
    if (_mode == TxType.ccPayment || _mode == TxType.loanPayment) {
      return active
          .where((a) =>
              a.accountType == AccountType.bank ||
              a.accountType == AccountType.ewallet ||
              a.accountType == AccountType.cash)
          .toList();
    }
    if (_mode == TxType.rdnWithdrawal) {
      final rdn = active.where((a) => a.accountType == AccountType.rdn).toList();
      return rdn.isNotEmpty ? rdn : active;
    }
    return active.where((a) => a.accountType != AccountType.loan).toList();
  }

  List<Account> _toList() {
    final allActive = widget.store.snapshot.accounts
        .where((a) => !a.isArchived && a.accountType != AccountType.fixedAsset)
        .toList();
    final writable = widget.store.writableAccounts
        .where((a) => !a.isArchived && a.accountType != AccountType.fixedAsset)
        .toList();
    final ownOrFallback = writable.isNotEmpty ? writable : allActive;
    if (_mode == TxType.spouseTransfer) {
      final partnerLiquid = allActive
          .where(
            (a) =>
                a.id != _fromAccId &&
                a.accountType.isLiquid &&
                !widget.store.isOwnedByCurrentUser(a.ownerUserId),
          )
          .toList();
      if (partnerLiquid.isNotEmpty) return partnerLiquid;
      return allActive
          .where((a) => a.id != _fromAccId && a.accountType.isLiquid)
          .toList();
    }
    if (_mode == TxType.ccPayment) {
      return ownOrFallback
          .where((a) => a.accountType == AccountType.cc)
          .toList();
    }
    if (_mode == TxType.investmentFunding) {
      return ownOrFallback
          .where((a) => a.accountType == AccountType.rdn)
          .toList();
    }
    if (_mode == TxType.rdnWithdrawal) {
      return ownOrFallback
          .where((a) => a.accountType.isLiquid && a.id != _fromAccId)
          .toList();
    }
    return ownOrFallback.where((a) => a.id != _fromAccId).toList();
  }

  ({int principal, int interest}) _autoSplitLoan(
    LoanPayable loan,
    int remPrincipal,
    int totalAmt,
  ) {
    if (totalAmt <= 0) return (principal: 0, interest: 0);
    if (loan.interestRateBps > 0 && remPrincipal > 0) {
      final estInterest =
          ((remPrincipal * loan.interestRateBps) / 120000.0).round();
      final clampedInterest = estInterest.clamp(0, totalAmt);
      return (
        principal: math.max(0, totalAmt - clampedInterest),
        interest: clampedInterest,
      );
    }
    return (principal: totalAmt, interest: 0);
  }

  void _syncLoanSplitForAmount() {
    if (_mode != TxType.loanPayment) return;
    final amt = IdrFormatters.evalCalculatorExpression(_expr);
    if (amt <= 0) {
      if (!_principalTouched) _principalCtrl.text = '';
      if (!_interestTouched) _interestCtrl.text = '';
      return;
    }
    final loanPos =
        _loanId != null ? widget.store.computed.loanPositions[_loanId!] : null;
    if (!_principalTouched && !_interestTouched) {
      if (loanPos != null) {
        final split = _autoSplitLoan(
          loanPos.loan,
          loanPos.remainingPrincipalIdr,
          amt,
        );
        _principalCtrl.text = split.principal > 0
            ? IdrFormatters.formatInt(split.principal)
            : '';
        _interestCtrl.text =
            split.interest > 0 ? IdrFormatters.formatInt(split.interest) : '';
      } else {
        _principalCtrl.text = IdrFormatters.formatInt(amt);
        _interestCtrl.text = '';
      }
    } else if (!_principalTouched) {
      final curInterest = IdrFormatters.readFormattedInt(_interestCtrl.text);
      final p = math.max(0, amt - curInterest);
      _principalCtrl.text = p > 0 ? IdrFormatters.formatInt(p) : '';
    } else if (!_interestTouched) {
      final curPrincipal = IdrFormatters.readFormattedInt(_principalCtrl.text);
      final i = math.max(0, amt - curPrincipal);
      _interestCtrl.text = i > 0 ? IdrFormatters.formatInt(i) : '';
    }
  }

  void _onNumpadKey(String key) {
    HapticFeedback.selectionClick();
    if (key == '⌫') {
      if (_expr.isNotEmpty) {
        setState(() {
          _expr = _expr.substring(0, _expr.length - 1);
          _syncLoanSplitForAmount();
        });
      }
      return;
    }
    if (key == 'C') {
      setState(() {
        _expr = '';
        _syncLoanSplitForAmount();
      });
      return;
    }
    if (key == '✓') {
      _submit();
      return;
    }
    if (_expr.length < 18) {
      setState(() {
        _expr += key;
        _syncLoanSplitForAmount();
      });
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
        if (parsed.suggestedSplits.length >= 2) {
          _useSplit = true;
          _initSplitLinesFromOcr(parsed.suggestedSplits);
        }
      });
      widget.onToast(
        parsed.suggestedSplits.length >= 2
            ? 'OCR (${widget.store.settings.ocrModel}): ${parsed.merchant} • Split into ${parsed.suggestedSplits.length} categories'
            : 'OCR (${widget.store.settings.ocrModel}): ${parsed.merchant} • ${IdrFormatters.formatRp(parsed.amountIdr)}',
      );
    } catch (e) {
      widget.onToast('OCR error: $e');
    } finally {
      if (mounted) setState(() => _ocrBusy = false);
    }
  }

  Future<void> _submit({bool keepOpen = false}) async {
    var amt = IdrFormatters.evalCalculatorExpression(_expr);
    if (amt <= 0 &&
        _mode == TxType.expense &&
        _useSplit &&
        _splitSum > 0) {
      amt = _splitSum;
      _expr = amt.toString();
    }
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

    final feeIdr = _supportsFee
        ? IdrFormatters.readFormattedInt(_feeCtrl.text)
        : 0;

    // Loan Payment: validate P + I == amt for both create & edit, then delegate create to atomic repo method.
    if (_mode == TxType.loanPayment) {
      final rawInterest = IdrFormatters.readFormattedInt(_interestCtrl.text);
      final rawPrincipal = IdrFormatters.readFormattedInt(_principalCtrl.text);
      final interest = rawInterest;
      final principal = (rawPrincipal == 0 &&
              rawInterest == 0 &&
              !_principalTouched &&
              !_interestTouched)
          ? amt
          : rawPrincipal;
      if (principal < 0 || interest < 0 || principal + interest != amt) {
        widget.onToast(
          'Principal (${IdrFormatters.formatRp(principal)}) + Interest (${IdrFormatters.formatRp(interest)}) must equal ${IdrFormatters.formatRp(amt)}.',
        );
        return;
      }

      if (widget.editing == null) {
        final activeLoans = widget.store.payableLoansInCurrentLens
            .where((l) => !l.isPaidOff)
            .toList();
        final targetId =
            (_loanId != null && activeLoans.any((l) => l.id == _loanId))
                ? _loanId
                : (activeLoans.isNotEmpty ? activeLoans.first.id : null);
        if (targetId == null) {
          widget.onToast('Add a Loan / Payable first in Cash & Payables.');
          return;
        }
        final loan = activeLoans.firstWhere((l) => l.id == targetId);
        try {
          final tx = await widget.store.recordLoanPayment(
            loanId: targetId,
            fromAccountId: _fromAccId,
            amountIdr: amt,
            principalIdr: principal,
            interestIdr: interest,
            feeIdr: feeIdr,
            txDate: _dateIso,
            merchant: _merchCtrl.text.trim().isNotEmpty
                ? _canonicalizeMerchantForSave(_merchCtrl.text)
                : 'Pay ${loan.name}',
            note: _noteCtrl.text.trim(),
            paymentSourceTag: _sourceTag,
            visibility: _visibility,
          );
          widget.store.rememberAccountForMode(_mode, _fromAccId);
          HapticFeedback.mediumImpact();
          if (!mounted) return;
          Navigator.of(context).pop();
          widget.onToast(
            'Paid ${loan.name} (${IdrFormatters.formatRp(amt)})',
            onUndo: () => widget.store.deleteTransaction(tx),
          );
        } on StateError catch (e) {
          if (mounted) widget.onToast(e.message);
        } catch (e) {
          if (mounted) widget.onToast('Could not log loan payment: $e');
        }
        return;
      }
    }

    final nowTs = widget.store.clock.nowIsoTimestamp();
    final txId = widget.editing?.id ?? UuidV7.generate();

    final splits = <TransactionSplit>[];
    var effectiveAccountId = _fromAccId;
    var effectiveCategoryId = _needsTo ? 'transfer' : _catId;
    if (_mode == TxType.expense && _useSplit) {
      if (_splitLines.length < 2) {
        widget.onToast('Split receipt needs at least 2 lines.');
        return;
      }
      var runningSum = 0;
      String? dominantCatId;
      var dominantAmt = -1;
      for (var i = 0; i < _splitLines.length; i++) {
        final line = _splitLines[i];
        final lineAmt = IdrFormatters.readFormattedInt(line.amountCtrl.text);
        if (lineAmt <= 0) {
          widget.onToast('Split line ${i + 1} must be greater than Rp 0');
          return;
        }
        runningSum += lineAmt;
        if (lineAmt > dominantAmt) {
          dominantAmt = lineAmt;
          dominantCatId = line.categoryId;
        }
        splits.add(
          TransactionSplit(
            id: line.existingId ?? UuidV7.generate(),
            transactionId: txId,
            accountId: _splitAccountsExpanded ? line.accountId : _fromAccId,
            amountIdr: lineAmt,
            categoryId: line.categoryId,
            householdId: widget.editing?.householdId,
            ownerUserId: widget.editing?.ownerUserId,
            visibility: _visibility,
          ),
        );
      }
      if (runningSum != amt) {
        final diff = amt - runningSum;
        widget.onToast(
          diff > 0
              ? 'Splits are short by ${IdrFormatters.formatRp(diff)} (Sum: ${IdrFormatters.formatRp(runningSum)} vs Total: ${IdrFormatters.formatRp(amt)})'
              : 'Splits exceed total by ${IdrFormatters.formatRp(diff.abs())} (Sum: ${IdrFormatters.formatRp(runningSum)} vs Total: ${IdrFormatters.formatRp(amt)})',
        );
        return;
      }
      effectiveCategoryId = dominantCatId ?? _catId;
      effectiveAccountId =
          _splitAccountsExpanded ? splits.first.accountId : _fromAccId;
    }

    final catObj = widget.store.categoryById(effectiveCategoryId);
    final merch = _merchCtrl.text.trim().isNotEmpty
        ? _canonicalizeMerchantForSave(_merchCtrl.text)
        : (_needsTo
            ? (_mode == TxType.ccPayment
                ? 'Pay CC'
                : _mode == TxType.spouseTransfer
                    ? 'Spouse Transfer'
                    : _mode == TxType.rdnWithdrawal
                        ? 'RDN Withdrawal'
                        : _mode == TxType.investmentFunding
                            ? 'Fund RDN'
                            : 'Transfer')
            : _mode == TxType.dividend
                ? 'Dividend'
                : _mode == TxType.p2pYield
                    ? 'P2P Yield'
                    : catObj.name);

    final compactId = txId.replaceAll('-', '');
    final refSuffix = compactId.length >= 10
        ? compactId.substring(compactId.length - 10).toUpperCase()
        : compactId.toUpperCase();
    final actorName = widget.store.effectiveActorName;
    final editInterest = _mode == TxType.loanPayment
        ? IdrFormatters.readFormattedInt(_interestCtrl.text)
        : (widget.editing?.interestIdr ?? 0);
    final editRawPrincipal = _mode == TxType.loanPayment
        ? IdrFormatters.readFormattedInt(_principalCtrl.text)
        : (widget.editing?.principalIdr ?? 0);
    final loanPrincipal = _mode == TxType.loanPayment &&
            editRawPrincipal == 0 &&
            editInterest == 0 &&
            !_principalTouched &&
            !_interestTouched
        ? amt
        : editRawPrincipal;
    final loanInterest = editInterest;
    final entry = LedgerTransaction(
      id: txId,
      txDate: _dateIso,
      txType: _mode,
      accountId: effectiveAccountId,
      toAccountId: resolvedTo,
      amountIdr: amt,
      feeIdr: feeIdr,
      categoryId: effectiveCategoryId,
      merchant: merch,
      note: _noteCtrl.text.trim(),
      refNo: widget.editing?.refNo ?? 'MAN$refSuffix',
      source: widget.editing?.source ?? TxSource.manual,
      sourceHash: widget.editing?.sourceHash,
      linkedCicilanId: widget.editing?.linkedCicilanId,
      installmentNo: widget.editing?.installmentNo,
      linkedLoanId:
          _mode == TxType.loanPayment ? _loanId : widget.editing?.linkedLoanId,
      linkedAssetId: widget.editing?.linkedAssetId,
      paymentSourceTag: _supportsSourceTag ? _sourceTag : null,
      principalIdr: loanPrincipal,
      interestIdr: loanInterest,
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
    try {
      await widget.store.saveTransaction(entry);
    } on StateError catch (e) {
      if (mounted) widget.onToast(e.message);
      return;
    } catch (e) {
      if (mounted) widget.onToast('Could not save entry: $e');
      return;
    }
    widget.store.rememberAccountForMode(_mode, _fromAccId);
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    if (keepOpen && prevBackup == null) {
      setState(() {
        _expr = '';
        _merchCtrl.clear();
        _noteCtrl.clear();
        _feeCtrl.clear();
        _disposeSplitLines();
        _useSplit = false;
        _splitAccountsExpanded = false;
        _acceptedMerchantText = null;
        _merchantSuggestions = const [];
        _categoryTouchedByUser = false;
        _sourceTagTouchedByUser = false;
        _scopeTouchedByUser = false;
        _merchantIndexCache.clear();
      });
      widget.onToast(
        'Logged ${IdrFormatters.formatRp(amt)} • ${entry.merchant} — ready for next',
        onUndo: () => widget.store.deleteTransaction(entry),
      );
      return;
    }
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
    try {
      await widget.store.deleteTransaction(ed);
    } on StateError catch (e) {
      if (mounted) widget.onToast(e.message);
      return;
    } catch (e) {
      if (mounted) widget.onToast('Could not delete entry: $e');
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    widget.onToast(
      'Deleted "${ed.merchant}"',
      onUndo: () => widget.store.saveTransaction(ed),
    );
  }

  int _modeSlotIndex() {
    if (_mode == TxType.expense) return 0;
    if (_mode.isInflow) return 1; // income | dividend | p2pYield
    if (_mode == TxType.ccPayment || _mode == TxType.loanPayment) return 3;
    return 2; // transfer | spouseTransfer | investmentFunding | rdnWithdrawal
  }

  void _selectMode(TxType next) {
    HapticFeedback.selectionClick();
    setState(() {
      _mode = next;
      _acceptedMerchantText = null;
      _categoryTouchedByUser = widget.editing != null;
      final exact = widget.editing == null
          ? MerchantSuggester.findExactNormalizedMatch(
              query: _merchCtrl.text,
              index: _merchantIndexForMode(_mode),
            )
          : null;
      _catId = (exact != null && exact.preferredCategoryId != null)
          ? exact.preferredCategoryId!
          : CsvDedupeEngine.autoCategorize(
              merchant: _merchCtrl.text,
              txType: _mode,
              categories: widget.store.snapshot.categories,
            );
      _merchantSuggestions = _computeMerchantSuggestions(_merchCtrl.text, _mode);
      final writable =
          widget.store.writableAccounts.where((a) => !a.isArchived).toList();
      final active = writable.isNotEmpty
          ? writable
          : widget.store.snapshot.accounts
              .where((a) => !a.isArchived)
              .toList();
      final poolMasterId = widget.store.ownPoolMaster?.id;
      final firstPooled = widget.store.ownPooledAccounts.isNotEmpty
          ? widget.store.ownPooledAccounts.first.id
          : (widget.store.visiblePooledAccounts.isNotEmpty
              ? widget.store.visiblePooledAccounts.first.id
              : null);
      final remembered = widget.store.lastUsedAccountForMode(_mode);
      final validRemembered =
          (remembered != null && active.any((a) => a.id == remembered))
              ? remembered
              : null;

      if (_mode == TxType.ccPayment) {
        _toAccId = widget.targetCcId ?? _firstOfType(active, AccountType.cc);
        final cc =
            _toAccId != null ? widget.store.accountById(_toAccId!) : null;
        final fundId = cc?.defaultFundingAccountId;
        if (fundId != null && active.any((a) => a.id == fundId)) {
          _fromAccId = fundId;
        }
        if (widget.editing == null && _expr.isEmpty && _toAccId != null) {
          final due = _defaultCcPayAmount(_toAccId!);
          if (due > 0) _expr = due.toString();
        }
      } else if (_mode == TxType.loanPayment) {
        _principalTouched = false;
        _interestTouched = false;
        final activeLoans = widget.store.payableLoansInCurrentLens
            .where((l) => !l.isPaidOff)
            .toList();
        _loanId ??= activeLoans.isNotEmpty ? activeLoans.first.id : null;
        _fromAccId = validRemembered ??
            poolMasterId ??
            firstPooled ??
            _firstOfType(active, AccountType.bank) ??
            _fromAccId;
        if (_loanId != null) {
          final pos = widget.store.computed.loanPositions[_loanId!];
          final loan = pos?.loan;
          if (loan != null && _expr.isEmpty) {
            final rem = pos!.remainingPrincipalIdr;
            final suggested = loan.monthlyPaymentIdr > 0
                ? (loan.monthlyPaymentIdr < rem ? loan.monthlyPaymentIdr : rem)
                : rem;
            if (suggested > 0) {
              _expr = suggested.toString();
              final split = _autoSplitLoan(loan, rem, suggested);
              _principalCtrl.text = split.principal > 0
                  ? IdrFormatters.formatInt(split.principal)
                  : '';
              _interestCtrl.text = split.interest > 0
                  ? IdrFormatters.formatInt(split.interest)
                  : '';
            }
          } else if (_expr.isNotEmpty) {
            _syncLoanSplitForAmount();
          }
        } else if (_expr.isNotEmpty) {
          _syncLoanSplitForAmount();
        }
      } else if (_mode == TxType.investmentFunding) {
        _fromAccId = validRemembered ??
            poolMasterId ??
            firstPooled ??
            _firstOfType(active, AccountType.bank) ??
            _fromAccId;
        _toAccId = _firstOfType(active, AccountType.rdn) ?? _toAccId;
      } else if (_mode == TxType.rdnWithdrawal) {
        _fromAccId = _firstOfType(active, AccountType.rdn) ?? _fromAccId;
        _toAccId = poolMasterId ??
            firstPooled ??
            _firstOfType(active, AccountType.bank);
      } else if (_mode == TxType.expense || _mode.isInflow) {
        _fromAccId = validRemembered ??
            poolMasterId ??
            firstPooled ??
            _firstOfType(active, AccountType.bank) ??
            _fromAccId;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = NaivesColors.of(context);
    final val = IdrFormatters.evalCalculatorExpression(_expr);
    final fromList = _fromList();
    final toList = _toList();
    final positions = widget.store.computed.positions;
    final masked = widget.store.settings.privacyMode;
    if (_needsTo &&
        toList.isNotEmpty &&
        !toList.any((a) => a.id == _toAccId)) {
      _toAccId = toList.first.id;
    }
    if (fromList.isNotEmpty && !fromList.any((a) => a.id == _fromAccId)) {
      _fromAccId = fromList.first.id;
    }

    // Strict CategoryGroup filtering (expense vs income).
    final allUsableCats = widget.store.snapshot.categories
        .where((cat) =>
            !cat.isArchived &&
            cat.id != 'transfer' &&
            cat.id != 'reconcile')
        .toList();
    final groupFiltered = _mode.isInflow
        ? allUsableCats
            .where((cat) => cat.categoryGroup == CategoryGroup.income)
            .toList()
        : allUsableCats
            .where((cat) => cat.categoryGroup == CategoryGroup.expense)
            .toList();
    final cats = groupFiltered.isNotEmpty ? groupFiltered : allUsableCats;
    if (!_needsTo &&
        _mode != TxType.loanPayment &&
        cats.isNotEmpty &&
        !cats.any((cat) => cat.id == _catId)) {
      _catId = cats.first.id;
    }
    final activeLoans = widget.store.payableLoansInCurrentLens
        .where((l) => !l.isPaidOff)
        .toList();

    final modeSlot = _modeSlotIndex();
    final isMoveGroup = modeSlot == 2;
    final amtColor = _mode.isInflow
        ? c.sage
        : _mode == TxType.expense
            ? c.vermilion
            : c.indigo;

    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final keyboardOpen = bottomInset > 100;

    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.93,
        ),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: c.borderStrong)),
        ),
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          16 + bottomInset,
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
              // Header row: Mascot + title + OCR + Close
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
                          style: NaivesTypography.display(
                            context,
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          widget.editing != null
                              ? () {
                                  final ed = widget.editing!;
                                  final creator =
                                      widget.store.resolveAuthorName(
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
                              : 'Logging as ${widget.store.effectiveActorName} (${_scope == OwnerScope.household ? 'Household' : 'Personal'}) • WIB ${widget.store.clock.todayIso()}',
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
                  if (widget.editing == null) ...[
                    KakeiboPressScale(
                      onTap: _ocrBusy ? null : _runOcr,
                      child: Container(
                        height: 34,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: c.elevated,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: c.borderStrong),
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
                              style: NaivesTypography.uiText(
                                context,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: c.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('quick_record_log_next'),
                      onPressed: () => _submit(keepOpen: true),
                      tooltip: 'Log & Add Another',
                      icon: Icon(
                        Icons.playlist_add_rounded,
                        color: c.sage,
                        size: 21,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                  const SizedBox(width: 2),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: c.ink2, size: 20),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [

              // Fixed equal-width 4-slot sliding mode bar (ZERO horizontal scroll!)
              NaivesSegmentBar(
                labels: const ['Spend', 'Income', 'Move', 'Pay'],
                selectedIndex: modeSlot,
                accentColor: amtColor,
                height: 34,
                onChanged: (idx) {
                  if (idx == 0) _selectMode(TxType.expense);
                  if (idx == 1) {
                    if (!_mode.isInflow) _selectMode(TxType.income);
                  }
                  if (idx == 2) {
                    if (!isMoveGroup) _selectMode(TxType.transfer);
                  }
                  if (idx == 3) {
                    if (_mode != TxType.ccPayment &&
                        _mode != TxType.loanPayment) {
                      _selectMode(TxType.ccPayment);
                    }
                  }
                },
              ),

              if (_mode.isInflow) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final sub in const [
                      (TxType.income, 'Income'),
                      (TxType.dividend, 'Dividend'),
                      (TxType.p2pYield, 'P2P Yield'),
                    ])
                      ChoiceChip(
                        label: Text(
                          sub.$2,
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _mode == sub.$1 ? c.sage : c.ink2,
                          ),
                        ),
                        selected: _mode == sub.$1,
                        selectedColor: c.sageBg,
                        backgroundColor: c.elevated,
                        side: BorderSide(
                          color: _mode == sub.$1 ? c.sage : c.border,
                        ),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) => _selectMode(sub.$1),
                      ),
                  ],
                ),
              ],

              if (isMoveGroup) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final sub in const [
                      (TxType.transfer, 'Transfer'),
                      (TxType.spouseTransfer, 'Spouse'),
                      (TxType.investmentFunding, 'Invest RDN'),
                      (TxType.rdnWithdrawal, 'RDN Withdraw'),
                    ])
                      ChoiceChip(
                        label: Text(
                          sub.$2,
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _mode == sub.$1 ? c.indigo : c.ink2,
                          ),
                        ),
                        selected: _mode == sub.$1,
                        selectedColor: c.indigoBg,
                        backgroundColor: c.elevated,
                        side: BorderSide(
                          color: _mode == sub.$1 ? c.indigo : c.border,
                        ),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) => _selectMode(sub.$1),
                      ),
                  ],
                ),
              ],

              if (modeSlot == 3) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final sub in const [
                      (TxType.ccPayment, 'Credit Card'),
                      (TxType.loanPayment, 'Loan / Payable'),
                    ])
                      ChoiceChip(
                        label: Text(
                          sub.$2,
                          style: NaivesTypography.uiText(
                            context,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _mode == sub.$1 ? c.indigo : c.ink2,
                          ),
                        ),
                        selected: _mode == sub.$1,
                        selectedColor: c.indigoBg,
                        backgroundColor: c.elevated,
                        side: BorderSide(
                          color: _mode == sub.$1 ? c.indigo : c.border,
                        ),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) => _selectMode(sub.$1),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 9),

              // Paper-lined Hero Amount Display
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: c.inputBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: c.borderStrong),
                ),
                child: Column(
                  children: [
                    Text(
                      () {
                        final formatted =
                            IdrFormatters.formatCalculatorExpression(_expr);
                        if (formatted.isNotEmpty) return formatted;
                        return _mode == TxType.ccPayment && _toAccId != null
                            ? 'Settling ${widget.store.accountById(_toAccId!)?.name ?? 'CC'}'
                            : 'Exact Integer IDR';
                      }(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NaivesTypography.money(
                        context,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: c.ink2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Divider(height: 6, thickness: 0.7, color: c.border),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        IdrFormatters.formatRp(val),
                        style: NaivesTypography.money(
                          context,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          color: amtColor,
                          letterSpacing: -0.7,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 9),

              // 2-Column Structured Dropdown Row (ZERO horizontal scroll!)
              if (_needsTo) ...[
                Row(
                  children: [
                    Expanded(
                      child: AccountDropdownField(
                        accounts: fromList,
                        selectedId: _fromAccId,
                        positions: positions,
                        masked: masked,
                        label: 'From Account',
                        compact: true,
                        onSelected: (id) => setState(() => _fromAccId = id),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: c.ink2,
                      ),
                    ),
                    Expanded(
                      child: AccountDropdownField(
                        accounts: toList,
                        selectedId: _toAccId,
                        positions: positions,
                        masked: masked,
                        label: _mode == TxType.ccPayment
                            ? 'Credit Card'
                            : 'To Account',
                        compact: true,
                        onSelected: (id) {
                          setState(() {
                            _toAccId = id;
                            final match = widget.store.accountById(id);
                            if (_mode == TxType.ccPayment &&
                                match?.defaultFundingAccountId != null &&
                                widget.store.snapshot.accounts.any((x) =>
                                    x.id == match!.defaultFundingAccountId &&
                                    !x.isArchived)) {
                              _fromAccId = match!.defaultFundingAccountId!;
                            }
                            if (_mode == TxType.ccPayment &&
                                widget.editing == null) {
                              final due = _defaultCcPayAmount(id);
                              _expr = due > 0 ? due.toString() : '';
                            }
                          });
                        },
                      ),
                    ),
                  ],
                ),
                if (_mode == TxType.ccPayment && _toAccId != null)
                  Builder(
                    builder: (_) {
                      final ccPos = positions[_toAccId!];
                      if (ccPos == null ||
                          (ccPos.billedDueIdr <= 0 &&
                              ccPos.statementDebtIdr <= 0)) {
                        return const SizedBox.shrink();
                      }
                      final showBilled = ccPos.billedDueIdr > 0;
                      final showFull = ccPos.statementDebtIdr > 0 &&
                          ccPos.statementDebtIdr != ccPos.billedDueIdr;
                      if (!showBilled && !showFull) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 7),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 5,
                          children: [
                            if (showBilled)
                              InkWell(
                                key: const ValueKey('cc_pay_billed_chip'),
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => setState(
                                  () => _expr = ccPos.billedDueIdr.toString(),
                                ),
                                child: NaivesPill(
                                  text:
                                      'Statement Due: ${IdrFormatters.formatCompactRp(ccPos.billedDueIdr)}',
                                  color: ccPos.isStatementOverdue
                                      ? c.vermilion
                                      : c.ochre,
                                  background: ccPos.isStatementOverdue
                                      ? c.vermilionBg
                                      : c.ochreBg,
                                ),
                              ),
                            if (showFull)
                              InkWell(
                                key: const ValueKey('cc_pay_full_chip'),
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => setState(
                                  () =>
                                      _expr = ccPos.statementDebtIdr.toString(),
                                ),
                                child: NaivesPill(
                                  text:
                                      'Full Balance: ${IdrFormatters.formatCompactRp(ccPos.statementDebtIdr)}',
                                  color: c.indigo,
                                  background: c.indigoBg,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
              ] else if (_mode == TxType.loanPayment) ...[
                Row(
                  children: [
                    Expanded(
                      child: AccountDropdownField(
                        accounts: fromList,
                        selectedId: _fromAccId,
                        positions: positions,
                        masked: masked,
                        label: 'From Account',
                        compact: true,
                        onSelected: (id) => setState(() => _fromAccId = id),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: c.ink2,
                      ),
                    ),
                    Expanded(
                      child: Container(
                        height: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: c.inputBg,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: c.borderStrong),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            isExpanded: true,
                            value: activeLoans.any((l) => l.id == _loanId)
                                ? _loanId
                                : (activeLoans.isNotEmpty
                                    ? activeLoans.first.id
                                    : null),
                            hint: Text(
                              'No active loans',
                              style: NaivesTypography.uiText(
                                context,
                                fontSize: 11.5,
                                color: c.ink3,
                              ),
                            ),
                            items: activeLoans
                                .map((l) => DropdownMenuItem(
                                      value: l.id,
                                      child: Text(
                                        l.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: NaivesTypography.uiText(
                                          context,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ))
                                .toList(),
                            onChanged: (id) {
                              if (id == null) return;
                              setState(() {
                                _loanId = id;
                                _principalTouched = false;
                                _interestTouched = false;
                                final pos =
                                    widget.store.computed.loanPositions[id];
                                final loan = pos?.loan;
                                if (loan != null) {
                                  final rem = pos!.remainingPrincipalIdr;
                                  final suggested = loan.monthlyPaymentIdr > 0
                                      ? (loan.monthlyPaymentIdr < rem
                                          ? loan.monthlyPaymentIdr
                                          : rem)
                                      : rem;
                                  if (suggested > 0) {
                                    _expr = suggested.toString();
                                    final split =
                                        _autoSplitLoan(loan, rem, suggested);
                                    _principalCtrl.text = split.principal > 0
                                        ? IdrFormatters.formatInt(
                                            split.principal,
                                          )
                                        : '';
                                    _interestCtrl.text = split.interest > 0
                                        ? IdrFormatters.formatInt(
                                            split.interest,
                                          )
                                        : '';
                                  }
                                  if (_merchCtrl.text.trim().isEmpty ||
                                      _merchCtrl.text.startsWith('Pay ')) {
                                    _merchCtrl.text = 'Pay ${loan.name}';
                                  }
                                }
                              });
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (activeLoans.isEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: c.ochreBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.ochre, width: 0.8),
                    ),
                    child: Text(
                      'No active loans yet — add one in Cash → Active Loans.',
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: c.ochre,
                      ),
                    ),
                  ),
                ],
              ] else ...[
                Row(
                  children: [
                    Expanded(
                      child: AccountDropdownField(
                        accounts: fromList,
                        selectedId: _fromAccId,
                        positions: positions,
                        masked: masked,
                        label: 'Account',
                        onSelected: (id) => setState(() => _fromAccId = id),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: CategoryDropdownField(
                        categories: cats,
                        selectedId: _catId,
                        categorySpendIdr: widget.store.computed.categorySpendIdr,
                        label: 'Category',
                        onSelected: (id) {
                          setState(() {
                            _categoryTouchedByUser = true;
                            _catId = id;
                            if (id == 'family' && !_scopeTouchedByUser) {
                              _scope = OwnerScope.familySupport;
                            }
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 8),
              // Merchant + Date row (Merchant stays FIRST TextField in sheet!)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _merchCtrl,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) =>
                          FocusManager.instance.primaryFocus?.unfocus(),
                      decoration: const InputDecoration(
                        hintText: 'Merchant (Fore Coffee, SPBU...)',
                      ),
                      onChanged: (txt) {
                        final trimmed = txt.trim();
                        final acceptedMatches =
                            _acceptedMerchantText != null &&
                                _acceptedMerchantText == trimmed;
                        final suggestions = acceptedMatches
                            ? const <MerchantSuggestion>[]
                            : _computeMerchantSuggestions(txt, _mode);
                        var nextCatId = _catId;
                        var nextScope = _scope;
                        if (!_needsTo &&
                            _mode != TxType.loanPayment &&
                            !_categoryTouchedByUser) {
                          final exact =
                              MerchantSuggester.findExactNormalizedMatch(
                            query: txt,
                            index: _merchantIndexForMode(_mode),
                          );
                          if (exact != null &&
                              exact.preferredCategoryId != null) {
                            nextCatId = exact.preferredCategoryId!;
                            if (!_scopeTouchedByUser) {
                              nextScope = exact.preferredScope;
                            }
                          } else {
                            final sug = CsvDedupeEngine.autoCategorize(
                              merchant: txt,
                              txType: _mode,
                              categories: widget.store.snapshot.categories,
                            );
                            nextCatId = sug;
                            if (sug == 'family' && !_scopeTouchedByUser) {
                              nextScope = OwnerScope.familySupport;
                            }
                          }
                        }
                        setState(() {
                          if (!acceptedMatches) _acceptedMerchantText = null;
                          _merchantSuggestions = suggestions;
                          _catId = nextCatId;
                          _scope = nextScope;
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 7),
                  KakeiboPressScale(
                    onTap: _pickDate,
                    child: Container(
                      height: 46,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.inputBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: c.borderStrong),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _dateIso,
                            style: NaivesTypography.money(
                              context,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 14,
                            color: c.ink2,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (_merchantSuggestions.isNotEmpty &&
                  _acceptedMerchantText != _merchCtrl.text.trim())
                _buildMerchantSuggestionsTray(context, c)
              else if (widget.editing == null &&
                  !_needsTo &&
                  _mode != TxType.loanPayment &&
                  _merchCtrl.text.trim().isEmpty)
                () {
                  final routines = MerchantSuggester.topRoutines(
                    _merchantIndexForMode(_mode),
                    limit: 3,
                  );
                  if (routines.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      key: const ValueKey('merchant_routine_chips'),
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final r in routines)
                          () {
                            final cat = r.preferredCategoryId != null
                                ? widget.store.categoryById(r.preferredCategoryId!)
                                : null;
                            return ActionChip(
                              label: Text(
                                '${cat?.emoticon ?? '⚡'} ${r.canonicalName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NaivesTypography.uiText(
                                  context,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: c.ink,
                                ),
                              ),
                              backgroundColor: c.elevated,
                              side: BorderSide(color: c.borderStrong),
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              onPressed: () => _applyMerchantSuggestion(r),
                            );
                          }(),
                      ],
                    ),
                  );
                }(),

              const SizedBox(height: 8),
              // Compact utility chips row: Quick Date + Split/Source/Scope + Shared/Private
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  () {
                    final todayIso = widget.store.clock.todayIso();
                    final parsedToday =
                        DateTime.tryParse(todayIso) ?? widget.store.clock.nowWib();
                    final yesterdayIso = WibClock.formatIsoDate(
                      parsedToday.subtract(const Duration(days: 1)),
                    );
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final item in [
                          ('Today', todayIso),
                          ('Yest.', yesterdayIso),
                        ]) ...[
                          if (item.$1 == 'Yest.') const SizedBox(width: 4),
                          ChoiceChip(
                            label: Text(
                              item.$1,
                              style: NaivesTypography.uiText(
                                context,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: _dateIso == item.$2 ? c.sage : c.ink2,
                              ),
                            ),
                            selected: _dateIso == item.$2,
                            selectedColor: c.sageBg,
                            backgroundColor: c.elevated,
                            side: BorderSide(
                              color: _dateIso == item.$2 ? c.sage : c.border,
                            ),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onSelected: (_) {
                              HapticFeedback.selectionClick();
                              setState(() => _dateIso = item.$2);
                            },
                          ),
                        ],
                      ],
                    );
                  }(),
                  if (_mode == TxType.expense)
                    ActionChip(
                      key: const ValueKey('quick_record_split_toggle'),
                      label: Text(
                        _useSplit ? '− Remove Split' : '+ Split',
                        style: NaivesTypography.uiText(
                          context,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: _useSplit ? c.vermilion : c.sage,
                        ),
                      ),
                      backgroundColor: _useSplit ? c.vermilionBg : c.sageBg,
                      side: BorderSide(
                        color: _useSplit ? c.vermilion : c.sage,
                      ),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onPressed: () => setState(() {
                        if (_useSplit) {
                          _useSplit = false;
                          _disposeSplitLines();
                          _splitAccountsExpanded = false;
                        } else {
                          _useSplit = true;
                          _initSplitLines();
                        }
                      }),
                    ),
                  if (_supportsSourceTag)
                    PaymentSourceTagDropdownField(
                      tags: widget.store.availablePaymentSourceTags,
                      selectedTag: _sourceTag,
                      compact: true,
                      onSelected: (tag) => setState(() {
                        _sourceTagTouchedByUser = true;
                        _sourceTag = tag;
                      }),
                    ),
                  if (!_needsTo && _mode != TxType.loanPayment)
                    ActionChip(
                      label: Text(
                        'Scope: ${_scope.dbValue}',
                        style: NaivesTypography.uiText(
                          context,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                      backgroundColor: c.elevated,
                      side: BorderSide(color: c.border),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onPressed: () {
                        const order = OwnerScope.values;
                        setState(() {
                          _scopeTouchedByUser = true;
                          _scope =
                              order[(order.indexOf(_scope) + 1) % order.length];
                        });
                      },
                    ),
                  ChoiceChip(
                    label: Text(
                      _visibility == RecordVisibility.shared
                          ? 'Shared'
                          : 'Private',
                      style: NaivesTypography.uiText(
                        context,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: _visibility == RecordVisibility.private
                            ? c.ochre
                            : c.ink2,
                      ),
                    ),
                    selected: _visibility == RecordVisibility.private,
                    selectedColor: c.ochreBg,
                    backgroundColor: c.elevated,
                    side: BorderSide(
                      color: _visibility == RecordVisibility.private
                          ? c.ochre
                          : c.border,
                    ),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onSelected: (_) => setState(() {
                      _visibility = _visibility == RecordVisibility.shared
                          ? RecordVisibility.private
                          : RecordVisibility.shared;
                    }),
                  ),
                ],
              ),

              if (_mode == TxType.expense && _useSplit) ...[
                const SizedBox(height: 8),
                Builder(
                  builder: (_) {
                    final expCats = _expenseCategories();
                    final splitSum = _splitSum;
                    final rem = _splitRemaining(val);
                    final isBalanced = val > 0 && rem == 0 && splitSum > 0;
                    final statusText = isBalanced
                        ? 'Balanced ✓'
                        : (rem > 0
                            ? 'Left ${IdrFormatters.formatCompactRp(rem)}'
                            : (rem < 0
                                ? 'Over ${IdrFormatters.formatCompactRp(rem.abs())}'
                                : 'Enter lines'));
                    final statusColor = isBalanced
                        ? c.sage
                        : (rem < 0 ? c.vermilion : c.ochre);
                    final statusBg = isBalanced
                        ? c.sageBg
                        : (rem < 0 ? c.vermilionBg : c.ochreBg);
                    return Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: c.elevated,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: isBalanced
                              ? c.sage.withValues(alpha: 0.5)
                              : c.borderStrong,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      'Split Receipt (${_splitLines.length})',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NaivesTypography.uiText(
                                        context,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  NaivesPill(
                                    key: const ValueKey('split_balance_pill'),
                                    text: statusText,
                                    color: statusColor,
                                    background: statusBg,
                                  ),
                                ],
                              ),
                              InkWell(
                                key: const ValueKey(
                                  'split_multi_account_toggle',
                                ),
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => setState(() {
                                  _splitAccountsExpanded =
                                      !_splitAccountsExpanded;
                                }),
                                child: NaivesPill(
                                  text: _splitAccountsExpanded
                                      ? 'Multi-acc ON'
                                      : 'Multi-account',
                                  color: _splitAccountsExpanded
                                      ? c.indigo
                                      : c.ink2,
                                  background: _splitAccountsExpanded
                                      ? c.indigoBg
                                      : c.surface,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          for (var i = 0; i < _splitLines.length; i++) ...[
                            if (i > 0) const SizedBox(height: 7),
                            Builder(
                              builder: (_) {
                                final line = _splitLines[i];
                                final safeCatId = expCats.any(
                                  (cat) => cat.id == line.categoryId,
                                )
                                    ? line.categoryId
                                    : (expCats.isNotEmpty
                                        ? expCats.first.id
                                        : _catId);
                                if (safeCatId != line.categoryId) {
                                  line.categoryId = safeCatId;
                                }
                                final safeAccId = fromList.any(
                                  (a) => a.id == line.accountId,
                                )
                                    ? line.accountId
                                    : _fromAccId;
                                if (safeAccId != line.accountId) {
                                  line.accountId = safeAccId;
                                }
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          flex: 6,
                                          child: CategoryDropdownField(
                                            categories: expCats,
                                            selectedId: safeCatId,
                                            label: 'Cat ${i + 1}',
                                            height: 42,
                                            onSelected: (cid) => setState(
                                              () => line.categoryId = cid,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          flex: 5,
                                          child: SizedBox(
                                            height: 42,
                                            child: TextField(
                                              key: ValueKey('split_amount_$i'),
                                              controller: line.amountCtrl,
                                              keyboardType:
                                                  TextInputType.number,
                                              inputFormatters: [
                                                IdrThousandsInputFormatter(),
                                              ],
                                              onChanged: (_) =>
                                                  setState(() {}),
                                              style: NaivesTypography.money(
                                                context,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                              ),
                                              decoration: InputDecoration(
                                                labelText: 'Line ${i + 1} (Rp)',
                                                isDense: true,
                                                contentPadding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 10,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        if (_splitLines.length > 2)
                                          SizedBox(
                                            width: 30,
                                            height: 36,
                                            child: IconButton(
                                              padding: EdgeInsets.zero,
                                              visualDensity:
                                                  VisualDensity.compact,
                                              tooltip: 'Remove line',
                                              icon: Icon(
                                                Icons.close_rounded,
                                                size: 16,
                                                color: c.ink3,
                                              ),
                                              onPressed: () {
                                                setState(() {
                                                  final removed =
                                                      _splitLines.removeAt(i);
                                                  removed.amountCtrl.dispose();
                                                });
                                              },
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (_splitAccountsExpanded) ...[
                                      const SizedBox(height: 6),
                                      AccountDropdownField(
                                        accounts: fromList,
                                        selectedId: safeAccId,
                                        positions: positions,
                                        masked: masked,
                                        label: 'Account ${i + 1}',
                                        compact: true,
                                        onSelected: (aid) => setState(
                                          () => line.accountId = aid,
                                        ),
                                      ),
                                    ],
                                  ],
                                );
                              },
                            ),
                          ],
                          const SizedBox(height: 9),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              InkWell(
                                key: const ValueKey('split_add_line_btn'),
                                borderRadius: BorderRadius.circular(999),
                                onTap: () {
                                  setState(() {
                                    final used = _splitLines
                                        .map((l) => l.categoryId)
                                        .toSet();
                                    final nextCat = _nextExpenseCategoryId(
                                      excluding: used,
                                    );
                                    final left = _splitRemaining(val);
                                    _splitLines.add(
                                      _SplitLineDraft(
                                        categoryId: nextCat,
                                        accountId: _fromAccId,
                                        amountCtrl: TextEditingController(
                                          text: left > 0
                                              ? IdrFormatters.formatInt(left)
                                              : '',
                                        ),
                                      ),
                                    );
                                  });
                                },
                                child: NaivesPill(
                                  text: '+ Add Line',
                                  color: c.sage,
                                  background: c.sageBg,
                                ),
                              ),
                              if (val > 0 && _splitLines.length >= 2)
                                InkWell(
                                  key: const ValueKey('split_balance_last_btn'),
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () {
                                    setState(() {
                                      var sumOthers = 0;
                                      for (var i = 0;
                                          i < _splitLines.length - 1;
                                          i++) {
                                        sumOthers +=
                                            IdrFormatters.readFormattedInt(
                                          _splitLines[i].amountCtrl.text,
                                        );
                                      }
                                      final lastAmt = math.max(0, val - sumOthers);
                                      _splitLines.last.amountCtrl.text =
                                          lastAmt > 0
                                              ? IdrFormatters.formatInt(lastAmt)
                                              : '';
                                    });
                                  },
                                  child: NaivesPill(
                                    text: 'Balance Last',
                                    color: c.indigo,
                                    background: c.indigoBg,
                                  ),
                                ),
                              if (splitSum > 0 && splitSum != val)
                                InkWell(
                                  key: const ValueKey('split_use_sum_btn'),
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () {
                                    setState(() => _expr = splitSum.toString());
                                  },
                                  child: NaivesPill(
                                    text:
                                        'Use Sum (${IdrFormatters.formatCompactRp(splitSum)})',
                                    color: c.ochre,
                                    background: c.ochreBg,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],

              if (_mode == TxType.loanPayment) ...[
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
                        child: TextField(
                          controller: _principalCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [IdrThousandsInputFormatter()],
                          decoration: const InputDecoration(
                            labelText: 'Principal (Rp)',
                            isDense: true,
                          ),
                          onChanged: (txt) {
                            _principalTouched = true;
                            final p = IdrFormatters.readFormattedInt(txt);
                            final total =
                                IdrFormatters.evalCalculatorExpression(_expr);
                            if (total >= p && p >= 0) {
                              _interestCtrl.text = total - p > 0
                                  ? IdrFormatters.formatInt(total - p)
                                  : '';
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _interestCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [IdrThousandsInputFormatter()],
                          decoration: const InputDecoration(
                            labelText: 'Interest (Rp)',
                            isDense: true,
                          ),
                          onChanged: (txt) {
                            _interestTouched = true;
                            final i = IdrFormatters.readFormattedInt(txt);
                            final total =
                                IdrFormatters.evalCalculatorExpression(_expr);
                            if (total >= i && i >= 0) {
                              _principalCtrl.text = total - i > 0
                                  ? IdrFormatters.formatInt(total - i)
                                  : '';
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              if (_supportsFee) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _feeCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [IdrThousandsInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: 'Bank / Admin Fee (Rp, optional)',
                    hintText: '0 (e.g. 2.500 or 6.500)',
                  ),
                ),
              ],

              const SizedBox(height: 7),
              TextField(
                controller: _noteCtrl,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                decoration: const InputDecoration(
                  hintText: 'Optional note...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),

              if (!keyboardOpen)
                // Tactile Calculator Numpad (80ms press scale 0.95 + selectionClick)
                GridView.count(
                  crossAxisCount: 4,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  childAspectRatio: 2.05,
                  children: const [
                    '7', '8', '9', '⌫',
                    '4', '5', '6', '+',
                    '1', '2', '3', '-',
                    '000', '0', 'C', '✓',
                  ].map((k) {
                    final isOk = k == '✓';
                    final is000 = k == '000';
                    final isOp = k == '⌫' || k == '+' || k == '-' || k == 'C';
                    return KakeiboPressScale(
                      scale: 0.95,
                      enableHaptics: false, // _onNumpadKey triggers selectionClick
                      onTap: () => _onNumpadKey(k),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isOk ? c.sage : c.elevated,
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
                                      Icon(
                                        Icons.check_rounded,
                                        size: 16,
                                        color: c.onPrimary,
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        widget.editing != null ? 'Save' : 'Log',
                                        style: NaivesTypography.money(
                                          context,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: c.onPrimary,
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(
                                    k,
                                    style: NaivesTypography.money(
                                      context,
                                      fontSize: is000 ? 13 : 15.5,
                                      fontWeight: FontWeight.w700,
                                      color: is000
                                          ? c.sage
                                          : isOp
                                              ? c.indigo
                                              : c.ink,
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
              if (keyboardOpen) ...[
                const SizedBox(height: 8),
                Row(
                  key: const ValueKey('quick_record_keyboard_bar'),
                  children: [
                    SizedBox(
                      height: 44,
                      child: OutlinedButton.icon(
                        key: const ValueKey('quick_record_show_numpad_btn'),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          FocusManager.instance.primaryFocus?.unfocus();
                        },
                        icon: const Icon(Icons.dialpad_rounded, size: 17),
                        label: const Text('Numpad'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: ElevatedButton.icon(
                          key: const ValueKey(
                            'quick_record_keyboard_submit_btn',
                          ),
                          onPressed: _submit,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.sage,
                            foregroundColor: c.onPrimary,
                          ),
                          icon: const Icon(Icons.check_rounded, size: 17),
                          label: Text(
                            val > 0
                                ? '${widget.editing != null ? 'Save' : 'Log'} ${IdrFormatters.formatCompactRp(val)}'
                                : (widget.editing != null
                                    ? 'Save Entry'
                                    : 'Log Entry'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
      ),
    );
  }
}

class _SplitLineDraft {
  _SplitLineDraft({
    this.existingId,
    required this.categoryId,
    required this.accountId,
    required this.amountCtrl,
  });

  final String? existingId;
  String categoryId;
  String accountId;
  final TextEditingController amountCtrl;
}
