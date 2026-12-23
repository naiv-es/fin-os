import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../domain/models.dart';
import '../../domain/sync_rules.dart';
import '../naives_repository.dart';
import 'sync_remote_gateway.dart';

enum SyncEngineState {
  offlineUnconfigured,
  signedOut,
  needsHousehold,
  idle,
  syncing,
  error,
}

/// Offline-first Supabase Household Sync Engine (Sub-Phase 4B):
/// - Idempotently flushes `pending_ops` in strict `created_at_ms ASC, op_id ASC` FIFO order.
/// - Subscribes to Supabase Realtime `PostgresChanges` scoped by `household_id`.
/// - Forces an immediate delta pull on `AppLifecycleState.resumed` (critical for iOS Safari PWA).
/// - Merges incoming remote rows & tombstones via deterministic LWW + client RLS defense-in-depth
///   without enqueueing echo ops.
class SyncEngine {
  SyncEngine({
    required this.repository,
    required this.gateway,
    this.onLocalDataChanged,
    this.onStateChanged,
    this.autoJoinDefaultHousehold = false,
    this.defaultIdentity,
  });

  final NaivesRepository repository;
  final HouseholdSyncGateway gateway;
  final Future<void> Function()? onLocalDataChanged;
  final VoidCallback? onStateChanged;
  final bool autoJoinDefaultHousehold;
  final HouseholdIdentity? defaultIdentity;

  SyncEngineState _state = SyncEngineState.offlineUnconfigured;
  String? _lastError;
  int _lastSyncedMs = 0;
  int _lifecycleResumedCount = 0;
  bool _syncInProgress = false;
  Timer? _debouncePushTimer;
  StreamSubscription<RemoteChangeEvent>? _realtimeSub;

  SyncEngineState get state => _state;
  String? get lastError => _lastError;
  int get lastSyncedMs => _lastSyncedMs;
  int get lifecycleResumedCount => _lifecycleResumedCount;
  HouseholdSession? get session => gateway.currentSession;
  bool get isConfigured => gateway.isConfigured;
  bool get isRealtimeSubscribed => _realtimeSub != null;

  void _setState(SyncEngineState next, {String? error}) {
    _state = next;
    _lastError = error;
    onStateChanged?.call();
  }

  /// Restores any existing Supabase session on boot, auto-joins the shared
  /// household when enabled, subscribes to Realtime, and runs an initial delta sync.
  Future<void> init() async {
    if (!gateway.isConfigured) {
      _setState(SyncEngineState.offlineUnconfigured);
      return;
    }

    final restored = await gateway.restoreSession();
    if (restored == null) {
      _setState(SyncEngineState.signedOut);
      return;
    }

    await _bindSession(restored, runInitialSync: true);
  }

  Future<void> _bindSession(
    HouseholdSession s, {
    required bool runInitialSync,
  }) async {
    var activeSession = s;
    final snap = await repository.loadSnapshot();
    final curSettings = snap?.settings ?? const NaivesSettings();
    _lastSyncedMs = curSettings.lastSyncMs;

    if (!activeSession.hasHousehold && autoJoinDefaultHousehold) {
      final id = defaultIdentity ?? HouseholdIdentity.vianAndroid;
      activeSession = await gateway.ensureDefaultHousehold(
        displayName: id.selfName,
        preferredRole: id.preferredRole,
      );
      _lastSyncedMs = 0;
      await repository.saveSettings(curSettings.copyWith(lastSyncMs: 0));
    }

    if (!activeSession.hasHousehold) {
      repository.setSyncIdentity(
        householdId: null,
        ownerUserId: activeSession.userId,
      );
      await repository.saveSettings(
        curSettings.copyWith(
          ownerUserId: activeSession.userId,
          clearHouseholdId: true,
        ),
      );
      _setState(SyncEngineState.needsHousehold);
      return;
    }

    final hhId = activeSession.householdId!;
    repository.setSyncIdentity(
      householdId: hhId,
      ownerUserId: activeSession.userId,
    );
    await repository.saveSettings(
      curSettings.copyWith(
        householdId: hhId,
        ownerUserId: activeSession.userId,
        householdSyncEnabled: true,
      ),
    );

    // Check remote PKs when joining with cursor=0 so a second device's offline
    // default seed rows never overwrite live data already stored in Supabase.
    final skipIdsByTable = <String, Set<String>>{};
    if (_lastSyncedMs == 0) {
      try {
        for (final table in SyncableTables.ordered) {
          final keyCol = SyncableTables.primaryKeyColumn(table);
          final remoteRows = await gateway.fetchDeltaRows(
            table: table,
            householdId: hhId,
            sinceMs: 0,
          );
          if (remoteRows.isNotEmpty) {
            skipIdsByTable[table] = {
              for (final r in remoteRows)
                if (r[keyCol] != null) r[keyCol].toString(),
            };
          }
        }
      } catch (e) {
        debugPrint('Initial remote PK probe skipped: $e');
      }
    }

    await repository.adoptUnassignedRecords(
      householdId: hhId,
      ownerUserId: activeSession.userId,
      skipIdsByTable: skipIdsByTable,
    );

    startRealtime();
    _setState(SyncEngineState.idle);

    if (runInitialSync) {
      await syncNow(reason: 'session_bind');
    }
  }

