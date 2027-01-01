import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../domain/models.dart';
import '../../domain/seed_data.dart';
import '../../domain/sync_rules.dart';
import '../../domain/wib_clock.dart';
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

/// Offline-first Supabase Household Sync Engine (v4.5):
/// - Checks `households.ledger_epoch` FIRST on every sync so wiped/reset clouds
///   auto-clean cached devices instead of letting stale dummy rows resurrect.
/// - Flushes `pending_ops` in FK-safe topological order with `23505`/`42501`/`23503` recovery.
/// - Pulls deltas per table using PostgreSQL server-assigned `(server_updated_at_ms, sync_seq)`
///   with a 10-second overlap window — immune to client clock skew and MVCC commit ordering.
/// - NEVER advances pull cursors from single Realtime events (only completed scans advance cursors).
/// - Calibrates `serverClockOffsetMs` from `health_ping().server_now_ms` so LWW timestamps align.
/// - Keeps `household_members` display names hydrated for accurate author attribution.
class SyncEngine {
  SyncEngine({
    required this.repository,
    required this.gateway,
    this.onLocalDataChanged,
    this.onStateChanged,
    this.autoJoinDefaultHousehold = false,
    this.defaultIdentity,
    WibClock? clock,
  }) : _clock = clock ?? repository.clock;

  final NaivesRepository repository;
  final HouseholdSyncGateway gateway;
  final Future<void> Function()? onLocalDataChanged;
  final VoidCallback? onStateChanged;
  final bool autoJoinDefaultHousehold;
  final HouseholdIdentity? defaultIdentity;
  final WibClock _clock;

  SyncEngineState _state = SyncEngineState.offlineUnconfigured;
  String? _lastError;
  int _lastSyncedMs = 0;
  int _lastServerSyncMs = 0;
  int _serverClockOffsetMs = 0;
  int _ledgerEpoch = 0;
  Map<String, int> _syncCursors = {};
  Map<String, String> _memberNames = {};
  int _lifecycleResumedCount = 0;
  bool _syncInProgress = false;
  bool _realtimeDropped = false;
  bool _schemaOutdated = false;
  int _cloudSchemaVersion = 0;
  Timer? _debouncePushTimer;
  StreamSubscription<RemoteChangeEvent>? _realtimeSub;

  SyncEngineState get state => _state;
  String? get lastError => _lastError;
  int get lastSyncedMs => _lastSyncedMs;
  int get lastServerSyncMs => _lastServerSyncMs;
  int get serverClockOffsetMs => _serverClockOffsetMs;
  int get ledgerEpoch => _ledgerEpoch;
  bool get schemaOutdated => _schemaOutdated;
  int get cloudSchemaVersion => _cloudSchemaVersion;
  bool get needsV51SqlUpgrade =>
      _cloudSchemaVersion > 0 && _cloudSchemaVersion < 51;
  bool get needsV58PortfolioSqlUpgrade =>
      _cloudSchemaVersion > 0 && _cloudSchemaVersion < 56;
  bool get enforcesStrictOwnerRls => _cloudSchemaVersion >= 55;
  Map<String, int> get syncCursors => Map.unmodifiable(_syncCursors);
  Map<String, String> get memberNames => Map.unmodifiable(_memberNames);
  int get lifecycleResumedCount => _lifecycleResumedCount;
  HouseholdSession? get session => gateway.currentSession;
  bool get isConfigured => gateway.isConfigured;
  bool get isRealtimeSubscribed => _realtimeSub != null;

  static const String schemaOutdatedMessage =
      'Cloud database schema is outdated (missing v4.5 sync columns). '
      'Run docs/SUPABASE_HOUSEHOLD_V4.sql in Supabase SQL Editor, then tap Sync Now.';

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

  /// Probes live Supabase health & v4.5/v5.1 schema support, calibrating server clock offset.
  /// Returns `false` when the remote DB is reachable but missing v4.5 columns/RPC updates.
  Future<bool> _refreshCloudHealthAndClock() async {
    final probe = await gateway.probeCloudHealth();
    if (probe == null) {
      return !_schemaOutdated;
    }
    if (probe.serverNowMs != null && probe.serverNowMs! > 0) {
      final clientNow = DateTime.now().toUtc().millisecondsSinceEpoch;
      _serverClockOffsetMs =
          SyncableTables.clampClockOffsetMs(probe.serverNowMs! - clientNow);
    }
    _schemaOutdated = !probe.supportsV45;
    _cloudSchemaVersion = probe.schemaVersion;
    return probe.supportsV45;
  }

