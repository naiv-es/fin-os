import 'package:drift/drift.dart';

import '../../domain/models.dart';
import '../../domain/seed_data.dart';
import '../../domain/wib_clock.dart';

/// Cross-platform Drift SQLite v4 database (Android/iOS Native + Web Wasm/OPFS/IndexedDB).
///
/// Implements non-destructive migrations:
/// - `v1/v2 -> v3 -> v4` (NEVER drops user tables; preserves 100% of rows and balances)
/// - `v3 -> v4` (adds sync metadata columns, backfills `updated_at_ms`, creates `pending_ops`)
class NaivesDriftDatabase extends GeneratedDatabase {
  NaivesDriftDatabase(
    super.executor, {
    WibClock? clock,
  }) : clock = clock ?? WibClock();

  static const int currentSchemaVersion = 4;

  static const List<String> syncableTables = [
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

  final WibClock clock;

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await createV4Schema();
        },
        onUpgrade: (m, from, to) async {
          if (from < 3) {
            await migrateV1ToV3();
          }
          if (from < 4) {
            await migrateV3ToV4();
          }
        },
        beforeOpen: (details) async {
          await _ensureSpouseTransferCheckConstraint();
          await _ensureV4SyncAndAuditColumns();
          await _ensureV51BalanceSheetAndPortfolioSchema();
          await _ensureV58PortfolioAssetClassCheckConstraint();
          await _repairDanglingForeignKeyTargets();
          // Safe on both Native and Web Wasm. Native WAL is set inside
          // NativeDatabase.setup so Web OPFS/IndexedDB never executes WAL pragma.
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  /// Additive, lossless v4 -> v4.5 upgrade: inspects `PRAGMA table_info` before
  /// adding server-cursor (`server_updated_at_ms`, `sync_seq`) and author audit
  /// (`created_by_user_id`, `created_by_name`, `updated_by_user_id`, `updated_by_name`)
  /// columns on every syncable table, plus composite delta-sync indexes.
  Future<void> _ensureV4SyncAndAuditColumns() async {
    for (final table in syncableTables) {
      final info = await queryMaps('PRAGMA table_info($table)');
      if (info.isEmpty) continue;
      final existingCols = info.map((r) => r['name'] as String).toSet();

      if (!existingCols.contains('server_updated_at_ms')) {
        await customStatement(
          'ALTER TABLE $table ADD COLUMN server_updated_at_ms INTEGER NOT NULL DEFAULT 0',
        );
      }
      if (!existingCols.contains('sync_seq')) {
        await customStatement(
          'ALTER TABLE $table ADD COLUMN sync_seq INTEGER NOT NULL DEFAULT 0',
        );
      }
      if (!existingCols.contains('created_by_user_id')) {
        await customStatement(
          'ALTER TABLE $table ADD COLUMN created_by_user_id TEXT DEFAULT NULL',
        );
      }
      if (!existingCols.contains('created_by_name')) {
        await customStatement(
          "ALTER TABLE $table ADD COLUMN created_by_name TEXT NOT NULL DEFAULT ''",
        );
      }
      if (!existingCols.contains('updated_by_user_id')) {
        await customStatement(
          'ALTER TABLE $table ADD COLUMN updated_by_user_id TEXT DEFAULT NULL',
        );
      }
      if (!existingCols.contains('updated_by_name')) {
        await customStatement(
          "ALTER TABLE $table ADD COLUMN updated_by_name TEXT NOT NULL DEFAULT ''",
        );
      }

      if (existingCols.contains('owner_user_id')) {
        await executeUpdate(
          'UPDATE $table SET created_by_user_id = COALESCE(created_by_user_id, owner_user_id), updated_by_user_id = COALESCE(updated_by_user_id, owner_user_id) WHERE (created_by_user_id IS NULL OR updated_by_user_id IS NULL) AND owner_user_id IS NOT NULL',
        );
      }

      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_${table}_server_sync ON $table(household_id, server_updated_at_ms, sync_seq)',
      );
    }
  }

  Future<void> _ensureSpouseTransferCheckConstraint() async {
    final txRows = await queryMaps(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'transactions'",
    );
    final txSql =
        (txRows.isNotEmpty ? txRows.first['sql'] as String? : null) ?? '';
    final needsTxRebuild =
        txSql.isNotEmpty && !txSql.contains("'spouse_transfer'");

    final rrRows = await queryMaps(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'recurring_rules'",
    );
    final rrSql =
        (rrRows.isNotEmpty ? rrRows.first['sql'] as String? : null) ?? '';
    final needsRrRebuild =
        rrSql.isNotEmpty && !rrSql.contains("'spouse_transfer'");

    if (!needsTxRebuild && !needsRrRebuild) return;

    await customStatement('PRAGMA foreign_keys = OFF');
    await customStatement('PRAGMA legacy_alter_table = ON');
    try {
      await transaction(() async {
        if (needsTxRebuild) {
          final oldColsInfo = await queryMaps('PRAGMA table_info(transactions)');
          final oldCols = oldColsInfo.map((r) => r['name'] as String).toSet();
          final isLockedSelect =
              oldCols.contains('is_locked') ? 'is_locked' : '0';
          final serverMsSelect = oldCols.contains('server_updated_at_ms')
              ? 'server_updated_at_ms'
              : '0';
          final syncSeqSelect = oldCols.contains('sync_seq') ? 'sync_seq' : '0';
          final createdByIdSelect = oldCols.contains('created_by_user_id')
              ? 'created_by_user_id'
              : 'NULL';
          final createdByNameSelect = oldCols.contains('created_by_name')
              ? 'created_by_name'
              : "''";
          final updatedByIdSelect = oldCols.contains('updated_by_user_id')
              ? 'updated_by_user_id'
              : 'NULL';
          final updatedByNameSelect = oldCols.contains('updated_by_name')
              ? 'updated_by_name'
              : "''";

          await customStatement('DROP TABLE IF EXISTS _rebuild_transactions');
          await customStatement('''
            CREATE TABLE _rebuild_transactions (
              id TEXT PRIMARY KEY,
              tx_date TEXT NOT NULL,
              tx_type TEXT NOT NULL CHECK (
                tx_type IN (
                  'expense', 'income', 'transfer', 'cc_payment',
                  'investment_funding', 'rdn_withdrawal', 'dividend',
                  'p2p_yield', 'installment_bill', 'reconciliation_adj',
                  'spouse_transfer'
                )
              ),
              account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
              to_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
              amount_idr INTEGER NOT NULL CHECK (amount_idr > 0),
              fee_idr INTEGER NOT NULL DEFAULT 0 CHECK (fee_idr >= 0),
              category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
              merchant TEXT NOT NULL,
              note TEXT DEFAULT '',
              ref_no TEXT DEFAULT NULL,
              source TEXT NOT NULL DEFAULT 'manual' CHECK (
                source IN ('manual', 'ocr', 'csv', 'notification', 'cicilan', 'recurring', 'reconciliation')
              ),
              source_hash TEXT DEFAULT NULL,
              linked_cicilan_id TEXT DEFAULT NULL REFERENCES cicilan_plans(id) ON DELETE SET NULL,
              installment_no INTEGER DEFAULT NULL,
              owner_scope TEXT NOT NULL DEFAULT 'personal' CHECK (owner_scope IN ('personal', 'household', 'family_support')),
              is_untraced INTEGER NOT NULL DEFAULT 0 CHECK (is_untraced IN (0, 1)),
              is_reconciled INTEGER NOT NULL DEFAULT 0 CHECK (is_reconciled IN (0, 1)),
              is_locked INTEGER NOT NULL DEFAULT 0 CHECK (is_locked IN (0, 1)),
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              household_id TEXT DEFAULT NULL,
              owner_user_id TEXT DEFAULT NULL,
              visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
              updated_at_ms INTEGER NOT NULL DEFAULT 0,
              deleted_at_ms INTEGER DEFAULT NULL,
              server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
              sync_seq INTEGER NOT NULL DEFAULT 0,
              created_by_user_id TEXT DEFAULT NULL,
              created_by_name TEXT NOT NULL DEFAULT '',
              updated_by_user_id TEXT DEFAULT NULL,
              updated_by_name TEXT NOT NULL DEFAULT ''
            )
          ''');
          await customStatement('''
            INSERT INTO _rebuild_transactions (
              id, tx_date, tx_type, account_id, to_account_id, amount_idr, fee_idr,
              category_id, merchant, note, ref_no, source, source_hash,
              linked_cicilan_id, installment_no, owner_scope, is_untraced,
              is_reconciled, is_locked, created_at, updated_at, household_id,
              owner_user_id, visibility, updated_at_ms, deleted_at_ms,
              server_updated_at_ms, sync_seq, created_by_user_id, created_by_name,
              updated_by_user_id, updated_by_name
            )
            SELECT
              id, tx_date, tx_type, account_id, to_account_id, amount_idr, fee_idr,
              category_id, merchant, note, ref_no, source, source_hash,
              linked_cicilan_id, installment_no, owner_scope, is_untraced,
              is_reconciled, $isLockedSelect, created_at, updated_at, household_id,
              owner_user_id, visibility, updated_at_ms, deleted_at_ms,
              $serverMsSelect, $syncSeqSelect, $createdByIdSelect, $createdByNameSelect,
              $updatedByIdSelect, $updatedByNameSelect
            FROM transactions
          ''');
          await customStatement('DROP TABLE transactions');
          await customStatement(
            'ALTER TABLE _rebuild_transactions RENAME TO transactions',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_tx_date ON transactions(tx_date DESC)',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_tx_account ON transactions(account_id, tx_date)',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_tx_to_account ON transactions(to_account_id, tx_date)',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_tx_cicilan ON transactions(linked_cicilan_id, installment_no)',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_tx_ref ON transactions(ref_no)',
          );
          await customStatement(
            'CREATE UNIQUE INDEX IF NOT EXISTS idx_tx_source_hash_active ON transactions(source_hash) WHERE source_hash IS NOT NULL AND deleted_at_ms IS NULL',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_tx_sync ON transactions(household_id, updated_at_ms)',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_transactions_server_sync ON transactions(household_id, server_updated_at_ms, sync_seq)',
          );
        }

        if (needsRrRebuild) {
          final oldRrInfo = await queryMaps('PRAGMA table_info(recurring_rules)');
          final oldRrCols = oldRrInfo.map((r) => r['name'] as String).toSet();
          final rrServerMs = oldRrCols.contains('server_updated_at_ms')
              ? 'server_updated_at_ms'
              : '0';
          final rrSyncSeq = oldRrCols.contains('sync_seq') ? 'sync_seq' : '0';
          final rrCreatedById = oldRrCols.contains('created_by_user_id')
              ? 'created_by_user_id'
              : 'NULL';
          final rrCreatedByName = oldRrCols.contains('created_by_name')
              ? 'created_by_name'
              : "''";
          final rrUpdatedById = oldRrCols.contains('updated_by_user_id')
              ? 'updated_by_user_id'
              : 'NULL';
          final rrUpdatedByName = oldRrCols.contains('updated_by_name')
              ? 'updated_by_name'
              : "''";

          await customStatement('DROP TABLE IF EXISTS _rebuild_recurring_rules');
          await customStatement('''
            CREATE TABLE _rebuild_recurring_rules (
              id TEXT PRIMARY KEY,
              title TEXT NOT NULL,
              tx_type TEXT NOT NULL CHECK (tx_type IN ('expense', 'income', 'transfer', 'spouse_transfer')),
              account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
              to_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
              amount_idr INTEGER NOT NULL CHECK (amount_idr > 0),
              category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
              day_of_month INTEGER NOT NULL CHECK (day_of_month BETWEEN 1 AND 31),
              owner_scope TEXT NOT NULL DEFAULT 'personal' CHECK (owner_scope IN ('personal', 'household', 'family_support')),
              last_posted_ym TEXT DEFAULT NULL,
              is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
              household_id TEXT DEFAULT NULL,
              owner_user_id TEXT DEFAULT NULL,
              visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
              updated_at_ms INTEGER NOT NULL DEFAULT 0,
              deleted_at_ms INTEGER DEFAULT NULL,
              server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
              sync_seq INTEGER NOT NULL DEFAULT 0,
              created_by_user_id TEXT DEFAULT NULL,
              created_by_name TEXT NOT NULL DEFAULT '',
              updated_by_user_id TEXT DEFAULT NULL,
              updated_by_name TEXT NOT NULL DEFAULT ''
            )
          ''');
          await customStatement('''
            INSERT INTO _rebuild_recurring_rules (
              id, title, tx_type, account_id, to_account_id, amount_idr,
              category_id, day_of_month, owner_scope, last_posted_ym, is_active,
              household_id, owner_user_id, visibility, updated_at_ms, deleted_at_ms,
              server_updated_at_ms, sync_seq, created_by_user_id, created_by_name,
              updated_by_user_id, updated_by_name
            )
            SELECT
              id, title, tx_type, account_id, to_account_id, amount_idr,
              category_id, day_of_month, owner_scope, last_posted_ym, is_active,
              household_id, owner_user_id, visibility, updated_at_ms, deleted_at_ms,
              $rrServerMs, $rrSyncSeq, $rrCreatedById, $rrCreatedByName,
              $rrUpdatedById, $rrUpdatedByName
            FROM recurring_rules
          ''');
          await customStatement('DROP TABLE recurring_rules');
          await customStatement(
            'ALTER TABLE _rebuild_recurring_rules RENAME TO recurring_rules',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_recurring_rules_server_sync ON recurring_rules(household_id, server_updated_at_ms, sync_seq)',
          );
        }
      });
    } finally {
      await customStatement('PRAGMA legacy_alter_table = OFF');
      await customStatement('PRAGMA foreign_keys = ON');
    }
  }

