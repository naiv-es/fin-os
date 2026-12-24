import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/data/sync/sync_engine.dart';
import 'package:fin_os/data/sync/sync_remote_gateway.dart';
import 'package:fin_os/domain/csv_dedupe_engine.dart';
import 'package:fin_os/domain/ledger_engine.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/seed_data.dart';
import 'package:fin_os/domain/sync_rules.dart';
import 'package:fin_os/domain/uuid_v7.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite3_raw;

void main() {
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 24, 5, 0, 0),
  );

  group('v5.1A — Lossless v4.5 -> v5.1 SQLite Migration', () {
    test(
      'creates pre_v5_backup, preserves all rows & balances, backfills pool once, and honors opt-out across reopen',
      () async {
        final tmpDir = Directory.systemTemp.createTempSync('naives_v45_to_v51_');
        addTearDown(() {
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });
        final dbPath = p.join(tmpDir.path, 'fin_os_v1.db');

        // Build a real pre-v5.1 (v4.5) SQLite DB without fixed_assets/loan_payables/
        // savings_goals, without is_in_cash_pool, and with pre-v5.1 CHECK constraints.
        final raw = sqlite3_raw.sqlite3.open(dbPath);
        raw.execute('PRAGMA user_version = 4;');
        raw.execute('''
          CREATE TABLE app_settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL,
            updated_at TEXT NOT NULL
          );
          CREATE TABLE accounts (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            institution TEXT NOT NULL,
            account_type TEXT NOT NULL CHECK (account_type IN ('bank', 'ewallet', 'cash', 'cc', 'clearing', 'rdn', 'fixed_asset', 'loan')),
            currency TEXT NOT NULL DEFAULT 'IDR',
            opening_balance_idr INTEGER NOT NULL DEFAULT 0,
            opening_balance_date TEXT NOT NULL DEFAULT '2026-12-01',
            credit_limit_idr INTEGER DEFAULT NULL,
            statement_day INTEGER DEFAULT NULL,
            due_day INTEGER DEFAULT NULL,
            default_funding_account_id TEXT DEFAULT NULL,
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
          );
          CREATE TABLE categories (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            emoticon TEXT NOT NULL,
            category_group TEXT NOT NULL,
            monthly_budget_idr INTEGER DEFAULT NULL,
            regex_pattern TEXT DEFAULT NULL,
            is_core_living INTEGER NOT NULL DEFAULT 1,
            sort_order INTEGER NOT NULL DEFAULT 0,
            is_archived INTEGER NOT NULL DEFAULT 0,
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
          );
          CREATE TABLE cicilan_plans (
            id TEXT PRIMARY KEY,
            cc_account_id TEXT NOT NULL,
            title TEXT NOT NULL,
            category_id TEXT NOT NULL,
            principal_idr INTEGER NOT NULL,
            total_months INTEGER NOT NULL,
            paid_months INTEGER NOT NULL DEFAULT 0,
            monthly_idr INTEGER NOT NULL,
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
          );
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
            account_id TEXT NOT NULL,
            to_account_id TEXT DEFAULT NULL,
            amount_idr INTEGER NOT NULL CHECK (amount_idr > 0),
            fee_idr INTEGER NOT NULL DEFAULT 0,
            category_id TEXT NOT NULL,
            merchant TEXT NOT NULL,
            note TEXT DEFAULT '',
            ref_no TEXT DEFAULT NULL,
            source TEXT NOT NULL DEFAULT 'manual',
            source_hash TEXT DEFAULT NULL,
            linked_cicilan_id TEXT DEFAULT NULL,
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
          );
          CREATE TABLE transaction_splits (
            id TEXT PRIMARY KEY,
            transaction_id TEXT NOT NULL,
            account_id TEXT NOT NULL,
            amount_idr INTEGER NOT NULL,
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
          );
          CREATE TABLE recurring_rules (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            tx_type TEXT NOT NULL,
            account_id TEXT NOT NULL,
            to_account_id TEXT DEFAULT NULL,
            amount_idr INTEGER NOT NULL,
            category_id TEXT NOT NULL,
            day_of_month INTEGER NOT NULL,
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
          );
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
          );
          CREATE TABLE portfolio_activities (
            id TEXT PRIMARY KEY,
            holding_id TEXT NOT NULL,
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
          );
          CREATE TABLE pending_captures (
            id TEXT PRIMARY KEY,
            captured_at TEXT NOT NULL,
            source_package TEXT NOT NULL,
            raw_title TEXT NOT NULL,
            raw_body TEXT NOT NULL,
            parsed_date TEXT NOT NULL,
            parsed_amount_idr INTEGER NOT NULL,
            parsed_merchant TEXT NOT NULL,
            suggested_account_id TEXT DEFAULT NULL,
            suggested_category_id TEXT DEFAULT NULL,
            extracted_ref_no TEXT DEFAULT NULL,
            dedupe_key TEXT NOT NULL UNIQUE,
            status TEXT NOT NULL DEFAULT 'pending'
          );
          CREATE TABLE reconciliation_logs (
            id TEXT PRIMARY KEY,
            account_id TEXT NOT NULL,
            checked_at TEXT NOT NULL,
            book_balance_idr INTEGER NOT NULL,
            actual_balance_idr INTEGER NOT NULL,
            drift_idr INTEGER NOT NULL,
            adjustment_tx_id TEXT DEFAULT NULL,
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
          );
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
          );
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
          );
        ''');

        raw.execute(
          "INSERT INTO app_settings VALUES ('usd_idr', '16200', '2026-12-01T00:00:00+07:00')",
        );
        raw.execute(
          "INSERT INTO categories (id, name, emoticon, category_group, is_core_living) VALUES ('meals', 'Meals', '🍜', 'expense', 1), ('transfer', 'Transfer', '🔁', 'transfer', 0)",
        );
        raw.execute('''
          INSERT INTO accounts (id, name, institution, account_type, opening_balance_idr, opening_balance_date, created_at, updated_at, updated_at_ms) VALUES
            ('bca', 'myBCA', 'BCA', 'bank', 10000000, '2026-12-01', '2026-12-01T00:00:00+07:00', '2026-12-01T00:00:00+07:00', 100),
            ('gopay', 'GoPay', 'GoPay', 'ewallet', 1000000, '2026-12-01', '2026-12-01T00:00:00+07:00', '2026-12-01T00:00:00+07:00', 100),
            ('cash', 'Cash Wallet', 'Cash', 'cash', 500000, '2026-12-01', '2026-12-01T00:00:00+07:00', '2026-12-01T00:00:00+07:00', 100),
            ('cc_bri', 'KK BRI', 'BRI', 'cc', 200000, '2026-12-01', '2026-12-01T00:00:00+07:00', '2026-12-01T00:00:00+07:00', 100),
            ('rdn_sb', 'RDN Stockbit', 'Stockbit', 'rdn', 3000000, '2026-12-01', '2026-12-01T00:00:00+07:00', '2026-12-01T00:00:00+07:00', 100),
            ('flip', 'Flip Clearing', 'Flip', 'clearing', 0, '2026-12-01', '2026-12-01T00:00:00+07:00', '2026-12-01T00:00:00+07:00', 100),
            ('fa_old', 'Legacy Car', 'Hyundai', 'fixed_asset', 200000000, '2026-12-01', '2026-12-01T00:00:00+07:00', '2026-12-01T00:00:00+07:00', 100);
        ''');
        raw.execute('''
          INSERT INTO transactions (id, tx_date, tx_type, account_id, amount_idr, category_id, merchant, is_locked, created_at, updated_at, updated_at_ms) VALUES
            ('tx_1', '2026-12-05', 'expense', 'bca', 250000, 'meals', 'Ramen', 1, '2026-12-05T10:00:00+07:00', '2026-12-05T10:00:00+07:00', 200);
        ''');
        raw.execute('''
          INSERT INTO portfolio_holdings (id, symbol, name, asset_class, broker, currency, quantity, avg_cost_native, current_price_native, updated_at, updated_at_ms) VALUES
            ('h_bbca', 'BBCA', 'Bank Central Asia', 'IDX Stocks', 'Stockbit', 'IDR', 100, 9000, 10000, '2026-12-01T00:00:00+07:00', 100);
        ''');
        raw.execute('''
          INSERT INTO portfolio_activities (id, holding_id, activity_date, activity_type, quantity, unit_price_native, created_at, updated_at_ms) VALUES
            ('act_1', 'h_bbca', '2026-12-01', 'BUY', 100, 9000, '2026-12-01T00:00:00+07:00', 100);
        ''');
        raw.execute('''
          INSERT INTO monthly_closings (period_ym, closed_at, closing_usd_idr, liquid_cash_idr, short_term_debt_idr, portfolio_idr, investable_net_worth_idr, income_idr, core_expense_idr, invested_idr, savings_rate_bps, tracing_accuracy_bps, runway_months_x10, grade, is_locked, updated_at_ms) VALUES
            ('2026-11', '2026-11-30T23:00:00+07:00', 16200, 11500000, 200000, 4000000, 15300000, 20000000, 6000000, 5000000, 7000, 10000, 19, 'A', 1, 100);
        ''');
        raw.close();

        // Open through NaivesRepository -> triggers pre_v5_backup + additive v5.1 migration.
        final repo = NaivesRepository(dbPathOverride: dbPath, clock: fixedClock);
        await repo.init();

        final backups = tmpDir
            .listSync()
            .whereType<File>()
            .where((f) => p.basename(f.path).contains('.pre_v5_backup_'))
            .toList();
        expect(backups.length, 1);

        final versionRows = await repo.rawQuery('PRAGMA user_version');
        expect((versionRows.first.values.first as num).toInt(), 4);

        final snap = await repo.loadSnapshot();
        expect(snap, isNotNull);
        expect(snap!.accounts.length, 7);
        expect(snap.transactions.length, 1);
        expect(snap.transactions.first.isLocked, isTrue);
        expect(snap.holdings.length, 1);
        expect(snap.activities.length, 1);
        expect(snap.monthlyClosings.length, 1);
        expect(snap.categories.every((c) => c.isEssential), isTrue);

        final byId = {for (final a in snap.accounts) a.id: a};
        expect(byId['bca']!.isInCashPool, isTrue);
        expect(byId['gopay']!.isInCashPool, isTrue);
        expect(byId['cash']!.isInCashPool, isTrue);
        expect(byId['cc_bri']!.isInCashPool, isFalse);
        expect(byId['rdn_sb']!.isInCashPool, isFalse);
        expect(byId['flip']!.isInCashPool, isFalse);
        expect(byId['fa_old']!.isInCashPool, isFalse);

        final comp = NaivesLedgerEngine.compute(snapshot: snap, periodYm: '2026-12');
        expect(comp.positions['bca']!.balanceIdr, 9750000);
        expect(comp.pooledCashIdr, 11250000);
        expect(comp.reserveCashIdr, 0);
        expect(comp.liquidCashIdr, 11250000);
        expect(comp.fixedAssetsIdr, 200000000);

        // User opts out BCA from spend pool -> must persist across close & reopen!
        await repo.upsertAccount(byId['bca']!.copyWith(isInCashPool: false));
        await repo.close();

        final repo2 = NaivesRepository(dbPathOverride: dbPath, clock: fixedClock);
        await repo2.init();
        final snap2 = (await repo2.loadSnapshot())!;
        final bcaAfter = snap2.accounts.firstWhere((a) => a.id == 'bca');
        expect(bcaAfter.isInCashPool, isFalse);
        final comp2 = NaivesLedgerEngine.compute(snapshot: snap2, periodYm: '2026-12');
        expect(comp2.pooledCashIdr, 1500000);
        expect(comp2.reserveCashIdr, 9750000);
        expect(comp2.pooledCashIdr + comp2.reserveCashIdr, comp2.liquidCashIdr);
        await repo2.close();
      },
    );
  });

  group('v5.1A — Virtual Cash Pool & Cross-Pool Dedupe', () {
    test('ensureMainCashPoolAccount is idempotent and internal pool transfer is net-zero except fee', () async {
      final repo = NaivesRepository.inMemory(
        clock: fixedClock,
        householdId: 'hh_1',
        ownerUserId: 'user_vian',
      );
      await repo.init();
      await repo.loadOrSeed(includeDemoData: false);

      final pool1 = await repo.ensureMainCashPoolAccount(userKey: 'Vian@Example.com');
      final pool2 = await repo.ensureMainCashPoolAccount(userKey: 'Vian@Example.com');
      expect(pool1.id, startsWith('cash_pool_'));
      expect(pool2.id, pool1.id);
      expect(pool1.isPoolMaster, isTrue);
      expect(pool1.isInCashPool, isTrue);

      final snap0 = (await repo.loadSnapshot())!;
      final krom = snap0.accounts.firstWhere((a) => a.id == 'krom');
      final bca = snap0.accounts.firstWhere((a) => a.id == 'bca');
      await repo.upsertAccount(krom.copyWith(openingBalanceIdr: 5000000));
      await repo.upsertAccount(bca.copyWith(openingBalanceIdr: 3000000));

      final before = NaivesLedgerEngine.compute(
        snapshot: (await repo.loadSnapshot())!,
        periodYm: '2026-12',
      );
      expect(before.pooledCashIdr, 8000000);

      // Internal transfer between two pooled accounts with Rp 2.500 BI-FAST fee.
      final nowTs = fixedClock.nowIsoTimestamp();
      await repo.upsertTransaction(
        LedgerTransaction(
          id: UuidV7.generate(),
          txDate: '2026-12-10',
          txType: TxType.transfer,
          accountId: 'krom',
          toAccountId: 'bca',
          amountIdr: 1000000,
          feeIdr: 2500,
          categoryId: 'transfer',
          merchant: 'Top up BCA',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );

      final after = NaivesLedgerEngine.compute(
        snapshot: (await repo.loadSnapshot())!,
        periodYm: '2026-12',
      );
      expect(after.pooledCashIdr, 8000000 - 2500);
      expect(after.pooledCashIdr + after.reserveCashIdr, after.liquidCashIdr);
      await repo.close();
    });

    test('CsvDedupeEngine.findPooledDuplicate matches pool entry against bank CSV import', () {
      final nowTs = fixedClock.nowIsoTimestamp();
      final poolTx = LedgerTransaction(
        id: 'tx_pool_coffee',
        txDate: '2026-12-20',
        txType: TxType.expense,
        accountId: 'cash_pool_vian',
        amountIdr: 25000,
        categoryId: 'coffee',
        merchant: 'Fore Coffee Bintaro',
        paymentSourceTag: 'Krom',
        createdAt: nowTs,
        updatedAt: nowTs,
      );
      final matched = CsvDedupeEngine.findPooledDuplicate(
        txDate: '2026-12-20',
        amountIdr: 25000,
        merchant: 'QRIS FORE COFFEE BINTARO JKT',
        sourceTag: 'Krom',
        existingTransactions: [poolTx],
        pooledAccountIds: const {'cash_pool_vian', 'krom', 'bca'},
      );
      expect(matched?.id, 'tx_pool_coffee');
    });
  });

  group('v5.1A — Derived Loan Payables, Q4A Collateral Netting & 50-Op Fuzz', () {
    test('loan_payment splits principal vs interest, validates split, and delete restores exact principal', () async {
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      await repo.init();
      await repo.loadOrSeed(includeDemoData: false);

      final snap0 = (await repo.loadSnapshot())!;
      final bca = snap0.accounts.firstWhere((a) => a.id == 'bca');
      await repo.upsertAccount(bca.copyWith(openingBalanceIdr: 50000000));

      final nowTs = fixedClock.nowIsoTimestamp();
      final loan = LoanPayable(
        id: 'loan_car_1',
        name: 'KKB Stargazer',
        lender: 'BCA Finance',
        loanType: LoanType.autoLoan,
        maturityTier: MaturityTier.longTerm,
        initialPrincipalIdr: 100000000,
        monthlyPaymentIdr: 4500000,
        totalMonths: 36,
        dueDay: 15,
        startDate: '2026-12-01',
        createdAt: nowTs,
        updatedAt: nowTs,
      );
      await repo.upsertLoanPayable(loan);

      // Invalid split rejected.
      await expectLater(
        repo.recordLoanPayment(
          loanId: loan.id,
          fromAccountId: 'bca',
          amountIdr: 4500000,
          principalIdr: 3800000,
          interestIdr: 600000,
          txDate: '2026-12-15',
        ),
        throwsArgumentError,
      );

      final payTx = await repo.recordLoanPayment(
        loanId: loan.id,
        fromAccountId: 'bca',
        amountIdr: 4500000,
        principalIdr: 3800000,
        interestIdr: 700000,
        txDate: '2026-12-15',
      );

      final comp1 = NaivesLedgerEngine.compute(
        snapshot: (await repo.loadSnapshot())!,
        periodYm: '2026-12',
      );
      expect(comp1.loanPositions[loan.id]!.remainingPrincipalIdr, 96200000);
      expect(comp1.loanInterestPaidIdr, 700000);
      expect(comp1.coreExpenseIdr, 700000);
      expect(comp1.debtPrincipalPaidIdr, 3800000);
      expect(comp1.economicSurplusIdr, -700000);
      expect(comp1.freeCashFlowIdr, -4500000);

      // Delete payment -> remaining principal heals back to 100M exact!
      await repo.deleteTransaction(payTx.id);
      final comp2 = NaivesLedgerEngine.compute(
        snapshot: (await repo.loadSnapshot())!,
        periodYm: '2026-12',
      );
      expect(comp2.loanPositions[loan.id]!.remainingPrincipalIdr, 100000000);
      expect(comp2.loanInterestPaidIdr, 0);
      expect(comp2.debtPrincipalPaidIdr, 0);
      await repo.close();
    });

    test('Q4A collateral netting handles positive equity, underwater loan, short/long personal payables, and 50-op fuzz', () async {
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      await repo.init();
      await repo.loadOrSeed(includeDemoData: false);

      final snap0 = (await repo.loadSnapshot())!;
      final bca = snap0.accounts.firstWhere((a) => a.id == 'bca');
      await repo.upsertAccount(bca.copyWith(openingBalanceIdr: 100000000));
      final nowTs = fixedClock.nowIsoTimestamp();

      // 1) Positive-equity car: Fair Value 250M, Loan 150M -> Net Equity +100M, underwater 0.
      await repo.createFixedAssetWithAcquisition(
        asset: FixedAsset(
          id: 'fa_car',
          name: 'Stargazer',
          assetCategory: FixedAssetCategory.vehicle,
          purchaseDate: '2026-01-01',
          purchasePriceIdr: 300000000,
          currentValueIdr: 250000000,
          depreciationRateBps: 1000,
          sptCode: '043',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
        mode: FixedAssetAcquisitionMode.financedWithLoan,
        loan: LoanPayable(
          id: 'ln_car',
          name: 'KKB Car',
          loanType: LoanType.autoLoan,
          initialPrincipalIdr: 150000000,
          startDate: '2026-01-01',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );

      // 2) Underwater bike: Fair Value 25M, Loan 35M -> underwater 10M hits FIRE NW!
      await repo.createFixedAssetWithAcquisition(
        asset: FixedAsset(
          id: 'fa_bike',
          name: 'CFMoto',
          assetCategory: FixedAssetCategory.vehicle,
          purchaseDate: '2026-06-01',
          purchasePriceIdr: 40000000,
          currentValueIdr: 25000000,
          sptCode: '042',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
        mode: FixedAssetAcquisitionMode.financedWithLoan,
        loan: LoanPayable(
          id: 'ln_bike',
          name: 'Bike Loan',
          loanType: LoanType.bikeLoan,
          initialPrincipalIdr: 35000000,
          startDate: '2026-06-01',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );

      // 3) Unsecured short-term personal payable (5M) & long-term unsecured loan (12M).
      await repo.upsertLoanPayable(
        LoanPayable(
          id: 'ln_short',
          name: 'Kasbon',
          loanType: LoanType.personalPayable,
          maturityTier: MaturityTier.shortTerm,
          initialPrincipalIdr: 5000000,
          startDate: '2026-12-01',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );
      await repo.upsertLoanPayable(
        LoanPayable(
          id: 'ln_long',
          name: 'Family Soft Loan',
          loanType: LoanType.personalPayable,
          maturityTier: MaturityTier.longTerm,
          initialPrincipalIdr: 12000000,
          startDate: '2026-12-01',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );

      var comp = NaivesLedgerEngine.compute(
        snapshot: (await repo.loadSnapshot())!,
        periodYm: '2026-12',
      );
      expect(comp.shortTermPersonalPayablesIdr, 5000000);
      expect(comp.shortTermDebtIdr, 5000000);
      expect(comp.netFreeLiquidCashIdr, 95000000);
      expect(comp.unsecuredLongTermDebtIdr, 12000000);
      expect(comp.underwaterAssetDebtIdr, 10000000);
      expect(comp.netFixedAssetEquityIdr, 100000000);
      expect(comp.investableNetWorthIdr, 100000000 - 5000000 - 12000000 - 10000000);
      expect(
        comp.totalFamilyNetWorthIdr,
        comp.investableNetWorthIdr + comp.netFixedAssetEquityIdr,
      );

      final spt = NaivesLedgerEngine.generateSptExport(
        snapshot: (await repo.loadSnapshot())!,
        computed: comp,
        asOfDate: '2026-12-31',
      );
      expect(spt.csvContent, contains('Aset_Tetap_043_vehicle'));
      expect(spt.csvContent, contains('KKB Car'));
      expect(spt.totalHartaIdr - spt.totalKewajibanIdr, comp.totalFamilyNetWorthIdr);

      // 50 deterministic randomized operations asserting exact Rp 0 identity drift on every step.
      final rng = Random(42);
      final loanIds = ['ln_car', 'ln_bike', 'ln_short', 'ln_long'];
      final assetIds = ['fa_car', 'fa_bike'];
      for (var i = 0; i < 50; i++) {
        final op = i % 5;
        if (op == 0) {
          await repo.upsertTransaction(
            LedgerTransaction(
              id: UuidV7.generate(),
              txDate: '2026-12-${((i % 28) + 1).toString().padLeft(2, '0')}',
              txType: TxType.expense,
              accountId: 'bca',
              amountIdr: (rng.nextInt(20) + 1) * 50000,
              categoryId: 'meals',
              merchant: 'Fuzz Spend $i',
              createdAt: nowTs,
              updatedAt: nowTs,
            ),
          );
        } else if (op == 1) {
          final p = (rng.nextInt(10) + 1) * 100000;
          final intr = (rng.nextInt(5) + 1) * 20000;
          await repo.recordLoanPayment(
            loanId: loanIds[rng.nextInt(loanIds.length)],
            fromAccountId: 'bca',
            amountIdr: p + intr,
            principalIdr: p,
            interestIdr: intr,
            txDate: '2026-12-${((i % 28) + 1).toString().padLeft(2, '0')}',
          );
        } else if (op == 2) {
          final snapNow = (await repo.loadSnapshot())!;
          final targetAssetId = assetIds[rng.nextInt(assetIds.length)];
          final a = snapNow.fixedAssets.firstWhere(
            (x) => x.id == targetAssetId,
          );
          await repo.upsertFixedAsset(
            a.copyWith(currentValueIdr: (rng.nextInt(300) + 5) * 1000000),
          );
        } else if (op == 3) {
          await repo.createFixedAssetWithAcquisition(
            asset: FixedAsset(
              id: 'fa_capex_$i',
              name: 'Gear $i',
              assetCategory: FixedAssetCategory.techGear,
              purchaseDate: '2026-12-10',
              purchasePriceIdr: 1000000,
              currentValueIdr: 900000,
              createdAt: nowTs,
              updatedAt: nowTs,
            ),
            mode: FixedAssetAcquisitionMode.boughtCashOrCc,
            paymentAccountId: 'bca',
          );
        } else {
          await repo.upsertTransaction(
            LedgerTransaction(
              id: UuidV7.generate(),
              txDate: '2026-12-12',
              txType: TxType.income,
              accountId: 'bca',
              amountIdr: 2000000,
              categoryId: 'income',
              merchant: 'Fuzz Income $i',
              createdAt: nowTs,
              updatedAt: nowTs,
            ),
          );
        }

        comp = NaivesLedgerEngine.compute(
          snapshot: (await repo.loadSnapshot())!,
          periodYm: '2026-12',
        );
        expect(
          comp.totalFamilyNetWorthIdr,
          comp.investableNetWorthIdr + comp.netFixedAssetEquityIdr,
          reason: 'CPA collateral identity violated on fuzz op #$i',
        );
      }
      await repo.close();
    });
  });

  group('v5.1A — Audit Regressions (A2, A3, A4, A8, P5, P6, P8, 3-Mode Atomic Acquisition)', () {
    test('A2 split-tender fee deducts on both bank and CC primary account', () {
      final base = NaivesSeedData.buildInitialSnapshot(
        clock: fixedClock,
        includeDemoData: false,
      );
      final nowTs = fixedClock.nowIsoTimestamp();
      final accounts = base.accounts.map((a) {
        if (a.id == 'bca') return a.copyWith(openingBalanceIdr: 1000000);
        if (a.id == 'gopay') return a.copyWith(openingBalanceIdr: 500000);
        if (a.id == 'cc_bri') return a.copyWith(openingBalanceIdr: 0);
        return a;
      }).toList();

      final txs = [
        LedgerTransaction(
          id: 'sp_bank',
          txDate: '2026-12-10',
          txType: TxType.expense,
          accountId: 'bca',
          amountIdr: 100000,
          feeIdr: 2500,
          categoryId: 'meals',
          merchant: 'Split Bank',
          createdAt: nowTs,
          updatedAt: nowTs,
          splits: const [
            TransactionSplit(id: 's1', transactionId: 'sp_bank', accountId: 'bca', amountIdr: 60000),
            TransactionSplit(id: 's2', transactionId: 'sp_bank', accountId: 'gopay', amountIdr: 40000),
          ],
        ),
        LedgerTransaction(
          id: 'sp_cc',
          txDate: '2026-12-11',
          txType: TxType.expense,
          accountId: 'cc_bri',
          amountIdr: 200000,
          feeIdr: 3000,
          categoryId: 'meals',
          merchant: 'Split CC',
          createdAt: nowTs,
          updatedAt: nowTs,
          splits: const [
            TransactionSplit(id: 's3', transactionId: 'sp_cc', accountId: 'cc_bri', amountIdr: 150000),
            TransactionSplit(id: 's4', transactionId: 'sp_cc', accountId: 'gopay', amountIdr: 50000),
          ],
        ),
      ];

      final c = NaivesLedgerEngine.compute(
        snapshot: base.copyWith(accounts: accounts, transactions: txs),
        periodYm: '2026-12',
      );
      expect(c.positions['bca']!.balanceIdr, 1000000 - 60000 - 2500);
      expect(c.positions['cc_bri']!.statementDebtIdr, 150000 + 3000);
      expect(c.positions['gopay']!.balanceIdr, 500000 - 40000 - 50000);
    });

    test('A3 emergency runway uses prior closed months (>=2) else trailing 30-day core burn', () {
      final base = NaivesSeedData.buildInitialSnapshot(
        clock: fixedClock,
        includeDemoData: false,
      );
      final nowTs = fixedClock.nowIsoTimestamp();
      final accounts = base.accounts.map((a) {
        if (a.id == 'bca') return a.copyWith(openingBalanceIdr: 60000000);
        return a;
      }).toList();

      // Case 1: >= 2 prior closed months -> ignore partial Dec spend (1M).
      final closings = [
        const MonthlyClosing(
          periodYm: '2026-10',
          closedAt: '2026-10-31T00:00:00+07:00',
          closingUsdIdr: 16200,
          liquidCashIdr: 60000000,
          shortTermDebtIdr: 0,
          portfolioIdr: 0,
          investableNetWorthIdr: 60000000,
          incomeIdr: 20000000,
          coreExpenseIdr: 10000000,
          investedIdr: 0,
          savingsRateBps: 5000,
          tracingAccuracyBps: 10000,
          runwayMonthsX10: 60,
          grade: 'A',
        ),
        const MonthlyClosing(
          periodYm: '2026-11',
          closedAt: '2026-11-30T00:00:00+07:00',
          closingUsdIdr: 16200,
          liquidCashIdr: 60000000,
          shortTermDebtIdr: 0,
          portfolioIdr: 0,
          investableNetWorthIdr: 60000000,
          incomeIdr: 20000000,
          coreExpenseIdr: 10000000,
          investedIdr: 0,
          savingsRateBps: 5000,
          tracingAccuracyBps: 10000,
          runwayMonthsX10: 60,
          grade: 'A',
        ),
      ];
      final partialDecTx = LedgerTransaction(
        id: 'tx_dec_partial',
        txDate: '2026-12-03',
        txType: TxType.expense,
        accountId: 'bca',
        amountIdr: 1000000,
        categoryId: 'meals',
        merchant: 'Partial Dec',
        createdAt: nowTs,
        updatedAt: nowTs,
      );
      final c1 = NaivesLedgerEngine.compute(
        snapshot: base.copyWith(
          accounts: accounts,
          monthlyClosings: closings,
          transactions: [partialDecTx],
        ),
        periodYm: '2026-12',
      );
      // Net liquid = 59M / avg closed burn 10M = 5.9 mo (NOT distorted by 1M partial Dec!).
      expect(c1.runwayMonthsX10, 59);

      // Case 2: < 2 prior closed months -> trailing 30-day core burn ending on latest tx date in 2026-12.
      final trailTxs = [
        LedgerTransaction(
          id: 'tx_nov_trail',
          txDate: '2026-11-25',
          txType: TxType.expense,
          accountId: 'bca',
          amountIdr: 2000000,
          categoryId: 'meals',
          merchant: 'Late Nov',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
        LedgerTransaction(
          id: 'tx_dec_trail',
          txDate: '2026-12-10',
          txType: TxType.expense,
          accountId: 'bca',
          amountIdr: 3000000,
          categoryId: 'meals',
          merchant: 'Dec',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      ];
      final accountsNov = accounts
          .map((a) => a.id == 'bca'
              ? a.copyWith(openingBalanceDate: '2026-11-01')
              : a)
          .toList();
      final c2 = NaivesLedgerEngine.compute(
        snapshot: base.copyWith(accounts: accountsNov, transactions: trailTxs),
        periodYm: '2026-12',
      );
      // Net liquid = 55M / trailing 30d burn 5M = 11.0 mo.
      expect(c2.runwayMonthsX10, 110);
    });

    test('A4 truthful savings rates exclude spouse transfers, A8 configurable SWR, and P5 nets RDN withdrawals', () {
      final base = NaivesSeedData.buildInitialSnapshot(
        clock: fixedClock,
        includeDemoData: false,
      );
      final nowTs = fixedClock.nowIsoTimestamp();
      final accounts = [
        Account(
          id: 'a_bank',
          name: 'A Bank',
          institution: 'BCA',
          accountType: AccountType.bank,
          openingBalanceDate: '2026-12-01',
          createdAt: nowTs,
          updatedAt: nowTs,
          ownerUserId: 'user_a',
        ),
        Account(
          id: 'b_bank',
          name: 'B Bank',
          institution: 'Mandiri',
          accountType: AccountType.bank,
          openingBalanceDate: '2026-12-01',
          createdAt: nowTs,
          updatedAt: nowTs,
          ownerUserId: 'user_b',
        ),
        Account(
          id: 'a_rdn',
          name: 'A RDN',
          institution: 'Stockbit',
          accountType: AccountType.rdn,
          openingBalanceDate: '2026-12-01',
          createdAt: nowTs,
          updatedAt: nowTs,
          ownerUserId: 'user_a',
        ),
      ];
      final txs = [
        LedgerTransaction(
          id: 't_inc',
          txDate: '2026-12-01',
          txType: TxType.income,
          accountId: 'a_bank',
          amountIdr: 20000000,
          categoryId: 'income',
          merchant: 'Salary',
          createdAt: nowTs,
          updatedAt: nowTs,
          ownerUserId: 'user_a',
        ),
        LedgerTransaction(
          id: 't_food',
          txDate: '2026-12-05',
          txType: TxType.expense,
          accountId: 'a_bank',
          amountIdr: 6000000,
          categoryId: 'meals',
          merchant: 'Living',
          createdAt: nowTs,
          updatedAt: nowTs,
          ownerUserId: 'user_a',
        ),
        LedgerTransaction(
          id: 't_fam',
          txDate: '2026-12-06',
          txType: TxType.expense,
          accountId: 'a_bank',
          amountIdr: 2000000,
          categoryId: 'family',
          merchant: 'Parents',
          ownerScope: OwnerScope.familySupport,
          createdAt: nowTs,
          updatedAt: nowTs,
          ownerUserId: 'user_a',
        ),
        LedgerTransaction(
          id: 't_sp',
          txDate: '2026-12-07',
          txType: TxType.spouseTransfer,
          accountId: 'a_bank',
          toAccountId: 'b_bank',
          amountIdr: 5000000,
          categoryId: 'transfer',
          merchant: 'Allowance',
          createdAt: nowTs,
          updatedAt: nowTs,
          ownerUserId: 'user_a',
        ),
        LedgerTransaction(
          id: 't_inv',
          txDate: '2026-12-08',
          txType: TxType.investmentFunding,
          accountId: 'a_bank',
          toAccountId: 'a_rdn',
          amountIdr: 4000000,
          categoryId: 'transfer',
          merchant: 'RDN In',
          createdAt: nowTs,
          updatedAt: nowTs,
          ownerUserId: 'user_a',
        ),
        LedgerTransaction(
          id: 't_wd',
          txDate: '2026-12-12',
          txType: TxType.rdnWithdrawal,
          accountId: 'a_rdn',
          toAccountId: 'a_bank',
          amountIdr: 1500000,
          categoryId: 'transfer',
          merchant: 'RDN Out',
          createdAt: nowTs,
          updatedAt: nowTs,
          ownerUserId: 'user_a',
        ),
      ];

      final cA = NaivesLedgerEngine.compute(
        snapshot: base.copyWith(
          accounts: accounts,
          transactions: txs,
          settings: base.settings.copyWith(
            fireAnnualExpenseIdr: 105000000,
            fireSwrBps: 350,
            excludeFamilyFromFire: true,
          ),
        ),
        periodYm: '2026-12',
        lens: HouseholdLens.me,
        currentUserId: 'user_a',
      );

      // A4: spouseTransfer excluded from earnedIncome (20M) and livingAndInterestExpense (8M).
      expect(cA.earnedIncomeIdr, 20000000);
      expect(cA.livingAndInterestExpenseIdr, 8000000);
      expect(cA.cashSavingsRateBps, 6000); // (20M - 8M) / 20M
      expect(cA.coreFireSavingsRateBps, 7000); // (20M - 6M) / 20M
      // P5: netInvestedIdr = 4M - 1.5M = 2.5M.
      expect(cA.grossInvestedIdr, 4000000);
      expect(cA.rdnWithdrawnIdr, 1500000);
      expect(cA.netInvestedIdr, 2500000);
      expect(cA.investedIdr, 2500000);
      // A8: 105M / 3.5% = 3B exact.
      expect(cA.fireTargetIdr, 3000000000);
      // Clamped SWR 300 / 400.
      final c3 = NaivesLedgerEngine.compute(
        snapshot: base.copyWith(
          settings: base.settings.copyWith(fireAnnualExpenseIdr: 120000000, fireSwrBps: 250),
        ),
        periodYm: '2026-12',
      );
      expect(c3.fireTargetIdr, 4000000000); // clamped to 300 bps
      final c4 = NaivesLedgerEngine.compute(
        snapshot: base.copyWith(
          settings: base.settings.copyWith(fireAnnualExpenseIdr: 120000000, fireSwrBps: 500),
        ),
        periodYm: '2026-12',
      );
      expect(c4.fireTargetIdr, 3000000000); // clamped to 400 bps
    });

    test('P6 deleteHolding cascades tombstones to activities, P8 advances causal updatedAtMs, and 3-mode acquisition is atomic', () async {
      final repo = NaivesRepository.inMemory(
        clock: fixedClock,
        householdId: 'hh_1',
        ownerUserId: 'u_vian',
      );
      await repo.init();
      await repo.loadOrSeed(includeDemoData: false);
      final nowTs = fixedClock.nowIsoTimestamp();

      // Seed future-stamped recurring rule & holding to prove P8 causal monotonicity.
      const futureMs = 1900000000000;
      await repo.upsertRecurringRule(
        const RecurringRule(
          id: 'rr_future',
          title: 'Internet',
          accountId: 'bca',
          amountIdr: 350000,
          categoryId: 'telco',
          dayOfMonth: 5,
          updatedAtMs: futureMs,
        ),
      );
      final rrRow = await repo.getRawEntityRow('recurring_rules', 'rr_future');
      final rrPreMs = (rrRow!['updated_at_ms'] as num).toInt();
      final posted = await repo.postDueRecurringRules('2026-12');
      expect(posted.length, 1);
      expect(posted.first.updatedAtMs, greaterThan(rrPreMs));

      await repo.upsertHolding(
        PortfolioHolding(
          id: 'h_tlkm',
          symbol: 'TLKM',
          name: 'Telkom',
          assetClass: PortfolioAssetClass.idxStocks,
          broker: 'Stockbit',
          currency: Currency.idr,
          quantity: 100,
          avgCostNative: 3000,
          currentPriceNative: 3200,
          tradeFxRate: 1,
          updatedAt: nowTs,
          updatedAtMs: futureMs + 500,
        ),
      );
      final hBefore = await repo.getRawEntityRow('portfolio_holdings', 'h_tlkm');
      final hPreMs = (hBefore!['updated_at_ms'] as num).toInt();

      await repo.recordPortfolioActivityAndUpdateHolding(
        activity: PortfolioActivity(
          id: 'act_tlkm_buy',
          holdingId: 'h_tlkm',
          activityDate: '2026-12-20',
          activityType: PortfolioActivityType.buy,
          quantity: 100,
          unitPriceNative: 3100,
          createdAt: nowTs,
        ),
        liveUsdIdr: 16200,
      );
      final hAfter = await repo.getRawEntityRow('portfolio_holdings', 'h_tlkm');
      final actAfter = await repo.getRawEntityRow('portfolio_activities', 'act_tlkm_buy');
      expect((actAfter!['updated_at_ms'] as num).toInt(), greaterThan(hPreMs));
      expect(
        (hAfter!['updated_at_ms'] as num).toInt(),
        greaterThan((actAfter['updated_at_ms'] as num).toInt()),
      );

      // P6: deleteHolding cascades tombstone + pending_ops delete to child activity.
      await repo.deleteHolding('h_tlkm');
      final actTomb = await repo.getRawEntityRow('portfolio_activities', 'act_tlkm_buy');
      expect(actTomb!['deleted_at_ms'], isNotNull);
      final ops = await repo.loadFlushablePendingOps();
      expect(
        ops.any((o) =>
            o.entityTable == 'portfolio_activities' &&
            o.entityId == 'act_tlkm_buy' &&
            o.opType == PendingOpType.delete),
        isTrue,
      );

      // 3-mode atomic createFixedAssetWithAcquisition.
      final snap0 = (await repo.loadSnapshot())!;
      await repo.upsertAccount(
        snap0.accounts.firstWhere((a) => a.id == 'bca').copyWith(openingBalanceIdr: 50000000),
      );
      final r1 = await repo.createFixedAssetWithAcquisition(
        asset: FixedAsset(
          id: 'fa_owned',
          name: 'Camera',
          assetCategory: FixedAssetCategory.techGear,
          purchaseDate: '2025-01-01',
          purchasePriceIdr: 20000000,
          currentValueIdr: 15000000,
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
        mode: FixedAssetAcquisitionMode.alreadyOwned,
      );
      expect(r1.tx, isNull);
      expect(r1.loan, isNull);

      final r2 = await repo.createFixedAssetWithAcquisition(
        asset: FixedAsset(
          id: 'fa_cash',
          name: 'MacBook',
          assetCategory: FixedAssetCategory.techGear,
          purchaseDate: '2026-12-10',
          purchasePriceIdr: 18000000,
          currentValueIdr: 18000000,
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
        mode: FixedAssetAcquisitionMode.boughtCashOrCc,
        paymentAccountId: 'bca',
      );
      expect(r2.tx?.txType, TxType.assetPurchase);

      final r3 = await repo.createFixedAssetWithAcquisition(
        asset: FixedAsset(
          id: 'fa_loan',
          name: 'Honda BeAT',
          assetCategory: FixedAssetCategory.vehicle,
          purchaseDate: '2026-12-12',
          purchasePriceIdr: 20000000,
          currentValueIdr: 19000000,
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
        mode: FixedAssetAcquisitionMode.financedWithLoan,
        paymentAccountId: 'bca',
        downPaymentIdr: 4000000,
        loan: LoanPayable(
          id: 'ln_beat',
          name: 'FIF BeAT',
          loanType: LoanType.bikeLoan,
          initialPrincipalIdr: 16000000,
          startDate: '2026-12-12',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );
      expect(r3.loan?.linkedAssetId, 'fa_loan');
      expect(r3.tx?.amountIdr, 4000000);

      final comp = NaivesLedgerEngine.compute(
        snapshot: (await repo.loadSnapshot())!,
        periodYm: '2026-12',
      );
      expect(comp.positions['bca']!.balanceIdr, 50000000 - 350000 - 18000000 - 4000000);
      expect(comp.capExAssetPurchaseIdr, 22000000);
      // CapEx must NOT pollute living expenses!
      expect(comp.coreExpenseIdr, 350000);
      await repo.close();
    });
  });

  group('v5.1A — 2-Device SyncEngine FK Order & Rolling Upgrade (v4.5 -> v5.1)', () {
    test('pushes fixed_assets -> loan_payables -> transactions in FK order and converges on Device B', () async {
      final server = _V51FakeServer();
      addTearDown(server.dispose);

      final repoA = NaivesRepository.inMemory(clock: fixedClock);
      final repoB = NaivesRepository.inMemory(clock: fixedClock);
      await repoA.init();
      await repoB.init();
      await repoA.loadOrSeed(includeDemoData: false);
      await repoB.loadOrSeed(includeDemoData: false);

      final gwA = _V51FakeGateway(server);
      final gwB = _V51FakeGateway(server);
      final syncA = SyncEngine(repository: repoA, gateway: gwA, clock: fixedClock);
      final syncB = SyncEngine(repository: repoB, gateway: gwB, clock: fixedClock);

      await syncA.signUp(email: 'vian@test.id', password: 'pw', displayName: 'Vian');
      await syncA.createHousehold(name: 'Home', displayName: 'Vian');
      final inv = await syncA.generatePartnerInvite();
      await syncB.signUp(email: 'shella@test.id', password: 'pw', displayName: 'Shella');
      await syncB.joinHouseholdByCode(code: inv.plaintextCode, displayName: 'Shella');

      final nowTs = fixedClock.nowIsoTimestamp();
      server.upsertLog.clear();

      // Intentionally create asset + loan + DP tx + loan payment -> verify FK push order!
      await repoA.createFixedAssetWithAcquisition(
        asset: FixedAsset(
          id: 'fa_sync_car',
          name: 'Hyundai',
          assetCategory: FixedAssetCategory.vehicle,
          purchaseDate: '2026-12-01',
          purchasePriceIdr: 250000000,
          currentValueIdr: 250000000,
          sptCode: '043',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
        mode: FixedAssetAcquisitionMode.financedWithLoan,
        paymentAccountId: 'bca',
        downPaymentIdr: 50000000,
        loan: LoanPayable(
          id: 'ln_sync_car',
          name: 'KKB',
          loanType: LoanType.autoLoan,
          initialPrincipalIdr: 200000000,
          startDate: '2026-12-01',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );
      await repoA.recordLoanPayment(
        loanId: 'ln_sync_car',
        fromAccountId: 'bca',
        amountIdr: 5000000,
        principalIdr: 4000000,
        interestIdr: 1000000,
        txDate: '2026-12-15',
      );

      final repA = await syncA.syncNow();
      expect(repA.hasError, isFalse, reason: repA.errorMessage);
      final idxAsset = server.upsertLog.indexWhere((e) => e.table == 'fixed_assets');
      final idxLoan = server.upsertLog.indexWhere((e) => e.table == 'loan_payables');
      final idxTx = server.upsertLog.indexWhere((e) => e.table == 'transactions');
      expect(idxAsset, greaterThanOrEqualTo(0));
      expect(idxLoan, greaterThan(idxAsset));
      expect(idxTx, greaterThan(idxLoan));

      final repB = await syncB.syncNow();
      expect(repB.hasError, isFalse, reason: repB.errorMessage);

      final cA = NaivesLedgerEngine.compute(
        snapshot: (await repoA.loadSnapshot())!,
        periodYm: '2026-12',
      );
      final cB = NaivesLedgerEngine.compute(
        snapshot: (await repoB.loadSnapshot())!,
        periodYm: '2026-12',
      );
      expect(cB.fixedAssetsIdr, cA.fixedAssetsIdr);
      expect(cB.investableNetWorthIdr, cA.investableNetWorthIdr);
      expect(cB.totalFamilyNetWorthIdr, cA.totalFamilyNetWorthIdr);
      expect(cB.loanPositions['ln_sync_car']!.remainingPrincipalIdr, 196000000);

      await syncA.dispose();
      await syncB.dispose();
      await repoA.close();
      await repoB.close();
    });

    test('rolling upgrade against v4.5 server keeps v5.1 ops pending, strips v5.1 cols on v4.5 tables, and flushes after upgrade to 51', () async {
      final server = _V51FakeServer(schemaVersion: 45);
      addTearDown(server.dispose);

      final repo = NaivesRepository.inMemory(clock: fixedClock);
      await repo.init();
      await repo.loadOrSeed(includeDemoData: false);

      final gw = _V51FakeGateway(server);
      final engine = SyncEngine(repository: repo, gateway: gw, clock: fixedClock);
      await engine.signUp(email: 'vian@test.id', password: 'pw', displayName: 'Vian');
      await engine.createHousehold(name: 'Home', displayName: 'Vian');
      expect(engine.needsV51SqlUpgrade, isTrue);

      final nowTs = fixedClock.nowIsoTimestamp();
      server.upsertLog.clear();

      // Queue both a v5.1 table op (fixed_assets) AND a v4.5 table op (transactions).
      await repo.upsertFixedAsset(
        FixedAsset(
          id: 'fa_wait',
          name: 'Waiting Asset',
          assetCategory: FixedAssetCategory.techGear,
          purchaseDate: '2026-12-10',
          purchasePriceIdr: 5000000,
          currentValueIdr: 5000000,
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );
      await repo.upsertTransaction(
        LedgerTransaction(
          id: 'tx_v45_safe',
          txDate: '2026-12-10',
          txType: TxType.expense,
          accountId: 'bca',
          amountIdr: 30000,
          categoryId: 'meals',
          merchant: 'Kopi',
          paymentSourceTag: 'Krom',
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );

      final rep45 = await engine.syncNow();
      expect(rep45.hasError, isFalse, reason: rep45.errorMessage);
      expect(server.upsertLog.any((e) => e.table == 'fixed_assets'), isFalse);
      final txRow = server.tables['transactions']!['tx_v45_safe']!;
      expect(txRow.containsKey('payment_source_tag'), isFalse);
      expect(txRow.containsKey('linked_loan_id'), isFalse);

      // fixed_assets op must stay PENDING (not FAILED).
      final pendingOps = await repo.loadPendingOps(status: PendingOpStatus.pending);
      final failedOps = await repo.loadPendingOps(status: PendingOpStatus.failed);
      expect(pendingOps.any((o) => o.entityTable == 'fixed_assets' && o.entityId == 'fa_wait'), isTrue);
      expect(failedOps, isEmpty);

      // Upgrade remote server to schema_version 51 -> queued op flushes cleanly!
      server.schemaVersion = 51;
      final rep51 = await engine.syncNow();
      expect(rep51.hasError, isFalse, reason: rep51.errorMessage);
      expect(engine.needsV51SqlUpgrade, isFalse);
      expect(server.tables['fixed_assets']!.containsKey('fa_wait'), isTrue);

      await engine.dispose();
      await repo.close();
    });
  });
}

class _V51FakeServer {
  _V51FakeServer({this.schemaVersion = 51});

  int schemaVersion;
  int nextSyncSeq = 0;
  final Map<String, ({String userId, String email, String password})> users = {};
  final Map<String, String> households = {};
  final Map<String, ({String hhId, String role})> members = {};
  final Map<String, String> names = {};
  final Map<String, int> epochs = {};
  final Map<String, String> invites = {};
  final Map<String, Map<String, Map<String, dynamic>>> tables = {
    for (final t in SyncableTables.ordered) t: {},
  };
  final List<({String table, String id})> upsertLog = [];
  final StreamController<RemoteChangeEvent> bus = StreamController.broadcast();

  void dispose() => bus.close();
}

class _V51FakeGateway implements HouseholdSyncGateway {
  _V51FakeGateway(this.server);

  final _V51FakeServer server;
  HouseholdSession? _session;

  @override
  bool get isConfigured => true;

  @override
  HouseholdSession? get currentSession => _session;

  @override
  Future<HouseholdSession?> restoreSession() async => _session;

  @override
  Future<HouseholdSession> signUpWithPassword({
    required String email,
    required String password,
    String displayName = '',
  }) async {
    final uid = UuidV7.generate();
    server.users[email] = (userId: uid, email: email, password: password);
    server.names[uid] = displayName;
    _session = HouseholdSession(userId: uid, email: email, displayName: displayName);
    return _session!;
  }

  @override
  Future<HouseholdSession> signInWithPassword({
    required String email,
    required String password,
  }) async {
    final u = server.users[email]!;
    final m = server.members[u.userId];
    _session = HouseholdSession(
      userId: u.userId,
      email: u.email,
      householdId: m?.hhId,
      householdName: m != null ? server.households[m.hhId] : null,
      role: m?.role,
      displayName: server.names[u.userId],
    );
    return _session!;
  }

  @override
  Future<void> signOut() async => _session = null;

  @override
  Future<HouseholdSession> createHousehold({
    required String name,
    String displayName = '',
  }) async {
    final hhId = UuidV7.generate();
    server.households[hhId] = name;
    server.members[_session!.userId] = (hhId: hhId, role: 'owner');
    server.epochs[hhId] = 0;
    _session = _session!.copyWith(householdId: hhId, householdName: name, role: 'owner');
    return _session!;
  }

  @override
  Future<HouseholdSession> ensureDefaultHousehold({
    String displayName = '',
    String preferredRole = 'owner',
  }) =>
      createHousehold(name: 'Default', displayName: displayName);

  @override
  Future<HouseholdInviteResult> generateInviteCode({
    required String householdId,
    int ttlMinutes = 15,
  }) async {
    final code = InviteCodeHelper.generate6DigitCode();
    final hash = InviteCodeHelper.hashInviteCode(code);
    server.invites[hash] = householdId;
    return HouseholdInviteResult(
      inviteId: UuidV7.generate(),
      householdId: householdId,
      plaintextCode: code,
      codeHash: hash,
      expiresAtUtc: DateTime.now().toUtc().add(Duration(minutes: ttlMinutes)),
    );
  }

  @override
  Future<HouseholdSession> joinHouseholdByCode({
    required String code,
    String displayName = '',
  }) async {
    final hash = InviteCodeHelper.hashInviteCode(code);
    final hhId = server.invites[hash]!;
    server.members[_session!.userId] = (hhId: hhId, role: 'partner');
    _session = _session!.copyWith(
      householdId: hhId,
      householdName: server.households[hhId],
      role: 'partner',
      displayName: displayName,
    );
    return _session!;
  }

  @override
  Future<void> upsertRemoteRow({
    required String table,
    required Map<String, dynamic> row,
  }) async {
    // Enforce v4.5 vs v5.1 column contract strictly like Postgres!
    if (server.schemaVersion < 51) {
      if (SyncableTables.v51Tables.contains(table)) {
        throw StateError('42P01 relation public.$table does not exist');
      }
      final forbidden = SyncableTables.v51ColumnsByTable[table] ?? const {};
      for (final col in forbidden) {
        if (row.containsKey(col)) {
          throw StateError('42703 column "$col" of relation "$table" does not exist');
        }
      }
    }
    final pkCol = SyncableTables.primaryKeyColumn(table);
    final id = row[pkCol].toString();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final stored = Map<String, dynamic>.from(row)
      ..['server_updated_at_ms'] = nowMs
      ..['sync_seq'] = ++server.nextSyncSeq;
    server.tables[table]![id] = stored;
    server.upsertLog.add((table: table, id: id));
  }

  @override
  Future<List<Map<String, dynamic>>> fetchDeltaRows({
    required String table,
    required String householdId,
    required int sinceMs,
  }) async {
    if (server.schemaVersion < 51 && SyncableTables.v51Tables.contains(table)) {
      throw StateError('42P01 relation public.$table does not exist');
    }
    return server.tables[table]!.values
        .where((r) =>
            r['household_id'] == householdId &&
            ((r['server_updated_at_ms'] as num?)?.toInt() ?? 0) >= sinceMs)
        .map((r) => Map<String, dynamic>.from(r))
        .toList();
  }

  @override
  Future<
      ({bool reachable, bool supportsV45, int schemaVersion, int? serverNowMs})?>
      probeCloudHealth() async => (
            reachable: true,
            supportsV45: true,
            schemaVersion: server.schemaVersion,
            serverNowMs: DateTime.now().toUtc().millisecondsSinceEpoch,
          );

  @override
  Future<int?> fetchServerNowMs() async =>
      DateTime.now().toUtc().millisecondsSinceEpoch;

  @override
  Future<int?> fetchHouseholdLedgerEpoch({required String householdId}) async =>
      server.epochs[householdId] ?? 0;

  @override
  Future<Map<String, String>> fetchHouseholdMemberNames({
    required String householdId,
  }) async =>
      Map<String, String>.from(server.names);

  @override
  Future<int> resetHouseholdLedger({required String householdId}) async => 1;

  @override
  Stream<RemoteChangeEvent> subscribeHouseholdChanges({
    required String householdId,
    void Function(String status)? onStatus,
  }) {
    onStatus?.call('subscribed');
    return server.bus.stream;
  }
}
