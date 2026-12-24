import 'dart:io';

import 'package:fin_os/data/naives_backup_crypto.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/csv_dedupe_engine.dart';
import 'package:fin_os/domain/ledger_engine.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> _createLegacyV1Fixture(String dbPath) async {
  final db = await databaseFactoryFfi.openDatabase(
    dbPath,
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

  await db.insert('app_config', {
    'id': 1,
    'usd_idr_rate': 16350,
    'biometric_lock': 0,
    'dark_mode': 1,
    'ocr_provider': 'gemini',
    'ocr_model': 'gemini-1.5-flash', // Should auto-upgrade to gemini-2.5-flash
    'ocr_base_url': 'https://generativelanguage.googleapis.com',
    'fire_annual_expense_idr': 120000000,
    'fire_swr_bps': 400,
    'fire_return_bps': 800,
  });
  await db.insert('cash_accounts', {
    'id': 'bca',
    'name': 'BCA Main',
    'institution': 'BCA',
    'type': 'bank',
    'currency': 'idr',
    'opening_balance_minor': 10000000,
    'credit_limit_minor': 0,
    'statement_day': 1,
    'due_day': 1,
  });
  await db.insert('cash_accounts', {
    'id': 'cc_bri',
    'name': 'KK BRI',
    'institution': 'BRI',
    'type': 'creditCard',
    'currency': 'idr',
    'opening_balance_minor': 500000,
    'credit_limit_minor': 15000000,
    'statement_day': 18,
    'due_day': 5,
  });
  await db.insert('cash_transactions', {
    'id': 'v1_t1',
    'account_id': 'bca',
    'to_account_id': null,
    'type': 'income',
    'amount_minor': 5000000,
    'currency': 'idr',
    'category': 'Salary',
    'merchant': 'Payroll',
    'date_iso': DateTime(2026, 11, 1).toIso8601String(),
    'note': '',
    'installment_plan_id': null,
    'source': 'manual',
  });
  await db.insert('cash_transactions', {
    'id': 'v1_t2',
    'account_id': 'bca',
    'to_account_id': null,
    'type': 'expense',
    'amount_minor': 1200000,
    'currency': 'idr',
    'category': 'Food & Dining',
    'merchant': 'Warung Makan',
    'date_iso': DateTime(2026, 11, 5).toIso8601String(),
    'note': '',
    'installment_plan_id': null,
    'source': 'manual',
  });
  await db.insert('cash_transactions', {
    'id': 'v1_t3',
    'account_id': 'cc_bri',
    'to_account_id': null,
    'type': 'expense',
    'amount_minor': 250000,
    'currency': 'idr',
    'category': 'Coffee',
    'merchant': 'Fore Coffee',
    'date_iso': DateTime(2026, 12, 10).toIso8601String(),
    'note': '',
    'installment_plan_id': null,
    'source': 'manual',
  });
  await db.insert('installment_plans', {
    'id': 'v1_ci1',
    'account_id': 'cc_bri',
    'title': 'Laptop 0%',
    'total_principal_minor': 6000000,
    'monthly_payment_minor': 500000,
    'total_months': 12,
    'paid_months': 2,
    'start_date_iso': DateTime(2026, 10, 1).toIso8601String(),
    'category': 'Shopping',
    'note': '',
  });
  await db.insert('category_budgets', {
    'category': 'Food & Dining',
    'monthly_limit_minor': 2000000,
  });
  await db.insert('investment_assets', {
    'id': 'v1_bbca',
    'symbol': 'BBCA.JK',
    'name': 'Bank Central Asia',
    'asset_class': 'idxStock',
    'broker': 'Stockbit',
    'currency': 'idr',
    'current_price_minor': 10200,
    'last_price_updated_iso': DateTime(2026, 12, 1).toIso8601String(),
  });
  await db.insert('investment_activities', {
    'id': 'v1_act1',
    'asset_id': 'v1_bbca',
    'type': 'buy',
    'quantity_micro': 1000000000, // 1000 shares
    'unit_price_minor': 9500,
    'fee_minor': 15000,
    'tax_minor': 0,
    'date_iso': DateTime(2026, 11, 15).toIso8601String(),
    'note': '',
  });
  await db.insert('long_term_liabilities', {
    'id': 'v1_kpr',
    'name': 'KPR Rumah',
    'type': 'kpr',
    'remaining_principal_minor': 120000000,
    'monthly_payment_minor': 3500000,
    'interest_rate_bps': 750,
    'currency': 'idr',
  });
  await db.insert('net_worth_snapshots', {
    'id': 'v1_sn1',
    'date_iso': DateTime(2026, 11, 30).toIso8601String(),
    'liquid_cash_idr': 13800000,
    'short_term_debt_idr': 5500000,
    'portfolio_idr': 10200000,
    'long_term_debt_idr': 120000000,
    'net_worth_idr': -101500000,
  });

  await db.close();
}