  /// Additive, lossless v4.5 -> v5.1 schema upgrade:
  /// - Creates `fixed_assets`, `loan_payables`, and `savings_goals` tables with
  ///   full v4.5 server-cursor + author-audit columns (`CREATE TABLE IF NOT EXISTS`).
  /// - Adds `accounts.is_in_cash_pool` (one-time backfill on bank/ewallet/cash so
  ///   subsequent opens NEVER overwrite user opt-outs) and `is_pool_master`.
  /// - Adds `categories.is_essential`, `transaction_splits.category_id`,
  ///   `portfolio_holdings.{rdn_account_id, last_price_updated_at}`,
  ///   `transactions.{payment_source_tag, linked_loan_id, principal_idr, interest_idr, linked_asset_id}`,
  ///   and `portfolio_activities.{tax_native, linked_tx_id}`.
  /// - Rebuilds `transactions` / `portfolio_activities` CHECK constraints safely
  ///   only when `'loan_payment'`/`'asset_purchase'` or `'SPLIT'` are absent.
  Future<void> _ensureV51BalanceSheetAndPortfolioSchema() async {
    await customStatement('''
      CREATE TABLE IF NOT EXISTS fixed_assets (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        asset_category TEXT NOT NULL CHECK (
          asset_category IN ('vehicle', 'tech_gear', 'property', 'valuables', 'home')
        ),
        purchase_date TEXT NOT NULL,
        purchase_price_idr INTEGER NOT NULL DEFAULT 0 CHECK (purchase_price_idr >= 0),
        current_value_idr INTEGER NOT NULL DEFAULT 0 CHECK (current_value_idr >= 0),
        depreciation_rate_bps INTEGER NOT NULL DEFAULT 0 CHECK (depreciation_rate_bps BETWEEN 0 AND 10000),
        spt_code TEXT DEFAULT NULL,
        note TEXT NOT NULL DEFAULT '',
        is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL,
        server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
        sync_seq INTEGER NOT NULL DEFAULT 0,
        created_by_user_id TEXT DEFAULT NULL,
        created_by_name TEXT NOT NULL DEFAULT '',
        updated_by_user_id TEXT DEFAULT NULL,
        updated_by_name TEXT NOT NULL DEFAULT ''
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS loan_payables (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        lender TEXT NOT NULL DEFAULT '',
        loan_type TEXT NOT NULL CHECK (
          loan_type IN ('auto_loan', 'bike_loan', 'mortgage', 'personal_payable', 'other_payable')
        ),
        maturity_tier TEXT NOT NULL DEFAULT 'long_term' CHECK (
          maturity_tier IN ('short_term', 'long_term')
        ),
        initial_principal_idr INTEGER NOT NULL CHECK (initial_principal_idr > 0),
        monthly_payment_idr INTEGER NOT NULL DEFAULT 0 CHECK (monthly_payment_idr >= 0),
        interest_rate_bps INTEGER NOT NULL DEFAULT 0 CHECK (interest_rate_bps >= 0),
        total_months INTEGER NOT NULL DEFAULT 12 CHECK (total_months > 0),
        due_day INTEGER DEFAULT NULL CHECK (due_day IS NULL OR (due_day BETWEEN 1 AND 31)),
        start_date TEXT NOT NULL,
        linked_asset_id TEXT DEFAULT NULL REFERENCES fixed_assets(id) ON DELETE SET NULL,
        note TEXT NOT NULL DEFAULT '',
        is_paid_off INTEGER NOT NULL DEFAULT 0 CHECK (is_paid_off IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL,
        server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
        sync_seq INTEGER NOT NULL DEFAULT 0,
        created_by_user_id TEXT DEFAULT NULL,
        created_by_name TEXT NOT NULL DEFAULT '',
        updated_by_user_id TEXT DEFAULT NULL,
        updated_by_name TEXT NOT NULL DEFAULT ''
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS savings_goals (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        emoticon TEXT NOT NULL DEFAULT '🎯',
        target_idr INTEGER NOT NULL CHECK (target_idr > 0),
        current_saved_idr INTEGER NOT NULL DEFAULT 0 CHECK (current_saved_idr >= 0),
        monthly_auto_idr INTEGER NOT NULL DEFAULT 0 CHECK (monthly_auto_idr >= 0),
        target_date TEXT DEFAULT NULL,
        linked_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE SET NULL,
        note TEXT NOT NULL DEFAULT '',
        is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL,
        server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
        sync_seq INTEGER NOT NULL DEFAULT 0,
        created_by_user_id TEXT DEFAULT NULL,
        created_by_name TEXT NOT NULL DEFAULT '',
        updated_by_user_id TEXT DEFAULT NULL,
        updated_by_name TEXT NOT NULL DEFAULT ''
      )
    ''');

    // accounts: one-time backfill so subsequent DB opens preserve user opt-outs.
    final accInfo = await queryMaps('PRAGMA table_info(accounts)');
    if (accInfo.isNotEmpty) {
      final accCols = accInfo.map((r) => r['name'] as String).toSet();
      if (!accCols.contains('is_in_cash_pool')) {
        await customStatement(
          'ALTER TABLE accounts ADD COLUMN is_in_cash_pool INTEGER NOT NULL DEFAULT 0 CHECK (is_in_cash_pool IN (0, 1))',
        );
        await executeUpdate(
          "UPDATE accounts SET is_in_cash_pool = 1 WHERE account_type IN ('bank', 'ewallet', 'cash')",
        );
      }
      if (!accCols.contains('is_pool_master')) {
        await customStatement(
          'ALTER TABLE accounts ADD COLUMN is_pool_master INTEGER NOT NULL DEFAULT 0 CHECK (is_pool_master IN (0, 1))',
        );
      }
    }

    // categories
    final catInfo = await queryMaps('PRAGMA table_info(categories)');
    if (catInfo.isNotEmpty) {
      final catCols = catInfo.map((r) => r['name'] as String).toSet();
      if (!catCols.contains('is_essential')) {
        await customStatement(
          'ALTER TABLE categories ADD COLUMN is_essential INTEGER NOT NULL DEFAULT 1 CHECK (is_essential IN (0, 1))',
        );
      }
    }

    // transaction_splits
    final spInfo = await queryMaps('PRAGMA table_info(transaction_splits)');
    if (spInfo.isNotEmpty) {
      final spCols = spInfo.map((r) => r['name'] as String).toSet();
      if (!spCols.contains('category_id')) {
        await customStatement(
          'ALTER TABLE transaction_splits ADD COLUMN category_id TEXT DEFAULT NULL REFERENCES categories(id) ON DELETE RESTRICT',
        );
      }
    }

    // portfolio_holdings
    final phInfo = await queryMaps('PRAGMA table_info(portfolio_holdings)');
    if (phInfo.isNotEmpty) {
      final phCols = phInfo.map((r) => r['name'] as String).toSet();
      if (!phCols.contains('rdn_account_id')) {
        await customStatement(
          'ALTER TABLE portfolio_holdings ADD COLUMN rdn_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE SET NULL',
        );
      }
      if (!phCols.contains('last_price_updated_at')) {
        await customStatement(
          'ALTER TABLE portfolio_holdings ADD COLUMN last_price_updated_at TEXT DEFAULT NULL',
        );
      }
    }

    // Check transactions & portfolio_activities CHECK constraints.
    final txRows = await queryMaps(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'transactions'",
    );
    final txSql =
        (txRows.isNotEmpty ? txRows.first['sql'] as String? : null) ?? '';
    final needsTxRebuild = txSql.isNotEmpty &&
        (!txSql.contains("'loan_payment'") ||
            !txSql.contains("'asset_purchase'"));

    final paRows = await queryMaps(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'portfolio_activities'",
    );
    final paSql =
        (paRows.isNotEmpty ? paRows.first['sql'] as String? : null) ?? '';
    final needsPaRebuild = paSql.isNotEmpty && !paSql.contains("'SPLIT'");

    if (needsTxRebuild || needsPaRebuild) {
      await customStatement('PRAGMA foreign_keys = OFF');
      await customStatement('PRAGMA legacy_alter_table = ON');
      try {
        await transaction(() async {
          if (needsTxRebuild) {
            final oldInfo = await queryMaps('PRAGMA table_info(transactions)');
            final oldCols = oldInfo.map((r) => r['name'] as String).toSet();
            String sel(String col, String fallback) =>
                oldCols.contains(col) ? col : fallback;

            await customStatement('DROP TABLE IF EXISTS _rebuild_transactions');
            await customStatement('''
              CREATE TABLE _rebuild_transactions (
                id TEXT PRIMARY KEY,
                tx_date TEXT NOT NULL,
                tx_type TEXT NOT NULL CHECK (
                  tx_type IN (
                    'expense', 'income', 'transfer', 'cc_payment',
                    'investment_funding', 'rdn_withdrawal', 'dividend',
                    'p2p_yield', 'installment_bill', 'reconciliation_adj',
                    'spouse_transfer', 'loan_payment', 'asset_purchase'
                  )
                ),
                account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
                to_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
                amount_idr INTEGER NOT NULL CHECK (amount_idr > 0),
                fee_idr INTEGER NOT NULL DEFAULT 0 CHECK (fee_idr >= 0),
                category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
                merchant TEXT NOT NULL,
                note TEXT DEFAULT '',
                ref_no TEXT DEFAULT NULL,
                source TEXT NOT NULL DEFAULT 'manual' CHECK (
                  source IN ('manual', 'ocr', 'csv', 'notification', 'cicilan', 'recurring', 'reconciliation')
                ),
                source_hash TEXT DEFAULT NULL,
                linked_cicilan_id TEXT DEFAULT NULL REFERENCES cicilan_plans(id) ON DELETE SET NULL,
                installment_no INTEGER DEFAULT NULL,
                payment_source_tag TEXT DEFAULT NULL,
                linked_loan_id TEXT DEFAULT NULL REFERENCES loan_payables(id) ON DELETE SET NULL,
                principal_idr INTEGER NOT NULL DEFAULT 0 CHECK (principal_idr >= 0),
                interest_idr INTEGER NOT NULL DEFAULT 0 CHECK (interest_idr >= 0),
                linked_asset_id TEXT DEFAULT NULL REFERENCES fixed_assets(id) ON DELETE SET NULL,
                owner_scope TEXT NOT NULL DEFAULT 'personal' CHECK (owner_scope IN ('personal', 'household', 'family_support')),
                is_untraced INTEGER NOT NULL DEFAULT 0 CHECK (is_untraced IN (0, 1)),
                is_reconciled INTEGER NOT NULL DEFAULT 0 CHECK (is_reconciled IN (0, 1)),
                is_locked INTEGER NOT NULL DEFAULT 0 CHECK (is_locked IN (0, 1)),
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                household_id TEXT DEFAULT NULL,
                owner_user_id TEXT DEFAULT NULL,
                visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
                updated_at_ms INTEGER NOT NULL DEFAULT 0,
                deleted_at_ms INTEGER DEFAULT NULL,
                server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
                sync_seq INTEGER NOT NULL DEFAULT 0,
                created_by_user_id TEXT DEFAULT NULL,
                created_by_name TEXT NOT NULL DEFAULT '',
                updated_by_user_id TEXT DEFAULT NULL,
                updated_by_name TEXT NOT NULL DEFAULT ''
              )
            ''');
            await customStatement('''
              INSERT INTO _rebuild_transactions (
                id, tx_date, tx_type, account_id, to_account_id, amount_idr, fee_idr,
                category_id, merchant, note, ref_no, source, source_hash,
                linked_cicilan_id, installment_no, payment_source_tag, linked_loan_id,
                principal_idr, interest_idr, linked_asset_id, owner_scope, is_untraced,
                is_reconciled, is_locked, created_at, updated_at, household_id,
                owner_user_id, visibility, updated_at_ms, deleted_at_ms,
                server_updated_at_ms, sync_seq, created_by_user_id, created_by_name,
                updated_by_user_id, updated_by_name
              )
              SELECT
                id, tx_date, tx_type, account_id, to_account_id, amount_idr, fee_idr,
                category_id, merchant, note, ref_no, source, source_hash,
                linked_cicilan_id, installment_no,
                ${sel('payment_source_tag', 'NULL')},
                ${sel('linked_loan_id', 'NULL')},
                ${sel('principal_idr', '0')},
                ${sel('interest_idr', '0')},
                ${sel('linked_asset_id', 'NULL')},
                owner_scope, is_untraced,
                is_reconciled, ${sel('is_locked', '0')}, created_at, updated_at, household_id,
                owner_user_id, visibility, updated_at_ms, deleted_at_ms,
                ${sel('server_updated_at_ms', '0')},
                ${sel('sync_seq', '0')},
                ${sel('created_by_user_id', 'NULL')},
                ${sel('created_by_name', "''")},
                ${sel('updated_by_user_id', 'NULL')},
                ${sel('updated_by_name', "''")}
              FROM transactions
            ''');
            await customStatement('DROP TABLE transactions');
            await customStatement(
              'ALTER TABLE _rebuild_transactions RENAME TO transactions',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_tx_date ON transactions(tx_date DESC)',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_tx_account ON transactions(account_id, tx_date)',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_tx_to_account ON transactions(to_account_id, tx_date)',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_tx_cicilan ON transactions(linked_cicilan_id, installment_no)',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_tx_ref ON transactions(ref_no)',
            );
            await customStatement(
              'CREATE UNIQUE INDEX IF NOT EXISTS idx_tx_source_hash_active ON transactions(source_hash) WHERE source_hash IS NOT NULL AND deleted_at_ms IS NULL',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_tx_sync ON transactions(household_id, updated_at_ms)',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_transactions_server_sync ON transactions(household_id, server_updated_at_ms, sync_seq)',
            );
          }

          if (needsPaRebuild) {
            final oldInfo =
                await queryMaps('PRAGMA table_info(portfolio_activities)');
            final oldCols = oldInfo.map((r) => r['name'] as String).toSet();
            String sel(String col, String fallback) =>
                oldCols.contains(col) ? col : fallback;

            await customStatement(
              'DROP TABLE IF EXISTS _rebuild_portfolio_activities',
            );
            await customStatement('''
              CREATE TABLE _rebuild_portfolio_activities (
                id TEXT PRIMARY KEY,
                holding_id TEXT NOT NULL REFERENCES portfolio_holdings(id) ON DELETE CASCADE,
                activity_date TEXT NOT NULL,
                activity_type TEXT NOT NULL CHECK (activity_type IN ('BUY', 'SELL', 'DIVIDEND', 'FEE', 'TAX', 'SPLIT')),
                quantity REAL NOT NULL DEFAULT 0,
                unit_price_native REAL NOT NULL DEFAULT 0,
                fee_native REAL NOT NULL DEFAULT 0,
                tax_native REAL NOT NULL DEFAULT 0,
                fx_rate INTEGER NOT NULL DEFAULT 1,
                linked_tx_id TEXT DEFAULT NULL REFERENCES transactions(id) ON DELETE SET NULL,
                note TEXT DEFAULT '',
                created_at TEXT NOT NULL,
                household_id TEXT DEFAULT NULL,
                owner_user_id TEXT DEFAULT NULL,
                visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
                updated_at_ms INTEGER NOT NULL DEFAULT 0,
                deleted_at_ms INTEGER DEFAULT NULL,
                server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
                sync_seq INTEGER NOT NULL DEFAULT 0,
                created_by_user_id TEXT DEFAULT NULL,
                created_by_name TEXT NOT NULL DEFAULT '',
                updated_by_user_id TEXT DEFAULT NULL,
                updated_by_name TEXT NOT NULL DEFAULT ''
              )
            ''');
            await customStatement('''
              INSERT INTO _rebuild_portfolio_activities (
                id, holding_id, activity_date, activity_type, quantity,
                unit_price_native, fee_native, tax_native, fx_rate, linked_tx_id,
                note, created_at, household_id, owner_user_id, visibility,
                updated_at_ms, deleted_at_ms, server_updated_at_ms, sync_seq,
                created_by_user_id, created_by_name, updated_by_user_id,
                updated_by_name
              )
              SELECT
                id, holding_id, activity_date, activity_type, quantity,
                unit_price_native, fee_native,
                ${sel('tax_native', '0')},
                fx_rate,
                ${sel('linked_tx_id', 'NULL')},
                note, created_at, household_id, owner_user_id, visibility,
                updated_at_ms, deleted_at_ms,
                ${sel('server_updated_at_ms', '0')},
                ${sel('sync_seq', '0')},
                ${sel('created_by_user_id', 'NULL')},
                ${sel('created_by_name', "''")},
                ${sel('updated_by_user_id', 'NULL')},
                ${sel('updated_by_name', "''")}
              FROM portfolio_activities
            ''');
            await customStatement('DROP TABLE portfolio_activities');
            await customStatement(
              'ALTER TABLE _rebuild_portfolio_activities RENAME TO portfolio_activities',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_port_act_holding ON portfolio_activities(holding_id, activity_date DESC)',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_portfolio_activities_server_sync ON portfolio_activities(household_id, server_updated_at_ms, sync_seq)',
            );
          }
        });
      } finally {
        await customStatement('PRAGMA legacy_alter_table = OFF');
        await customStatement('PRAGMA foreign_keys = ON');
      }
    } else {
      // Tables already carry v5.1 CHECKs; ensure any missing columns exist.
      final txInfo = await queryMaps('PRAGMA table_info(transactions)');
      if (txInfo.isNotEmpty) {
        final txCols = txInfo.map((r) => r['name'] as String).toSet();
        if (!txCols.contains('payment_source_tag')) {
          await customStatement(
            'ALTER TABLE transactions ADD COLUMN payment_source_tag TEXT DEFAULT NULL',
          );
        }
        if (!txCols.contains('linked_loan_id')) {
          await customStatement(
            'ALTER TABLE transactions ADD COLUMN linked_loan_id TEXT DEFAULT NULL REFERENCES loan_payables(id) ON DELETE SET NULL',
          );
        }
        if (!txCols.contains('principal_idr')) {
          await customStatement(
            'ALTER TABLE transactions ADD COLUMN principal_idr INTEGER NOT NULL DEFAULT 0 CHECK (principal_idr >= 0)',
          );
        }
        if (!txCols.contains('interest_idr')) {
          await customStatement(
            'ALTER TABLE transactions ADD COLUMN interest_idr INTEGER NOT NULL DEFAULT 0 CHECK (interest_idr >= 0)',
          );
        }
        if (!txCols.contains('linked_asset_id')) {
          await customStatement(
            'ALTER TABLE transactions ADD COLUMN linked_asset_id TEXT DEFAULT NULL REFERENCES fixed_assets(id) ON DELETE SET NULL',
          );
        }
      }
      final paInfo =
          await queryMaps('PRAGMA table_info(portfolio_activities)');
      if (paInfo.isNotEmpty) {
        final paCols = paInfo.map((r) => r['name'] as String).toSet();
        if (!paCols.contains('tax_native')) {
          await customStatement(
            'ALTER TABLE portfolio_activities ADD COLUMN tax_native REAL NOT NULL DEFAULT 0',
          );
        }
        if (!paCols.contains('linked_tx_id')) {
          await customStatement(
            'ALTER TABLE portfolio_activities ADD COLUMN linked_tx_id TEXT DEFAULT NULL REFERENCES transactions(id) ON DELETE SET NULL',
          );
        }
      }
    }

    // Ensure v5.1 sync & FK indexes exist on every DB.
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_tx_linked_loan ON transactions(linked_loan_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_tx_linked_asset ON transactions(linked_asset_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_loans_linked_asset ON loan_payables(linked_asset_id)',
    );
    for (final tbl in const ['fixed_assets', 'loan_payables', 'savings_goals']) {
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_${tbl}_sync ON $tbl(household_id, updated_at_ms)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_${tbl}_server_sync ON $tbl(household_id, server_updated_at_ms, sync_seq)',
      );
    }
  }

