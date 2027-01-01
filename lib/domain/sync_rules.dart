import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'models.dart';

/// Pure-Dart Household Sync Rules:
/// - 6-digit invite code generation & SHA-256 hashing (15-min TTL)
/// - Deterministic Last-Write-Wins (LWW) conflict resolution
/// - RLS-equivalent client-side defense-in-depth visibility enforcement
/// - FK-safe sync table ordering and primary key mapping
///
/// ZERO Flutter or Supabase imports (Gate 1 strict domain isolation).
/// Platform-aware default household identity mapping:
/// - Android / Native APK -> Vian (`owner`)
/// - Web PWA              -> Shella (`partner`)
class HouseholdIdentity {
  const HouseholdIdentity({
    required this.selfName,
    required this.partnerName,
    required this.preferredRole,
    required this.platformLabel,
  });

  final String selfName;
  final String partnerName;
  final String preferredRole;
  final String platformLabel;

  static const String defaultHouseholdName = 'Vian & Shella';

  static const HouseholdIdentity vianAndroid = HouseholdIdentity(
    selfName: 'Vian',
    partnerName: 'Shella',
    preferredRole: 'owner',
    platformLabel: 'Android APK',
  );

  static const HouseholdIdentity shellaWeb = HouseholdIdentity(
    selfName: 'Shella',
    partnerName: 'Vian',
    preferredRole: 'partner',
    platformLabel: 'Web PWA',
  );

  static HouseholdIdentity forPlatform({required bool isWeb}) =>
      isWeb ? shellaWeb : vianAndroid;
}

class SyncableTables {
  SyncableTables._();

  /// FK-safe topological order for delta pull & outbox flush (13 syncable tables).
  static const List<String> ordered = [
    'categories',
    'accounts',
    'fixed_assets',
    'loan_payables',
    'savings_goals',
    'cicilan_plans',
    'transactions',
    'transaction_splits',
    'recurring_rules',
    'portfolio_holdings',
    'portfolio_activities',
    'reconciliation_logs',
    'monthly_closings',
  ];

  /// Tables introduced in Supabase v5.1 (`docs/SUPABASE_V5_UPGRADE.sql`).
  static const Set<String> v51Tables = {
    'fixed_assets',
    'loan_payables',
    'savings_goals',
  };

  /// Tables editable by any household member when `visibility == 'shared'`
  /// (matches `docs/SUPABASE_V5_UPGRADE.sql` strict RLS policies).
  /// All other 11 syncable tables enforce strict owner-only INSERT/UPDATE.
  static const Set<String> collaborativeTables = {
    'categories',
    'monthly_closings',
  };

  static bool isOwnerOnlyTable(String table) =>
      isKnown(table) && !collaborativeTables.contains(table);

  /// New `portfolio_holdings.asset_class` values introduced in Supabase v5.8
  /// (`docs/SUPABASE_V5_8_PORTFOLIO.sql`, `schema_version = 56`).
  static const Set<String> v58PortfolioAssetClasses = {
    'Deposito',
    'Reksadana',
    'SBN / Obligasi',
  };

  /// Columns added in Supabase v5.1 on pre-existing v4.5 tables.
  /// Used to keep rolling upgrades safe when client runs ahead of live SQL.
  static const Map<String, Set<String>> v51ColumnsByTable = {
    'accounts': {'is_in_cash_pool', 'is_pool_master'},
    'categories': {'is_essential'},
    'transactions': {
      'payment_source_tag',
      'linked_loan_id',
      'principal_idr',
      'interest_idr',
      'linked_asset_id',
    },
    'transaction_splits': {'category_id'},
    'portfolio_holdings': {'rdn_account_id', 'last_price_updated_at'},
    'portfolio_activities': {'tax_native', 'linked_tx_id'},
  };

  /// Strips v5.1+ columns when pushing to an older v4.5 remote server so
  /// pre-upgrade rows continue syncing cleanly without HTTP 400 / 42703 errors.
  static Map<String, dynamic> stripColumnsForSchemaVersion(
    String table,
    Map<String, dynamic> pgRow, {
    required int schemaVersion,
  }) {
    if (schemaVersion >= 51) return pgRow;
    final skipCols = v51ColumnsByTable[table];
    if (skipCols == null || skipCols.isEmpty) return pgRow;
    final out = Map<String, dynamic>.from(pgRow);
    for (final col in skipCols) {
      out.remove(col);
    }
    return out;
  }