  // --- HOUSEHOLD ONBOARDING FLOWS ---
  Future<HouseholdSession> signIn({
    required String email,
    required String password,
  }) async {
    final s = await gateway.signInWithPassword(
      email: email,
      password: password,
    );
    await _bindSession(s, runInitialSync: s.hasHousehold || autoJoinDefaultHousehold);
    return gateway.currentSession ?? s;
  }

  Future<HouseholdSession> signUp({
    required String email,
    required String password,
    String displayName = '',
  }) async {
    final s = await gateway.signUpWithPassword(
      email: email,
      password: password,
      displayName: displayName,
    );
    await _bindSession(s, runInitialSync: s.hasHousehold || autoJoinDefaultHousehold);
    return gateway.currentSession ?? s;
  }

  Future<HouseholdSession> ensureDefaultHousehold({
    String? displayName,
    String? preferredRole,
  }) async {
    final id = defaultIdentity ?? HouseholdIdentity.vianAndroid;
    final s = await gateway.ensureDefaultHousehold(
      displayName: displayName ?? id.selfName,
      preferredRole: preferredRole ?? id.preferredRole,
    );
    // Reset cursor so joining member pulls full shared household history.
    final snap = await repository.loadSnapshot();
    if (snap != null) {
      await repository.saveSettings(snap.settings.copyWith(lastSyncMs: 0));
    }
    _lastSyncedMs = 0;
    await _bindSession(s, runInitialSync: true);
    return gateway.currentSession ?? s;
  }

  Future<HouseholdSession> createHousehold({
    required String name,
    String displayName = '',
  }) async {
    final s = await gateway.createHousehold(
      name: name,
      displayName: displayName,
    );
    await _bindSession(s, runInitialSync: true);
    return s;
  }

  Future<HouseholdInviteResult> generatePartnerInvite({
    int ttlMinutes = 15,
  }) async {
    final s = gateway.currentSession;
    if (s == null || !s.hasHousehold) {
      throw StateError('Create or join a household first.');
    }
    return gateway.generateInviteCode(
      householdId: s.householdId!,
      ttlMinutes: ttlMinutes,
    );
  }

  Future<HouseholdSession> joinHouseholdByCode({
    required String code,
    String displayName = '',
  }) async {
    final s = await gateway.joinHouseholdByCode(
      code: code,
      displayName: displayName,
    );
    // Reset cursor to 0 so the joining partner pulls the entire household baseline.
    final snap = await repository.loadSnapshot();
    if (snap != null) {
      await repository.saveSettings(snap.settings.copyWith(lastSyncMs: 0));
    }
    _lastSyncedMs = 0;
    await _bindSession(s, runInitialSync: true);
    return s;
  }

  Future<void> signOut() async {
    await stopRealtime();
    await gateway.signOut();
    repository.setSyncIdentity(householdId: null, ownerUserId: null);
    final snap = await repository.loadSnapshot();
    if (snap != null) {
      await repository.saveSettings(
        snap.settings.copyWith(
          clearHouseholdId: true,
          clearOwnerUserId: true,
          householdSyncEnabled: false,
          lastSyncMs: 0,
        ),
      );
    }
    _lastSyncedMs = 0;
    _setState(
      gateway.isConfigured
          ? SyncEngineState.signedOut
          : SyncEngineState.offlineUnconfigured,
    );
  }

  // --- REALTIME & LIFECYCLE HOOKS ---
  void startRealtime() {
    final s = gateway.currentSession;
    if (!gateway.isConfigured || s == null || !s.hasHousehold) return;
    _realtimeSub?.cancel();
    _realtimeSub = gateway
        .subscribeHouseholdChanges(householdId: s.householdId!)
        .listen(
      (event) async {
        await handleRealtimeEvent(event);
      },
      onError: (Object err) {
        debugPrint('Realtime channel error: $err');
      },
    );
  }