  /// Lossless additive v5.8 migration: widens `portfolio_holdings.asset_class`
  /// CHECK constraint to permit `'Deposito'`, `'Reksadana'`, and
  /// `'SBN / Obligasi'` while preserving legacy `'Reksadana & SBN'` and 100%
  /// of rows & child `portfolio_activities` FKs (`DROP` original, NEVER rename
  /// original to `_old`).
  Future<void> _ensureV58PortfolioAssetClassCheckConstraint() async {
    final phRows = await queryMaps(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'portfolio_holdings'",
    );
    final phSql =
        (phRows.isNotEmpty ? phRows.first['sql'] as String? : null) ?? '';
    if (phSql.isEmpty) return;
    final hasAllV58Classes = phSql.contains("'Deposito'") &&
        phSql.contains("'Reksadana'") &&
        phSql.contains("'SBN / Obligasi'");
    if (hasAllV58Classes) return;

    await customStatement('PRAGMA foreign_keys = OFF');
    await customStatement('PRAGMA legacy_alter_table = ON');
    try {
      await transaction(() async {
        final oldInfo =
            await queryMaps('PRAGMA table_info(portfolio_holdings)');
        final oldCols = oldInfo.map((r) => r['name'] as String).toSet();
        String sel(String col, String fallback) =>
            oldCols.contains(col) ? col : fallback;

        await customStatement(
          'DROP TABLE IF EXISTS _rebuild_portfolio_holdings',
        );
        await customStatement('''
          CREATE TABLE _rebuild_portfolio_holdings (
            id TEXT PRIMARY KEY,
            symbol TEXT NOT NULL,
            name TEXT NOT NULL,
            asset_class TEXT NOT NULL CHECK (
              asset_class IN (
                'IDX Stocks', 'US / Global', 'Reksadana & SBN',
                'Reksadana', 'SBN / Obligasi', 'Deposito',
                'Crypto', 'P2P Lending', 'Gold'
              )
            ),
            broker TEXT NOT NULL,
            currency TEXT NOT NULL CHECK (currency IN ('IDR', 'USD')),
            quantity REAL NOT NULL CHECK (quantity >= 0),
            avg_cost_native REAL NOT NULL CHECK (avg_cost_native >= 0),
            current_price_native REAL NOT NULL CHECK (current_price_native >= 0),
            trade_fx_rate INTEGER NOT NULL DEFAULT 1,
            updated_at TEXT NOT NULL,
            rdn_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE SET NULL,
            last_price_updated_at TEXT DEFAULT NULL,
            household_id TEXT DEFAULT NULL,
            owner_user_id TEXT DEFAULT NULL,
            visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
            updated_at_ms INTEGER NOT NULL DEFAULT 0,
            deleted_at_ms INTEGER DEFAULT NULL,
            server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
            sync_seq INTEGER NOT NULL DEFAULT 0,
            created_by_user_id TEXT DEFAULT NULL,
            created_by_name TEXT NOT NULL DEFAULT '',
            updated_by_user_id TEXT DEFAULT NULL,
            updated_by_name TEXT NOT NULL DEFAULT ''
          )
        ''');
        await customStatement('''
          INSERT INTO _rebuild_portfolio_holdings (
            id, symbol, name, asset_class, broker, currency,
            quantity, avg_cost_native, current_price_native, trade_fx_rate,
            updated_at, rdn_account_id, last_price_updated_at,
            household_id, owner_user_id, visibility, updated_at_ms,
            deleted_at_ms, server_updated_at_ms, sync_seq,
            created_by_user_id, created_by_name, updated_by_user_id,
            updated_by_name
          )
          SELECT
            id, symbol, name, asset_class, broker, currency,
            quantity, avg_cost_native, current_price_native, trade_fx_rate,
            updated_at,
            ${sel('rdn_account_id', 'NULL')},
            ${sel('last_price_updated_at', 'NULL')},
            ${sel('household_id', 'NULL')},
            ${sel('owner_user_id', 'NULL')},
            ${sel('visibility', "'shared'")},
            ${sel('updated_at_ms', '0')},
            ${sel('deleted_at_ms', 'NULL')},
            ${sel('server_updated_at_ms', '0')},
            ${sel('sync_seq', '0')},
            ${sel('created_by_user_id', 'NULL')},
            ${sel('created_by_name', "''")},
            ${sel('updated_by_user_id', 'NULL')},
            ${sel('updated_by_name', "''")}
          FROM portfolio_holdings
        ''');
        await customStatement('DROP TABLE portfolio_holdings');
        await customStatement(
          'ALTER TABLE _rebuild_portfolio_holdings RENAME TO portfolio_holdings',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_holdings_sync ON portfolio_holdings(household_id, updated_at_ms)',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_portfolio_holdings_server_sync ON portfolio_holdings(household_id, server_updated_at_ms, sync_seq)',
        );
      });
    } finally {
      await customStatement('PRAGMA legacy_alter_table = OFF');
      await customStatement('PRAGMA foreign_keys = ON');
    }
  }

