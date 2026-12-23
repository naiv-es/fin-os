import 'dart:async';
import 'dart:io';

import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/data/sync/supabase_config.dart';
import 'package:fin_os/data/sync/sync_engine.dart';
import 'package:fin_os/data/sync/sync_remote_gateway.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/sync_rules.dart';
import 'package:fin_os/domain/uuid_v7.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/main.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Shared in-memory Supabase Postgres + Auth + RLS + LWW + Realtime simulator
/// mirroring `docs/SUPABASE_HOUSEHOLD_V4.sql` verbatim for multi-device testing.
class FakeSupabaseServer {
  FakeSupabaseServer({DateTime Function()? nowUtc})
      : _nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  DateTime Function() _nowUtc;
  void setClock(DateTime Function() fn) => _nowUtc = fn;

  final Map<String, ({String userId, String email, String password})> usersByEmail = {};
  final Map<String, ({String id, String name})> households = {};
  final Map<String, ({String householdId, String role})> memberByUser = {};
  final List<FakeInvite> invites = [];

  /// table -> pk -> Postgres row map
  final Map<String, Map<String, Map<String, dynamic>>> tables = {
    for (final t in SyncableTables.ordered) t: {},
  };

  final StreamController<({String householdId, RemoteChangeEvent event})>
      _realtimeBus = StreamController.broadcast();

  /// Optional fault injection to test FIFO retry preservation.
  int failNextUpserts = 0;
  final List<({String table, String id, int updatedAtMs})> upsertLog = [];

  void dispose() {
    _realtimeBus.close();
  }
}

class FakeInvite {
  FakeInvite({
    required this.id,
    required this.householdId,
    required this.codeHash,
    required this.createdBy,
    required this.expiresAtUtc,
  });

  final String id;
  final String householdId;
  final String codeHash;
  final String createdBy;
  final DateTime expiresAtUtc;
  String? consumedBy;
}

class FakeSupabaseGateway implements HouseholdSyncGateway {
  FakeSupabaseGateway(this.server, {this.configured = true});

  final FakeSupabaseServer server;
  final bool configured;
  HouseholdSession? _session;

  @override
  bool get isConfigured => configured;

  @override
  HouseholdSession? get currentSession => _session;

  @override
  Future<HouseholdSession?> restoreSession() async => _session;

  @override
  Future<HouseholdSession> signUpWithPassword({
    required String email,
    required String password,
    String displayName = '',
  }) async {
    final normalized = email.trim().toLowerCase();
    final existing = server.usersByEmail[normalized];
    if (existing != null) {
      throw StateError('Email already registered');
    }
    final uid = UuidV7.generate();
    server.usersByEmail[normalized] = (
      userId: uid,
      email: normalized,
      password: password,
    );
    _session = HouseholdSession(userId: uid, email: normalized);
    return _session!;
  }

  @override
  Future<HouseholdSession> signInWithPassword({
    required String email,
    required String password,
  }) async {
    final normalized = email.trim().toLowerCase();
    final u = server.usersByEmail[normalized];
    if (u == null || u.password != password) {
      throw StateError('Invalid credentials');
    }
    final mem = server.memberByUser[u.userId];
    final hh = mem != null ? server.households[mem.householdId] : null;
    _session = HouseholdSession(
      userId: u.userId,
      email: u.email,
      householdId: mem?.householdId,
      householdName: hh?.name,
      role: mem?.role,
    );
    return _session!;
  }

  @override
  Future<void> signOut() async {
    _session = null;
  }

  @override
  Future<HouseholdSession> createHousehold({
    required String name,
    String displayName = '',
  }) async {
    final s = _session;
    if (s == null) throw StateError('Not signed in');
    final hhId = UuidV7.generate();
    server.households[hhId] = (id: hhId, name: name.trim());
    server.memberByUser[s.userId] = (householdId: hhId, role: 'owner');
    _session = s.copyWith(
      householdId: hhId,
      householdName: name.trim(),
      role: 'owner',
    );
    return _session!;
  }

  @override
  Future<HouseholdSession> ensureDefaultHousehold({
    String displayName = '',
    String preferredRole = 'owner',
  }) async {
    final s = _session;
    if (s == null) throw StateError('Not signed in');
    final existingMem = server.memberByUser[s.userId];
    if (existingMem != null) {
      final hh = server.households[existingMem.householdId]!;
      _session = s.copyWith(
        householdId: hh.id,
        householdName: hh.name,
        role: existingMem.role,
        displayName: displayName.trim().isEmpty ? s.displayName : displayName.trim(),
      );
      return _session!;
    }
    String hhId;
    String hhName;
    if (server.households.containsKey('naives-household-main')) {
      hhId = 'naives-household-main';
      hhName = server.households[hhId]!.name;
    } else if (server.households.isNotEmpty) {
      final first = server.households.values.first;
      hhId = first.id;
      hhName = first.name;
    } else {
      hhId = 'naives-household-main';
      hhName = HouseholdIdentity.defaultHouseholdName;
      server.households[hhId] = (id: hhId, name: hhName);
    }
    final existingMembers = server.memberByUser.values
        .where((m) => m.householdId == hhId)
        .toList();
    if (existingMembers.length >= 2) {
      throw StateError('Household already has 2 members');
    }
    final hasOwner = existingMembers.any((m) => m.role == 'owner');
    final role = (!hasOwner && preferredRole == 'owner')
        ? 'owner'
        : (!hasOwner && existingMembers.isEmpty && preferredRole != 'partner')
            ? 'owner'
            : (preferredRole == 'partner' || hasOwner ? 'partner' : 'owner');
    server.memberByUser[s.userId] = (householdId: hhId, role: role);
    _session = s.copyWith(
      householdId: hhId,
      householdName: hhName,
      role: role,
      displayName: displayName.trim().isEmpty ? 'Member' : displayName.trim(),
    );
    return _session!;
  }