  static String primaryKeyColumn(String table) =>
      table == 'monthly_closings' ? 'period_ym' : 'id';

  static String supabaseConflictColumns(String table) =>
      table == 'monthly_closings' ? 'household_id,period_ym' : 'id';

  static bool isKnown(String table) => ordered.contains(table);

  /// Boolean columns stored as INTEGER (0/1) in local SQLite and BOOLEAN in Postgres.
  static const Map<String, Set<String>> booleanColumnsByTable = {
    'categories': {'is_core_living', 'is_essential', 'is_archived'},
    'accounts': {'is_archived', 'is_in_cash_pool', 'is_pool_master'},
    'fixed_assets': {'is_archived'},
    'loan_payables': {'is_paid_off'},
    'savings_goals': {'is_archived'},
    'cicilan_plans': {'is_paid_off'},
    'transactions': {'is_untraced', 'is_reconciled', 'is_locked'},
    'recurring_rules': {'is_active'},
    'monthly_closings': {'is_locked'},
  };

  /// Text columns that are `NOT NULL DEFAULT ''` in Postgres but nullable in SQLite.
  static const Map<String, Set<String>> nonNullTextColumnsByTable = {
    'fixed_assets': {'note'},
    'loan_payables': {'lender', 'note'},
    'savings_goals': {'note'},
    'transactions': {'note'},
    'portfolio_activities': {'note'},
    'reconciliation_logs': {'note'},
  };

  /// Columns stamped strictly by PostgreSQL triggers (never written by client).
  static const Set<String> serverManagedColumns = {
    'server_updated_at_ms',
    'sync_seq',
  };

  /// Orders `accounts` rows so parent funding accounts (`default_funding_account_id == null`)
  /// are always inserted/pushed before child credit cards referencing them.
  static List<T> sortAccountsForFkOrder<T>(
    List<T> items,
    String? Function(T) getFundingAccountId,
  ) {
    final parents = <T>[];
    final children = <T>[];
    for (final item in items) {
      final ref = getFundingAccountId(item);
      if (ref == null || ref.isEmpty) {
        parents.add(item);
      } else {
        children.add(item);
      }
    }
    return [...parents, ...children];
  }

  /// Converts a local SQLite row map (`0`/`1` ints) to a Postgres/Supabase JSON payload.
  static Map<String, dynamic> toPostgresRow(
    String table,
    Map<String, Object?> localRow,
  ) {
    final boolCols = booleanColumnsByTable[table] ?? const <String>{};
    final nonNullTextCols = nonNullTextColumnsByTable[table] ?? const <String>{};
    final out = <String, dynamic>{};
    for (final entry in localRow.entries) {
      if (entry.key == 'splits' || serverManagedColumns.contains(entry.key)) {
        continue;
      }
      final v = entry.value;
      if (boolCols.contains(entry.key) && v != null) {
        out[entry.key] = v is bool ? v : ((v as num).toInt() != 0);
      } else if (nonNullTextCols.contains(entry.key) && v == null) {
        out[entry.key] = '';
      } else {
        out[entry.key] = v;
      }
    }
    return out;
  }

  /// Converts an incoming Postgres/Supabase row (`bool`) to a local SQLite map (`0`/`1` ints).
  static Map<String, Object?> fromPostgresRow(
    String table,
    Map<String, dynamic> remoteRow,
  ) {
    final boolCols = booleanColumnsByTable[table] ?? const <String>{};
    final nonNullTextCols = nonNullTextColumnsByTable[table] ?? const <String>{};
    final out = <String, Object?>{};
    for (final entry in remoteRow.entries) {
      if (entry.key == 'splits') continue;
      final v = entry.value;
      if (boolCols.contains(entry.key) && v != null) {
        if (v is bool) {
          out[entry.key] = v ? 1 : 0;
        } else if (v is num) {
          out[entry.key] = v.toInt() != 0 ? 1 : 0;
        } else {
          out[entry.key] = (v.toString() == 'true' || v.toString() == '1') ? 1 : 0;
        }
      } else if (nonNullTextCols.contains(entry.key) && v == null) {
        out[entry.key] = '';
      } else {
        out[entry.key] = v;
      }
    }
    return out;
  }