  Future<void> stopRealtime() async {
    _debouncePushTimer?.cancel();
    _debouncePushTimer = null;
    await _realtimeSub?.cancel();
    _realtimeSub = null;
  }

  /// Applies a single Supabase Realtime `PostgresChanges` event via LWW + RLS check.
  /// Returns `true` if local Drift state changed.
  Future<bool> handleRealtimeEvent(RemoteChangeEvent event) async {
    final s = gateway.currentSession;
    if (s == null || !s.hasHousehold) return false;
    final localRow = SyncableTables.fromPostgresRow(event.table, event.row);
    final applied = await repository.applyRemoteRowWithLww(
      table: event.table,
      row: localRow,
      viewerHouseholdId: s.householdId!,
      viewerUserId: s.userId,
    );
    if (applied) {
      final ts = (localRow['updated_at_ms'] as num?)?.toInt() ?? 0;
      if (ts > _lastSyncedMs) {
        await _persistSyncCursor(ts);
      }
      await onLocalDataChanged?.call();
      onStateChanged?.call();
    }
    return applied;
  }

  /// Debounced background push triggered after local CRUD mutations.
  void schedulePush() {
    final s = gateway.currentSession;
    if (!gateway.isConfigured || s == null || !s.hasHousehold) return;
    _debouncePushTimer?.cancel();
    _debouncePushTimer = Timer(const Duration(milliseconds: 350), () {
      flushPendingOps();
    });
  }

  /// Forces an immediate outbox flush + delta pull whenever the app returns
  /// to foreground (`AppLifecycleState.resumed`) — critical for iOS Safari PWA
  /// where background WebSockets are suspended by iOS.
  Future<SyncRunReport> onAppResumed() async {
    _lifecycleResumedCount++;
    final s = gateway.currentSession;
    if (!gateway.isConfigured || s == null || !s.hasHousehold) {
      return const SyncRunReport.skipped('not_signed_in');
    }
    // Re-attach Realtime in case Safari suspended the WebSocket while backgrounded.
    startRealtime();
    return syncNow(reason: 'lifecycle_resumed');
  }

  /// Runs one complete bidirectional sync: FIFO outbox flush -> FK-ordered delta pull.
  Future<SyncRunReport> syncNow({String reason = 'manual'}) async {
    final s = gateway.currentSession;
    if (!gateway.isConfigured) {
      return const SyncRunReport.skipped('unconfigured');
    }
    if (s == null || !s.hasHousehold) {
      return const SyncRunReport.skipped('no_household');
    }
    if (_syncInProgress) {
      return const SyncRunReport.skipped('already_syncing');
    }

    _syncInProgress = true;
    _setState(SyncEngineState.syncing);
    var pushed = 0;
    var failed = 0;
    var pulled = 0;
    var applied = 0;
    var skipped = 0;
    String? errMsg;

    try {
      final pushRes = await flushPendingOps();
      pushed = pushRes.pushed;
      failed = pushRes.failed;
      errMsg = pushRes.lastError;

      final pullRes = await pullDelta();
      pulled = pullRes.pulled;
      applied = pullRes.applied;
      skipped = pullRes.skipped;

      _setState(
        failed > 0 ? SyncEngineState.error : SyncEngineState.idle,
        error: errMsg,
      );
    } catch (e) {
      errMsg = e.toString();
      _setState(SyncEngineState.error, error: errMsg);
    } finally {
      _syncInProgress = false;
    }

    return SyncRunReport(
      pushedOps: pushed,
      failedOps: failed,
      pulledRows: pulled,
      appliedRows: applied,
      skippedByLwwOrRls: skipped,
      reason: reason,
      errorMessage: errMsg,
    );
  }

