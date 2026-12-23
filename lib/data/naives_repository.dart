import 'dart:convert';

import 'package:drift/drift.dart';

import '../domain/csv_dedupe_engine.dart';
import '../domain/models.dart';
import '../domain/seed_data.dart';
import '../domain/sync_rules.dart';
import '../domain/uuid_v7.dart';
import '../domain/wib_clock.dart';
import 'db/db_connection.dart';
import 'db/naives_drift_database.dart';

/// Cross-platform Drift SQLite v4 repository (Android/iOS Native + Web Wasm/OPFS/IndexedDB).
///
/// Zero `sqflite` dependencies: works identically offline-only (unsigned) and
/// synced with Supabase Household v4 via atomic `pending_ops` FIFO outbox writes
/// and `deleted_at_ms` soft-delete tombstones.
class NaivesRepository {
  NaivesRepository({
    this.dbPathOverride,
    this._executorOverride,
    WibClock? clock,
    this._householdId,
    this._ownerUserId,
  }) : clock = clock ?? WibClock();

  factory NaivesRepository.inMemory({
    WibClock? clock,
    String? householdId,
    String? ownerUserId,
  }) {
    return NaivesRepository(
      executorOverride: openNaivesInMemoryConnection(),
      clock: clock,
      householdId: householdId,
      ownerUserId: ownerUserId,
    );
  }

  final String? dbPathOverride;
  final QueryExecutor? _executorOverride;
  final WibClock clock;

  String? _householdId;
  String? _ownerUserId;
  int _lastUtcMs = 0;
  final Map<String, Set<String>> _tableColumnsCache = {};

  NaivesDriftDatabase? _db;

  NaivesDriftDatabase get driftDb {
    final d = _db;
    if (d == null) {
      throw StateError('NaivesRepository.init() must be called first');
    }
    return d;
  }

  String? get householdId => _householdId;
  String? get ownerUserId => _ownerUserId;

  void setSyncIdentity({String? householdId, String? ownerUserId}) {
    _householdId = householdId;
    _ownerUserId = ownerUserId;
  }

  int _nowUtcMs() {
    final candidate = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (candidate <= _lastUtcMs) {
      _lastUtcMs += 1;
    } else {
      _lastUtcMs = candidate;
    }
    return _lastUtcMs;
  }

  Future<void> init() async {
    if (_db != null) return;
    final executor = _executorOverride ??
        openNaivesConnection(
          dbPathOverride: dbPathOverride,
          targetSchemaVersion: NaivesDriftDatabase.currentSchemaVersion,
        );
    final database = NaivesDriftDatabase(executor, clock: clock);
    // Force connection open + migrations immediately so errors surface early.
    await database.queryMaps('SELECT 1 AS ok');
    _db = database;
  }

  Future<void> close() async {
    _tableColumnsCache.clear();
    await _db?.close();
    _db = null;
  }