  Future<void> _refreshMemberNames(String householdId) async {
    final fetched = await gateway.fetchHouseholdMemberNames(
      householdId: householdId,
    );
    if (fetched.isNotEmpty) {
      _memberNames = fetched;
    }
  }

  String _resolveActorName(HouseholdSession s) {
    final sessName = s.displayName?.trim() ?? '';
    if (sessName.isNotEmpty) return sessName;
    final mapped = _memberNames[s.userId]?.trim() ?? '';
    if (mapped.isNotEmpty) return mapped;
    return defaultIdentity?.selfName ?? '';
  }

  bool _isKnownPartnerOwner(String? ownerUserId, HouseholdSession session) {
    final owner = ownerUserId?.trim();
    if (owner == null || owner.isEmpty || owner == session.userId) {
      return false;
    }
    return _memberNames.containsKey(owner);
  }

  Future<void> _resetCursorsInSettings(NaivesSettings base) async {
    _syncCursors = {};
    _lastSyncedMs = 0;
    _lastServerSyncMs = 0;
    await repository.saveSettings(
      base.copyWith(
        lastSyncMs: 0,
        lastServerSyncMs: 0,
        syncCursorsJson: '{}',
      ),
    );
  }

  Future<void> _applyRemoteEpochReset(
    int newEpoch, {
    required HouseholdSession session,
  }) async {
    final snap = await repository.loadSnapshot();
    final prev = snap?.settings ?? const NaivesSettings();
    final actorName = _resolveActorName(session);
    final preserved = prev.copyWith(
      usdIdr: prev.usdIdr,
      fireAnnualExpenseIdr: prev.fireAnnualExpenseIdr,
      coreMonthlyBudgetIdr: prev.coreMonthlyBudgetIdr,
      themeMode: prev.themeMode,
      mascotMode: prev.mascotMode,
      privacyMode: prev.privacyMode,
      excludeFamilyFromFire: prev.excludeFamilyFromFire,
      biometricLock: prev.biometricLock,
      ocrProvider: prev.ocrProvider,
      ocrModel: prev.ocrModel,
      ocrBaseUrl: prev.ocrBaseUrl,
      autoCaptureEnabled: prev.autoCaptureEnabled,
      householdSyncEnabled: true,
      hyperosBatteryVerified: prev.hyperosBatteryVerified,
      notificationsEnabled: prev.notificationsEnabled,
      householdId: session.householdId,
      ownerUserId: session.userId,
      actorDisplayName: actorName,
      serverClockOffsetMs: _serverClockOffsetMs,
      lastSyncMs: 0,
      lastServerSyncMs: 0,
      syncCursorsJson: '{}',
      ledgerEpoch: newEpoch,
    );

    final zeroBase = NaivesSeedData.buildInitialSnapshot(
      clock: _clock,
      includeDemoData: false,
    );
    final cleanSnap = NaivesLedgerSnapshot(
      settings: preserved,
      accounts: zeroBase.accounts
          .map((a) => a.copyWith(
                householdId: session.householdId,
                ownerUserId: session.userId,
                updatedAtMs: 0,
              ))
          .toList(),
      categories: zeroBase.categories
          .map((c) => c.copyWith(
                householdId: session.householdId,
                ownerUserId: session.userId,
                updatedAtMs: 0,
              ))
          .toList(),
      cicilanPlans: const [],
      transactions: const [],
      recurringRules: const [],
      holdings: const [],
      activities: const [],
      pendingCaptures: const [],
      reconciliationLogs: const [],
      monthlyClosings: const [],
    );

    await repository.replaceAll(cleanSnap, recordOutbox: false);
    repository.setSyncIdentity(
      householdId: session.householdId,
      ownerUserId: session.userId,
      actorDisplayName: actorName,
      serverClockOffsetMs: _serverClockOffsetMs,
    );
    _syncCursors = {};
    _lastSyncedMs = 0;
    _lastServerSyncMs = 0;
    _ledgerEpoch = newEpoch;
    await onLocalDataChanged?.call();
    onStateChanged?.call();
  }

