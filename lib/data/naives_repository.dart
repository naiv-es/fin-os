import 'package:sqflite/sqflite.dart';

import '../domain/csv_dedupe_engine.dart';
import '../domain/models.dart';
import '../domain/seed_data.dart';
import '../domain/wib_clock.dart';
import 'naives_database.dart';

/// Transactional SQLite v3 repository implementing complete CRUD across all 12 tables,
/// atomic cicilan post/undo, split-tender persistence, reconciliation checkpoints,
/// pending-capture twin-alert deduplication, and monthly closing period locks.
class NaivesRepository {
  NaivesRepository({
    this.dbPathOverride,
    this.databaseFactoryOverride,
    WibClock? clock,
  }) : clock = clock ?? WibClock();

  final String? dbPathOverride;
  final DatabaseFactory? databaseFactoryOverride;
  final WibClock clock;

  Database? _db;

  Database get db {
    final d = _db;
    if (d == null) {
      throw StateError('NaivesRepository.init() must be called first');
    }
    return d;
  }

  Future<void> init() async {
    if (_db != null) return;
    _db = await NaivesDatabase.open(
      dbPathOverride: dbPathOverride,
      databaseFactoryOverride: databaseFactoryOverride,
      clock: clock,
    );
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  /// Loads the entire v3 snapshot from SQLite. Returns null only if DB has zero accounts & settings.
  Future<NaivesLedgerSnapshot?> loadSnapshot() async {
    final d = db;
    final settingRows = await d.query('app_settings');
    final accountRows =
        await d.query('accounts', orderBy: 'sort_order ASC, name ASC');
    if (settingRows.isEmpty && accountRows.isEmpty) return null;

    final kv = <String, String>{
      for (final r in settingRows) r['key'] as String: r['value'] as String,
    };

    final categories = (await d.query(
      'categories',
      orderBy: 'sort_order ASC, name ASC',
    ))
        .map(CategoryItem.fromMap)
        .toList();

    final cicilans = (await d.query(
      'cicilan_plans',
      orderBy: 'is_paid_off ASC, next_due_date ASC',
    ))
        .map(CicilanPlan.fromMap)
        .toList();

    final splitRows = await d.query('transaction_splits');
    final splitsByTx = <String, List<TransactionSplit>>{};
    for (final s in splitRows) {
      final sp = TransactionSplit.fromMap(s);
      splitsByTx.putIfAbsent(sp.transactionId, () => []).add(sp);
    }

    final txRows = await d.query(
      'transactions',
      orderBy: 'tx_date DESC, created_at DESC',
    );
    final transactions = txRows
        .map((r) => LedgerTransaction.fromMap(
              r,
              splitsOverride: splitsByTx[r['id'] as String] ?? const [],
            ))
        .toList();

    final recurring = (await d.query(
      'recurring_rules',
      orderBy: 'day_of_month ASC',
    ))
        .map(RecurringRule.fromMap)
        .toList();

    final holdings = (await d.query(
      'portfolio_holdings',
      orderBy: 'asset_class ASC, symbol ASC',
    ))
        .map(PortfolioHolding.fromMap)
        .toList();

    final activities = (await d.query(
      'portfolio_activities',
      orderBy: 'activity_date DESC, created_at DESC',
    ))
        .map(PortfolioActivity.fromMap)
        .toList();

    final pending = (await d.query(
      'pending_captures',
      orderBy: 'captured_at DESC',
    ))
        .map(PendingCapture.fromMap)
        .toList();

    final reconciliations = (await d.query(
      'reconciliation_logs',
      orderBy: 'checked_at DESC',
    ))
        .map(ReconciliationLog.fromMap)
        .toList();

    final closings = (await d.query(
      'monthly_closings',
      orderBy: 'period_ym ASC',
    ))
        .map(MonthlyClosing.fromMap)
        .toList();

    return NaivesLedgerSnapshot(
      settings: NaivesSettings.fromKeyValues(kv),
      accounts: accountRows.map(Account.fromMap).toList(),
      categories: categories,
      cicilanPlans: cicilans,
      transactions: transactions,
      recurringRules: recurring,
      holdings: holdings,
      activities: activities,
      pendingCaptures: pending,
      reconciliationLogs: reconciliations,
      monthlyClosings: closings,
    );
  }

  /// Seeds personalized Indonesian defaults if DB is brand new.
  Future<NaivesLedgerSnapshot> loadOrSeed({bool includeDemoData = true}) async {
    final existing = await loadSnapshot();
    if (existing != null) return existing;
    final seed = NaivesSeedData.buildInitialSnapshot(
      clock: clock,
      includeDemoData: includeDemoData,
    );
    await replaceAll(seed);
    return seed;
  }

  /// Atomically replaces all v3 tables (used for initial seed, encrypted backup restore, or demo reset).
  Future<void> replaceAll(NaivesLedgerSnapshot snapshot) async {
    final nowTs = clock.nowIsoTimestamp();
    await db.transaction((txn) async {
      // Delete children before parents to honor FK RESTRICT/CASCADE.
      await txn.delete('reconciliation_logs');
      await txn.delete('pending_captures');
      await txn.delete('transaction_splits');
      await txn.delete('transactions');
      await txn.delete('recurring_rules');
      await txn.delete('cicilan_plans');
      await txn.delete('portfolio_activities');
      await txn.delete('portfolio_holdings');
      await txn.delete('monthly_closings');
      // Clear self-FK before deleting accounts.
      await txn.update('accounts', {'default_funding_account_id': null});
      await txn.delete('accounts');
      await txn.delete('categories');
      await txn.delete('app_settings');

      for (final kv in snapshot.settings.toKeyValues().entries) {
        await txn.insert('app_settings', {
          'key': kv.key,
          'value': kv.value,
          'updated_at': nowTs,
        });
      }

      for (final c in snapshot.categories) {
        await txn.insert('categories', c.toMap());
      }

      // Insert accounts first without self-FK default_funding_account_id, then link.
      for (final a in snapshot.accounts) {
        final map = Map<String, dynamic>.from(a.toMap())
          ..['default_funding_account_id'] = null;
        await txn.insert('accounts', map);
      }
      for (final a in snapshot.accounts) {
        if (a.defaultFundingAccountId != null) {
          await txn.update(
            'accounts',
            {'default_funding_account_id': a.defaultFundingAccountId},
            where: 'id = ?',
            whereArgs: [a.id],
          );
        }
      }

      for (final ci in snapshot.cicilanPlans) {
        await txn.insert('cicilan_plans', ci.toMap());
      }

      for (final tx in snapshot.transactions) {
        await txn.insert('transactions', tx.toDbMap());
        for (final sp in tx.splits) {
          await txn.insert('transaction_splits', sp.toMap());
        }
      }

      for (final r in snapshot.recurringRules) {
        await txn.insert('recurring_rules', r.toMap());
      }

      for (final h in snapshot.holdings) {
        await txn.insert('portfolio_holdings', h.toMap());
      }

      for (final act in snapshot.activities) {
        await txn.insert('portfolio_activities', act.toMap());
      }

      for (final pc in snapshot.pendingCaptures) {
        await txn.insert('pending_captures', pc.toMap());
      }

      for (final rl in snapshot.reconciliationLogs) {
        await txn.insert('reconciliation_logs', rl.toMap());
      }

      for (final mc in snapshot.monthlyClosings) {
        await txn.insert('monthly_closings', mc.toMap());
      }
    });
  }

  /// Safe UPDATE-else-INSERT helper that NEVER triggers `ON DELETE CASCADE`
  /// on child tables (unlike `ConflictAlgorithm.replace`).
  Future<void> _upsert(
    DatabaseExecutor exec,
    String table,
    String keyCol,
    Object keyVal,
    Map<String, dynamic> values,
  ) async {
    final updated = await exec.update(
      table,
      values,
      where: '$keyCol = ?',
      whereArgs: [keyVal],
    );
    if (updated == 0) {
      await exec.insert(table, values);
    }
  }

  // --- SETTINGS ---
  Future<void> saveSettings(NaivesSettings settings) async {
    final nowTs = clock.nowIsoTimestamp();
    await db.transaction((txn) async {
      for (final kv in settings.toKeyValues().entries) {
        await _upsert(txn, 'app_settings', 'key', kv.key, {
          'key': kv.key,
          'value': kv.value,
          'updated_at': nowTs,
        });
      }
    });
  }

  // --- ACCOUNTS CRUD ---
  Future<void> upsertAccount(Account account) async {
    await _upsert(db, 'accounts', 'id', account.id, account.toMap());
  }

  /// Returns `true` if account has linked transactions, splits, or cicilan plans.
  Future<bool> accountHasLinkedRecords(String accountId) async {
    final txCount = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM transactions WHERE account_id = ? OR to_account_id = ?',
          [accountId, accountId],
        )) ??
        0;
    if (txCount > 0) return true;
    final spCount = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM transaction_splits WHERE account_id = ?',
          [accountId],
        )) ??
        0;
    if (spCount > 0) return true;
    final ciCount = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM cicilan_plans WHERE cc_account_id = ?',
          [accountId],
        )) ??
        0;
    return ciCount > 0;
  }

  /// Blocks hard-delete if linked records exist; caller should offer Archive instead.
  Future<bool> deleteAccountIfUnlinked(String accountId) async {
    if (await accountHasLinkedRecords(accountId)) return false;
    await db.delete('accounts', where: 'id = ?', whereArgs: [accountId]);
    return true;
  }

  Future<void> archiveAccount(String accountId, {bool archived = true}) async {
    await db.update(
      'accounts',
      {
        'is_archived': archived ? 1 : 0,
        'updated_at': clock.nowIsoTimestamp(),
      },
      where: 'id = ?',
      whereArgs: [accountId],
    );
  }

  // --- CATEGORIES CRUD ---
  Future<void> upsertCategory(CategoryItem category) async {
    await _upsert(db, 'categories', 'id', category.id, category.toMap());
  }

  Future<bool> deleteCategoryIfUnused(String categoryId) async {
    final count = Sqflite.firstIntValue(await db.rawQuery(
          'SELECT COUNT(*) FROM transactions WHERE category_id = ?',
          [categoryId],
        )) ??
        0;
    if (count > 0) return false;
    await db.delete('categories', where: 'id = ?', whereArgs: [categoryId]);
    return true;
  }

  // --- TRANSACTIONS + SPLITS CRUD ---
  Future<void> upsertTransaction(LedgerTransaction tx) async {
    if (tx.splits.isNotEmpty) {
      final sumSplits = tx.splits.fold<int>(0, (s, sp) => s + sp.amountIdr);
      if (sumSplits != tx.amountIdr) {
        throw ArgumentError(
          'Split amounts ($sumSplits) must equal transaction amount (${tx.amountIdr})',
        );
      }
    }
    await db.transaction((txn) async {
      await _upsert(txn, 'transactions', 'id', tx.id, tx.toDbMap());
      await txn.delete(
        'transaction_splits',
        where: 'transaction_id = ?',
        whereArgs: [tx.id],
      );
      for (final sp in tx.splits) {
        await txn.insert('transaction_splits', sp.toMap());
      }
    });
  }

  Future<void> deleteTransaction(String txId) async {
    await db.delete('transactions', where: 'id = ?', whereArgs: [txId]);
  }

  /// Imports a CSV batch respecting DB-level `UNIQUE(source_hash)`.
  /// Returns number of newly inserted rows.
  Future<int> insertTransactionsDeduped(List<LedgerTransaction> batch) async {
    var inserted = 0;
    await db.transaction((txn) async {
      for (final tx in batch) {
        final rowId = await txn.insert(
          'transactions',
          tx.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (rowId > 0) {
          inserted++;
          for (final sp in tx.splits) {
            await txn.insert('transaction_splits', sp.toMap());
          }
        }
      }
    });
    return inserted;
  }

  // --- ATOMIC CICILAN CRUD + POST / UNDO ---
  Future<void> upsertCicilan(CicilanPlan plan) async {
    await _upsert(db, 'cicilan_plans', 'id', plan.id, plan.toMap());
  }

  Future<void> deleteCicilan(String planId) async {
    await db.delete('cicilan_plans', where: 'id = ?', whereArgs: [planId]);
  }

  /// Atomically posts the next monthly installment bill in ONE SQLite transaction:
  /// inserts an `installment_bill` row stamped with `linked_cicilan_id` + `installment_no`
  /// and increments `paid_months` (marking `is_paid_off = 1` on final installment).
  Future<LedgerTransaction?> postCicilanInstallment({
    required String cicilanId,
    String? txDateIso,
  }) async {
    final nowTs = clock.nowIsoTimestamp();
    final dateIso = txDateIso ?? clock.todayIso();
    LedgerTransaction? createdTx;

    await db.transaction((txn) async {
      final rows = await txn.query(
        'cicilan_plans',
        where: 'id = ?',
        whereArgs: [cicilanId],
      );
      if (rows.isEmpty) return;
      final plan = CicilanPlan.fromMap(rows.first);
      if (plan.isPaidOff || plan.paidMonths >= plan.totalMonths) return;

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

      await txn.insert('transactions', tx.toDbMap());
      await txn.update(
        'cicilan_plans',
        {
          'paid_months': nextNo,
          'is_paid_off': isNowPaidOff ? 1 : 0,
          'updated_at': nowTs,
        },
        where: 'id = ?',
        whereArgs: [plan.id],
      );
      createdTx = tx;
    });

    return createdTx;
  }

  /// Atomically reverts the most recent cicilan installment in ONE SQLite transaction:
  /// deletes the linked `installment_bill` transaction AND decrements `paid_months`—zero orphaned debt!
  Future<LedgerTransaction?> undoCicilanInstallment(String cicilanId) async {
    final nowTs = clock.nowIsoTimestamp();
    LedgerTransaction? deletedTx;

    await db.transaction((txn) async {
      final rows = await txn.query(
        'cicilan_plans',
        where: 'id = ?',
        whereArgs: [cicilanId],
      );
      if (rows.isEmpty) return;
      final plan = CicilanPlan.fromMap(rows.first);
      if (plan.paidMonths <= 0) return;

      final targetNo = plan.paidMonths;
      final linkedRows = await txn.query(
        'transactions',
        where: 'linked_cicilan_id = ? AND installment_no = ?',
        whereArgs: [plan.id, targetNo],
        limit: 1,
      );
      if (linkedRows.isNotEmpty) {
        deletedTx = LedgerTransaction.fromMap(linkedRows.first);
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [deletedTx!.id],
        );
      }

      await txn.update(
        'cicilan_plans',
        {
          'paid_months': targetNo - 1,
          'is_paid_off': 0,
          'updated_at': nowTs,
        },
        where: 'id = ?',
        whereArgs: [plan.id],
      );
    });

    return deletedTx;
  }

  /// Early payoff: posts remaining principal as one `installment_bill` and marks paid off.
  Future<LedgerTransaction?> earlyPayoffCicilan(String cicilanId) async {
    final nowTs = clock.nowIsoTimestamp();
    final dateIso = clock.todayIso();
    LedgerTransaction? payoffTx;

    await db.transaction((txn) async {
      final rows = await txn.query(
        'cicilan_plans',
        where: 'id = ?',
        whereArgs: [cicilanId],
      );
      if (rows.isEmpty) return;
      final plan = CicilanPlan.fromMap(rows.first);
      final rem = plan.remainingPrincipalIdr;
      if (plan.isPaidOff || rem <= 0) return;

      final tx = LedgerTransaction(
        id: 'ci_payoff_${plan.id}_${DateTime.now().microsecondsSinceEpoch}',
        txDate: dateIso,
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
      await txn.insert('transactions', tx.toDbMap());
      await txn.update(
        'cicilan_plans',
        {
          'paid_months': plan.totalMonths,
          'is_paid_off': 1,
          'updated_at': nowTs,
        },
        where: 'id = ?',
        whereArgs: [plan.id],
      );
      payoffTx = tx;
    });

    return payoffTx;
  }

  // --- RECURRING RULES CRUD ---
  Future<void> upsertRecurringRule(RecurringRule rule) async {
    await _upsert(db, 'recurring_rules', 'id', rule.id, rule.toMap());
  }

  Future<void> deleteRecurringRule(String ruleId) async {
    await db.delete('recurring_rules', where: 'id = ?', whereArgs: [ruleId]);
  }

  /// Batch-posts all active due recurring rules for [periodYm] in one SQLite transaction.
  Future<List<LedgerTransaction>> postDueRecurringRules(String periodYm) async {
    final nowTs = clock.nowIsoTimestamp();
    final posted = <LedgerTransaction>[];

    await db.transaction((txn) async {
      final rows = await txn.query(
        'recurring_rules',
        where: 'is_active = 1 AND (last_posted_ym IS NULL OR last_posted_ym != ?)',
        whereArgs: [periodYm],
      );
      for (final r in rows) {
        final rule = RecurringRule.fromMap(r);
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
        await txn.insert('transactions', tx.toDbMap());
        await txn.update(
          'recurring_rules',
          {'last_posted_ym': periodYm},
          where: 'id = ?',
          whereArgs: [rule.id],
        );
        posted.add(tx);
      }
    });

    return posted;
  }

  // --- PORTFOLIO HOLDINGS & ACTIVITIES CRUD ---
  Future<void> upsertHolding(PortfolioHolding holding) async {
    await _upsert(
      db,
      'portfolio_holdings',
      'id',
      holding.id,
      holding.toMap(),
    );
  }

  Future<void> deleteHolding(String holdingId) async {
    await db.delete(
      'portfolio_holdings',
      where: 'id = ?',
      whereArgs: [holdingId],
    );
  }

  Future<void> insertPortfolioActivity(PortfolioActivity activity) async {
    await _upsert(
      db,
      'portfolio_activities',
      'id',
      activity.id,
      activity.toMap(),
    );
  }

  Future<void> deletePortfolioActivity(String activityId) async {
    await db.delete(
      'portfolio_activities',
      where: 'id = ?',
      whereArgs: [activityId],
    );
  }

  // --- RECONCILIATION CHECKPOINT & AUDITED DRIFT PLUG ---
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

    await db.transaction((txn) async {
      if (drift != 0) {
        final isPos = drift > 0;
        final tx = LedgerTransaction(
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
        await txn.insert('transactions', tx.toDbMap());
        adjTx = tx;
      }

      await txn.update(
        'accounts',
        {
          'last_reconciled_at': today,
          'last_reconciled_balance_idr': actualBalanceIdr,
          'updated_at': nowTs,
        },
        where: 'id = ?',
        whereArgs: [account.id],
      );

      await txn.insert(
        'reconciliation_logs',
        ReconciliationLog(
          id: 'rlog_${account.id}_${DateTime.now().microsecondsSinceEpoch}',
          accountId: account.id,
          checkedAt: nowTs,
          bookBalanceIdr: bookBalanceIdr,
          actualBalanceIdr: actualBalanceIdr,
          driftIdr: drift,
          adjustmentTxId: adjTx?.id,
          note: note,
        ).toMap(),
      );
    });

    return adjTx;
  }

  // --- PENDING CAPTURES (WITH BRImo / KK-BRI TWIN-ALERT MERGER) ---
  Future<PendingCapture> ingestNotificationAlert(
    ParsedNotificationAlert alert,
  ) async {
    final nowTs = clock.nowIsoTimestamp();
    late PendingCapture saved;

    await db.transaction((txn) async {
      final existingRows = await txn.query(
        'pending_captures',
        where: 'dedupe_key = ?',
        whereArgs: [alert.dedupeKey],
        limit: 1,
      );
      if (existingRows.isNotEmpty) {
        final existing = PendingCapture.fromMap(existingRows.first);
        final merged = CsvDedupeEngine.mergeTwinPendingCapture(
          existing: existing,
          incoming: alert,
        );
        await txn.update(
          'pending_captures',
          merged.toMap(),
          where: 'id = ?',
          whereArgs: [merged.id],
        );
        saved = merged;
      } else {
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
        await txn.insert('pending_captures', created.toMap());
        saved = created;
      }
    });

    return saved;
  }

  Future<LedgerTransaction?> approvePendingCapture(String captureId) async {
    final nowTs = clock.nowIsoTimestamp();
    LedgerTransaction? createdTx;

    await db.transaction((txn) async {
      final rows = await txn.query(
        'pending_captures',
        where: 'id = ?',
        whereArgs: [captureId],
      );
      if (rows.isEmpty) return;
      final pc = PendingCapture.fromMap(rows.first);
      if (pc.status != PendingCaptureStatus.pending) return;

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

      await txn.insert(
        'transactions',
        tx.toDbMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      await txn.update(
        'pending_captures',
        {'status': PendingCaptureStatus.approved.dbValue},
        where: 'id = ?',
        whereArgs: [pc.id],
      );
      createdTx = tx;
    });

    return createdTx;
  }

  Future<void> dismissPendingCapture(String captureId) async {
    await db.update(
      'pending_captures',
      {'status': PendingCaptureStatus.dismissed.dbValue},
      where: 'id = ?',
      whereArgs: [captureId],
    );
  }

  Future<void> restorePendingCapture(String captureId) async {
    await db.update(
      'pending_captures',
      {'status': PendingCaptureStatus.pending.dbValue},
      where: 'id = ?',
      whereArgs: [captureId],
    );
  }

  // --- MONTHLY CLOSINGS & SOFT PERIOD LOCK ---
  Future<void> saveMonthlyClosing(MonthlyClosing closing) async {
    await db.transaction((txn) async {
      await _upsert(
        txn,
        'monthly_closings',
        'period_ym',
        closing.periodYm,
        closing.toMap(),
      );
      await txn.update(
        'transactions',
        {'is_locked': closing.isLocked ? 1 : 0},
        where: 'tx_date LIKE ?',
        whereArgs: ['${closing.periodYm}%'],
      );
    });
  }

  Future<void> setMonthlyClosingLock(String periodYm, bool locked) async {
    await db.transaction((txn) async {
      await txn.update(
        'monthly_closings',
        {'is_locked': locked ? 1 : 0},
        where: 'period_ym = ?',
        whereArgs: [periodYm],
      );
      await txn.update(
        'transactions',
        {'is_locked': locked ? 1 : 0},
        where: 'tx_date LIKE ?',
        whereArgs: ['$periodYm%'],
      );
    });
  }
}