  /// Exposed for diagnostics and migration verification tests (replaces legacy `v3Repo.db.rawQuery`).
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?> args = const [],
  ]) =>
      driftDb.queryMaps(sql, args);

  // --- OUTBOX & REMOTE SYNC HELPERS ---
  Future<Set<String>> _columnsForTable(String table) async {
    final cached = _tableColumnsCache[table];
    if (cached != null) return cached;
    final info = await driftDb.queryMaps('PRAGMA table_info($table)');
    final cols = info.map((r) => r['name'] as String).toSet();
    _tableColumnsCache[table] = cols;
    return cols;
  }

  Future<void> _enqueuePendingOp({
    required String entityTable,
    required String entityId,
    required PendingOpType opType,
    required Map<String, Object?> payload,
    required int updatedAtMs,
    String? householdId,
    String? ownerUserId,
  }) async {
    final createdMs = _nowUtcMs();
    final op = PendingOp(
      opId: UuidV7.generate(timestampMs: createdMs),
      entityTable: entityTable,
      entityId: entityId,
      opType: opType,
      payloadJson: jsonEncode(payload),
      householdId: householdId ?? _householdId,
      ownerUserId: ownerUserId ?? _ownerUserId,
      updatedAtMs: updatedAtMs,
      createdAtMs: createdMs,
    );
    await driftDb.insertIgnoreRow('pending_ops', op.toMap());
  }

  Future<List<PendingOp>> loadPendingOps({
    PendingOpStatus? status,
    int limit = 200,
  }) async {
    final rows = status == null
        ? await driftDb.queryMaps(
            'SELECT * FROM pending_ops ORDER BY created_at_ms ASC, op_id ASC LIMIT ?',
            [limit],
          )
        : await driftDb.queryMaps(
            'SELECT * FROM pending_ops WHERE status = ? ORDER BY created_at_ms ASC, op_id ASC LIMIT ?',
            [status.dbValue, limit],
          );
    return rows.map(PendingOp.fromMap).toList();
  }

  /// Loads `pending`, `failed`, and interrupted `in_flight` ops for SyncEngine flush.
  /// Safe because SyncEngine guards flushes with `_syncInProgress`.
  Future<List<PendingOp>> loadFlushablePendingOps({int limit = 500}) async {
    final rows = await driftDb.queryMaps(
      "SELECT * FROM pending_ops WHERE status IN ('pending', 'failed', 'in_flight') ORDER BY created_at_ms ASC, op_id ASC LIMIT ?",
      [limit],
    );
    return rows.map(PendingOp.fromMap).toList();
  }

  Future<int> countPendingOps({
    PendingOpStatus status = PendingOpStatus.pending,
  }) {
    return driftDb.queryCount(
      'SELECT COUNT(*) FROM pending_ops WHERE status = ?',
      [status.dbValue],
    );
  }

  Future<int> countUnflushedOps() {
    return driftDb.queryCount(
      "SELECT COUNT(*) FROM pending_ops WHERE status IN ('pending', 'failed', 'in_flight')",
    );
  }

  Future<void> markPendingOpStatus(
    String opId,
    PendingOpStatus status, {
    String? lastError,
    bool incrementRetry = false,
  }) async {
    if (incrementRetry) {
      await driftDb.executeUpdate(
        'UPDATE pending_ops SET status = ?, last_error = ?, retry_count = retry_count + 1 WHERE op_id = ?',
        [status.dbValue, lastError, opId],
      );
    } else {
      await driftDb.executeUpdate(
        'UPDATE pending_ops SET status = ?, last_error = ? WHERE op_id = ?',
        [status.dbValue, lastError, opId],
      );
    }
  }

  Future<void> deleteSyncedOps() async {
    await driftDb.executeUpdate(
      'DELETE FROM pending_ops WHERE status = ?',
      [PendingOpStatus.synced.dbValue],
    );
  }

  /// Fetches raw row (including tombstoned rows) for LWW conflict checks & full-row push hydration.
  Future<Map<String, Object?>?> getRawEntityRow(
    String table,
    String entityId,
  ) async {
    if (!SyncableTables.isKnown(table)) return null;
    final keyCol = SyncableTables.primaryKeyColumn(table);
    final rows = await driftDb.queryMaps(
      'SELECT * FROM $table WHERE $keyCol = ? LIMIT 1',
      [entityId],
    );
    if (rows.isEmpty) return null;
    return Map<String, Object?>.from(rows.first);
  }

  /// Applies an incoming remote row (or tombstone) into local Drift SQLite using
  /// client-side RLS defense-in-depth + deterministic LWW, WITHOUT enqueueing an echo op.
  ///
  /// Returns `true` when the incoming row was applied; `false` when rejected by RLS or LWW.
  Future<bool> applyRemoteRowWithLww({
    required String table,
    required Map<String, Object?> row,
    required String viewerHouseholdId,
    required String viewerUserId,
  }) async {
    if (!SyncableTables.isKnown(table)) return false;

    final rowHouseholdId = row['household_id'] as String?;
    final rowOwnerUserId = row['owner_user_id'] as String?;
    final visibility = RecordVisibility.fromDb(row['visibility'] as String?);
    if (!SyncConflictResolver.isRowVisibleToUser(
      rowHouseholdId: rowHouseholdId,
      rowOwnerUserId: rowOwnerUserId,
      visibility: visibility,
      viewerHouseholdId: viewerHouseholdId,
      viewerUserId: viewerUserId,
    )) {
      return false;
    }

    final keyCol = SyncableTables.primaryKeyColumn(table);
    final keyVal = row[keyCol];
    if (keyVal == null || keyVal.toString().isEmpty) return false;

    final validCols = await _columnsForTable(table);
    final sanitized = <String, Object?>{
      for (final e in row.entries)
        if (validCols.contains(e.key)) e.key: e.value,
    };
    final incomingUpdatedMs = (sanitized['updated_at_ms'] as num?)?.toInt() ?? 0;
    final incomingDeletedMs = (sanitized['deleted_at_ms'] as num?)?.toInt();

    if (table == 'transactions' && incomingDeletedMs != null) {
      sanitized['source_hash'] = null;
    }

    var applied = false;
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow(table, keyVal.toString());
      if (existing != null) {
        final localUpdatedMs = (existing['updated_at_ms'] as num?)?.toInt() ?? 0;
        final localDeletedMs = (existing['deleted_at_ms'] as num?)?.toInt();
        final decision = SyncConflictResolver.resolveLww(
          localUpdatedAtMs: localUpdatedMs,
          incomingUpdatedAtMs: incomingUpdatedMs,
          localOwnerUserId: existing['owner_user_id'] as String?,
          incomingOwnerUserId: rowOwnerUserId,
          localIsDeleted: localDeletedMs != null,
          incomingIsDeleted: incomingDeletedMs != null,
        );
        if (decision == LwwDecision.keepLocal) {
          applied = false;
          return;
        }
      }

      await driftDb.upsertRow(table, keyCol, keyVal, sanitized);
      if (table == 'transactions' && incomingDeletedMs != null) {
        await driftDb.executeUpdate(
          'UPDATE transaction_splits SET deleted_at_ms = ?, updated_at_ms = ? WHERE transaction_id = ? AND deleted_at_ms IS NULL',
          [incomingDeletedMs, incomingUpdatedMs, keyVal],
        );
      }
      applied = true;
    });

    return applied;
  }

  /// Stamps local records created while offline (`household_id IS NULL`) with the
  /// newly joined/created household identity and enqueues them in FK-safe order.
  /// Any primary keys already present on the remote household ([skipIdsByTable])
  /// are skipped so a second device's default seed rows never overwrite live data.
  Future<int> adoptUnassignedRecords({
    required String householdId,
    required String ownerUserId,
    Map<String, Set<String>> skipIdsByTable = const {},
  }) async {
    var adopted = 0;
    await driftDb.transaction(() async {
      for (final table in SyncableTables.ordered) {
        final keyCol = SyncableTables.primaryKeyColumn(table);
        final skipIds = skipIdsByTable[table] ?? const <String>{};
        var rows = await driftDb.queryMaps(
          'SELECT * FROM $table WHERE household_id IS NULL',
        );
        if (table == 'accounts') {
          rows = SyncableTables.sortAccountsForFkOrder(
            rows,
            (r) => r['default_funding_account_id'] as String?,
          );
        }
        for (final r in rows) {
          final keyVal = r[keyCol];
          if (keyVal == null) continue;
          if (skipIds.contains(keyVal.toString())) continue;
          final nowMs = _nowUtcMs();
          await driftDb.executeUpdate(
            'UPDATE $table SET household_id = ?, owner_user_id = COALESCE(owner_user_id, ?), updated_at_ms = CASE WHEN updated_at_ms > 0 THEN updated_at_ms ELSE ? END WHERE $keyCol = ?',
            [householdId, ownerUserId, nowMs, keyVal],
          );
          final updatedRow = Map<String, Object?>.from(r)
            ..['household_id'] = householdId
            ..['owner_user_id'] = (r['owner_user_id'] as String?) ?? ownerUserId
            ..['updated_at_ms'] =
                ((r['updated_at_ms'] as num?)?.toInt() ?? 0) > 0
                    ? (r['updated_at_ms'] as num).toInt()
                    : nowMs;
          final isDeleted = updatedRow['deleted_at_ms'] != null;
          await _enqueuePendingOp(
            entityTable: table,
            entityId: keyVal.toString(),
            opType: isDeleted ? PendingOpType.delete : PendingOpType.upsert,
            payload: updatedRow,
            updatedAtMs: (updatedRow['updated_at_ms'] as num).toInt(),
            householdId: householdId,
            ownerUserId: updatedRow['owner_user_id'] as String?,
          );
          adopted++;
        }
      }
    });
    return adopted;
  }

  // --- SNAPSHOT LOAD / SEED / REPLACE ---
  Future<NaivesLedgerSnapshot?> loadSnapshot() async {
    final d = driftDb;
    final settingRows = await d.queryMaps('SELECT * FROM app_settings');
    final accountRows = await d.queryMaps(
      'SELECT * FROM accounts WHERE deleted_at_ms IS NULL ORDER BY sort_order ASC, name ASC',
    );
    if (settingRows.isEmpty && accountRows.isEmpty) return null;

    final kv = <String, String>{
      for (final r in settingRows) r['key'] as String: r['value'] as String,
    };
    final settings = NaivesSettings.fromKeyValues(kv);
    _householdId ??= settings.householdId;
    _ownerUserId ??= settings.ownerUserId;

    final categories = (await d.queryMaps(
      'SELECT * FROM categories WHERE deleted_at_ms IS NULL ORDER BY sort_order ASC, name ASC',
    ))
        .map(CategoryItem.fromMap)
        .toList();

    final cicilans = (await d.queryMaps(
      'SELECT * FROM cicilan_plans WHERE deleted_at_ms IS NULL ORDER BY is_paid_off ASC, next_due_date ASC',
    ))
        .map(CicilanPlan.fromMap)
        .toList();

    final splitRows = await d.queryMaps(
      'SELECT * FROM transaction_splits WHERE deleted_at_ms IS NULL',
    );
    final splitsByTx = <String, List<TransactionSplit>>{};
    for (final s in splitRows) {
      final sp = TransactionSplit.fromMap(s);
      splitsByTx.putIfAbsent(sp.transactionId, () => []).add(sp);
    }

    final txRows = await d.queryMaps(
      'SELECT * FROM transactions WHERE deleted_at_ms IS NULL ORDER BY tx_date DESC, created_at DESC',
    );
    final transactions = txRows
        .map(
          (r) => LedgerTransaction.fromMap(
            r,
            splitsOverride: splitsByTx[r['id'] as String] ?? const [],
          ),
        )
        .toList();

    final recurring = (await d.queryMaps(
      'SELECT * FROM recurring_rules WHERE deleted_at_ms IS NULL ORDER BY day_of_month ASC',
    ))
        .map(RecurringRule.fromMap)
        .toList();

    final holdings = (await d.queryMaps(
      'SELECT * FROM portfolio_holdings WHERE deleted_at_ms IS NULL ORDER BY asset_class ASC, symbol ASC',
    ))
        .map(PortfolioHolding.fromMap)
        .toList();

    final activities = (await d.queryMaps(
      'SELECT * FROM portfolio_activities WHERE deleted_at_ms IS NULL ORDER BY activity_date DESC, created_at DESC',
    ))
        .map(PortfolioActivity.fromMap)
        .toList();

    final pending = (await d.queryMaps(
      'SELECT * FROM pending_captures ORDER BY captured_at DESC',
    ))
        .map(PendingCapture.fromMap)
        .toList();

    final reconciliations = (await d.queryMaps(
      'SELECT * FROM reconciliation_logs WHERE deleted_at_ms IS NULL ORDER BY checked_at DESC',
    ))
        .map(ReconciliationLog.fromMap)
        .toList();

    final closings = (await d.queryMaps(
      'SELECT * FROM monthly_closings WHERE deleted_at_ms IS NULL ORDER BY period_ym ASC',
    ))
        .map(MonthlyClosing.fromMap)
        .toList();

    return NaivesLedgerSnapshot(
      settings: settings,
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
  /// Does NOT pollute `pending_ops` with demo fixtures.
  Future<NaivesLedgerSnapshot> loadOrSeed({bool includeDemoData = true}) async {
    final existing = await loadSnapshot();
    if (existing != null) return existing;
    final seed = NaivesSeedData.buildInitialSnapshot(
      clock: clock,
      includeDemoData: includeDemoData,
    );
    await replaceAll(seed, recordOutbox: false);
    return (await loadSnapshot()) ?? seed;
  }

  /// Atomically replaces all tables (used for initial seed, encrypted backup restore, or demo reset).
  Future<void> replaceAll(
    NaivesLedgerSnapshot snapshot, {
    bool recordOutbox = false,
  }) async {
    final nowTs = clock.nowIsoTimestamp();
    final nowMs = _nowUtcMs();
    final d = driftDb;

    await d.transaction(() async {
      await d.executeUpdate('DELETE FROM pending_ops');
      await d.executeUpdate('DELETE FROM reconciliation_logs');
      await d.executeUpdate('DELETE FROM pending_captures');
      await d.executeUpdate('DELETE FROM transaction_splits');
      await d.executeUpdate('DELETE FROM transactions');
      await d.executeUpdate('DELETE FROM recurring_rules');
      await d.executeUpdate('DELETE FROM cicilan_plans');
      await d.executeUpdate('DELETE FROM portfolio_activities');
      await d.executeUpdate('DELETE FROM portfolio_holdings');
      await d.executeUpdate('DELETE FROM monthly_closings');
      await d.executeUpdate('UPDATE accounts SET default_funding_account_id = NULL');
      await d.executeUpdate('DELETE FROM accounts');
      await d.executeUpdate('DELETE FROM categories');
      await d.executeUpdate('DELETE FROM app_settings');

      for (final kv in snapshot.settings.toKeyValues().entries) {
        await d.insertIgnoreRow('app_settings', {
          'key': kv.key,
          'value': kv.value,
          'updated_at': nowTs,
        });
      }

      for (final c in snapshot.categories) {
        final stamped = c.copyWith(
          householdId: c.householdId ?? _householdId,
          ownerUserId: c.ownerUserId ?? _ownerUserId,
          updatedAtMs: c.updatedAtMs > 0 ? c.updatedAtMs : nowMs,
        );
        await d.insertIgnoreRow('categories', stamped.toMap());
        if (recordOutbox) {
          await _enqueuePendingOp(
            entityTable: 'categories',
            entityId: stamped.id,
            opType: PendingOpType.upsert,
            payload: stamped.toMap(),
            updatedAtMs: stamped.updatedAtMs,
          );
        }
      }

      // Insert accounts first without self-FK default_funding_account_id, then link.
      final stampedAccounts = <Account>[];
      for (final a in snapshot.accounts) {
        final stamped = a.copyWith(
          householdId: a.householdId ?? _householdId,
          ownerUserId: a.ownerUserId ?? _ownerUserId,
          updatedAtMs: a.updatedAtMs > 0 ? a.updatedAtMs : nowMs,
        );
        stampedAccounts.add(stamped);
        final map = Map<String, Object?>.from(stamped.toMap())
          ..['default_funding_account_id'] = null;
        await d.insertIgnoreRow('accounts', map);
      }
      for (final a in stampedAccounts) {
        if (a.defaultFundingAccountId != null) {
          await d.executeUpdate(
            'UPDATE accounts SET default_funding_account_id = ? WHERE id = ?',
            [a.defaultFundingAccountId, a.id],
          );
        }
      }
      if (recordOutbox) {
        final orderedAccounts = SyncableTables.sortAccountsForFkOrder(
          stampedAccounts,
          (a) => a.defaultFundingAccountId,
        );
        for (final a in orderedAccounts) {
          await _enqueuePendingOp(
            entityTable: 'accounts',
            entityId: a.id,
            opType: PendingOpType.upsert,
            payload: a.toMap(),
            updatedAtMs: a.updatedAtMs,
          );
        }
      }

      for (final ci in snapshot.cicilanPlans) {
        final stamped = ci.copyWith(
          householdId: ci.householdId ?? _householdId,
          ownerUserId: ci.ownerUserId ?? _ownerUserId,
          updatedAtMs: ci.updatedAtMs > 0 ? ci.updatedAtMs : nowMs,
        );
        await d.insertIgnoreRow('cicilan_plans', stamped.toMap());
        if (recordOutbox) {
          await _enqueuePendingOp(
            entityTable: 'cicilan_plans',
            entityId: stamped.id,
            opType: PendingOpType.upsert,
            payload: stamped.toMap(),
            updatedAtMs: stamped.updatedAtMs,
          );
        }
      }

      for (final tx in snapshot.transactions) {
        final stampedSplits = tx.splits
            .map(
              (sp) => sp.copyWith(
                householdId: sp.householdId ?? _householdId,
                ownerUserId: sp.ownerUserId ?? _ownerUserId,
                updatedAtMs: sp.updatedAtMs > 0 ? sp.updatedAtMs : nowMs,
              ),
            )
            .toList();
        final stamped = tx.copyWith(
          householdId: tx.householdId ?? _householdId,
          ownerUserId: tx.ownerUserId ?? _ownerUserId,
          updatedAtMs: tx.updatedAtMs > 0 ? tx.updatedAtMs : nowMs,
          splits: stampedSplits,
        );
        await d.insertIgnoreRow('transactions', stamped.toDbMap());
        for (final sp in stampedSplits) {
          await d.insertIgnoreRow('transaction_splits', sp.toMap());
        }
        if (recordOutbox) {
          await _enqueuePendingOp(
            entityTable: 'transactions',
            entityId: stamped.id,
            opType: PendingOpType.upsert,
            payload: stamped.toJsonMap(),
            updatedAtMs: stamped.updatedAtMs,
          );
        }
      }

      for (final r in snapshot.recurringRules) {
        final stamped = r.copyWith(
          householdId: r.householdId ?? _householdId,
          ownerUserId: r.ownerUserId ?? _ownerUserId,
          updatedAtMs: r.updatedAtMs > 0 ? r.updatedAtMs : nowMs,
        );
        await d.insertIgnoreRow('recurring_rules', stamped.toMap());
        if (recordOutbox) {
          await _enqueuePendingOp(
            entityTable: 'recurring_rules',
            entityId: stamped.id,
            opType: PendingOpType.upsert,
            payload: stamped.toMap(),
            updatedAtMs: stamped.updatedAtMs,
          );
        }
      }

      for (final h in snapshot.holdings) {
        final stamped = h.copyWith(
          householdId: h.householdId ?? _householdId,
          ownerUserId: h.ownerUserId ?? _ownerUserId,
          updatedAtMs: h.updatedAtMs > 0 ? h.updatedAtMs : nowMs,
        );
        await d.insertIgnoreRow('portfolio_holdings', stamped.toMap());
        if (recordOutbox) {
          await _enqueuePendingOp(
            entityTable: 'portfolio_holdings',
            entityId: stamped.id,
            opType: PendingOpType.upsert,
            payload: stamped.toMap(),
            updatedAtMs: stamped.updatedAtMs,
          );
        }
      }

      for (final act in snapshot.activities) {
        final stamped = act.copyWith(
          householdId: act.householdId ?? _householdId,
          ownerUserId: act.ownerUserId ?? _ownerUserId,
          updatedAtMs: act.updatedAtMs > 0 ? act.updatedAtMs : nowMs,
        );
        await d.insertIgnoreRow('portfolio_activities', stamped.toMap());
        if (recordOutbox) {
          await _enqueuePendingOp(
            entityTable: 'portfolio_activities',
            entityId: stamped.id,
            opType: PendingOpType.upsert,
            payload: stamped.toMap(),
            updatedAtMs: stamped.updatedAtMs,
          );
        }
      }

      for (final pc in snapshot.pendingCaptures) {
        await d.insertIgnoreRow('pending_captures', pc.toMap());
      }

      for (final rl in snapshot.reconciliationLogs) {
        final stamped = rl.copyWith(
          householdId: rl.householdId ?? _householdId,
          ownerUserId: rl.ownerUserId ?? _ownerUserId,
          updatedAtMs: rl.updatedAtMs > 0 ? rl.updatedAtMs : nowMs,
        );
        await d.insertIgnoreRow('reconciliation_logs', stamped.toMap());
      }

      for (final mc in snapshot.monthlyClosings) {
        final stamped = mc.copyWith(
          householdId: mc.householdId ?? _householdId,
          ownerUserId: mc.ownerUserId ?? _ownerUserId,
          updatedAtMs: mc.updatedAtMs > 0 ? mc.updatedAtMs : nowMs,
        );
        await d.insertIgnoreRow('monthly_closings', stamped.toMap());
      }
    });
  }

  // --- SETTINGS ---
  Future<void> saveSettings(NaivesSettings settings) async {
    final nowTs = clock.nowIsoTimestamp();
    _householdId = settings.householdId;
    _ownerUserId = settings.ownerUserId;
    await driftDb.transaction(() async {
      for (final kv in settings.toKeyValues().entries) {
        await driftDb.upsertRow('app_settings', 'key', kv.key, {
          'key': kv.key,
          'value': kv.value,
          'updated_at': nowTs,
        });
      }
    });
  }

  // --- ACCOUNTS CRUD ---
  Future<void> upsertAccount(Account account) async {
    final nowMs = _nowUtcMs();
    final stamped = account.copyWith(
      householdId: account.householdId ?? _householdId,
      ownerUserId: account.ownerUserId ?? _ownerUserId,
      updatedAtMs: nowMs,
      clearDeletedAtMs: true,
    );
    await driftDb.transaction(() async {
      await driftDb.upsertRow('accounts', 'id', stamped.id, stamped.toMap());
      await _enqueuePendingOp(
        entityTable: 'accounts',
        entityId: stamped.id,
        opType: PendingOpType.upsert,
        payload: stamped.toMap(),
        updatedAtMs: nowMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  /// Returns `true` if account has active linked transactions, splits, or cicilan plans.
  Future<bool> accountHasLinkedRecords(String accountId) async {
    final txCount = await driftDb.queryCount(
      'SELECT COUNT(*) FROM transactions WHERE (account_id = ? OR to_account_id = ?) AND deleted_at_ms IS NULL',
      [accountId, accountId],
    );
    if (txCount > 0) return true;
    final spCount = await driftDb.queryCount(
      'SELECT COUNT(*) FROM transaction_splits WHERE account_id = ? AND deleted_at_ms IS NULL',
      [accountId],
    );
    if (spCount > 0) return true;
    final ciCount = await driftDb.queryCount(
      'SELECT COUNT(*) FROM cicilan_plans WHERE cc_account_id = ? AND deleted_at_ms IS NULL',
      [accountId],
    );
    return ciCount > 0;
  }

  /// Blocks delete if active linked records exist; soft-deletes otherwise with tombstone + outbox op.
  Future<bool> deleteAccountIfUnlinked(String accountId) async {
    if (await accountHasLinkedRecords(accountId)) return false;
    final nowMs = _nowUtcMs();
    final nowTs = clock.nowIsoTimestamp();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('accounts', accountId);
      await driftDb.executeUpdate(
        'UPDATE accounts SET deleted_at_ms = ?, updated_at_ms = ?, updated_at = ? WHERE id = ?',
        [nowMs, nowMs, nowTs, accountId],
      );
      await _enqueuePendingOp(
        entityTable: 'accounts',
        entityId: accountId,
        opType: PendingOpType.delete,
        payload: {'id': accountId, 'deleted_at_ms': nowMs, 'updated_at_ms': nowMs},
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
    return true;
  }

  Future<void> archiveAccount(String accountId, {bool archived = true}) async {
    final nowMs = _nowUtcMs();
    final nowTs = clock.nowIsoTimestamp();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('accounts', accountId);
      await driftDb.executeUpdate(
        'UPDATE accounts SET is_archived = ?, updated_at = ?, updated_at_ms = ? WHERE id = ?',
        [archived ? 1 : 0, nowTs, nowMs, accountId],
      );
      await _enqueuePendingOp(
        entityTable: 'accounts',
        entityId: accountId,
        opType: PendingOpType.upsert,
        payload: {
          'id': accountId,
          'is_archived': archived ? 1 : 0,
          'updated_at': nowTs,
          'updated_at_ms': nowMs,
        },
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
  }

  // --- CATEGORIES CRUD ---
  Future<void> upsertCategory(CategoryItem category) async {
    final nowMs = _nowUtcMs();
    final stamped = category.copyWith(
      householdId: category.householdId ?? _householdId,
      ownerUserId: category.ownerUserId ?? _ownerUserId,
      updatedAtMs: nowMs,
      clearDeletedAtMs: true,
    );
    await driftDb.transaction(() async {
      await driftDb.upsertRow('categories', 'id', stamped.id, stamped.toMap());
      await _enqueuePendingOp(
        entityTable: 'categories',
        entityId: stamped.id,
        opType: PendingOpType.upsert,
        payload: stamped.toMap(),
        updatedAtMs: nowMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  Future<bool> deleteCategoryIfUnused(String categoryId) async {
    final count = await driftDb.queryCount(
      'SELECT COUNT(*) FROM transactions WHERE category_id = ? AND deleted_at_ms IS NULL',
      [categoryId],
    );
    if (count > 0) return false;
    final nowMs = _nowUtcMs();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('categories', categoryId);
      await driftDb.executeUpdate(
        'UPDATE categories SET deleted_at_ms = ?, updated_at_ms = ? WHERE id = ?',
        [nowMs, nowMs, categoryId],
      );
      await _enqueuePendingOp(
        entityTable: 'categories',
        entityId: categoryId,
        opType: PendingOpType.delete,
        payload: {'id': categoryId, 'deleted_at_ms': nowMs, 'updated_at_ms': nowMs},
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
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
    final nowMs = _nowUtcMs();
    final stampedSplits = tx.splits
        .map(
          (sp) => sp.copyWith(
            householdId: sp.householdId ?? tx.householdId ?? _householdId,
            ownerUserId: sp.ownerUserId ?? tx.ownerUserId ?? _ownerUserId,
            visibility: sp.visibility,
            updatedAtMs: nowMs,
            clearDeletedAtMs: true,
          ),
        )
        .toList();
    final stamped = tx.copyWith(
      householdId: tx.householdId ?? _householdId,
      ownerUserId: tx.ownerUserId ?? _ownerUserId,
      updatedAtMs: nowMs,
      clearDeletedAtMs: true,
      splits: stampedSplits,
    );

    await driftDb.transaction(() async {
      await driftDb.upsertRow(
        'transactions',
        'id',
        stamped.id,
        stamped.toDbMap(),
      );
      final newSplitIds = stampedSplits.map((s) => s.id).toSet();
      final priorSplits = await driftDb.queryMaps(
        'SELECT * FROM transaction_splits WHERE transaction_id = ? AND deleted_at_ms IS NULL',
        [stamped.id],
      );
      await driftDb.executeUpdate(
        'UPDATE transaction_splits SET deleted_at_ms = ?, updated_at_ms = ? WHERE transaction_id = ? AND deleted_at_ms IS NULL',
        [nowMs, nowMs, stamped.id],
      );
      for (final oldSp in priorSplits) {
        final oldId = oldSp['id'] as String?;
        if (oldId != null && !newSplitIds.contains(oldId)) {
          await _enqueuePendingOp(
            entityTable: 'transaction_splits',
            entityId: oldId,
            opType: PendingOpType.delete,
            payload: {
              ...oldSp,
              'deleted_at_ms': nowMs,
              'updated_at_ms': nowMs,
            },
            updatedAtMs: nowMs,
            householdId: (oldSp['household_id'] as String?) ?? stamped.householdId,
            ownerUserId: (oldSp['owner_user_id'] as String?) ?? stamped.ownerUserId,
          );
        }
      }
      for (final sp in stampedSplits) {
        await driftDb.upsertRow('transaction_splits', 'id', sp.id, sp.toMap());
      }
      await _enqueuePendingOp(
        entityTable: 'transactions',
        entityId: stamped.id,
        opType: PendingOpType.upsert,
        payload: stamped.toJsonMap(),
        updatedAtMs: nowMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  /// Soft-deletes the transaction + child splits (clearing `source_hash` so
  /// undone notification approvals can be re-approved cleanly) and queues a tombstone op.
  Future<void> deleteTransaction(String txId) async {
    final nowMs = _nowUtcMs();
    final nowTs = clock.nowIsoTimestamp();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('transactions', txId);
      final rowHh = existing?['household_id'] as String?;
      final rowOwner = existing?['owner_user_id'] as String?;
      await driftDb.executeUpdate(
        'UPDATE transactions SET deleted_at_ms = ?, updated_at_ms = ?, updated_at = ?, source_hash = NULL WHERE id = ?',
        [nowMs, nowMs, nowTs, txId],
      );
      await driftDb.executeUpdate(
        'UPDATE transaction_splits SET deleted_at_ms = ?, updated_at_ms = ? WHERE transaction_id = ? AND deleted_at_ms IS NULL',
        [nowMs, nowMs, txId],
      );
      await _enqueuePendingOp(
        entityTable: 'transactions',
        entityId: txId,
        opType: PendingOpType.delete,
        payload: {'id': txId, 'deleted_at_ms': nowMs, 'updated_at_ms': nowMs},
        updatedAtMs: nowMs,
        householdId: rowHh ?? _householdId,
        ownerUserId: rowOwner ?? _ownerUserId,
      );
    });
  }

  /// Imports a CSV batch respecting active `source_hash` uniqueness.
  /// Returns number of newly inserted rows.
  Future<int> insertTransactionsDeduped(List<LedgerTransaction> batch) async {
    var inserted = 0;
    final nowMs = _nowUtcMs();
    await driftDb.transaction(() async {
      for (final tx in batch) {
        final stampedSplits = tx.splits
            .map(
              (sp) => sp.copyWith(
                householdId: sp.householdId ?? _householdId,
                ownerUserId: sp.ownerUserId ?? _ownerUserId,
                updatedAtMs: nowMs,
              ),
            )
            .toList();
        final stamped = tx.copyWith(
          householdId: tx.householdId ?? _householdId,
          ownerUserId: tx.ownerUserId ?? _ownerUserId,
          updatedAtMs: nowMs,
          splits: stampedSplits,
        );
        final changes = await driftDb.insertIgnoreRow(
          'transactions',
          stamped.toDbMap(),
        );
        if (changes > 0) {
          inserted++;
          for (final sp in stampedSplits) {
            await driftDb.insertIgnoreRow('transaction_splits', sp.toMap());
          }
          await _enqueuePendingOp(
            entityTable: 'transactions',
            entityId: stamped.id,
            opType: PendingOpType.upsert,
            payload: stamped.toJsonMap(),
            updatedAtMs: nowMs,
            householdId: stamped.householdId,
            ownerUserId: stamped.ownerUserId,
          );
        }
      }
    });
    return inserted;
  }

  // --- ATOMIC CICILAN CRUD + POST / UNDO ---
  Future<void> upsertCicilan(CicilanPlan plan) async {
    final nowMs = _nowUtcMs();
    final stamped = plan.copyWith(
      householdId: plan.householdId ?? _householdId,
      ownerUserId: plan.ownerUserId ?? _ownerUserId,
      updatedAtMs: nowMs,
      clearDeletedAtMs: true,
    );
    await driftDb.transaction(() async {
      await driftDb.upsertRow(
        'cicilan_plans',
        'id',
        stamped.id,
        stamped.toMap(),
      );
      await _enqueuePendingOp(
        entityTable: 'cicilan_plans',
        entityId: stamped.id,
        opType: PendingOpType.upsert,
        payload: stamped.toMap(),
        updatedAtMs: nowMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  Future<void> deleteCicilan(String planId) async {
    final nowMs = _nowUtcMs();
    final nowTs = clock.nowIsoTimestamp();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('cicilan_plans', planId);
      await driftDb.executeUpdate(
        'UPDATE cicilan_plans SET deleted_at_ms = ?, updated_at_ms = ?, updated_at = ? WHERE id = ?',
        [nowMs, nowMs, nowTs, planId],
      );
      await _enqueuePendingOp(
        entityTable: 'cicilan_plans',
        entityId: planId,
        opType: PendingOpType.delete,
        payload: {'id': planId, 'deleted_at_ms': nowMs, 'updated_at_ms': nowMs},
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
  }

  /// Atomically posts the next monthly installment bill in ONE Drift transaction.
  Future<LedgerTransaction?> postCicilanInstallment({
    required String cicilanId,
    String? txDateIso,
  }) async {
    final nowTs = clock.nowIsoTimestamp();
    final nowMs = _nowUtcMs();
    final dateIso = txDateIso ?? clock.todayIso();
    LedgerTransaction? createdTx;

    await driftDb.transaction(() async {
      final rows = await driftDb.queryMaps(
        'SELECT * FROM cicilan_plans WHERE id = ? AND deleted_at_ms IS NULL',
        [cicilanId],
      );
      if (rows.isEmpty) return;
      final plan = CicilanPlan.fromMap(rows.first);
      if (plan.isPaidOff || plan.paidMonths >= plan.totalMonths) return;

      final nextNo = plan.paidMonths + 1;
      final billAmount = plan.amountForInstallment(nextNo);
      final isNowPaidOff = nextNo >= plan.totalMonths;

      final tx = LedgerTransaction(
        id: UuidV7.generate(timestampMs: nowMs),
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
        householdId: plan.householdId ?? _householdId,
        ownerUserId: plan.ownerUserId ?? _ownerUserId,
        visibility: plan.visibility,
        updatedAtMs: nowMs,
      );

      final updatedPlan = plan.copyWith(
        paidMonths: nextNo,
        isPaidOff: isNowPaidOff,
        updatedAt: nowTs,
        updatedAtMs: nowMs,
      );

      await driftDb.insertIgnoreRow('transactions', tx.toDbMap());
      await driftDb.upsertRow(
        'cicilan_plans',
        'id',
        updatedPlan.id,
        updatedPlan.toMap(),
      );
      await _enqueuePendingOp(
        entityTable: 'transactions',
        entityId: tx.id,
        opType: PendingOpType.upsert,
        payload: tx.toJsonMap(),
        updatedAtMs: nowMs,
        householdId: tx.householdId,
        ownerUserId: tx.ownerUserId,
      );
      await _enqueuePendingOp(
        entityTable: 'cicilan_plans',
        entityId: updatedPlan.id,
        opType: PendingOpType.upsert,
        payload: updatedPlan.toMap(),
        updatedAtMs: nowMs,
        householdId: updatedPlan.householdId,
        ownerUserId: updatedPlan.ownerUserId,
      );
      createdTx = tx;
    });

    return createdTx;
  }

  /// Atomically reverts the most recent cicilan installment in ONE Drift transaction:
  /// soft-deletes the linked `installment_bill` tx AND decrements `paid_months`.
  Future<LedgerTransaction?> undoCicilanInstallment(String cicilanId) async {
    final nowTs = clock.nowIsoTimestamp();
    final nowMs = _nowUtcMs();
    LedgerTransaction? deletedTx;

    await driftDb.transaction(() async {
      final rows = await driftDb.queryMaps(
        'SELECT * FROM cicilan_plans WHERE id = ? AND deleted_at_ms IS NULL',
        [cicilanId],
      );
      if (rows.isEmpty) return;
      final plan = CicilanPlan.fromMap(rows.first);
      if (plan.paidMonths <= 0) return;

      final targetNo = plan.paidMonths;
      final linkedRows = await driftDb.queryMaps(
        'SELECT * FROM transactions WHERE linked_cicilan_id = ? AND installment_no = ? AND deleted_at_ms IS NULL LIMIT 1',
        [plan.id, targetNo],
      );
      if (linkedRows.isNotEmpty) {
        deletedTx = LedgerTransaction.fromMap(linkedRows.first);
        await driftDb.executeUpdate(
          'UPDATE transactions SET deleted_at_ms = ?, updated_at_ms = ?, updated_at = ?, source_hash = NULL WHERE id = ?',
          [nowMs, nowMs, nowTs, deletedTx!.id],
        );
        await _enqueuePendingOp(
          entityTable: 'transactions',
          entityId: deletedTx!.id,
          opType: PendingOpType.delete,
          payload: {
            'id': deletedTx!.id,
            'deleted_at_ms': nowMs,
            'updated_at_ms': nowMs,
          },
          updatedAtMs: nowMs,
          householdId: deletedTx!.householdId ?? plan.householdId ?? _householdId,
          ownerUserId: deletedTx!.ownerUserId ?? plan.ownerUserId ?? _ownerUserId,
        );
      }

      final updatedPlan = plan.copyWith(
        paidMonths: targetNo - 1,
        isPaidOff: false,
        updatedAt: nowTs,
        updatedAtMs: nowMs,
      );
      await driftDb.upsertRow(
        'cicilan_plans',
        'id',
        updatedPlan.id,
        updatedPlan.toMap(),
      );
      await _enqueuePendingOp(
        entityTable: 'cicilan_plans',
        entityId: updatedPlan.id,
        opType: PendingOpType.upsert,
        payload: updatedPlan.toMap(),
        updatedAtMs: nowMs,
        householdId: updatedPlan.householdId,
        ownerUserId: updatedPlan.ownerUserId,
      );
    });

    return deletedTx;
  }

  /// Early payoff: posts remaining principal as one `installment_bill` and marks paid off.
  Future<LedgerTransaction?> earlyPayoffCicilan(String cicilanId) async {
    final nowTs = clock.nowIsoTimestamp();
    final nowMs = _nowUtcMs();
    final dateIso = clock.todayIso();
    LedgerTransaction? payoffTx;

    await driftDb.transaction(() async {
      final rows = await driftDb.queryMaps(
        'SELECT * FROM cicilan_plans WHERE id = ? AND deleted_at_ms IS NULL',
        [cicilanId],
      );
      if (rows.isEmpty) return;
      final plan = CicilanPlan.fromMap(rows.first);
      final rem = plan.remainingPrincipalIdr;
      if (plan.isPaidOff || rem <= 0) return;

      final tx = LedgerTransaction(
        id: UuidV7.generate(timestampMs: nowMs),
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
        householdId: plan.householdId ?? _householdId,
        ownerUserId: plan.ownerUserId ?? _ownerUserId,
        visibility: plan.visibility,
        updatedAtMs: nowMs,
      );
      final updatedPlan = plan.copyWith(
        paidMonths: plan.totalMonths,
        isPaidOff: true,
        updatedAt: nowTs,
        updatedAtMs: nowMs,
      );
      await driftDb.insertIgnoreRow('transactions', tx.toDbMap());
      await driftDb.upsertRow(
        'cicilan_plans',
        'id',
        updatedPlan.id,
        updatedPlan.toMap(),
      );
      await _enqueuePendingOp(
        entityTable: 'transactions',
        entityId: tx.id,
        opType: PendingOpType.upsert,
        payload: tx.toJsonMap(),
        updatedAtMs: nowMs,
        householdId: tx.householdId,
        ownerUserId: tx.ownerUserId,
      );
      await _enqueuePendingOp(
        entityTable: 'cicilan_plans',
        entityId: updatedPlan.id,
        opType: PendingOpType.upsert,
        payload: updatedPlan.toMap(),
        updatedAtMs: nowMs,
        householdId: updatedPlan.householdId,
        ownerUserId: updatedPlan.ownerUserId,
      );
      payoffTx = tx;
    });

    return payoffTx;
  }

  // --- RECURRING RULES CRUD ---
  Future<void> upsertRecurringRule(RecurringRule rule) async {
    final nowMs = _nowUtcMs();
    final stamped = rule.copyWith(
      householdId: rule.householdId ?? _householdId,
      ownerUserId: rule.ownerUserId ?? _ownerUserId,
      updatedAtMs: nowMs,
      clearDeletedAtMs: true,
    );
    await driftDb.transaction(() async {
      await driftDb.upsertRow(
        'recurring_rules',
        'id',
        stamped.id,
        stamped.toMap(),
      );
      await _enqueuePendingOp(
        entityTable: 'recurring_rules',
        entityId: stamped.id,
        opType: PendingOpType.upsert,
        payload: stamped.toMap(),
        updatedAtMs: nowMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  Future<void> deleteRecurringRule(String ruleId) async {
    final nowMs = _nowUtcMs();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('recurring_rules', ruleId);
      await driftDb.executeUpdate(
        'UPDATE recurring_rules SET deleted_at_ms = ?, updated_at_ms = ? WHERE id = ?',
        [nowMs, nowMs, ruleId],
      );
      await _enqueuePendingOp(
        entityTable: 'recurring_rules',
        entityId: ruleId,
        opType: PendingOpType.delete,
        payload: {'id': ruleId, 'deleted_at_ms': nowMs, 'updated_at_ms': nowMs},
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
  }

  Future<List<LedgerTransaction>> postDueRecurringRules(String periodYm) async {
    final nowTs = clock.nowIsoTimestamp();
    final posted = <LedgerTransaction>[];

    await driftDb.transaction(() async {
      final rows = await driftDb.queryMaps(
        'SELECT * FROM recurring_rules WHERE is_active = 1 AND deleted_at_ms IS NULL AND (last_posted_ym IS NULL OR last_posted_ym != ?)',
        [periodYm],
      );
      for (final r in rows) {
        final nowMs = _nowUtcMs();
        final rule = RecurringRule.fromMap(r);
        final tx = LedgerTransaction(
          id: UuidV7.generate(timestampMs: nowMs),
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
          householdId: rule.householdId ?? _householdId,
          ownerUserId: rule.ownerUserId ?? _ownerUserId,
          visibility: rule.visibility,
          updatedAtMs: nowMs,
        );
        final updatedRule = rule.copyWith(
          lastPostedYm: periodYm,
          updatedAtMs: nowMs,
        );
        await driftDb.insertIgnoreRow('transactions', tx.toDbMap());
        await driftDb.upsertRow(
          'recurring_rules',
          'id',
          updatedRule.id,
          updatedRule.toMap(),
        );
        await _enqueuePendingOp(
          entityTable: 'transactions',
          entityId: tx.id,
          opType: PendingOpType.upsert,
          payload: tx.toJsonMap(),
          updatedAtMs: nowMs,
          householdId: tx.householdId,
          ownerUserId: tx.ownerUserId,
        );
        await _enqueuePendingOp(
          entityTable: 'recurring_rules',
          entityId: updatedRule.id,
          opType: PendingOpType.upsert,
          payload: updatedRule.toMap(),
          updatedAtMs: nowMs,
          householdId: updatedRule.householdId,
          ownerUserId: updatedRule.ownerUserId,
        );
        posted.add(tx);
      }
    });

    return posted;
  }

  // --- PORTFOLIO HOLDINGS & ACTIVITIES CRUD ---
  Future<void> upsertHolding(PortfolioHolding holding) async {
    final nowMs = _nowUtcMs();
    final stamped = holding.copyWith(
      householdId: holding.householdId ?? _householdId,
      ownerUserId: holding.ownerUserId ?? _ownerUserId,
      updatedAtMs: nowMs,
      clearDeletedAtMs: true,
    );
    await driftDb.transaction(() async {
      await driftDb.upsertRow(
        'portfolio_holdings',
        'id',
        stamped.id,
        stamped.toMap(),
      );
      await _enqueuePendingOp(
        entityTable: 'portfolio_holdings',
        entityId: stamped.id,
        opType: PendingOpType.upsert,
        payload: stamped.toMap(),
        updatedAtMs: nowMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  Future<void> deleteHolding(String holdingId) async {
    final nowMs = _nowUtcMs();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('portfolio_holdings', holdingId);
      await driftDb.executeUpdate(
        'UPDATE portfolio_holdings SET deleted_at_ms = ?, updated_at_ms = ? WHERE id = ?',
        [nowMs, nowMs, holdingId],
      );
      await _enqueuePendingOp(
        entityTable: 'portfolio_holdings',
        entityId: holdingId,
        opType: PendingOpType.delete,
        payload: {
          'id': holdingId,
          'deleted_at_ms': nowMs,
          'updated_at_ms': nowMs,
        },
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
  }

  Future<void> insertPortfolioActivity(PortfolioActivity activity) async {
    final nowMs = _nowUtcMs();
    final stamped = activity.copyWith(
      householdId: activity.householdId ?? _householdId,
      ownerUserId: activity.ownerUserId ?? _ownerUserId,
      updatedAtMs: nowMs,
      clearDeletedAtMs: true,
    );
    await driftDb.transaction(() async {
      await driftDb.upsertRow(
        'portfolio_activities',
        'id',
        stamped.id,
        stamped.toMap(),
      );
      await _enqueuePendingOp(
        entityTable: 'portfolio_activities',
        entityId: stamped.id,
        opType: PendingOpType.upsert,
        payload: stamped.toMap(),
        updatedAtMs: nowMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  Future<void> deletePortfolioActivity(String activityId) async {
    final nowMs = _nowUtcMs();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('portfolio_activities', activityId);
      await driftDb.executeUpdate(
        'UPDATE portfolio_activities SET deleted_at_ms = ?, updated_at_ms = ? WHERE id = ?',
        [nowMs, nowMs, activityId],
      );
      await _enqueuePendingOp(
        entityTable: 'portfolio_activities',
        entityId: activityId,
        opType: PendingOpType.delete,
        payload: {
          'id': activityId,
          'deleted_at_ms': nowMs,
          'updated_at_ms': nowMs,
        },
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
  }

  // --- RECONCILIATION CHECKPOINT & AUDITED DRIFT PLUG ---
  Future<LedgerTransaction?> recordReconciliation({
    required Account account,
    required int bookBalanceIdr,
    required int actualBalanceIdr,
    String note = '',
  }) async {
    final nowTs = clock.nowIsoTimestamp();
    final nowMs = _nowUtcMs();
    final today = clock.todayIso();
    final drift = actualBalanceIdr - bookBalanceIdr;
    LedgerTransaction? adjTx;

    await driftDb.transaction(() async {
      if (drift != 0) {
        final isPos = drift > 0;
        final tx = LedgerTransaction(
          id: UuidV7.generate(timestampMs: nowMs),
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
          householdId: account.householdId ?? _householdId,
          ownerUserId: account.ownerUserId ?? _ownerUserId,
          visibility: account.visibility,
          updatedAtMs: nowMs,
        );
        await driftDb.insertIgnoreRow('transactions', tx.toDbMap());
        await _enqueuePendingOp(
          entityTable: 'transactions',
          entityId: tx.id,
          opType: PendingOpType.upsert,
          payload: tx.toJsonMap(),
          updatedAtMs: nowMs,
          householdId: tx.householdId,
          ownerUserId: tx.ownerUserId,
        );
        adjTx = tx;
      }

      final updatedAccount = account.copyWith(
        lastReconciledAt: today,
        lastReconciledBalanceIdr: actualBalanceIdr,
        updatedAt: nowTs,
        updatedAtMs: nowMs,
      );
      await driftDb.executeUpdate(
        'UPDATE accounts SET last_reconciled_at = ?, last_reconciled_balance_idr = ?, updated_at = ?, updated_at_ms = ? WHERE id = ?',
        [today, actualBalanceIdr, nowTs, nowMs, account.id],
      );
      await _enqueuePendingOp(
        entityTable: 'accounts',
        entityId: account.id,
        opType: PendingOpType.upsert,
        payload: updatedAccount.toMap(),
        updatedAtMs: nowMs,
        householdId: updatedAccount.householdId,
        ownerUserId: updatedAccount.ownerUserId,
      );

      final rlog = ReconciliationLog(
        id: UuidV7.generate(timestampMs: nowMs),
        accountId: account.id,
        checkedAt: nowTs,
        bookBalanceIdr: bookBalanceIdr,
        actualBalanceIdr: actualBalanceIdr,
        driftIdr: drift,
        adjustmentTxId: adjTx?.id,
        note: note,
        householdId: account.householdId ?? _householdId,
        ownerUserId: account.ownerUserId ?? _ownerUserId,
        visibility: account.visibility,
        updatedAtMs: nowMs,
      );
      await driftDb.insertIgnoreRow('reconciliation_logs', rlog.toMap());
      await _enqueuePendingOp(
        entityTable: 'reconciliation_logs',
        entityId: rlog.id,
        opType: PendingOpType.upsert,
        payload: rlog.toMap(),
        updatedAtMs: nowMs,
        householdId: rlog.householdId,
        ownerUserId: rlog.ownerUserId,
      );
    });

    return adjTx;
  }

  // --- PENDING CAPTURES (DEVICE-LOCAL, NEVER SYNCED UNTIL APPROVED) ---
  Future<PendingCapture> ingestNotificationAlert(
    ParsedNotificationAlert alert,
  ) async {
    final nowTs = clock.nowIsoTimestamp();
    late PendingCapture saved;

    await driftDb.transaction(() async {
      final existingRows = await driftDb.queryMaps(
        'SELECT * FROM pending_captures WHERE dedupe_key = ? LIMIT 1',
        [alert.dedupeKey],
      );
      if (existingRows.isNotEmpty) {
        final existing = PendingCapture.fromMap(existingRows.first);
        final merged = CsvDedupeEngine.mergeTwinPendingCapture(
          existing: existing,
          incoming: alert,
        );
        await driftDb.upsertRow(
          'pending_captures',
          'id',
          merged.id,
          merged.toMap(),
        );
        saved = merged;
      } else {
        final created = PendingCapture(
          id: UuidV7.generate(),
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
        await driftDb.insertIgnoreRow('pending_captures', created.toMap());
        saved = created;
      }
    });

    return saved;
  }

  Future<LedgerTransaction?> approvePendingCapture(String captureId) async {
    final nowTs = clock.nowIsoTimestamp();
    final nowMs = _nowUtcMs();
    LedgerTransaction? createdTx;

    await driftDb.transaction(() async {
      final rows = await driftDb.queryMaps(
        'SELECT * FROM pending_captures WHERE id = ?',
        [captureId],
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
        id: UuidV7.generate(timestampMs: nowMs),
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
        householdId: _householdId,
        ownerUserId: _ownerUserId,
        updatedAtMs: nowMs,
      );

      final changes = await driftDb.insertIgnoreRow('transactions', tx.toDbMap());
      await driftDb.executeUpdate(
        'UPDATE pending_captures SET status = ? WHERE id = ?',
        [PendingCaptureStatus.approved.dbValue, pc.id],
      );
      if (changes > 0) {
        await _enqueuePendingOp(
          entityTable: 'transactions',
          entityId: tx.id,
          opType: PendingOpType.upsert,
          payload: tx.toJsonMap(),
          updatedAtMs: nowMs,
          householdId: tx.householdId,
          ownerUserId: tx.ownerUserId,
        );
      }
      createdTx = tx;
    });

    return createdTx;
  }

  Future<void> dismissPendingCapture(String captureId) async {
    await driftDb.executeUpdate(
      'UPDATE pending_captures SET status = ? WHERE id = ?',
      [PendingCaptureStatus.dismissed.dbValue, captureId],
    );
  }

  Future<void> restorePendingCapture(String captureId) async {
    await driftDb.executeUpdate(
      'UPDATE pending_captures SET status = ? WHERE id = ?',
      [PendingCaptureStatus.pending.dbValue, captureId],
    );
  }

  // --- MONTHLY CLOSINGS & SOFT PERIOD LOCK ---
  Future<void> saveMonthlyClosing(MonthlyClosing closing) async {
    final nowMs = _nowUtcMs();
    final stamped = closing.copyWith(
      householdId: closing.householdId ?? _householdId,
      ownerUserId: closing.ownerUserId ?? _ownerUserId,
      updatedAtMs: nowMs,
      clearDeletedAtMs: true,
    );
    await driftDb.transaction(() async {
      await driftDb.upsertRow(
        'monthly_closings',
        'period_ym',
        stamped.periodYm,
        stamped.toMap(),
      );
      await driftDb.executeUpdate(
        'UPDATE transactions SET is_locked = ?, updated_at_ms = ? WHERE tx_date LIKE ? AND deleted_at_ms IS NULL',
        [stamped.isLocked ? 1 : 0, nowMs, '${stamped.periodYm}%'],
      );
      await _enqueuePendingOp(
        entityTable: 'monthly_closings',
        entityId: stamped.periodYm,
        opType: PendingOpType.upsert,
        payload: stamped.toMap(),
        updatedAtMs: nowMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  Future<void> setMonthlyClosingLock(String periodYm, bool locked) async {
    final nowMs = _nowUtcMs();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('monthly_closings', periodYm);
      await driftDb.executeUpdate(
        'UPDATE monthly_closings SET is_locked = ?, updated_at_ms = ? WHERE period_ym = ?',
        [locked ? 1 : 0, nowMs, periodYm],
      );
      await driftDb.executeUpdate(
        'UPDATE transactions SET is_locked = ?, updated_at_ms = ? WHERE tx_date LIKE ? AND deleted_at_ms IS NULL',
        [locked ? 1 : 0, nowMs, '$periodYm%'],
      );
      await _enqueuePendingOp(
        entityTable: 'monthly_closings',
        entityId: periodYm,
        opType: PendingOpType.upsert,
        payload: {
          'period_ym': periodYm,
          'is_locked': locked ? 1 : 0,
          'updated_at_ms': nowMs,
        },
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
  }
}
