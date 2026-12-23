import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/sync_rules.dart';
import 'supabase_config.dart';
import 'sync_remote_gateway.dart';

/// Production `supabase_flutter` implementation of [HouseholdSyncGateway].
///
/// Strictly reads credentials from [SupabaseConfig] (`--dart-define` only).
/// Safely operates in unconfigured/offline mode without crashing.
class SupabaseHouseholdGateway implements HouseholdSyncGateway {
  SupabaseHouseholdGateway({this._clientOverride});

  final SupabaseClient? _clientOverride;
  HouseholdSession? _cachedSession;
  RealtimeChannel? _activeChannel;

  SupabaseClient get _client {
    if (_clientOverride != null) return _clientOverride;
    if (!SupabaseConfig.isInitialized) {
      throw StateError(
        'Supabase is not configured. Pass --dart-define=SUPABASE_URL=... '
        '--dart-define=SUPABASE_ANON_KEY=... to enable cloud sync.',
      );
    }
    return Supabase.instance.client;
  }

  @override
  bool get isConfigured =>
      _clientOverride != null || SupabaseConfig.isInitialized;

  @override
  HouseholdSession? get currentSession => _cachedSession;

  Future<HouseholdSession?> _hydrateSessionFromUser(User? user) async {
    if (user == null) {
      _cachedSession = null;
      return null;
    }

    String? hhId;
    String? hhName;
    String? role;
    String? displayName;
    try {
      final rows = await _client
          .from('household_members')
          .select('household_id, role, display_name, households(name)')
          .eq('user_id', user.id)
          .limit(1);
      if (rows.isNotEmpty) {
        final r = rows.first;
        hhId = r['household_id'] as String?;
        role = r['role'] as String?;
        displayName = r['display_name'] as String?;
        final hh = r['households'];
        if (hh is Map<String, dynamic>) {
          hhName = hh['name'] as String?;
        }
      }
    } catch (_) {
      // Member may not have joined a household yet.
    }

    _cachedSession = HouseholdSession(
      userId: user.id,
      email: user.email ?? '',
      householdId: hhId,
      householdName: hhName,
      role: role,
      displayName: displayName,
    );
    return _cachedSession;
  }

  @override
  Future<HouseholdSession?> restoreSession() async {
    if (!isConfigured) return null;
    final user = _client.auth.currentUser;
    return _hydrateSessionFromUser(user);
  }

  @override
  Future<HouseholdSession> signInWithPassword({
    required String email,
    required String password,
  }) async {
    final res = await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
    final session = await _hydrateSessionFromUser(res.user);
    if (session == null) {
      throw StateError('Sign-in succeeded without an active user session.');
    }
    return session;
  }

  @override
  Future<HouseholdSession> signUpWithPassword({
    required String email,
    required String password,
    String displayName = '',
  }) async {
    final res = await _client.auth.signUp(
      email: email.trim(),
      password: password,
      data: displayName.trim().isEmpty
          ? null
          : {'display_name': displayName.trim()},
    );
    final user = res.user;
    if (user == null || res.session == null) {
      throw StateError(
        'Account created. Please confirm your email first, or turn off '
        '"Confirm email" in Supabase → Authentication → Providers → Email.',
      );
    }
    return (await _hydrateSessionFromUser(user))!;
  }

  @override
  Future<void> signOut() async {
    if (!isConfigured) {
      _cachedSession = null;
      return;
    }
    await _disposeChannel();
    await _client.auth.signOut();
    _cachedSession = null;
  }

  @override
  Future<HouseholdSession> createHousehold({
    required String name,
    String displayName = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Household name cannot be empty.');
    }
    final res = await _client.rpc<dynamic>(
      'create_household',
      params: {
        'p_name': cleanName,
        'p_display_name': displayName.trim(),
      },
    );
    final map = Map<String, dynamic>.from(res as Map);
    final user = _client.auth.currentUser;
    _cachedSession = HouseholdSession(
      userId: user?.id ?? _cachedSession?.userId ?? '',
      email: user?.email ?? _cachedSession?.email ?? '',
      householdId: map['household_id'] as String?,
      householdName: map['name'] as String? ?? cleanName,
      role: map['role'] as String? ?? 'owner',
      displayName: displayName.trim().isEmpty
          ? _cachedSession?.displayName
          : displayName.trim(),
    );
    return _cachedSession!;
  }

  @override
  Future<HouseholdSession> ensureDefaultHousehold({
    String displayName = '',
    String preferredRole = 'owner',
  }) async {
    final res = await _client.rpc<dynamic>(
      'ensure_default_household',
      params: {
        'p_display_name': displayName.trim(),
        'p_preferred_role': preferredRole.trim().isEmpty
            ? 'owner'
            : preferredRole.trim(),
      },
    );
    final map = Map<String, dynamic>.from(res as Map);
    final user = _client.auth.currentUser;
    _cachedSession = HouseholdSession(
      userId: user?.id ?? _cachedSession?.userId ?? '',
      email: user?.email ?? _cachedSession?.email ?? '',
      householdId: map['household_id'] as String?,
      householdName: map['name'] as String? ??
          HouseholdIdentity.defaultHouseholdName,
      role: map['role'] as String? ?? preferredRole,
      displayName: (map['display_name'] as String?) ??
          (displayName.trim().isEmpty ? null : displayName.trim()),
    );
    return _cachedSession!;
  }

