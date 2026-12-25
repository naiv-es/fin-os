import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/daily_mastery_engine.dart';
import 'package:fin_os/domain/idr_formatters.dart';
import 'package:fin_os/domain/ledger_engine.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/seed_data.dart';
import 'package:fin_os/domain/sync_rules.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/screens/overview_tab.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:fin_os/presentation/theme/naives_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 20, 5, 0, 0),
  );
  const nowTs = '2026-12-20T12:00:00+07:00';

  group('v5.5 Overview Domain Audit & Logic Fixes', () {
    test('evaluateOverviewHealth avoids fake D pre-payday and gives truthful reasons', () {
      final cats = NaivesSeedData.defaultCategories();
      final baseSnap = NaivesLedgerSnapshot(
        settings: const NaivesSettings(usdIdr: 16000),
        accounts: const [
          Account(
            id: 'bca',
            name: 'BCA',
            institution: 'BCA',
            accountType: AccountType.bank,
            openingBalanceIdr: 10000000,
            openingBalanceDate: '2026-12-01',
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        ],
        categories: cats,
        cicilanPlans: const [],
        transactions: const [
          LedgerTransaction(
            id: 't1',
            txDate: '2026-12-05',
            txType: TxType.expense,
            accountId: 'bca',
            amountIdr: 500000,
            categoryId: 'meals',
            merchant: 'Lunch',
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        ],
        recurringRules: const [],
        holdings: const [],
        activities: const [],
        reconciliationLogs: const [],
        monthlyClosings: const [],
        pendingCaptures: const [],
      );

      final prePaydayComp = NaivesLedgerEngine.compute(
        snapshot: baseSnap,
        periodYm: '2026-12',
      );
      final prePaydayHealth = DailyMasteryEngine.evaluateOverviewHealth(
        computed: prePaydayComp,
        actorName: 'Vian',
        isBudgetOverPace: false,
        formatCompactRp: IdrFormatters.formatCompactRp,
        formatBpsPercent: IdrFormatters.formatBpsPercent,
      );
      expect(prePaydayHealth.gradeGlyph, '•');
      expect(prePaydayHealth.isAlert, isFalse);
      expect(prePaydayHealth.headline, contains('Awaiting income'));
      expect(prePaydayHealth.headline, isNot(contains('Flip')));
      expect(prePaydayHealth.headline, isNot(contains('CC util')));

      // With income & deficit (still low CC util and 0 Flip), alert cites Deficit accurately.
      final deficitSnap = baseSnap.copyWith(
        transactions: [
          ...baseSnap.transactions,
          const LedgerTransaction(
            id: 'inc1',
            txDate: '2026-12-01',
            txType: TxType.income,
            accountId: 'bca',
            amountIdr: 200000,
            categoryId: 'salary',
            merchant: 'Side Gig',
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        ],
      );
      final deficitComp = NaivesLedgerEngine.compute(
        snapshot: deficitSnap,
        periodYm: '2026-12',
      );
      final deficitHealth = DailyMasteryEngine.evaluateOverviewHealth(
        computed: deficitComp,
        actorName: 'Vian',
        isBudgetOverPace: false,
        formatCompactRp: IdrFormatters.formatCompactRp,
        formatBpsPercent: IdrFormatters.formatBpsPercent,
      );
      expect(deficitHealth.isAlert, isTrue);
      expect(deficitHealth.headline, contains('Deficit'));
      expect(deficitHealth.headline, isNot(contains('Flip')));
    });

    test('computeSafeToSpend honors optional monthlyBudgetCapIdr', () {
      final snap = NaivesLedgerSnapshot(
        settings: const NaivesSettings(usdIdr: 16000),
        accounts: const [
          Account(
            id: 'bca',
            name: 'BCA',
            institution: 'BCA',
            accountType: AccountType.bank,
            openingBalanceIdr: 60000000,
            openingBalanceDate: '2026-12-01',
            isInCashPool: true,
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        ],
        categories: NaivesSeedData.defaultCategories(),
        cicilanPlans: const [],
        transactions: const [
          LedgerTransaction(
            id: 'exp1',
            txDate: '2026-12-05',
            txType: TxType.expense,
            accountId: 'bca',
            amountIdr: 1000000,
            categoryId: 'meals',
            merchant: 'Food',
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        ],
        recurringRules: const [],
        holdings: const [],
        activities: const [],
        reconciliationLogs: const [],
        monthlyClosings: const [],
        pendingCaptures: const [],
      );
      final comp = NaivesLedgerEngine.compute(
        snapshot: snap,
        periodYm: '2026-12',
      );
      final uncapped = DailyMasteryEngine.computeSafeToSpend(
        computed: comp,
        rules: const [],
        loans: const [],
        goals: const [],
        transactions: snap.transactions,
        periodYm: '2026-12',
        todayIso: '2026-12-20', // 12 days left incl. Dec 20
      );
      final capped = DailyMasteryEngine.computeSafeToSpend(
        computed: comp,
        rules: const [],
        loans: const [],
        goals: const [],
        transactions: snap.transactions,
        periodYm: '2026-12',
        todayIso: '2026-12-20',
        monthlyBudgetCapIdr: 3400000, // 2.4M remaining / 12d = 200k/d
      );
      expect(uncapped.isBudgetCapped, isFalse);
      expect(capped.isBudgetCapped, isTrue);
      expect(capped.safeToSpendTodayIdr, 200000);
      expect(capped.budgetCapRemainingIdr, 2400000);
    });

    test('computeCashflowHistory and computeNetWorthTrend stay populated and lens-consistent', () {
      const userA = 'u_a';
      const userB = 'u_b';
      final snap = NaivesLedgerSnapshot(
        settings: const NaivesSettings(usdIdr: 16000, ownerUserId: userA),
        accounts: const [
          Account(
            id: 'a1',
            name: 'Vian Bank',
            institution: 'BCA',
            accountType: AccountType.bank,
            openingBalanceIdr: 5000000,
            openingBalanceDate: '2026-07-01',
            createdAt: nowTs,
            updatedAt: nowTs,
            ownerUserId: userA,
          ),
          Account(
            id: 'b1',
            name: 'Shella Bank',
            institution: 'Mandiri',
            accountType: AccountType.bank,
            openingBalanceIdr: 90000000,
            openingBalanceDate: '2026-07-01',
            createdAt: nowTs,
            updatedAt: nowTs,
            ownerUserId: userB,
          ),
        ],
        categories: NaivesSeedData.defaultCategories(),
        cicilanPlans: const [],
        transactions: const [
          LedgerTransaction(
            id: 'oct_inc',
            txDate: '2026-10-05',
            txType: TxType.income,
            accountId: 'a1',
            amountIdr: 10000000,
            categoryId: 'salary',
            merchant: 'Salary Oct',
            createdAt: nowTs,
            updatedAt: nowTs,
            ownerUserId: userA,
          ),
          LedgerTransaction(
            id: 'dec_inc',
            txDate: '2026-12-05',
            txType: TxType.income,
            accountId: 'a1',
            amountIdr: 12000000,
            categoryId: 'salary',
            merchant: 'Salary Dec',
            createdAt: nowTs,
            updatedAt: nowTs,
            ownerUserId: userA,
          ),
        ],
        recurringRules: const [],
        holdings: const [],
        activities: const [],
        reconciliationLogs: const [],
        monthlyClosings: const [
          MonthlyClosing(
            periodYm: '2026-11',
            closedAt: nowTs,
            closingUsdIdr: 16000,
            liquidCashIdr: 105000000,
            shortTermDebtIdr: 0,
            portfolioIdr: 0,
            incomeIdr: 10000000,
            coreExpenseIdr: 0,
            familySupportIdr: 0,
            investedIdr: 0,
            investableNetWorthIdr: 105000000, // Household closing!
            savingsRateBps: 10000,
            tracingAccuracyBps: 10000,
            runwayMonthsX10: 120,
            grade: 'A',
          ),
        ],
        pendingCaptures: const [],
      );

      final historyA = NaivesLedgerEngine.computeCashflowHistory(
        snapshot: snap,
        selectedYm: '2026-12',
        lens: HouseholdLens.me,
        currentUserId: userA,
      );
      expect(historyA.length, 6);
      expect(historyA.firstWhere((p) => p.periodYm == '2026-10').incomeIdr, 10000000);
      expect(historyA.last.periodYm, '2026-12');
      expect(historyA.last.incomeIdr, 12000000);

      final compA = NaivesLedgerEngine.compute(
        snapshot: snap,
        periodYm: '2026-12',
        lens: HouseholdLens.me,
        currentUserId: userA,
      );
      final trendA = NaivesLedgerEngine.computeNetWorthTrend(
        snapshot: snap,
        current: compA,
        fullFamilyMode: false,
        todayIso: '2026-12-20',
        currentUserId: userA,
      );
      // Personal lens trend must NOT pull the 105M Household closing!
      expect(trendA.every((pt) => pt.valueIdr < 50000000), isTrue);
      expect(trendA.last.valueIdr, compA.investableNetWorthIdr);
    });
  });

  group('v5.5 Overview Widget QA (Family Mode, Drill-down, Gate 5)', () {
    testWidgets('Family mode KPI strip shows Invest + Fixed & All Debt without contradictory Excl. Fixed label', (tester) async {
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      final store = NaivesStore(
        repository: repo,
        notifications: NaivesNotificationService(
          clock: fixedClock,
          enabledForPlatform: false,
        ),
        clock: fixedClock,
      );
      await store.init(includeDemoData: true, startWithSplash: false);
      store.setShowFullFamilyNetWorth(true);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        await store.repository.close();
        store.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: NaivesTheme.build(NaivesColors.sumiDark),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              textScaler: TextScaler.linear(1.15),
              disableAnimations: true,
            ),
            child: Scaffold(
              body: OverviewTab(
                store: store,
                onToast: (msg, {onUndo}) {},
                onOpenQuickRecord: ({
                  presetType = TxType.expense,
                  targetCcId,
                }) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('TOTAL FAMILY NET WORTH'), findsOneWidget);
      expect(find.text('Invest + Fixed'), findsOneWidget);
      expect(find.text('All Debt'), findsOneWidget);
      expect(find.textContaining('Excl. Fixed'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('v5.5.1 Forensic Attribution, Archived Ghost Elimination & Cash-Overview Sync', () {
    test(
      'Shella expenses logged on Vian legacy accounts are reported strictly under Shella (never Vian) and sum cleanly to Household',
      () {
        const vianId = 'user-vian';
        const shellaId = 'user-shella';
        final snap = NaivesLedgerSnapshot(
          settings: const NaivesSettings(usdIdr: 16200, ownerUserId: vianId),
          accounts: const [
            Account(
              id: 'krom',
              name: 'Krom Tabungan Utama',
              institution: 'Krom Bank',
              accountType: AccountType.bank,
              openingBalanceIdr: 10000000,
              openingBalanceDate: '2026-12-01',
              isInCashPool: true,
              createdAt: nowTs,
              updatedAt: nowTs,
              ownerUserId: vianId,
            ),
            Account(
              id: 'gopay',
              name: 'GoPay',
              institution: 'GoPay',
              accountType: AccountType.ewallet,
              openingBalanceIdr: 1000000,
              openingBalanceDate: '2026-12-01',
              isInCashPool: true,
              createdAt: nowTs,
              updatedAt: nowTs,
              ownerUserId: vianId,
            ),
          ],
          categories: NaivesSeedData.defaultCategories(),
          cicilanPlans: const [],
          transactions: const [
            LedgerTransaction(
              id: 'tx_s_1',
              txDate: '2026-12-25',
              txType: TxType.expense,
              accountId: 'krom',
              amountIdr: 115653,
              categoryId: 'mobility',
              merchant: 'oli papio',
              createdAt: nowTs,
              updatedAt: nowTs,
              ownerUserId: shellaId,
              createdByUserId: shellaId,
              createdByName: 'Shella',
            ),
            LedgerTransaction(
              id: 'tx_s_2',
              txDate: '2026-12-25',
              txType: TxType.expense,
              accountId: 'krom',
              amountIdr: 475000,
              categoryId: 'telco',
              merchant: 'listrik',
              createdAt: nowTs,
              updatedAt: nowTs,
              ownerUserId: shellaId,
              createdByUserId: shellaId,
              createdByName: 'Shella',
            ),
            LedgerTransaction(
              id: 'tx_s_3',
              txDate: '2026-12-25',
              txType: TxType.expense,
              accountId: 'krom',
              amountIdr: 66000,
              categoryId: 'meals',
              merchant: 'beef slice',
              createdAt: nowTs,
              updatedAt: nowTs,
              ownerUserId: shellaId,
              createdByUserId: shellaId,
              createdByName: 'Shella',
            ),
            LedgerTransaction(
              id: 'tx_s_4',
              txDate: '2026-12-25',
              txType: TxType.expense,
              accountId: 'gopay',
              amountIdr: 50250,
              categoryId: 'family',
              merchant: 'tokped',
              createdAt: nowTs,
              updatedAt: nowTs,
              ownerUserId: shellaId,
              createdByUserId: shellaId,
              createdByName: 'Shella',
            ),
            LedgerTransaction(
              id: 'tx_v_1',
              txDate: '2026-12-25',
              txType: TxType.expense,
              accountId: 'krom',
              amountIdr: 35000,
              categoryId: 'coffee',
              merchant: 'Vian Kopi',
              createdAt: nowTs,
              updatedAt: nowTs,
              ownerUserId: vianId,
              createdByUserId: vianId,
              createdByName: 'Vian',
            ),
          ],
          recurringRules: const [],
          holdings: const [],
          activities: const [],
          reconciliationLogs: const [],
          monthlyClosings: const [],
          pendingCaptures: const [],
        );

        final vianComp = NaivesLedgerEngine.compute(
          snapshot: snap,
          periodYm: '2026-12',
          lens: HouseholdLens.me,
          currentUserId: vianId,
        );
        final shellaComp = NaivesLedgerEngine.compute(
          snapshot: snap,
          periodYm: '2026-12',
          lens: HouseholdLens.partner,
          currentUserId: vianId,
        );
        final hhComp = NaivesLedgerEngine.compute(
          snapshot: snap,
          periodYm: '2026-12',
          lens: HouseholdLens.household,
          currentUserId: vianId,
        );

        // Shella's 4 logged expenses (706,903 total: 656,653 core + 50,250 family) belong ONLY to Shella!
        expect(shellaComp.coreExpenseIdr, 115653 + 475000 + 66000);
        expect(shellaComp.familySupportIdr, 50250);
        expect(shellaComp.totalExpenseIdr, 706903);

        // Vian's Overview counts ONLY Vian's own 35,000 coffee (ZERO of Shella's spending!).
        expect(vianComp.coreExpenseIdr, 35000);
        expect(vianComp.totalExpenseIdr, 35000);

        // Exact consolidation invariant: Vian + Shella == Household
        expect(vianComp.totalExpenseIdr + shellaComp.totalExpenseIdr, hhComp.totalExpenseIdr);
        expect(hhComp.totalExpenseIdr, 741903);

        // Cash Ledger filter matches Overview partition 100% (zero cross-bleed).
        final accMap = {for (final a in snap.accounts) a.id: a};
        final vianVisibleAccIds = {
          for (final a in NaivesLedgerEngine.filterAccountsForLens(
            accounts: snap.accounts,
            lens: HouseholdLens.me,
            currentUserId: vianId,
          ))
            a.id,
        };
        final vianLedger = NaivesLedgerEngine.filterTransactionsForLens(
          transactions: snap.transactions,
          visibleAccountIds: vianVisibleAccIds,
          lens: HouseholdLens.me,
          currentUserId: vianId,
          accountById: accMap,
        );
        final shellaLedger = NaivesLedgerEngine.filterTransactionsForLens(
          transactions: snap.transactions,
          visibleAccountIds: const {},
          lens: HouseholdLens.partner,
          currentUserId: vianId,
          accountById: accMap,
        );
        expect(vianLedger.map((t) => t.id).toList(), ['tx_v_1']);
        expect(
          shellaLedger.map((t) => t.id).toSet(),
          {'tx_s_1', 'tx_s_2', 'tx_s_3', 'tx_s_4'},
        );
      },
    );

    test('Archived credit card never injects ghost Short-Term Bills into Cash Pool or Investable Net Worth', () {
      const shellaId = 'user-shella';
      final snap = NaivesLedgerSnapshot(
        settings: const NaivesSettings(usdIdr: 16200, ownerUserId: shellaId),
        accounts: const [
          Account(
            id: 'cc_archived',
            name: 'Old Archived CC',
            institution: 'BRI',
            accountType: AccountType.cc,
            openingBalanceIdr: 962500,
            openingBalanceDate: '2026-12-01',
            creditLimitIdr: 10000000,
            isArchived: true,
            createdAt: nowTs,
            updatedAt: nowTs,
            ownerUserId: shellaId,
          ),
        ],
        categories: NaivesSeedData.defaultCategories(),
        cicilanPlans: const [],
        transactions: const [],
        recurringRules: const [],
        holdings: const [],
        activities: const [],
        reconciliationLogs: const [],
        monthlyClosings: const [],
        pendingCaptures: const [],
      );

      final comp = NaivesLedgerEngine.compute(
        snapshot: snap,
        periodYm: '2026-12',
        lens: HouseholdLens.me,
        currentUserId: shellaId,
      );
      // Historical balance still accessible in positions for unarchive preview...
      expect(comp.positions['cc_archived']?.balanceIdr, 962500);
      // ...but live Short-Term Bills & Net Free Spend Pool are 0 (no ghost -Rp 962.500!).
      expect(comp.shortTermDebtIdr, 0);
      expect(comp.netFreePoolCashIdr, 0);
      expect(comp.investableNetWorthIdr, 0);
    });

    test('Second spouse with 0 own accounts auto-provisions personal Main Cash Pool', () async {
      const vianId = 'user-vian';
      const shellaId = 'user-shella';
      const hhId = 'hh-1';
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      await repo.init();
      final seeded = await repo.loadOrSeed(includeDemoData: false);
      // Simulate Vian having adopted all household default accounts first; Shella has 0 own accounts.
      for (final a in seeded.accounts) {
        await repo.upsertAccount(
          a.copyWith(householdId: hhId, ownerUserId: vianId),
        );
      }
      final store = NaivesStore(
        repository: repo,
        notifications: NaivesNotificationService(
          clock: fixedClock,
          enabledForPlatform: false,
        ),
        clock: fixedClock,
        identityOverride: HouseholdIdentity.shellaWeb,
      );
      await store.init(includeDemoData: false, startWithSplash: false);
      await store.repository.saveSettings(
        store.settings.copyWith(
          ownerUserId: shellaId,
          householdId: hhId,
          actorDisplayName: 'Shella',
        ),
      );
      await store.reload();

      expect(store.writableAccounts, isEmpty);
      final createdPool = await store.ensureOwnCashPoolIfNeeded();
      expect(createdPool, isNotNull);
      expect(createdPool!.isPoolMaster, isTrue);
      expect(createdPool.ownerUserId, shellaId);
      expect(store.writableAccounts.any((a) => a.id == createdPool.id), isTrue);

      await store.repository.close();
      store.dispose();
    });
  });
}