  /// Self-heals existing live databases damaged by earlier SQLite 3.26+ table
  /// renames (`ALTER TABLE transactions RENAME TO _transactions_old_4c|_v51`),
  /// which rewrote child FK targets in `sqlite_master` to missing `_old_*`
  /// tables. Preserves 100% of rows verbatim.
  Future<void> _repairDanglingForeignKeyTargets() async {
    final tableRows = await queryMaps(
      "SELECT name, sql FROM sqlite_master WHERE type = 'table' AND sql IS NOT NULL",
    );
    final existingTables = <String>{
      for (final r in tableRows) r['name'] as String,
    };
    final tableSqlByName = <String, String>{
      for (final r in tableRows) r['name'] as String: (r['sql'] as String? ?? ''),
    };

    final poisonedTables = <String>{};
    for (final name in existingTables) {
      if (name.startsWith('sqlite_')) continue;
      final ddl = tableSqlByName[name] ?? '';
      if (ddl.contains('_transactions_old_') ||
          ddl.contains('_recurring_rules_old_') ||
          ddl.contains('_portfolio_activities_old_')) {
        poisonedTables.add(name);
        continue;
      }
      final fks = await queryMaps('PRAGMA foreign_key_list($name)');
      for (final fk in fks) {
        final target = (fk['table'] as String? ?? '').trim();
        if (target.isNotEmpty &&
            (target.startsWith('_') || !existingTables.contains(target))) {
          poisonedTables.add(name);
          break;
        }
      }
    }

    const strayToCanonical = <String, String>{
      '_transactions_old_4c': 'transactions',
      '_transactions_old_v51': 'transactions',
      '_recurring_rules_old_4c': 'recurring_rules',
      '_portfolio_activities_old_v51': 'portfolio_activities',
      '_rebuild_transactions': 'transactions',
      '_rebuild_recurring_rules': 'recurring_rules',
      '_rebuild_portfolio_activities': 'portfolio_activities',
      '_heal_transaction_splits': 'transaction_splits',
      '_heal_reconciliation_logs': 'reconciliation_logs',
      '_heal_portfolio_activities': 'portfolio_activities',
    };
    final strayTablesToDrop = <String>[
      for (final e in strayToCanonical.entries)
        if (existingTables.contains(e.key) && existingTables.contains(e.value))
          e.key,
    ];

    final needsSplitsHeal = poisonedTables.contains('transaction_splits');
    final needsReconHeal = poisonedTables.contains('reconciliation_logs');
    final needsPaHeal = poisonedTables.contains('portfolio_activities');

    if (!needsSplitsHeal &&
        !needsReconHeal &&
        !needsPaHeal &&
        strayTablesToDrop.isEmpty) {
      return;
    }

    await customStatement('PRAGMA foreign_keys = OFF');
    await customStatement('PRAGMA legacy_alter_table = ON');
    try {
      await transaction(() async {
        if (needsSplitsHeal) {
          final info = await queryMaps('PRAGMA table_info(transaction_splits)');
          final cols = info.map((r) => r['name'] as String).toSet();
          String sel(String col, String fallback) =>
              cols.contains(col) ? col : fallback;

          await customStatement(
            'DROP TABLE IF EXISTS _heal_transaction_splits',
          );
          await customStatement('''
            CREATE TABLE _heal_transaction_splits (
              id TEXT PRIMARY KEY,
              transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
              account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
              amount_idr INTEGER NOT NULL CHECK (amount_idr > 0),
              category_id TEXT DEFAULT NULL REFERENCES categories(id) ON DELETE RESTRICT,
              household_id TEXT DEFAULT NULL,
              owner_user_id TEXT DEFAULT NULL,
              visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
              updated_at_ms INTEGER NOT NULL DEFAULT 0,
              deleted_at_ms INTEGER DEFAULT NULL,
              server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
              sync_seq INTEGER NOT NULL DEFAULT 0,
              created_by_user_id TEXT DEFAULT NULL,
              created_by_name TEXT NOT NULL DEFAULT '',
              updated_by_user_id TEXT DEFAULT NULL,
              updated_by_name TEXT NOT NULL DEFAULT ''
            )
          ''');
          await customStatement('''
            INSERT INTO _heal_transaction_splits (
              id, transaction_id, account_id, amount_idr, category_id,
              household_id, owner_user_id, visibility, updated_at_ms,
              deleted_at_ms, server_updated_at_ms, sync_seq,
              created_by_user_id, created_by_name,
              updated_by_user_id, updated_by_name
            )
            SELECT
              id, transaction_id, account_id, amount_idr,
              ${sel('category_id', 'NULL')},
              ${sel('household_id', 'NULL')},
              ${sel('owner_user_id', 'NULL')},
              ${sel('visibility', "'shared'")},
              ${sel('updated_at_ms', '0')},
              ${sel('deleted_at_ms', 'NULL')},
              ${sel('server_updated_at_ms', '0')},
              ${sel('sync_seq', '0')},
              ${sel('created_by_user_id', 'NULL')},
              ${sel('created_by_name', "''")},
              ${sel('updated_by_user_id', 'NULL')},
              ${sel('updated_by_name', "''")}
            FROM transaction_splits
          ''');
          await customStatement('DROP TABLE transaction_splits');
          await customStatement(
            'ALTER TABLE _heal_transaction_splits RENAME TO transaction_splits',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_splits_tx ON transaction_splits(transaction_id)',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_transaction_splits_server_sync ON transaction_splits(household_id, server_updated_at_ms, sync_seq)',
          );
        }

        if (needsReconHeal) {
          final info = await queryMaps('PRAGMA table_info(reconciliation_logs)');
          final cols = info.map((r) => r['name'] as String).toSet();
          String sel(String col, String fallback) =>
              cols.contains(col) ? col : fallback;

          await customStatement(
            'DROP TABLE IF EXISTS _heal_reconciliation_logs',
          );
          await customStatement('''
            CREATE TABLE _heal_reconciliation_logs (
              id TEXT PRIMARY KEY,
              account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
              checked_at TEXT NOT NULL,
              book_balance_idr INTEGER NOT NULL,
              actual_balance_idr INTEGER NOT NULL,
              drift_idr INTEGER NOT NULL,
              adjustment_tx_id TEXT DEFAULT NULL REFERENCES transactions(id) ON DELETE SET NULL,
              note TEXT DEFAULT '',
              household_id TEXT DEFAULT NULL,
              owner_user_id TEXT DEFAULT NULL,
              visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
              updated_at_ms INTEGER NOT NULL DEFAULT 0,
              deleted_at_ms INTEGER DEFAULT NULL,
              server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
              sync_seq INTEGER NOT NULL DEFAULT 0,
              created_by_user_id TEXT DEFAULT NULL,
              created_by_name TEXT NOT NULL DEFAULT '',
              updated_by_user_id TEXT DEFAULT NULL,
              updated_by_name TEXT NOT NULL DEFAULT ''
            )
          ''');
          await customStatement('''
            INSERT INTO _heal_reconciliation_logs (
              id, account_id, checked_at, book_balance_idr, actual_balance_idr,
              drift_idr, adjustment_tx_id, note, household_id, owner_user_id,
              visibility, updated_at_ms, deleted_at_ms, server_updated_at_ms,
              sync_seq, created_by_user_id, created_by_name,
              updated_by_user_id, updated_by_name
            )
            SELECT
              id, account_id, checked_at, book_balance_idr, actual_balance_idr,
              drift_idr, adjustment_tx_id, ${sel('note', "''")},
              ${sel('household_id', 'NULL')},
              ${sel('owner_user_id', 'NULL')},
              ${sel('visibility', "'shared'")},
              ${sel('updated_at_ms', '0')},
              ${sel('deleted_at_ms', 'NULL')},
              ${sel('server_updated_at_ms', '0')},
              ${sel('sync_seq', '0')},
              ${sel('created_by_user_id', 'NULL')},
              ${sel('created_by_name', "''")},
              ${sel('updated_by_user_id', 'NULL')},
              ${sel('updated_by_name', "''")}
            FROM reconciliation_logs
          ''');
          await customStatement('DROP TABLE reconciliation_logs');
          await customStatement(
            'ALTER TABLE _heal_reconciliation_logs RENAME TO reconciliation_logs',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_reconciliation_logs_server_sync ON reconciliation_logs(household_id, server_updated_at_ms, sync_seq)',
          );
        }

        if (needsPaHeal) {
          final info =
              await queryMaps('PRAGMA table_info(portfolio_activities)');
          final cols = info.map((r) => r['name'] as String).toSet();
          String sel(String col, String fallback) =>
              cols.contains(col) ? col : fallback;

          await customStatement(
            'DROP TABLE IF EXISTS _heal_portfolio_activities',
          );
          await customStatement('''
            CREATE TABLE _heal_portfolio_activities (
              id TEXT PRIMARY KEY,
              holding_id TEXT NOT NULL REFERENCES portfolio_holdings(id) ON DELETE CASCADE,
              activity_date TEXT NOT NULL,
              activity_type TEXT NOT NULL CHECK (activity_type IN ('BUY', 'SELL', 'DIVIDEND', 'FEE', 'TAX', 'SPLIT')),
              quantity REAL NOT NULL DEFAULT 0,
              unit_price_native REAL NOT NULL DEFAULT 0,
              fee_native REAL NOT NULL DEFAULT 0,
              tax_native REAL NOT NULL DEFAULT 0,
              fx_rate INTEGER NOT NULL DEFAULT 1,
              linked_tx_id TEXT DEFAULT NULL REFERENCES transactions(id) ON DELETE SET NULL,
              note TEXT DEFAULT '',
              created_at TEXT NOT NULL,
              household_id TEXT DEFAULT NULL,
              owner_user_id TEXT DEFAULT NULL,
              visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
              updated_at_ms INTEGER NOT NULL DEFAULT 0,
              deleted_at_ms INTEGER DEFAULT NULL,
              server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
              sync_seq INTEGER NOT NULL DEFAULT 0,
              created_by_user_id TEXT DEFAULT NULL,
              created_by_name TEXT NOT NULL DEFAULT '',
              updated_by_user_id TEXT DEFAULT NULL,
              updated_by_name TEXT NOT NULL DEFAULT ''
            )
          ''');
          await customStatement('''
            INSERT INTO _heal_portfolio_activities (
              id, holding_id, activity_date, activity_type, quantity,
              unit_price_native, fee_native, tax_native, fx_rate, linked_tx_id,
              note, created_at, household_id, owner_user_id, visibility,
              updated_at_ms, deleted_at_ms, server_updated_at_ms, sync_seq,
              created_by_user_id, created_by_name, updated_by_user_id,
              updated_by_name
            )
            SELECT
              id, holding_id, activity_date, activity_type, quantity,
              unit_price_native, fee_native,
              ${sel('tax_native', '0')},
              fx_rate,
              ${sel('linked_tx_id', 'NULL')},
              ${sel('note', "''")},
              created_at,
              ${sel('household_id', 'NULL')},
              ${sel('owner_user_id', 'NULL')},
              ${sel('visibility', "'shared'")},
              ${sel('updated_at_ms', '0')},
              ${sel('deleted_at_ms', 'NULL')},
              ${sel('server_updated_at_ms', '0')},
              ${sel('sync_seq', '0')},
              ${sel('created_by_user_id', 'NULL')},
              ${sel('created_by_name', "''")},
              ${sel('updated_by_user_id', 'NULL')},
              ${sel('updated_by_name', "''")}
            FROM portfolio_activities
          ''');
          await customStatement('DROP TABLE portfolio_activities');
          await customStatement(
            'ALTER TABLE _heal_portfolio_activities RENAME TO portfolio_activities',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_port_act_holding ON portfolio_activities(holding_id, activity_date DESC)',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_portfolio_activities_server_sync ON portfolio_activities(household_id, server_updated_at_ms, sync_seq)',
          );
        }

        for (final stray in strayTablesToDrop) {
          await customStatement('DROP TABLE IF EXISTS $stray');
        }
      });
    } finally {
      await customStatement('PRAGMA legacy_alter_table = OFF');
      await customStatement('PRAGMA foreign_keys = ON');
    }
  }