  @override
  Future<HouseholdInviteResult> generateInviteCode({
    required String householdId,
    int ttlMinutes = 15,
  }) async {
    final s = _session;
    if (s == null) throw StateError('Not signed in');
    final members = server.memberByUser.values
        .where((m) => m.householdId == householdId)
        .length;
    if (members >= 2) {
      throw StateError('Household already has 2 members');
    }
    final code = InviteCodeHelper.generate6DigitCode();
    final hash = InviteCodeHelper.hashInviteCode(code);
    final exp = server._nowUtc().add(Duration(minutes: ttlMinutes));
    final inv = FakeInvite(
      id: UuidV7.generate(),
      householdId: householdId,
      codeHash: hash,
      createdBy: s.userId,
      expiresAtUtc: exp,
    );
    server.invites.add(inv);
    return HouseholdInviteResult(
      inviteId: inv.id,
      householdId: householdId,
      plaintextCode: code,
      codeHash: hash,
      expiresAtUtc: exp,
    );
  }

  @override
  Future<HouseholdSession> joinHouseholdByCode({
    required String code,
    String displayName = '',
  }) async {
    final s = _session;
    if (s == null) throw StateError('Not signed in');
    if (!InviteCodeHelper.isValid6DigitCode(code)) {
      throw ArgumentError('Invite code must be 6 digits');
    }
    final hash = InviteCodeHelper.hashInviteCode(code);
    final now = server._nowUtc();
    final matches = server.invites.where(
      (i) => i.codeHash == hash && i.consumedBy == null && i.expiresAtUtc.isAfter(now),
    );
    if (matches.isEmpty) {
      throw StateError('Invalid or expired 6-digit invite code');
    }
    final inv = matches.first;
    final members = server.memberByUser.values
        .where((m) => m.householdId == inv.householdId)
        .length;
    if (members >= 2) {
      throw StateError('Household already has 2 members');
    }
    inv.consumedBy = s.userId;
    server.memberByUser[s.userId] = (householdId: inv.householdId, role: 'partner');
    final hh = server.households[inv.householdId]!;
    _session = s.copyWith(
      householdId: inv.householdId,
      householdName: hh.name,
      role: 'partner',
    );
    return _session!;
  }

  @override
  Future<void> upsertRemoteRow({
    required String table,
    required Map<String, dynamic> row,
  }) async {
    final s = _session;
    if (s == null || !s.hasHousehold) throw StateError('Not in a household');
    if (server.failNextUpserts > 0) {
      server.failNextUpserts--;
      throw StateError('Simulated transient network outage');
    }

    // Enforce server-side INSERT/UPDATE RLS
    final rowHh = row['household_id'] as String?;
    final rowOwner = row['owner_user_id'] as String?;
    final vis = RecordVisibility.fromDb(row['visibility'] as String?);
    if (rowHh != s.householdId) {
      throw StateError('RLS violation: cross-household write rejected');
    }
    if (vis == RecordVisibility.private && rowOwner != s.userId) {
      throw StateError('RLS violation: cannot mutate partner private row');
    }

    final keyCol = SyncableTables.primaryKeyColumn(table);
    final key = '${row['household_id']}:${row[keyCol]}';
    final store = server.tables[table]!;
    final existing = store[key];
    final incomingMs = (row['updated_at_ms'] as num?)?.toInt() ?? 0;

    server.upsertLog.add((
      table: table,
      id: row[keyCol].toString(),
      updatedAtMs: incomingMs,
    ));

    // Mirror Postgres `enforce_lww_updated_at_ms()` trigger
    if (existing != null) {
      final existingMs = (existing['updated_at_ms'] as num?)?.toInt() ?? 0;
      if (incomingMs < existingMs) {
        return; // Older write ignored by server LWW trigger
      }
    }

    final saved = Map<String, dynamic>.from(row);
    store[key] = saved;
    server._realtimeBus.add((
      householdId: s.householdId!,
      event: RemoteChangeEvent(table: table, row: saved),
    ));
  }