  Future<void> _bindSession(
    HouseholdSession s, {
    required bool runInitialSync,
  }) async {
    var activeSession = s;
    var curSettings = (await repository.loadSnapshot())?.settings ??
        const NaivesSettings();
    _lastSyncedMs = curSettings.lastSyncMs;
    _lastServerSyncMs = curSettings.lastServerSyncMs;
    _syncCursors = SyncableTables.parseSyncCursors(curSettings.syncCursorsJson);
    _serverClockOffsetMs = curSettings.serverClockOffsetMs;
    _ledgerEpoch = curSettings.ledgerEpoch;

    if (!activeSession.hasHousehold && autoJoinDefaultHousehold) {
      final id = defaultIdentity ?? HouseholdIdentity.vianAndroid;
      activeSession = await gateway.ensureDefaultHousehold(
        displayName: id.selfName,
        preferredRole: id.preferredRole,
      );
      await _resetCursorsInSettings(curSettings);
      curSettings = (await repository.loadSnapshot())?.settings ?? curSettings;
    }

    if (!activeSession.hasHousehold) {
      repository.setSyncIdentity(
        householdId: null,
        ownerUserId: activeSession.userId,
        actorDisplayName: defaultIdentity?.selfName ?? '',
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
    if (curSettings.householdId != null && curSettings.householdId != hhId) {
      _syncCursors = {};
      _lastSyncedMs = 0;
      _lastServerSyncMs = 0;
      _ledgerEpoch = 0;
    }

    final schemaOk = await _refreshCloudHealthAndClock();
    await _refreshMemberNames(hhId);
    final actorName = _resolveActorName(activeSession);

    repository.setSyncIdentity(
      householdId: hhId,
      ownerUserId: activeSession.userId,
      actorDisplayName: actorName,
      serverClockOffsetMs: _serverClockOffsetMs,
    );
    await repository.saveSettings(
      curSettings.copyWith(
        householdId: hhId,
        ownerUserId: activeSession.userId,
        actorDisplayName: actorName,
        serverClockOffsetMs: _serverClockOffsetMs,
        householdSyncEnabled: true,
        lastSyncMs: _lastSyncedMs,
        lastServerSyncMs: _lastServerSyncMs,
        syncCursorsJson: SyncableTables.encodeSyncCursors(_syncCursors),
        ledgerEpoch: _ledgerEpoch,
      ),
    );

    if (!schemaOk) {
      _setState(SyncEngineState.error, error: schemaOutdatedMessage);
      return;
    }

    // Check ledger_epoch FIRST so joining/reconnecting after a cloud reset wipes
    // cached dummy rows instead of re-uploading them via adoptUnassignedRecords().
    final remoteEpoch = await gateway.fetchHouseholdLedgerEpoch(
      householdId: hhId,
    );
    if (remoteEpoch != null && remoteEpoch > _ledgerEpoch) {
      await _applyRemoteEpochReset(remoteEpoch, session: activeSession);
    } else if (remoteEpoch != null && _ledgerEpoch == 0 && remoteEpoch == 0) {
      _ledgerEpoch = 0;
    }

    // Fail-safe initial remote PK probe when cursors are at 0 so a second device's
    // offline default rows NEVER overwrite live cloud data. If probing fails due to
    // network error, abort adoption rather than risking overwriting remote books.
    final isFreshCursor = _syncCursors.isEmpty && _lastServerSyncMs == 0 && _lastSyncedMs == 0;
    if (isFreshCursor) {
      final skipIdsByTable = <String, Set<String>>{};
      try {
        for (final table in SyncableTables.ordered) {
          if (needsV51SqlUpgrade && SyncableTables.v51Tables.contains(table)) {
            continue;
          }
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
        _setState(
          SyncEngineState.error,
          error: 'Could not verify existing cloud data before syncing: $e',
        );
        startRealtime();
        return;
      }

      await repository.adoptUnassignedRecords(
        householdId: hhId,
        ownerUserId: activeSession.userId,
        skipIdsByTable: skipIdsByTable,
      );
    }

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
    final snap = await repository.loadSnapshot();
    if (snap != null) {
      await _resetCursorsInSettings(snap.settings);
    } else {
      _syncCursors = {};
      _lastSyncedMs = 0;
      _lastServerSyncMs = 0;
    }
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
    final snap = await repository.loadSnapshot();
    if (snap != null) {
      await _resetCursorsInSettings(snap.settings);
    } else {
      _syncCursors = {};
      _lastSyncedMs = 0;
      _lastServerSyncMs = 0;
    }
    await _bindSession(s, runInitialSync: true);
    return s;
  }

  /// Atomically wipes both Supabase household tables (bumping `ledger_epoch`)
  /// and local cached rows so both devices start cleanly from zero.
  Future<int> resetCloudAndLocalLedger() async {
    final s = gateway.currentSession;
    if (!gateway.isConfigured || s == null || !s.hasHousehold) {
      throw StateError('Connect to a household before resetting cloud data.');
    }
    final nextEpoch = await gateway.resetHouseholdLedger(
      householdId: s.householdId!,
    );
    await _refreshCloudHealthAndClock();
    await _applyRemoteEpochReset(nextEpoch, session: s);
    _setState(SyncEngineState.idle);
    return nextEpoch;
  }

  /// Removes permanently blocked `failed` ops only when explicitly confirmed by user.
  Future<int> discardFailedOps() async {
    final removed = await repository.deleteFailedOps();
    if (removed > 0) {
      _setState(_schemaOutdated ? SyncEngineState.error : SyncEngineState.idle,
          error: _schemaOutdated ? schemaOutdatedMessage : null);
    }
    return removed;
  }

  Future<void> signOut() async {
    await stopRealtime();
    await gateway.signOut();
    _memberNames = {};
    _schemaOutdated = false;
    _cloudSchemaVersion = 0;
    repository.setSyncIdentity(
      householdId: null,
      ownerUserId: null,
      actorDisplayName: defaultIdentity?.selfName ?? '',
    );
    final snap = await repository.loadSnapshot();
    if (snap != null) {
      await repository.saveSettings(
        snap.settings.copyWith(
          clearHouseholdId: true,
          clearOwnerUserId: true,
          householdSyncEnabled: false,
          lastSyncMs: 0,
          lastServerSyncMs: 0,
          syncCursorsJson: '{}',
        ),
      );
    }
    _syncCursors = {};
    _lastSyncedMs = 0;
    _lastServerSyncMs = 0;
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
    _realtimeDropped = false;
    _realtimeSub = gateway
        .subscribeHouseholdChanges(
      householdId: s.householdId!,
      onStatus: (status) {
        final lower = status.toLowerCase();
        if (lower.contains('error') || lower.contains('closed') || lower.contains('timed')) {
          _realtimeDropped = true;
        } else if (lower == 'subscribed' && _realtimeDropped) {
          _realtimeDropped = false;
          syncNow(reason: 'realtime_reconnected');
        }
      },
    )
        .listen(
      (event) async {
        try {
          await handleRealtimeEvent(event);
        } catch (e) {
          debugPrint('Realtime apply error (${event.table}): $e');
        }
      },
      onError: (Object err) {
        _realtimeDropped = true;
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
  /// NEVER advances the pull cursor here — only completed `pullDelta()` scans advance cursors.
  Future<bool> handleRealtimeEvent(RemoteChangeEvent event) async {
    final s = gateway.currentSession;
    if (s == null || !s.hasHousehold) return false;
    if (!SyncableTables.isKnown(event.table)) return false;
    if (needsV51SqlUpgrade && SyncableTables.v51Tables.contains(event.table)) {
      return false;
    }
    final localRow = SyncableTables.fromPostgresRow(event.table, event.row);
    final applied = await repository.applyRemoteRowWithLww(
      table: event.table,
      row: localRow,
      viewerHouseholdId: s.householdId!,
      viewerUserId: s.userId,
    );
    if (applied) {
      await onLocalDataChanged?.call();
      onStateChanged?.call();
    }
    return applied;
  }

  /// Debounced background push triggered after local CRUD mutations.
  void schedulePush() {
    final s = gateway.currentSession;
    if (!gateway.isConfigured || s == null || !s.hasHousehold) return;
    if (_schemaOutdated) return;
    _debouncePushTimer?.cancel();
    _debouncePushTimer = Timer(const Duration(milliseconds: 350), () {
      flushPendingOps();
    });
  }

  /// Forces an immediate outbox flush + delta pull whenever the app returns
  /// to foreground (`AppLifecycleState.resumed`) — critical for iOS Safari PWA.
  Future<SyncRunReport> onAppResumed() async {
    _lifecycleResumedCount++;
    final s = gateway.currentSession;
    if (!gateway.isConfigured || s == null || !s.hasHousehold) {
      return const SyncRunReport.skipped('not_signed_in');
    }
    startRealtime();
    return syncNow(reason: 'lifecycle_resumed');
  }

  /// Runs one complete bidirectional sync:
  /// 1. Check cloud schema compatibility (`health_ping().server_now_ms`).
  /// 2. Check `ledger_epoch` (prevent resurrecting wiped dummy data).
  /// 3. Refresh server clock offset & member display names.
  /// 4. Flush FIFO outbox in FK-safe topological order (isolating per-row errors).
  /// 5. Pull deltas across all 10 tables using server-assigned `(server_updated_at_ms, sync_seq)`.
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
      final schemaOk = await _refreshCloudHealthAndClock();
      await _refreshMemberNames(s.householdId!);
      final actorName = _resolveActorName(s);
      repository.setSyncIdentity(
        householdId: s.householdId!,
        ownerUserId: s.userId,
        actorDisplayName: actorName,
        serverClockOffsetMs: _serverClockOffsetMs,
      );

      if (!schemaOk) {
        errMsg = schemaOutdatedMessage;
        _setState(SyncEngineState.error, error: errMsg);
        return SyncRunReport(
          pushedOps: 0,
          failedOps: 0,
          pulledRows: 0,
          appliedRows: 0,
          skippedByLwwOrRls: 0,
          reason: 'schema_outdated',
          errorMessage: errMsg,
        );
      }

      final remoteEpoch = await gateway.fetchHouseholdLedgerEpoch(
        householdId: s.householdId!,
      );
      if (remoteEpoch != null && remoteEpoch > _ledgerEpoch) {
        await _applyRemoteEpochReset(remoteEpoch, session: s);
        _setState(SyncEngineState.idle);
        return SyncRunReport(
          pushedOps: 0,
          failedOps: 0,
          pulledRows: 0,
          appliedRows: 0,
          skippedByLwwOrRls: 0,
          reason: 'epoch_reset:$remoteEpoch',
        );
      }

      final pushRes = await flushPendingOps();
      pushed = pushRes.pushed;
      failed = pushRes.failed;
      errMsg = pushRes.lastError;

      final pullRes = await pullDelta(skipMetaRefresh: true);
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

  /// Distinguishes transient network/auth outages (must `break` to preserve FIFO)
  /// from per-row constraint/RLS/schema errors (should NOT freeze unrelated rows).
  static bool _isTransientSyncError(Object e) {
    final msg = e.toString().toLowerCase();
    // Explicit Postgres/PostgREST per-row errors:
    if (msg.contains('23503') ||
        msg.contains('foreign key constraint') ||
        msg.contains('23514') ||
        msg.contains('check constraint') ||
        msg.contains('23502') ||
        msg.contains('not-null') ||
        msg.contains('22p02') ||
        msg.contains('invalid input syntax') ||
        msg.contains('42501') ||
        msg.contains('row-level security') ||
        msg.contains('42703')) {
      return false;
    }
    return true;
  }

  Future<bool> _hasFailedFkParent(
    String table,
    Map<String, Object?> row,
    Set<String> failedEntityKeys,
  ) async {
    if (failedEntityKeys.isEmpty) return false;
    final specs = _fkParentsByTable[table];
    if (specs == null) return false;
    for (final spec in specs) {
      final parentId = row[spec.col]?.toString() ?? '';
      if (parentId.isNotEmpty &&
          failedEntityKeys.contains('${spec.parentTable}:$parentId')) {
        return true;
      }
    }
    return false;
  }

  /// Flushes `pending_ops` idempotently in FK-safe topological order
  /// (and strict `created_at_ms ASC, op_id ASC` FIFO order within each table).
  /// Auto-heals missing remote FK parents on `23503` by pushing them from local SQLite first.
  /// Isolates per-row constraint/RLS errors so one poisoned op never freezes unrelated rows.
  Future<({int pushed, int failed, String? lastError})> flushPendingOps() async {
    final s = gateway.currentSession;
    if (!gateway.isConfigured || s == null || !s.hasHousehold) {
      return (pushed: 0, failed: 0, lastError: null);
    }

    var pushed = 0;
    var failed = 0;
    String? lastErr;
    final failedEntityKeys = <String>{};

    final rawOps = await repository.loadFlushablePendingOps();
    if (rawOps.isEmpty) {
      return (pushed: 0, failed: 0, lastError: null);
    }

    final ops = await _sortOpsForFkOrder(rawOps);

    for (final op in ops) {
      if (!SyncableTables.isKnown(op.entityTable)) {
        await repository.markPendingOpStatus(op.opId, PendingOpStatus.synced);
        continue;
      }
      if (needsV51SqlUpgrade &&
          SyncableTables.v51Tables.contains(op.entityTable)) {
        // Leave pending (never failed) so ops flush automatically once SUPABASE_V5_UPGRADE.sql runs.
        continue;
      }

      final entityKey = '${op.entityTable}:${op.entityId}';
      if (failedEntityKeys.contains(entityKey)) {
        // Preserve per-entity FIFO ordering without re-hitting a blocked row.
        continue;
      }

      Map<String, Object?> preDecoded = const {};
      try {
        preDecoded =
            Map<String, Object?>.from(jsonDecode(op.payloadJson) as Map);
      } catch (_) {}
      final preLocal = await repository.getRawEntityRow(
        op.entityTable,
        op.entityId,
      );
      if (needsV51SqlUpgrade) {
        final txType =
            (preDecoded['tx_type'] ?? preLocal?['tx_type'])?.toString();
        final actType = (preDecoded['activity_type'] ??
                preLocal?['activity_type'])
            ?.toString();
        if ((op.entityTable == 'transactions' &&
                (txType == 'loan_payment' || txType == 'asset_purchase')) ||
            (op.entityTable == 'portfolio_activities' && actType == 'SPLIT')) {
          // Leave pending until SUPABASE_V5_UPGRADE.sql widens CHECK constraints.
          continue;
        }
      }
      if (needsV58PortfolioSqlUpgrade) {
        if (op.entityTable == 'portfolio_holdings') {
          final assetClass =
              (preDecoded['asset_class'] ?? preLocal?['asset_class'])
                  ?.toString();
          if (SyncableTables.v58PortfolioAssetClasses.contains(assetClass)) {
            // Leave pending until SUPABASE_V5_8_PORTFOLIO.sql widens CHECK constraint.
            continue;
          }
        } else if (op.entityTable == 'portfolio_activities') {
          final holdingId =
              (preDecoded['holding_id'] ?? preLocal?['holding_id'])?.toString();
          if (holdingId != null && holdingId.isNotEmpty) {
            final parent =
                await repository.getRawEntityRow('portfolio_holdings', holdingId);
            final parentClass = parent?['asset_class']?.toString();
            if (SyncableTables.v58PortfolioAssetClasses.contains(parentClass)) {
              // Defer child activities so remote FK never hits 23503 while parent is deferred.
              continue;
            }
          }
        }
      }

      await repository.markPendingOpStatus(op.opId, PendingOpStatus.inFlight);
      Map<String, Object?> mergedLocal = const {};
      try {
        final decoded = preDecoded.isNotEmpty
            ? preDecoded
            : Map<String, Object?>.from(jsonDecode(op.payloadJson) as Map);

        final fullLocal = preLocal;
        if (op.opType == PendingOpType.delete && fullLocal == null) {
          await repository.markPendingOpStatus(op.opId, PendingOpStatus.synced);
          continue;
        }
        mergedLocal = <String, Object?>{
          ...?fullLocal,
          ...decoded,
        };
        if (await _hasFailedFkParent(
          op.entityTable,
          mergedLocal,
          failedEntityKeys,
        )) {
          await repository.markPendingOpStatus(
            op.opId,
            PendingOpStatus.failed,
            lastError: 'Waiting for failed parent row before syncing',
          );
          failedEntityKeys.add(entityKey);
          failed++;
          continue;
        }

        mergedLocal['household_id'] = s.householdId!;
        final rawOwner = (mergedLocal['owner_user_id'] as String?)?.trim();
        mergedLocal['owner_user_id'] =
            (rawOwner != null && rawOwner.isNotEmpty) ? rawOwner : s.userId;
        final effectiveRowOwner = mergedLocal['owner_user_id'] as String?;
        if (enforcesStrictOwnerRls &&
            SyncableTables.isOwnerOnlyTable(op.entityTable) &&
            _isKnownPartnerOwner(effectiveRowOwner, s)) {
          // Strict v5.5 RLS forbids modifying another household member's row on
          // owner-only tables. Drop stale/quarantined partner ops cleanly without
          // mutating local data or hijacking ownership.
          await repository.markPendingOpStatus(op.opId, PendingOpStatus.synced);
          continue;
        }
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
        if (status == _UpsertOutcome.foreignOwnerSkipped) {
          await repository.markPendingOpStatus(op.opId, PendingOpStatus.synced);
          continue;
        }
        if (status == _UpsertOutcome.duplicateSkipped) {
          await repository.markPendingOpStatus(op.opId, PendingOpStatus.synced);
          pushed++;
          continue;
        }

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
          } else if (op.opType == PendingOpType.delete) {
            final localSplits =
                await repository.getRawSplitsForTransaction(op.entityId);
            for (final spLocal in localSplits) {
              spLocal['household_id'] = s.householdId!;
              final spOwner = (spLocal['owner_user_id'] as String?)?.trim();
              spLocal['owner_user_id'] =
                  (spOwner != null && spOwner.isNotEmpty) ? spOwner : s.userId;
              spLocal['visibility'] =
                  (spLocal['visibility'] as String?) ?? 'shared';
              spLocal['updated_at_ms'] = op.updatedAtMs;
              spLocal['deleted_at_ms'] =
                  spLocal['deleted_at_ms'] ?? op.updatedAtMs;
              await _upsertWithRecovery(
                table: 'transaction_splits',
                localRow: spLocal,
                session: s,
                visitedFkKeys: <String>{},
              );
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
        failedEntityKeys.add(entityKey);
        if (_isTransientSyncError(e)) {
          break;
        }
      }
    }

    await repository.deleteSyncedOps();
    return (pushed: pushed, failed: failed, lastError: lastErr);
  }

  /// FK parent specs: `(columnName, parentTable, isNullable)`.
  /// Mirrors every foreign key in `docs/SUPABASE_HOUSEHOLD_V4.sql` & `docs/SUPABASE_V5_UPGRADE.sql`.
  static const Map<String, List<({String col, String parentTable, bool nullable})>>
      _fkParentsByTable = {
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

  Future<List<PendingOp>> _sortOpsForFkOrder(List<PendingOp> ops) async {
    final tableRank = <String, int>{
      for (var i = 0; i < SyncableTables.ordered.length; i++)
        SyncableTables.ordered[i]: i,
    };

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
    if (enforcesStrictOwnerRls &&
        SyncableTables.isOwnerOnlyTable(table) &&
        _isKnownPartnerOwner(workingRow['owner_user_id'] as String?, session)) {
      return _UpsertOutcome.foreignOwnerSkipped;
    }
    workingRow['visibility'] =
        (workingRow['visibility'] as String?) ?? 'shared';

    final rawPgRow = SyncableTables.toPostgresRow(table, workingRow);
    final pgRow = needsV51SqlUpgrade
        ? SyncableTables.stripColumnsForSchemaVersion(
            table,
            rawPgRow,
            schemaVersion: _cloudSchemaVersion,
          )
        : rawPgRow;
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
          final rLower = rMsg.toLowerCase();
          final isForeignUsingRls = SyncableTables.isOwnerOnlyTable(table) &&
              (rMsg.contains('42501') || rLower.contains('row-level security')) &&
              rLower.contains('using expression');
          if (isForeignUsingRls) {
            // Row already exists remotely under a different owner; never poison the outbox.
            return _UpsertOutcome.foreignOwnerSkipped;
          }
          if (!(rMsg.contains('23503') || rMsg.contains('foreign key constraint'))) {
            rethrow;
          }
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

      final healedRawPgRow = SyncableTables.toPostgresRow(table, workingRow);
      final healedPgRow = needsV51SqlUpgrade
          ? SyncableTables.stripColumnsForSchemaVersion(
              table,
              healedRawPgRow,
              schemaVersion: _cloudSchemaVersion,
            )
          : healedRawPgRow;
      await gateway.upsertRemoteRow(
        table: table,
        row: healedPgRow,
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
      if (needsV51SqlUpgrade &&
          SyncableTables.v51Tables.contains(spec.parentTable)) {
        if (spec.nullable) {
          workingRow[spec.col] = null;
          madeProgress = true;
        }
        continue;
      }
      final parentId = workingRow[spec.col] as String?;
      if (parentId == null || parentId.isEmpty) continue;
      final visitKey = '${spec.parentTable}:$parentId';
      if (visitedFkKeys.contains(visitKey)) continue;

      final parentLocal =
          await repository.getRawEntityRow(spec.parentTable, parentId);
      if (parentLocal != null) {
        final parentStatus = await _upsertWithRecovery(
          table: spec.parentTable,
          localRow: parentLocal,
          session: session,
          visitedFkKeys: visitedFkKeys,
        );
        if (parentStatus != _UpsertOutcome.foreignOwnerSkipped) {
          madeProgress = true;
        }
      } else if (spec.nullable) {
        workingRow[spec.col] = null;
        madeProgress = true;
      }
    }
    return madeProgress;
  }

  /// Pulls remote delta rows across all syncable tables in FK-safe order using
  /// per-table `server_updated_at_ms` cursors with a 10-second overlap window.
  /// Only advances a table's cursor after that entire table scan completes cleanly.
  Future<({int pulled, int applied, int skipped})> pullDelta({
    bool skipMetaRefresh = false,
  }) async {
    final s = gateway.currentSession;
    if (!gateway.isConfigured || s == null || !s.hasHousehold) {
      return (pulled: 0, applied: 0, skipped: 0);
    }

    if (!skipMetaRefresh) {
      final schemaOk = await _refreshCloudHealthAndClock();
      await _refreshMemberNames(s.householdId!);
      if (!schemaOk) {
        _setState(SyncEngineState.error, error: schemaOutdatedMessage);
        return (pulled: 0, applied: 0, skipped: 0);
      }
      final remoteEpoch = await gateway.fetchHouseholdLedgerEpoch(
        householdId: s.householdId!,
      );
      if (remoteEpoch != null && remoteEpoch > _ledgerEpoch) {
        await _applyRemoteEpochReset(remoteEpoch, session: s);
        return (pulled: 0, applied: 0, skipped: 0);
      }
    }

    final snap = await repository.loadSnapshot();
    final persistedCursors = snap != null
        ? SyncableTables.parseSyncCursors(snap.settings.syncCursorsJson)
        : Map<String, int>.from(_syncCursors);
    final nextCursors = Map<String, int>.from(persistedCursors);
    var globalMaxServerMs = _lastServerSyncMs;

    var pulled = 0;
    var applied = 0;
    var skipped = 0;

    try {
      for (final table in SyncableTables.ordered) {
        if (needsV51SqlUpgrade && SyncableTables.v51Tables.contains(table)) {
          continue;
        }
        final prevCursor = persistedCursors[table] ?? 0;
        final sinceMs = SyncableTables.computePullSinceMs(
          cursorServerMs: prevCursor,
          overlapMs: 10000,
        );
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

        var tableMaxServerMs = prevCursor;
        for (final remote in remoteRows) {
          pulled++;
          final localRow = SyncableTables.fromPostgresRow(table, remote);
          final serverTs = (localRow['server_updated_at_ms'] as num?)?.toInt() ?? 0;
          final fallbackTs = (localRow['updated_at_ms'] as num?)?.toInt() ?? 0;
          final cursorCandidate = serverTs > 0 ? serverTs : fallbackTs;
          if (cursorCandidate > tableMaxServerMs) {
            tableMaxServerMs = cursorCandidate;
          }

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

        if (tableMaxServerMs > prevCursor) {
          nextCursors[table] = tableMaxServerMs;
        }
        if (tableMaxServerMs > globalMaxServerMs) {
          globalMaxServerMs = tableMaxServerMs;
        }
      }

      await _persistSyncCursors(nextCursors, globalMaxServerMs);
    } finally {
      if (applied > 0) {
        await onLocalDataChanged?.call();
      }
    }

    return (pulled: pulled, applied: applied, skipped: skipped);
  }

  Future<void> _persistSyncCursors(
    Map<String, int> nextCursors,
    int maxServerMs,
  ) async {
    _syncCursors = nextCursors;
    if (maxServerMs > _lastServerSyncMs) {
      _lastServerSyncMs = maxServerMs;
    }
    if (maxServerMs > _lastSyncedMs) {
      _lastSyncedMs = maxServerMs;
    }
    final snap = await repository.loadSnapshot();
    if (snap != null) {
      await repository.saveSettings(
        snap.settings.copyWith(
          syncCursorsJson: SyncableTables.encodeSyncCursors(_syncCursors),
          lastServerSyncMs: _lastServerSyncMs,
          lastSyncMs: _lastSyncedMs,
          serverClockOffsetMs: _serverClockOffsetMs,
          ledgerEpoch: _ledgerEpoch,
        ),
      );
    }
  }

  Future<void> dispose() async {
    await stopRealtime();
  }
}

enum _UpsertOutcome { upserted, duplicateSkipped, foreignOwnerSkipped }