  /// Flushes `pending_ops` idempotently in FK-safe topological order
  /// (and strict `created_at_ms ASC, op_id ASC` FIFO order within each table).
  /// Auto-heals missing remote FK parents on `23503` by pushing them from local SQLite first.
  Future<({int pushed, int failed, String? lastError})> flushPendingOps() async {
    final s = gateway.currentSession;
    if (!gateway.isConfigured || s == null || !s.hasHousehold) {
      return (pushed: 0, failed: 0, lastError: null);
    }

    var pushed = 0;
    var failed = 0;
    String? lastErr;

    final rawOps = await repository.loadFlushablePendingOps();
    if (rawOps.isEmpty) {
      return (pushed: 0, failed: 0, lastError: null);
    }

    // Sort by FK table dependency rank first, then FIFO within each table.
    // For `accounts`, put parent funding banks (`default_funding_account_id == null`) before CCs.
    final ops = await _sortOpsForFkOrder(rawOps);

    for (final op in ops) {
      if (!SyncableTables.isKnown(op.entityTable)) {
        await repository.markPendingOpStatus(op.opId, PendingOpStatus.synced);
        continue;
      }

      await repository.markPendingOpStatus(op.opId, PendingOpStatus.inFlight);
      Map<String, Object?> mergedLocal = const {};
      try {
        final decoded =
            Map<String, Object?>.from(jsonDecode(op.payloadJson) as Map);

        // Hydrate full row from local DB (including tombstones) so partial
        // delete/archive payloads always carry all NOT NULL Postgres columns.
        final fullLocal = await repository.getRawEntityRow(
          op.entityTable,
          op.entityId,
        );
        if (op.opType == PendingOpType.delete && fullLocal == null) {
          // Local row was purged completely; skip so a partial delete never wedges the queue.
          await repository.markPendingOpStatus(op.opId, PendingOpStatus.synced);
          continue;
        }
        mergedLocal = <String, Object?>{
          ...?fullLocal,
          ...decoded,
        };
        mergedLocal['household_id'] = s.householdId!;
        final rawOwner = (mergedLocal['owner_user_id'] as String?)?.trim();
        mergedLocal['owner_user_id'] =
            (rawOwner != null && rawOwner.isNotEmpty) ? rawOwner : s.userId;
        mergedLocal['visibility'] =
            (mergedLocal['visibility'] as String?) ?? 'shared';
        mergedLocal['updated_at_ms'] = op.updatedAtMs;
        if (op.opType == PendingOpType.delete) {
          mergedLocal['deleted_at_ms'] =
              mergedLocal['deleted_at_ms'] ?? op.updatedAtMs;
        }

        final status = await _upsertWithRecovery(
          table: op.entityTable,
          localRow: mergedLocal,
          session: s,
          visitedFkKeys: <String>{},
        );
        if (status == _UpsertOutcome.duplicateSkipped) {
          await repository.markPendingOpStatus(op.opId, PendingOpStatus.synced);
          pushed++;
          continue;
        }

        // When flushing a transaction, also flush any child splits idempotently.
        if (op.entityTable == 'transactions') {
          final rawSplits = decoded['splits'];
          if (rawSplits is List) {
            for (final rawSp in rawSplits) {
              if (rawSp is Map) {
                final spLocal = Map<String, Object?>.from(rawSp);
                spLocal['household_id'] = s.householdId!;
                final spOwner = (spLocal['owner_user_id'] as String?)?.trim();
                spLocal['owner_user_id'] =
                    (spOwner != null && spOwner.isNotEmpty) ? spOwner : s.userId;
                spLocal['visibility'] =
                    (spLocal['visibility'] as String?) ?? 'shared';
                spLocal['updated_at_ms'] = op.updatedAtMs;
                if (op.opType == PendingOpType.delete) {
                  spLocal['deleted_at_ms'] = op.updatedAtMs;
                }
                await _upsertWithRecovery(
                  table: 'transaction_splits',
                  localRow: spLocal,
                  session: s,
                  visitedFkKeys: <String>{},
                );
              }
            }
          }
        }

        await repository.markPendingOpStatus(op.opId, PendingOpStatus.synced);
        pushed++;
      } catch (e) {
        failed++;
        final vis = mergedLocal['visibility'] ?? 'shared';
        lastErr =
            '[table=${op.entityTable}, id=${op.entityId}, vis=$vis] $e';
        await repository.markPendingOpStatus(
          op.opId,
          PendingOpStatus.failed,
          lastError: lastErr,
          incrementRetry: true,
        );
        // Stop draining on first unresolved failure to preserve ordering.
        break;
      }
    }

    await repository.deleteSyncedOps();
    return (pushed: pushed, failed: failed, lastError: lastErr);
  }