  @override
  Future<List<Map<String, dynamic>>> fetchDeltaRows({
    required String table,
    required String householdId,
    required int sinceMs,
  }) async {
    final s = _session;
    if (s == null || s.householdId != householdId) {
      return const [];
    }
    final store = server.tables[table]!;
    final result = <Map<String, dynamic>>[];
    for (final row in store.values) {
      final ts = (row['updated_at_ms'] as num?)?.toInt() ?? 0;
      if (ts < sinceMs) continue;
      // Enforce Postgres SELECT RLS: shared OR own private row inside same household!
      final visible = SyncConflictResolver.isRowVisibleToUser(
        rowHouseholdId: row['household_id'] as String?,
        rowOwnerUserId: row['owner_user_id'] as String?,
        visibility: RecordVisibility.fromDb(row['visibility'] as String?),
        viewerHouseholdId: s.householdId,
        viewerUserId: s.userId,
      );
      if (visible) {
        result.add(Map<String, dynamic>.from(row));
      }
    }
    result.sort(
      (a, b) => ((a['updated_at_ms'] as num?)?.toInt() ?? 0)
          .compareTo((b['updated_at_ms'] as num?)?.toInt() ?? 0),
    );
    return result;
  }

  @override
  Stream<RemoteChangeEvent> subscribeHouseholdChanges({
    required String householdId,
  }) {
    final s = _session;
    return server._realtimeBus.stream
        .where((e) => e.householdId == householdId)
        .where((e) => SyncConflictResolver.isRowVisibleToUser(
              rowHouseholdId: e.event.row['household_id'] as String?,
              rowOwnerUserId: e.event.row['owner_user_id'] as String?,
              visibility:
                  RecordVisibility.fromDb(e.event.row['visibility'] as String?),
              viewerHouseholdId: s?.householdId,
              viewerUserId: s?.userId,
            ))
        .map((e) => e.event);
  }
}

