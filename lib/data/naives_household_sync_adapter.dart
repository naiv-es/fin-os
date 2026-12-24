import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/models.dart';
import 'naives_backup_crypto.dart';

class HouseholdSyncResult {
  const HouseholdSyncResult({
    required this.success,
    required this.scopedTransactionCount,
    required this.encryptedPayloadBytes,
    required this.message,
  });

  final bool success;
  final int scopedTransactionCount;
  final int encryptedPayloadBytes;
  final String message;
}

/// Milestone 4 — Optional E2E Encrypted Household Sync Adapter (Feature-Flagged).
/// Filters snapshot cleanly by `owner_scope` (`household` | `family_support`) and encrypts
/// client-side with AES-256-GCM before any network push so the server never sees plaintext Rupiah.
class NaivesHouseholdSyncAdapter {
  NaivesHouseholdSyncAdapter({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  /// Builds a scope-filtered snapshot containing ONLY shared household / family_support records.
  static NaivesLedgerSnapshot filterForHouseholdSync(
    NaivesLedgerSnapshot full, {
    Set<OwnerScope> scopes = const {
      OwnerScope.household,
      OwnerScope.familySupport,
    },
  }) {
    final sharedTxs = full.transactions
        .where((t) => scopes.contains(t.ownerScope))
        .toList();
    final referencedAccIds = <String>{
      for (final t in sharedTxs) ...[
        t.accountId,
        if (t.toAccountId != null) t.toAccountId!,
      ],
    };
    final sharedAccounts = full.accounts
        .where((a) =>
            scopes.contains(a.ownerScope) || referencedAccIds.contains(a.id))
        .toList();
    final sharedRecurring = full.recurringRules
        .where((r) => scopes.contains(r.ownerScope))
        .toList();

    final sharedFixedAssets = full.fixedAssets
        .where((a) => !a.isDeleted && a.visibility == RecordVisibility.shared)
        .toList();
    final sharedLoans = full.loanPayables
        .where((l) => !l.isDeleted && l.visibility == RecordVisibility.shared)
        .toList();
    final sharedGoals = full.savingsGoals
        .where((g) => !g.isDeleted && g.visibility == RecordVisibility.shared)
        .toList();

    return NaivesLedgerSnapshot(
      settings: full.settings,
      accounts: sharedAccounts,
      categories: full.categories,
      cicilanPlans: const [],
      transactions: sharedTxs,
      recurringRules: sharedRecurring,
      holdings: const [],
      activities: const [],
      pendingCaptures: const [],
      reconciliationLogs: const [],
      monthlyClosings: const [],
      fixedAssets: sharedFixedAssets,
      loanPayables: sharedLoans,
      savingsGoals: sharedGoals,
    );
  }

  /// Prepares an E2E AES-256-GCM encrypted sync bundle for shared scopes.
  Future<String> buildEncryptedHouseholdBundle({
    required NaivesLedgerSnapshot snapshot,
    required String sharedPassphrase,
  }) async {
    final filtered = filterForHouseholdSync(snapshot);
    return NaivesBackupCrypto.encryptSnapshot(filtered, sharedPassphrase);
  }

  /// Pushes the E2E encrypted bundle to a user-configured HTTPS Supabase/REST endpoint.
  Future<HouseholdSyncResult> pushEncryptedBundle({
    required NaivesLedgerSnapshot snapshot,
    required String endpointUrl,
    required String sharedPassphrase,
    String? bearerToken,
  }) async {
    if (!snapshot.settings.householdSyncEnabled) {
      return const HouseholdSyncResult(
        success: false,
        scopedTransactionCount: 0,
        encryptedPayloadBytes: 0,
        message: 'Household sync feature flag is OFF.',
      );
    }
    final filtered = filterForHouseholdSync(snapshot);
    final encrypted = await NaivesBackupCrypto.encryptSnapshot(
      filtered,
      sharedPassphrase,
    );
    final bytes = utf8.encode(encrypted).length;

    if (endpointUrl.trim().isEmpty) {
      return HouseholdSyncResult(
        success: true,
        scopedTransactionCount: filtered.transactions.length,
        encryptedPayloadBytes: bytes,
        message:
            'Prepared local E2E encrypted bundle ($bytes bytes, ${filtered.transactions.length} shared txs). Set HTTPS endpoint in Vault to push.',
      );
    }

    final uri = Uri.parse(endpointUrl.trim());
    final resp = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            if (bearerToken != null && bearerToken.isNotEmpty)
              'Authorization': 'Bearer $bearerToken',
          },
          body: encrypted,
        )
        .timeout(const Duration(seconds: 20));

    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      return HouseholdSyncResult(
        success: true,
        scopedTransactionCount: filtered.transactions.length,
        encryptedPayloadBytes: bytes,
        message:
            'Synced ${filtered.transactions.length} shared entries E2E encrypted ($bytes bytes).',
      );
    }
    return HouseholdSyncResult(
      success: false,
      scopedTransactionCount: filtered.transactions.length,
      encryptedPayloadBytes: bytes,
      message: 'Sync endpoint returned HTTP ${resp.statusCode}.',
    );
  }
}