  Variable<Object> _toVariable(Object? arg) {
    if (arg == null) return const Variable<Object>(null);
    if (arg is int) return Variable.withInt(arg);
    if (arg is double) return Variable.withReal(arg);
    if (arg is String) return Variable.withString(arg);
    if (arg is bool) return Variable.withBool(arg);
    if (arg is Uint8List) return Variable.withBlob(arg);
    return Variable<Object>(arg);
  }

  List<Variable<Object>> _toVariables(List<Object?> args) =>
      args.map(_toVariable).toList(growable: false);

  Future<List<Map<String, Object?>>> queryMaps(
    String sql, [
    List<Object?> args = const [],
  ]) async {
    final rows = await customSelect(sql, variables: _toVariables(args)).get();
    return rows.map((r) => r.data).toList(growable: false);
  }

  Future<int> queryCount(
    String sql, [
    List<Object?> args = const [],
  ]) async {
    final rows = await queryMaps(sql, args);
    if (rows.isEmpty || rows.first.values.isEmpty) return 0;
    return (rows.first.values.first as num?)?.toInt() ?? 0;
  }

  Future<int> executeUpdate(
    String sql, [
    List<Object?> args = const [],
  ]) {
    return customUpdate(sql, variables: _toVariables(args));
  }

  Future<void> executeStatement(
    String sql, [
    List<Object?> args = const [],
  ]) {
    return customStatement(sql, args);
  }

  /// Safe UPDATE-else-INSERT helper that NEVER triggers `ON DELETE CASCADE`
  /// on child tables (unlike `INSERT OR REPLACE`).
  Future<void> upsertRow(
    String table,
    String keyCol,
    Object keyVal,
    Map<String, Object?> values,
  ) async {
    final updateCols = values.keys.where((k) => k != keyCol).toList();
    if (updateCols.isNotEmpty) {
      final setClause = updateCols.map((c) => '$c = ?').join(', ');
      final args = [
        for (final c in updateCols) values[c],
        keyVal,
      ];
      final updated = await executeUpdate(
        'UPDATE $table SET $setClause WHERE $keyCol = ?',
        args,
      );
      if (updated > 0) return;
    }

    final cols = values.keys.toList();
    final placeholders = List.filled(cols.length, '?').join(', ');
    await executeUpdate(
      'INSERT INTO $table (${cols.join(', ')}) VALUES ($placeholders)',
      [for (final c in cols) values[c]],
    );
  }

  /// Executes `INSERT OR IGNORE` via `customUpdate` so SQLite `changes()`
  /// accurately returns `1` on insert and `0` when skipped by a UNIQUE index.
  Future<int> insertIgnoreRow(
    String table,
    Map<String, Object?> values,
  ) {
    final cols = values.keys.toList();
    final placeholders = List.filled(cols.length, '?').join(', ');
    return executeUpdate(
      'INSERT OR IGNORE INTO $table (${cols.join(', ')}) VALUES ($placeholders)',
      [for (final c in cols) values[c]],
    );
  }