  @override
  Future<HouseholdInviteResult> generateInviteCode({
    required String householdId,
    int ttlMinutes = 15,
  }) async {
    final plaintextCode = InviteCodeHelper.generate6DigitCode();
    final codeHash = InviteCodeHelper.hashInviteCode(plaintextCode);
    final res = await _client.rpc<dynamic>(
      'create_household_invite',
      params: {
        'p_household_id': householdId,
        'p_code_hash': codeHash,
        'p_ttl_minutes': ttlMinutes,
      },
    );
    final map = Map<String, dynamic>.from(res as Map);
    final expiresRaw = map['expires_at'] as String?;
    final expiresAt = expiresRaw != null
        ? DateTime.parse(expiresRaw).toUtc()
        : DateTime.now().toUtc().add(Duration(minutes: ttlMinutes));

    return HouseholdInviteResult(
      inviteId: map['invite_id'] as String? ?? '',
      householdId: householdId,
      plaintextCode: plaintextCode,
      codeHash: codeHash,
      expiresAtUtc: expiresAt,
    );
  }

  @override
  Future<HouseholdSession> joinHouseholdByCode({
    required String code,
    String displayName = '',
  }) async {
    final trimmed = code.trim();
    if (!InviteCodeHelper.isValid6DigitCode(trimmed)) {
      throw ArgumentError('Invite code must be exactly 6 digits.');
    }
    final res = await _client.rpc<dynamic>(
      'join_household_by_code',
      params: {
        'p_code': trimmed,
        'p_display_name': displayName.trim(),
      },
    );
    final map = Map<String, dynamic>.from(res as Map);
    final user = _client.auth.currentUser;
    _cachedSession = HouseholdSession(
      userId: user?.id ?? _cachedSession?.userId ?? '',
      email: user?.email ?? _cachedSession?.email ?? '',
      householdId: map['household_id'] as String?,
      householdName: map['name'] as String?,
      role: map['role'] as String? ?? 'partner',
    );
    return _cachedSession!;
  }

  @override
  Future<void> upsertRemoteRow({
    required String table,
    required Map<String, dynamic> row,
  }) async {
    if (!SyncableTables.isKnown(table)) {
      throw ArgumentError('Unknown syncable table: $table');
    }
    await _client.from(table).upsert(
          row,
          onConflict: SyncableTables.supabaseConflictColumns(table),
        );
  }

  @override
  Future<List<Map<String, dynamic>>> fetchDeltaRows({
    required String table,
    required String householdId,
    required int sinceMs,
  }) async {
    if (!SyncableTables.isKnown(table)) return const [];
    const pageSize = 1000;
    final all = <Map<String, dynamic>>[];
    var from = 0;
    while (true) {
      final rows = await _client
          .from(table)
          .select()
          .eq('household_id', householdId)
          .gte('updated_at_ms', sinceMs)
          .order('updated_at_ms', ascending: true)
          .range(from, from + pageSize - 1);
      final batch = rows
          .map<Map<String, dynamic>>((e) => Map<String, dynamic>.from(e))
          .toList();
      all.addAll(batch);
      if (batch.length < pageSize) break;
      from += pageSize;
    }
    return all;
  }

  @override
  Stream<RemoteChangeEvent> subscribeHouseholdChanges({
    required String householdId,
  }) {
    late StreamController<RemoteChangeEvent> controller;
    controller = StreamController<RemoteChangeEvent>.broadcast(
      onListen: () {
        _disposeChannel();
        final channel = _client.channel('household:$householdId');
        for (final table in SyncableTables.ordered) {
          channel.onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: table,
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'household_id',
              value: householdId,
            ),
            callback: (payload) {
              final record = payload.newRecord.isNotEmpty
                  ? payload.newRecord
                  : payload.oldRecord;
              if (record.isNotEmpty && !controller.isClosed) {
                controller.add(
                  RemoteChangeEvent(
                    table: table,
                    row: Map<String, dynamic>.from(record),
                  ),
                );
              }
            },
          );
        }
        channel.subscribe();
        _activeChannel = channel;
      },
      onCancel: () {
        _disposeChannel();
      },
    );
    return controller.stream;
  }

  Future<void> _disposeChannel() async {
    final ch = _activeChannel;
    _activeChannel = null;
    if (ch != null && isConfigured) {
      try {
        await _client.removeChannel(ch);
      } catch (_) {}
    }
  }
}