void main() {
  sqfliteFfiInit();
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 22, 5, 0, 0),
  );

  group('Gate 2 — SQLite v1 -> v3 Migration Survival & Pre-Migration Snapshot', () {
    test('Upgrades a real v1 FinOS database to v3 with 0 rows lost and identical balances', () async {
      final tmpDir = await Directory.systemTemp.createTemp('naives_v1_mig_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final dbPath = p.join(tmpDir.path, 'fin_os_v1.db');

      // 1. Create authentic v1 FinOS database using raw SQLite DDL and rows.
      await _createLegacyV1Fixture(dbPath);

      // 2. Open with v4 Drift NaivesRepository -> must snapshot file AND migrate v1->v3->v4!
      final v3Repo = NaivesRepository(
        dbPathOverride: dbPath,
        clock: fixedClock,
      );
      await v3Repo.init();

      // Verify pre-migration DB backup file was created!
      final backupFiles = tmpDir
          .listSync()
          .whereType<File>()
          .where((f) => p.basename(f.path).contains('.pre_v3_backup_'))
          .toList();
      expect(backupFiles.length, 1);

      // Verify legacy v1 tables were NEVER dropped!
      final legacyTableCheck = await v3Repo.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'cash_transactions'",
      );
      expect(legacyTableCheck, isNotEmpty);

      // Verify 0 rows lost and exact balances preserved!
      final migrated = await v3Repo.loadSnapshot();
      expect(migrated, isNotNull);
      expect(migrated!.settings.usdIdr, 16350);
      expect(migrated.settings.ocrModel, 'gemini-2.5-flash');
      expect(migrated.accounts.length, 3); // bca, cc_bri, loan_v1_kpr
      expect(migrated.transactions.length, 3);
      expect(migrated.cicilanPlans.length, 1);
      expect(migrated.holdings.length, 1);
      expect(migrated.activities.length, 1);
      expect(migrated.monthlyClosings.length, 1);

      final c = NaivesLedgerEngine.compute(
        snapshot: migrated,
        periodYm: '2026-12',
      );
      // BCA: 10,000,000 + 5,000,000 - 1,200,000 == 13,800,000
      expect(c.positions['bca']!.balanceIdr, 13800000);
      // KK BRI stmt: 500,000 + 250,000 == 750,000; cicilan rem: 6,000,000 - 1,000,000 == 5,000,000
      expect(c.positions['cc_bri']!.statementDebtIdr, 750000);
      expect(c.positions['cc_bri']!.cicilanRemainingIdr, 5000000);
      expect(c.positions['cc_bri']!.balanceIdr, 5750000);
      // BBCA: 1000 * 10,200 == 10,200,000
      expect(c.holdingsMarketValueIdr, 10200000);

      await v3Repo.close();
    });
  });

  group('SQLite v3 Transactional CRUD, Atomic Cicilan, Dedupe & Crypto Backup', () {
    late NaivesRepository repo;

    setUp(() async {
      repo = NaivesRepository.inMemory(clock: fixedClock);
      await repo.init();
      await repo.loadOrSeed(includeDemoData: true);
    });

    tearDown(() async {
      await repo.close();
    });

    test('Atomic cicilan post & undo leaves zero orphaned transactions', () async {
      final before = (await repo.loadSnapshot())!;
      final beforePlan = before.cicilanPlans.firstWhere((c) => c.id == 'c1');
      final beforeTxCount = before.transactions.length;

      final postedTx = await repo.postCicilanInstallment(cicilanId: 'c1');
      expect(postedTx, isNotNull);
      expect(postedTx!.linkedCicilanId, 'c1');
      expect(postedTx.installmentNo, beforePlan.paidMonths + 1);

      final afterPost = (await repo.loadSnapshot())!;
      expect(afterPost.transactions.length, beforeTxCount + 1);
      expect(
        afterPost.cicilanPlans.firstWhere((c) => c.id == 'c1').paidMonths,
        beforePlan.paidMonths + 1,
      );

      final undoneTx = await repo.undoCicilanInstallment('c1');
      expect(undoneTx, isNotNull);
      expect(undoneTx!.id, postedTx.id);

      final afterUndo = (await repo.loadSnapshot())!;
      expect(afterUndo.transactions.length, beforeTxCount);
      expect(
        afterUndo.cicilanPlans.firstWhere((c) => c.id == 'c1').paidMonths,
        beforePlan.paidMonths,
      );
    });

    test('Account hard-delete is blocked when linked transactions exist, allowed when unlinked', () async {
      final blocked = await repo.deleteAccountIfUnlinked('krom');
      expect(blocked, isFalse);

      final nowTs = fixedClock.nowIsoTimestamp();
      final spare = Account(
        id: 'spare_seabank',
        name: 'SeaBank',
        institution: 'SeaBank',
        accountType: AccountType.bank,
        openingBalanceDate: '2026-12-01',
        createdAt: nowTs,
        updatedAt: nowTs,
      );
      await repo.upsertAccount(spare);
      final deleted = await repo.deleteAccountIfUnlinked('spare_seabank');
      expect(deleted, isTrue);
    });

    test('DB-level UNIQUE(source_hash) prevents duplicate CSV inserts', () async {
      final snap = (await repo.loadSnapshot())!;
      const csv = '''Date,Description,Amount,Ref
22/12/2026,"PLANET BAN, Ceger","-Rp 35.000,00",UNIQ112233
22/12/2026,"KOPI KENANGAN","-Rp 28.000,00",UNIQ445566''';

      final batch = CsvDedupeEngine.parseAndDedupeBankCsv(
        rawCsv: csv,
        accountId: 'cc_bri',
        categories: snap.categories,
        existingTransactions: const [],
        clock: fixedClock,
      );
      expect(batch.toInsert.length, 2);

      final inserted1 = await repo.insertTransactionsDeduped(batch.toInsert);
      expect(inserted1, 2);

      // Even if caller bypasses in-memory dedupe, SQLite UNIQUE(source_hash) inserts 0!
      final inserted2 = await repo.insertTransactionsDeduped(batch.toInsert);
      expect(inserted2, 0);
    });

    test('Pending captures twin-alert merger collapses BRImo + KK BRI into 1 row and approves atomically', () async {
      final snap = (await repo.loadSnapshot())!;
      final a1 = CsvDedupeEngine.parseNotificationAlert(
        sourcePackage: 'com.bri.creditcard',
        rawTitle: 'Notification BRI',
        rawBody: 'Kartu Kredit BRI Rp 42.000 tgl 22/12/2026 Ref #887766',
        categories: snap.categories,
        clock: fixedClock,
      )!;
      final a2 = CsvDedupeEngine.parseNotificationAlert(
        sourcePackage: 'id.co.bri.brimo',
        rawTitle: 'QRIS BRImo Berhasil',
        rawBody: 'QRIS Rp 42.000 di Kopi Tuku Bintaro 22/12/2026 Ref 276999887766',
        categories: snap.categories,
        clock: fixedClock,
      )!;

      final p1 = await repo.ingestNotificationAlert(a1);
      final p2 = await repo.ingestNotificationAlert(a2);
      expect(p1.id, p2.id);
      expect(p2.parsedMerchant, 'Kopi Tuku Bintaro');
      expect(p2.suggestedAccountId, 'cc_bri');

      final approvedTx = await repo.approvePendingCapture(p2.id);
      expect(approvedTx, isNotNull);
      expect(approvedTx!.amountIdr, 42000);
      expect(approvedTx.merchant, 'Kopi Tuku Bintaro');
    });

    test('AES-256-GCM .naives.enc backup encrypts and decrypts cleanly with zero data loss', () async {
      final original = (await repo.loadSnapshot())!;
      final enc = await NaivesBackupCrypto.encryptSnapshot(
        original,
        'SuperSecretPass123!',
      );
      expect(enc, contains('naives-enc-v3'));

      final restored = await NaivesBackupCrypto.decryptSnapshot(
        enc,
        'SuperSecretPass123!',
      );
      expect(restored.accounts.length, original.accounts.length);
      expect(restored.transactions.length, original.transactions.length);
      expect(restored.holdings.length, original.holdings.length);
      expect(restored.cicilanPlans.length, original.cicilanPlans.length);
    });
  });
}