  /// Creates the complete v4 schema (all 12 core tables + `pending_ops` outbox + indexes).
  Future<void> createV4Schema() async {
    await customStatement('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS accounts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        institution TEXT NOT NULL,
        account_type TEXT NOT NULL CHECK (
          account_type IN ('bank', 'ewallet', 'cash', 'cc', 'clearing', 'rdn', 'fixed_asset', 'loan')
        ),
        currency TEXT NOT NULL DEFAULT 'IDR' CHECK (currency IN ('IDR', 'USD')),
        opening_balance_idr INTEGER NOT NULL DEFAULT 0,
        opening_balance_date TEXT NOT NULL DEFAULT '2026-12-01',
        credit_limit_idr INTEGER DEFAULT NULL,
        statement_day INTEGER DEFAULT NULL CHECK (statement_day IS NULL OR (statement_day BETWEEN 1 AND 31)),
        due_day INTEGER DEFAULT NULL CHECK (due_day IS NULL OR (due_day BETWEEN 1 AND 31)),
        default_funding_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE SET NULL,
        owner_scope TEXT NOT NULL DEFAULT 'personal' CHECK (owner_scope IN ('personal', 'household', 'family_support')),
        last_reconciled_at TEXT DEFAULT NULL,
        last_reconciled_balance_idr INTEGER DEFAULT NULL,
        is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
        is_in_cash_pool INTEGER NOT NULL DEFAULT 0 CHECK (is_in_cash_pool IN (0, 1)),
        is_pool_master INTEGER NOT NULL DEFAULT 0 CHECK (is_pool_master IN (0, 1)),
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        emoticon TEXT NOT NULL,
        category_group TEXT NOT NULL CHECK (category_group IN ('expense', 'income', 'transfer', 'fee', 'reconciliation')),
        monthly_budget_idr INTEGER DEFAULT NULL,
        regex_pattern TEXT DEFAULT NULL,
        is_core_living INTEGER NOT NULL DEFAULT 1 CHECK (is_core_living IN (0, 1)),
        is_essential INTEGER NOT NULL DEFAULT 1 CHECK (is_essential IN (0, 1)),
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS fixed_assets (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        asset_category TEXT NOT NULL CHECK (
          asset_category IN ('vehicle', 'tech_gear', 'property', 'valuables', 'home')
        ),
        purchase_date TEXT NOT NULL,
        purchase_price_idr INTEGER NOT NULL DEFAULT 0 CHECK (purchase_price_idr >= 0),
        current_value_idr INTEGER NOT NULL DEFAULT 0 CHECK (current_value_idr >= 0),
        depreciation_rate_bps INTEGER NOT NULL DEFAULT 0 CHECK (depreciation_rate_bps BETWEEN 0 AND 10000),
        spt_code TEXT DEFAULT NULL,
        note TEXT NOT NULL DEFAULT '',
        is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL,
        server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
        sync_seq INTEGER NOT NULL DEFAULT 0,
        created_by_user_id TEXT DEFAULT NULL,
        created_by_name TEXT NOT NULL DEFAULT '',
        updated_by_user_id TEXT DEFAULT NULL,
        updated_by_name TEXT NOT NULL DEFAULT ''
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS loan_payables (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        lender TEXT NOT NULL DEFAULT '',
        loan_type TEXT NOT NULL CHECK (
          loan_type IN ('auto_loan', 'bike_loan', 'mortgage', 'personal_payable', 'other_payable')
        ),
        maturity_tier TEXT NOT NULL DEFAULT 'long_term' CHECK (
          maturity_tier IN ('short_term', 'long_term')
        ),
        initial_principal_idr INTEGER NOT NULL CHECK (initial_principal_idr > 0),
        monthly_payment_idr INTEGER NOT NULL DEFAULT 0 CHECK (monthly_payment_idr >= 0),
        interest_rate_bps INTEGER NOT NULL DEFAULT 0 CHECK (interest_rate_bps >= 0),
        total_months INTEGER NOT NULL DEFAULT 12 CHECK (total_months > 0),
        due_day INTEGER DEFAULT NULL CHECK (due_day IS NULL OR (due_day BETWEEN 1 AND 31)),
        start_date TEXT NOT NULL,
        linked_asset_id TEXT DEFAULT NULL REFERENCES fixed_assets(id) ON DELETE SET NULL,
        note TEXT NOT NULL DEFAULT '',
        is_paid_off INTEGER NOT NULL DEFAULT 0 CHECK (is_paid_off IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL,
        server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
        sync_seq INTEGER NOT NULL DEFAULT 0,
        created_by_user_id TEXT DEFAULT NULL,
        created_by_name TEXT NOT NULL DEFAULT '',
        updated_by_user_id TEXT DEFAULT NULL,
        updated_by_name TEXT NOT NULL DEFAULT ''
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS savings_goals (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        emoticon TEXT NOT NULL DEFAULT '🎯',
        target_idr INTEGER NOT NULL CHECK (target_idr > 0),
        current_saved_idr INTEGER NOT NULL DEFAULT 0 CHECK (current_saved_idr >= 0),
        monthly_auto_idr INTEGER NOT NULL DEFAULT 0 CHECK (monthly_auto_idr >= 0),
        target_date TEXT DEFAULT NULL,
        linked_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE SET NULL,
        note TEXT NOT NULL DEFAULT '',
        is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL,
        server_updated_at_ms INTEGER NOT NULL DEFAULT 0,
        sync_seq INTEGER NOT NULL DEFAULT 0,
        created_by_user_id TEXT DEFAULT NULL,
        created_by_name TEXT NOT NULL DEFAULT '',
        updated_by_user_id TEXT DEFAULT NULL,
        updated_by_name TEXT NOT NULL DEFAULT ''
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS cicilan_plans (
        id TEXT PRIMARY KEY,
        cc_account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        title TEXT NOT NULL,
        category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
        principal_idr INTEGER NOT NULL CHECK (principal_idr > 0),
        total_months INTEGER NOT NULL CHECK (total_months > 0),
        paid_months INTEGER NOT NULL DEFAULT 0 CHECK (paid_months >= 0),
        monthly_idr INTEGER NOT NULL CHECK (monthly_idr > 0),
        remainder_idr INTEGER NOT NULL DEFAULT 0,
        admin_fee_idr INTEGER NOT NULL DEFAULT 0,
        start_date TEXT NOT NULL,
        next_due_date TEXT NOT NULL,
        is_paid_off INTEGER NOT NULL DEFAULT 0 CHECK (is_paid_off IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS transactions (
        id TEXT PRIMARY KEY,
        tx_date TEXT NOT NULL,
        tx_type TEXT NOT NULL CHECK (
          tx_type IN (
            'expense', 'income', 'transfer', 'cc_payment',
            'investment_funding', 'rdn_withdrawal', 'dividend',
            'p2p_yield', 'installment_bill', 'reconciliation_adj',
            'spouse_transfer', 'loan_payment', 'asset_purchase'
          )
        ),
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        to_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        amount_idr INTEGER NOT NULL CHECK (amount_idr > 0),
        fee_idr INTEGER NOT NULL DEFAULT 0 CHECK (fee_idr >= 0),
        category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
        merchant TEXT NOT NULL,
        note TEXT DEFAULT '',
        ref_no TEXT DEFAULT NULL,
        source TEXT NOT NULL DEFAULT 'manual' CHECK (
          source IN ('manual', 'ocr', 'csv', 'notification', 'cicilan', 'recurring', 'reconciliation')
        ),
        source_hash TEXT DEFAULT NULL,
        linked_cicilan_id TEXT DEFAULT NULL REFERENCES cicilan_plans(id) ON DELETE SET NULL,
        installment_no INTEGER DEFAULT NULL,
        payment_source_tag TEXT DEFAULT NULL,
        linked_loan_id TEXT DEFAULT NULL REFERENCES loan_payables(id) ON DELETE SET NULL,
        principal_idr INTEGER NOT NULL DEFAULT 0 CHECK (principal_idr >= 0),
        interest_idr INTEGER NOT NULL DEFAULT 0 CHECK (interest_idr >= 0),
        linked_asset_id TEXT DEFAULT NULL REFERENCES fixed_assets(id) ON DELETE SET NULL,
        owner_scope TEXT NOT NULL DEFAULT 'personal' CHECK (owner_scope IN ('personal', 'household', 'family_support')),
        is_untraced INTEGER NOT NULL DEFAULT 0 CHECK (is_untraced IN (0, 1)),
        is_reconciled INTEGER NOT NULL DEFAULT 0 CHECK (is_reconciled IN (0, 1)),
        is_locked INTEGER NOT NULL DEFAULT 0 CHECK (is_locked IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS transaction_splits (
        id TEXT PRIMARY KEY,
        transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        amount_idr INTEGER NOT NULL CHECK (amount_idr > 0),
        category_id TEXT DEFAULT NULL REFERENCES categories(id) ON DELETE RESTRICT,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS recurring_rules (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        tx_type TEXT NOT NULL CHECK (tx_type IN ('expense', 'income', 'transfer', 'spouse_transfer')),
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        to_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        amount_idr INTEGER NOT NULL CHECK (amount_idr > 0),
        category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
        day_of_month INTEGER NOT NULL CHECK (day_of_month BETWEEN 1 AND 31),
        owner_scope TEXT NOT NULL DEFAULT 'personal' CHECK (owner_scope IN ('personal', 'household', 'family_support')),
        last_posted_ym TEXT DEFAULT NULL,
        is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS portfolio_holdings (
        id TEXT PRIMARY KEY,
        symbol TEXT NOT NULL,
        name TEXT NOT NULL,
        asset_class TEXT NOT NULL CHECK (
          asset_class IN (
            'IDX Stocks', 'US / Global', 'Reksadana & SBN',
            'Reksadana', 'SBN / Obligasi', 'Deposito',
            'Crypto', 'P2P Lending', 'Gold'
          )
        ),
        broker TEXT NOT NULL,
        currency TEXT NOT NULL CHECK (currency IN ('IDR', 'USD')),
        quantity REAL NOT NULL CHECK (quantity >= 0),
        avg_cost_native REAL NOT NULL CHECK (avg_cost_native >= 0),
        current_price_native REAL NOT NULL CHECK (current_price_native >= 0),
        trade_fx_rate INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL,
        rdn_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE SET NULL,
        last_price_updated_at TEXT DEFAULT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS portfolio_activities (
        id TEXT PRIMARY KEY,
        holding_id TEXT NOT NULL REFERENCES portfolio_holdings(id) ON DELETE CASCADE,
        activity_date TEXT NOT NULL,
        activity_type TEXT NOT NULL CHECK (activity_type IN ('BUY', 'SELL', 'DIVIDEND', 'FEE', 'TAX', 'SPLIT')),
        quantity REAL NOT NULL DEFAULT 0,
        unit_price_native REAL NOT NULL DEFAULT 0,
        fee_native REAL NOT NULL DEFAULT 0,
        tax_native REAL NOT NULL DEFAULT 0,
        fx_rate INTEGER NOT NULL DEFAULT 1,
        linked_tx_id TEXT DEFAULT NULL REFERENCES transactions(id) ON DELETE SET NULL,
        note TEXT DEFAULT '',
        created_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS pending_captures (
        id TEXT PRIMARY KEY,
        captured_at TEXT NOT NULL,
        source_package TEXT NOT NULL,
        raw_title TEXT NOT NULL,
        raw_body TEXT NOT NULL,
        parsed_date TEXT NOT NULL,
        parsed_amount_idr INTEGER NOT NULL,
        parsed_merchant TEXT NOT NULL,
        suggested_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE SET NULL,
        suggested_category_id TEXT DEFAULT NULL REFERENCES categories(id) ON DELETE SET NULL,
        extracted_ref_no TEXT DEFAULT NULL,
        dedupe_key TEXT NOT NULL UNIQUE,
        status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'dismissed'))
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS reconciliation_logs (
        id TEXT PRIMARY KEY,
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        checked_at TEXT NOT NULL,
        book_balance_idr INTEGER NOT NULL,
        actual_balance_idr INTEGER NOT NULL,
        drift_idr INTEGER NOT NULL,
        adjustment_tx_id TEXT DEFAULT NULL REFERENCES transactions(id) ON DELETE SET NULL,
        note TEXT DEFAULT '',
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS monthly_closings (
        period_ym TEXT PRIMARY KEY,
        closed_at TEXT NOT NULL,
        closing_usd_idr INTEGER NOT NULL,
        liquid_cash_idr INTEGER NOT NULL,
        short_term_debt_idr INTEGER NOT NULL,
        portfolio_idr INTEGER NOT NULL,
        investable_net_worth_idr INTEGER NOT NULL,
        fixed_assets_idr INTEGER NOT NULL DEFAULT 0,
        income_idr INTEGER NOT NULL,
        core_expense_idr INTEGER NOT NULL,
        family_support_idr INTEGER NOT NULL DEFAULT 0,
        invested_idr INTEGER NOT NULL,
        untraced_drift_idr INTEGER NOT NULL DEFAULT 0,
        savings_rate_bps INTEGER NOT NULL,
        tracing_accuracy_bps INTEGER NOT NULL,
        runway_months_x10 INTEGER NOT NULL,
        grade TEXT NOT NULL CHECK (grade IN ('A', 'B', 'C', 'D')),
        is_locked INTEGER NOT NULL DEFAULT 1 CHECK (is_locked IN (0, 1)),
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');

    await _createPendingOpsAndIndexes();
    await _ensureV4SyncAndAuditColumns();
    await _ensureV51BalanceSheetAndPortfolioSchema();
  }

  Future<void> _createPendingOpsAndIndexes() async {
    await customStatement('''
      CREATE TABLE IF NOT EXISTS pending_ops (
        op_id TEXT PRIMARY KEY,
        entity_table TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        op_type TEXT NOT NULL CHECK (op_type IN ('upsert', 'delete')),
        payload_json TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        updated_at_ms INTEGER NOT NULL,
        created_at_ms INTEGER NOT NULL,
        retry_count INTEGER NOT NULL DEFAULT 0,
        last_error TEXT DEFAULT NULL,
        status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'in_flight', 'synced', 'failed'))
      )
    ''');

    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_tx_date ON transactions(tx_date DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_tx_account ON transactions(account_id, tx_date)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_tx_to_account ON transactions(to_account_id, tx_date)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_tx_cicilan ON transactions(linked_cicilan_id, installment_no)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_tx_ref ON transactions(ref_no)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_splits_tx ON transaction_splits(transaction_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_port_act_holding ON portfolio_activities(holding_id, activity_date DESC)',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_tx_source_hash_active ON transactions(source_hash) WHERE source_hash IS NOT NULL AND deleted_at_ms IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_pending_ops_queue ON pending_ops(status, created_at_ms ASC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_pending_ops_entity ON pending_ops(entity_table, entity_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_tx_sync ON transactions(household_id, updated_at_ms)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_acc_sync ON accounts(household_id, updated_at_ms)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_holdings_sync ON portfolio_holdings(household_id, updated_at_ms)',
    );
  }

  /// Non-destructive `v3 -> v4` upgrade: inspects `PRAGMA table_info` before
  /// adding each missing sync metadata column, backfills `updated_at_ms`, and
  /// creates `pending_ops` + v4 indexes.
  Future<void> migrateV3ToV4() async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    for (final table in syncableTables) {
      final info = await queryMaps('PRAGMA table_info($table)');
      if (info.isEmpty) continue;
      final existingCols = info.map((r) => r['name'] as String).toSet();

      if (!existingCols.contains('household_id')) {
        await customStatement(
          'ALTER TABLE $table ADD COLUMN household_id TEXT DEFAULT NULL',
        );
      }
      if (!existingCols.contains('owner_user_id')) {
        await customStatement(
          'ALTER TABLE $table ADD COLUMN owner_user_id TEXT DEFAULT NULL',
        );
      }
      if (!existingCols.contains('visibility')) {
        await customStatement(
          "ALTER TABLE $table ADD COLUMN visibility TEXT NOT NULL DEFAULT 'shared'",
        );
      }
      if (!existingCols.contains('updated_at_ms')) {
        await customStatement(
          'ALTER TABLE $table ADD COLUMN updated_at_ms INTEGER NOT NULL DEFAULT 0',
        );
      }
      if (!existingCols.contains('deleted_at_ms')) {
        await customStatement(
          'ALTER TABLE $table ADD COLUMN deleted_at_ms INTEGER DEFAULT NULL',
        );
      }

      await executeUpdate(
        'UPDATE $table SET updated_at_ms = ? WHERE updated_at_ms = 0',
        [nowMs],
      );
    }

    await _createPendingOpsAndIndexes();
  }

  /// Non-destructive `v1/v2 -> v3` migration ported verbatim from v3.0.0.
  /// Preserves EVERY legacy table untouched (zero `DROP TABLE`) and migrates 100% of rows.
  Future<void> migrateV1ToV3() async {
    await createV4Schema();
    final nowTs = clock.nowIsoTimestamp();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    Future<bool> hasTable(String name) async {
      final rows = await queryMaps(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
        [name],
      );
      return rows.isNotEmpty;
    }

    // Seed baseline categories so FK constraints on cicilan_plans / transactions always resolve.
    for (final c in NaivesSeedData.defaultCategories()) {
      await insertIgnoreRow(
        'categories',
        c.copyWith(updatedAtMs: nowMs).toMap(),
      );
    }

    var usdIdr = 16200;

    // 1. Migrate legacy `app_config` -> `app_settings`.
    if (await hasTable('app_config')) {
      final rows = await queryMaps('SELECT * FROM app_config LIMIT 1');
      if (rows.isNotEmpty) {
        final r = rows.first;
        usdIdr = (r['usd_idr_rate'] as num?)?.toInt() ?? 16200;
        final rawModel = r['ocr_model'] as String? ?? 'gemini-2.5-flash';
        final settings = NaivesSettings(
          usdIdr: usdIdr,
          biometricLock: (r['biometric_lock'] as num?)?.toInt() == 1,
          themeMode: (r['dark_mode'] as num?)?.toInt() == 0 ? 'washi' : 'sumi',
          ocrProvider: r['ocr_provider'] as String? ?? 'gemini',
          ocrModel:
              rawModel.contains('1.5') ? 'gemini-2.5-flash' : rawModel,
          ocrBaseUrl: r['ocr_base_url'] as String? ??
              'https://generativelanguage.googleapis.com/v1beta',
          fireAnnualExpenseIdr:
              (r['fire_annual_expense_idr'] as num?)?.toInt() ?? 108000000,
        );
        for (final kv in settings.toKeyValues().entries) {
          await upsertRow('app_settings', 'key', kv.key, {
            'key': kv.key,
            'value': kv.value,
            'updated_at': nowTs,
          });
        }
      }
    }

    // 2. Migrate legacy `category_budgets` -> `categories`.
    final categoryIdMap = <String, String>{};
    String resolveCategoryId(String rawCategory, String txTypeDb) {
      final lower = rawCategory.trim().toLowerCase();
      if (txTypeDb == 'income' || txTypeDb == 'dividend') return 'income';
      if (txTypeDb == 'transfer' ||
          txTypeDb == 'cc_payment' ||
          txTypeDb == 'investment_funding') {
        return 'transfer';
      }
      if (lower.contains('coffee') || lower.contains('kopi')) return 'coffee';
      if (lower.contains('food') ||
          lower.contains('dining') ||
          lower.contains('meal')) {
        return 'meals';
      }
      if (lower.contains('grocer') || lower.contains('minimarket')) {
        return 'groceries';
      }
      if (lower.contains('transport') ||
          lower.contains('fuel') ||
          lower.contains('vehicle')) {
        return 'mobility';
      }
      if (lower.contains('bill') ||
          lower.contains('util') ||
          lower.contains('telco')) {
        return 'telco';
      }
      if (lower.contains('family') || lower.contains('house')) return 'family';
      if (lower.contains('fee') || lower.contains('tax')) return 'fees';
      if (categoryIdMap.containsKey(lower)) return categoryIdMap[lower]!;
      return 'lifestyle';
    }

    if (await hasTable('category_budgets')) {
      final budgets = await queryMaps('SELECT * FROM category_budgets');
      var order = 20;
      for (final b in budgets) {
        final name = (b['category'] as String? ?? 'General').trim();
        final limit = (b['monthly_limit_minor'] as num?)?.toInt() ?? 0;
        final mapped = resolveCategoryId(name, 'expense');
        final slug =
            'v1_${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';
        if (mapped == 'lifestyle' && name.toLowerCase() != 'lifestyle') {
          categoryIdMap[name.toLowerCase()] = slug;
          await insertIgnoreRow(
            'categories',
            CategoryItem(
              id: slug,
              name: name,
              emoticon: '🧾',
              categoryGroup: CategoryGroup.expense,
              monthlyBudgetIdr: limit > 0 ? limit : null,
              sortOrder: order++,
              updatedAtMs: nowMs,
            ).toMap(),
          );
        } else if (limit > 0) {
          await executeUpdate(
            'UPDATE categories SET monthly_budget_idr = ?, updated_at_ms = ? WHERE id = ?',
            [limit, nowMs, mapped],
          );
        }
      }
    }

    // 3. Migrate legacy `cash_accounts` -> `accounts` (anchored at 2000-01-01).
    final migratedAccountIds = <String>{};
    if (await hasTable('cash_accounts')) {
      final rows = await queryMaps('SELECT * FROM cash_accounts');
      var order = 1;
      for (final r in rows) {
        final id = r['id'] as String;
        migratedAccountIds.add(id);
        final rawType = r['type'] as String? ?? 'bank';
        final v3Type = switch (rawType) {
          'creditCard' || 'payLater' || 'cc' => 'cc',
          'ewallet' => 'ewallet',
          'cash' => 'cash',
          'rdn' => 'rdn',
          'clearing' => 'clearing',
          _ => 'bank',
        };
        final rawCur = (r['currency'] as String? ?? 'idr').toUpperCase();
        final cur = rawCur == 'USD' ? 'USD' : 'IDR';
        final rawOpen = (r['opening_balance_minor'] as num?)?.toInt() ?? 0;
        final openIdr =
            cur == 'USD' ? ((rawOpen / 100.0) * usdIdr).round() : rawOpen;
        final rawLimit = (r['credit_limit_minor'] as num?)?.toInt() ?? 0;
        final stmt = (r['statement_day'] as num?)?.toInt();
        final due = (r['due_day'] as num?)?.toInt();

        await insertIgnoreRow('accounts', {
          'id': id,
          'name': r['name'] as String? ?? id,
          'institution': r['institution'] as String? ?? '',
          'account_type': v3Type,
          'currency': cur,
          'opening_balance_idr': openIdr,
          'opening_balance_date': '2000-01-01',
          'credit_limit_idr': v3Type == 'cc' && rawLimit > 0 ? rawLimit : null,
          'statement_day':
              v3Type == 'cc' && stmt != null && stmt >= 1 && stmt <= 31
                  ? stmt
                  : null,
          'due_day': v3Type == 'cc' && due != null && due >= 1 && due <= 31
              ? due
              : null,
          'default_funding_account_id': null,
          'owner_scope': 'personal',
          'is_archived': 0,
          'is_in_cash_pool': (v3Type == 'bank' || v3Type == 'ewallet' || v3Type == 'cash') ? 1 : 0,
          'is_pool_master': 0,
          'sort_order': order++,
          'created_at': nowTs,
          'updated_at': nowTs,
          'visibility': 'shared',
          'updated_at_ms': nowMs,
        });
      }
    }

    // 4. Migrate legacy `long_term_liabilities` -> `accounts` (`loan`).
    if (await hasTable('long_term_liabilities')) {
      final rows = await queryMaps('SELECT * FROM long_term_liabilities');
      var order = 100;
      for (final r in rows) {
        final id = 'loan_${r['id']}';
        migratedAccountIds.add(id);
        final rawCur = (r['currency'] as String? ?? 'idr').toUpperCase();
        final rawRem = (r['remaining_principal_minor'] as num?)?.toInt() ?? 0;
        final remIdr =
            rawCur == 'USD' ? ((rawRem / 100.0) * usdIdr).round() : rawRem;
        await insertIgnoreRow('accounts', {
          'id': id,
          'name': r['name'] as String? ?? 'Loan',
          'institution': (r['type'] as String? ?? 'loan').toUpperCase(),
          'account_type': 'loan',
          'currency': rawCur == 'USD' ? 'USD' : 'IDR',
          'opening_balance_idr': remIdr,
          'opening_balance_date': '2000-01-01',
          'owner_scope': 'personal',
          'is_archived': 0,
          'sort_order': order++,
          'created_at': nowTs,
          'updated_at': nowTs,
          'visibility': 'shared',
          'updated_at_ms': nowMs,
        });
      }
    }

    // 5. Migrate legacy `installment_plans` -> `cicilan_plans`.
    final migratedCicilanIds = <String>{};
    if (await hasTable('installment_plans')) {
      final rows = await queryMaps('SELECT * FROM installment_plans');
      for (final r in rows) {
        final accId = r['account_id'] as String;
        if (!migratedAccountIds.contains(accId)) continue;
        final id = r['id'] as String;
        final principal = ((r['total_principal_minor'] as num?)?.toInt() ?? 1)
            .clamp(1, 9007199254740991);
        final months =
            ((r['total_months'] as num?)?.toInt() ?? 1).clamp(1, 600);
        final paid =
            ((r['paid_months'] as num?)?.toInt() ?? 0).clamp(0, months);
        final monthly = ((r['monthly_payment_minor'] as num?)?.toInt() ??
                (principal ~/ months))
            .clamp(1, 9007199254740991);
        final rem = principal - (monthly * months);
        final startIso = clock.normalizeDateToIso(
          r['start_date_iso'] as String? ?? clock.todayIso(),
        );
        final catId = resolveCategoryId(
          r['category'] as String? ?? 'Lifestyle',
          'expense',
        );
        migratedCicilanIds.add(id);
        await insertIgnoreRow('cicilan_plans', {
          'id': id,
          'cc_account_id': accId,
          'title': r['title'] as String? ?? 'Cicilan',
          'category_id': catId,
          'principal_idr': principal,
          'total_months': months,
          'paid_months': paid,
          'monthly_idr': monthly,
          'remainder_idr': rem,
          'admin_fee_idr': 0,
          'start_date': startIso,
          'next_due_date': startIso,
          'is_paid_off': paid >= months ? 1 : 0,
          'created_at': nowTs,
          'updated_at': nowTs,
          'visibility': 'shared',
          'updated_at_ms': nowMs,
        });
      }
    }

    // 6. Migrate legacy `cash_transactions` -> `transactions`.
    if (await hasTable('cash_transactions')) {
      final rows = await queryMaps('SELECT * FROM cash_transactions');
      for (final r in rows) {
        final accId = r['account_id'] as String;
        if (!migratedAccountIds.contains(accId)) continue;
        final toId = r['to_account_id'] as String?;
        final safeToId =
            (toId != null && migratedAccountIds.contains(toId)) ? toId : null;
        final rawType = r['type'] as String? ?? 'expense';
        final v3Type = switch (rawType) {
          'income' => 'income',
          'transfer' => 'transfer',
          'investmentFunding' || 'investment_funding' => 'investment_funding',
          'ccPayment' || 'cc_payment' => 'cc_payment',
          'installmentBill' || 'installment_bill' => 'installment_bill',
          _ => 'expense',
        };
        final rawCur = (r['currency'] as String? ?? 'idr').toUpperCase();
        final rawAmt = (r['amount_minor'] as num?)?.toInt() ?? 0;
        final amtIdr = rawCur == 'USD'
            ? ((rawAmt / 100.0) * usdIdr).round().abs()
            : rawAmt.abs();
        if (amtIdr <= 0) continue;

        final rawSource = (r['source'] as String? ?? 'manual').toLowerCase();
        final v3Source = switch (rawSource) {
          'ocr' ||
          'csv' ||
          'notification' ||
          'cicilan' ||
          'recurring' ||
          'reconciliation' =>
            rawSource,
          _ => 'manual',
        };
        final linkedCicilan = r['installment_plan_id'] as String?;
        final safeCicilan = (linkedCicilan != null &&
                migratedCicilanIds.contains(linkedCicilan))
            ? linkedCicilan
            : null;
        final catId = resolveCategoryId(
          r['category'] as String? ?? 'General',
          v3Type,
        );

        await insertIgnoreRow('transactions', {
          'id': r['id'] as String,
          'tx_date': clock.normalizeDateToIso(
            r['date_iso'] as String? ?? clock.todayIso(),
          ),
          'tx_type': v3Type,
          'account_id': accId,
          'to_account_id': safeToId,
          'amount_idr': amtIdr,
          'fee_idr': 0,
          'category_id': catId,
          'merchant': (r['merchant'] as String? ?? 'Transaction').trim(),
          'note': r['note'] as String? ?? '',
          'ref_no': null,
          'source': v3Source,
          'source_hash': null,
          'linked_cicilan_id': safeCicilan,
          'installment_no': null,
          'owner_scope': 'personal',
          'is_untraced': 0,
          'is_reconciled': 0,
          'is_locked': 0,
          'created_at': nowTs,
          'updated_at': nowTs,
          'visibility': 'shared',
          'updated_at_ms': nowMs,
        });
      }
    }

    // 7. Migrate legacy `investment_assets` + `investment_activities`.
    if (await hasTable('investment_assets')) {
      final assets = await queryMaps('SELECT * FROM investment_assets');
      final activities = await hasTable('investment_activities')
          ? await queryMaps(
              'SELECT * FROM investment_activities ORDER BY date_iso ASC',
            )
          : const <Map<String, Object?>>[];

      for (final a in assets) {
        final id = a['id'] as String;
        final rawCur = (a['currency'] as String? ?? 'idr').toUpperCase();
        final isUsd = rawCur == 'USD';
        final scale = isUsd ? 100.0 : 1.0;
        final curPrice =
            ((a['current_price_minor'] as num?)?.toInt() ?? 0) / scale;
        final rawCls = a['asset_class'] as String? ?? 'idxStock';
        final v3Cls = switch (rawCls) {
          'usEquity' => 'US / Global',
          'reksadana' => 'Reksadana',
          'sbnBond' => 'SBN / Obligasi',
          'deposito' => 'Deposito',
          'crypto' => 'Crypto',
          'gold' => 'Gold',
          _ => 'IDX Stocks',
        };

        final assetActs =
            activities.where((x) => x['asset_id'] == id).toList();
        var qty = 0.0;
        var cost = 0.0;
        for (final act in assetActs) {
          final t = (act['type'] as String? ?? '').toLowerCase();
          final q = ((act['quantity_micro'] as num?)?.toInt() ?? 0) / 1000000.0;
          final px = ((act['unit_price_minor'] as num?)?.toInt() ?? 0) / scale;
          final fee = ((act['fee_minor'] as num?)?.toInt() ?? 0) / scale;
          if (t == 'buy') {
            qty += q;
            cost += (q * px) + fee;
          } else if (t == 'sell' && qty > 0) {
            final avg = cost / qty;
            qty = (qty - q).clamp(0.0, double.infinity);
            cost = qty * avg;
          }
        }
        final avgCost = qty > 0 ? cost / qty : curPrice;

        await insertIgnoreRow('portfolio_holdings', {
          'id': id,
          'symbol': a['symbol'] as String? ?? id,
          'name': a['name'] as String? ?? id,
          'asset_class': v3Cls,
          'broker': a['broker'] as String? ?? 'Stockbit',
          'currency': isUsd ? 'USD' : 'IDR',
          'quantity': qty,
          'avg_cost_native': avgCost,
          'current_price_native': curPrice,
          'trade_fx_rate': isUsd ? usdIdr : 1,
          'updated_at': a['last_price_updated_iso'] as String? ?? nowTs,
          'visibility': 'shared',
          'updated_at_ms': nowMs,
        });

        for (final act in assetActs) {
          final rawType = (act['type'] as String? ?? 'buy').toUpperCase();
          final v3ActType = const ['BUY', 'SELL', 'DIVIDEND', 'FEE', 'TAX']
                  .contains(rawType)
              ? rawType
              : 'BUY';
          await insertIgnoreRow('portfolio_activities', {
            'id': act['id'] as String,
            'holding_id': id,
            'activity_date': clock.normalizeDateToIso(
              act['date_iso'] as String? ?? clock.todayIso(),
            ),
            'activity_type': v3ActType,
            'quantity':
                ((act['quantity_micro'] as num?)?.toInt() ?? 0) / 1000000.0,
            'unit_price_native':
                ((act['unit_price_minor'] as num?)?.toInt() ?? 0) / scale,
            'fee_native': (((act['fee_minor'] as num?)?.toInt() ?? 0) +
                    ((act['tax_minor'] as num?)?.toInt() ?? 0)) /
                scale,
            'fx_rate': isUsd ? usdIdr : 1,
            'note': act['note'] as String? ?? '',
            'created_at': nowTs,
            'visibility': 'shared',
            'updated_at_ms': nowMs,
          });
        }
      }
    }

    // 8. Migrate legacy `net_worth_snapshots` -> `monthly_closings`.
    if (await hasTable('net_worth_snapshots')) {
      final snaps = await queryMaps(
        'SELECT * FROM net_worth_snapshots ORDER BY date_iso ASC',
      );
      for (final s in snaps) {
        final dateIso = clock.normalizeDateToIso(
          s['date_iso'] as String? ?? clock.todayIso(),
        );
        final ym = dateIso.substring(0, 7);
        await upsertRow('monthly_closings', 'period_ym', ym, {
          'period_ym': ym,
          'closed_at': '${dateIso}T08:30:00+07:00',
          'closing_usd_idr': usdIdr,
          'liquid_cash_idr': (s['liquid_cash_idr'] as num?)?.toInt() ?? 0,
          'short_term_debt_idr':
              (s['short_term_debt_idr'] as num?)?.toInt() ?? 0,
          'portfolio_idr': (s['portfolio_idr'] as num?)?.toInt() ?? 0,
          'investable_net_worth_idr':
              (s['net_worth_idr'] as num?)?.toInt() ?? 0,
          'fixed_assets_idr': 0,
          'income_idr': 0,
          'core_expense_idr': 0,
          'family_support_idr': 0,
          'invested_idr': 0,
          'untraced_drift_idr': 0,
          'savings_rate_bps': 0,
          'tracing_accuracy_bps': 10000,
          'runway_months_x10': 0,
          'grade': 'B',
          'is_locked': 0,
          'visibility': 'shared',
          'updated_at_ms': nowMs,
        });
      }
    }
  }
}
