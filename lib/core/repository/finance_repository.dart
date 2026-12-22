import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/finance_models.dart';

/// Swappable persistence boundary.
/// Release 1 uses [SqliteFinanceRepository]; future cloud sync can plug in
/// a Firestore-backed implementation with zero UI rewrites.
abstract class FinanceRepository {
  Future<void> init();
  Future<FinanceSnapshot?> loadSnapshot();
  Future<void> replaceAll(FinanceSnapshot snapshot);
  Future<void> saveConfig(AppConfig config);
  Future<void> upsertAccount(CashAccount account);
  Future<void> insertTransaction(CashTransaction tx);
  Future<void> deleteTransaction(String id);
  Future<void> upsertInstallment(InstallmentPlan plan);
  Future<void> upsertBudget(CategoryBudget budget);
  Future<void> upsertAsset(InvestmentAsset asset);
  Future<void> insertActivity(InvestmentActivity activity);
  Future<void> upsertLiability(LongTermLiability liability);
  Future<void> insertNetWorthSnapshot(NetWorthSnapshot snapshot);
  Future<void> upsertCsvPreset(CsvPreset preset);
  Future<void> close();
}

class SqliteFinanceRepository implements FinanceRepository {
  SqliteFinanceRepository({
    this.dbPathOverride,
    this.databaseFactoryOverride,
  });

  final String? dbPathOverride;
  final DatabaseFactory? databaseFactoryOverride;
  Database? _db;

  Database get _database {
    final db = _db;
    if (db == null) {
      throw StateError('SqliteFinanceRepository.init() must be called first');
    }
    return db;
  }