  /// FK parent specs: `(columnName, parentTable, isNullable)`.
  /// Mirrors every foreign key in `docs/SUPABASE_HOUSEHOLD_V4.sql`.
  static const Map<String, List<({String col, String parentTable, bool nullable})>>
      _fkParentsByTable = {
    'accounts': [
      (col: 'default_funding_account_id', parentTable: 'accounts', nullable: true),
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
    ],
    'transaction_splits': [
      (col: 'transaction_id', parentTable: 'transactions', nullable: false),
      (col: 'account_id', parentTable: 'accounts', nullable: false),
    ],
    'recurring_rules': [
      (col: 'category_id', parentTable: 'categories', nullable: false),
      (col: 'account_id', parentTable: 'accounts', nullable: false),
      (col: 'to_account_id', parentTable: 'accounts', nullable: true),
    ],
    'portfolio_activities': [
      (col: 'holding_id', parentTable: 'portfolio_holdings', nullable: false),
    ],
    'reconciliation_logs': [
      (col: 'account_id', parentTable: 'accounts', nullable: false),
      (col: 'adjustment_tx_id', parentTable: 'transactions', nullable: true),
    ],
  };

  Future<List<PendingOp>> _sortOpsForFkOrder(List<PendingOp> ops) async {
    final tableRank = <String, int>{
      for (var i = 0; i < SyncableTables.ordered.length; i++)
        SyncableTables.ordered[i]: i,
    };

    // Determine whether each account op references another funding account.
    final accountHasFundingParent = <String, bool>{};
    for (final op in ops) {
      if (op.entityTable != 'accounts') continue;
      String? fundingId;
      try {
        final decoded = jsonDecode(op.payloadJson) as Map;
        fundingId = decoded['default_funding_account_id'] as String?;
      } catch (_) {}
      if (fundingId == null) {
        final raw = await repository.getRawEntityRow('accounts', op.entityId);
        fundingId = raw?['default_funding_account_id'] as String?;
      }
      accountHasFundingParent[op.entityId] =
          fundingId != null && fundingId.isNotEmpty;
    }

    final sorted = List<PendingOp>.from(ops);
    sorted.sort((a, b) {
      final ra = tableRank[a.entityTable] ?? 99;
      final rb = tableRank[b.entityTable] ?? 99;
      if (ra != rb) return ra.compareTo(rb);
      if (a.entityTable == 'accounts') {
        final pa = (accountHasFundingParent[a.entityId] ?? false) ? 1 : 0;
        final pb = (accountHasFundingParent[b.entityId] ?? false) ? 1 : 0;
        if (pa != pb) return pa.compareTo(pb);
      }
      final tCmp = a.createdAtMs.compareTo(b.createdAtMs);
      if (tCmp != 0) return tCmp;
      return a.opId.compareTo(b.opId);
    });
    return sorted;
  }

  /// Upserts one row to Supabase with automatic recovery for:
  /// - `23505` duplicate active `source_hash` on `transactions`
  /// - `42501` orphaned `owner_user_id` on `shared` rows (retries once with `session.userId`)
  /// - `23503` missing remote FK parent (recursively pushes parent from local SQLite first)
  Future<_UpsertOutcome> _upsertWithRecovery({
    required String table,
    required Map<String, Object?> localRow,
    required HouseholdSession session,
    required Set<String> visitedFkKeys,
  }) async {
    final keyCol = SyncableTables.primaryKeyColumn(table);
    final entityId = localRow[keyCol]?.toString() ?? '';
    final visitKey = '$table:$entityId';
    if (entityId.isNotEmpty) {
      visitedFkKeys.add(visitKey);
    }

    final workingRow = Map<String, Object?>.from(localRow)
      ..['household_id'] = session.householdId!;
    final rawOwner = (workingRow['owner_user_id'] as String?)?.trim();
    workingRow['owner_user_id'] =
        (rawOwner != null && rawOwner.isNotEmpty) ? rawOwner : session.userId;
    workingRow['visibility'] =
        (workingRow['visibility'] as String?) ?? 'shared';

    final pgRow = SyncableTables.toPostgresRow(table, workingRow);
    try {
      await gateway.upsertRemoteRow(table: table, row: pgRow);
      return _UpsertOutcome.upserted;
    } catch (e) {
      final msg = e.toString();
      final isDupSourceHash = table == 'transactions' &&
          (msg.contains('23505') || msg.contains('idx_pg_tx_source_hash'));
      if (isDupSourceHash) {
        return _UpsertOutcome.duplicateSkipped;
      }

      final isRls42501 =
          msg.contains('42501') || msg.contains('row-level security');
      final isShared = (workingRow['visibility'] as String?) != 'private';
      final isForeignOwner =
          (workingRow['owner_user_id'] as String?) != session.userId;

      if (isRls42501 && isShared && isForeignOwner) {
        final retryRow = Map<String, dynamic>.from(pgRow)
          ..['owner_user_id'] = session.userId;
        try {
          await gateway.upsertRemoteRow(table: table, row: retryRow);
          return _UpsertOutcome.upserted;
        } catch (retryErr) {
          final rMsg = retryErr.toString();
          if (!(rMsg.contains('23503') || rMsg.contains('foreign key constraint'))) {
            rethrow;
          }
          // Fall through to FK self-heal below with recovered owner_user_id.
          workingRow['owner_user_id'] = session.userId;
        }
      }

      final isFk23503 =
          msg.contains('23503') || msg.contains('foreign key constraint');
      if (!isFk23503) rethrow;

      final healed = await _ensureRemoteFkParentsForRow(
        table: table,
        workingRow: workingRow,
        session: session,
        visitedFkKeys: visitedFkKeys,
      );
      if (!healed) rethrow;

      await gateway.upsertRemoteRow(
        table: table,
        row: SyncableTables.toPostgresRow(table, workingRow),
      );
      return _UpsertOutcome.upserted;
    }
  }