void main() {
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 22, 5, 0, 0),
  );

  group('Sub-Phase 4B — Supabase Config & 6-Digit SHA-256 Invite Rules', () {
    test('SupabaseConfig reads strictly from String.fromEnvironment with zero hardcoded secrets', () {
      expect(SupabaseConfig.isConfigured, isFalse);
      final src = File('lib/data/sync/supabase_config.dart').readAsStringSync();
      expect(src.contains("String.fromEnvironment('SUPABASE_URL')"), isTrue);
      expect(src.contains("String.fromEnvironment('SUPABASE_ANON_KEY')"), isTrue);
      expect(src.contains('.supabase.co'), isFalse);
      expect(src.contains('eyJhbGci'), isFalse);
    });

    test('6-digit invite code hashes with SHA-256, expires after 15 min, and enforces 2-user cap', () async {
      var now = DateTime.utc(2026, 12, 23, 2, 0, 0);
      final server = FakeSupabaseServer(nowUtc: () => now);
      addTearDown(server.dispose);

      final gwA = FakeSupabaseGateway(server);
      final gwB = FakeSupabaseGateway(server);
      final gwC = FakeSupabaseGateway(server);

      await gwA.signUpWithPassword(email: 'a@home.id', password: 'Password123!');
      final hhA = await gwA.createHousehold(name: 'Rumah Kita');
      final inv1 = await gwA.generateInviteCode(householdId: hhA.householdId!);

      expect(InviteCodeHelper.isValid6DigitCode(inv1.plaintextCode), isTrue);
      expect(inv1.codeHash.length, 64);
      expect(
        inv1.codeHash,
        InviteCodeHelper.hashInviteCode(inv1.plaintextCode),
      );
      expect(inv1.expiresAtUtc.difference(now), const Duration(minutes: 15));

      // Expired invite (> 15 min) MUST fail
      now = now.add(const Duration(minutes: 16));
      await gwB.signUpWithPassword(email: 'b@home.id', password: 'Password123!');
      await expectLater(
        gwB.joinHouseholdByCode(code: inv1.plaintextCode),
        throwsStateError,
      );

      // Fresh invite succeeds for Partner B
      final inv2 = await gwA.generateInviteCode(householdId: hhA.householdId!);
      final hhB = await gwB.joinHouseholdByCode(code: inv2.plaintextCode);
      expect(hhB.householdId, hhA.householdId);
      expect(hhB.role, 'partner');

      // Single-use & 2-member cap rejects User C
      await gwC.signUpWithPassword(email: 'c@home.id', password: 'Password123!');
      await expectLater(
        gwC.joinHouseholdByCode(code: inv2.plaintextCode),
        throwsStateError,
      );
      await expectLater(
        gwA.generateInviteCode(householdId: hhA.householdId!),
        throwsStateError,
      );
    });
  });

  group('Sub-Phase 4B — LWW Conflict Resolution, Tombstones & RLS Privacy Isolation', () {
    test('Deterministic LWW tie-breaker converges identically across devices', () {
      expect(
        SyncConflictResolver.resolveLww(
          localUpdatedAtMs: 1000,
          incomingUpdatedAtMs: 2000,
        ),
        LwwDecision.applyIncoming,
      );
      expect(
        SyncConflictResolver.resolveLww(
          localUpdatedAtMs: 2000,
          incomingUpdatedAtMs: 1000,
        ),
        LwwDecision.keepLocal,
      );
      // Equal ms: tombstone beats non-tombstone
      expect(
        SyncConflictResolver.resolveLww(
          localUpdatedAtMs: 2000,
          incomingUpdatedAtMs: 2000,
          localIsDeleted: false,
          incomingIsDeleted: true,
        ),
        LwwDecision.applyIncoming,
      );
      // Equal ms & status: higher actorId wins deterministically
      expect(
        SyncConflictResolver.resolveLww(
          localUpdatedAtMs: 2000,
          incomingUpdatedAtMs: 2000,
          localOwnerUserId: 'user_a',
          incomingOwnerUserId: 'user_b',
        ),
        LwwDecision.applyIncoming,
      );
      expect(
        SyncConflictResolver.resolveLww(
          localUpdatedAtMs: 2000,
          incomingUpdatedAtMs: 2000,
          localOwnerUserId: 'user_b',
          incomingOwnerUserId: 'user_a',
        ),
        LwwDecision.keepLocal,
      );
    });

    test('2-user sync enforces RLS privacy isolation, FIFO outbox order, LWW & tombstone deletes', () async {
      final server = FakeSupabaseServer();
      addTearDown(server.dispose);

      // Device A (Android Xiaomi 15T)
      final repoA = NaivesRepository.inMemory(clock: fixedClock);
      await repoA.init();
      await repoA.loadOrSeed(includeDemoData: true);
      final gwA = FakeSupabaseGateway(server);
      final syncA = SyncEngine(repository: repoA, gateway: gwA);

      // Device B (iPhone 16 Safari PWA)
      final repoB = NaivesRepository.inMemory(clock: fixedClock);
      await repoB.init();
      await repoB.loadOrSeed(includeDemoData: false);
      final gwB = FakeSupabaseGateway(server);
      final syncB = SyncEngine(repository: repoB, gateway: gwB);

      addTearDown(() async {
        await syncA.dispose();
        await syncB.dispose();
        await repoA.close();
        await repoB.close();
      });

      // 1. User A signs up, creates household, and adopts local books -> syncs to Supabase
      await syncA.signUp(email: 'husband@home.id', password: 'Password123!');
      final hhA = await syncA.createHousehold(name: 'Naives Home');
      expect(await repoA.countUnflushedOps(), 0);

      // 2. User A logs 1 SHARED tx and 1 PRIVATE tx
      final nowTs = fixedClock.nowIsoTimestamp();
      final sharedTxId = UuidV7.generate();
      final privateTxId = UuidV7.generate();

      await repoA.upsertTransaction(
        LedgerTransaction(
          id: sharedTxId,
          txDate: '2026-12-22',
          txType: TxType.expense,
          accountId: 'krom',
          amountIdr: 150000,
          categoryId: 'groceries',
          merchant: 'Superindo Shared Groceries',
          createdAt: nowTs,
          updatedAt: nowTs,
          visibility: RecordVisibility.shared,
        ),
      );
      await repoA.upsertTransaction(
        LedgerTransaction(
          id: privateTxId,
          txDate: '2026-12-22',
          txType: TxType.expense,
          accountId: 'krom',
          amountIdr: 500000,
          categoryId: 'lifestyle',
          merchant: 'Secret Anniversary Gift',
          createdAt: nowTs,
          updatedAt: nowTs,
          visibility: RecordVisibility.private,
        ),
      );

      // Test transient failure preserves FIFO order & retries cleanly
      server.failNextUpserts = 1;
      final firstFlush = await syncA.flushPendingOps();
      expect(firstFlush.pushed, 0);
      expect(firstFlush.failed, 1);
      expect(await repoA.countUnflushedOps(), 2);

      final retryFlush = await syncA.syncNow(reason: 'retry');
      expect(retryFlush.pushedOps, 2);
      expect(retryFlush.failedOps, 0);
      expect(await repoA.countUnflushedOps(), 0);

      // 3. Partner B joins via 6-digit invite code & pulls initial household delta
      final invite = await syncA.generatePartnerInvite();
      await syncB.signUp(email: 'wife@home.id', password: 'Password123!');
      final hhB = await syncB.joinHouseholdByCode(code: invite.plaintextCode);
      expect(hhB.householdId, hhA.householdId);

      // RLS Privacy Assertion: Partner B MUST see sharedTxId and MUST NEVER see privateTxId!
      final snapB = (await repoB.loadSnapshot())!;
      expect(snapB.transactions.any((t) => t.id == sharedTxId), isTrue);
      expect(snapB.transactions.any((t) => t.id == privateTxId), isFalse);

      // Defense-in-depth: even if a rogue private row were injected directly into local merge,
      // repository rejects it for Partner B!
      final leakedRow = await repoA.getRawEntityRow('transactions', privateTxId);
      final rogueApplied = await repoB.applyRemoteRowWithLww(
        table: 'transactions',
        row: leakedRow!,
        viewerHouseholdId: hhB.householdId!,
        viewerUserId: hhB.userId,
      );
      expect(rogueApplied, isFalse);

      // 4. LWW Conflict Resolution: Device B edits sharedTx with newer timestamp;
      //    stale write from Device A (older updated_at_ms) MUST NOT overwrite Device B!
      final sharedOnB = snapB.transactions.firstWhere((t) => t.id == sharedTxId);
      await repoB.upsertTransaction(
        sharedOnB.copyWith(merchant: 'Superindo Updated By Partner'),
      );
      await syncB.syncNow(reason: 'partner_edit');

      // Force Device A to pull Partner B's newer edit -> must apply cleanly!
      await syncA.syncNow(reason: 'pull_partner_edit');
      final sharedOnA = (await repoA.loadSnapshot())!
          .transactions
          .firstWhere((t) => t.id == sharedTxId);
      expect(sharedOnA.merchant, 'Superindo Updated By Partner');

      // Attempt to apply a stale incoming row with lower updated_at_ms -> must be rejected!
      final staleRejected = await repoA.applyRemoteRowWithLww(
        table: 'transactions',
        row: {
          ...sharedOnA.toDbMap(),
          'merchant': 'Stale Outdated Merchant',
          'updated_at_ms': sharedOnA.updatedAtMs - 5000,
        },
        viewerHouseholdId: hhA.householdId!,
        viewerUserId: hhA.userId,
      );
      expect(staleRejected, isFalse);
      expect(
        (await repoA.loadSnapshot())!
            .transactions
            .firstWhere((t) => t.id == sharedTxId)
            .merchant,
        'Superindo Updated By Partner',
      );

      // 5. Tombstone Soft-Delete + Realtime / Lifecycle Resumed Delta Pull:
      //    Suspend Device B's Realtime (simulating iOS Safari PWA backgrounding),
      //    delete sharedTx on Device A, push tombstone, then resume Device B!
      await syncB.stopRealtime();
      expect(syncB.isRealtimeSubscribed, isFalse);

      await repoA.deleteTransaction(sharedTxId);
      await syncA.syncNow(reason: 'delete_tombstone');

      // Device B resumes from background -> forces immediate delta pull + re-subscribes Realtime!
      final resumeReport = await syncB.onAppResumed();
      expect(resumeReport.reason, 'lifecycle_resumed');
      expect(resumeReport.appliedRows, greaterThanOrEqualTo(1));
      expect(syncB.isRealtimeSubscribed, isTrue);

      // sharedTx must now be absent from Device B's active snapshot, with tombstone intact in DB!
      final snapBAfterDelete = (await repoB.loadSnapshot())!;
      expect(snapBAfterDelete.transactions.any((t) => t.id == sharedTxId), isFalse);
      final rawTombstoneB = await repoB.getRawEntityRow('transactions', sharedTxId);
      expect(rawTombstoneB?['deleted_at_ms'], isNotNull);
      // Zero echo ops enqueued on Device B from applying remote tombstone!
      expect(await repoB.countUnflushedOps(), 0);

      // Stale upsert older than tombstone MUST NOT resurrect deleted record!
      final staleResurrect = await repoB.applyRemoteRowWithLww(
        table: 'transactions',
        row: {
          ...sharedOnB.toDbMap(),
          'deleted_at_ms': null,
          'updated_at_ms': (rawTombstoneB!['updated_at_ms'] as int) - 10,
        },
        viewerHouseholdId: hhB.householdId!,
        viewerUserId: hhB.userId,
      );
      expect(staleResurrect, isFalse);
    });

    testWidgets('NaivesShell triggers immediate delta pull on AppLifecycleState.resumed', (tester) async {
      final server = FakeSupabaseServer();
      addTearDown(server.dispose);

      final repo = NaivesRepository.inMemory(clock: fixedClock);
      final gw = FakeSupabaseGateway(server);
      final store = NaivesStore(
        repository: repo,
        notifications: NaivesNotificationService(
          clock: fixedClock,
          enabledForPlatform: false,
        ),
        syncGateway: gw,
        clock: fixedClock,
      );

      await tester.runAsync(() async {
        await store.init(includeDemoData: true, startWithSplash: false);
        await store.signUpHousehold(email: 'ios@home.id', password: 'Password123!');
        await store.createHousehold(name: 'iPhone PWA Test');
      });

      await tester.pumpWidget(
        NaivesAccountantApp(storeOverride: store, startWithSplash: false),
      );
      await tester.pump();

      final beforeCount = store.syncEngine.lifecycleResumedCount;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(store.syncEngine.lifecycleResumedCount, beforeCount + 1);

      await tester.runAsync(() async {
        await store.syncEngine.dispose();
        await repo.close();
      });
    });
  });

  group('Sub-Phase 4E — Auto-Identity & DB Relation Integrity', () {
    test('HouseholdIdentity maps native APK -> Vian (owner) and Web PWA -> Shella (partner)', () {
      final android = HouseholdIdentity.forPlatform(isWeb: false);
      final web = HouseholdIdentity.forPlatform(isWeb: true);
      expect(android.selfName, 'Vian');
      expect(android.partnerName, 'Shella');
      expect(android.preferredRole, 'owner');
      expect(web.selfName, 'Shella');
      expect(web.partnerName, 'Vian');
      expect(web.preferredRole, 'partner');
    });

    test('toPostgresRow coalesces nullable note to empty string and sortAccountsForFkOrder puts banks before CCs', () {
      for (final tbl in ['transactions', 'portfolio_activities', 'reconciliation_logs']) {
        final pg = SyncableTables.toPostgresRow(tbl, {'id': 'x', 'note': null});
        expect(pg['note'], '');
      }
      final ordered = SyncableTables.sortAccountsForFkOrder<Map<String, Object?>>(
        [
          {'id': 'cc_bri', 'default_funding_account_id': 'bri'},
          {'id': 'cc_bca', 'default_funding_account_id': 'bca'},
          {'id': 'bri', 'default_funding_account_id': null},
          {'id': 'bca', 'default_funding_account_id': null},
        ],
        (r) => r['default_funding_account_id'] as String?,
      );
      expect(ordered.map((r) => r['id']).toList(), ['bri', 'bca', 'cc_bri', 'cc_bca']);
    });

    test('Zero-invite auto-join links Vian & Shella, blocks 3rd user, and prevents seed overwrite', () async {
      final server = FakeSupabaseServer();
      final repoVian = NaivesRepository.inMemory();
      final repoShella = NaivesRepository.inMemory();
      final repoStranger = NaivesRepository.inMemory();
      await repoVian.init();
      await repoShella.init();
      await repoStranger.init();

      final snapV = await repoVian.loadOrSeed(includeDemoData: false);
      await repoShella.loadOrSeed(includeDemoData: false);
      await repoStranger.loadOrSeed(includeDemoData: false);

      // Vian customizes krom opening balance before connecting.
      final kromVian = snapV.accounts.firstWhere((a) => a.id == 'krom');
      await repoVian.upsertAccount(
        kromVian.copyWith(openingBalanceIdr: 99999999),
      );

      final syncVian = SyncEngine(
        repository: repoVian,
        gateway: FakeSupabaseGateway(server),
        autoJoinDefaultHousehold: true,
        defaultIdentity: HouseholdIdentity.vianAndroid,
      );
      final syncShella = SyncEngine(
        repository: repoShella,
        gateway: FakeSupabaseGateway(server),
        autoJoinDefaultHousehold: true,
        defaultIdentity: HouseholdIdentity.shellaWeb,
      );
      final syncStranger = SyncEngine(
        repository: repoStranger,
        gateway: FakeSupabaseGateway(server),
        autoJoinDefaultHousehold: true,
        defaultIdentity: HouseholdIdentity.shellaWeb,
      );

      // Vian signs up -> auto-creates & joins 'Vian & Shella' as owner.
      final vSess = await syncVian.signUp(email: 'vian@example.com', password: 'password123');
      expect(vSess.householdId, 'naives-household-main');
      expect(vSess.householdName, 'Vian & Shella');
      expect(vSess.role, 'owner');
      expect(vSess.displayName, 'Vian');

      // Shella signs up on Web -> auto-joins SAME household as partner without any code!
      final sSess = await syncShella.signUp(email: 'shella@example.com', password: 'password123');
      expect(sSess.householdId, 'naives-household-main');
      expect(sSess.role, 'partner');
      expect(sSess.displayName, 'Shella');

      // Seed-collision protection: Shella MUST receive Vian's 99,999,999 krom balance!
      final shellaSnap = await repoShella.loadSnapshot();
      final kromOnShella = shellaSnap!.accounts.firstWhere((a) => a.id == 'krom');
      expect(kromOnShella.openingBalanceIdr, 99999999);

      // 3rd user MUST be blocked by strict 2-member household cap.
      await expectLater(
        syncStranger.signUp(email: 'stranger@example.com', password: 'password123'),
        throwsA(predicate((e) => e.toString().contains('2 members'))),
      );

      await syncVian.dispose();
      await syncShella.dispose();
      await syncStranger.dispose();
      await repoVian.close();
      await repoShella.close();
      await repoStranger.close();
      server.dispose();
    });

    test('Editing a split-tender transaction enqueues delete tombstones for removed splits', () async {
      final repo = NaivesRepository.inMemory(
        householdId: 'naives-household-main',
        ownerUserId: 'user-vian',
      );
      await repo.init();
      final snap = await repo.loadOrSeed(includeDemoData: false);
      final catId = snap.categories.first.id;

      final txId = UuidV7.generate();
      final sp1 = TransactionSplit(
        id: 'sp-1',
        transactionId: txId,
        accountId: 'gopay',
        amountIdr: 40000,
      );
      final sp2 = TransactionSplit(
        id: 'sp-2',
        transactionId: txId,
        accountId: 'shopeepay',
        amountIdr: 60000,
      );
      final tx = LedgerTransaction(
        id: txId,
        txDate: '2026-12-23',
        txType: TxType.expense,
        accountId: 'gopay',
        amountIdr: 100000,
        categoryId: catId,
        merchant: 'Lunch Split',
        createdAt: '2026-12-23T10:00:00+07:00',
        updatedAt: '2026-12-23T10:00:00+07:00',
        splits: [sp1, sp2],
      );
      await repo.upsertTransaction(tx);

      // Remove sp-2 and put full 100000 on sp-1.
      await repo.upsertTransaction(
        tx.copyWith(
          splits: [TransactionSplit(id: 'sp-1', transactionId: txId, accountId: 'gopay', amountIdr: 100000)],
        ),
      );

      final ops = await repo.loadFlushablePendingOps();
      final sp2DeleteOps = ops.where(
        (o) => o.entityTable == 'transaction_splits' && o.entityId == 'sp-2' && o.opType == PendingOpType.delete,
      );
      expect(sp2DeleteOps.length, 1);

      await repo.close();
    });

    test('flushPendingOps handles 23505 duplicate source_hash, orphaned 42501 shared retry, and purged delete without wedging queue', () async {
      final server = FakeSupabaseServer();
      final repo = NaivesRepository.inMemory();
      await repo.init();
      final snap = await repo.loadOrSeed(includeDemoData: false);
      final catId = snap.categories.first.id;

      final baseGateway = FakeSupabaseGateway(server);
      final retryLog = <({String table, String id, String? owner})>[];
      var throwDupOnce = true;
      var throwOrphan42501Once = true;

      final gw = _InterceptingGateway(
        baseGateway,
        onUpsert: (table, row) async {
          final id = row['id'] as String?;
          final owner = row['owner_user_id'] as String?;
          if (id == 'tx-dup' && throwDupOnce) {
            throwDupOnce = false;
            throw StateError('PostgrestException(code: 23505, message: duplicate key violates idx_pg_tx_source_hash_active)');
          }
          if (id == 'tx-orphan' && throwOrphan42501Once) {
            throwOrphan42501Once = false;
            retryLog.add((table: table, id: id!, owner: owner));
            throw StateError('PostgrestException(code: 42501, message: new row violates row-level security policy for table "transactions")');
          }
          if (id == 'tx-orphan') {
            retryLog.add((table: table, id: id!, owner: owner));
          }
          // Verify household_id is always forced to active household
          expect(row['household_id'], 'naives-household-main');
          await baseGateway.upsertRemoteRow(table: table, row: row);
        },
      );

      final engine = SyncEngine(
        repository: repo,
        gateway: gw,
        autoJoinDefaultHousehold: true,
        defaultIdentity: HouseholdIdentity.shellaWeb,
      );
      final sess = await engine.signUp(
        email: 'shella@example.com',
        password: 'password123',
      );

      // Enqueue a tx with duplicate source_hash (simulates 23505)
      await repo.upsertTransaction(
        LedgerTransaction(
          id: 'tx-dup',
          txDate: '2026-12-23',
          txType: TxType.expense,
          accountId: 'bri',
          amountIdr: 10000,
          categoryId: catId,
          merchant: 'Dup CSV',
          sourceHash: 'dup-hash-1',
          householdId: 'stale-hh-old',
          createdAt: '2026-12-23T10:00:00+07:00',
          updatedAt: '2026-12-23T10:00:00+07:00',
        ),
      );
      // Enqueue a shared tx with orphaned owner_user_id (simulates 42501 retry)
      await repo.upsertTransaction(
        LedgerTransaction(
          id: 'tx-orphan',
          txDate: '2026-12-23',
          txType: TxType.expense,
          accountId: 'bri',
          amountIdr: 20000,
          categoryId: catId,
          merchant: 'Orphan Shared',
          householdId: 'stale-hh-old',
          ownerUserId: '99999999-9999-4999-8999-999999999999',
          visibility: RecordVisibility.shared,
          createdAt: '2026-12-23T10:01:00+07:00',
          updatedAt: '2026-12-23T10:01:00+07:00',
        ),
      );
      // Enqueue a purged local delete op (no row in SQLite)
      await repo.driftDb.insertIgnoreRow('pending_ops', {
        'op_id': UuidV7.generate(),
        'entity_table': 'transactions',
        'entity_id': 'tx-purged-missing',
        'op_type': 'delete',
        'payload_json': '{"id":"tx-purged-missing"}',
        'household_id': 'stale-hh-old',
        'owner_user_id': sess.userId,
        'updated_at_ms': 9999,
        'created_at_ms': DateTime.now().toUtc().millisecondsSinceEpoch + 5000,
        'retry_count': 0,
        'status': 'pending',
      });

      final res = await engine.flushPendingOps();
      expect(res.failed, 0, reason: 'Queue must drain cleanly: ${res.lastError}');
      expect(retryLog.length, 2);
      expect(retryLog.first.owner, '99999999-9999-4999-8999-999999999999');
      expect(retryLog.last.owner, sess.userId);
      expect(await repo.countUnflushedOps(), 0);

      await engine.dispose();
      await repo.close();
      server.dispose();
    });

    test('UuidV7 preserves full 48-bit Unix ms timestamp without 32-bit truncation', () {
      const sampleMs = 1798007000123; // Dec 2026
      final id = UuidV7.generate(timestampMs: sampleMs);
      expect(UuidV7.isValid(id), isTrue, reason: 'Invalid UUIDv7: $id');
      expect(id.startsWith('0000'), isFalse, reason: 'Top 16 bits zeroed: $id');
      expect(UuidV7.extractTimestampMs(id), sampleMs);
    });

    test('flushPendingOps sorts child ops after parents, recovers in_flight ops, and self-heals 23503 FK errors', () async {
      final server = FakeSupabaseServer();
      final repo = NaivesRepository.inMemory();
      await repo.init();
      final snap = await repo.loadOrSeed(includeDemoData: false);
      final catId = snap.categories.first.id;
      final baseGateway = FakeSupabaseGateway(server);

      final gw = _InterceptingGateway(
        baseGateway,
        onUpsert: (table, row) async {
          // Enforce real Postgres-style FK check for transactions -> accounts & categories & self-FK accounts.
          if (table == 'accounts') {
            final funding = row['default_funding_account_id'] as String?;
            if (funding != null && !server.tables['accounts']!.containsKey('${row['household_id']}:$funding')) {
              throw StateError('PostgrestException(code: 23503, message: violates foreign key constraint "accounts_default_funding_account_id_fkey", details: Key is not present in table "accounts".)');
            }
          }
          if (table == 'transactions') {
            final accId = row['account_id'] as String;
            final cId = row['category_id'] as String;
            if (!server.tables['accounts']!.containsKey('${row['household_id']}:$accId')) {
              throw StateError('PostgrestException(code: 23503, message: violates foreign key constraint "transactions_account_id_fkey", details: Key is not present in table "accounts".)');
            }
            if (!server.tables['categories']!.containsKey('${row['household_id']}:$cId')) {
              throw StateError('PostgrestException(code: 23503, message: violates foreign key constraint "transactions_category_id_fkey", details: Key is not present in table "categories".)');
            }
          }
          await baseGateway.upsertRemoteRow(table: table, row: row);
        },
      );

      final engine = SyncEngine(
        repository: repo,
        gateway: gw,
        autoJoinDefaultHousehold: true,
        defaultIdentity: HouseholdIdentity.shellaWeb,
      );
      final sess = await engine.signUp(
        email: 'shella@example.com',
        password: 'password123',
      );

      // Simulate wiped remote tables (missing categories & accounts) while local SQLite has them!
      server.tables['categories']!.clear();
      server.tables['accounts']!.clear();
      server.tables['transactions']!.clear();

      // Queue ONLY a transaction referencing cc_bri (which itself references bri!) and mark it in_flight.
      final tx = LedgerTransaction(
        id: UuidV7.generate(),
        txDate: '2026-12-23',
        txType: TxType.expense,
        accountId: 'cc_bri',
        amountIdr: 50000,
        categoryId: catId,
        merchant: 'FK Self-Heal Test',
        createdAt: '2026-12-23T14:00:00+07:00',
        updatedAt: '2026-12-23T14:00:00+07:00',
        householdId: sess.householdId,
        ownerUserId: sess.userId,
      );
      await repo.upsertTransaction(tx);
      final opsBefore = await repo.loadPendingOps();
      await repo.markPendingOpStatus(opsBefore.first.opId, PendingOpStatus.inFlight);

      // Must recover in_flight op, catch 23503, push category -> bri -> cc_bri -> tx, and drain cleanly!
      final res = await engine.flushPendingOps();
      expect(res.failed, 0, reason: 'Self-heal must resolve 23503: ${res.lastError}');
      expect(await repo.countUnflushedOps(), 0);
      expect(server.tables['categories']!.containsKey('${sess.householdId}:$catId'), isTrue);
      expect(server.tables['accounts']!.containsKey('${sess.householdId}:bri'), isTrue);
      expect(server.tables['accounts']!.containsKey('${sess.householdId}:cc_bri'), isTrue);
      expect(server.tables['transactions']!.containsKey('${sess.householdId}:${tx.id}'), isTrue);

      await engine.dispose();
      await repo.close();
      server.dispose();
    });
  });
}

