import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/ledger_engine.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/seed_data.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/theme/naives_theme.dart';
import 'package:fin_os/presentation/widgets/household_lens_switcher.dart';
import 'package:fin_os/presentation/widgets/ios_pwa_install_hint.dart';
import 'package:fin_os/presentation/widgets/ios_safari_detector.dart';

void main() {
  const userA = 'user-husband-a';
  const userB = 'user-wife-b';
  const householdId = 'hh-naives-01';
  const periodYm = '2026-12';
  const nowTs = '2026-12-15T10:00:00+07:00';

  NaivesLedgerSnapshot buildTwoUserSnapshot({
    required List<LedgerTransaction> transactions,
    List<PortfolioHolding> holdings = const [],
  }) {
    final cats = NaivesSeedData.defaultCategories();
    return NaivesLedgerSnapshot(
      settings: const NaivesSettings(
        usdIdr: 16000,
        ownerUserId: userA,
        householdId: householdId,
      ),
      accounts: const [
        Account(
          id: 'acc_a_bca',
          name: 'BCA Husband',
          institution: 'BCA',
          accountType: AccountType.bank,
          openingBalanceIdr: 25000000,
          openingBalanceDate: '2026-12-01',
          createdAt: nowTs,
          updatedAt: nowTs,
          householdId: householdId,
          ownerUserId: userA,
        ),
        Account(
          id: 'acc_b_mandiri',
          name: 'Mandiri Wife',
          institution: 'Mandiri',
          accountType: AccountType.bank,
          openingBalanceIdr: 15000000,
          openingBalanceDate: '2026-12-01',
          createdAt: nowTs,
          updatedAt: nowTs,
          householdId: householdId,
          ownerUserId: userB,
        ),
      ],
      categories: cats,
      cicilanPlans: const [],
      transactions: transactions,
      recurringRules: const [],
      holdings: holdings,
      activities: const [],
      reconciliationLogs: const [],
      monthlyClosings: const [],
      pendingCaptures: const [],
    );
  }

  group('Sub-Phase 4C — Inter-Spouse Elimination & Consolidated Household Accounting',
      () {
    test(
      'UserA + UserB - SpouseTransfer == Household_Consolidated (zero-fee transfer -> Net Rp 0)',
      () {
        const spouseTransferAmt = 5000000;
        final snap = buildTwoUserSnapshot(
          transactions: [
            const LedgerTransaction(
              id: 'tx_inc_a',
              txDate: '2026-12-01',
              txType: TxType.income,
              accountId: 'acc_a_bca',
              amountIdr: 20000000,
              categoryId: 'salary',
              merchant: 'Salary A',
              createdAt: nowTs,
              updatedAt: nowTs,
              householdId: householdId,
              ownerUserId: userA,
            ),
            const LedgerTransaction(
              id: 'tx_exp_a',
              txDate: '2026-12-03',
              txType: TxType.expense,
              accountId: 'acc_a_bca',
              amountIdr: 3000000,
              categoryId: 'food',
              merchant: 'Dining A',
              createdAt: nowTs,
              updatedAt: nowTs,
              householdId: householdId,
              ownerUserId: userA,
            ),
            const LedgerTransaction(
              id: 'tx_inc_b',
              txDate: '2026-12-01',
              txType: TxType.income,
              accountId: 'acc_b_mandiri',
              amountIdr: 12000000,
              categoryId: 'salary',
              merchant: 'Salary B',
              createdAt: nowTs,
              updatedAt: nowTs,
              householdId: householdId,
              ownerUserId: userB,
            ),
            const LedgerTransaction(
              id: 'tx_exp_b',
              txDate: '2026-12-04',
              txType: TxType.expense,
              accountId: 'acc_b_mandiri',
              amountIdr: 2000000,
              categoryId: 'groceries',
              merchant: 'Groceries B',
              createdAt: nowTs,
              updatedAt: nowTs,
              householdId: householdId,
              ownerUserId: userB,
            ),
            const LedgerTransaction(
              id: 'tx_spouse_ab',
              txDate: '2026-12-05',
              txType: TxType.spouseTransfer,
              accountId: 'acc_a_bca',
              toAccountId: 'acc_b_mandiri',
              amountIdr: spouseTransferAmt,
              feeIdr: 0,
              categoryId: 'transfer',
              merchant: 'Monthly Household Allowance',
              createdAt: nowTs,
              updatedAt: nowTs,
              householdId: householdId,
              ownerUserId: userA,
            ),
          ],
        );

        final compA = NaivesLedgerEngine.compute(
          snapshot: snap,
          periodYm: periodYm,
          lens: HouseholdLens.me,
          currentUserId: userA,
        );
        final compB = NaivesLedgerEngine.compute(
          snapshot: snap,
          periodYm: periodYm,
          lens: HouseholdLens.partner,
          currentUserId: userA,
        );
        final compHH = NaivesLedgerEngine.compute(
          snapshot: snap,
          periodYm: periodYm,
          lens: HouseholdLens.household,
          currentUserId: userA,
        );

        // Personal views show outflow (Me) and inflow (Partner).
        expect(compA.incomeIdr, 20000000);
        expect(compA.spouseTransferOutIdr, spouseTransferAmt);
        expect(compA.totalExpenseIdr, 8000000); // 3M food + 5M spouse out
        expect(compA.surplusIdr, 12000000);

        expect(compB.incomeIdr, 17000000); // 12M salary + 5M spouse in
        expect(compB.spouseTransferInIdr, spouseTransferAmt);
        expect(compB.totalExpenseIdr, 2000000);
        expect(compB.surplusIdr, 15000000);

        // Consolidated Household view eliminates spouse_transfer cleanly (Net = Rp 0).
        expect(compHH.eliminatedSpouseTransferIdr, spouseTransferAmt);
        expect(compHH.incomeIdr, 32000000);
        expect(compHH.totalExpenseIdr, 5000000);
        expect(compHH.surplusIdr, 27000000);

        // Exact Consolidation Proof: UserA + UserB - SpouseTransfer == Household_Consolidated
        expect(
          compA.incomeIdr + compB.incomeIdr - spouseTransferAmt,
          compHH.incomeIdr,
        );
        expect(
          compA.totalExpenseIdr + compB.totalExpenseIdr - spouseTransferAmt,
          compHH.totalExpenseIdr,
        );
        expect(compA.surplusIdr + compB.surplusIdr, compHH.surplusIdr);
        expect(
          compA.investableNetWorthIdr + compB.investableNetWorthIdr,
          compHH.investableNetWorthIdr,
        );
        // Zero double-counting on balance sheet:
        // Opening (25M + 15M = 40M) + Surplus (27M) = 67M exact!
        expect(compHH.investableNetWorthIdr, 67000000);
      },
    );

    test(
      'Bidirectional spouse transfers + BI-FAST fee preserve exact consolidation algebra',
      () {
        const transferAB = 5000000;
        const transferBA = 1500000;
        const biFastFee = 2500;
        const totalSpouseTransfers = transferAB + transferBA;

        final snap = buildTwoUserSnapshot(
          transactions: [
            const LedgerTransaction(
              id: 'tx_inc_a',
              txDate: '2026-12-01',
              txType: TxType.income,
              accountId: 'acc_a_bca',
              amountIdr: 20000000,
              categoryId: 'salary',
              merchant: 'Salary A',
              createdAt: nowTs,
              updatedAt: nowTs,
              householdId: householdId,
              ownerUserId: userA,
            ),
            const LedgerTransaction(
              id: 'tx_inc_b',
              txDate: '2026-12-01',
              txType: TxType.income,
              accountId: 'acc_b_mandiri',
              amountIdr: 10000000,
              categoryId: 'salary',
              merchant: 'Salary B',
              createdAt: nowTs,
              updatedAt: nowTs,
              householdId: householdId,
              ownerUserId: userB,
            ),
            const LedgerTransaction(
              id: 'tx_spouse_ab',
              txDate: '2026-12-05',
              txType: TxType.spouseTransfer,
              accountId: 'acc_a_bca',
              toAccountId: 'acc_b_mandiri',
              amountIdr: transferAB,
              feeIdr: biFastFee,
              categoryId: 'transfer',
              merchant: 'A -> B',
              createdAt: nowTs,
              updatedAt: nowTs,
              householdId: householdId,
              ownerUserId: userA,
            ),
            const LedgerTransaction(
              id: 'tx_spouse_ba',
              txDate: '2026-12-10',
              txType: TxType.spouseTransfer,
              accountId: 'acc_b_mandiri',
              toAccountId: 'acc_a_bca',
              amountIdr: transferBA,
              feeIdr: 0,
              categoryId: 'transfer',
              merchant: 'B -> A Reimburse',
              createdAt: nowTs,
              updatedAt: nowTs,
              householdId: householdId,
              ownerUserId: userB,
            ),
          ],
          holdings: const [
            PortfolioHolding(
              id: 'h_a',
              symbol: 'BBCA.JK',
              name: 'Bank BCA',
              assetClass: PortfolioAssetClass.idxStocks,
              broker: 'Stockbit',
              currency: Currency.idr,
              quantity: 1000,
              avgCostNative: 9000,
              currentPriceNative: 10000,
              tradeFxRate: 1,
              updatedAt: nowTs,
              householdId: householdId,
              ownerUserId: userA,
            ),
            PortfolioHolding(
              id: 'h_b',
              symbol: 'VOO',
              name: 'Vanguard S&P 500',
              assetClass: PortfolioAssetClass.usGlobal,
              broker: 'Pluang',
              currency: Currency.usd,
              quantity: 2,
              avgCostNative: 500,
              currentPriceNative: 550,
              tradeFxRate: 15500,
              updatedAt: nowTs,
              householdId: householdId,
              ownerUserId: userB,
            ),
          ],
        );

        final compA = NaivesLedgerEngine.compute(
          snapshot: snap,
          periodYm: periodYm,
          lens: HouseholdLens.me,
          currentUserId: userA,
        );
        final compB = NaivesLedgerEngine.compute(
          snapshot: snap,
          periodYm: periodYm,
          lens: HouseholdLens.partner,
          currentUserId: userA,
        );
        final compHH = NaivesLedgerEngine.compute(
          snapshot: snap,
          periodYm: periodYm,
          lens: HouseholdLens.household,
          currentUserId: userA,
        );

        expect(compHH.eliminatedSpouseTransferIdr, totalSpouseTransfers);
        // Only the external bank fee Rp 2.500 survives in Household expenses.
        expect(compHH.totalExpenseIdr, biFastFee);
        expect(
          compA.incomeIdr + compB.incomeIdr - totalSpouseTransfers,
          compHH.incomeIdr,
        );
        expect(
          compA.totalExpenseIdr + compB.totalExpenseIdr - totalSpouseTransfers,
          compHH.totalExpenseIdr,
        );
        expect(compA.surplusIdr + compB.surplusIdr, compHH.surplusIdr);
        expect(
          compA.portfolioTotalIdr + compB.portfolioTotalIdr,
          compHH.portfolioTotalIdr,
        );
        expect(
          compA.investableNetWorthIdr + compB.investableNetWorthIdr,
          compHH.investableNetWorthIdr,
        );
      },
    );

    test('Drift SQLite v4 persists TxType.spouseTransfer and upgrades legacy CHECK constraints',
        () async {
      final repo = NaivesRepository(
        executorOverride: NativeDatabase.memory(),
        clock: WibClock(nowUtc: () => DateTime.utc(2026, 12, 15, 3, 0)),
      );
      await repo.init();
      await repo.loadOrSeed(includeDemoData: true);

      const spouseTx = LedgerTransaction(
        id: 'tx_spouse_persist_1',
        txDate: '2026-12-15',
        txType: TxType.spouseTransfer,
        accountId: 'mandiri',
        toAccountId: 'krom',
        amountIdr: 2500000,
        feeIdr: 0,
        categoryId: 'transfer',
        merchant: 'Spouse Transfer',
        createdAt: nowTs,
        updatedAt: nowTs,
      );
      await repo.upsertTransaction(spouseTx);
      final snap = (await repo.loadSnapshot())!;
      final saved = snap.transactions.firstWhere(
        (t) => t.id == 'tx_spouse_persist_1',
      );
      expect(saved.txType, TxType.spouseTransfer);
      expect(saved.amountIdr, 2500000);
      await repo.close();

      // Also verify upgrading an older v4A/v4B DB whose CHECK constraint lacked 'spouse_transfer'.
      final tmpDir = await Directory.systemTemp.createTemp('naives_4c_chk_');
      try {
        final dbPath = '${tmpDir.path}/legacy_4a.db';
        final raw = sqlite.sqlite3.open(dbPath);
        raw.execute('''
          CREATE TABLE accounts (
            id TEXT PRIMARY KEY, name TEXT NOT NULL, institution TEXT NOT NULL,
            account_type TEXT NOT NULL, currency TEXT NOT NULL DEFAULT 'IDR',
            opening_balance_idr INTEGER NOT NULL DEFAULT 0,
            opening_balance_date TEXT NOT NULL DEFAULT '2026-12-01',
            credit_limit_idr INTEGER, statement_day INTEGER, due_day INTEGER,
            default_funding_account_id TEXT, owner_scope TEXT NOT NULL DEFAULT 'personal',
            last_reconciled_at TEXT, last_reconciled_balance_idr INTEGER,
            is_archived INTEGER NOT NULL DEFAULT 0, sort_order INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
            household_id TEXT, owner_user_id TEXT,
            visibility TEXT NOT NULL DEFAULT 'shared',
            updated_at_ms INTEGER NOT NULL DEFAULT 0, deleted_at_ms INTEGER
          );
          CREATE TABLE categories (
            id TEXT PRIMARY KEY, name TEXT NOT NULL, emoticon TEXT NOT NULL,
            category_group TEXT NOT NULL, monthly_budget_idr INTEGER, regex_pattern TEXT,
            is_core_living INTEGER NOT NULL DEFAULT 1, sort_order INTEGER NOT NULL DEFAULT 0,
            is_archived INTEGER NOT NULL DEFAULT 0,
            household_id TEXT, owner_user_id TEXT,
            visibility TEXT NOT NULL DEFAULT 'shared',
            updated_at_ms INTEGER NOT NULL DEFAULT 0, deleted_at_ms INTEGER
          );
          CREATE TABLE cicilan_plans (
            id TEXT PRIMARY KEY, cc_account_id TEXT NOT NULL, title TEXT NOT NULL,
            category_id TEXT NOT NULL, principal_idr INTEGER NOT NULL,
            total_months INTEGER NOT NULL, paid_months INTEGER NOT NULL DEFAULT 0,
            monthly_idr INTEGER NOT NULL, remainder_idr INTEGER NOT NULL DEFAULT 0,
            admin_fee_idr INTEGER NOT NULL DEFAULT 0, start_date TEXT NOT NULL,
            next_due_date TEXT NOT NULL, is_paid_off INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
            household_id TEXT, owner_user_id TEXT,
            visibility TEXT NOT NULL DEFAULT 'shared',
            updated_at_ms INTEGER NOT NULL DEFAULT 0, deleted_at_ms INTEGER
          );
          CREATE TABLE transactions (
            id TEXT PRIMARY KEY, tx_date TEXT NOT NULL,
            tx_type TEXT NOT NULL CHECK (tx_type IN ('expense','income','transfer','cc_payment','investment_funding','rdn_withdrawal','dividend','p2p_yield','installment_bill','reconciliation_adj')),
            account_id TEXT NOT NULL, to_account_id TEXT, amount_idr INTEGER NOT NULL,
            fee_idr INTEGER NOT NULL DEFAULT 0, category_id TEXT NOT NULL,
            merchant TEXT NOT NULL, note TEXT DEFAULT '', ref_no TEXT,
            source TEXT NOT NULL DEFAULT 'manual', source_hash TEXT,
            linked_cicilan_id TEXT, installment_no INTEGER,
            owner_scope TEXT NOT NULL DEFAULT 'personal',
            is_untraced INTEGER NOT NULL DEFAULT 0, is_reconciled INTEGER NOT NULL DEFAULT 0,
            is_locked INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
            household_id TEXT, owner_user_id TEXT,
            visibility TEXT NOT NULL DEFAULT 'shared',
            updated_at_ms INTEGER NOT NULL DEFAULT 0, deleted_at_ms INTEGER
          );
          CREATE TABLE transaction_splits (
            id TEXT PRIMARY KEY, transaction_id TEXT NOT NULL, account_id TEXT NOT NULL,
            amount_idr INTEGER NOT NULL, household_id TEXT, owner_user_id TEXT,
            visibility TEXT NOT NULL DEFAULT 'shared',
            updated_at_ms INTEGER NOT NULL DEFAULT 0, deleted_at_ms INTEGER
          );
          CREATE TABLE pending_ops (
            op_id TEXT PRIMARY KEY, entity_table TEXT NOT NULL, entity_id TEXT NOT NULL,
            op_type TEXT NOT NULL, payload_json TEXT NOT NULL,
            household_id TEXT, owner_user_id TEXT,
            updated_at_ms INTEGER NOT NULL, created_at_ms INTEGER NOT NULL,
            retry_count INTEGER NOT NULL DEFAULT 0, last_error TEXT,
            status TEXT NOT NULL DEFAULT 'pending'
          );
        ''');
        raw.execute(
          "INSERT INTO accounts VALUES ('a1','BCA','BCA','bank','IDR',1000000,'2026-12-01',NULL,NULL,NULL,NULL,'personal',NULL,NULL,0,0,'$nowTs','$nowTs',NULL,NULL,'shared',1000,NULL)",
        );
        raw.execute(
          "INSERT INTO accounts VALUES ('a2','Mandiri','Mandiri','bank','IDR',1000000,'2026-12-01',NULL,NULL,NULL,NULL,'personal',NULL,NULL,0,1,'$nowTs','$nowTs',NULL,NULL,'shared',1000,NULL)",
        );
        raw.execute(
          "INSERT INTO categories VALUES ('transfer','Transfer','🔁','transfer',NULL,NULL,0,0,0,NULL,NULL,'shared',1000,NULL)",
        );
        raw.execute('PRAGMA user_version = 4');
        raw.close();

        final upgraded = NaivesRepository(dbPathOverride: dbPath);
        await upgraded.init();
        final ddlRows = await upgraded.rawQuery(
          "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'transactions'",
        );
        expect(ddlRows.single['sql'] as String, contains("'spouse_transfer'"));

        // Inserting spouse_transfer via repository must now succeed on upgraded DB!
        await upgraded.upsertTransaction(
          const LedgerTransaction(
            id: 't_up',
            txDate: '2026-12-15',
            txType: TxType.spouseTransfer,
            accountId: 'a1',
            toAccountId: 'a2',
            amountIdr: 500000,
            feeIdr: 0,
            categoryId: 'transfer',
            merchant: 'Allowance',
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        );
        final rows = await upgraded.rawQuery(
          "SELECT tx_type FROM transactions WHERE id = 't_up'",
        );
        expect(rows.single['tx_type'], 'spouse_transfer');
        await upgraded.close();
      } finally {
        await tmpDir.delete(recursive: true);
      }
    });
  });

  group('Sub-Phase 4C — iPhone 16 Safari PWA Configuration & Widgets', () {
    test('detectIosSafariBrowserMode identifies iPhone Safari browser mode accurately',
        () {
      const iphoneSafariUa =
          'Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Mobile/15E148 Safari/604.1';
      const iphoneChromeUa =
          'Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/131.0.0.0 Mobile/15E148 Safari/604.1';
      const androidChromeUa =
          'Mozilla/5.0 (Linux; Android 16; Xiaomi 15T) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
      const macSafariUa =
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15';

      expect(
        detectIosSafariBrowserMode(
          userAgent: iphoneSafariUa,
          navigatorStandalone: false,
          displayModeStandalone: false,
        ),
        isTrue,
      );
      // Already installed as standalone PWA on Home Screen -> hide banner.
      expect(
        detectIosSafariBrowserMode(
          userAgent: iphoneSafariUa,
          navigatorStandalone: true,
          displayModeStandalone: false,
        ),
        isFalse,
      );
      expect(
        detectIosSafariBrowserMode(
          userAgent: iphoneSafariUa,
          navigatorStandalone: false,
          displayModeStandalone: true,
        ),
        isFalse,
      );
      // Non-Safari / non-iOS browsers -> hide banner.
      expect(
        detectIosSafariBrowserMode(
          userAgent: iphoneChromeUa,
          navigatorStandalone: false,
          displayModeStandalone: false,
        ),
        isFalse,
      );
      expect(
        detectIosSafariBrowserMode(
          userAgent: androidChromeUa,
          navigatorStandalone: false,
          displayModeStandalone: false,
        ),
        isFalse,
      );
      expect(
        detectIosSafariBrowserMode(
          userAgent: macSafariUa,
          navigatorStandalone: false,
          displayModeStandalone: false,
        ),
        isFalse,
      );
    });

    test('web/index.html, web/manifest.json, web/_headers, and mascot PNG icons meet v5.5.0 iPhone 16 fullscreen PWA spec',
        () {
      final indexHtml = File('web/index.html').readAsStringSync();
      expect(indexHtml, contains('name="apple-mobile-web-app-capable" content="yes"'));
      expect(
        indexHtml,
        contains(
          'name="apple-mobile-web-app-status-bar-style" content="black-translucent"',
        ),
      );
      expect(indexHtml, contains('viewport-fit=cover'));
      expect(indexHtml, contains('rel="apple-touch-icon"'));
      expect(indexHtml, contains('icons/apple-touch-icon.png'));
      expect(indexHtml, contains('font-size: 16px !important'));
      expect(indexHtml, contains('__naivesSetWebTheme'));
      expect(indexHtml, contains('__naivesIosSafeAreaInsets'));
      expect(indexHtml, contains('id="ios-status-bar-tint"'));
      expect(indexHtml, contains('height: 100vh'));
      expect(indexHtml, isNot(contains('height: 100dvh;')));

      final manifest =
          jsonDecode(File('web/manifest.json').readAsStringSync())
              as Map<String, dynamic>;
      expect(manifest['name'], 'naives accountant');
      expect(manifest['display'], 'standalone');
      expect(manifest['start_url'], '/');
      expect(manifest['scope'], '/');
      expect(manifest['background_color'], '#15181E');
      expect(manifest['theme_color'], '#15181E');

      final headers = File('web/_headers').readAsStringSync();
      expect(headers, contains('Cache-Control: no-cache, no-store, must-revalidate'));
      expect(headers, contains('/index.html'));
      expect(headers, contains('/main.dart.js'));
      expect(headers, contains('/version.json'));

      for (final iconPath in const [
        'web/icons/apple-touch-icon.png',
        'web/icons/Icon-192.png',
        'web/icons/Icon-512.png',
        'web/icons/Icon-maskable-192.png',
        'web/icons/Icon-maskable-512.png',
        'web/favicon.png',
      ]) {
        final f = File(iconPath);
        expect(f.existsSync(), isTrue, reason: 'Missing $iconPath');
        final bytes = f.readAsBytesSync();
        expect(bytes.length, greaterThan(500));
        // Verify PNG magic signature: 89 50 4E 47
        expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      }

      // Theme enforces >= 16px bodyLarge input font size to prevent iOS Safari zoom.
      final theme = NaivesTheme.build(NaivesColors.sumiDark);
      expect(theme.textTheme.bodyLarge?.fontSize, greaterThanOrEqualTo(16.0));
    });

    testWidgets(
      'HouseholdLensSwitcher and IosPwaInstallHint render cleanly at 390x844 with 1.15x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        HouseholdLens current = HouseholdLens.household;

        await tester.pumpWidget(
          MaterialApp(
            theme: NaivesTheme.build(NaivesColors.sumiDark),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                textScaler: TextScaler.linear(1.15),
              ),
              child: Scaffold(
                body: StatefulBuilder(
                  builder: (ctx, setState) => Padding(
                    padding: const EdgeInsets.all(15),
                    child: Column(
                      children: [
                        const IosPwaInstallHint(forceShowForTest: true),
                        HouseholdLensSwitcher(
                          activeLens: current,
                          onChanged: (next) => setState(() => current = next),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        expect(find.text('Install on iPhone'), findsOneWidget);
        expect(find.text('Me'), findsOneWidget);
        expect(find.text('Partner'), findsOneWidget);
        expect(find.text('Household'), findsOneWidget);

        // Switch lenses and verify callback fires.
        await tester.tap(find.byKey(const ValueKey('lens_me')));
        await tester.pumpAndSettle();
        expect(current, HouseholdLens.me);

        await tester.tap(find.byKey(const ValueKey('lens_partner')));
        await tester.pumpAndSettle();
        expect(current, HouseholdLens.partner);

        // Dismiss iPhone install hint banner.
        await tester.tap(find.byKey(const ValueKey('ios_pwa_install_hint_dismiss')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('ios_pwa_install_hint')), findsNothing);
      },
    );
  });
}
