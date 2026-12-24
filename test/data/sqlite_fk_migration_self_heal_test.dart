import 'dart:io';

import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

/// Builds an authentic pre-v5.1 (`v4.5`) SQLite database file on disk with
/// foreign keys pointing to `transactions(id)` from `transaction_splits`,
/// `portfolio_activities`, and `reconciliation_logs`.
void _seedV45Database(String dbPath) {
  final db = sqlite3.open(dbPath);
  try {
    db.execute('PRAGMA foreign_keys = ON');
    db.execute('''
      CREATE TABLE app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    db.execute('''
      CREATE TABLE categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        emoticon TEXT NOT NULL,
        category_group TEXT NOT NULL CHECK (category_group IN ('expense', 'income', 'transfer', 'fee', 'reconciliation')),
        monthly_budget_idr INTEGER DEFAULT NULL,
        regex_pattern TEXT DEFAULT NULL,
        is_core_living INTEGER NOT NULL DEFAULT 1 CHECK (is_core_living IN (0, 1)),
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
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
    db.execute('''
      CREATE TABLE accounts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        institution TEXT NOT NULL,
        account_type TEXT NOT NULL CHECK (account_type IN ('bank', 'ewallet', 'cash', 'cc', 'clearing', 'rdn', 'fixed_asset', 'loan')),
        currency TEXT NOT NULL DEFAULT 'IDR' CHECK (currency IN ('IDR', 'USD')),
        opening_balance_idr INTEGER NOT NULL DEFAULT 0,
        opening_balance_date TEXT NOT NULL DEFAULT '2026-12-01',
        credit_limit_idr INTEGER DEFAULT NULL,
        statement_day INTEGER DEFAULT NULL,
        due_day INTEGER DEFAULT NULL,
        default_funding_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE SET NULL,
        owner_scope TEXT NOT NULL DEFAULT 'personal',
        last_reconciled_at TEXT DEFAULT NULL,
        last_reconciled_balance_idr INTEGER DEFAULT NULL,
        is_archived INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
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
    db.execute('''
      CREATE TABLE cicilan_plans (
        id TEXT PRIMARY KEY,
        cc_account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        title TEXT NOT NULL,
        category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
        principal_idr INTEGER NOT NULL CHECK (principal_idr > 0),
        total_months INTEGER NOT NULL CHECK (total_months > 0),
        paid_months INTEGER NOT NULL DEFAULT 0,
        monthly_idr INTEGER NOT NULL CHECK (monthly_idr > 0),
        remainder_idr INTEGER NOT NULL DEFAULT 0,
        admin_fee_idr INTEGER NOT NULL DEFAULT 0,
        start_date TEXT NOT NULL,
        next_due_date TEXT NOT NULL,
        is_paid_off INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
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
    // Pre-v5.1 transactions (missing loan_payment / asset_purchase).
    db.execute('''
      CREATE TABLE transactions (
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
        source TEXT NOT NULL DEFAULT 'manual',
        source_hash TEXT DEFAULT NULL,
        linked_cicilan_id TEXT DEFAULT NULL REFERENCES cicilan_plans(id) ON DELETE SET NULL,
        installment_no INTEGER DEFAULT NULL,
        owner_scope TEXT NOT NULL DEFAULT 'personal',
        is_untraced INTEGER NOT NULL DEFAULT 0,
        is_reconciled INTEGER NOT NULL DEFAULT 0,
        is_locked INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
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
    db.execute('''
      CREATE TABLE transaction_splits (
        id TEXT PRIMARY KEY,
        transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        amount_idr INTEGER NOT NULL CHECK (amount_idr > 0),
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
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
    db.execute('''
      CREATE TABLE recurring_rules (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        tx_type TEXT NOT NULL CHECK (tx_type IN ('expense', 'income', 'transfer', 'spouse_transfer')),
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        to_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        amount_idr INTEGER NOT NULL CHECK (amount_idr > 0),
        category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
        day_of_month INTEGER NOT NULL CHECK (day_of_month BETWEEN 1 AND 31),
        owner_scope TEXT NOT NULL DEFAULT 'personal',
        last_posted_ym TEXT DEFAULT NULL,
        is_active INTEGER NOT NULL DEFAULT 1,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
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
    db.execute('''
      CREATE TABLE portfolio_holdings (
        id TEXT PRIMARY KEY,
        symbol TEXT NOT NULL,
        name TEXT NOT NULL,
        asset_class TEXT NOT NULL,
        broker TEXT NOT NULL,
        currency TEXT NOT NULL,
        quantity REAL NOT NULL,
        avg_cost_native REAL NOT NULL,
        current_price_native REAL NOT NULL,
        trade_fx_rate INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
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
    // Pre-v5.1 portfolio_activities (missing SPLIT, tax_native, linked_tx_id).
    db.execute('''
      CREATE TABLE portfolio_activities (
        id TEXT PRIMARY KEY,
        holding_id TEXT NOT NULL REFERENCES portfolio_holdings(id) ON DELETE CASCADE,
        activity_date TEXT NOT NULL,
        activity_type TEXT NOT NULL CHECK (activity_type IN ('BUY', 'SELL', 'DIVIDEND', 'FEE', 'TAX')),
        quantity REAL NOT NULL DEFAULT 0,
        unit_price_native REAL NOT NULL DEFAULT 0,
        fee_native REAL NOT NULL DEFAULT 0,
        fx_rate INTEGER NOT NULL DEFAULT 1,
        note TEXT DEFAULT '',
        created_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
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
    db.execute('''
      CREATE TABLE reconciliation_logs (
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
        visibility TEXT NOT NULL DEFAULT 'shared',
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
    db.execute('''
      CREATE TABLE monthly_closings (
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
        grade TEXT NOT NULL,
        is_locked INTEGER NOT NULL DEFAULT 1,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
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
    db.execute('''
      CREATE TABLE pending_captures (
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
        status TEXT NOT NULL DEFAULT 'pending'
      )
    ''');
    db.execute('''
      CREATE TABLE pending_ops (
        op_id TEXT PRIMARY KEY,
        entity_table TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        op_type TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        updated_at_ms INTEGER NOT NULL,
        created_at_ms INTEGER NOT NULL,
        retry_count INTEGER NOT NULL DEFAULT 0,
        last_error TEXT DEFAULT NULL,
        status TEXT NOT NULL DEFAULT 'pending'
      )
    ''');

    const hh = 'hh_test';
    const uid = '01950000-0000-7000-8000-000000000001';
    db.execute(
      "INSERT INTO categories (id, name, emoticon, category_group, household_id, owner_user_id, updated_at_ms) VALUES ('meals', 'Meals', '🍜', 'expense', '$hh', '$uid', 1000)",
    );
    db.execute(
      "INSERT INTO categories (id, name, emoticon, category_group, household_id, owner_user_id, updated_at_ms) VALUES ('reconcile', 'Untraced Drift', '🔍', 'reconciliation', '$hh', '$uid', 1000)",
    );
    db.execute(
      "INSERT INTO accounts (id, name, institution, account_type, opening_balance_idr, created_at, updated_at, household_id, owner_user_id, updated_at_ms) VALUES ('bca', 'BCA Main', 'BCA', 'bank', 5000000, '2026-12-01T00:00:00+07:00', '2026-12-01T00:00:00+07:00', '$hh', '$uid', 1000)",
    );
    db.execute(
      "INSERT INTO transactions (id, tx_date, tx_type, account_id, amount_idr, category_id, merchant, created_at, updated_at, household_id, owner_user_id, updated_at_ms) VALUES ('tx1', '2026-12-10', 'expense', 'bca', 50000, 'meals', 'Fore Coffee', '2026-12-10T00:00:00+07:00', '2026-12-10T00:00:00+07:00', '$hh', '$uid', 1000)",
    );
    db.execute(
      "INSERT INTO transaction_splits (id, transaction_id, account_id, amount_idr, household_id, owner_user_id, updated_at_ms) VALUES ('sp1', 'tx1', 'bca', 25000, '$hh', '$uid', 1000)",
    );
    db.execute(
      "INSERT INTO portfolio_holdings (id, symbol, name, asset_class, broker, currency, quantity, avg_cost_native, current_price_native, trade_fx_rate, updated_at, household_id, owner_user_id, updated_at_ms) VALUES ('h1', 'BBCA', 'Bank Central Asia', 'IDX Stocks', 'Stockbit', 'IDR', 100, 9500, 10000, 1, '2026-12-10T00:00:00+07:00', '$hh', '$uid', 1000)",
    );
    db.execute(
      "INSERT INTO portfolio_activities (id, holding_id, activity_date, activity_type, quantity, unit_price_native, fee_native, fx_rate, created_at, household_id, owner_user_id, updated_at_ms) VALUES ('pa1', 'h1', '2026-12-10', 'BUY', 100, 9500, 0, 1, '2026-12-10T00:00:00+07:00', '$hh', '$uid', 1000)",
    );
    db.execute(
      "INSERT INTO reconciliation_logs (id, account_id, checked_at, book_balance_idr, actual_balance_idr, drift_idr, adjustment_tx_id, note, household_id, owner_user_id, updated_at_ms) VALUES ('rl1', 'bca', '2026-12-15T10:00:00+07:00', 5000000, 4950000, -50000, 'tx1', 'Initial check', '$hh', '$uid', 1000)",
    );
    db.execute('PRAGMA user_version = 4');
  } finally {
    db.close();
  }
}

/// Reproduces the exact pre-v5.4.2 SQLite 3.26+ migration bug where renaming
/// `transactions` rewrote child FK references in `sqlite_master` to `_oldName`.
void _poisonWithLegacyRename(String dbPath, String oldName) {
  final db = sqlite3.open(dbPath);
  try {
    db.execute('PRAGMA foreign_keys = OFF');
    db.execute('ALTER TABLE transactions RENAME TO $oldName');
    db.execute('''
      CREATE TABLE transactions (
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
        source TEXT NOT NULL DEFAULT 'manual',
        source_hash TEXT DEFAULT NULL,
        linked_cicilan_id TEXT DEFAULT NULL REFERENCES cicilan_plans(id) ON DELETE SET NULL,
        installment_no INTEGER DEFAULT NULL,
        payment_source_tag TEXT DEFAULT NULL,
        linked_loan_id TEXT DEFAULT NULL,
        principal_idr INTEGER NOT NULL DEFAULT 0,
        interest_idr INTEGER NOT NULL DEFAULT 0,
        linked_asset_id TEXT DEFAULT NULL,
        owner_scope TEXT NOT NULL DEFAULT 'personal',
        is_untraced INTEGER NOT NULL DEFAULT 0,
        is_reconciled INTEGER NOT NULL DEFAULT 0,
        is_locked INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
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
    db.execute('''
      INSERT INTO transactions (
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
        is_reconciled, is_locked, created_at, updated_at, household_id,
        owner_user_id, visibility, updated_at_ms, deleted_at_ms,
        server_updated_at_ms, sync_seq, created_by_user_id, created_by_name,
        updated_by_user_id, updated_by_name
      FROM $oldName
    ''');
    db.execute('DROP TABLE $oldName');
    db.execute('PRAGMA foreign_keys = ON');
  } finally {
    db.close();
  }
}

void main() {
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 24, 18, 0, 0),
  );

  Future<Directory> makeTmp() async {
    final dir = await Directory.systemTemp.createTemp('naives_fk_heal_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    return dir;
  }

  Future<void> assertCleanSchemaAndFks(NaivesRepository repo) async {
    final master = await repo.driftDb.queryMaps(
      "SELECT name, sql FROM sqlite_master WHERE type = 'table' AND sql IS NOT NULL",
    );
    for (final row in master) {
      final ddl = (row['sql'] as String? ?? '');
      expect(ddl, isNot(contains('_old_')), reason: 'Table ${row['name']} still references _old_');
    }
    for (final child in const [
      'reconciliation_logs',
      'transaction_splits',
      'portfolio_activities',
    ]) {
      final fks = await repo.driftDb.queryMaps('PRAGMA foreign_key_list($child)');
      final txFk = fks.where((r) => r['table'] == 'transactions').toList();
      expect(txFk, isNotEmpty, reason: '$child should reference transactions');
    }
    final fkCheck = await repo.driftDb.queryMaps('PRAGMA foreign_key_check');
    expect(fkCheck, isEmpty);
  }

  group('v5.4.2 SQLite 3.26+ FK Migration & Live-Device Self-Heal', () {
    test('Pre-v5.1 (v4.5) DB upgrade leaves ZERO dangling FK targets and preserves 100% of rows', () async {
      final tmp = await makeTmp();
      final dbPath = p.join(tmp.path, 'v45.db');
      _seedV45Database(dbPath);

      final repo = NaivesRepository(dbPathOverride: dbPath, clock: fixedClock);
      await repo.init();
      try {
        await assertCleanSchemaAndFks(repo);
        expect(await repo.driftDb.queryCount('SELECT COUNT(*) AS c FROM transactions'), 1);
        expect(await repo.driftDb.queryCount('SELECT COUNT(*) AS c FROM transaction_splits'), 1);
        expect(await repo.driftDb.queryCount('SELECT COUNT(*) AS c FROM portfolio_activities'), 1);
        expect(await repo.driftDb.queryCount('SELECT COUNT(*) AS c FROM reconciliation_logs'), 1);

        // Verify live UPDATEs work with PRAGMA foreign_keys = ON.
        await repo.driftDb.executeUpdate(
          "UPDATE reconciliation_logs SET note = 'ok_rl' WHERE id = 'rl1'",
        );
        await repo.driftDb.executeUpdate(
          'UPDATE transaction_splits SET amount_idr = 26000 WHERE id = ?',
          ['sp1'],
        );
        await repo.driftDb.executeUpdate(
          "UPDATE portfolio_activities SET note = 'ok_pa' WHERE id = 'pa1'",
        );
      } finally {
        await repo.close();
      }
    });

    test('Already-poisoned _transactions_old_v51 DB auto-heals on boot and applyRemoteRowWithLww succeeds', () async {
      final tmp = await makeTmp();
      final dbPath = p.join(tmp.path, 'poison_v51.db');
      _seedV45Database(dbPath);
      _poisonWithLegacyRename(dbPath, '_transactions_old_v51');

      // Confirm exact screenshot bug reproduces before opening NaivesRepository.
      final raw = sqlite3.open(dbPath);
      try {
        raw.execute('PRAGMA foreign_keys = ON');
        expect(
          () => raw.execute(
            "UPDATE reconciliation_logs SET adjustment_tx_id = 'tx1', note = 'boom' WHERE id = 'rl1'",
          ),
          throwsA(
            predicate(
              (e) => e.toString().contains('_transactions_old_v51'),
            ),
          ),
        );
      } finally {
        raw.close();
      }

      // Open with v5.4.2 NaivesRepository -> must self-heal automatically.
      final repo = NaivesRepository(dbPathOverride: dbPath, clock: fixedClock);
      await repo.init();
      try {
        await assertCleanSchemaAndFks(repo);
        expect(await repo.driftDb.queryCount('SELECT COUNT(*) AS c FROM transactions'), 1);
        expect(await repo.driftDb.queryCount('SELECT COUNT(*) AS c FROM transaction_splits'), 1);
        expect(await repo.driftDb.queryCount('SELECT COUNT(*) AS c FROM portfolio_activities'), 1);
        expect(await repo.driftDb.queryCount('SELECT COUNT(*) AS c FROM reconciliation_logs'), 1);

        // Exact code path from the user's screenshot.
        final applied = await repo.applyRemoteRowWithLww(
          table: 'reconciliation_logs',
          row: {
            'id': 'rl1',
            'household_id': 'hh_test',
            'owner_user_id': '01950000-0000-7000-8000-000000000001',
            'visibility': 'shared',
            'account_id': 'bca',
            'checked_at': '2026-12-15T10:00:00+07:00',
            'book_balance_idr': 5000000,
            'actual_balance_idr': 4950000,
            'drift_idr': -50000,
            'adjustment_tx_id': 'tx1',
            'note': 'Synced cleanly after self-heal',
            'updated_at_ms': 2000,
            'deleted_at_ms': null,
            'server_updated_at_ms': 2000,
            'sync_seq': 2,
          },
          viewerHouseholdId: 'hh_test',
          viewerUserId: '01950000-0000-7000-8000-000000000001',
        );
        expect(applied, isTrue);
        final updated = await repo.getRawEntityRow('reconciliation_logs', 'rl1');
        expect(updated?['note'], 'Synced cleanly after self-heal');
        expect(updated?['adjustment_tx_id'], 'tx1');
      } finally {
        await repo.close();
      }
    });

    test('Already-poisoned _transactions_old_4c DB auto-heals identically', () async {
      final tmp = await makeTmp();
      final dbPath = p.join(tmp.path, 'poison_4c.db');
      _seedV45Database(dbPath);
      _poisonWithLegacyRename(dbPath, '_transactions_old_4c');

      final repo = NaivesRepository(dbPathOverride: dbPath, clock: fixedClock);
      await repo.init();
      try {
        await assertCleanSchemaAndFks(repo);
        await repo.driftDb.executeUpdate(
          "UPDATE reconciliation_logs SET note = 'healed_4c' WHERE id = 'rl1'",
        );
        final rl = await repo.getRawEntityRow('reconciliation_logs', 'rl1');
        expect(rl?['note'], 'healed_4c');
      } finally {
        await repo.close();
      }
    });

    test('applyRemoteRowWithLww nulls missing optional FK and defers missing required parent FK', () async {
      final tmp = await makeTmp();
      final dbPath = p.join(tmp.path, 'fk_resilience.db');
      _seedV45Database(dbPath);

      final repo = NaivesRepository(dbPathOverride: dbPath, clock: fixedClock);
      await repo.init();
      try {
        // Nullable FK pointing to a missing/private partner transaction -> nulled & saved.
        final reconApplied = await repo.applyRemoteRowWithLww(
          table: 'reconciliation_logs',
          row: {
            'id': 'rl_missing_tx',
            'household_id': 'hh_test',
            'owner_user_id': '01950000-0000-7000-8000-000000000001',
            'visibility': 'shared',
            'account_id': 'bca',
            'checked_at': '2026-12-20T10:00:00+07:00',
            'book_balance_idr': 5000000,
            'actual_balance_idr': 5000000,
            'drift_idr': 0,
            'adjustment_tx_id': 'private_missing_tx',
            'note': 'Partner private tx ref',
            'updated_at_ms': 3000,
            'deleted_at_ms': null,
            'server_updated_at_ms': 3000,
            'sync_seq': 3,
          },
          viewerHouseholdId: 'hh_test',
          viewerUserId: '01950000-0000-7000-8000-000000000001',
        );
        expect(reconApplied, isTrue);
        final savedRecon =
            await repo.getRawEntityRow('reconciliation_logs', 'rl_missing_tx');
        expect(savedRecon, isNotNull);
        expect(savedRecon?['adjustment_tx_id'], isNull);

        // Required FK pointing to missing transaction -> safely deferred (returns false).
        final splitApplied = await repo.applyRemoteRowWithLww(
          table: 'transaction_splits',
          row: {
            'id': 'sp_orphan',
            'household_id': 'hh_test',
            'owner_user_id': '01950000-0000-7000-8000-000000000001',
            'visibility': 'shared',
            'transaction_id': 'not_arrived_yet_tx',
            'account_id': 'bca',
            'amount_idr': 10000,
            'updated_at_ms': 4000,
            'deleted_at_ms': null,
            'server_updated_at_ms': 4000,
            'sync_seq': 4,
          },
          viewerHouseholdId: 'hh_test',
          viewerUserId: '01950000-0000-7000-8000-000000000001',
        );
        expect(splitApplied, isFalse);
        expect(
          await repo.getRawEntityRow('transaction_splits', 'sp_orphan'),
          isNull,
        );
      } finally {
        await repo.close();
      }
    });
  });
}