class _InterceptingGateway implements HouseholdSyncGateway {
  _InterceptingGateway(this._inner, {required this.onUpsert});

  final HouseholdSyncGateway _inner;
  final Future<void> Function(String table, Map<String, dynamic> row) onUpsert;

  @override
  bool get isConfigured => _inner.isConfigured;
  @override
  HouseholdSession? get currentSession => _inner.currentSession;
  @override
  Future<HouseholdSession?> restoreSession() => _inner.restoreSession();
  @override
  Future<HouseholdSession> signInWithPassword({required String email, required String password}) =>
      _inner.signInWithPassword(email: email, password: password);
  @override
  Future<HouseholdSession> signUpWithPassword({required String email, required String password, String displayName = ''}) =>
      _inner.signUpWithPassword(email: email, password: password, displayName: displayName);
  @override
  Future<void> signOut() => _inner.signOut();
  @override
  Future<HouseholdSession> createHousehold({required String name, String displayName = ''}) =>
      _inner.createHousehold(name: name, displayName: displayName);
  @override
  Future<HouseholdSession> ensureDefaultHousehold({String displayName = '', String preferredRole = 'owner'}) =>
      _inner.ensureDefaultHousehold(displayName: displayName, preferredRole: preferredRole);
  @override
  Future<HouseholdInviteResult> generateInviteCode({required String householdId, int ttlMinutes = 15}) =>
      _inner.generateInviteCode(householdId: householdId, ttlMinutes: ttlMinutes);
  @override
  Future<HouseholdSession> joinHouseholdByCode({required String code, String displayName = ''}) =>
      _inner.joinHouseholdByCode(code: code, displayName: displayName);
  @override
  Future<void> upsertRemoteRow({required String table, required Map<String, dynamic> row}) =>
      onUpsert(table, row);
  @override
  Future<List<Map<String, dynamic>>> fetchDeltaRows({required String table, required String householdId, required int sinceMs}) =>
      _inner.fetchDeltaRows(table: table, householdId: householdId, sinceMs: sinceMs);
  @override
  Stream<RemoteChangeEvent> subscribeHouseholdChanges({required String householdId}) =>
      _inner.subscribeHouseholdChanges(householdId: householdId);
}