  @override
  Future<void> init() async {
    if (_db != null) return;
    final factory = databaseFactoryOverride ?? databaseFactory;
    final path = dbPathOverride ??
        p.join(await factory.getDatabasesPath(), 'fin_os_v1.db');

    _db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE app_config (
              id INTEGER PRIMARY KEY CHECK (id = 1),
              usd_idr_rate INTEGER NOT NULL,
              biometric_lock INTEGER NOT NULL,
              dark_mode INTEGER NOT NULL,
              ocr_provider TEXT NOT NULL,
              ocr_model TEXT NOT NULL,
              ocr_base_url TEXT NOT NULL,
              fire_annual_expense_idr INTEGER NOT NULL,
              fire_swr_bps INTEGER NOT NULL,
              fire_return_bps INTEGER NOT NULL
            )
          ''');

          await db.execute('''
            CREATE TABLE cash_accounts (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              institution TEXT NOT NULL,
              type TEXT NOT NULL,
              currency TEXT NOT NULL,
              opening_balance_minor INTEGER NOT NULL,
              credit_limit_minor INTEGER NOT NULL,
              statement_day INTEGER NOT NULL,
              due_day INTEGER NOT NULL
            )
          ''');

          await db.execute('''
            CREATE TABLE installment_plans (
              id TEXT PRIMARY KEY,
              account_id TEXT NOT NULL,
              title TEXT NOT NULL,
              total_principal_minor INTEGER NOT NULL,
              monthly_payment_minor INTEGER NOT NULL,
              total_months INTEGER NOT NULL,
              paid_months INTEGER NOT NULL,
              start_date_iso TEXT NOT NULL,
              category TEXT NOT NULL,
              note TEXT NOT NULL,
              FOREIGN KEY (account_id) REFERENCES cash_accounts(id) ON DELETE CASCADE
            )
          ''');

          await db.execute('''
            CREATE TABLE cash_transactions (
              id TEXT PRIMARY KEY,
              account_id TEXT NOT NULL,
              to_account_id TEXT,
              type TEXT NOT NULL,
              amount_minor INTEGER NOT NULL,
              currency TEXT NOT NULL,
              category TEXT NOT NULL,
              merchant TEXT NOT NULL,
              date_iso TEXT NOT NULL,
              note TEXT NOT NULL,
              installment_plan_id TEXT,
              source TEXT NOT NULL,
              FOREIGN KEY (account_id) REFERENCES cash_accounts(id) ON DELETE CASCADE
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_tx_date ON cash_transactions(date_iso DESC)',
          );
          await db.execute(
            'CREATE INDEX idx_tx_account ON cash_transactions(account_id)',
          );

          await db.execute('''
            CREATE TABLE category_budgets (
              category TEXT PRIMARY KEY,
              monthly_limit_minor INTEGER NOT NULL
            )
          ''');

          await db.execute('''
            CREATE TABLE investment_assets (
              id TEXT PRIMARY KEY,
              symbol TEXT NOT NULL,
              name TEXT NOT NULL,
              asset_class TEXT NOT NULL,
              broker TEXT NOT NULL,
              currency TEXT NOT NULL,
              current_price_minor INTEGER NOT NULL,
              last_price_updated_iso TEXT NOT NULL
            )
          ''');

          await db.execute('''
            CREATE TABLE investment_activities (
              id TEXT PRIMARY KEY,
              asset_id TEXT NOT NULL,
              type TEXT NOT NULL,
              quantity_micro INTEGER NOT NULL,
              unit_price_minor INTEGER NOT NULL,
              fee_minor INTEGER NOT NULL,
              tax_minor INTEGER NOT NULL,
              date_iso TEXT NOT NULL,
              note TEXT NOT NULL,
              FOREIGN KEY (asset_id) REFERENCES investment_assets(id) ON DELETE CASCADE
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_act_asset ON investment_activities(asset_id, date_iso)',
          );

          await db.execute('''
            CREATE TABLE long_term_liabilities (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              type TEXT NOT NULL,
              remaining_principal_minor INTEGER NOT NULL,
              monthly_payment_minor INTEGER NOT NULL,
              interest_rate_bps INTEGER NOT NULL,
              currency TEXT NOT NULL
            )
          ''');

          await db.execute('''
            CREATE TABLE net_worth_snapshots (
              id TEXT PRIMARY KEY,
              date_iso TEXT NOT NULL,
              liquid_cash_idr INTEGER NOT NULL,
              short_term_debt_idr INTEGER NOT NULL,
              portfolio_idr INTEGER NOT NULL,
              long_term_debt_idr INTEGER NOT NULL,
              net_worth_idr INTEGER NOT NULL
            )
          ''');

          await db.execute('''
            CREATE TABLE csv_presets (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              delimiter TEXT NOT NULL,
              has_header INTEGER NOT NULL,
              date_col INTEGER NOT NULL,
              desc_col INTEGER NOT NULL,
              amount_col INTEGER,
              debit_col INTEGER,
              credit_col INTEGER,
              invert_sign INTEGER NOT NULL,
              default_account_id TEXT NOT NULL
            )
          ''');
        },
      ),
    );
  }

  @override
  Future<FinanceSnapshot?> loadSnapshot() async {
    final db = _database;
    final cfgRows = await db.query('app_config', where: 'id = 1');
    if (cfgRows.isEmpty) return null;

    final accounts = (await db.query('cash_accounts'))
        .map(CashAccount.fromMap)
        .toList();
    final transactions = (await db.query(
      'cash_transactions',
      orderBy: 'date_iso DESC',
    ))
        .map(CashTransaction.fromMap)
        .toList();
    final installments = (await db.query('installment_plans'))
        .map(InstallmentPlan.fromMap)
        .toList();
    final budgets = (await db.query('category_budgets'))
        .map(CategoryBudget.fromMap)
        .toList();
    final assets = (await db.query('investment_assets'))
        .map(InvestmentAsset.fromMap)
        .toList();
    final activities = (await db.query(
      'investment_activities',
      orderBy: 'date_iso ASC',
    ))
        .map(InvestmentActivity.fromMap)
        .toList();
    final liabilities = (await db.query('long_term_liabilities'))
        .map(LongTermLiability.fromMap)
        .toList();
    final snapshots = (await db.query(
      'net_worth_snapshots',
      orderBy: 'date_iso ASC',
    ))
        .map(NetWorthSnapshot.fromMap)
        .toList();
    final csvPresets =
        (await db.query('csv_presets')).map(CsvPreset.fromMap).toList();

    return FinanceSnapshot(
      config: AppConfig.fromMap(cfgRows.first),
      accounts: accounts,
      transactions: transactions,
      installments: installments,
      budgets: budgets,
      assets: assets,
      activities: activities,
      liabilities: liabilities,
      snapshots: snapshots,
      csvPresets: csvPresets,
    );
  }

  @override
  Future<void> replaceAll(FinanceSnapshot snapshot) async {
    await _database.transaction((txn) async {
      await txn.delete('cash_transactions');
      await txn.delete('installment_plans');
      await txn.delete('cash_accounts');
      await txn.delete('category_budgets');
      await txn.delete('investment_activities');
      await txn.delete('investment_assets');
      await txn.delete('long_term_liabilities');
      await txn.delete('net_worth_snapshots');
      await txn.delete('csv_presets');
      await txn.delete('app_config');

      await txn.insert(
        'app_config',
        {'id': 1, ...snapshot.config.toMap()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      for (final a in snapshot.accounts) {
        await txn.insert('cash_accounts', a.toMap());
      }
      for (final p in snapshot.installments) {
        await txn.insert('installment_plans', p.toMap());
      }
      for (final t in snapshot.transactions) {
        await txn.insert('cash_transactions', t.toMap());
      }
      for (final b in snapshot.budgets) {
        await txn.insert('category_budgets', b.toMap());
      }
      for (final ast in snapshot.assets) {
        await txn.insert('investment_assets', ast.toMap());
      }
      for (final act in snapshot.activities) {
        await txn.insert('investment_activities', act.toMap());
      }
      for (final l in snapshot.liabilities) {
        await txn.insert('long_term_liabilities', l.toMap());
      }
      for (final s in snapshot.snapshots) {
        await txn.insert('net_worth_snapshots', s.toMap());
      }
      for (final c in snapshot.csvPresets) {
        await txn.insert('csv_presets', c.toMap());
      }
    });
  }

  Future<void> _upsertByColumn(
    String table,
    String keyColumn,
    Object keyValue,
    Map<String, dynamic> values,
  ) async {
    final updated = await _database.update(
      table,
      values,
      where: '$keyColumn = ?',
      whereArgs: [keyValue],
    );
    if (updated == 0) {
      await _database.insert(table, values);
    }
  }

  @override
  Future<void> saveConfig(AppConfig config) async {
    await _upsertByColumn('app_config', 'id', 1, {'id': 1, ...config.toMap()});
  }

  @override
  Future<void> upsertAccount(CashAccount account) async {
    await _upsertByColumn('cash_accounts', 'id', account.id, account.toMap());
  }

  @override
  Future<void> insertTransaction(CashTransaction tx) async {
    await _upsertByColumn('cash_transactions', 'id', tx.id, tx.toMap());
  }

  @override
  Future<void> deleteTransaction(String id) async {
    await _database.delete(
      'cash_transactions',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<void> upsertInstallment(InstallmentPlan plan) async {
    await _upsertByColumn('installment_plans', 'id', plan.id, plan.toMap());
  }

  @override
  Future<void> upsertBudget(CategoryBudget budget) async {
    await _upsertByColumn(
      'category_budgets',
      'category',
      budget.category,
      budget.toMap(),
    );
  }

  @override
  Future<void> upsertAsset(InvestmentAsset asset) async {
    await _upsertByColumn('investment_assets', 'id', asset.id, asset.toMap());
  }

  @override
  Future<void> insertActivity(InvestmentActivity activity) async {
    await _upsertByColumn(
      'investment_activities',
      'id',
      activity.id,
      activity.toMap(),
    );
  }

  @override
  Future<void> upsertLiability(LongTermLiability liability) async {
    await _upsertByColumn(
      'long_term_liabilities',
      'id',
      liability.id,
      liability.toMap(),
    );
  }

  @override
  Future<void> insertNetWorthSnapshot(NetWorthSnapshot snapshot) async {
    await _upsertByColumn(
      'net_worth_snapshots',
      'id',
      snapshot.id,
      snapshot.toMap(),
    );
  }

  @override
  Future<void> upsertCsvPreset(CsvPreset preset) async {
    await _upsertByColumn('csv_presets', 'id', preset.id, preset.toMap());
  }

  @override
  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

class InMemoryFinanceRepository implements FinanceRepository {
  FinanceSnapshot? _snap;

  @override
  Future<void> init() async {}

  @override
  Future<FinanceSnapshot?> loadSnapshot() async => _snap;

  @override
  Future<void> replaceAll(FinanceSnapshot snapshot) async {
    _snap = snapshot;
  }

  @override
  Future<void> saveConfig(AppConfig config) async {
    if (_snap == null) return;
    _snap = FinanceSnapshot(
      config: config,
      accounts: _snap!.accounts,
      transactions: _snap!.transactions,
      installments: _snap!.installments,
      budgets: _snap!.budgets,
      assets: _snap!.assets,
      activities: _snap!.activities,
      liabilities: _snap!.liabilities,
      snapshots: _snap!.snapshots,
      csvPresets: _snap!.csvPresets,
    );
  }

  @override
  Future<void> upsertAccount(CashAccount account) async {}

  @override
  Future<void> insertTransaction(CashTransaction tx) async {}

  @override
  Future<void> deleteTransaction(String id) async {}

  @override
  Future<void> upsertInstallment(InstallmentPlan plan) async {}

  @override
  Future<void> upsertBudget(CategoryBudget budget) async {}

  @override
  Future<void> upsertAsset(InvestmentAsset asset) async {}

  @override
  Future<void> insertActivity(InvestmentActivity activity) async {}

  @override
  Future<void> upsertLiability(LongTermLiability liability) async {}

  @override
  Future<void> insertNetWorthSnapshot(NetWorthSnapshot snapshot) async {}

  @override
  Future<void> upsertCsvPreset(CsvPreset preset) async {}

  @override
  Future<void> close() async {}
}
