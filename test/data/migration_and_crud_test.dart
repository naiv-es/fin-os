import 'dart:io';

import 'package:fin_os/core/models/finance_models.dart' as v1;
import 'package:fin_os/core/money/money_math.dart' as v1math;
import 'package:fin_os/core/repository/finance_repository.dart' as v1repo;
import 'package:fin_os/data/naives_backup_crypto.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/csv_dedupe_engine.dart';
import 'package:fin_os/domain/ledger_engine.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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

      // 1. Create authentic v1 FinOS database using legacy v1 repository.
      final legacyRepo = v1repo.SqliteFinanceRepository(
        dbPathOverride: dbPath,
        databaseFactoryOverride: databaseFactoryFfi,
      );
      await legacyRepo.init();
      final v1Snap = v1.FinanceSnapshot(
        config: v1.AppConfig.defaults().copyWith(
          usdIdrRate: 16350,
          ocrModel: 'gemini-1.5-flash', // Should auto-upgrade to gemini-2.5-flash
        ),
        accounts: const [
          v1.CashAccount(
            id: 'bca',
            name: 'BCA Main',
            institution: 'BCA',
            type: v1.CashAccountType.bank,
            currency: v1math.CurrencyCode.idr,
            openingBalanceMinor: 10000000,
          ),
          v1.CashAccount(
            id: 'cc_bri',
            name: 'KK BRI',
            institution: 'BRI',
            type: v1.CashAccountType.creditCard,
            currency: v1math.CurrencyCode.idr,
            openingBalanceMinor: 500000,
            creditLimitMinor: 15000000,
            statementDay: 18,
            dueDay: 5,
          ),
        ],
        transactions: [
          v1.CashTransaction(
            id: 'v1_t1',
            accountId: 'bca',
            type: v1.CashTxType.income,
            amountMinor: 5000000,
            currency: v1math.CurrencyCode.idr,
            category: 'Salary',
            merchant: 'Payroll',
            date: DateTime(2026, 11, 1),
          ),
          v1.CashTransaction(
            id: 'v1_t2',
            accountId: 'bca',
            type: v1.CashTxType.expense,
            amountMinor: 1200000,
            currency: v1math.CurrencyCode.idr,
            category: 'Food & Dining',
            merchant: 'Warung Makan',
            date: DateTime(2026, 11, 5),
          ),
          v1.CashTransaction(
            id: 'v1_t3',
            accountId: 'cc_bri',
            type: v1.CashTxType.expense,
            amountMinor: 250000,
            currency: v1math.CurrencyCode.idr,
            category: 'Coffee',
            merchant: 'Fore Coffee',
            date: DateTime(2026, 12, 10),
          ),
        ],
        installments: [
          v1.InstallmentPlan(
            id: 'v1_ci1',
            accountId: 'cc_bri',
            title: 'Laptop 0%',
            totalPrincipalMinor: 6000000,
            monthlyPaymentMinor: 500000,
            totalMonths: 12,
            paidMonths: 2,
            startDate: DateTime(2026, 10, 1),
            category: 'Shopping',
          ),
        ],
        budgets: const [
          v1.CategoryBudget(category: 'Food & Dining', monthlyLimitMinor: 2000000),
        ],
        assets: [
          v1.InvestmentAsset(
            id: 'v1_bbca',
            symbol: 'BBCA.JK',
            name: 'Bank Central Asia',
            assetClass: v1.AssetClass.idxStock,
            broker: 'Stockbit',
            currency: v1math.CurrencyCode.idr,
            currentPriceMinor: 10200,
            lastPriceUpdatedAt: DateTime(2026, 12, 1),
          ),
        ],
        activities: [
          v1.InvestmentActivity(
            id: 'v1_act1',
            assetId: 'v1_bbca',
            type: v1.ActivityType.buy,
            quantityMicro: 1000000000, // 1000 shares
            unitPriceMinor: 9500,
            feeMinor: 15000,
            taxMinor: 0,
            date: DateTime(2026, 11, 15),
          ),
        ],
        liabilities: const [
          v1.LongTermLiability(
            id: 'v1_kpr',
            name: 'KPR Rumah',
            type: v1.LiabilityType.kpr,
            remainingPrincipalMinor: 120000000,
            monthlyPaymentMinor: 3500000,
            interestRateBps: 750,
            currency: v1math.CurrencyCode.idr,
          ),
        ],
        snapshots: [
          v1.NetWorthSnapshot(
            id: 'v1_sn1',
            date: DateTime(2026, 11, 30),
            liquidCashIdr: 13800000,
            shortTermDebtIdr: 5500000,
            portfolioIdr: 10200000,
            longTermDebtIdr: 120000000,
            netWorthIdr: -101500000,
          ),
        ],
        csvPresets: const [],
      );
      await legacyRepo.replaceAll(v1Snap);
      await legacyRepo.close();

      // 2. Open with v3 NaivesRepository -> must snapshot file AND migrate to v3!
      final v3Repo = NaivesRepository(
        dbPathOverride: dbPath,
        databaseFactoryOverride: databaseFactoryFfi,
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
      final legacyTableCheck = await v3Repo.db.rawQuery(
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
      repo = NaivesRepository(
        dbPathOverride: inMemoryDatabasePath,
        databaseFactoryOverride: databaseFactoryFfi,
        clock: fixedClock,
      );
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
