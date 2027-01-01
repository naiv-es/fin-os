import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/data/sync/supabase_config.dart';
import 'package:fin_os/data/sync/sync_engine.dart';
import 'package:fin_os/data/sync/sync_remote_gateway.dart';
import 'package:fin_os/domain/csv_dedupe_engine.dart';
import 'package:fin_os/domain/ledger_engine.dart';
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
  final Map<String, String> displayNameByUser = {};
  final Map<String, int> ledgerEpochByHousehold = {};
  int nextSyncSeq = 0;
  bool failNextFetchDelta = false;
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
    if (displayName.trim().isNotEmpty) {
      server.displayNameByUser[uid] = displayName.trim();
    }
    _session = HouseholdSession(
      userId: uid,
      email: normalized,
      displayName: server.displayNameByUser[uid],
    );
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
      displayName: server.displayNameByUser[u.userId],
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
    if (displayName.trim().isNotEmpty) {
      server.displayNameByUser[s.userId] = displayName.trim();
    }
    server.ledgerEpochByHousehold[hhId] = 0;
    _session = s.copyWith(
      householdId: hhId,
      householdName: name.trim(),
      role: 'owner',
      displayName: server.displayNameByUser[s.userId],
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
      final existingName = server.displayNameByUser[s.userId];
      _session = s.copyWith(
        householdId: hh.id,
        householdName: hh.name,
        role: existingMem.role,
        displayName: (existingName != null && existingName.isNotEmpty)
            ? existingName
            : (displayName.trim().isEmpty ? s.displayName : displayName.trim()),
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
    final resolvedName = displayName.trim().isEmpty ? 'Member' : displayName.trim();
    server.memberByUser[s.userId] = (householdId: hhId, role: role);
    server.displayNameByUser[s.userId] = resolvedName;
    server.ledgerEpochByHousehold.putIfAbsent(hhId, () => 0);
    _session = s.copyWith(
      householdId: hhId,
      householdName: hhName,
      role: role,
      displayName: resolvedName,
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
    final serverNowMs = server._nowUtc().millisecondsSinceEpoch;
    var incomingMs = (row['updated_at_ms'] as num?)?.toInt() ?? 0;
    if (incomingMs <= 0 || incomingMs > serverNowMs + 60000) {
      incomingMs = serverNowMs;
    }

    server.upsertLog.add((
      table: table,
      id: row[keyCol].toString(),
      updatedAtMs: incomingMs,
    ));

    final actorName = server.displayNameByUser[s.userId] ?? 'Member';
    final saved = Map<String, dynamic>.from(row);

    // Mirror Postgres v4.5 `stamp_sync_metadata_on_insert` + `enforce_lww_updated_at_ms`
    if (existing != null) {
      final existingMs = (existing['updated_at_ms'] as num?)?.toInt() ?? 0;
      if (incomingMs < existingMs) {
        return; // Stale write returns NULL without bumping sync_seq or Realtime
      }
      if (incomingMs == existingMs &&
          existing['deleted_at_ms'] != null &&
          saved['deleted_at_ms'] == null) {
        return; // Tombstone wins on equal ms
      }
      saved['owner_user_id'] = existing['owner_user_id'];
      saved['household_id'] = existing['household_id'];
      saved['created_by_user_id'] =
          existing['created_by_user_id'] ?? existing['owner_user_id'];
      saved['created_by_name'] = existing['created_by_name'] ?? '';
      if (s.userId != existing['owner_user_id']) {
        saved['visibility'] = existing['visibility'];
      }
      saved['updated_by_user_id'] = s.userId;
      saved['updated_by_name'] = actorName;
    } else {
      saved['created_by_user_id'] = s.userId;
      saved['created_by_name'] = actorName;
      saved['updated_by_user_id'] = s.userId;
      saved['updated_by_name'] = actorName;
    }

    saved['updated_at_ms'] = incomingMs;
    saved['server_updated_at_ms'] = serverNowMs;
    saved['sync_seq'] = ++server.nextSyncSeq;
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
    if (server.failNextFetchDelta) {
      server.failNextFetchDelta = false;
      throw StateError('Simulated fetchDeltaRows network outage');
    }
    final s = _session;
    if (s == null || s.householdId != householdId) {
      return const [];
    }
    final store = server.tables[table]!;
    final result = <Map<String, dynamic>>[];
    for (final row in store.values) {
      final ts = (row['server_updated_at_ms'] as num?)?.toInt() ??
          (row['updated_at_ms'] as num?)?.toInt() ??
          0;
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
    result.sort((a, b) {
      final ta = (a['server_updated_at_ms'] as num?)?.toInt() ?? 0;
      final tb = (b['server_updated_at_ms'] as num?)?.toInt() ?? 0;
      final cmp = ta.compareTo(tb);
      if (cmp != 0) return cmp;
      return ((a['sync_seq'] as num?)?.toInt() ?? 0)
          .compareTo((b['sync_seq'] as num?)?.toInt() ?? 0);
    });
    return result;
  }

  @override
  Future<
      ({bool reachable, bool supportsV45, int schemaVersion, int? serverNowMs})?>
      probeCloudHealth() async => (
            reachable: true,
            supportsV45: true,
            schemaVersion: 51,
            serverNowMs: server._nowUtc().millisecondsSinceEpoch,
          );

  @override
  Future<int?> fetchServerNowMs() async =>
      server._nowUtc().millisecondsSinceEpoch;

  @override
  Future<int?> fetchHouseholdLedgerEpoch({required String householdId}) async =>
      server.ledgerEpochByHousehold[householdId] ?? 0;

  @override
  Future<Map<String, String>> fetchHouseholdMemberNames({
    required String householdId,
  }) async {
    final out = <String, String>{};
    for (final entry in server.memberByUser.entries) {
      if (entry.value.householdId == householdId) {
        final name = server.displayNameByUser[entry.key];
        if (name != null && name.isNotEmpty) {
          out[entry.key] = name;
        }
      }
    }
    return out;
  }

  @override
  Future<int> resetHouseholdLedger({required String householdId}) async {
    final s = _session;
    if (s == null || s.householdId != householdId) {
      throw StateError('Not a member of this household');
    }
    for (final tbl in SyncableTables.ordered) {
      server.tables[tbl]!.removeWhere(
        (_, r) => r['household_id'] == householdId,
      );
    }
    final nextEpoch = (server.ledgerEpochByHousehold[householdId] ?? 0) + 1;
    server.ledgerEpochByHousehold[householdId] = nextEpoch;
    return nextEpoch;
  }

  @override
  Stream<RemoteChangeEvent> subscribeHouseholdChanges({
    required String householdId,
    void Function(String status)? onStatus,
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

  group('Sub-Phase 4.5 — Server Timestamps, Attribution, Epoch Reset & Multi-Device Fuzz', () {
    test('Zero-state default startup seeds zero dummy transactions, cicilan, holdings, or closings', () async {
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      final store = NaivesStore(
        repository: repo,
        notifications: NaivesNotificationService(
          clock: fixedClock,
          enabledForPlatform: false,
        ),
        clock: fixedClock,
      );
      await store.init(startWithSplash: false); // default includeDemoData MUST be false!
      expect(store.snapshot.transactions, isEmpty);
      expect(store.snapshot.cicilanPlans, isEmpty);
      expect(store.snapshot.recurringRules, isEmpty);
      expect(store.snapshot.holdings, isEmpty);
      expect(store.snapshot.monthlyClosings, isEmpty);
      expect(store.snapshot.pendingCaptures, isEmpty);
      expect(
        store.snapshot.accounts.every((a) => a.openingBalanceIdr == 0 && a.lastReconciledAt == null),
        isTrue,
      );
      await repo.close();
      store.dispose();
    });

    test('Server-assigned cursor sync catches skewed-clock writes & Realtime never skips missed rows', () async {
      final serverTime = DateTime.utc(2026, 12, 23, 8, 0, 0);
      final server = FakeSupabaseServer(nowUtc: () => serverTime);
      final repoVian = NaivesRepository.inMemory(clock: fixedClock);
      final repoShella = NaivesRepository.inMemory(clock: fixedClock);
      await repoVian.init();
      await repoShella.init();
      await repoVian.loadOrSeed(includeDemoData: false);
      await repoShella.loadOrSeed(includeDemoData: false);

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
      final vSess = await syncVian.signUp(email: 'vian@home.id', password: 'password123');
      final sSess = await syncShella.signUp(email: 'shella@home.id', password: 'password123');

      // Pause Shella's Realtime to simulate missed intermediate write.
      await syncShella.stopRealtime();

      // Vian writes tx_missed with a client clock skewed 10 minutes in the PAST.
      final missedTx = LedgerTransaction(
        id: UuidV7.generate(),
        txDate: '2026-12-23',
        txType: TxType.expense,
        accountId: 'cc_bri',
        amountIdr: 30000,
        categoryId: 'coffee',
        merchant: 'Missed Earlier Tx',
        createdAt: '2026-12-23T14:50:00+07:00',
        updatedAt: '2026-12-23T14:50:00+07:00',
        householdId: vSess.householdId,
        ownerUserId: vSess.userId,
        updatedAtMs: serverTime.millisecondsSinceEpoch - 600000,
      );
      await repoVian.upsertTransaction(missedTx);
      await syncVian.syncNow(reason: 'vian_skewed_past');

      // Simulate an out-of-order Realtime event arriving on Shella with a FUTURE client timestamp!
      final laterFutureRow = {
        ...missedTx.toDbMap(),
        'id': 'tx_rt_future',
        'merchant': 'Realtime Future Clock',
        'updated_at_ms': serverTime.millisecondsSinceEpoch + 900000,
        'server_updated_at_ms': serverTime.millisecondsSinceEpoch + 5000,
        'sync_seq': 999,
      };
      await syncShella.handleRealtimeEvent(
        RemoteChangeEvent(table: 'transactions', row: laterFutureRow),
      );
      // Cursor MUST NOT have jumped ahead because of a single Realtime event!
      expect(syncShella.syncCursors['transactions'] ?? 0, lessThan(serverTime.millisecondsSinceEpoch + 5000));

      // Now Shella runs pullDelta -> MUST catch tx_missed even though client clock was -10m!
      await syncShella.pullDelta();
      final snapS = (await repoShella.loadSnapshot())!;
      expect(snapS.transactions.any((t) => t.id == missedTx.id), isTrue);

      // Verify immutable creator attribution: Shella logs on Vian's cc_bri -> stamped Shella!
      final shellaEntryId = UuidV7.generate();
      await repoShella.upsertTransaction(
        LedgerTransaction(
          id: shellaEntryId,
          txDate: '2026-12-23',
          txType: TxType.expense,
          accountId: 'cc_bri',
          amountIdr: 45000,
          categoryId: 'coffee',
          merchant: 'Shella Web Entry',
          createdAt: '2026-12-23T15:00:00+07:00',
          updatedAt: '2026-12-23T15:00:00+07:00',
        ),
      );
      await syncShella.syncNow(reason: 'shella_push');
      await syncVian.syncNow(reason: 'vian_pull');

      final onVian = (await repoVian.loadSnapshot())!
          .transactions
          .firstWhere((t) => t.id == shellaEntryId);
      expect(onVian.createdByUserId, sSess.userId);
      expect(onVian.createdByName, 'Shella');
      expect(onVian.updatedByName, 'Shella');

      // Vian edits Shella's shared entry -> creator stays Shella, updater becomes Vian!
      await repoVian.upsertTransaction(
        onVian.copyWith(merchant: 'Shella Entry Edited By Vian'),
      );
      await syncVian.syncNow(reason: 'vian_edit');
      await syncShella.syncNow(reason: 'shella_pull_edit');

      final onShellaAfter = (await repoShella.loadSnapshot())!
          .transactions
          .firstWhere((t) => t.id == shellaEntryId);
      expect(onShellaAfter.merchant, 'Shella Entry Edited By Vian');
      expect(onShellaAfter.createdByName, 'Shella');
      expect(onShellaAfter.updatedByName, 'Vian');

      await syncVian.dispose();
      await syncShella.dispose();
      await repoVian.close();
      await repoShella.close();
      server.dispose();
    });

    test('Unflushed pending_ops are protected from older/equal remote overwrites and superseded by newer', () async {
      final repo = NaivesRepository.inMemory(
        clock: fixedClock,
        householdId: 'naives-household-main',
        ownerUserId: 'user-shella',
      );
      await repo.init();
      repo.setSyncIdentity(
        householdId: 'naives-household-main',
        ownerUserId: 'user-shella',
        actorDisplayName: 'Shella',
      );
      await repo.loadOrSeed(includeDemoData: false);

      final tx = LedgerTransaction(
        id: 'tx-offline-1',
        txDate: '2026-12-23',
        txType: TxType.expense,
        accountId: 'krom',
        amountIdr: 50000,
        categoryId: 'coffee',
        merchant: 'Offline Local Edit',
        createdAt: '2026-12-23T10:00:00+07:00',
        updatedAt: '2026-12-23T10:00:00+07:00',
      );
      await repo.upsertTransaction(tx);
      final localSaved = (await repo.loadSnapshot())!
          .transactions
          .firstWhere((t) => t.id == 'tx-offline-1');

      // Incoming remote row with SAME timestamp must NOT clobber offline edit.
      final rejected = await repo.applyRemoteRowWithLww(
        table: 'transactions',
        row: {
          ...localSaved.toDbMap(),
          'merchant': 'Remote Equal Clobber',
          'updated_at_ms': localSaved.updatedAtMs,
        },
        viewerHouseholdId: 'naives-household-main',
        viewerUserId: 'user-shella',
      );
      expect(rejected, isFalse);
      expect(
        (await repo.loadSnapshot())!
            .transactions
            .firstWhere((t) => t.id == 'tx-offline-1')
            .merchant,
        'Offline Local Edit',
      );
      expect(await repo.countUnflushedOps(), 1);

      // Incoming strictly NEWER remote row wins AND supersedes stale local pending_op.
      final applied = await repo.applyRemoteRowWithLww(
        table: 'transactions',
        row: {
          ...localSaved.toDbMap(),
          'merchant': 'Partner Newer Edit',
          'updated_at_ms': localSaved.updatedAtMs + 5000,
        },
        viewerHouseholdId: 'naives-household-main',
        viewerUserId: 'user-shella',
      );
      expect(applied, isTrue);
      expect(
        (await repo.loadSnapshot())!
            .transactions
            .firstWhere((t) => t.id == 'tx-offline-1')
            .merchant,
        'Partner Newer Edit',
      );
      expect(await repo.countUnflushedOps(), 0);
      await repo.close();
    });

    test('ledger_epoch cloud reset wipes cached dummy rows on partner instead of resurrecting them', () async {
      final server = FakeSupabaseServer();
      final repoVian = NaivesRepository.inMemory(clock: fixedClock);
      final repoShella = NaivesRepository.inMemory(clock: fixedClock);
      await repoVian.init();
      await repoShella.init();
      // Deliberately load dummy demo data on BOTH devices first!
      await repoVian.loadOrSeed(includeDemoData: true);
      await repoShella.loadOrSeed(includeDemoData: true);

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
      await syncVian.signUp(email: 'vian@home.id', password: 'password123');
      await syncShella.signUp(email: 'shella@home.id', password: 'password123');

      expect((await repoVian.loadSnapshot())!.transactions, isNotEmpty);
      expect(server.tables['transactions']!, isNotEmpty);

      // Shella queues a stale offline dummy tx while offline.
      await syncShella.stopRealtime();
      await repoShella.upsertTransaction(
        LedgerTransaction(
          id: UuidV7.generate(),
          txDate: '2026-12-23',
          txType: TxType.expense,
          accountId: 'krom',
          amountIdr: 99000,
          categoryId: 'coffee',
          merchant: 'Old Stale Dummy Tx',
          createdAt: '2026-12-23T10:00:00+07:00',
          updatedAt: '2026-12-23T10:00:00+07:00',
        ),
      );
      expect(await repoShella.countUnflushedOps(), greaterThan(0));

      // Vian resets cloud + local household to zero!
      final newEpoch = await syncVian.resetCloudAndLocalLedger();
      expect(newEpoch, 1);
      expect(server.tables['transactions']!, isEmpty);
      expect((await repoVian.loadSnapshot())!.transactions, isEmpty);

      // Shella comes back online and syncs -> MUST auto-wipe and NOT resurrect dummy tx!
      final report = await syncShella.syncNow(reason: 'reconnect_after_reset');
      expect(report.reason, 'epoch_reset:1');
      expect((await repoShella.loadSnapshot())!.transactions, isEmpty);
      expect(await repoShella.countUnflushedOps(), 0);
      expect(server.tables['transactions']!, isEmpty);

      await syncVian.dispose();
      await syncShella.dispose();
      await repoVian.close();
      await repoShella.close();
      server.dispose();
    });

    test('Fail-safe initial remote PK probe aborts adoption on transient network error', () async {
      final server = FakeSupabaseServer();
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      await repo.init();
      await repo.loadOrSeed(includeDemoData: false);

      server.failNextFetchDelta = true;
      final engine = SyncEngine(
        repository: repo,
        gateway: FakeSupabaseGateway(server),
        autoJoinDefaultHousehold: true,
        defaultIdentity: HouseholdIdentity.shellaWeb,
      );
      await engine.signUp(email: 'shella@home.id', password: 'password123');
      expect(engine.state, SyncEngineState.error);
      expect(await repo.countUnflushedOps(), 0);
      expect(server.tables['accounts']!, isEmpty);

      await engine.dispose();
      await repo.close();
      server.dispose();
    });

    test('60-step randomized 2-device sync fuzz converges identically with exact accounting invariants', () async {
      final server = FakeSupabaseServer();
      final rng = Random(20261223);
      final repoVian = NaivesRepository.inMemory(clock: fixedClock);
      final repoShella = NaivesRepository.inMemory(clock: fixedClock);
      await repoVian.init();
      await repoShella.init();
      await repoVian.loadOrSeed(includeDemoData: false);
      await repoShella.loadOrSeed(includeDemoData: false);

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
      await syncVian.signUp(email: 'vian@home.id', password: 'password123');
      await syncShella.signUp(email: 'shella@home.id', password: 'password123');
      // Disconnect Realtime so we torture-test pure delta/LWW convergence under offline bursts.
      await syncVian.stopRealtime();
      await syncShella.stopRealtime();

      const accIds = ['krom', 'bca', 'bri', 'cc_bri', 'gopay', 'shopeepay'];
      final createdIds = <String>[];
      final nowTs = fixedClock.nowIsoTimestamp();

      for (var step = 0; step < 60; step++) {
        final actorRepo = rng.nextBool() ? repoVian : repoShella;
        final actorSync = actorRepo == repoVian ? syncVian : syncShella;
        final action = rng.nextInt(5);

        if (action <= 2 || createdIds.isEmpty) {
          final id = UuidV7.generate();
          createdIds.add(id);
          final isTransfer = action == 1;
          final fromAcc = accIds[rng.nextInt(accIds.length)];
          final toAcc = accIds.firstWhere((a) => a != fromAcc);
          await actorRepo.upsertTransaction(
            LedgerTransaction(
              id: id,
              txDate: WibClock.dateInYm('2026-12', (rng.nextInt(25) + 1)),
              txType: isTransfer ? TxType.transfer : (action == 2 ? TxType.income : TxType.expense),
              accountId: fromAcc,
              toAccountId: isTransfer ? toAcc : null,
              amountIdr: (rng.nextInt(500) + 5) * 1000,
              feeIdr: isTransfer && rng.nextBool() ? 2500 : 0,
              categoryId: isTransfer ? 'transfer' : (action == 2 ? 'income' : 'coffee'),
              merchant: 'Fuzz $step',
              createdAt: nowTs,
              updatedAt: nowTs,
              visibility: RecordVisibility.shared,
            ),
          );
        } else if (action == 3) {
          final targetId = createdIds[rng.nextInt(createdIds.length)];
          final snap = (await actorRepo.loadSnapshot())!;
          final matches = snap.transactions.where((t) => t.id == targetId);
          if (matches.isNotEmpty) {
            await actorRepo.upsertTransaction(
              matches.first.copyWith(
                merchant: 'Edited $step',
                amountIdr: (rng.nextInt(300) + 10) * 1000,
              ),
            );
          }
        } else {
          final targetId = createdIds[rng.nextInt(createdIds.length)];
          await actorRepo.deleteTransaction(targetId);
        }

        // Randomly interleave syncs on either device
        if (rng.nextInt(3) == 0) {
          await actorSync.syncNow(reason: 'fuzz_$step');
        }
      }

      // Final full bidirectional convergence passes
      await syncVian.syncNow(reason: 'final_v1');
      await syncShella.syncNow(reason: 'final_s1');
      await syncVian.syncNow(reason: 'final_v2');
      await syncShella.syncNow(reason: 'final_s2');

      expect(await repoVian.countUnflushedOps(), 0);
      expect(await repoShella.countUnflushedOps(), 0);

      final snapV = (await repoVian.loadSnapshot())!;
      final snapS = (await repoShella.loadSnapshot())!;
      final mapV = {for (final t in snapV.transactions) t.id: '${t.merchant}|${t.amountIdr}|${t.feeIdr}|${t.createdByName}'};
      final mapS = {for (final t in snapS.transactions) t.id: '${t.merchant}|${t.amountIdr}|${t.feeIdr}|${t.createdByName}'};
      expect(mapV, mapS, reason: 'Both devices MUST converge to identical ledger rows & authors!');

      // Verify accounting invariants & inter-spouse elimination on BOTH devices
      final computedV = NaivesLedgerEngine.compute(
        snapshot: snapV,
        periodYm: '2026-12',
        lens: HouseholdLens.household,
      );
      final computedS = NaivesLedgerEngine.compute(
        snapshot: snapS,
        periodYm: '2026-12',
        lens: HouseholdLens.household,
      );
      expect(
        computedV.totalInvestableAssetsIdr - computedV.totalInvestableLiabilitiesIdr,
        computedV.investableNetWorthIdr,
      );
      expect(
        computedS.totalInvestableAssetsIdr - computedS.totalInvestableLiabilitiesIdr,
        computedS.investableNetWorthIdr,
      );
      expect(computedV.investableNetWorthIdr, computedS.investableNetWorthIdr);
      expect(computedV.incomeIdr, computedS.incomeIdr);
      expect(computedV.totalExpenseIdr, computedS.totalExpenseIdr);
      expect(computedV.surplusIdr, computedS.surplusIdr);

      // Verify UserA + UserB - SpouseTransfer == Household_Consolidated
      final meV = NaivesLedgerEngine.compute(
        snapshot: snapV,
        periodYm: '2026-12',
        lens: HouseholdLens.me,
      );
      final partnerV = NaivesLedgerEngine.compute(
        snapshot: snapV,
        periodYm: '2026-12',
        lens: HouseholdLens.partner,
      );
      expect(
        meV.totalExpenseIdr + partnerV.totalExpenseIdr - computedV.eliminatedSpouseTransferIdr,
        computedV.totalExpenseIdr,
      );

      await syncVian.dispose();
      await syncShella.dispose();
      await repoVian.close();
      await repoShella.close();
      server.dispose();
    });

    test('Fast-clock server clamp, derived actor attribution, closing lock outbox & resetBooks preference preservation', () async {
      // Server clock is deliberately 3 hours behind wall clock (simulates +3h fast phone clock).
      final serverTime = DateTime.utc(2026, 12, 23, 5, 0, 0);
      final server = FakeSupabaseServer(nowUtc: () => serverTime);
      final repoVian = NaivesRepository.inMemory(clock: fixedClock);
      final repoShella = NaivesRepository.inMemory(clock: fixedClock);
      await repoVian.init();
      await repoShella.init();
      await repoVian.loadOrSeed(includeDemoData: false);
      await repoShella.loadOrSeed(includeDemoData: false);

      // Simulate Shella writing an entry BEFORE clock calibration (un-offset wall clock +3h ahead!).
      final fastClockTxId = UuidV7.generate();
      await repoShella.upsertTransaction(
        LedgerTransaction(
          id: fastClockTxId,
          txDate: '2026-12-23',
          txType: TxType.expense,
          accountId: 'cc_bri',
          amountIdr: 25000,
          categoryId: 'coffee',
          merchant: 'Fast Clock Pre-Sync',
          createdAt: '2026-12-23T12:00:00+07:00',
          updatedAt: '2026-12-23T12:00:00+07:00',
        ),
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
      final vSess = await syncVian.signUp(email: 'vian@home.id', password: 'password123');
      final sSess = await syncShella.signUp(email: 'shella@home.id', password: 'password123');
      await syncVian.syncNow(reason: 'vian_pull_fast');

      final onVianFast = (await repoVian.loadSnapshot())!
          .transactions
          .firstWhere((t) => t.id == fastClockTxId);
      // Postgres clamped the fast clock to serverTime!
      expect(onVianFast.updatedAtMs, serverTime.millisecondsSinceEpoch);

      // Vian edits it -> Shella MUST reconcile cleanly via sync_seq!
      await repoVian.upsertTransaction(onVianFast.copyWith(merchant: 'Vian Post-Clamp Edit'));
      await syncVian.syncNow(reason: 'vian_edit_fast');
      await syncShella.syncNow(reason: 'shella_pull_post_clamp');

      final onShellaReconciled = (await repoShella.loadSnapshot())!
          .transactions
          .firstWhere((t) => t.id == fastClockTxId);
      expect(onShellaReconciled.merchant, 'Vian Post-Clamp Edit');
      expect(onShellaReconciled.createdByUserId, sSess.userId);
      expect(onShellaReconciled.createdByName, 'Shella');
      expect(onShellaReconciled.updatedByUserId, vSess.userId);
      expect(onShellaReconciled.updatedByName, 'Vian');

      // Derived mutations: Vian owns a cicilan plan; Shella posts an installment & reconciles -> attributed to Shella!
      const plan = CicilanPlan(
        id: 'cicil-vian-1',
        title: 'Laptop',
        ccAccountId: 'cc_bri',
        categoryId: 'lifestyle',
        principalIdr: 1200000,
        totalMonths: 12,
        monthlyIdr: 100000,
        paidMonths: 0,
        startDate: '2026-12-01',
        nextDueDate: '2026-12-25',
        createdAt: '2026-12-23T08:00:00+07:00',
        updatedAt: '2026-12-23T08:00:00+07:00',
      );
      await repoVian.upsertCicilan(plan);
      await syncVian.syncNow(reason: 'push_plan');
      await syncShella.syncNow(reason: 'pull_plan');

      final postedTx = await repoShella.postCicilanInstallment(cicilanId: 'cicil-vian-1');
      expect(postedTx, isNotNull);
      expect(postedTx!.createdByUserId, sSess.userId);
      expect(postedTx.createdByName, 'Shella');
      expect(postedTx.ownerUserId, sSess.userId);

      final kromAccount = (await repoShella.loadSnapshot())!
          .accounts
          .firstWhere((a) => a.id == 'krom');
      final reconTx = await repoShella.recordReconciliation(
        account: kromAccount,
        bookBalanceIdr: 0,
        actualBalanceIdr: 50000,
      );
      expect(reconTx, isNotNull);
      expect(reconTx!.createdByUserId, sSess.userId);
      expect(reconTx.createdByName, 'Shella');

      // saveMonthlyClosing & setMonthlyClosingLock MUST enqueue pending_ops for affected transactions!
      await syncShella.syncNow(reason: 'flush_before_close');
      expect(await repoShella.countUnflushedOps(), 0);
      await repoShella.saveMonthlyClosing(
        const MonthlyClosing(
          periodYm: '2026-12',
          closedAt: '2026-12-23T15:00:00+07:00',
          closingUsdIdr: 16200,
          liquidCashIdr: 50000,
          shortTermDebtIdr: 0,
          portfolioIdr: 0,
          investableNetWorthIdr: 50000,
          fixedAssetsIdr: 0,
          incomeIdr: 0,
          coreExpenseIdr: 0,
          familySupportIdr: 0,
          investedIdr: 0,
          untracedDriftIdr: 0,
          savingsRateBps: 0,
          tracingAccuracyBps: 10000,
          runwayMonthsX10: 0,
          grade: 'A',
          isLocked: true,
        ),
      );
      final lockedOps = await repoShella.rawQuery(
        "SELECT entity_table, entity_id FROM pending_ops WHERE status = 'pending'",
      );
      expect(lockedOps.any((r) => r['entity_table'] == 'monthly_closings'), isTrue);
      expect(lockedOps.any((r) => r['entity_table'] == 'transactions'), isTrue);
      await syncShella.syncNow(reason: 'push_lock');

      await repoShella.setMonthlyClosingLock('2026-12', false);
      final unlockedOps = await repoShella.rawQuery(
        "SELECT entity_table, entity_id FROM pending_ops WHERE status = 'pending'",
      );
      expect(unlockedOps.any((r) => r['entity_table'] == 'monthly_closings'), isTrue);
      expect(unlockedOps.any((r) => r['entity_table'] == 'transactions'), isTrue);

      // NaivesStore.resetBooks (Local Only) preserves theme, privacyMode, householdId & ownerUserId!
      final storeShella = NaivesStore(
        repository: repoShella,
        syncEngine: syncShella,
        identityOverride: HouseholdIdentity.shellaWeb,
        clock: fixedClock,
      );
      await storeShella.init(startWithSplash: false);
      await storeShella.updateSettings(
        storeShella.settings.copyWith(
          themeMode: 'washi',
          privacyMode: true,
        ),
      );
      await storeShella.resetBooks(includeDemoData: false, resetCloudHousehold: false);
      expect(storeShella.settings.themeMode, 'washi');
      expect(storeShella.settings.privacyMode, isTrue);
      expect(storeShella.settings.householdId, sSess.householdId);
      expect(storeShella.settings.ownerUserId, sSess.userId);
      expect(storeShella.snapshot.transactions, isEmpty);

      storeShella.dispose();
      await syncVian.dispose();
      await repoVian.close();
      await repoShella.close();
      server.dispose();
    });
  });

  group('v4.6 Reliability & Web Parity Regression Suite', () {
    test(
      'Outdated pre-v4.5 Supabase health_ping sets schemaOutdated and blocks crashing delta pulls',
      () async {
        final server = FakeSupabaseServer();
        final repo = NaivesRepository.inMemory();
        await repo.init();
        await repo.loadOrSeed(includeDemoData: false);

        final inner = FakeSupabaseGateway(server);
        var deltaCalled = false;
        final gw = _InterceptingGateway(
          inner,
          onUpsert: (t, r) => inner.upsertRemoteRow(table: t, row: r),
          onProbeHealth: () async => (
            reachable: true,
            supportsV45: false,
            schemaVersion: 0,
            serverNowMs: DateTime.now().toUtc().millisecondsSinceEpoch,
          ),
          onFetchDelta: (table, hhId, sinceMs) async {
            deltaCalled = true;
            return inner.fetchDeltaRows(
              table: table,
              householdId: hhId,
              sinceMs: sinceMs,
            );
          },
        );

        final engine = SyncEngine(
          repository: repo,
          gateway: gw,
          autoJoinDefaultHousehold: true,
          defaultIdentity: HouseholdIdentity.shellaWeb,
        );
        await engine.signUp(
          email: 'shella-outdated@example.com',
          password: 'password123',
          displayName: 'Shella',
        );

        expect(engine.schemaOutdated, isTrue);
        expect(engine.state, SyncEngineState.error);
        expect(engine.lastError, contains('SUPABASE_HOUSEHOLD_V4.sql'));
        expect(deltaCalled, isFalse);

        final report = await engine.syncNow(reason: 'retry_outdated');
        expect(report.reason, 'schema_outdated');
        expect(report.hasError, isTrue);
        expect(deltaCalled, isFalse);

        await engine.dispose();
        await repo.close();
        server.dispose();
      },
    );

    test(
      'Single poisoned per-row error (23514/42501) does NOT freeze unrelated outbox rows, and discardFailedOps cleans it up',
      () async {
        final server = FakeSupabaseServer();
        final repo = NaivesRepository.inMemory();
        await repo.init();
        await repo.loadOrSeed(includeDemoData: false);

        final inner = FakeSupabaseGateway(server);
        final gw = _InterceptingGateway(
          inner,
          onUpsert: (table, row) async {
            if (table == 'transactions' && row['id'] == 'tx_bad_poison') {
              throw StateError(
                'PostgrestException: 23514 new row violates check constraint',
              );
            }
            await inner.upsertRemoteRow(table: table, row: row);
          },
        );

        final engine = SyncEngine(
          repository: repo,
          gateway: gw,
          autoJoinDefaultHousehold: true,
          defaultIdentity: HouseholdIdentity.vianAndroid,
        );
        await engine.signUp(
          email: 'vian-poison@example.com',
          password: 'password123',
          displayName: 'Vian',
        );
        await engine.syncNow(reason: 'seed_accounts');

        const nowTs = '2026-12-24T09:00:00+07:00';
        await repo.upsertTransaction(
          const LedgerTransaction(
            id: 'tx_bad_poison',
            txDate: '2026-12-24',
            txType: TxType.expense,
            accountId: 'krom',
            amountIdr: 50000,
            categoryId: 'meals',
            merchant: 'Poisoned Row',
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        );
        await repo.upsertTransaction(
          const LedgerTransaction(
            id: 'tx_good_after',
            txDate: '2026-12-24',
            txType: TxType.expense,
            accountId: 'krom',
            amountIdr: 25000,
            categoryId: 'coffee',
            merchant: 'Healthy Coffee',
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        );

        final hhId = engine.session!.householdId!;
        final res = await engine.flushPendingOps();
        expect(res.failed, 1);
        expect(res.pushed, greaterThanOrEqualTo(1));
        expect(server.tables['transactions']!.containsKey('$hhId:tx_good_after'), isTrue);
        expect(server.tables['transactions']!.containsKey('$hhId:tx_bad_poison'), isFalse);
        expect(await repo.countPendingOps(status: PendingOpStatus.failed), 1);

        final cleared = await engine.discardFailedOps();
        expect(cleared, 1);
        expect(await repo.countUnflushedOps(), 0);

        await engine.dispose();
        await repo.close();
        server.dispose();
      },
    );

    test(
      'Deleting a split-tender transaction cascades tombstones to child transaction_splits in SQLite & Supabase',
      () async {
        final server = FakeSupabaseServer();
        final repo = NaivesRepository.inMemory();
        await repo.init();
        await repo.loadOrSeed(includeDemoData: false);

        final gw = FakeSupabaseGateway(server);
        final engine = SyncEngine(
          repository: repo,
          gateway: gw,
          autoJoinDefaultHousehold: true,
          defaultIdentity: HouseholdIdentity.vianAndroid,
        );
        await engine.signUp(
          email: 'vian-splits@example.com',
          password: 'password123',
          displayName: 'Vian',
        );
        await engine.syncNow(reason: 'seed_accounts');
        final hhId = engine.session!.householdId!;

        const nowTs = '2026-12-24T10:00:00+07:00';
        const tx = LedgerTransaction(
          id: 'tx_split_del',
          txDate: '2026-12-24',
          txType: TxType.expense,
          accountId: 'shopeepay',
          amountIdr: 100000,
          categoryId: 'ai_sub',
          merchant: 'Split Sub',
          createdAt: nowTs,
          updatedAt: nowTs,
          splits: [
            TransactionSplit(
              id: 'sp_del_1',
              transactionId: 'tx_split_del',
              accountId: 'gplay',
              amountIdr: 20000,
            ),
            TransactionSplit(
              id: 'sp_del_2',
              transactionId: 'tx_split_del',
              accountId: 'shopeepay',
              amountIdr: 80000,
            ),
          ],
        );
        await repo.upsertTransaction(tx);
        await engine.syncNow(reason: 'push_split');
        expect(server.tables['transaction_splits']!['$hhId:sp_del_1']!['deleted_at_ms'], isNull);

        await repo.deleteTransaction('tx_split_del');
        await engine.syncNow(reason: 'push_delete_split');
        expect(server.tables['transactions']!['$hhId:tx_split_del']!['deleted_at_ms'], isNotNull);
        expect(server.tables['transaction_splits']!['$hhId:sp_del_1']!['deleted_at_ms'], isNotNull);
        expect(server.tables['transaction_splits']!['$hhId:sp_del_2']!['deleted_at_ms'], isNotNull);

        await engine.dispose();
        await repo.close();
        server.dispose();
      },
    );

    test(
      'approvePendingCapture falls back when suggested account/category is missing and setMonthlyClosingLock ignores missing period',
      () async {
        final repo = NaivesRepository.inMemory();
        await repo.init();
        await repo.loadOrSeed(includeDemoData: false);

        final alert = ParsedNotificationAlert(
          sourcePackage: 'id.co.bri.brimo',
          rawTitle: 'QRIS',
          rawBody: 'Rp 15.000 Warung',
          parsedDate: '2026-12-24',
          parsedAmountIdr: 15000,
          parsedMerchant: 'Warung Fallback',
          suggestedAccountId: 'deleted_missing_acc',
          suggestedCategoryId: 'deleted_missing_cat',
          extractedRefNo: 'REF999',
          dedupeKey: '999|15000|2026-12-24',
          isBrimoPrimaryTitle: true,
        );
        final saved = await repo.ingestNotificationAlert(alert);
        final createdTx = await repo.approvePendingCapture(saved.id);
        expect(createdTx, isNotNull);
        expect(createdTx!.accountId, isNot(equals('deleted_missing_acc')));
        expect(createdTx.categoryId, isNot(equals('deleted_missing_cat')));

        final beforeOps = await repo.countUnflushedOps();
        await repo.setMonthlyClosingLock('1999-01', false);
        expect(await repo.countUnflushedOps(), beforeOps);

        await repo.close();
      },
    );
  });

  group('v5.9.1 Strict RLS Owner-Only Sync & Self-Healing Outbox', () {
    HouseholdSyncGateway strictRlsGateway(
      FakeSupabaseServer server,
      FakeSupabaseGateway inner, {
      required void Function(String table, String id, String? owner) onAttempt,
    }) {
      return _InterceptingGateway(
        inner,
        onProbeHealth: () async => (
          reachable: true,
          supportsV45: true,
          schemaVersion: 56,
          serverNowMs: server._nowUtc().millisecondsSinceEpoch,
        ),
        onUpsert: (table, row) async {
          final sess = inner.currentSession;
          final keyCol = SyncableTables.primaryKeyColumn(table);
          final id = row[keyCol]?.toString() ?? '';
          final owner = row['owner_user_id']?.toString();
          onAttempt(table, id, owner);

          if (sess != null && SyncableTables.isOwnerOnlyTable(table)) {
            if (owner != sess.userId) {
              throw StateError(
                'PostgrestException(message: new row violates row-level security policy for table "$table", code: 42501, details: Forbidden, hint: null)',
              );
            }
            final existing = server.tables[table]?[id];
            if (existing != null && existing['owner_user_id'] != sess.userId) {
              throw StateError(
                'PostgrestException(message: new row violates row-level security policy (USING expression) for table "$table", code: 42501, details: Forbidden, hint: null)',
              );
            }
          }
          await inner.upsertRemoteRow(table: table, row: row);
        },
      );
    }

    test(
      'Monthly close/lock/unlock ignores partner transactions under strict v5.5 RLS and syncs cleanly',
      () async {
        final server = FakeSupabaseServer();
        final repoVian = NaivesRepository.inMemory();
        final repoShella = NaivesRepository.inMemory();
        await repoVian.init();
        await repoShella.init();
        await repoVian.loadOrSeed(includeDemoData: false);
        await repoShella.loadOrSeed(includeDemoData: false);

        final attempts = <({String table, String id, String? owner})>[];
        final innerVian = FakeSupabaseGateway(server);
        final innerShella = FakeSupabaseGateway(server);
        final syncVian = SyncEngine(
          repository: repoVian,
          gateway: strictRlsGateway(
            server,
            innerVian,
            onAttempt: (t, id, o) => attempts.add((table: t, id: id, owner: o)),
          ),
          autoJoinDefaultHousehold: true,
          defaultIdentity: HouseholdIdentity.vianAndroid,
        );
        final syncShella = SyncEngine(
          repository: repoShella,
          gateway: strictRlsGateway(
            server,
            innerShella,
            onAttempt: (_, _, _) {},
          ),
          autoJoinDefaultHousehold: true,
          defaultIdentity: HouseholdIdentity.shellaWeb,
        );

        final vSess = await syncVian.signUp(
          email: 'vian-rls@example.com',
          password: 'password123',
          displayName: 'Vian',
        );
        final sSess = await syncShella.signUp(
          email: 'shella-rls@example.com',
          password: 'password123',
          displayName: 'Shella',
        );

        const ts = '2026-12-29T10:00:00+07:00';
        await repoShella.upsertAccount(
          Account(
            id: 'shella_cash_rls',
            name: 'Shella Cash',
            institution: 'Cash',
            accountType: AccountType.cash,
            openingBalanceIdr: 1000000,
            openingBalanceDate: '2026-12-01',
            ownerUserId: sSess.userId,
            createdAt: ts,
            updatedAt: ts,
          ),
        );
        final shellaTxIds = ['s_tx_1', 's_tx_2', 's_tx_3'];
        for (final id in shellaTxIds) {
          await repoShella.upsertTransaction(
            LedgerTransaction(
              id: id,
              txDate: '2026-12-15',
              txType: TxType.expense,
              accountId: 'shella_cash_rls',
              amountIdr: 50000,
              categoryId: 'meals',
              merchant: 'Shella Meal $id',
              ownerUserId: sSess.userId,
              createdAt: ts,
              updatedAt: ts,
            ),
          );
        }
        expect((await syncShella.syncNow(reason: 'shella_push')).failedOps, 0);

        await syncVian.syncNow(reason: 'vian_pull_shella');
        final shellaBefore = {
          for (final id in shellaTxIds)
            id: await repoVian.getRawEntityRow('transactions', id),
        };
        for (final id in shellaTxIds) {
          expect(shellaBefore[id]?['owner_user_id'], sSess.userId);
        }

        final vianTxIds = ['v_tx_1', 'v_tx_2'];
        for (final id in vianTxIds) {
          await repoVian.upsertTransaction(
            LedgerTransaction(
              id: id,
              txDate: '2026-12-20',
              txType: TxType.expense,
              accountId: 'krom',
              amountIdr: 25000,
              categoryId: 'coffee',
              merchant: 'Vian Coffee $id',
              ownerUserId: vSess.userId,
              createdAt: ts,
              updatedAt: ts,
            ),
          );
        }
        expect((await syncVian.syncNow(reason: 'vian_push_own')).failedOps, 0);
        attempts.clear();

        await repoVian.saveMonthlyClosing(
          const MonthlyClosing(
            periodYm: '2026-12',
            closedAt: '2027-01-01T11:00:00+07:00',
            closingUsdIdr: 16200,
            liquidCashIdr: 900000,
            shortTermDebtIdr: 0,
            portfolioIdr: 0,
            investableNetWorthIdr: 900000,
            incomeIdr: 0,
            coreExpenseIdr: 200000,
            investedIdr: 0,
            savingsRateBps: 0,
            tracingAccuracyBps: 10000,
            runwayMonthsX10: 45,
            grade: 'A',
            isLocked: true,
          ),
        );

        final lockOps = await repoVian.rawQuery(
          "SELECT entity_table, entity_id FROM pending_ops WHERE status = 'pending'",
        );
        expect(lockOps.any((r) => r['entity_table'] == 'monthly_closings'), isTrue);
        for (final id in vianTxIds) {
          expect(
            lockOps.any((r) => r['entity_table'] == 'transactions' && r['entity_id'] == id),
            isTrue,
          );
        }
        for (final id in shellaTxIds) {
          expect(
            lockOps.any((r) => r['entity_table'] == 'transactions' && r['entity_id'] == id),
            isFalse,
          );
          final afterRow = await repoVian.getRawEntityRow('transactions', id);
          expect(afterRow?['is_locked'], shellaBefore[id]?['is_locked']);
          expect(afterRow?['updated_at_ms'], shellaBefore[id]?['updated_at_ms']);
        }

        final lockReport = await syncVian.syncNow(reason: 'vian_push_lock');
        expect(lockReport.failedOps, 0, reason: '${lockReport.errorMessage}');
        expect(lockReport.hasError, isFalse);
        expect(await repoVian.countUnflushedOps(), 0);
        expect(attempts.any((a) => shellaTxIds.contains(a.id)), isFalse);

        await repoVian.setMonthlyClosingLock('2026-12', false);
        final unlockOps = await repoVian.rawQuery(
          "SELECT entity_table, entity_id FROM pending_ops WHERE status = 'pending'",
        );
        expect(unlockOps.any((r) => r['entity_table'] == 'monthly_closings'), isTrue);
        for (final id in shellaTxIds) {
          expect(
            unlockOps.any((r) => r['entity_table'] == 'transactions' && r['entity_id'] == id),
            isFalse,
          );
        }
        final unlockReport = await syncVian.syncNow(reason: 'vian_push_unlock');
        expect(unlockReport.failedOps, 0);
        expect(await repoVian.countUnflushedOps(), 0);

        await syncShella.syncNow(reason: 'shella_pull_closing');
        final shellaClosing =
            await repoShella.getRawEntityRow('monthly_closings', '2026-12');
        expect(shellaClosing, isNotNull);
        expect(shellaClosing?['is_locked'], 0);

        await syncVian.dispose();
        await syncShella.dispose();
        await repoVian.close();
        await repoShella.close();
        server.dispose();
      },
    );

    test(
      'Self-heals pre-existing quarantined partner ops (known member & remote USING 42501 fallback) while keeping own-row 42501 loud',
      () async {
        final server = FakeSupabaseServer();
        final repoVian = NaivesRepository.inMemory();
        final repoShella = NaivesRepository.inMemory();
        await repoVian.init();
        await repoShella.init();
        await repoVian.loadOrSeed(includeDemoData: false);
        await repoShella.loadOrSeed(includeDemoData: false);

        final vianAttempts = <String>[];
        final innerVian = FakeSupabaseGateway(server);
        final innerShella = FakeSupabaseGateway(server);
        final syncVian = SyncEngine(
          repository: repoVian,
          gateway: strictRlsGateway(
            server,
            innerVian,
            onAttempt: (t, id, _) {
              if (t == 'transactions') vianAttempts.add(id);
            },
          ),
          autoJoinDefaultHousehold: true,
          defaultIdentity: HouseholdIdentity.vianAndroid,
        );
        final syncShella = SyncEngine(
          repository: repoShella,
          gateway: strictRlsGateway(
            server,
            innerShella,
            onAttempt: (_, _, _) {},
          ),
          autoJoinDefaultHousehold: true,
          defaultIdentity: HouseholdIdentity.shellaWeb,
        );

        final vSess = await syncVian.signUp(
          email: 'vian-heal@example.com',
          password: 'password123',
          displayName: 'Vian',
        );
        final sSess = await syncShella.signUp(
          email: 'shella-heal@example.com',
          password: 'password123',
          displayName: 'Shella',
        );

        const ts = '2026-12-29T10:00:00+07:00';
        await repoShella.upsertTransaction(
          LedgerTransaction(
            id: 'tx_shella_stuck',
            txDate: '2026-12-18',
            txType: TxType.expense,
            accountId: 'krom',
            amountIdr: 80000,
            categoryId: 'meals',
            merchant: 'Stuck Partner Tx',
            ownerUserId: sSess.userId,
            createdAt: ts,
            updatedAt: ts,
          ),
        );
        expect((await syncShella.syncNow(reason: 'shella_seed')).failedOps, 0);
        await syncVian.syncNow(reason: 'vian_pull');

        // Path A: Simulate previously quarantined failed op for known partner Shella.
        final shellaLocal =
            await repoVian.getRawEntityRow('transactions', 'tx_shella_stuck');
        expect(shellaLocal, isNotNull);
        await repoVian.driftDb.insertIgnoreRow('pending_ops', {
          'op_id': UuidV7.generate(),
          'entity_table': 'transactions',
          'entity_id': 'tx_shella_stuck',
          'op_type': 'upsert',
          'payload_json': '{"id":"tx_shella_stuck","owner_user_id":"${sSess.userId}","visibility":"shared","is_locked":1}',
          'household_id': vSess.householdId,
          'owner_user_id': sSess.userId,
          'updated_at_ms': 9999999999999,
          'created_at_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
          'retry_count': 2,
          'status': 'failed',
          'last_error': 'PostgrestException(code: 42501)',
        });
        vianAttempts.clear();

        final healKnown = await syncVian.syncNow(reason: 'heal_known_partner');
        expect(healKnown.failedOps, 0);
        expect(await repoVian.countUnflushedOps(), 0);
        expect(vianAttempts.contains('tx_shella_stuck'), isFalse);
        expect(
          await repoVian.getRawEntityRow('transactions', 'tx_shella_stuck'),
          isNotNull,
        );

        // Path B: Empty _memberNames fallback hitting remote USING expression 42501.
        final repoFallback = NaivesRepository.inMemory();
        await repoFallback.init();
        await repoFallback.loadOrSeed(includeDemoData: false);
        final innerFallback = FakeSupabaseGateway(server);
        final gwFallback = _InterceptingGateway(
          innerFallback,
          onUpsert: (table, row) async {
            final id = row['id']?.toString() ?? '';
            final owner = row['owner_user_id']?.toString();
            final me = innerFallback.currentSession?.userId;
            if (table == 'transactions' && id == 'tx_shella_stuck') {
              if (owner != me) {
                throw StateError(
                  'PostgrestException(message: new row violates row-level security policy for table "transactions", code: 42501, details: Forbidden, hint: null)',
                );
              }
              throw StateError(
                'PostgrestException(message: new row violates row-level security policy (USING expression) for table "transactions", code: 42501, details: Forbidden, hint: null)',
              );
            }
            if (table == 'transactions' && id == 'tx_own_real_42501') {
              throw StateError(
                'PostgrestException(message: new row violates row-level security policy for table "transactions", code: 42501, details: Forbidden, hint: null)',
              );
            }
            await innerFallback.upsertRemoteRow(table: table, row: row);
          },
        );
        final syncFallback = SyncEngine(
          repository: repoFallback,
          gateway: gwFallback,
          autoJoinDefaultHousehold: true,
          defaultIdentity: HouseholdIdentity.vianAndroid,
        );
        final fSess = await syncFallback.signIn(
          email: 'vian-heal@example.com',
          password: 'password123',
        );
        // Directly queue a foreign op without calling syncNow (so _memberNames stays empty).
        await repoFallback.driftDb.insertIgnoreRow('pending_ops', {
          'op_id': UuidV7.generate(),
          'entity_table': 'transactions',
          'entity_id': 'tx_shella_stuck',
          'op_type': 'upsert',
          'payload_json': '{"id":"tx_shella_stuck","tx_date":"2026-12-18","tx_type":"expense","account_id":"krom","amount_idr":80000,"category_id":"meals","merchant":"Stuck","owner_user_id":"${sSess.userId}","visibility":"shared","created_at":"$ts","updated_at":"$ts"}',
          'household_id': fSess.householdId,
          'owner_user_id': sSess.userId,
          'updated_at_ms': 9999999999999,
          'created_at_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
          'retry_count': 0,
          'status': 'failed',
        });
        final flushFallback = await syncFallback.flushPendingOps();
        expect(flushFallback.failed, 0, reason: '${flushFallback.lastError}');
        expect(await repoFallback.countUnflushedOps(), 0);

        // Genuine own-row 42501 must still fail loudly (never silently swallowed).
        await repoFallback.upsertTransaction(
          LedgerTransaction(
            id: 'tx_own_real_42501',
            txDate: '2026-12-21',
            txType: TxType.expense,
            accountId: 'krom',
            amountIdr: 15000,
            categoryId: 'coffee',
            merchant: 'Own Blocked Tx',
            ownerUserId: fSess.userId,
            createdAt: ts,
            updatedAt: ts,
          ),
        );
        final ownFail = await syncFallback.flushPendingOps();
        expect(ownFail.failed, 1);
        expect(ownFail.lastError, contains('42501'));

        await syncFallback.dispose();
        await repoFallback.close();
        await syncVian.dispose();
        await syncShella.dispose();
        await repoVian.close();
        await repoShella.close();
        server.dispose();
      },
    );

    test(
      'Sibling multi-row repository methods never mutate or enqueue partner-owned records',
      () async {
        final repo = NaivesRepository.inMemory();
        await repo.init();
        await repo.loadOrSeed(includeDemoData: false);
        repo.setSyncIdentity(
          householdId: 'hh-1',
          ownerUserId: 'vian-uid',
          actorDisplayName: 'Vian',
        );

        const ts = '2026-12-29T10:00:00+07:00';
        await repo.upsertFixedAsset(
          const FixedAsset(
            id: 'asset_vian',
            name: 'Vian Car',
            assetCategory: FixedAssetCategory.vehicle,
            purchaseDate: '2026-01-01',
            purchasePriceIdr: 300000000,
            currentValueIdr: 280000000,
            ownerUserId: 'vian-uid',
            createdAt: ts,
            updatedAt: ts,
          ),
        );
        await repo.upsertLoanPayable(
          const LoanPayable(
            id: 'loan_shella',
            name: 'Shella Loan',
            lender: 'Bank',
            loanType: LoanType.autoLoan,
            initialPrincipalIdr: 100000000,
            monthlyPaymentIdr: 3000000,
            totalMonths: 36,
            dueDay: 10,
            startDate: '2026-01-01',
            linkedAssetId: 'asset_vian',
            ownerUserId: 'shella-uid',
            createdAt: ts,
            updatedAt: ts,
          ),
        );
        await repo.upsertRecurringRule(
          const RecurringRule(
            id: 'rec_shella',
            title: 'Shella Sub',
            txType: TxType.expense,
            accountId: 'krom',
            amountIdr: 99000,
            categoryId: 'meals',
            dayOfMonth: 5,
            ownerUserId: 'shella-uid',
          ),
        );
        await repo.upsertHolding(
          const PortfolioHolding(
            id: 'hold_shella',
            symbol: 'BBCA',
            name: 'Bank Central Asia',
            assetClass: PortfolioAssetClass.idxStocks,
            broker: 'Stockbit',
            currency: Currency.idr,
            quantity: 100,
            avgCostNative: 9000,
            currentPriceNative: 9500,
            tradeFxRate: 1,
            ownerUserId: 'shella-uid',
            updatedAt: ts,
          ),
        );
        await repo.upsertAccount(
          const Account(
            id: 'acc_shella_pool',
            name: 'Shella Bank',
            institution: 'BCA',
            accountType: AccountType.bank,
            openingBalanceIdr: 500000,
            openingBalanceDate: '2026-12-01',
            isInCashPool: true,
            ownerUserId: 'shella-uid',
            createdAt: ts,
            updatedAt: ts,
          ),
        );
        final poolVian = await repo.ensureMainCashPoolAccount(
          userKey: 'vian',
          ownerUserId: 'vian-uid',
        );
        await repo.driftDb.executeUpdate('DELETE FROM pending_ops');

        await repo.deleteFixedAsset('asset_vian');
        await repo.postDueRecurringRules('2026-12');
        final updatedHoldings = await repo.batchUpdateHoldingPrices(
          pricesByHoldingId: {'hold_shella': 10000},
          asOfDateIso: '2026-12-30',
        );
        await repo.recordPoolCheckpoint(
          poolMaster: poolVian,
          bookTotalPoolIdr: 0,
          actualTotalPoolIdr: 0,
          actualBalancesByAccountId: {'acc_shella_pool': 500000},
        );

        expect(updatedHoldings, 0);
        final ops = await repo.rawQuery('SELECT entity_table, entity_id FROM pending_ops');
        expect(ops.any((r) => r['entity_id'] == 'loan_shella'), isFalse);
        expect(ops.any((r) => r['entity_id'] == 'rec_shella'), isFalse);
        expect(ops.any((r) => r['entity_id'] == 'hold_shella'), isFalse);
        expect(ops.any((r) => r['entity_id'] == 'acc_shella_pool'), isFalse);
        expect(
          (await repo.getRawEntityRow('loan_payables', 'loan_shella'))?['linked_asset_id'],
          'asset_vian',
        );
        expect(
          (await repo.getRawEntityRow('portfolio_holdings', 'hold_shella'))?['current_price_native'],
          9500,
        );
        await repo.close();
      },
    );
  });
}

class _InterceptingGateway implements HouseholdSyncGateway {
  _InterceptingGateway(
    this._inner, {
    required this.onUpsert,
    this.onProbeHealth,
    this.onFetchDelta,
  });

  final HouseholdSyncGateway _inner;
  final Future<void> Function(String table, Map<String, dynamic> row) onUpsert;
  final Future<
      ({bool reachable, bool supportsV45, int schemaVersion, int? serverNowMs})?>
      Function()? onProbeHealth;
  final Future<List<Map<String, dynamic>>> Function(
    String table,
    String householdId,
    int sinceMs,
  )? onFetchDelta;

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
      onFetchDelta != null
          ? onFetchDelta!(table, householdId, sinceMs)
          : _inner.fetchDeltaRows(table: table, householdId: householdId, sinceMs: sinceMs);
  @override
  Future<
      ({bool reachable, bool supportsV45, int schemaVersion, int? serverNowMs})?>
      probeCloudHealth() =>
      onProbeHealth != null ? onProbeHealth!() : _inner.probeCloudHealth();
  @override
  Future<int?> fetchServerNowMs() => _inner.fetchServerNowMs();
  @override
  Future<int?> fetchHouseholdLedgerEpoch({required String householdId}) =>
      _inner.fetchHouseholdLedgerEpoch(householdId: householdId);
  @override
  Future<Map<String, String>> fetchHouseholdMemberNames({required String householdId}) =>
      _inner.fetchHouseholdMemberNames(householdId: householdId);
  @override
  Future<int> resetHouseholdLedger({required String householdId}) =>
      _inner.resetHouseholdLedger(householdId: householdId);
  @override
  Stream<RemoteChangeEvent> subscribeHouseholdChanges({
    required String householdId,
    void Function(String status)? onStatus,
  }) =>
      _inner.subscribeHouseholdChanges(householdId: householdId, onStatus: onStatus);
}
