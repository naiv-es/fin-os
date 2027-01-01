import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../domain/csv_dedupe_engine.dart';
import '../domain/models.dart';
import '../domain/portfolio_engine.dart';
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
  String _actorDisplayName = '';
  int _serverClockOffsetMs = 0;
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
  String get actorDisplayName => _actorDisplayName;
  int get serverClockOffsetMs => _serverClockOffsetMs;

  void _recalibrateLastUtcMsIfAhead() {
    final serverNow =
        DateTime.now().toUtc().millisecondsSinceEpoch + _serverClockOffsetMs;
    if (_lastUtcMs > serverNow + 60000) {
      _lastUtcMs = serverNow;
    }
  }

  void setSyncIdentity({
    String? householdId,
    String? ownerUserId,
    String? actorDisplayName,
    int? serverClockOffsetMs,
  }) {
    _householdId = householdId;
    _ownerUserId = ownerUserId;
    if (actorDisplayName != null) {
      _actorDisplayName = actorDisplayName.trim();
    }
    if (serverClockOffsetMs != null) {
      final clamped = SyncableTables.clampClockOffsetMs(serverClockOffsetMs);
      final changed = _serverClockOffsetMs != clamped;
      _serverClockOffsetMs = clamped;
      if (changed) {
        _recalibrateLastUtcMsIfAhead();
      }
    }
  }

  bool _isForeignOwned(String? recordOwnerUserId) {
    final me = _ownerUserId?.trim();
    final owner = recordOwnerUserId?.trim();
    if (me == null || me.isEmpty || owner == null || owner.isEmpty) {
      return false;
    }
    return owner != me;
  }

  int _nowUtcMs() {
    final candidate =
        DateTime.now().toUtc().millisecondsSinceEpoch + _serverClockOffsetMs;
    if (candidate <= _lastUtcMs) {
      _lastUtcMs += 1;
    } else {
      _lastUtcMs = candidate;
    }
    return _lastUtcMs;
  }

  /// Hybrid Logical Clock (HLC) send rule: guarantees an edit/delete is strictly
  /// greater than the local version the user observed, even under clock jitter.
  int _nextCausalUtcMs(int? existingUpdatedMs) {
    final base = _nowUtcMs();
    if (existingUpdatedMs != null && existingUpdatedMs >= base) {
      _lastUtcMs = existingUpdatedMs + 1;
      return _lastUtcMs;
    }
    return base;
  }

  /// Hybrid Logical Clock (HLC) receive rule: advances local logical clock on
  /// incoming remote rows (ignoring absurd far-future values beyond +60s of server time).
  void _observeRemoteUtcMs(int incomingUpdatedMs) {
    if (incomingUpdatedMs <= _lastUtcMs) return;
    final ceiling = DateTime.now().toUtc().millisecondsSinceEpoch +
        _serverClockOffsetMs +
        60000;
    if (incomingUpdatedMs <= ceiling) {
      _lastUtcMs = incomingUpdatedMs;
    }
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

  /// Removes permanently blocked `failed` ops only when explicitly requested by the user.
  Future<int> deleteFailedOps() async {
    return driftDb.executeUpdate(
      'DELETE FROM pending_ops WHERE status = ?',
      [PendingOpStatus.failed.dbValue],
    );
  }

  /// Fetches all raw split rows (including soft-deleted tombstones) for a transaction.
  Future<List<Map<String, Object?>>> getRawSplitsForTransaction(
    String txId,
  ) async {
    final rows = await driftDb.queryMaps(
      'SELECT * FROM transaction_splits WHERE transaction_id = ?',
      [txId],
    );
    return rows.map((r) => Map<String, Object?>.from(r)).toList();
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

  static const Map<String, List<({String col, String parentTable, bool nullable})>>
      _localFkSpecs = {
    'accounts': [
      (col: 'default_funding_account_id', parentTable: 'accounts', nullable: true),
    ],
    'loan_payables': [
      (col: 'linked_asset_id', parentTable: 'fixed_assets', nullable: true),
    ],
    'savings_goals': [
      (col: 'linked_account_id', parentTable: 'accounts', nullable: true),
    ],
    'cicilan_plans': [
      (col: 'category_id', parentTable: 'categories', nullable: false),
      (col: 'cc_account_id', parentTable: 'accounts', nullable: false),
    ],
    'transactions': [
      (col: 'category_id', parentTable: 'categories', nullable: false),
      (col: 'account_id', parentTable: 'accounts', nullable: false),
      (col: 'to_account_id', parentTable: 'accounts', nullable: true),
      (col: 'linked_cicilan_id', parentTable: 'cicilan_plans', nullable: true),
      (col: 'linked_loan_id', parentTable: 'loan_payables', nullable: true),
      (col: 'linked_asset_id', parentTable: 'fixed_assets', nullable: true),
    ],
    'transaction_splits': [
      (col: 'transaction_id', parentTable: 'transactions', nullable: false),
      (col: 'account_id', parentTable: 'accounts', nullable: false),
      (col: 'category_id', parentTable: 'categories', nullable: true),
    ],
    'recurring_rules': [
      (col: 'category_id', parentTable: 'categories', nullable: false),
      (col: 'account_id', parentTable: 'accounts', nullable: false),
      (col: 'to_account_id', parentTable: 'accounts', nullable: true),
    ],
    'portfolio_holdings': [
      (col: 'rdn_account_id', parentTable: 'accounts', nullable: true),
    ],
    'portfolio_activities': [
      (col: 'holding_id', parentTable: 'portfolio_holdings', nullable: false),
      (col: 'linked_tx_id', parentTable: 'transactions', nullable: true),
    ],
    'reconciliation_logs': [
      (col: 'account_id', parentTable: 'accounts', nullable: false),
      (col: 'adjustment_tx_id', parentTable: 'transactions', nullable: true),
    ],
  };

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
      final keyStr = keyVal.toString();
      final existing = await getRawEntityRow(table, keyStr);

      // Protect unflushed offline edits: never silently discard a local pending_ops
      // mutation unless the incoming remote write is strictly newer (server-corrected LWW).
      final pendingRows = await driftDb.queryMaps(
        "SELECT op_id, updated_at_ms FROM pending_ops WHERE entity_table = ? AND entity_id = ? AND status IN ('pending', 'failed', 'in_flight') ORDER BY updated_at_ms DESC",
        [table, keyStr],
      );
      if (pendingRows.isNotEmpty) {
        final maxLocalPendingMs =
            (pendingRows.first['updated_at_ms'] as num?)?.toInt() ?? 0;
        if (incomingUpdatedMs <= maxLocalPendingMs) {
          applied = false;
          return;
        }
      }

      if (existing != null) {
        final localUpdatedMs = (existing['updated_at_ms'] as num?)?.toInt() ?? 0;
        final localDeletedMs = (existing['deleted_at_ms'] as num?)?.toInt();
        final localSyncSeq = (existing['sync_seq'] as num?)?.toInt() ?? 0;
        final incomingSyncSeq = (sanitized['sync_seq'] as num?)?.toInt() ?? 0;
        final localUpdatedBy = (existing['updated_by_user_id'] as String?) ?? '';
        final incomingUpdatedBy = (sanitized['updated_by_user_id'] as String?) ?? '';

        // Echo / metadata refresh: ONLY when the same logical version AND same editor
        // comes back from Postgres (never swallow a partner's same-ms edit!).
        final sameEditor = localUpdatedBy.isEmpty ||
            incomingUpdatedBy.isEmpty ||
            localUpdatedBy == incomingUpdatedBy;
        if (incomingUpdatedMs == localUpdatedMs &&
            incomingDeletedMs == localDeletedMs &&
            sameEditor &&
            (localSyncSeq == 0 || incomingSyncSeq == localSyncSeq)) {
          final metaUpdates = <String, Object?>{};
          for (final col in const [
            'server_updated_at_ms',
            'sync_seq',
            'created_by_user_id',
            'created_by_name',
            'updated_by_user_id',
            'updated_by_name',
          ]) {
            if (validCols.contains(col) && sanitized.containsKey(col)) {
              final nextVal = sanitized[col];
              if (nextVal != null &&
                  (col != 'created_by_name' && col != 'updated_by_name' ||
                      nextVal.toString().isNotEmpty)) {
                metaUpdates[col] = nextVal;
              }
            }
          }
          if (metaUpdates.isNotEmpty) {
            final setClause = metaUpdates.keys.map((k) => '$k = ?').join(', ');
            await driftDb.executeUpdate(
              'UPDATE $table SET $setClause WHERE $keyCol = ?',
              [...metaUpdates.values, keyVal],
            );
          }
          applied = false;
          return;
        }

        // Server-committed sync_seq is strictly monotonic and only bumps on
        // writes that WIN LWW inside PostgreSQL. When this device has NO
        // unflushed pending_ops for the row, a higher incoming sync_seq is
        // provably newer canonical state (including server-clamped fast clocks!).
        final incomingIsDel = incomingDeletedMs != null;
        final localIsDel = localDeletedMs != null;
        LwwDecision decision;
        if (pendingRows.isEmpty &&
            incomingSyncSeq > 0 &&
            incomingSyncSeq > localSyncSeq) {
          decision = LwwDecision.applyIncoming;
        } else if (incomingUpdatedMs == localUpdatedMs &&
            incomingIsDel == localIsDel &&
            incomingSyncSeq > 0 &&
            localSyncSeq > 0 &&
            incomingSyncSeq != localSyncSeq) {
          decision = incomingSyncSeq > localSyncSeq
              ? LwwDecision.applyIncoming
              : LwwDecision.keepLocal;
        } else if (incomingUpdatedMs == localUpdatedMs &&
            incomingIsDel == localIsDel &&
            incomingUpdatedBy != localUpdatedBy &&
            incomingSyncSeq > localSyncSeq) {
          decision = LwwDecision.applyIncoming;
        } else {
          decision = SyncConflictResolver.resolveLww(
            localUpdatedAtMs: localUpdatedMs,
            incomingUpdatedAtMs: incomingUpdatedMs,
            localOwnerUserId: existing['owner_user_id'] as String?,
            incomingOwnerUserId: rowOwnerUserId,
            localIsDeleted: localIsDel,
            incomingIsDeleted: incomingIsDel,
          );
        }
        if (decision == LwwDecision.keepLocal) {
          applied = false;
          return;
        }
      }

      // Preserve existing author display name if incoming row omitted it.
      if (existing != null &&
          (sanitized['created_by_name'] == null ||
              sanitized['created_by_name'].toString().isEmpty) &&
          (existing['created_by_name']?.toString().isNotEmpty ?? false)) {
        sanitized['created_by_name'] = existing['created_by_name'];
      }

      // Enforce local FK resilience before upsert: null out missing optional FKs
      // (e.g., partner's private linked tx) and defer child rows whose required
      // parent hasn't arrived yet (out-of-order Realtime events).
      final fkSpecs = _localFkSpecs[table];
      if (fkSpecs != null && fkSpecs.isNotEmpty) {
        for (final spec in fkSpecs) {
          final rawRef = sanitized[spec.col];
          final refId = rawRef?.toString() ?? '';
          if (refId.isEmpty) {
            if (!spec.nullable) {
              applied = false;
              return;
            }
            continue;
          }
          if (table == spec.parentTable && refId == keyStr) {
            continue;
          }
          final parentExists =
              await getRawEntityRow(spec.parentTable, refId) != null;
          if (!parentExists) {
            if (spec.nullable) {
              sanitized[spec.col] = null;
            } else {
              applied = false;
              return;
            }
          }
        }
      }

      await driftDb.upsertRow(table, keyCol, keyVal, sanitized);
      _observeRemoteUtcMs(incomingUpdatedMs);

      // Supersede strictly older conflicting local pending ops so they don't bounce back later.
      if (pendingRows.isNotEmpty) {
        for (final pr in pendingRows) {
          final opMs = (pr['updated_at_ms'] as num?)?.toInt() ?? 0;
          if (incomingUpdatedMs > opMs) {
            await driftDb.executeUpdate(
              'UPDATE pending_ops SET status = ?, last_error = ? WHERE op_id = ?',
              [PendingOpStatus.synced.dbValue, 'superseded_by_newer_remote', pr['op_id']],
            );
          }
        }
      }

      if (table == 'transactions' && incomingDeletedMs != null) {
        await driftDb.executeUpdate(
          'UPDATE transaction_splits SET deleted_at_ms = ?, updated_at_ms = ? WHERE transaction_id = ? AND deleted_at_ms IS NULL',
          [incomingDeletedMs, incomingUpdatedMs, keyVal],
        );
      }
      if (table == 'portfolio_holdings' && incomingDeletedMs != null) {
        await driftDb.executeUpdate(
          'UPDATE portfolio_activities SET deleted_at_ms = ?, updated_at_ms = ? WHERE holding_id = ? AND deleted_at_ms IS NULL',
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
          final resolvedOwner = (r['owner_user_id'] as String?) ?? ownerUserId;
          final resolvedCreatedBy = (r['created_by_user_id'] as String?) ?? resolvedOwner;
          final rawCreatedName = (r['created_by_name'] as String?)?.trim() ?? '';
          final resolvedCreatedName =
              rawCreatedName.isNotEmpty ? rawCreatedName : _actorDisplayName;
          final resolvedUpdatedBy = (r['updated_by_user_id'] as String?) ?? ownerUserId;
          final rawUpdatedName = (r['updated_by_name'] as String?)?.trim() ?? '';
          final resolvedUpdatedName =
              rawUpdatedName.isNotEmpty ? rawUpdatedName : _actorDisplayName;
          final resolvedMs = ((r['updated_at_ms'] as num?)?.toInt() ?? 0) > 0
              ? (r['updated_at_ms'] as num).toInt()
              : nowMs;
          await driftDb.executeUpdate(
            'UPDATE $table SET household_id = ?, owner_user_id = ?, created_by_user_id = ?, created_by_name = ?, updated_by_user_id = ?, updated_by_name = ?, updated_at_ms = ? WHERE $keyCol = ?',
            [
              householdId,
              resolvedOwner,
              resolvedCreatedBy,
              resolvedCreatedName,
              resolvedUpdatedBy,
              resolvedUpdatedName,
              resolvedMs,
              keyVal,
            ],
          );
          final updatedRow = Map<String, Object?>.from(r)
            ..['household_id'] = householdId
            ..['owner_user_id'] = resolvedOwner
            ..['created_by_user_id'] = resolvedCreatedBy
            ..['created_by_name'] = resolvedCreatedName
            ..['updated_by_user_id'] = resolvedUpdatedBy
            ..['updated_by_name'] = resolvedUpdatedName
            ..['updated_at_ms'] = resolvedMs;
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
    if (_actorDisplayName.isEmpty && settings.actorDisplayName.isNotEmpty) {
      _actorDisplayName = settings.actorDisplayName;
    }
    if (_serverClockOffsetMs == 0 && settings.serverClockOffsetMs != 0) {
      _serverClockOffsetMs = settings.serverClockOffsetMs;
    }

    // Fetch all independent tables concurrently (massive speedup over 12 sequential
    // WASM/IndexedDB worker round-trips on iPhone Safari PWA).
    final results = await Future.wait<List<Map<String, Object?>>>([
      d.queryMaps(
        'SELECT * FROM categories WHERE deleted_at_ms IS NULL ORDER BY sort_order ASC, name ASC',
      ),
      d.queryMaps(
        'SELECT * FROM cicilan_plans WHERE deleted_at_ms IS NULL ORDER BY is_paid_off ASC, next_due_date ASC',
      ),
      d.queryMaps(
        'SELECT * FROM transaction_splits WHERE deleted_at_ms IS NULL',
      ),
      d.queryMaps(
        'SELECT * FROM transactions WHERE deleted_at_ms IS NULL ORDER BY tx_date DESC, created_at DESC, updated_at_ms DESC',
      ),
      d.queryMaps(
        'SELECT * FROM recurring_rules WHERE deleted_at_ms IS NULL ORDER BY day_of_month ASC',
      ),
      d.queryMaps(
        'SELECT * FROM portfolio_holdings WHERE deleted_at_ms IS NULL ORDER BY asset_class ASC, symbol ASC',
      ),
      d.queryMaps(
        'SELECT * FROM portfolio_activities WHERE deleted_at_ms IS NULL ORDER BY activity_date DESC, created_at DESC',
      ),
      d.queryMaps(
        'SELECT * FROM pending_captures ORDER BY captured_at DESC',
      ),
      d.queryMaps(
        'SELECT * FROM reconciliation_logs WHERE deleted_at_ms IS NULL ORDER BY checked_at DESC',
      ),
      d.queryMaps(
        'SELECT * FROM monthly_closings WHERE deleted_at_ms IS NULL ORDER BY period_ym ASC',
      ),
      d.queryMaps(
        'SELECT * FROM fixed_assets WHERE deleted_at_ms IS NULL ORDER BY asset_category ASC, name ASC',
      ),
      d.queryMaps(
        'SELECT * FROM loan_payables WHERE deleted_at_ms IS NULL ORDER BY is_paid_off ASC, name ASC',
      ),
      d.queryMaps(
        'SELECT * FROM savings_goals WHERE deleted_at_ms IS NULL ORDER BY is_archived ASC, name ASC',
      ),
    ]);

    final categories = results[0].map(CategoryItem.fromMap).toList();
    final cicilans = results[1].map(CicilanPlan.fromMap).toList();

    final splitsByTx = <String, List<TransactionSplit>>{};
    for (final s in results[2]) {
      final sp = TransactionSplit.fromMap(s);
      splitsByTx.putIfAbsent(sp.transactionId, () => []).add(sp);
    }

    final transactions = results[3]
        .map(
          (r) => LedgerTransaction.fromMap(
            r,
            splitsOverride: splitsByTx[r['id'] as String] ?? const [],
          ),
        )
        .toList();

    final recurring = results[4].map(RecurringRule.fromMap).toList();
    final holdings = results[5].map(PortfolioHolding.fromMap).toList();
    final activities = results[6].map(PortfolioActivity.fromMap).toList();
    final pending = results[7].map(PendingCapture.fromMap).toList();
    final reconciliations = results[8].map(ReconciliationLog.fromMap).toList();
    final closings = results[9].map(MonthlyClosing.fromMap).toList();
    final fixedAssets = results[10].map(FixedAsset.fromMap).toList();
    final loanPayables = results[11].map(LoanPayable.fromMap).toList();
    final savingsGoals = results[12].map(SavingsGoal.fromMap).toList();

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
      fixedAssets: fixedAssets,
      loanPayables: loanPayables,
      savingsGoals: savingsGoals,
    );
  }

  /// Seeds personalized Indonesian defaults if DB is brand new.
  /// Does NOT pollute `pending_ops` with demo fixtures.
  Future<NaivesLedgerSnapshot> loadOrSeed({bool includeDemoData = false}) async {
    final existing = await loadSnapshot();
    if (existing != null) return existing;
    final rawSeed = NaivesSeedData.buildInitialSnapshot(
      clock: clock,
      includeDemoData: includeDemoData,
    );
    final seed = rawSeed.copyWith(
      settings: rawSeed.settings.copyWith(
        householdId: _householdId,
        ownerUserId: _ownerUserId,
        actorDisplayName: _actorDisplayName,
        serverClockOffsetMs: _serverClockOffsetMs,
      ),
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

    _householdId = snapshot.settings.householdId;
    _ownerUserId = snapshot.settings.ownerUserId;
    if (snapshot.settings.actorDisplayName.isNotEmpty) {
      _actorDisplayName = snapshot.settings.actorDisplayName;
    }
    final clampedOffset = SyncableTables.clampClockOffsetMs(snapshot.settings.serverClockOffsetMs);
    final offsetChanged = _serverClockOffsetMs != clampedOffset;
    _serverClockOffsetMs = clampedOffset;
    if (offsetChanged) {
      _recalibrateLastUtcMsIfAhead();
    }

    await d.transaction(() async {
      await d.executeUpdate('DELETE FROM pending_ops');
      await d.executeUpdate('DELETE FROM reconciliation_logs');
      await d.executeUpdate('DELETE FROM pending_captures');
      await d.executeUpdate('DELETE FROM transaction_splits');
      await d.executeUpdate('DELETE FROM portfolio_activities');
      await d.executeUpdate('DELETE FROM portfolio_holdings');
      await d.executeUpdate('DELETE FROM transactions');
      await d.executeUpdate('DELETE FROM recurring_rules');
      await d.executeUpdate('DELETE FROM cicilan_plans');
      await d.executeUpdate('DELETE FROM savings_goals');
      await d.executeUpdate('DELETE FROM loan_payables');
      await d.executeUpdate('DELETE FROM fixed_assets');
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

      for (final fa in snapshot.fixedAssets) {
        final stamped = fa.copyWith(
          householdId: fa.householdId ?? _householdId,
          ownerUserId: fa.ownerUserId ?? _ownerUserId,
          updatedAtMs: fa.updatedAtMs > 0 ? fa.updatedAtMs : nowMs,
        );
        await d.insertIgnoreRow('fixed_assets', stamped.toMap());
        if (recordOutbox) {
          await _enqueuePendingOp(
            entityTable: 'fixed_assets',
            entityId: stamped.id,
            opType: PendingOpType.upsert,
            payload: stamped.toMap(),
            updatedAtMs: stamped.updatedAtMs,
          );
        }
      }

      for (final lp in snapshot.loanPayables) {
        final stamped = lp.copyWith(
          householdId: lp.householdId ?? _householdId,
          ownerUserId: lp.ownerUserId ?? _ownerUserId,
          updatedAtMs: lp.updatedAtMs > 0 ? lp.updatedAtMs : nowMs,
        );
        await d.insertIgnoreRow('loan_payables', stamped.toMap());
        if (recordOutbox) {
          await _enqueuePendingOp(
            entityTable: 'loan_payables',
            entityId: stamped.id,
            opType: PendingOpType.upsert,
            payload: stamped.toMap(),
            updatedAtMs: stamped.updatedAtMs,
          );
        }
      }

      for (final sg in snapshot.savingsGoals) {
        final stamped = sg.copyWith(
          householdId: sg.householdId ?? _householdId,
          ownerUserId: sg.ownerUserId ?? _ownerUserId,
          updatedAtMs: sg.updatedAtMs > 0 ? sg.updatedAtMs : nowMs,
        );
        await d.insertIgnoreRow('savings_goals', stamped.toMap());
        if (recordOutbox) {
          await _enqueuePendingOp(
            entityTable: 'savings_goals',
            entityId: stamped.id,
            opType: PendingOpType.upsert,
            payload: stamped.toMap(),
            updatedAtMs: stamped.updatedAtMs,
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
        if (recordOutbox) {
          await _enqueuePendingOp(
            entityTable: 'reconciliation_logs',
            entityId: stamped.id,
            opType: PendingOpType.upsert,
            payload: stamped.toMap(),
            updatedAtMs: stamped.updatedAtMs,
          );
        }
      }

      for (final mc in snapshot.monthlyClosings) {
        final stamped = mc.copyWith(
          householdId: mc.householdId ?? _householdId,
          ownerUserId: mc.ownerUserId ?? _ownerUserId,
          updatedAtMs: mc.updatedAtMs > 0 ? mc.updatedAtMs : nowMs,
        );
        await d.insertIgnoreRow('monthly_closings', stamped.toMap());
        if (recordOutbox) {
          await _enqueuePendingOp(
            entityTable: 'monthly_closings',
            entityId: stamped.periodYm,
            opType: PendingOpType.upsert,
            payload: stamped.toMap(),
            updatedAtMs: stamped.updatedAtMs,
          );
        }
      }
    });
  }

  // --- SETTINGS ---
  Future<void> saveSettings(NaivesSettings settings) async {
    final nowTs = clock.nowIsoTimestamp();
    _householdId = settings.householdId;
    _ownerUserId = settings.ownerUserId;
    if (settings.actorDisplayName.isNotEmpty) {
      _actorDisplayName = settings.actorDisplayName;
    }
    _serverClockOffsetMs = settings.serverClockOffsetMs;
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
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('accounts', account.id);
      final causalMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final creatorId = (existing?['created_by_user_id'] as String?) ??
          account.createdByUserId ??
          account.ownerUserId ??
          _ownerUserId;
      final creatorName = ((existing?['created_by_name'] as String?)?.trim().isNotEmpty ?? false)
          ? (existing!['created_by_name'] as String).trim()
          : (account.createdByName.trim().isNotEmpty
              ? account.createdByName.trim()
              : _actorDisplayName);
      final stamped = account.copyWith(
        householdId: (existing?['household_id'] as String?) ?? account.householdId ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? account.ownerUserId ?? _ownerUserId,
        createdByUserId: creatorId,
        createdByName: creatorName,
        updatedByUserId: _ownerUserId ?? account.updatedByUserId ?? creatorId,
        updatedByName: _actorDisplayName.isNotEmpty ? _actorDisplayName : creatorName,
        updatedAtMs: causalMs,
        clearDeletedAtMs: true,
      );
      await driftDb.upsertRow('accounts', 'id', stamped.id, stamped.toMap());
      await _enqueuePendingOp(
        entityTable: 'accounts',
        entityId: stamped.id,
        opType: PendingOpType.upsert,
        payload: stamped.toMap(),
        updatedAtMs: causalMs,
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
    final nowTs = clock.nowIsoTimestamp();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('accounts', accountId);
      final nowMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final updBy = _ownerUserId ?? (existing?['updated_by_user_id'] as String?);
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : ((existing?['updated_by_name'] as String?) ?? '');
      await driftDb.executeUpdate(
        'UPDATE accounts SET deleted_at_ms = ?, updated_at_ms = ?, updated_at = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
        [nowMs, nowMs, nowTs, updBy, updName, accountId],
      );
      await _enqueuePendingOp(
        entityTable: 'accounts',
        entityId: accountId,
        opType: PendingOpType.delete,
        payload: {'id': accountId, 'deleted_at_ms': nowMs, 'updated_at_ms': nowMs, 'updated_by_user_id': updBy, 'updated_by_name': updName},
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
    return true;
  }

  Future<void> archiveAccount(String accountId, {bool archived = true}) async {
    final nowTs = clock.nowIsoTimestamp();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('accounts', accountId);
      final nowMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final updBy = _ownerUserId ?? (existing?['updated_by_user_id'] as String?);
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : ((existing?['updated_by_name'] as String?) ?? '');
      await driftDb.executeUpdate(
        'UPDATE accounts SET is_archived = ?, updated_at = ?, updated_at_ms = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
        [archived ? 1 : 0, nowTs, nowMs, updBy, updName, accountId],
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
          'updated_by_user_id': updBy,
          'updated_by_name': updName,
        },
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
  }

  // --- CATEGORIES CRUD ---
  Future<void> upsertCategory(CategoryItem category) async {
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('categories', category.id);
      final causalMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final creatorId = (existing?['created_by_user_id'] as String?) ??
          category.createdByUserId ??
          category.ownerUserId ??
          _ownerUserId;
      final creatorName = ((existing?['created_by_name'] as String?)?.trim().isNotEmpty ?? false)
          ? (existing!['created_by_name'] as String).trim()
          : (category.createdByName.trim().isNotEmpty
              ? category.createdByName.trim()
              : _actorDisplayName);
      final stamped = category.copyWith(
        householdId: (existing?['household_id'] as String?) ?? category.householdId ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? category.ownerUserId ?? _ownerUserId,
        createdByUserId: creatorId,
        createdByName: creatorName,
        updatedByUserId: _ownerUserId ?? category.updatedByUserId ?? creatorId,
        updatedByName: _actorDisplayName.isNotEmpty ? _actorDisplayName : creatorName,
        updatedAtMs: causalMs,
        clearDeletedAtMs: true,
      );
      await driftDb.upsertRow('categories', 'id', stamped.id, stamped.toMap());
      await _enqueuePendingOp(
        entityTable: 'categories',
        entityId: stamped.id,
        opType: PendingOpType.upsert,
        payload: stamped.toMap(),
        updatedAtMs: causalMs,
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
    final splitCount = await driftDb.queryCount(
      'SELECT COUNT(*) FROM transaction_splits WHERE category_id = ? AND deleted_at_ms IS NULL',
      [categoryId],
    );
    if (count > 0 || splitCount > 0) return false;
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('categories', categoryId);
      final nowMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final updBy = _ownerUserId ?? (existing?['updated_by_user_id'] as String?);
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : ((existing?['updated_by_name'] as String?) ?? '');
      await driftDb.executeUpdate(
        'UPDATE categories SET deleted_at_ms = ?, updated_at_ms = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
        [nowMs, nowMs, updBy, updName, categoryId],
      );
      await _enqueuePendingOp(
        entityTable: 'categories',
        entityId: categoryId,
        opType: PendingOpType.delete,
        payload: {'id': categoryId, 'deleted_at_ms': nowMs, 'updated_at_ms': nowMs, 'updated_by_user_id': updBy, 'updated_by_name': updName},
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
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('transactions', tx.id);
      final causalMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final txOwnerId = (existing?['owner_user_id'] as String?) ??
          tx.ownerUserId ??
          _ownerUserId;
      final txHouseholdId = (existing?['household_id'] as String?) ??
          tx.householdId ??
          _householdId;
      final creatorId = (existing?['created_by_user_id'] as String?) ??
          tx.createdByUserId ??
          txOwnerId;
      final creatorName = ((existing?['created_by_name'] as String?)?.trim().isNotEmpty ?? false)
          ? (existing!['created_by_name'] as String).trim()
          : (tx.createdByName.trim().isNotEmpty
              ? tx.createdByName.trim()
              : _actorDisplayName);
      final updaterId = _ownerUserId ?? tx.updatedByUserId ?? creatorId;
      final updaterName =
          _actorDisplayName.isNotEmpty ? _actorDisplayName : creatorName;

      final stampedSplits = tx.splits
          .map(
            (sp) => sp.copyWith(
              householdId: sp.householdId ?? txHouseholdId,
              ownerUserId: sp.ownerUserId ?? txOwnerId,
              visibility: sp.visibility,
              createdByUserId: sp.createdByUserId ?? creatorId,
              createdByName: sp.createdByName.isNotEmpty
                  ? sp.createdByName
                  : creatorName,
              updatedByUserId: updaterId,
              updatedByName: updaterName,
              updatedAtMs: causalMs,
              clearDeletedAtMs: true,
            ),
          )
          .toList();
      final stamped = tx.copyWith(
        householdId: txHouseholdId,
        ownerUserId: txOwnerId,
        createdByUserId: creatorId,
        createdByName: creatorName,
        updatedByUserId: updaterId,
        updatedByName: updaterName,
        updatedAtMs: causalMs,
        clearDeletedAtMs: true,
        splits: stampedSplits,
      );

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
        [causalMs, causalMs, stamped.id],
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
              'deleted_at_ms': causalMs,
              'updated_at_ms': causalMs,
            },
            updatedAtMs: causalMs,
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
        updatedAtMs: causalMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  /// Soft-deletes the transaction + child splits (clearing `source_hash` so
  /// undone notification approvals can be re-approved cleanly) and queues a tombstone op.
  Future<void> deleteTransaction(String txId) async {
    final nowTs = clock.nowIsoTimestamp();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('transactions', txId);
      final nowMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final rowHh = existing?['household_id'] as String?;
      final rowOwner = existing?['owner_user_id'] as String?;
      final updBy = _ownerUserId ?? (existing?['updated_by_user_id'] as String?);
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : ((existing?['updated_by_name'] as String?) ?? '');
      await driftDb.executeUpdate(
        'UPDATE transactions SET deleted_at_ms = ?, updated_at_ms = ?, updated_at = ?, updated_by_user_id = ?, updated_by_name = ?, source_hash = NULL WHERE id = ?',
        [nowMs, nowMs, nowTs, updBy, updName, txId],
      );
      final childSplits = await driftDb.queryMaps(
        'SELECT * FROM transaction_splits WHERE transaction_id = ? AND deleted_at_ms IS NULL',
        [txId],
      );
      await driftDb.executeUpdate(
        'UPDATE transaction_splits SET deleted_at_ms = ?, updated_at_ms = ?, updated_by_user_id = ?, updated_by_name = ? WHERE transaction_id = ? AND deleted_at_ms IS NULL',
        [nowMs, nowMs, updBy, updName, txId],
      );
      await _enqueuePendingOp(
        entityTable: 'transactions',
        entityId: txId,
        opType: PendingOpType.delete,
        payload: {'id': txId, 'deleted_at_ms': nowMs, 'updated_at_ms': nowMs, 'updated_by_user_id': updBy, 'updated_by_name': updName},
        updatedAtMs: nowMs,
        householdId: rowHh ?? _householdId,
        ownerUserId: rowOwner ?? _ownerUserId,
      );
      for (final sp in childSplits) {
        final spId = sp['id'] as String?;
        if (spId == null || spId.isEmpty) continue;
        await _enqueuePendingOp(
          entityTable: 'transaction_splits',
          entityId: spId,
          opType: PendingOpType.delete,
          payload: {
            ...sp,
            'deleted_at_ms': nowMs,
            'updated_at_ms': nowMs,
            'updated_by_user_id': updBy,
            'updated_by_name': updName,
          },
          updatedAtMs: nowMs,
          householdId: (sp['household_id'] as String?) ?? rowHh ?? _householdId,
          ownerUserId: (sp['owner_user_id'] as String?) ?? rowOwner ?? _ownerUserId,
        );
      }
    });
  }

  /// Imports a CSV batch respecting active `source_hash` uniqueness.
  /// Returns number of newly inserted rows.
  Future<int> insertTransactionsDeduped(List<LedgerTransaction> batch) async {
    var inserted = 0;
    await driftDb.transaction(() async {
      for (final tx in batch) {
        final nowMs = _nowUtcMs();
        final ownerId = tx.ownerUserId ?? _ownerUserId;
        final cName =
            tx.createdByName.isNotEmpty ? tx.createdByName : _actorDisplayName;
        final stampedSplits = tx.splits
            .map(
              (sp) => sp.copyWith(
                householdId: sp.householdId ?? _householdId,
                ownerUserId: sp.ownerUserId ?? ownerId,
                createdByUserId: sp.createdByUserId ?? ownerId,
                createdByName: sp.createdByName.isNotEmpty
                    ? sp.createdByName
                    : cName,
                updatedByUserId: _ownerUserId ?? ownerId,
                updatedByName: _actorDisplayName.isNotEmpty ? _actorDisplayName : cName,
                updatedAtMs: nowMs,
              ),
            )
            .toList();
        final stamped = tx.copyWith(
          householdId: tx.householdId ?? _householdId,
          ownerUserId: ownerId,
          createdByUserId: tx.createdByUserId ?? ownerId,
          createdByName: cName,
          updatedByUserId: _ownerUserId ?? ownerId,
          updatedByName: _actorDisplayName.isNotEmpty ? _actorDisplayName : cName,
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
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('cicilan_plans', plan.id);
      final causalMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final creatorId = (existing?['created_by_user_id'] as String?) ??
          plan.createdByUserId ??
          plan.ownerUserId ??
          _ownerUserId;
      final creatorName = ((existing?['created_by_name'] as String?)?.trim().isNotEmpty ?? false)
          ? (existing!['created_by_name'] as String).trim()
          : (plan.createdByName.trim().isNotEmpty
              ? plan.createdByName.trim()
              : _actorDisplayName);
      final stamped = plan.copyWith(
        householdId: (existing?['household_id'] as String?) ?? plan.householdId ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? plan.ownerUserId ?? _ownerUserId,
        createdByUserId: creatorId,
        createdByName: creatorName,
        updatedByUserId: _ownerUserId ?? plan.updatedByUserId ?? creatorId,
        updatedByName: _actorDisplayName.isNotEmpty ? _actorDisplayName : creatorName,
        updatedAtMs: causalMs,
        clearDeletedAtMs: true,
      );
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
        updatedAtMs: causalMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  Future<void> deleteCicilan(String planId) async {
    final nowTs = clock.nowIsoTimestamp();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('cicilan_plans', planId);
      final nowMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final updBy = _ownerUserId ?? (existing?['updated_by_user_id'] as String?);
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : ((existing?['updated_by_name'] as String?) ?? '');
      await driftDb.executeUpdate(
        'UPDATE cicilan_plans SET deleted_at_ms = ?, updated_at_ms = ?, updated_at = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
        [nowMs, nowMs, nowTs, updBy, updName, planId],
      );
      await _enqueuePendingOp(
        entityTable: 'cicilan_plans',
        entityId: planId,
        opType: PendingOpType.delete,
        payload: {'id': planId, 'deleted_at_ms': nowMs, 'updated_at_ms': nowMs, 'updated_by_user_id': updBy, 'updated_by_name': updName},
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

      final nowMs = _nextCausalUtcMs(plan.updatedAtMs);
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
        ownerUserId: _ownerUserId ?? plan.ownerUserId,
        visibility: plan.visibility,
        createdByUserId: _ownerUserId ?? plan.ownerUserId,
        createdByName: _actorDisplayName,
        updatedByUserId: _ownerUserId ?? plan.ownerUserId,
        updatedByName: _actorDisplayName,
        updatedAtMs: nowMs,
      );

      final updatedPlan = plan.copyWith(
        paidMonths: nextNo,
        isPaidOff: isNowPaidOff,
        updatedAt: nowTs,
        updatedByUserId: _ownerUserId ?? plan.updatedByUserId,
        updatedByName: _actorDisplayName.isNotEmpty
            ? _actorDisplayName
            : plan.updatedByName,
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
    LedgerTransaction? deletedTx;

    await driftDb.transaction(() async {
      final rows = await driftDb.queryMaps(
        'SELECT * FROM cicilan_plans WHERE id = ? AND deleted_at_ms IS NULL',
        [cicilanId],
      );
      if (rows.isEmpty) return;
      final plan = CicilanPlan.fromMap(rows.first);
      if (plan.paidMonths <= 0) return;

      final nowMs = _nextCausalUtcMs(plan.updatedAtMs);
      final targetNo = plan.paidMonths;
      final linkedRows = await driftDb.queryMaps(
        'SELECT * FROM transactions WHERE linked_cicilan_id = ? AND installment_no = ? AND deleted_at_ms IS NULL LIMIT 1',
        [plan.id, targetNo],
      );
      final updBy = _ownerUserId ?? plan.updatedByUserId;
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : plan.updatedByName;
      if (linkedRows.isNotEmpty) {
        deletedTx = LedgerTransaction.fromMap(linkedRows.first);
        await driftDb.executeUpdate(
          'UPDATE transactions SET deleted_at_ms = ?, updated_at_ms = ?, updated_at = ?, updated_by_user_id = ?, updated_by_name = ?, source_hash = NULL WHERE id = ?',
          [nowMs, nowMs, nowTs, updBy, updName, deletedTx!.id],
        );
        await _enqueuePendingOp(
          entityTable: 'transactions',
          entityId: deletedTx!.id,
          opType: PendingOpType.delete,
          payload: {
            'id': deletedTx!.id,
            'deleted_at_ms': nowMs,
            'updated_at_ms': nowMs,
            'updated_by_user_id': updBy,
            'updated_by_name': updName,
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
        updatedByUserId: updBy,
        updatedByName: updName,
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

      final nowMs = _nextCausalUtcMs(plan.updatedAtMs);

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
        ownerUserId: _ownerUserId ?? plan.ownerUserId,
        visibility: plan.visibility,
        createdByUserId: _ownerUserId ?? plan.ownerUserId,
        createdByName: _actorDisplayName,
        updatedByUserId: _ownerUserId ?? plan.ownerUserId,
        updatedByName: _actorDisplayName,
        updatedAtMs: nowMs,
      );
      final updatedPlan = plan.copyWith(
        paidMonths: plan.totalMonths,
        isPaidOff: true,
        updatedAt: nowTs,
        updatedByUserId: _ownerUserId ?? plan.updatedByUserId,
        updatedByName: _actorDisplayName.isNotEmpty
            ? _actorDisplayName
            : plan.updatedByName,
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
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('recurring_rules', rule.id);
      final causalMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final creatorId = (existing?['created_by_user_id'] as String?) ??
          rule.createdByUserId ??
          rule.ownerUserId ??
          _ownerUserId;
      final creatorName = ((existing?['created_by_name'] as String?)?.trim().isNotEmpty ?? false)
          ? (existing!['created_by_name'] as String).trim()
          : (rule.createdByName.trim().isNotEmpty
              ? rule.createdByName.trim()
              : _actorDisplayName);
      final stamped = rule.copyWith(
        householdId: (existing?['household_id'] as String?) ?? rule.householdId ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? rule.ownerUserId ?? _ownerUserId,
        createdByUserId: creatorId,
        createdByName: creatorName,
        updatedByUserId: _ownerUserId ?? rule.updatedByUserId ?? creatorId,
        updatedByName: _actorDisplayName.isNotEmpty ? _actorDisplayName : creatorName,
        updatedAtMs: causalMs,
        clearDeletedAtMs: true,
      );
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
        updatedAtMs: causalMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  Future<void> deleteRecurringRule(String ruleId) async {
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('recurring_rules', ruleId);
      final nowMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final updBy = _ownerUserId ?? (existing?['updated_by_user_id'] as String?);
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : ((existing?['updated_by_name'] as String?) ?? '');
      await driftDb.executeUpdate(
        'UPDATE recurring_rules SET deleted_at_ms = ?, updated_at_ms = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
        [nowMs, nowMs, updBy, updName, ruleId],
      );
      await _enqueuePendingOp(
        entityTable: 'recurring_rules',
        entityId: ruleId,
        opType: PendingOpType.delete,
        payload: {'id': ruleId, 'deleted_at_ms': nowMs, 'updated_at_ms': nowMs, 'updated_by_user_id': updBy, 'updated_by_name': updName},
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
  }

  Future<List<LedgerTransaction>> postDueRecurringRules(
    String periodYm, {
    Set<String>? onlyRuleIds,
  }) async {
    final nowTs = clock.nowIsoTimestamp();
    final posted = <LedgerTransaction>[];

    await driftDb.transaction(() async {
      final rows = await driftDb.queryMaps(
        'SELECT * FROM recurring_rules WHERE is_active = 1 AND deleted_at_ms IS NULL AND (last_posted_ym IS NULL OR last_posted_ym != ?)',
        [periodYm],
      );
      for (final r in rows) {
        final rule = RecurringRule.fromMap(r);
        if (_isForeignOwned(rule.ownerUserId)) continue;
        if (onlyRuleIds != null && !onlyRuleIds.contains(rule.id)) {
          continue;
        }
        final nowMs = _nextCausalUtcMs(rule.updatedAtMs);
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
          ownerUserId: _ownerUserId ?? rule.ownerUserId,
          visibility: rule.visibility,
          createdByUserId: _ownerUserId ?? rule.ownerUserId,
          createdByName: _actorDisplayName,
          updatedByUserId: _ownerUserId ?? rule.ownerUserId,
          updatedByName: _actorDisplayName,
          updatedAtMs: nowMs,
        );
        final updatedRule = rule.copyWith(
          lastPostedYm: periodYm,
          updatedByUserId: _ownerUserId ?? rule.updatedByUserId,
          updatedByName: _actorDisplayName.isNotEmpty
              ? _actorDisplayName
              : rule.updatedByName,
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
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('portfolio_holdings', holding.id);
      final causalMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final creatorId = (existing?['created_by_user_id'] as String?) ??
          holding.createdByUserId ??
          holding.ownerUserId ??
          _ownerUserId;
      final creatorName = ((existing?['created_by_name'] as String?)?.trim().isNotEmpty ?? false)
          ? (existing!['created_by_name'] as String).trim()
          : (holding.createdByName.trim().isNotEmpty
              ? holding.createdByName.trim()
              : _actorDisplayName);
      final stamped = holding.copyWith(
        householdId: (existing?['household_id'] as String?) ?? holding.householdId ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? holding.ownerUserId ?? _ownerUserId,
        createdByUserId: creatorId,
        createdByName: creatorName,
        updatedByUserId: _ownerUserId ?? holding.updatedByUserId ?? creatorId,
        updatedByName: _actorDisplayName.isNotEmpty ? _actorDisplayName : creatorName,
        updatedAtMs: causalMs,
        clearDeletedAtMs: true,
      );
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
        updatedAtMs: causalMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  Future<void> deleteHolding(String holdingId) async {
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('portfolio_holdings', holdingId);
      final nowMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final updBy = _ownerUserId ?? (existing?['updated_by_user_id'] as String?);
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : ((existing?['updated_by_name'] as String?) ?? '');
      await driftDb.executeUpdate(
        'UPDATE portfolio_holdings SET deleted_at_ms = ?, updated_at_ms = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
        [nowMs, nowMs, updBy, updName, holdingId],
      );
      await _enqueuePendingOp(
        entityTable: 'portfolio_holdings',
        entityId: holdingId,
        opType: PendingOpType.delete,
        payload: {
          'id': holdingId,
          'deleted_at_ms': nowMs,
          'updated_at_ms': nowMs,
          'updated_by_user_id': updBy,
          'updated_by_name': updName,
        },
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );

      // Fix P6: cascade soft-delete tombstones + outbox delete ops to child activities.
      final childActs = await driftDb.queryMaps(
        'SELECT * FROM portfolio_activities WHERE holding_id = ? AND deleted_at_ms IS NULL',
        [holdingId],
      );
      for (final actRow in childActs) {
        final actId = actRow['id'] as String;
        final actMs = _nextCausalUtcMs(
          math.max(nowMs, (actRow['updated_at_ms'] as num?)?.toInt() ?? 0),
        );
        await driftDb.executeUpdate(
          'UPDATE portfolio_activities SET deleted_at_ms = ?, updated_at_ms = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
          [actMs, actMs, updBy, updName, actId],
        );
        await _enqueuePendingOp(
          entityTable: 'portfolio_activities',
          entityId: actId,
          opType: PendingOpType.delete,
          payload: {
            'id': actId,
            'holding_id': holdingId,
            'deleted_at_ms': actMs,
            'updated_at_ms': actMs,
            'updated_by_user_id': updBy,
            'updated_by_name': updName,
          },
          updatedAtMs: actMs,
          householdId: (actRow['household_id'] as String?) ??
              (existing?['household_id'] as String?) ??
              _householdId,
          ownerUserId: (actRow['owner_user_id'] as String?) ??
              (existing?['owner_user_id'] as String?) ??
              _ownerUserId,
        );
        final linkedTxId = actRow['linked_tx_id'] as String?;
        if (linkedTxId != null && linkedTxId.isNotEmpty) {
          await _softDeleteLinkedTxInTxn(linkedTxId);
        }
      }
    });
  }

  Future<void> insertPortfolioActivity(PortfolioActivity activity) async {
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('portfolio_activities', activity.id);
      final causalMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final creatorId = (existing?['created_by_user_id'] as String?) ??
          activity.createdByUserId ??
          activity.ownerUserId ??
          _ownerUserId;
      final creatorName = ((existing?['created_by_name'] as String?)?.trim().isNotEmpty ?? false)
          ? (existing!['created_by_name'] as String).trim()
          : (activity.createdByName.trim().isNotEmpty
              ? activity.createdByName.trim()
              : _actorDisplayName);
      final stamped = activity.copyWith(
        householdId: (existing?['household_id'] as String?) ?? activity.householdId ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? activity.ownerUserId ?? _ownerUserId,
        createdByUserId: creatorId,
        createdByName: creatorName,
        updatedByUserId: _ownerUserId ?? activity.updatedByUserId ?? creatorId,
        updatedByName: _actorDisplayName.isNotEmpty ? _actorDisplayName : creatorName,
        updatedAtMs: causalMs,
        clearDeletedAtMs: true,
      );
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
        updatedAtMs: causalMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  /// Atomically inserts or updates a portfolio activity, optionally synthesizes a
  /// baseline opening `BUY` if the holding has zero prior activities (preventing
  /// legacy position loss), optionally syncs the linked RDN cash account, and
  /// deterministically replays the parent holding in ONE DB transaction.
  Future<PortfolioActivity> recordPortfolioActivityAndUpdateHolding({
    required PortfolioActivity activity,
    required int liveUsdIdr,
    bool syncRdnCash = false,
    String? rdnAccountId,
  }) async {
    final nowTs = clock.nowIsoTimestamp();
    final todayIso = clock.todayIso();
    late PortfolioActivity savedAct;

    await driftDb.transaction(() async {
      final existingAct =
          await getRawEntityRow('portfolio_activities', activity.id);
      final hRows = await driftDb.queryMaps(
        'SELECT * FROM portfolio_holdings WHERE id = ? AND deleted_at_ms IS NULL LIMIT 1',
        [activity.holdingId],
      );
      final h = hRows.isNotEmpty ? PortfolioHolding.fromMap(hRows.first) : null;

      // Legacy migration guardrail: if adding the FIRST activity to a pre-existing
      // holding with quantity > 0, synthesize one baseline opening BUY so prior
      // shares and frozen cost basis remain exact (Rp 0 diff).
      if (h != null &&
          existingAct == null &&
          h.quantity > 0 &&
          activity.id != 'opening_${h.id}') {
        final priorActs = await driftDb.queryMaps(
          'SELECT id FROM portfolio_activities WHERE holding_id = ? AND deleted_at_ms IS NULL LIMIT 1',
          [h.id],
        );
        if (priorActs.isEmpty) {
          final openingDate = activity.activityDate.compareTo('2020-01-01') > 0
              ? (h.updatedAt.length >= 10 &&
                      h.updatedAt.substring(0, 10).compareTo(activity.activityDate) <= 0
                  ? h.updatedAt.substring(0, 10)
                  : activity.activityDate)
              : '2020-01-01';
          final opening = PortfolioReplayEngine.synthesizeOpeningBuy(
            h,
            fallbackDateIso: openingDate,
            createdAtIso: '2020-01-01T00:00:00+07:00',
          );
          final openMs = _nextCausalUtcMs(h.updatedAtMs);
          final openStamped = opening.copyWith(
            householdId: h.householdId ?? _householdId,
            ownerUserId: h.ownerUserId ?? _ownerUserId,
            createdByUserId: h.createdByUserId ?? _ownerUserId,
            createdByName: h.createdByName.isNotEmpty
                ? h.createdByName
                : _actorDisplayName,
            updatedByUserId: _ownerUserId ?? h.updatedByUserId,
            updatedByName: _actorDisplayName.isNotEmpty
                ? _actorDisplayName
                : h.createdByName,
            updatedAtMs: openMs,
            clearDeletedAtMs: true,
          );
          await driftDb.upsertRow(
            'portfolio_activities',
            'id',
            openStamped.id,
            openStamped.toMap(),
          );
          await _enqueuePendingOp(
            entityTable: 'portfolio_activities',
            entityId: openStamped.id,
            opType: PendingOpType.upsert,
            payload: openStamped.toMap(),
            updatedAtMs: openMs,
            householdId: openStamped.householdId,
            ownerUserId: openStamped.ownerUserId,
          );
        }
      }

      // Optional atomic RDN cash leg.
      var linkedTxId = activity.linkedTxId ??
          (existingAct?['linked_tx_id'] as String?);
      final targetRdnId = rdnAccountId ?? h?.rdnAccountId;
      LedgerTransaction? builtRdnTx;
      final wantsRdnLeg = syncRdnCash &&
          h != null &&
          targetRdnId != null &&
          targetRdnId.isNotEmpty &&
          activity.activityType != PortfolioActivityType.split;
      if (wantsRdnLeg) {
        builtRdnTx = await _buildRdnCashTransaction(
          holding: h,
          activity: activity,
          rdnAccountId: targetRdnId,
          existingTxId: linkedTxId,
          liveUsdIdr: liveUsdIdr,
          nowTs: nowTs,
        );
        if (builtRdnTx != null) {
          final rdnTx = builtRdnTx;
          final existingTx = await getRawEntityRow('transactions', rdnTx.id);
          final txMs = _nextCausalUtcMs(
            (existingTx?['updated_at_ms'] as num?)?.toInt(),
          );
          final txStamped = rdnTx.copyWith(
            householdId:
                (existingTx?['household_id'] as String?) ?? h.householdId ?? _householdId,
            ownerUserId:
                (existingTx?['owner_user_id'] as String?) ?? h.ownerUserId ?? _ownerUserId,
            createdByUserId:
                (existingTx?['created_by_user_id'] as String?) ?? _ownerUserId,
            createdByName:
                ((existingTx?['created_by_name'] as String?)?.trim().isNotEmpty ?? false)
                    ? (existingTx!['created_by_name'] as String).trim()
                    : _actorDisplayName,
            updatedByUserId: _ownerUserId ?? rdnTx.updatedByUserId,
            updatedByName: _actorDisplayName.isNotEmpty
                ? _actorDisplayName
                : rdnTx.createdByName,
            updatedAtMs: txMs,
            clearDeletedAtMs: true,
          );
          await driftDb.upsertRow('transactions', 'id', txStamped.id, txStamped.toDbMap());
          await _enqueuePendingOp(
            entityTable: 'transactions',
            entityId: txStamped.id,
            opType: PendingOpType.upsert,
            payload: txStamped.toJsonMap(),
            updatedAtMs: txMs,
            householdId: txStamped.householdId,
            ownerUserId: txStamped.ownerUserId,
          );
          linkedTxId = txStamped.id;
        }
      }
      if (existingAct != null &&
          linkedTxId != null &&
          linkedTxId.isNotEmpty &&
          (!syncRdnCash ||
              activity.activityType == PortfolioActivityType.split ||
              builtRdnTx == null)) {
        // User unchecked RDN sync, converted to SPLIT, or leg became 0 — soft-delete old RDN leg.
        await _softDeleteLinkedTxInTxn(linkedTxId);
        linkedTxId = null;
      }

      final actMs = _nextCausalUtcMs(
        (existingAct?['updated_at_ms'] as num?)?.toInt(),
      );
      savedAct = activity.copyWith(
        linkedTxId: linkedTxId,
        clearLinkedTxId: linkedTxId == null,
        householdId:
            (existingAct?['household_id'] as String?) ?? activity.householdId ?? _householdId,
        ownerUserId:
            (existingAct?['owner_user_id'] as String?) ?? activity.ownerUserId ?? _ownerUserId,
        createdByUserId:
            (existingAct?['created_by_user_id'] as String?) ??
                activity.createdByUserId ??
                _ownerUserId,
        createdByName:
            ((existingAct?['created_by_name'] as String?)?.trim().isNotEmpty ?? false)
                ? (existingAct!['created_by_name'] as String).trim()
                : (activity.createdByName.trim().isNotEmpty
                    ? activity.createdByName.trim()
                    : _actorDisplayName),
        updatedByUserId: _ownerUserId ?? activity.updatedByUserId,
        updatedByName: _actorDisplayName.isNotEmpty
            ? _actorDisplayName
            : activity.createdByName,
        updatedAtMs: actMs,
        clearDeletedAtMs: true,
      );
      await driftDb.upsertRow(
        'portfolio_activities',
        'id',
        savedAct.id,
        savedAct.toMap(),
      );
      await _enqueuePendingOp(
        entityTable: 'portfolio_activities',
        entityId: savedAct.id,
        opType: PendingOpType.upsert,
        payload: savedAct.toMap(),
        updatedAtMs: actMs,
        householdId: savedAct.householdId,
        ownerUserId: savedAct.ownerUserId,
      );

      if (h != null) {
        await _replayAndPersistHoldingInTxn(
          holding: h,
          liveUsdIdr: liveUsdIdr,
          asOfDateIso: todayIso,
          nowTs: nowTs,
          minCausalMs: actMs,
          overrideRdnAccountId: (syncRdnCash && targetRdnId != null && targetRdnId.isNotEmpty)
              ? targetRdnId
              : null,
        );
      }
    });

    return savedAct;
  }

  Future<void> _replayAndPersistHoldingInTxn({
    required PortfolioHolding holding,
    required int liveUsdIdr,
    required String asOfDateIso,
    required String nowTs,
    required int minCausalMs,
    String? overrideRdnAccountId,
  }) async {
    final acts = (await driftDb.queryMaps(
      'SELECT * FROM portfolio_activities WHERE holding_id = ? AND deleted_at_ms IS NULL',
      [holding.id],
    ))
        .map(PortfolioActivity.fromMap)
        .toList();
    final replay = PortfolioReplayEngine.replayHolding(
      holding: holding,
      allActivities: acts,
      liveUsdIdr: liveUsdIdr,
      asOfDateIso: asOfDateIso,
    );
    final holdingMs = _nextCausalUtcMs(math.max(holding.updatedAtMs, minCausalMs));
    final updatedHolding = holding.copyWith(
      quantity: replay.quantity,
      avgCostNative: replay.avgCostNative,
      tradeFxRate: replay.tradeFxRate,
      rdnAccountId: overrideRdnAccountId ?? holding.rdnAccountId,
      updatedAt: nowTs,
      updatedByUserId: _ownerUserId ?? holding.updatedByUserId,
      updatedByName: _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : holding.updatedByName,
      updatedAtMs: holdingMs,
    );
    await driftDb.upsertRow(
      'portfolio_holdings',
      'id',
      updatedHolding.id,
      updatedHolding.toMap(),
    );
    await _enqueuePendingOp(
      entityTable: 'portfolio_holdings',
      entityId: updatedHolding.id,
      opType: PendingOpType.upsert,
      payload: updatedHolding.toMap(),
      updatedAtMs: holdingMs,
      householdId: updatedHolding.householdId,
      ownerUserId: updatedHolding.ownerUserId,
    );
  }

  Future<String> _resolveExistingCategoryIdInTxn(String preferred, String fallback) async {
    final hit = await getRawEntityRow('categories', preferred);
    if (hit != null && hit['deleted_at_ms'] == null) return preferred;
    final fb = await getRawEntityRow('categories', fallback);
    if (fb != null && fb['deleted_at_ms'] == null) return fallback;
    final any = await driftDb.queryMaps(
      'SELECT id FROM categories WHERE deleted_at_ms IS NULL LIMIT 1',
    );
    return any.isNotEmpty ? (any.first['id'] as String) : preferred;
  }

  Future<LedgerTransaction?> _buildRdnCashTransaction({
    required PortfolioHolding holding,
    required PortfolioActivity activity,
    required String rdnAccountId,
    String? existingTxId,
    required int liveUsdIdr,
    required String nowTs,
  }) async {
    final fx = holding.currency == Currency.usd
        ? (activity.fxRate > 0 ? activity.fxRate : liveUsdIdr)
        : 1;
    final txId = (existingTxId != null && existingTxId.isNotEmpty)
        ? existingTxId
        : UuidV7.generate();
    final grossNative = activity.quantity > 0
        ? activity.quantity * activity.unitPriceNative
        : activity.unitPriceNative;
    final feeIdr = (activity.feeNative * fx).round();
    final taxIdr = (activity.taxNative * fx).round();
    final grossIdr = (grossNative * fx).round();

    switch (activity.activityType) {
      case PortfolioActivityType.buy:
        final totalFeeTax = feeIdr + taxIdr;
        if (grossIdr <= 0 && totalFeeTax <= 0) return null;
        final catId = await _resolveExistingCategoryIdInTxn('transfer', 'fees');
        return LedgerTransaction(
          id: txId,
          txDate: activity.activityDate,
          txType: TxType.assetPurchase,
          accountId: rdnAccountId,
          amountIdr: grossIdr > 0 ? grossIdr : totalFeeTax,
          feeIdr: grossIdr > 0 ? totalFeeTax : 0,
          categoryId: catId,
          merchant: 'BUY ${holding.symbol}',
          note: activity.note.isNotEmpty
              ? activity.note
              : 'Portfolio buy ${activity.quantity} ${holding.symbol}',
          refNo: 'RDN_PORTFOLIO_BUY_${activity.id}',
          source: TxSource.manual,
          createdAt: nowTs,
          updatedAt: nowTs,
          visibility: holding.visibility,
        );
      case PortfolioActivityType.sell:
        final netProceedsIdr = math.max(0, grossIdr - feeIdr - taxIdr);
        if (netProceedsIdr <= 0) return null;
        final catId = await _resolveExistingCategoryIdInTxn('transfer', 'income');
        // Uses RECON_POS_ prefix + '[+]' note so reconciliationSignedDeltaIdr is ALWAYS +netProceedsIdr.
        return LedgerTransaction(
          id: txId,
          txDate: activity.activityDate,
          txType: TxType.reconciliationAdj,
          accountId: rdnAccountId,
          amountIdr: netProceedsIdr,
          feeIdr: 0,
          categoryId: catId,
          merchant: 'SELL ${holding.symbol}',
          note: '[+] Trade proceeds (${activity.quantity} ${holding.symbol})${activity.note.isNotEmpty ? ' • ${activity.note}' : ''}',
          refNo: 'RECON_POS_PORTFOLIO_SELL_${activity.id}',
          isUntraced: false,
          source: TxSource.manual,
          createdAt: nowTs,
          updatedAt: nowTs,
          visibility: holding.visibility,
        );
      case PortfolioActivityType.dividend:
        final netDivIdr = math.max(0, grossIdr - feeIdr - taxIdr);
        if (netDivIdr <= 0) return null;
        final catId = await _resolveExistingCategoryIdInTxn('income', 'transfer');
        return LedgerTransaction(
          id: txId,
          txDate: activity.activityDate,
          txType: TxType.dividend,
          accountId: rdnAccountId,
          amountIdr: netDivIdr,
          feeIdr: 0,
          categoryId: catId,
          merchant: 'DIV ${holding.symbol}',
          note: activity.note.isNotEmpty
              ? activity.note
              : 'Dividend/coupon ${holding.symbol} (net of tax/fee)',
          refNo: 'RDN_PORTFOLIO_DIV_${activity.id}',
          source: TxSource.manual,
          createdAt: nowTs,
          updatedAt: nowTs,
          visibility: holding.visibility,
        );
      case PortfolioActivityType.fee:
      case PortfolioActivityType.tax:
        final amt = activity.activityType == PortfolioActivityType.fee
            ? (activity.feeNative > 0 ? (activity.feeNative * fx).round() : grossIdr)
            : (activity.taxNative > 0 ? (activity.taxNative * fx).round() : grossIdr);
        if (amt <= 0) return null;
        final catId = await _resolveExistingCategoryIdInTxn('fees', 'transfer');
        return LedgerTransaction(
          id: txId,
          txDate: activity.activityDate,
          txType: TxType.assetPurchase,
          accountId: rdnAccountId,
          amountIdr: amt,
          feeIdr: 0,
          categoryId: catId,
          merchant: '${activity.activityType.dbValue} ${holding.symbol}',
          note: activity.note,
          refNo: 'RDN_PORTFOLIO_${activity.activityType.dbValue}_${activity.id}',
          source: TxSource.manual,
          createdAt: nowTs,
          updatedAt: nowTs,
          visibility: holding.visibility,
        );
      case PortfolioActivityType.split:
        return null;
    }
  }

  Future<void> _softDeleteLinkedTxInTxn(String txId) async {
    final existing = await getRawEntityRow('transactions', txId);
    if (existing == null || existing['deleted_at_ms'] != null) return;
    final txMs = _nextCausalUtcMs((existing['updated_at_ms'] as num?)?.toInt());
    final updBy = _ownerUserId ?? (existing['updated_by_user_id'] as String?);
    final updName = _actorDisplayName.isNotEmpty
        ? _actorDisplayName
        : ((existing['updated_by_name'] as String?) ?? '');
    await driftDb.executeUpdate(
      'UPDATE transactions SET deleted_at_ms = ?, updated_at_ms = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
      [txMs, txMs, updBy, updName, txId],
    );
    await _enqueuePendingOp(
      entityTable: 'transactions',
      entityId: txId,
      opType: PendingOpType.delete,
      payload: {
        'id': txId,
        'deleted_at_ms': txMs,
        'updated_at_ms': txMs,
        'updated_by_user_id': updBy,
        'updated_by_name': updName,
      },
      updatedAtMs: txMs,
      householdId: (existing['household_id'] as String?) ?? _householdId,
      ownerUserId: (existing['owner_user_id'] as String?) ?? _ownerUserId,
    );
  }

  Future<void> deletePortfolioActivity(String activityId) async {
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('portfolio_activities', activityId);
      final nowMs = _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final updBy = _ownerUserId ?? (existing?['updated_by_user_id'] as String?);
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : ((existing?['updated_by_name'] as String?) ?? '');
      await driftDb.executeUpdate(
        'UPDATE portfolio_activities SET deleted_at_ms = ?, updated_at_ms = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
        [nowMs, nowMs, updBy, updName, activityId],
      );
      await _enqueuePendingOp(
        entityTable: 'portfolio_activities',
        entityId: activityId,
        opType: PendingOpType.delete,
        payload: {
          'id': activityId,
          'deleted_at_ms': nowMs,
          'updated_at_ms': nowMs,
          'updated_by_user_id': updBy,
          'updated_by_name': updName,
        },
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
  }

  /// Soft-deletes a trade activity (plus its linked RDN transaction if any)
  /// and atomically replays the parent holding deterministically.
  Future<void> deletePortfolioActivityAndReplay({
    required String activityId,
    required int liveUsdIdr,
  }) async {
    final nowTs = clock.nowIsoTimestamp();
    final todayIso = clock.todayIso();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('portfolio_activities', activityId);
      if (existing == null) return;
      final holdingId = existing['holding_id'] as String?;
      final linkedTxId = existing['linked_tx_id'] as String?;
      final nowMs = _nextCausalUtcMs((existing['updated_at_ms'] as num?)?.toInt());
      final updBy = _ownerUserId ?? (existing['updated_by_user_id'] as String?);
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : ((existing['updated_by_name'] as String?) ?? '');

      await driftDb.executeUpdate(
        'UPDATE portfolio_activities SET deleted_at_ms = ?, updated_at_ms = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
        [nowMs, nowMs, updBy, updName, activityId],
      );
      await _enqueuePendingOp(
        entityTable: 'portfolio_activities',
        entityId: activityId,
        opType: PendingOpType.delete,
        payload: {
          'id': activityId,
          'holding_id': holdingId,
          'deleted_at_ms': nowMs,
          'updated_at_ms': nowMs,
          'updated_by_user_id': updBy,
          'updated_by_name': updName,
        },
        updatedAtMs: nowMs,
        householdId: (existing['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing['owner_user_id'] as String?) ?? _ownerUserId,
      );

      if (linkedTxId != null && linkedTxId.isNotEmpty) {
        await _softDeleteLinkedTxInTxn(linkedTxId);
      }

      if (holdingId != null && holdingId.isNotEmpty) {
        final hRows = await driftDb.queryMaps(
          'SELECT * FROM portfolio_holdings WHERE id = ? AND deleted_at_ms IS NULL LIMIT 1',
          [holdingId],
        );
        if (hRows.isNotEmpty) {
          final h = PortfolioHolding.fromMap(hRows.first);
          await _replayAndPersistHoldingInTxn(
            holding: h,
            liveUsdIdr: liveUsdIdr,
            asOfDateIso: todayIso,
            nowTs: nowTs,
            minCausalMs: nowMs,
          );
        }
      }
    });
  }

  /// Batch-updates live market prices and stamps `last_price_updated_at` in ONE atomic transaction.
  Future<int> batchUpdateHoldingPrices({
    required Map<String, double> pricesByHoldingId,
    required String asOfDateIso,
  }) async {
    if (pricesByHoldingId.isEmpty) return 0;
    final nowTs = clock.nowIsoTimestamp();
    var updatedCount = 0;

    await driftDb.transaction(() async {
      for (final entry in pricesByHoldingId.entries) {
        if (entry.value < 0 || !entry.value.isFinite) continue;
        final existing = await getRawEntityRow('portfolio_holdings', entry.key);
        if (existing == null || existing['deleted_at_ms'] != null) continue;
        final h = PortfolioHolding.fromMap(existing);
        if (_isForeignOwned(h.ownerUserId)) continue;
        final causalMs = _nextCausalUtcMs(h.updatedAtMs);
        final updated = h.copyWith(
          currentPriceNative: entry.value,
          lastPriceUpdatedAt: asOfDateIso,
          updatedAt: nowTs,
          updatedByUserId: _ownerUserId ?? h.updatedByUserId,
          updatedByName: _actorDisplayName.isNotEmpty
              ? _actorDisplayName
              : h.updatedByName,
          updatedAtMs: causalMs,
        );
        await driftDb.upsertRow(
          'portfolio_holdings',
          'id',
          updated.id,
          updated.toMap(),
        );
        await _enqueuePendingOp(
          entityTable: 'portfolio_holdings',
          entityId: updated.id,
          opType: PendingOpType.upsert,
          payload: updated.toMap(),
          updatedAtMs: causalMs,
          householdId: updated.householdId,
          ownerUserId: updated.ownerUserId,
        );
        updatedCount++;
      }
    });

    return updatedCount;
  }

  // --- RECONCILIATION CHECKPOINT & AUDITED DRIFT PLUG ---
  Future<LedgerTransaction?> recordReconciliation({
    required Account account,
    required int bookBalanceIdr,
    required int actualBalanceIdr,
    String note = '',
  }) async {
    final nowTs = clock.nowIsoTimestamp();
    final nowMs = _nextCausalUtcMs(account.updatedAtMs);
    final today = clock.todayIso();
    final drift = actualBalanceIdr - bookBalanceIdr;
    LedgerTransaction? adjTx;

    await driftDb.transaction(() async {
      final updBy = _ownerUserId ?? account.updatedByUserId ?? account.ownerUserId;
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : account.updatedByName;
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
          ownerUserId: _ownerUserId ?? account.ownerUserId,
          visibility: account.visibility,
          createdByUserId: _ownerUserId ?? account.ownerUserId,
          createdByName: _actorDisplayName,
          updatedByUserId: _ownerUserId ?? account.ownerUserId,
          updatedByName: _actorDisplayName,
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
        updatedByUserId: updBy,
        updatedByName: updName,
      );
      await driftDb.executeUpdate(
        'UPDATE accounts SET last_reconciled_at = ?, last_reconciled_balance_idr = ?, updated_at = ?, updated_at_ms = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
        [today, actualBalanceIdr, nowTs, nowMs, updBy, updName, account.id],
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
        ownerUserId: _ownerUserId ?? account.ownerUserId,
        visibility: account.visibility,
        createdByUserId: _ownerUserId ?? account.ownerUserId,
        createdByName: _actorDisplayName,
        updatedByUserId: _ownerUserId ?? account.ownerUserId,
        updatedByName: _actorDisplayName,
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
      final safeAccId = (await driftDb.queryCount(
                'SELECT COUNT(*) FROM accounts WHERE id = ? AND deleted_at_ms IS NULL',
                [alert.suggestedAccountId],
              ) >
              0)
          ? alert.suggestedAccountId
          : null;
      final safeCatId = (await driftDb.queryCount(
                'SELECT COUNT(*) FROM categories WHERE id = ? AND deleted_at_ms IS NULL',
                [alert.suggestedCategoryId],
              ) >
              0)
          ? alert.suggestedCategoryId
          : null;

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
          suggestedAccountId: safeAccId,
          suggestedCategoryId: safeCatId,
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

      var accId = pc.suggestedAccountId ?? 'cc_bri';
      final accExists = await driftDb.queryCount(
        'SELECT COUNT(*) FROM accounts WHERE id = ? AND deleted_at_ms IS NULL',
        [accId],
      );
      if (accExists == 0) {
        final fallbackAcc = await driftDb.queryMaps(
          "SELECT id FROM accounts WHERE deleted_at_ms IS NULL AND is_archived = 0 AND account_type != 'fixed_asset' ORDER BY sort_order ASC LIMIT 1",
        );
        if (fallbackAcc.isEmpty) return;
        accId = fallbackAcc.first['id'] as String;
      }

      var catId = pc.suggestedCategoryId ?? 'meals';
      final catExists = await driftDb.queryCount(
        'SELECT COUNT(*) FROM categories WHERE id = ? AND deleted_at_ms IS NULL',
        [catId],
      );
      if (catExists == 0) {
        final fallbackCat = await driftDb.queryMaps(
          "SELECT id FROM categories WHERE deleted_at_ms IS NULL AND is_archived = 0 AND category_group = 'expense' ORDER BY sort_order ASC LIMIT 1",
        );
        if (fallbackCat.isEmpty) return;
        catId = fallbackCat.first['id'] as String;
      }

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
        createdByUserId: _ownerUserId,
        createdByName: _actorDisplayName,
        updatedByUserId: _ownerUserId,
        updatedByName: _actorDisplayName,
        updatedAtMs: nowMs,
      );

      final changes = await driftDb.insertIgnoreRow('transactions', tx.toDbMap());
      if (changes > 0) {
        await driftDb.executeUpdate(
          'UPDATE pending_captures SET status = ? WHERE id = ?',
          [PendingCaptureStatus.approved.dbValue, pc.id],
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
        createdTx = tx;
      } else {
        // Duplicate active source_hash already exists in ledger — mark dismissed so
        // the user does not see a ghost approval or get stuck with a duplicate alert.
        await driftDb.executeUpdate(
          'UPDATE pending_captures SET status = ? WHERE id = ?',
          [PendingCaptureStatus.approved.dbValue, pc.id],
        );
      }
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
  Future<void> _syncLockStateForPeriod({
    required String periodYm,
    required bool locked,
    required int nowMs,
    required String nowTs,
  }) async {
    final lockVal = locked ? 1 : 0;
    final me = _ownerUserId?.trim();
    final hasSignedInOwner = me != null && me.isNotEmpty;
    final affected = await driftDb.queryMaps(
      hasSignedInOwner
          ? "SELECT * FROM transactions WHERE tx_date LIKE ? AND deleted_at_ms IS NULL AND is_locked != ? AND (owner_user_id IS NULL OR owner_user_id = '' OR owner_user_id = ?)"
          : 'SELECT * FROM transactions WHERE tx_date LIKE ? AND deleted_at_ms IS NULL AND is_locked != ?',
      hasSignedInOwner ? ['$periodYm%', lockVal, me] : ['$periodYm%', lockVal],
    );
    if (affected.isEmpty) return;
    await driftDb.executeUpdate(
      hasSignedInOwner
          ? "UPDATE transactions SET is_locked = ?, updated_at = ?, updated_at_ms = ?, updated_by_user_id = COALESCE(?, updated_by_user_id), updated_by_name = CASE WHEN ? != '' THEN ? ELSE updated_by_name END WHERE tx_date LIKE ? AND deleted_at_ms IS NULL AND is_locked != ? AND (owner_user_id IS NULL OR owner_user_id = '' OR owner_user_id = ?)"
          : "UPDATE transactions SET is_locked = ?, updated_at = ?, updated_at_ms = ?, updated_by_user_id = COALESCE(?, updated_by_user_id), updated_by_name = CASE WHEN ? != '' THEN ? ELSE updated_by_name END WHERE tx_date LIKE ? AND deleted_at_ms IS NULL AND is_locked != ?",
      [
        lockVal,
        nowTs,
        nowMs,
        _ownerUserId,
        _actorDisplayName,
        _actorDisplayName,
        '$periodYm%',
        lockVal,
        if (hasSignedInOwner) me,
      ],
    );
    for (final row in affected) {
      final updatedPayload = Map<String, Object?>.from(row)
        ..['is_locked'] = lockVal
        ..['updated_at'] = nowTs
        ..['updated_at_ms'] = nowMs;
      if (_ownerUserId != null) {
        updatedPayload['updated_by_user_id'] = _ownerUserId;
      }
      if (_actorDisplayName.isNotEmpty) {
        updatedPayload['updated_by_name'] = _actorDisplayName;
      }
      await _enqueuePendingOp(
        entityTable: 'transactions',
        entityId: row['id'] as String,
        opType: PendingOpType.upsert,
        payload: updatedPayload,
        updatedAtMs: nowMs,
        householdId: (row['household_id'] as String?) ?? _householdId,
        ownerUserId: (row['owner_user_id'] as String?) ?? _ownerUserId,
      );
    }
  }

  Future<void> saveMonthlyClosing(MonthlyClosing closing) async {
    final nowMs = _nowUtcMs();
    final nowTs = clock.nowIsoTimestamp();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('monthly_closings', closing.periodYm);
      final creatorId = (existing?['created_by_user_id'] as String?) ??
          closing.createdByUserId ??
          _ownerUserId;
      final creatorName = ((existing?['created_by_name'] as String?)?.trim().isNotEmpty ?? false)
          ? (existing!['created_by_name'] as String).trim()
          : (closing.createdByName.trim().isNotEmpty
              ? closing.createdByName.trim()
              : _actorDisplayName);
      final stamped = closing.copyWith(
        householdId: (existing?['household_id'] as String?) ?? closing.householdId ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? closing.ownerUserId ?? _ownerUserId,
        createdByUserId: creatorId,
        createdByName: creatorName,
        updatedByUserId: _ownerUserId ?? creatorId,
        updatedByName: _actorDisplayName.isNotEmpty ? _actorDisplayName : creatorName,
        updatedAtMs: nowMs,
        clearDeletedAtMs: true,
      );
      await driftDb.upsertRow(
        'monthly_closings',
        'period_ym',
        stamped.periodYm,
        stamped.toMap(),
      );
      await _syncLockStateForPeriod(
        periodYm: stamped.periodYm,
        locked: stamped.isLocked,
        nowMs: nowMs,
        nowTs: nowTs,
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
    final nowTs = clock.nowIsoTimestamp();
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('monthly_closings', periodYm);
      if (existing == null) return;
      final nowMs = _nextCausalUtcMs((existing['updated_at_ms'] as num?)?.toInt());
      await driftDb.executeUpdate(
        "UPDATE monthly_closings SET is_locked = ?, updated_at_ms = ?, updated_by_user_id = COALESCE(?, updated_by_user_id), updated_by_name = CASE WHEN ? != '' THEN ? ELSE updated_by_name END WHERE period_ym = ?",
        [locked ? 1 : 0, nowMs, _ownerUserId, _actorDisplayName, _actorDisplayName, periodYm],
      );
      await _syncLockStateForPeriod(
        periodYm: periodYm,
        locked: locked,
        nowMs: nowMs,
        nowTs: nowTs,
      );
      await _enqueuePendingOp(
        entityTable: 'monthly_closings',
        entityId: periodYm,
        opType: PendingOpType.upsert,
        payload: {
          ...existing,
          'period_ym': periodYm,
          'is_locked': locked ? 1 : 0,
          'updated_at_ms': nowMs,
          if (_ownerUserId != null) 'updated_by_user_id': _ownerUserId,
          if (_actorDisplayName.isNotEmpty) 'updated_by_name': _actorDisplayName,
        },
        updatedAtMs: nowMs,
        householdId: (existing['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
  }

  // --- v5.1 POOLED CASH, FIXED ASSETS, LOAN PAYABLES & SAVINGS GOALS ---

  /// Ensures one deterministic per-user `Main Cash Pool` master account exists
  /// (`cash_pool_<sanitizedUserKey>`). Idempotent and safe to call repeatedly.
  Future<Account> ensureMainCashPoolAccount({
    String? userKey,
    String? ownerUserId,
  }) async {
    final effectiveOwner = ownerUserId ?? _ownerUserId;
    final rawKey = (userKey ?? effectiveOwner ?? 'local').trim().toLowerCase();
    final cleaned = rawKey
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final suffix = cleaned.isEmpty
        ? 'local'
        : (cleaned.length > 24 ? cleaned.substring(0, 24) : cleaned);
    final poolId = 'cash_pool_$suffix';

    const poolAnchorDate = '2020-01-01';
    final existingById = await getRawEntityRow('accounts', poolId);
    if (existingById != null && existingById['deleted_at_ms'] == null) {
      final acc = Account.fromMap(existingById);
      if (acc.openingBalanceIdr == 0 &&
          acc.openingBalanceDate.compareTo(poolAnchorDate) > 0) {
        final healed = acc.copyWith(openingBalanceDate: poolAnchorDate);
        await upsertAccount(healed);
        return healed;
      }
      return acc;
    }

    final existingMasters = await driftDb.queryMaps(
      'SELECT * FROM accounts WHERE is_pool_master = 1 AND deleted_at_ms IS NULL',
    );
    for (final row in existingMasters) {
      final rowOwner = row['owner_user_id'] as String?;
      if (effectiveOwner == null ||
          effectiveOwner.isEmpty ||
          rowOwner == null ||
          rowOwner.isEmpty ||
          rowOwner == effectiveOwner) {
        final acc = Account.fromMap(row);
        if (acc.openingBalanceIdr == 0 &&
            acc.openingBalanceDate.compareTo(poolAnchorDate) > 0) {
          final healed = acc.copyWith(openingBalanceDate: poolAnchorDate);
          await upsertAccount(healed);
          return healed;
        }
        return acc;
      }
    }

    final nowTs = clock.nowIsoTimestamp();
    final pool = Account(
      id: poolId,
      name: 'Main Cash Pool',
      institution: 'Pooled Cash',
      accountType: AccountType.cash,
      openingBalanceIdr: 0,
      openingBalanceDate: poolAnchorDate,
      ownerScope: OwnerScope.personal,
      isInCashPool: true,
      isPoolMaster: true,
      sortOrder: 0,
      createdAt: nowTs,
      updatedAt: nowTs,
      householdId: _householdId,
      ownerUserId: effectiveOwner,
      visibility: RecordVisibility.shared,
    );
    await upsertAccount(pool);
    final persisted = await getRawEntityRow('accounts', poolId);
    return persisted != null ? Account.fromMap(persisted) : pool;
  }

  Future<void> upsertFixedAsset(FixedAsset asset) async {
    await driftDb.transaction(() async {
      await _upsertFixedAssetInTx(asset);
    });
  }

  Future<FixedAsset> _upsertFixedAssetInTx(FixedAsset asset) async {
    final existing = await getRawEntityRow('fixed_assets', asset.id);
    final causalMs =
        _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
    final creatorId = (existing?['created_by_user_id'] as String?) ??
        asset.createdByUserId ??
        asset.ownerUserId ??
        _ownerUserId;
    final creatorName =
        ((existing?['created_by_name'] as String?)?.trim().isNotEmpty ?? false)
            ? (existing!['created_by_name'] as String).trim()
            : (asset.createdByName.trim().isNotEmpty
                ? asset.createdByName.trim()
                : _actorDisplayName);
    final stamped = asset.copyWith(
      householdId: (existing?['household_id'] as String?) ??
          asset.householdId ??
          _householdId,
      ownerUserId: (existing?['owner_user_id'] as String?) ??
          asset.ownerUserId ??
          _ownerUserId,
      createdByUserId: creatorId,
      createdByName: creatorName,
      updatedByUserId: _ownerUserId ?? asset.updatedByUserId ?? creatorId,
      updatedByName:
          _actorDisplayName.isNotEmpty ? _actorDisplayName : creatorName,
      updatedAtMs: causalMs,
      clearDeletedAtMs: true,
    );
    await driftDb.upsertRow('fixed_assets', 'id', stamped.id, stamped.toMap());
    await _enqueuePendingOp(
      entityTable: 'fixed_assets',
      entityId: stamped.id,
      opType: PendingOpType.upsert,
      payload: stamped.toMap(),
      updatedAtMs: causalMs,
      householdId: stamped.householdId,
      ownerUserId: stamped.ownerUserId,
    );
    return stamped;
  }

  Future<void> deleteFixedAsset(String assetId) async {
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('fixed_assets', assetId);
      final nowMs =
          _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final updBy = _ownerUserId ?? (existing?['updated_by_user_id'] as String?);
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : ((existing?['updated_by_name'] as String?) ?? '');
      await driftDb.executeUpdate(
        'UPDATE fixed_assets SET deleted_at_ms = ?, updated_at_ms = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
        [nowMs, nowMs, updBy, updName, assetId],
      );
      await _enqueuePendingOp(
        entityTable: 'fixed_assets',
        entityId: assetId,
        opType: PendingOpType.delete,
        payload: {
          'id': assetId,
          'deleted_at_ms': nowMs,
          'updated_at_ms': nowMs,
          'updated_by_user_id': updBy,
          'updated_by_name': updName,
        },
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );

      // Clear linked_asset_id on any active loans pointing to this deleted asset.
      final linkedLoans = await driftDb.queryMaps(
        'SELECT * FROM loan_payables WHERE linked_asset_id = ? AND deleted_at_ms IS NULL',
        [assetId],
      );
      for (final loanRow in linkedLoans) {
        final loan = LoanPayable.fromMap(loanRow);
        if (_isForeignOwned(loan.ownerUserId)) continue;
        final loanMs = _nextCausalUtcMs(math.max(nowMs, loan.updatedAtMs));
        final cleared = loan.copyWith(
          clearLinkedAssetId: true,
          updatedByUserId: updBy,
          updatedByName: updName,
          updatedAtMs: loanMs,
        );
        await driftDb.upsertRow(
          'loan_payables',
          'id',
          cleared.id,
          cleared.toMap(),
        );
        await _enqueuePendingOp(
          entityTable: 'loan_payables',
          entityId: cleared.id,
          opType: PendingOpType.upsert,
          payload: cleared.toMap(),
          updatedAtMs: loanMs,
          householdId: cleared.householdId,
          ownerUserId: cleared.ownerUserId,
        );
      }
    });
  }

  Future<void> upsertLoanPayable(LoanPayable loan) async {
    await driftDb.transaction(() async {
      await _upsertLoanPayableInTx(loan);
    });
  }

  Future<LoanPayable> _upsertLoanPayableInTx(LoanPayable loan) async {
    if (loan.initialPrincipalIdr <= 0) {
      throw ArgumentError('Loan initialPrincipalIdr must be > 0.');
    }
    final existing = await getRawEntityRow('loan_payables', loan.id);
    final causalMs =
        _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
    final creatorId = (existing?['created_by_user_id'] as String?) ??
        loan.createdByUserId ??
        loan.ownerUserId ??
        _ownerUserId;
    final creatorName =
        ((existing?['created_by_name'] as String?)?.trim().isNotEmpty ?? false)
            ? (existing!['created_by_name'] as String).trim()
            : (loan.createdByName.trim().isNotEmpty
                ? loan.createdByName.trim()
                : _actorDisplayName);
    final stamped = loan.copyWith(
      householdId: (existing?['household_id'] as String?) ??
          loan.householdId ??
          _householdId,
      ownerUserId: (existing?['owner_user_id'] as String?) ??
          loan.ownerUserId ??
          _ownerUserId,
      createdByUserId: creatorId,
      createdByName: creatorName,
      updatedByUserId: _ownerUserId ?? loan.updatedByUserId ?? creatorId,
      updatedByName:
          _actorDisplayName.isNotEmpty ? _actorDisplayName : creatorName,
      updatedAtMs: causalMs,
      clearDeletedAtMs: true,
    );
    await driftDb.upsertRow('loan_payables', 'id', stamped.id, stamped.toMap());
    await _enqueuePendingOp(
      entityTable: 'loan_payables',
      entityId: stamped.id,
      opType: PendingOpType.upsert,
      payload: stamped.toMap(),
      updatedAtMs: causalMs,
      householdId: stamped.householdId,
      ownerUserId: stamped.ownerUserId,
    );
    return stamped;
  }

  Future<void> deleteLoanPayable(String loanId) async {
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('loan_payables', loanId);
      final nowMs =
          _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final updBy = _ownerUserId ?? (existing?['updated_by_user_id'] as String?);
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : ((existing?['updated_by_name'] as String?) ?? '');
      await driftDb.executeUpdate(
        'UPDATE loan_payables SET deleted_at_ms = ?, updated_at_ms = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
        [nowMs, nowMs, updBy, updName, loanId],
      );
      await _enqueuePendingOp(
        entityTable: 'loan_payables',
        entityId: loanId,
        opType: PendingOpType.delete,
        payload: {
          'id': loanId,
          'deleted_at_ms': nowMs,
          'updated_at_ms': nowMs,
          'updated_by_user_id': updBy,
          'updated_by_name': updName,
        },
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
  }

  /// Atomically creates a FixedAsset using one of 3 acquisition modes:
  /// - `alreadyOwned`: adds asset only (zero cashflow impact)
  /// - `boughtCashOrCc`: adds asset + `asset_purchase` CapEx transaction
  /// - `financedWithLoan`: adds asset + linked `loan_payables` row + optional DP `asset_purchase` tx
  Future<({FixedAsset asset, LoanPayable? loan, LedgerTransaction? tx})>
      createFixedAssetWithAcquisition({
    required FixedAsset asset,
    required FixedAssetAcquisitionMode mode,
    String? paymentAccountId,
    String? paymentSourceTag,
    LoanPayable? loan,
    int downPaymentIdr = 0,
  }) async {
    if (mode == FixedAssetAcquisitionMode.boughtCashOrCc) {
      if (paymentAccountId == null || paymentAccountId.isEmpty) {
        throw ArgumentError('paymentAccountId is required for boughtCashOrCc.');
      }
      if (asset.purchasePriceIdr <= 0) {
        throw ArgumentError('purchasePriceIdr must be > 0 for boughtCashOrCc.');
      }
    } else if (mode == FixedAssetAcquisitionMode.financedWithLoan) {
      if (loan == null) {
        throw ArgumentError('loan is required for financedWithLoan.');
      }
      if (downPaymentIdr < 0) {
        throw ArgumentError('downPaymentIdr cannot be negative.');
      }
      if (downPaymentIdr > 0 &&
          (paymentAccountId == null || paymentAccountId.isEmpty)) {
        throw ArgumentError(
          'paymentAccountId is required when downPaymentIdr > 0.',
        );
      }
    }

    final nowTs = clock.nowIsoTimestamp();
    late FixedAsset savedAsset;
    LoanPayable? savedLoan;
    LedgerTransaction? savedTx;

    await driftDb.transaction(() async {
      savedAsset = await _upsertFixedAssetInTx(asset);

      if (mode == FixedAssetAcquisitionMode.boughtCashOrCc) {
        final txMs = _nextCausalUtcMs(savedAsset.updatedAtMs);
        final tx = LedgerTransaction(
          id: UuidV7.generate(timestampMs: txMs),
          txDate: savedAsset.purchaseDate,
          txType: TxType.assetPurchase,
          accountId: paymentAccountId!,
          amountIdr: savedAsset.purchasePriceIdr,
          categoryId: 'transfer',
          merchant: 'Buy ${savedAsset.name}',
          note: 'CapEx fixed asset acquisition',
          source: TxSource.manual,
          paymentSourceTag: paymentSourceTag,
          linkedAssetId: savedAsset.id,
          ownerScope: OwnerScope.personal,
          createdAt: nowTs,
          updatedAt: nowTs,
          householdId: savedAsset.householdId,
          ownerUserId: savedAsset.ownerUserId,
          visibility: savedAsset.visibility,
          createdByUserId: _ownerUserId ?? savedAsset.ownerUserId,
          createdByName: _actorDisplayName,
          updatedByUserId: _ownerUserId ?? savedAsset.ownerUserId,
          updatedByName: _actorDisplayName,
          updatedAtMs: txMs,
        );
        await driftDb.upsertRow('transactions', 'id', tx.id, tx.toDbMap());
        await _enqueuePendingOp(
          entityTable: 'transactions',
          entityId: tx.id,
          opType: PendingOpType.upsert,
          payload: tx.toJsonMap(),
          updatedAtMs: txMs,
          householdId: tx.householdId,
          ownerUserId: tx.ownerUserId,
        );
        savedTx = tx;
      } else if (mode == FixedAssetAcquisitionMode.financedWithLoan) {
        savedLoan = await _upsertLoanPayableInTx(
          loan!.copyWith(
            linkedAssetId: savedAsset.id,
            householdId: loan.householdId ?? savedAsset.householdId,
            ownerUserId: loan.ownerUserId ?? savedAsset.ownerUserId,
            visibility: loan.visibility,
          ),
        );
        if (downPaymentIdr > 0) {
          final txMs = _nextCausalUtcMs(
            math.max(savedAsset.updatedAtMs, savedLoan!.updatedAtMs),
          );
          final tx = LedgerTransaction(
            id: UuidV7.generate(timestampMs: txMs),
            txDate: savedAsset.purchaseDate,
            txType: TxType.assetPurchase,
            accountId: paymentAccountId!,
            amountIdr: downPaymentIdr,
            categoryId: 'transfer',
            merchant: 'DP ${savedAsset.name}',
            note: 'Down payment for ${savedAsset.name}',
            source: TxSource.manual,
            paymentSourceTag: paymentSourceTag,
            linkedAssetId: savedAsset.id,
            ownerScope: OwnerScope.personal,
            createdAt: nowTs,
            updatedAt: nowTs,
            householdId: savedAsset.householdId,
            ownerUserId: savedAsset.ownerUserId,
            visibility: savedAsset.visibility,
            createdByUserId: _ownerUserId ?? savedAsset.ownerUserId,
            createdByName: _actorDisplayName,
            updatedByUserId: _ownerUserId ?? savedAsset.ownerUserId,
            updatedByName: _actorDisplayName,
            updatedAtMs: txMs,
          );
          await driftDb.upsertRow('transactions', 'id', tx.id, tx.toDbMap());
          await _enqueuePendingOp(
            entityTable: 'transactions',
            entityId: tx.id,
            opType: PendingOpType.upsert,
            payload: tx.toJsonMap(),
            updatedAtMs: txMs,
            householdId: tx.householdId,
            ownerUserId: tx.ownerUserId,
          );
          savedTx = tx;
        }
      }
    });

    return (asset: savedAsset, loan: savedLoan, tx: savedTx);
  }

  /// Posts a balanced `loan_payment` transaction with explicit Principal/Interest split.
  /// Remaining loan principal is ALWAYS derived from the ledger (never cached on `loan_payables`).
  Future<LedgerTransaction> recordLoanPayment({
    required String loanId,
    required String fromAccountId,
    required int amountIdr,
    required int principalIdr,
    required int interestIdr,
    int feeIdr = 0,
    required String txDate,
    String? merchant,
    String note = '',
    String? paymentSourceTag,
    RecordVisibility? visibility,
  }) async {
    if (amountIdr <= 0 ||
        principalIdr < 0 ||
        interestIdr < 0 ||
        feeIdr < 0 ||
        principalIdr + interestIdr != amountIdr) {
      throw ArgumentError(
        'Loan payment split invalid: principalIdr ($principalIdr) + '
        'interestIdr ($interestIdr) must equal amountIdr ($amountIdr) > 0.',
      );
    }

    final nowTs = clock.nowIsoTimestamp();
    late LedgerTransaction savedTx;
    await driftDb.transaction(() async {
      final loanRow = await getRawEntityRow('loan_payables', loanId);
      if (loanRow == null || loanRow['deleted_at_ms'] != null) {
        throw StateError('Active loan_payables row not found: $loanId');
      }
      final loan = LoanPayable.fromMap(loanRow);
      final txMs = _nextCausalUtcMs(loan.updatedAtMs);
      final tx = LedgerTransaction(
        id: UuidV7.generate(timestampMs: txMs),
        txDate: txDate,
        txType: TxType.loanPayment,
        accountId: fromAccountId,
        amountIdr: amountIdr,
        feeIdr: feeIdr,
        categoryId: 'transfer',
        merchant: (merchant != null && merchant.trim().isNotEmpty)
            ? merchant.trim()
            : 'Pay ${loan.name}',
        note: note.trim(),
        source: TxSource.manual,
        paymentSourceTag: paymentSourceTag,
        linkedLoanId: loan.id,
        principalIdr: principalIdr,
        interestIdr: interestIdr,
        linkedAssetId: loan.linkedAssetId,
        ownerScope: OwnerScope.personal,
        createdAt: nowTs,
        updatedAt: nowTs,
        householdId: loan.householdId ?? _householdId,
        ownerUserId: _ownerUserId ?? loan.ownerUserId,
        visibility: visibility ?? loan.visibility,
        createdByUserId: _ownerUserId ?? loan.ownerUserId,
        createdByName: _actorDisplayName,
        updatedByUserId: _ownerUserId ?? loan.ownerUserId,
        updatedByName: _actorDisplayName,
        updatedAtMs: txMs,
      );
      await driftDb.upsertRow('transactions', 'id', tx.id, tx.toDbMap());
      await _enqueuePendingOp(
        entityTable: 'transactions',
        entityId: tx.id,
        opType: PendingOpType.upsert,
        payload: tx.toJsonMap(),
        updatedAtMs: txMs,
        householdId: tx.householdId,
        ownerUserId: tx.ownerUserId,
      );
      savedTx = tx;
    });
    return savedTx;
  }

  Future<void> upsertSavingsGoal(SavingsGoal goal) async {
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('savings_goals', goal.id);
      final causalMs =
          _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final creatorId = (existing?['created_by_user_id'] as String?) ??
          goal.createdByUserId ??
          goal.ownerUserId ??
          _ownerUserId;
      final creatorName =
          ((existing?['created_by_name'] as String?)?.trim().isNotEmpty ?? false)
              ? (existing!['created_by_name'] as String).trim()
              : (goal.createdByName.trim().isNotEmpty
                  ? goal.createdByName.trim()
                  : _actorDisplayName);
      final stamped = goal.copyWith(
        householdId: (existing?['household_id'] as String?) ??
            goal.householdId ??
            _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ??
            goal.ownerUserId ??
            _ownerUserId,
        createdByUserId: creatorId,
        createdByName: creatorName,
        updatedByUserId: _ownerUserId ?? goal.updatedByUserId ?? creatorId,
        updatedByName:
            _actorDisplayName.isNotEmpty ? _actorDisplayName : creatorName,
        updatedAtMs: causalMs,
        clearDeletedAtMs: true,
      );
      await driftDb.upsertRow(
        'savings_goals',
        'id',
        stamped.id,
        stamped.toMap(),
      );
      await _enqueuePendingOp(
        entityTable: 'savings_goals',
        entityId: stamped.id,
        opType: PendingOpType.upsert,
        payload: stamped.toMap(),
        updatedAtMs: causalMs,
        householdId: stamped.householdId,
        ownerUserId: stamped.ownerUserId,
      );
    });
  }

  Future<void> deleteSavingsGoal(String goalId) async {
    await driftDb.transaction(() async {
      final existing = await getRawEntityRow('savings_goals', goalId);
      final nowMs =
          _nextCausalUtcMs((existing?['updated_at_ms'] as num?)?.toInt());
      final updBy = _ownerUserId ?? (existing?['updated_by_user_id'] as String?);
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : ((existing?['updated_by_name'] as String?) ?? '');
      await driftDb.executeUpdate(
        'UPDATE savings_goals SET deleted_at_ms = ?, updated_at_ms = ?, updated_by_user_id = ?, updated_by_name = ? WHERE id = ?',
        [nowMs, nowMs, updBy, updName, goalId],
      );
      await _enqueuePendingOp(
        entityTable: 'savings_goals',
        entityId: goalId,
        opType: PendingOpType.delete,
        payload: {
          'id': goalId,
          'deleted_at_ms': nowMs,
          'updated_at_ms': nowMs,
          'updated_by_user_id': updBy,
          'updated_by_name': updName,
        },
        updatedAtMs: nowMs,
        householdId: (existing?['household_id'] as String?) ?? _householdId,
        ownerUserId: (existing?['owner_user_id'] as String?) ?? _ownerUserId,
      );
    });
  }

  /// Atomic 30-second Main Cash Pool checkpoint reconciliation.
  /// Stamps `last_reconciled_at` + `last_reconciled_balance_idr` across all
  /// pooled accounts in [actualBalancesByAccountId], and posts ONE audited
  /// `reconciliation_adj` drift transaction on [poolMaster] when total drift != 0.
  Future<LedgerTransaction?> recordPoolCheckpoint({
    required Account poolMaster,
    required int bookTotalPoolIdr,
    required int actualTotalPoolIdr,
    Map<String, int> actualBalancesByAccountId = const {},
    String note = '',
  }) async {
    final nowTs = clock.nowIsoTimestamp();
    final today = clock.todayIso();
    final drift = actualTotalPoolIdr - bookTotalPoolIdr;
    LedgerTransaction? adjTx;

    await driftDb.transaction(() async {
      final masterRaw = await getRawEntityRow('accounts', poolMaster.id);
      final masterMs = _nextCausalUtcMs(
        (masterRaw?['updated_at_ms'] as num?)?.toInt() ?? poolMaster.updatedAtMs,
      );
      final updBy =
          _ownerUserId ?? poolMaster.updatedByUserId ?? poolMaster.ownerUserId;
      final updName = _actorDisplayName.isNotEmpty
          ? _actorDisplayName
          : poolMaster.updatedByName;

      if (drift != 0) {
        final isPos = drift > 0;
        final tx = LedgerTransaction(
          id: UuidV7.generate(timestampMs: masterMs),
          txDate: today,
          txType: TxType.reconciliationAdj,
          accountId: poolMaster.id,
          amountIdr: drift.abs(),
          categoryId: 'reconcile',
          merchant: 'Pool Checkpoint Drift',
          note: '${isPos ? '[+]' : '[-]'} ${note.isEmpty ? '30s pooled cash checkpoint' : note}'
              .trim(),
          refNo: isPos ? 'RECON_POS_POOL' : 'RECON_NEG_POOL',
          source: TxSource.reconciliation,
          isUntraced: true,
          isReconciled: true,
          createdAt: nowTs,
          updatedAt: nowTs,
          householdId: poolMaster.householdId ?? _householdId,
          ownerUserId: _ownerUserId ?? poolMaster.ownerUserId,
          visibility: poolMaster.visibility,
          createdByUserId: _ownerUserId ?? poolMaster.ownerUserId,
          createdByName: _actorDisplayName,
          updatedByUserId: _ownerUserId ?? poolMaster.ownerUserId,
          updatedByName: _actorDisplayName,
          updatedAtMs: masterMs,
        );
        await driftDb.insertIgnoreRow('transactions', tx.toDbMap());
        await _enqueuePendingOp(
          entityTable: 'transactions',
          entityId: tx.id,
          opType: PendingOpType.upsert,
          payload: tx.toJsonMap(),
          updatedAtMs: masterMs,
          householdId: tx.householdId,
          ownerUserId: tx.ownerUserId,
        );
        adjTx = tx;
      }

      // Stamp last reconciled checkpoint on every pooled account included in the check.
      final targetIds = <String>{
        poolMaster.id,
        ...actualBalancesByAccountId.keys,
      };
      for (final accId in targetIds) {
        final raw = await getRawEntityRow('accounts', accId);
        if (raw == null || raw['deleted_at_ms'] != null) continue;
        final acc = Account.fromMap(raw);
        if (_isForeignOwned(acc.ownerUserId)) continue;
        final accMs = _nextCausalUtcMs(acc.updatedAtMs);
        final stampBal = actualBalancesByAccountId.containsKey(accId)
            ? actualBalancesByAccountId[accId]
            : (accId == poolMaster.id ? actualTotalPoolIdr : acc.lastReconciledBalanceIdr);
        final updatedAcc = acc.copyWith(
          lastReconciledAt: today,
          lastReconciledBalanceIdr: stampBal,
          updatedAt: nowTs,
          updatedAtMs: accMs,
          updatedByUserId: _ownerUserId ?? acc.updatedByUserId ?? acc.ownerUserId,
          updatedByName:
              _actorDisplayName.isNotEmpty ? _actorDisplayName : acc.updatedByName,
        );
        await driftDb.upsertRow('accounts', 'id', accId, updatedAcc.toMap());
        await _enqueuePendingOp(
          entityTable: 'accounts',
          entityId: accId,
          opType: PendingOpType.upsert,
          payload: updatedAcc.toMap(),
          updatedAtMs: accMs,
          householdId: updatedAcc.householdId,
          ownerUserId: updatedAcc.ownerUserId,
        );
      }

      final rlog = ReconciliationLog(
        id: UuidV7.generate(timestampMs: masterMs),
        accountId: poolMaster.id,
        checkedAt: nowTs,
        bookBalanceIdr: bookTotalPoolIdr,
        actualBalanceIdr: actualTotalPoolIdr,
        driftIdr: drift,
        adjustmentTxId: adjTx?.id,
        note: note.isEmpty ? '30s pooled cash checkpoint' : note,
        householdId: poolMaster.householdId ?? _householdId,
        ownerUserId: _ownerUserId ?? poolMaster.ownerUserId,
        visibility: poolMaster.visibility,
        createdByUserId: _ownerUserId ?? poolMaster.ownerUserId,
        createdByName: _actorDisplayName,
        updatedByUserId: updBy,
        updatedByName: updName,
        updatedAtMs: masterMs,
      );
      await driftDb.upsertRow('reconciliation_logs', 'id', rlog.id, rlog.toMap());
      await _enqueuePendingOp(
        entityTable: 'reconciliation_logs',
        entityId: rlog.id,
        opType: PendingOpType.upsert,
        payload: rlog.toMap(),
        updatedAtMs: masterMs,
        householdId: rlog.householdId,
        ownerUserId: rlog.ownerUserId,
      );
    });

    return adjTx;
  }
}

