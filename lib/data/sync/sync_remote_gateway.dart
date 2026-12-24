/// Session state for an authenticated Supabase Household user.
class HouseholdSession {
  const HouseholdSession({
    required this.userId,
    required this.email,
    this.householdId,
    this.householdName,
    this.role,
    this.displayName,
  });

  final String userId;
  final String email;
  final String? householdId;
  final String? householdName;
  final String? role; // 'owner' | 'partner'
  final String? displayName;

  bool get hasHousehold =>
      householdId != null && householdId!.trim().isNotEmpty;

  HouseholdSession copyWith({
    String? householdId,
    String? householdName,
    String? role,
    String? displayName,
  }) =>
      HouseholdSession(
        userId: userId,
        email: email,
        householdId: householdId ?? this.householdId,
        householdName: householdName ?? this.householdName,
        role: role ?? this.role,
        displayName: displayName ?? this.displayName,
      );
}

/// Result returned when generating a 15-minute 6-digit partner invite.
/// Only [codeHash] is stored in Supabase; [plaintextCode] is shown once to the user.
class HouseholdInviteResult {
  const HouseholdInviteResult({
    required this.inviteId,
    required this.householdId,
    required this.plaintextCode,
    required this.codeHash,
    required this.expiresAtUtc,
  });

  final String inviteId;
  final String householdId;
  final String plaintextCode;
  final String codeHash;
  final DateTime expiresAtUtc;
}

/// Real-time row change event delivered by Supabase `PostgresChanges`.
class RemoteChangeEvent {
  const RemoteChangeEvent({
    required this.table,
    required this.row,
  });

  final String table;
  final Map<String, dynamic> row;
}

/// Diagnostic result of one `SyncEngine` flush + delta-pull cycle.
class SyncRunReport {
  const SyncRunReport({
    required this.pushedOps,
    required this.failedOps,
    required this.pulledRows,
    required this.appliedRows,
    required this.skippedByLwwOrRls,
    required this.reason,
    this.errorMessage,
  });

  const SyncRunReport.skipped(this.reason)
      : pushedOps = 0,
        failedOps = 0,
        pulledRows = 0,
        appliedRows = 0,
        skippedByLwwOrRls = 0,
        errorMessage = null;

  final int pushedOps;
  final int failedOps;
  final int pulledRows;
  final int appliedRows;
  final int skippedByLwwOrRls;
  final String reason;
  final String? errorMessage;

  bool get hasError => errorMessage != null || failedOps > 0;
}

/// Transport abstraction implemented by `SupabaseHouseholdGateway` in production
/// and by `FakeSupabaseGateway` in unit/integration tests.
abstract class HouseholdSyncGateway {
  bool get isConfigured;

  HouseholdSession? get currentSession;

  /// Restores persisted auth + household membership on app startup.
  Future<HouseholdSession?> restoreSession();

  Future<HouseholdSession> signInWithPassword({
    required String email,
    required String password,
  });

  Future<HouseholdSession> signUpWithPassword({
    required String email,
    required String password,
    String displayName = '',
  });

  Future<void> signOut();

  Future<HouseholdSession> createHousehold({
    required String name,
    String displayName = '',
  });

  /// Zero-friction auto-join/create for the shared default household (2-member cap).
  Future<HouseholdSession> ensureDefaultHousehold({
    String displayName = '',
    String preferredRole = 'owner',
  });

  /// Generates a 6-digit code, hashes it with SHA-256, and registers the hash
  /// via `create_household_invite` RPC with a 15-minute TTL.
  Future<HouseholdInviteResult> generateInviteCode({
    required String householdId,
    int ttlMinutes = 15,
  });

  /// Calls `join_household_by_code` RPC with the partner's 6-digit code.
  Future<HouseholdSession> joinHouseholdByCode({
    required String code,
    String displayName = '',
  });

  /// Idempotent remote upsert (covers both live rows and `deleted_at_ms` tombstones).
  Future<void> upsertRemoteRow({
    required String table,
    required Map<String, dynamic> row,
  });

  /// Pulls rows updated at or after [sinceMs] (`server_updated_at_ms`) for [householdId]
  /// ordered deterministically by `(server_updated_at_ms ASC, sync_seq ASC)`.
  Future<List<Map<String, dynamic>>> fetchDeltaRows({
    required String table,
    required String householdId,
    required int sinceMs,
  });

  /// Returns authoritative PostgreSQL UTC epoch milliseconds (from `health_ping()`),
  /// or `null` if unavailable.
  Future<int?> fetchServerNowMs() async => null;

  /// Probes `health_ping()` and reports whether the live Supabase database has
  /// v4.5 server-cursor & author-audit columns (`server_now_ms` present) and its
  /// additive schema version (e.g. `45` for v4.5, `51` for v5.1).
  /// Returns `null` when unreachable/offline.
  Future<
      ({bool reachable, bool supportsV45, int schemaVersion, int? serverNowMs})?>
      probeCloudHealth() async {
    final nowMs = await fetchServerNowMs();
    if (nowMs == null) return null;
    return (
      reachable: true,
      supportsV45: true,
      schemaVersion: 51,
      serverNowMs: nowMs,
    );
  }

  /// Returns the household's monotonic `ledger_epoch` (bumped on cloud reset-to-zero).
  Future<int?> fetchHouseholdLedgerEpoch({
    required String householdId,
  }) async =>
      null;

  /// Returns `user_id -> display_name` map for current household members.
  Future<Map<String, String>> fetchHouseholdMemberNames({
    required String householdId,
  }) async =>
      const {};

  /// Atomically wipes all 10 synced tables for [householdId] in Postgres and returns
  /// the incremented `ledger_epoch`.
  Future<int> resetHouseholdLedger({
    required String householdId,
  }) async {
    throw UnsupportedError('Cloud reset is not implemented by this gateway.');
  }

  /// Subscribes to Supabase Realtime `PostgresChanges` scoped by [householdId].
  Stream<RemoteChangeEvent> subscribeHouseholdChanges({
    required String householdId,
    void Function(String status)? onStatus,
  });
}
