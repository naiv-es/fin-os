import '../domain/csv_dedupe_engine.dart';
import '../domain/models.dart';
import '../domain/seed_data.dart';
import '../domain/wib_clock.dart';
import 'naives_repository.dart';

/// Pure-Dart in-memory [NaivesRepository] implementation used on Flutter Web
/// live previews (`kIsWeb`), keeping Android/iOS SQLite v3 persistence untouched.
class InMemoryNaivesRepository extends NaivesRepository {
  InMemoryNaivesRepository({super.clock});

  NaivesLedgerSnapshot? _snapshot;

  NaivesLedgerSnapshot get _snap {
    final s = _snapshot;
    if (s == null) {
      throw StateError('InMemoryNaivesRepository.loadOrSeed() not initialized');
    }
    return s;
  }

  @override
  Future<void> init() async {}

  @override
  Future<void> close() async {}

  @override
  Future<NaivesLedgerSnapshot?> loadSnapshot() async => _snapshot;

  @override
  Future<NaivesLedgerSnapshot> loadOrSeed({bool includeDemoData = true}) async {
    if (_snapshot != null) return _snapshot!;
    final seed = NaivesSeedData.buildInitialSnapshot(
      clock: clock,
      includeDemoData: includeDemoData,
    );
    _snapshot = seed;
    return seed;
  }

  @override
  Future<void> replaceAll(NaivesLedgerSnapshot snapshot) async {
    _snapshot = snapshot;
  }

  @override
  Future<void> saveSettings(NaivesSettings settings) async {
    _snapshot = _snap.copyWith(settings: settings);
  }