  /// Parses persisted per-table `server_updated_at_ms` cursor JSON safely.
  static Map<String, int> parseSyncCursors(String rawJson) {
    if (rawJson.trim().isEmpty) return <String, int>{};
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return <String, int>{};
      final out = <String, int>{};
      for (final entry in decoded.entries) {
        final key = entry.key.toString();
        final val = entry.value;
        if (isKnown(key) && val is num && val.toInt() >= 0) {
          out[key] = val.toInt();
        }
      }
      return out;
    } catch (_) {
      return <String, int>{};
    }
  }

  static String encodeSyncCursors(Map<String, int> cursors) {
    final clean = <String, int>{};
    for (final entry in cursors.entries) {
      if (isKnown(entry.key) && entry.value > 0) {
        clean[entry.key] = entry.value;
      }
    }
    return jsonEncode(clean);
  }

  /// Applies a small lookback overlap window when pulling by `server_updated_at_ms`
  /// so concurrent Postgres transactions committing slightly out-of-order are never skipped.
  static int computePullSinceMs({
    required int cursorServerMs,
    int overlapMs = 10000,
  }) {
    if (cursorServerMs <= 0) return 0;
    return cursorServerMs > overlapMs ? cursorServerMs - overlapMs : 0;
  }

  /// Clamps estimated `(serverNowMs - clientNowMs)` clock offset to +/- 365 days.
  static int clampClockOffsetMs(int rawOffsetMs) {
    const maxOffset = 365 * 24 * 60 * 60 * 1000;
    if (rawOffsetMs > maxOffset) return maxOffset;
    if (rawOffsetMs < -maxOffset) return -maxOffset;
    return rawOffsetMs;
  }

  /// Resolves a human-readable author label preferring immutable `createdByName`,
  /// then live `household_members` lookup by `createdByUserId` / `ownerUserId`.
  static String resolveAuthorName({
    String? createdByName,
    String? createdByUserId,
    String? ownerUserId,
    Map<String, String> memberNamesById = const {},
  }) {
    final explicit = createdByName?.trim() ?? '';
    if (explicit.isNotEmpty) return explicit;
    if (createdByUserId != null && createdByUserId.isNotEmpty) {
      final mapped = memberNamesById[createdByUserId]?.trim() ?? '';
      if (mapped.isNotEmpty) return mapped;
    }
    if (ownerUserId != null && ownerUserId.isNotEmpty) {
      final mapped = memberNamesById[ownerUserId]?.trim() ?? '';
      if (mapped.isNotEmpty) return mapped;
    }
    return '';
  }
}

class InviteCodeHelper {
  InviteCodeHelper._();

  static final Random _secureRandom = Random.secure();
  static final RegExp _sixDigitRegex = RegExp(r'^\d{6}$');

  /// Generates a cryptographically random 6-digit numeric invite code (`000000`–`999999`).
  static String generate6DigitCode({Random? random}) {
    final rng = random ?? _secureRandom;
    return rng.nextInt(1000000).toString().padLeft(6, '0');
  }

  /// Returns true iff [rawCode] (after trimming) is exactly 6 ASCII digits.
  static bool isValid6DigitCode(String rawCode) =>
      _sixDigitRegex.hasMatch(rawCode.trim());

  /// Deterministic lowercase SHA-256 hex digest matching Postgres
  /// `encode(digest(trim(p_code), 'sha256'), 'hex')`.
  static String hashInviteCode(String rawCode) {
    final normalized = rawCode.trim();
    return sha256.convert(utf8.encode(normalized)).toString();
  }
}

enum LwwDecision { applyIncoming, keepLocal }

class SyncConflictResolver {
  SyncConflictResolver._();