  Future<bool> _ensureRemoteFkParentsForRow({
    required String table,
    required Map<String, Object?> workingRow,
    required HouseholdSession session,
    required Set<String> visitedFkKeys,
  }) async {
    final specs = _fkParentsByTable[table];
    if (specs == null || specs.isEmpty) return false;

    var madeProgress = false;
    for (final spec in specs) {
      final parentId = workingRow[spec.col] as String?;
      if (parentId == null || parentId.isEmpty) continue;
      final visitKey = '${spec.parentTable}:$parentId';
      if (visitedFkKeys.contains(visitKey)) continue;

      final parentLocal =
          await repository.getRawEntityRow(spec.parentTable, parentId);
      if (parentLocal != null) {
        await _upsertWithRecovery(
          table: spec.parentTable,
          localRow: parentLocal,
          session: session,
          visitedFkKeys: visitedFkKeys,
        );
        madeProgress = true;
      } else if (spec.nullable) {
        // Optional dangling reference no longer exists locally -> detach safely.
        workingRow[spec.col] = null;
        madeProgress = true;
      }
    }
    return madeProgress;
  }

  /// Pulls remote delta rows across all 10 tables in FK-safe order and merges via LWW.
  Future<({int pulled, int applied, int skipped})> pullDelta() async {
    final s = gateway.currentSession;
    if (!gateway.isConfigured || s == null || !s.hasHousehold) {
      return (pulled: 0, applied: 0, skipped: 0);
    }

    final snap = await repository.loadSnapshot();
    final sinceMs = snap?.settings.lastSyncMs ?? _lastSyncedMs;
    var maxSeenMs = sinceMs;
    var pulled = 0;
    var applied = 0;
    var skipped = 0;

    for (final table in SyncableTables.ordered) {
      var remoteRows = await gateway.fetchDeltaRows(
        table: table,
        householdId: s.householdId!,
        sinceMs: sinceMs,
      );
      if (table == 'accounts') {
        remoteRows = SyncableTables.sortAccountsForFkOrder(
          remoteRows,
          (r) => r['default_funding_account_id'] as String?,
        );
      }
      for (final remote in remoteRows) {
        pulled++;
        final localRow = SyncableTables.fromPostgresRow(table, remote);
        final ts = (localRow['updated_at_ms'] as num?)?.toInt() ?? 0;
        if (ts > maxSeenMs) maxSeenMs = ts;

        final didApply = await repository.applyRemoteRowWithLww(
          table: table,
          row: localRow,
          viewerHouseholdId: s.householdId!,
          viewerUserId: s.userId,
        );
        if (didApply) {
          applied++;
        } else {
          skipped++;
        }
      }
    }

    if (maxSeenMs > sinceMs) {
      await _persistSyncCursor(maxSeenMs);
    }
    if (applied > 0) {
      await onLocalDataChanged?.call();
    }

    return (pulled: pulled, applied: applied, skipped: skipped);
  }

  Future<void> _persistSyncCursor(int nextCursorMs) async {
    _lastSyncedMs = nextCursorMs;
    final snap = await repository.loadSnapshot();
    if (snap != null && snap.settings.lastSyncMs < nextCursorMs) {
      await repository.saveSettings(
        snap.settings.copyWith(lastSyncMs: nextCursorMs),
      );
    }
  }

  Future<void> dispose() async {
    await stopRealtime();
  }
}

enum _UpsertOutcome { upserted, duplicateSkipped }