  @override
  Future<void> upsertAccount(Account account) async {
    final list = List<Account>.from(_snap.accounts);
    final idx = list.indexWhere((a) => a.id == account.id);
    if (idx >= 0) {
      list[idx] = account;
    } else {
      list.add(account);
    }
    list.sort((a, b) {
      final c = a.sortOrder.compareTo(b.sortOrder);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    _snapshot = _snap.copyWith(accounts: list);
  }

  @override
  Future<bool> accountHasLinkedRecords(String accountId) async {
    if (_snap.transactions.any(
      (t) =>
          t.accountId == accountId ||
          t.toAccountId == accountId ||
          t.splits.any((s) => s.accountId == accountId),
    )) {
      return true;
    }
    return _snap.cicilanPlans.any((c) => c.ccAccountId == accountId);
  }

  @override
  Future<bool> deleteAccountIfUnlinked(String accountId) async {
    if (await accountHasLinkedRecords(accountId)) return false;
    final list = _snap.accounts.where((a) => a.id != accountId).toList();
    _snapshot = _snap.copyWith(accounts: list);
    return true;
  }

  @override
  Future<void> archiveAccount(String accountId, {bool archived = true}) async {
    final nowTs = clock.nowIsoTimestamp();
    final list = _snap.accounts
        .map(
          (a) => a.id == accountId
              ? a.copyWith(isArchived: archived, updatedAt: nowTs)
              : a,
        )
        .toList();
    _snapshot = _snap.copyWith(accounts: list);
  }

  @override
  Future<void> upsertCategory(CategoryItem category) async {
    final list = List<CategoryItem>.from(_snap.categories);
    final idx = list.indexWhere((c) => c.id == category.id);
    if (idx >= 0) {
      list[idx] = category;
    } else {
      list.add(category);
    }
    list.sort((a, b) {
      final c = a.sortOrder.compareTo(b.sortOrder);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    _snapshot = _snap.copyWith(categories: list);
  }

  @override
  Future<bool> deleteCategoryIfUnused(String categoryId) async {
    if (_snap.transactions.any((t) => t.categoryId == categoryId)) return false;
    final list = _snap.categories.where((c) => c.id != categoryId).toList();
    _snapshot = _snap.copyWith(categories: list);
    return true;
  }

  @override
  Future<void> upsertTransaction(LedgerTransaction tx) async {
    if (tx.splits.isNotEmpty) {
      final sumSplits = tx.splits.fold<int>(0, (s, sp) => s + sp.amountIdr);
      if (sumSplits != tx.amountIdr) {
        throw ArgumentError(
          'Split amounts ($sumSplits) must equal transaction amount (${tx.amountIdr})',
        );
      }
    }
    final list = List<LedgerTransaction>.from(_snap.transactions);
    final idx = list.indexWhere((t) => t.id == tx.id);
    if (idx >= 0) {
      list[idx] = tx;
    } else {
      list.insert(0, tx);
    }
    list.sort((a, b) {
      final c = b.txDate.compareTo(a.txDate);
      return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
    });
    _snapshot = _snap.copyWith(transactions: list);
  }

  @override
  Future<void> deleteTransaction(String txId) async {
    final list = _snap.transactions.where((t) => t.id != txId).toList();
    _snapshot = _snap.copyWith(transactions: list);
  }

  @override
  Future<int> insertTransactionsDeduped(List<LedgerTransaction> batch) async {
    final existingHashes = _snap.transactions
        .map((t) => t.sourceHash)
        .whereType<String>()
        .toSet();
    final existingIds = _snap.transactions.map((t) => t.id).toSet();
    final list = List<LedgerTransaction>.from(_snap.transactions);
    var inserted = 0;
    for (final tx in batch) {
      if (existingIds.contains(tx.id)) continue;
      if (tx.sourceHash != null && existingHashes.contains(tx.sourceHash)) {
        continue;
      }
      list.add(tx);
      existingIds.add(tx.id);
      if (tx.sourceHash != null) existingHashes.add(tx.sourceHash!);
      inserted++;
    }
    list.sort((a, b) {
      final c = b.txDate.compareTo(a.txDate);
      return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
    });
    _snapshot = _snap.copyWith(transactions: list);
    return inserted;
  }

  @override
  Future<void> upsertCicilan(CicilanPlan plan) async {
    final list = List<CicilanPlan>.from(_snap.cicilanPlans);
    final idx = list.indexWhere((c) => c.id == plan.id);
    if (idx >= 0) {
      list[idx] = plan;
    } else {
      list.add(plan);
    }
    _snapshot = _snap.copyWith(cicilanPlans: list);
  }

  @override
  Future<void> deleteCicilan(String planId) async {
    final list = _snap.cicilanPlans.where((c) => c.id != planId).toList();
    _snapshot = _snap.copyWith(cicilanPlans: list);
  }

  @override
  Future<LedgerTransaction?> postCicilanInstallment({
    required String cicilanId,
    String? txDateIso,
  }) async {
    final idx = _snap.cicilanPlans.indexWhere((c) => c.id == cicilanId);
    if (idx < 0) return null;
    final plan = _snap.cicilanPlans[idx];
    if (plan.isPaidOff || plan.paidMonths >= plan.totalMonths) return null;

    final nowTs = clock.nowIsoTimestamp();
    final dateIso = txDateIso ?? clock.todayIso();
    final nextNo = plan.paidMonths + 1;
    final billAmount = plan.amountForInstallment(nextNo);
    final isNowPaidOff = nextNo >= plan.totalMonths;

    final tx = LedgerTransaction(
      id: 'ci_${plan.id}_${nextNo}_${DateTime.now().microsecondsSinceEpoch}',
      txDate: dateIso,
      txType: TxType.installmentBill,
      accountId: plan.ccAccountId,
      amountIdr: billAmount,
      categoryId: plan.categoryId,
      merchant: '${plan.title} ($nextNo/${plan.totalMonths})',
      refNo: 'CICIL_${plan.id}_$nextNo',
      source: TxSource.cicilan,
      linkedCicilanId: plan.id,
      installmentNo: nextNo,
      createdAt: nowTs,
      updatedAt: nowTs,
    );

    final updatedPlans = List<CicilanPlan>.from(_snap.cicilanPlans);
    updatedPlans[idx] = plan.copyWith(
      paidMonths: nextNo,
      isPaidOff: isNowPaidOff,
      updatedAt: nowTs,
    );
    _snapshot = _snap.copyWith(cicilanPlans: updatedPlans);
    await upsertTransaction(tx);
    return tx;
  }

  @override
  Future<LedgerTransaction?> undoCicilanInstallment(String cicilanId) async {
    final idx = _snap.cicilanPlans.indexWhere((c) => c.id == cicilanId);
    if (idx < 0) return null;
    final plan = _snap.cicilanPlans[idx];
    if (plan.paidMonths <= 0) return null;

    final targetNo = plan.paidMonths;
    LedgerTransaction? deletedTx;
    final txs = List<LedgerTransaction>.from(_snap.transactions);
    final txIdx = txs.indexWhere(
      (t) => t.linkedCicilanId == plan.id && t.installmentNo == targetNo,
    );
    if (txIdx >= 0) {
      deletedTx = txs.removeAt(txIdx);
    }

    final updatedPlans = List<CicilanPlan>.from(_snap.cicilanPlans);
    updatedPlans[idx] = plan.copyWith(
      paidMonths: targetNo - 1,
      isPaidOff: false,
      updatedAt: clock.nowIsoTimestamp(),
    );
    _snapshot = _snap.copyWith(cicilanPlans: updatedPlans, transactions: txs);
    return deletedTx;
  }

  @override
  Future<LedgerTransaction?> earlyPayoffCicilan(String cicilanId) async {
    final idx = _snap.cicilanPlans.indexWhere((c) => c.id == cicilanId);
    if (idx < 0) return null;
    final plan = _snap.cicilanPlans[idx];
    final rem = plan.remainingPrincipalIdr;
    if (plan.isPaidOff || rem <= 0) return null;

    final nowTs = clock.nowIsoTimestamp();
    final tx = LedgerTransaction(
      id: 'ci_payoff_${plan.id}_${DateTime.now().microsecondsSinceEpoch}',
      txDate: clock.todayIso(),
      txType: TxType.installmentBill,
      accountId: plan.ccAccountId,
      amountIdr: rem,
      categoryId: plan.categoryId,
      merchant: '${plan.title} (Early Payoff)',
      refNo: 'CICIL_PAYOFF_${plan.id}',
      source: TxSource.cicilan,
      linkedCicilanId: plan.id,
      installmentNo: plan.totalMonths,
      createdAt: nowTs,
      updatedAt: nowTs,
    );

    final updatedPlans = List<CicilanPlan>.from(_snap.cicilanPlans);
    updatedPlans[idx] = plan.copyWith(
      paidMonths: plan.totalMonths,
      isPaidOff: true,
      updatedAt: nowTs,
    );
    _snapshot = _snap.copyWith(cicilanPlans: updatedPlans);
    await upsertTransaction(tx);
    return tx;
  }

  @override
  Future<void> upsertRecurringRule(RecurringRule rule) async {
    final list = List<RecurringRule>.from(_snap.recurringRules);
    final idx = list.indexWhere((r) => r.id == rule.id);
    if (idx >= 0) {
      list[idx] = rule;
    } else {
      list.add(rule);
    }
    _snapshot = _snap.copyWith(recurringRules: list);
  }

  @override
  Future<void> deleteRecurringRule(String ruleId) async {
    final list = _snap.recurringRules.where((r) => r.id != ruleId).toList();
    _snapshot = _snap.copyWith(recurringRules: list);
  }

  @override
  Future<List<LedgerTransaction>> postDueRecurringRules(String periodYm) async {
    final nowTs = clock.nowIsoTimestamp();
    final posted = <LedgerTransaction>[];
    final updatedRules = <RecurringRule>[];

    for (final rule in _snap.recurringRules) {
      if (rule.isActive && rule.lastPostedYm != periodYm) {
        final tx = LedgerTransaction(
          id: 'rec_${rule.id}_${periodYm}_${DateTime.now().microsecondsSinceEpoch}',
          txDate: WibClock.dateInYm(periodYm, rule.dayOfMonth),
          txType: rule.txType,
          accountId: rule.accountId,
          toAccountId: rule.toAccountId,
          amountIdr: rule.amountIdr,
          categoryId: rule.categoryId,
          merchant: rule.title,
          refNo: 'REC_${rule.id}_$periodYm',
          source: TxSource.recurring,
          ownerScope: rule.ownerScope,
          createdAt: nowTs,
          updatedAt: nowTs,
        );
        posted.add(tx);
        updatedRules.add(rule.copyWith(lastPostedYm: periodYm));
      } else {
        updatedRules.add(rule);
      }
    }

    _snapshot = _snap.copyWith(recurringRules: updatedRules);
    for (final tx in posted) {
      await upsertTransaction(tx);
    }
    return posted;
  }

  @override
  Future<void> upsertHolding(PortfolioHolding holding) async {
    final list = List<PortfolioHolding>.from(_snap.holdings);
    final idx = list.indexWhere((h) => h.id == holding.id);
    if (idx >= 0) {
      list[idx] = holding;
    } else {
      list.add(holding);
    }
    _snapshot = _snap.copyWith(holdings: list);
  }

  @override
  Future<void> deleteHolding(String holdingId) async {
    final list = _snap.holdings.where((h) => h.id != holdingId).toList();
    _snapshot = _snap.copyWith(holdings: list);
  }

  @override
  Future<void> insertPortfolioActivity(PortfolioActivity activity) async {
    final list = List<PortfolioActivity>.from(_snap.activities);
    final idx = list.indexWhere((a) => a.id == activity.id);
    if (idx >= 0) {
      list[idx] = activity;
    } else {
      list.insert(0, activity);
    }
    _snapshot = _snap.copyWith(activities: list);
  }

  @override
  Future<void> deletePortfolioActivity(String activityId) async {
    final list = _snap.activities.where((a) => a.id != activityId).toList();
    _snapshot = _snap.copyWith(activities: list);
  }

  @override
  Future<LedgerTransaction?> recordReconciliation({
    required Account account,
    required int bookBalanceIdr,
    required int actualBalanceIdr,
    String note = '',
  }) async {
    final nowTs = clock.nowIsoTimestamp();
    final today = clock.todayIso();
    final drift = actualBalanceIdr - bookBalanceIdr;
    LedgerTransaction? adjTx;

    if (drift != 0) {
      final isPos = drift > 0;
      adjTx = LedgerTransaction(
        id: 'recon_${account.id}_${DateTime.now().microsecondsSinceEpoch}',
        txDate: today,
        txType: TxType.reconciliationAdj,
        accountId: account.id,
        amountIdr: drift.abs(),
        categoryId: 'reconcile',
        merchant: 'Reconciliation Drift (${account.institution})',
        note: '${isPos ? '[+]' : '[-]'} $note'.trim(),
        refNo: isPos ? 'RECON_POS' : 'RECON_NEG',
        source: TxSource.reconciliation,
        isUntraced: true,
        isReconciled: true,
        createdAt: nowTs,
        updatedAt: nowTs,
      );
      await upsertTransaction(adjTx);
    }

    final accs = _snap.accounts
        .map(
          (a) => a.id == account.id
              ? a.copyWith(
                  lastReconciledAt: today,
                  lastReconciledBalanceIdr: actualBalanceIdr,
                  updatedAt: nowTs,
                )
              : a,
        )
        .toList();
    final logs = [
      ReconciliationLog(
        id: 'rlog_${account.id}_${DateTime.now().microsecondsSinceEpoch}',
        accountId: account.id,
        checkedAt: nowTs,
        bookBalanceIdr: bookBalanceIdr,
        actualBalanceIdr: actualBalanceIdr,
        driftIdr: drift,
        adjustmentTxId: adjTx?.id,
        note: note,
      ),
      ..._snap.reconciliationLogs,
    ];
    _snapshot = _snap.copyWith(accounts: accs, reconciliationLogs: logs);
    return adjTx;
  }

  @override
  Future<PendingCapture> ingestNotificationAlert(
    ParsedNotificationAlert alert,
  ) async {
    final nowTs = clock.nowIsoTimestamp();
    final list = List<PendingCapture>.from(_snap.pendingCaptures);
    final idx = list.indexWhere((p) => p.dedupeKey == alert.dedupeKey);
    if (idx >= 0) {
      final merged = CsvDedupeEngine.mergeTwinPendingCapture(
        existing: list[idx],
        incoming: alert,
      );
      list[idx] = merged;
      _snapshot = _snap.copyWith(pendingCaptures: list);
      return merged;
    }

    final created = PendingCapture(
      id: 'pc_${DateTime.now().microsecondsSinceEpoch}',
      capturedAt: nowTs,
      sourcePackage: alert.sourcePackage,
      rawTitle: alert.rawTitle,
      rawBody: alert.rawBody,
      parsedDate: alert.parsedDate,
      parsedAmountIdr: alert.parsedAmountIdr,
      parsedMerchant: alert.parsedMerchant,
      suggestedAccountId: alert.suggestedAccountId,
      suggestedCategoryId: alert.suggestedCategoryId,
      extractedRefNo: alert.extractedRefNo,
      dedupeKey: alert.dedupeKey,
      status: PendingCaptureStatus.pending,
    );
    list.insert(0, created);
    _snapshot = _snap.copyWith(pendingCaptures: list);
    return created;
  }

  @override
  Future<LedgerTransaction?> approvePendingCapture(String captureId) async {
    final idx = _snap.pendingCaptures.indexWhere((p) => p.id == captureId);
    if (idx < 0) return null;
    final pc = _snap.pendingCaptures[idx];
    if (pc.status != PendingCaptureStatus.pending) return null;

    final nowTs = clock.nowIsoTimestamp();
    final accId = pc.suggestedAccountId ?? 'cc_bri';
    final catId = pc.suggestedCategoryId ?? 'meals';
    final hash = CsvDedupeEngine.computeSourceHash(
      isoDate: pc.parsedDate,
      amountIdr: pc.parsedAmountIdr,
      merchant: pc.parsedMerchant,
      accountId: accId,
      refNo: pc.extractedRefNo,
    );

    final tx = LedgerTransaction(
      id: 'notif_${DateTime.now().microsecondsSinceEpoch}',
      txDate: pc.parsedDate,
      txType: TxType.expense,
      accountId: accId,
      amountIdr: pc.parsedAmountIdr,
      categoryId: catId,
      merchant: pc.parsedMerchant,
      note: pc.rawBody,
      refNo: pc.extractedRefNo,
      source: TxSource.notification,
      sourceHash: hash,
      ownerScope:
          catId == 'family' ? OwnerScope.familySupport : OwnerScope.personal,
      createdAt: nowTs,
      updatedAt: nowTs,
    );

    final list = List<PendingCapture>.from(_snap.pendingCaptures);
    list[idx] = pc.copyWith(status: PendingCaptureStatus.approved);
    _snapshot = _snap.copyWith(pendingCaptures: list);
    await insertTransactionsDeduped([tx]);
    return tx;
  }

  @override
  Future<void> dismissPendingCapture(String captureId) async {
    final list = _snap.pendingCaptures
        .map(
          (p) => p.id == captureId
              ? p.copyWith(status: PendingCaptureStatus.dismissed)
              : p,
        )
        .toList();
    _snapshot = _snap.copyWith(pendingCaptures: list);
  }

  @override
  Future<void> restorePendingCapture(String captureId) async {
    final list = _snap.pendingCaptures
        .map(
          (p) => p.id == captureId
              ? p.copyWith(status: PendingCaptureStatus.pending)
              : p,
        )
        .toList();
    _snapshot = _snap.copyWith(pendingCaptures: list);
  }

  @override
  Future<void> saveMonthlyClosing(MonthlyClosing closing) async {
    final list = List<MonthlyClosing>.from(_snap.monthlyClosings);
    final idx = list.indexWhere((m) => m.periodYm == closing.periodYm);
    if (idx >= 0) {
      list[idx] = closing;
    } else {
      list.add(closing);
    }
    list.sort((a, b) => a.periodYm.compareTo(b.periodYm));
    final txs = _snap.transactions
        .map(
          (t) => t.txDate.startsWith(closing.periodYm)
              ? t.copyWith(isLocked: closing.isLocked)
              : t,
        )
        .toList();
    _snapshot = _snap.copyWith(monthlyClosings: list, transactions: txs);
  }

  @override
  Future<void> setMonthlyClosingLock(String periodYm, bool locked) async {
    final list = _snap.monthlyClosings
        .map(
          (m) => m.periodYm == periodYm ? m.copyWith(isLocked: locked) : m,
        )
        .toList();
    final txs = _snap.transactions
        .map(
          (t) => t.txDate.startsWith(periodYm)
              ? t.copyWith(isLocked: locked)
              : t,
        )
        .toList();
    _snapshot = _snap.copyWith(monthlyClosings: list, transactions: txs);
  }
}