  /// Deterministic Last-Write-Wins (LWW) resolver on UTC millisecond `updated_at_ms`.
  ///
  /// - Strictly higher `updated_at_ms` wins (applies cleanly to both upserts and
  ///   `deleted_at_ms` tombstones, so stale upserts never resurrect deleted rows).
  /// - Equal `updated_at_ms` uses lexicographical `(actorId, isDeleted)` tie-breaker
  ///   so Android (Xiaomi 15T) and iPhone 16 PWA always converge identically.
  static LwwDecision resolveLww({
    required int localUpdatedAtMs,
    required int incomingUpdatedAtMs,
    String? localOwnerUserId,
    String? incomingOwnerUserId,
    bool localIsDeleted = false,
    bool incomingIsDeleted = false,
  }) {
    if (incomingUpdatedAtMs > localUpdatedAtMs) {
      return LwwDecision.applyIncoming;
    }
    if (incomingUpdatedAtMs < localUpdatedAtMs) {
      return LwwDecision.keepLocal;
    }
    // Equal millisecond tie-breaker: tombstone beats non-tombstone first, then lexicographical ownerId.
    if (incomingIsDeleted != localIsDeleted) {
      return incomingIsDeleted
          ? LwwDecision.applyIncoming
          : LwwDecision.keepLocal;
    }
    final localActor = localOwnerUserId ?? '';
    final incomingActor = incomingOwnerUserId ?? '';
    return incomingActor.compareTo(localActor) > 0
        ? LwwDecision.applyIncoming
        : LwwDecision.keepLocal;
  }

  /// Client-side defense-in-depth mirror of Supabase PostgreSQL RLS policy:
  /// - Must match [viewerHouseholdId]
  /// - `shared` rows are visible to both household members
  /// - `private` rows are visible STRICTLY when `rowOwnerUserId == viewerUserId`
  static bool isRowVisibleToUser({
    required String? rowHouseholdId,
    required String? rowOwnerUserId,
    required RecordVisibility visibility,
    required String? viewerHouseholdId,
    required String? viewerUserId,
  }) {
    if (viewerHouseholdId == null || viewerHouseholdId.isEmpty) return false;
    if (rowHouseholdId == null || rowHouseholdId != viewerHouseholdId) {
      return false;
    }
    if (visibility == RecordVisibility.private) {
      return viewerUserId != null &&
          viewerUserId.isNotEmpty &&
          rowOwnerUserId == viewerUserId;
    }
    return true;
  }
}

/// Pure-Dart Household Write Isolation Policy:
/// - Partner lens (`HouseholdLens.partner`) is strictly Read-Only.
/// - Neither spouse can write, edit, delete, reconcile, or debit on the other's behalf.
/// - Both spouses can create new entries in `Me` or `Household` (always owned by themselves).
/// - Offline single-user mode (`currentUserId == null`) and legacy unowned local rows
///   (`recordOwnerUserId == null`) remain writable.
class HouseholdAccessPolicy {
  HouseholdAccessPolicy._();

  static bool isPartnerReadOnlyLens(HouseholdLens lens) =>
      lens == HouseholdLens.partner;

  static bool isOwnedByUser({
    required String? recordOwnerUserId,
    required String? currentUserId,
  }) {
    final me = currentUserId?.trim() ?? '';
    if (me.isEmpty) return true;
    final owner = recordOwnerUserId?.trim() ?? '';
    if (owner.isEmpty) return true;
    return owner == me;
  }

  static bool canMutateOwnedRecord({
    required HouseholdLens activeLens,
    required String? recordOwnerUserId,
    required String? currentUserId,
  }) {
    if (isPartnerReadOnlyLens(activeLens)) return false;
    return isOwnedByUser(
      recordOwnerUserId: recordOwnerUserId,
      currentUserId: currentUserId,
    );
  }

  static bool canUseAsFundingAccount({
    required Account account,
    required String? currentUserId,
  }) =>
      isOwnedByUser(
        recordOwnerUserId: account.ownerUserId,
        currentUserId: currentUserId,
      );

  static bool canUseAsDestinationAccount({
    required Account account,
    required TxType txType,
    required String? currentUserId,
  }) {
    if (txType == TxType.spouseTransfer) return true;
    return isOwnedByUser(
      recordOwnerUserId: account.ownerUserId,
      currentUserId: currentUserId,
    );
  }

  static bool canCreateInLens(HouseholdLens activeLens) =>
      activeLens != HouseholdLens.partner;

  static bool canCloseOrSnapshotInLens(HouseholdLens activeLens) =>
      activeLens == HouseholdLens.household;
}

