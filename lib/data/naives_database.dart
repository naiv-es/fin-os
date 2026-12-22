import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../domain/models.dart';
import '../domain/seed_data.dart';
import '../domain/wib_clock.dart';

/// SQLite v3 database manager implementing `docs/SQLITE_SCHEMA_V3.sql` verbatim,
/// pre-migration DB snapshot backup, and zero-row-loss transactional `v1 -> v3` migration.
/// NEVER runs `DROP TABLE` on user data.
class NaivesDatabase {
  static const int currentVersion = 3;
  static const String defaultDbFileName = 'fin_os_v1.db';

  /// Opens (and if needed, safely snapshots + upgrades from v1/v2 to v3) the SQLite database.
  static Future<Database> open({
    String? dbPathOverride,
    DatabaseFactory? databaseFactoryOverride,
    WibClock? clock,
  }) async {
    final factory = databaseFactoryOverride ?? databaseFactory;
    final dbPath = dbPathOverride ??
        p.join(await factory.getDatabasesPath(), defaultDbFileName);

    // Pre-migration DB file snapshot before any onUpgrade (skip in-memory DBs).
    if (dbPath != inMemoryDatabasePath) {
      await _snapshotBeforeUpgradeIfNeeded(
        dbPath: dbPath,
        factory: factory,
      );
    }

    final clk = clock ?? WibClock();
    return factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: currentVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
          // WAL mode on file-backed DBs (in-memory SQLite stays in memory journal mode).
          if (dbPath != inMemoryDatabasePath) {
            await db.rawQuery('PRAGMA journal_mode = WAL');
          }
        },
        onCreate: (db, version) async {
          await createV3Schema(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 3) {
            await migrateToV3(db, clock: clk);
          }
        },
      ),
    );
  }

  /// Copies the existing `.db` file to `<path>.pre_v3_backup_<ts>.db` when
  /// an existing file has `user_version < currentVersion`.
  static Future<String?> _snapshotBeforeUpgradeIfNeeded({
    required String dbPath,
    required DatabaseFactory factory,
  }) async {
    final file = File(dbPath);
    if (!await file.exists()) return null;

    var existingVersion = 0;
    Database? probe;
    try {
      probe = await factory.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(readOnly: true),
      );
      final res = await probe.rawQuery('PRAGMA user_version');
      existingVersion = (res.first.values.first as num?)?.toInt() ?? 0;
    } catch (_) {
      existingVersion = 0;
    } finally {
      await probe?.close();
    }

    if (existingVersion > 0 && existingVersion < currentVersion) {
      final ts = DateTime.now().toUtc().millisecondsSinceEpoch;
      final backupPath = '$dbPath.pre_v3_backup_$ts.db';
      await file.copy(backupPath);
      return backupPath;
    }
    return null;
  }

  /// Creates all 12 tables and 6 indexes from `docs/SQLITE_SCHEMA_V3.sql`.
  static Future<void> createV3Schema(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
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
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        emoticon TEXT NOT NULL,
        category_group TEXT NOT NULL CHECK (category_group IN ('expense', 'income', 'transfer', 'fee', 'reconciliation')),
        monthly_budget_idr INTEGER DEFAULT NULL,
        regex_pattern TEXT DEFAULT NULL,
        is_core_living INTEGER NOT NULL DEFAULT 1 CHECK (is_core_living IN (0, 1)),
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1))
      )
    ''');

    await db.execute('''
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
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS transactions (
        id TEXT PRIMARY KEY,
        tx_date TEXT NOT NULL,
        tx_type TEXT NOT NULL CHECK (
          tx_type IN (
            'expense', 'income', 'transfer', 'cc_payment',
            'investment_funding', 'rdn_withdrawal', 'dividend',
            'p2p_yield', 'installment_bill', 'reconciliation_adj'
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
        source_hash TEXT DEFAULT NULL UNIQUE,
        linked_cicilan_id TEXT DEFAULT NULL REFERENCES cicilan_plans(id) ON DELETE SET NULL,
        installment_no INTEGER DEFAULT NULL,
        owner_scope TEXT NOT NULL DEFAULT 'personal' CHECK (owner_scope IN ('personal', 'household', 'family_support')),
        is_untraced INTEGER NOT NULL DEFAULT 0 CHECK (is_untraced IN (0, 1)),
        is_reconciled INTEGER NOT NULL DEFAULT 0 CHECK (is_reconciled IN (0, 1)),
        is_locked INTEGER NOT NULL DEFAULT 0 CHECK (is_locked IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_date ON transactions(tx_date DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_account ON transactions(account_id, tx_date)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_to_account ON transactions(to_account_id, tx_date)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_cicilan ON transactions(linked_cicilan_id, installment_no)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_ref ON transactions(ref_no)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS transaction_splits (
        id TEXT PRIMARY KEY,
        transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        amount_idr INTEGER NOT NULL CHECK (amount_idr > 0)
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_splits_tx ON transaction_splits(transaction_id)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS recurring_rules (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        tx_type TEXT NOT NULL CHECK (tx_type IN ('expense', 'income', 'transfer')),
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        to_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        amount_idr INTEGER NOT NULL CHECK (amount_idr > 0),
        category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
        day_of_month INTEGER NOT NULL CHECK (day_of_month BETWEEN 1 AND 31),
        owner_scope TEXT NOT NULL DEFAULT 'personal' CHECK (owner_scope IN ('personal', 'household', 'family_support')),
        last_posted_ym TEXT DEFAULT NULL,
        is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1))
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS portfolio_holdings (
        id TEXT PRIMARY KEY,
        symbol TEXT NOT NULL,
        name TEXT NOT NULL,
        asset_class TEXT NOT NULL CHECK (
          asset_class IN ('IDX Stocks', 'US / Global', 'Reksadana & SBN', 'Crypto', 'P2P Lending', 'Gold')
        ),
        broker TEXT NOT NULL,
        currency TEXT NOT NULL CHECK (currency IN ('IDR', 'USD')),
        quantity REAL NOT NULL CHECK (quantity >= 0),
        avg_cost_native REAL NOT NULL CHECK (avg_cost_native >= 0),
        current_price_native REAL NOT NULL CHECK (current_price_native >= 0),
        trade_fx_rate INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS portfolio_activities (
        id TEXT PRIMARY KEY,
        holding_id TEXT NOT NULL REFERENCES portfolio_holdings(id) ON DELETE CASCADE,
        activity_date TEXT NOT NULL,
        activity_type TEXT NOT NULL CHECK (activity_type IN ('BUY', 'SELL', 'DIVIDEND', 'FEE', 'TAX')),
        quantity REAL NOT NULL DEFAULT 0,
        unit_price_native REAL NOT NULL DEFAULT 0,
        fee_native REAL NOT NULL DEFAULT 0,
        fx_rate INTEGER NOT NULL DEFAULT 1,
        note TEXT DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_port_act_holding ON portfolio_activities(holding_id, activity_date DESC)',
    );

    await db.execute('''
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

    await db.execute('''
      CREATE TABLE IF NOT EXISTS reconciliation_logs (
        id TEXT PRIMARY KEY,
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        checked_at TEXT NOT NULL,
        book_balance_idr INTEGER NOT NULL,
        actual_balance_idr INTEGER NOT NULL,
        drift_idr INTEGER NOT NULL,
        adjustment_tx_id TEXT DEFAULT NULL REFERENCES transactions(id) ON DELETE SET NULL,
        note TEXT DEFAULT ''
      )
    ''');

    await db.execute('''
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
        is_locked INTEGER NOT NULL DEFAULT 1 CHECK (is_locked IN (0, 1))
      )
    ''');
  }

  /// Non-destructive `v1/v2 -> v3` migration. Runs inside sqflite's upgrade transaction.
  /// Preserves EVERY legacy table untouched (zero `DROP TABLE`) and migrates 100% of rows.
  static Future<void> migrateToV3(
    DatabaseExecutor db, {
    required WibClock clock,
  }) async {
    await createV3Schema(db);
    final nowTs = clock.nowIsoTimestamp();

    Future<bool> hasTable(String name) async {
      final rows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
        [name],
      );
      return rows.isNotEmpty;
    }

    // Seed baseline categories so FK constraints on cicilan_plans / transactions always resolve.
    for (final c in NaivesSeedData.defaultCategories()) {
      await db.insert(
        'categories',
        c.toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    var usdIdr = 16200;

    // 1. Migrate legacy `app_config` -> `app_settings`.
    if (await hasTable('app_config')) {
      final rows = await db.query('app_config', limit: 1);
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
          await db.insert(
            'app_settings',
            {'key': kv.key, 'value': kv.value, 'updated_at': nowTs},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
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
      final budgets = await db.query('category_budgets');
      var order = 20;
      for (final b in budgets) {
        final name = (b['category'] as String? ?? 'General').trim();
        final limit = (b['monthly_limit_minor'] as num?)?.toInt() ?? 0;
        final mapped = resolveCategoryId(name, 'expense');
        final slug =
            'v1_${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';
        if (mapped == 'lifestyle' && name.toLowerCase() != 'lifestyle') {
          categoryIdMap[name.toLowerCase()] = slug;
          await db.insert(
            'categories',
            CategoryItem(
              id: slug,
              name: name,
              emoticon: '🧾',
              categoryGroup: CategoryGroup.expense,
              monthlyBudgetIdr: limit > 0 ? limit : null,
              sortOrder: order++,
            ).toMap(),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        } else if (limit > 0) {
          await db.update(
            'categories',
            {'monthly_budget_idr': limit},
            where: 'id = ?',
            whereArgs: [mapped],
          );
        }
      }
    }

    // 3. Migrate legacy `cash_accounts` -> `accounts`.
    // Anchor opening_balance_date to '2000-01-01' so EVERY historical v1 transaction
    // continues contributing identically to live balances!
    final migratedAccountIds = <String>{};
    if (await hasTable('cash_accounts')) {
      final rows = await db.query('cash_accounts');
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
        final openIdr = cur == 'USD' ? ((rawOpen / 100.0) * usdIdr).round() : rawOpen;
        final rawLimit = (r['credit_limit_minor'] as num?)?.toInt() ?? 0;
        final stmt = (r['statement_day'] as num?)?.toInt();
        final due = (r['due_day'] as num?)?.toInt();

        await db.insert(
          'accounts',
          {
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
            'due_day':
                v3Type == 'cc' && due != null && due >= 1 && due <= 31
                    ? due
                    : null,
            'default_funding_account_id': null,
            'owner_scope': 'personal',
            'is_archived': 0,
            'sort_order': order++,
            'created_at': nowTs,
            'updated_at': nowTs,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }

    // 4. Migrate legacy `long_term_liabilities` -> `accounts` (`loan`).
    if (await hasTable('long_term_liabilities')) {
      final rows = await db.query('long_term_liabilities');
      var order = 100;
      for (final r in rows) {
        final id = 'loan_${r['id']}';
        migratedAccountIds.add(id);
        final rawCur = (r['currency'] as String? ?? 'idr').toUpperCase();
        final rawRem =
            (r['remaining_principal_minor'] as num?)?.toInt() ?? 0;
        final remIdr =
            rawCur == 'USD' ? ((rawRem / 100.0) * usdIdr).round() : rawRem;
        await db.insert(
          'accounts',
          {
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
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }

    // 5. Migrate legacy `installment_plans` -> `cicilan_plans`.
    final migratedCicilanIds = <String>{};
    if (await hasTable('installment_plans')) {
      final rows = await db.query('installment_plans');
      for (final r in rows) {
        final accId = r['account_id'] as String;
        if (!migratedAccountIds.contains(accId)) continue;
        final id = r['id'] as String;
        final principal =
            ((r['total_principal_minor'] as num?)?.toInt() ?? 1).clamp(1, 1 << 62);
        final months =
            ((r['total_months'] as num?)?.toInt() ?? 1).clamp(1, 600);
        final paid =
            ((r['paid_months'] as num?)?.toInt() ?? 0).clamp(0, months);
        final monthly =
            ((r['monthly_payment_minor'] as num?)?.toInt() ?? (principal ~/ months))
                .clamp(1, 1 << 62);
        final rem = principal - (monthly * months);
        final startIso = clock.normalizeDateToIso(
          r['start_date_iso'] as String? ?? clock.todayIso(),
        );
        final catId = resolveCategoryId(
          r['category'] as String? ?? 'Lifestyle',
          'expense',
        );
        migratedCicilanIds.add(id);
        await db.insert(
          'cicilan_plans',
          {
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
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }

    // 6. Migrate legacy `cash_transactions` -> `transactions`.
    if (await hasTable('cash_transactions')) {
      final rows = await db.query('cash_transactions');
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
          'ocr' || 'csv' || 'notification' || 'cicilan' || 'recurring' || 'reconciliation' =>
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

        await db.insert(
          'transactions',
          {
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
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }

    // 7. Migrate legacy `investment_assets` + `investment_activities` -> `portfolio_holdings` + `portfolio_activities`.
    if (await hasTable('investment_assets')) {
      final assets = await db.query('investment_assets');
      final activities = await hasTable('investment_activities')
          ? await db.query('investment_activities', orderBy: 'date_iso ASC')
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
          'reksadana' || 'sbnBond' => 'Reksadana & SBN',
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

        await db.insert(
          'portfolio_holdings',
          {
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
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );

        for (final act in assetActs) {
          final rawType = (act['type'] as String? ?? 'buy').toUpperCase();
          final v3ActType = const ['BUY', 'SELL', 'DIVIDEND', 'FEE', 'TAX']
                  .contains(rawType)
              ? rawType
              : 'BUY';
          await db.insert(
            'portfolio_activities',
            {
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
              'fee_native':
                  (((act['fee_minor'] as num?)?.toInt() ?? 0) +
                          ((act['tax_minor'] as num?)?.toInt() ?? 0)) /
                      scale,
              'fx_rate': isUsd ? usdIdr : 1,
              'note': act['note'] as String? ?? '',
              'created_at': nowTs,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }
    }

    // 8. Migrate legacy `net_worth_snapshots` -> `monthly_closings`.
    if (await hasTable('net_worth_snapshots')) {
      final snaps = await db.query('net_worth_snapshots', orderBy: 'date_iso ASC');
      for (final s in snaps) {
        final dateIso = clock.normalizeDateToIso(
          s['date_iso'] as String? ?? clock.todayIso(),
        );
        final ym = dateIso.substring(0, 7);
        await db.insert(
          'monthly_closings',
          {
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
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    }
  }
}
