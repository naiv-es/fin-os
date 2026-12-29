import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_ocr_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/daily_mastery_engine.dart';
import 'package:fin_os/domain/idr_formatters.dart';
import 'package:fin_os/domain/ledger_engine.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/screens/cash_tab.dart';
import 'package:fin_os/presentation/screens/overview_tab.dart';
import 'package:fin_os/presentation/screens/quick_record_sheet.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:fin_os/presentation/theme/naives_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

const _v59Ts = '2026-12-29T09:00:00+07:00';

Account _cc({
  String id = 'cc_bri',
  String name = 'KK BRI',
  int openingBalanceIdr = 0,
  String openingBalanceDate = '2026-12-01',
  int creditLimitIdr = 20000000,
  int? statementDay = 18,
  int? dueDay = 5,
}) {
  return Account(
    id: id,
    name: name,
    institution: 'Bank BRI',
    accountType: AccountType.cc,
    openingBalanceIdr: openingBalanceIdr,
    openingBalanceDate: openingBalanceDate,
    creditLimitIdr: creditLimitIdr,
    statementDay: statementDay,
    dueDay: dueDay,
    defaultFundingAccountId: 'bca',
    createdAt: _v59Ts,
    updatedAt: _v59Ts,
  );
}

Account _bank({
  String id = 'bca',
  String name = 'BCA',
  int openingBalanceIdr = 10000000,
}) {
  return Account(
    id: id,
    name: name,
    institution: 'BCA',
    accountType: AccountType.bank,
    openingBalanceIdr: openingBalanceIdr,
    openingBalanceDate: '2026-11-01',
    isInCashPool: true,
    createdAt: _v59Ts,
    updatedAt: _v59Ts,
  );
}

CategoryItem _cat(
  String id,
  String name, {
  String emoticon = '🏷️',
  bool isEssential = true,
  bool isCoreLiving = true,
}) {
  return CategoryItem(
    id: id,
    name: name,
    emoticon: emoticon,
    categoryGroup: CategoryGroup.expense,
    isEssential: isEssential,
    isCoreLiving: isCoreLiving,
  );
}

NaivesLedgerSnapshot _snap({
  required List<Account> accounts,
  required List<CategoryItem> categories,
  required List<LedgerTransaction> transactions,
  List<CicilanPlan> cicilanPlans = const [],
  List<RecurringRule> recurringRules = const [],
  List<LoanPayable> loanPayables = const [],
  List<SavingsGoal> savingsGoals = const [],
}) {
  return NaivesLedgerSnapshot(
    settings: const NaivesSettings(usdIdr: 16200),
    accounts: accounts,
    categories: categories,
    transactions: transactions,
    cicilanPlans: cicilanPlans,
    holdings: const [],
    activities: const [],
    recurringRules: recurringRules,
    monthlyClosings: const [],
    pendingCaptures: const [],
    reconciliationLogs: const [],
    loanPayables: loanPayables,
    savingsGoals: savingsGoals,
  );
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 29, 2, 0, 0),
  );

  Future<NaivesStore> buildStore({bool demo = false}) async {
    final repo = NaivesRepository.inMemory(clock: fixedClock);
    final store = NaivesStore(
      repository: repo,
      notifications: NaivesNotificationService(
        clock: fixedClock,
        enabledForPlatform: false,
      ),
      clock: fixedClock,
    );
    await store.init(includeDemoData: demo, startWithSplash: false);
    return store;
  }

  Widget wrapThemed(
    Widget child, {
    required bool dark,
    double textScale = 1.15,
    Size size = const Size(390, 844),
  }) {
    return MaterialApp(
      theme: NaivesTheme.build(
        dark ? NaivesColors.sumiDark : NaivesColors.washiLight,
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: Scaffold(body: child),
      ),
    );
  }

  group('v5.9 #1 — Credit Card Billing-Cycle Engine', () {
    test('computeCcCycleDates handles cross-month, same-month, and Feb clamping', () {
      final cross = NaivesLedgerEngine.computeCcCycleDates(
        statementDay: 18,
        dueDay: 5,
        asOfDateIso: '2026-12-29',
      );
      expect(cross.lastStatementIso, '2026-12-18');
      expect(cross.nextStatementIso, '2027-01-18');
      expect(cross.currentDueIso, '2027-01-05');
      expect(cross.nextCycleDueIso, '2027-02-05');

      final same = NaivesLedgerEngine.computeCcCycleDates(
        statementDay: 5,
        dueDay: 25,
        asOfDateIso: '2026-12-12',
      );
      expect(same.lastStatementIso, '2026-12-05');
      expect(same.nextStatementIso, '2027-01-05');
      expect(same.currentDueIso, '2026-12-25');
      expect(same.nextCycleDueIso, '2027-01-25');

      final feb = NaivesLedgerEngine.computeCcCycleDates(
        statementDay: 31,
        dueDay: 15,
        asOfDateIso: '2026-03-10',
      );
      expect(feb.lastStatementIso, '2026-02-28');
      expect(feb.nextStatementIso, '2026-03-31');
      expect(feb.currentDueIso, '2026-03-15');
    });

    test('FIFO payment allocation separates billedDueIdr vs unbilledCycleIdr to Rp 0', () {
      final cats = [_cat('food', 'Food')];
      final accs = [_bank(), _cc(openingBalanceIdr: 500000)];
      final baseTxs = <LedgerTransaction>[
        const LedgerTransaction(
          id: 'pre_swipe',
          txDate: '2026-12-10',
          txType: TxType.expense,
          accountId: 'cc_bri',
          amountIdr: 1500000,
          categoryId: 'food',
          merchant: 'Pre Cutoff',
          createdAt: _v59Ts,
          updatedAt: _v59Ts,
        ),
        const LedgerTransaction(
          id: 'post_swipe',
          txDate: '2026-12-22',
          txType: TxType.expense,
          accountId: 'cc_bri',
          amountIdr: 800000,
          categoryId: 'food',
          merchant: 'Post Cutoff',
          createdAt: _v59Ts,
          updatedAt: _v59Ts,
        ),
      ];

      // Unpaid statement: billed = 500k + 1.5M = 2.0M, unbilled = 800k.
      final unpaid = NaivesLedgerEngine.compute(
        snapshot: _snap(accounts: accs, categories: cats, transactions: baseTxs),
        periodYm: '2026-12',
        asOfDateIso: '2026-12-29',
      );
      final uPos = unpaid.positions['cc_bri']!;
      expect(uPos.billedDueIdr, 2000000);
      expect(uPos.unbilledCycleIdr, 800000);
      expect(uPos.billedDueIdr + uPos.unbilledCycleIdr, uPos.statementDebtIdr);
      expect(uPos.currentDueDateIso, '2027-01-05');
      expect(uPos.nextStatementDateIso, '2027-01-18');
      expect(uPos.isStatementOverdue, isFalse);
      expect(uPos.daysUntilDue, 7);

      // Partial payment of 700k reduces billedDue only.
      final partial = NaivesLedgerEngine.compute(
        snapshot: _snap(
          accounts: accs,
          categories: cats,
          transactions: [
            ...baseTxs,
            const LedgerTransaction(
              id: 'pay_partial',
              txDate: '2026-12-25',
              txType: TxType.ccPayment,
              accountId: 'bca',
              toAccountId: 'cc_bri',
              amountIdr: 700000,
              categoryId: 'transfer',
              merchant: 'Pay CC Partial',
              createdAt: _v59Ts,
              updatedAt: _v59Ts,
            ),
          ],
        ),
        periodYm: '2026-12',
        asOfDateIso: '2026-12-29',
      );
      expect(partial.positions['cc_bri']!.billedDueIdr, 1300000);
      expect(partial.positions['cc_bri']!.unbilledCycleIdr, 800000);

      // Exact billed payment zeroes billedDue while preserving unbilledCycle.
      final paidExact = NaivesLedgerEngine.compute(
        snapshot: _snap(
          accounts: accs,
          categories: cats,
          transactions: [
            ...baseTxs,
            const LedgerTransaction(
              id: 'pay_exact',
              txDate: '2026-12-26',
              txType: TxType.ccPayment,
              accountId: 'bca',
              toAccountId: 'cc_bri',
              amountIdr: 2000000,
              categoryId: 'transfer',
              merchant: 'Pay CC Exact',
              createdAt: _v59Ts,
              updatedAt: _v59Ts,
            ),
          ],
        ),
        periodYm: '2026-12',
        asOfDateIso: '2026-12-29',
      );
      expect(paidExact.positions['cc_bri']!.billedDueIdr, 0);
      expect(paidExact.positions['cc_bri']!.unbilledCycleIdr, 800000);

      // Overpayment leaves billedDue = 0 and negative unbilledCycle.
      final overpaid = NaivesLedgerEngine.compute(
        snapshot: _snap(
          accounts: accs,
          categories: cats,
          transactions: [
            ...baseTxs,
            const LedgerTransaction(
              id: 'pay_over',
              txDate: '2026-12-27',
              txType: TxType.ccPayment,
              accountId: 'bca',
              toAccountId: 'cc_bri',
              amountIdr: 3100000,
              categoryId: 'transfer',
              merchant: 'Pay CC Over',
              createdAt: _v59Ts,
              updatedAt: _v59Ts,
            ),
          ],
        ),
        periodYm: '2026-12',
        asOfDateIso: '2026-12-29',
      );
      expect(overpaid.positions['cc_bri']!.billedDueIdr, 0);
      expect(overpaid.positions['cc_bri']!.unbilledCycleIdr, -300000);
      expect(overpaid.positions['cc_bri']!.statementDebtIdr, -300000);
    });

    test('Post-due onboarding guard prevents fake overdue; unpaid past due triggers alert without Safe-to-Spend double-count', () {
      final cats = [_cat('food', 'Food')];
      // Onboarded Dec 10 with stmt=18, due=5 (lastStmt=Nov 18, currentDue=Dec 5).
      final onboard = _snap(
        accounts: [
          _bank(openingBalanceIdr: 10000000),
          _cc(openingBalanceIdr: 1200000, openingBalanceDate: '2026-12-10'),
        ],
        categories: cats,
        transactions: const [],
      );
      final onDec12 = NaivesLedgerEngine.compute(
        snapshot: onboard,
        periodYm: '2026-12',
        asOfDateIso: '2026-12-12',
      );
      expect(onDec12.positions['cc_bri']!.billedDueIdr, 0);
      expect(onDec12.positions['cc_bri']!.unbilledCycleIdr, 1200000);
      expect(onDec12.positions['cc_bri']!.isStatementOverdue, isFalse);
      expect(onDec12.hasOverdueCc, isFalse);

      // On Dec 19, it rolls cleanly into billed due (due Jan 5, not overdue).
      final onDec19 = NaivesLedgerEngine.compute(
        snapshot: onboard,
        periodYm: '2026-12',
        asOfDateIso: '2026-12-19',
      );
      expect(onDec19.positions['cc_bri']!.billedDueIdr, 1200000);
      expect(onDec19.positions['cc_bri']!.isStatementOverdue, isFalse);

      // On Jan 8, unpaid statement is overdue -> alert + UpcomingBill + no double-count in SafeToSpend.
      final onJan8 = NaivesLedgerEngine.compute(
        snapshot: onboard,
        periodYm: '2027-01',
        asOfDateIso: '2027-01-08',
      );
      expect(onJan8.positions['cc_bri']!.isStatementOverdue, isTrue);
      expect(onJan8.positions['cc_bri']!.daysUntilDue, -3);
      expect(onJan8.hasOverdueCc, isTrue);

      final health = DailyMasteryEngine.evaluateOverviewHealth(
        computed: onJan8,
        actorName: 'Vian',
        isBudgetOverPace: false,
        formatCompactRp: IdrFormatters.formatCompactRp,
        formatBpsPercent: IdrFormatters.formatBpsPercent,
      );
      expect(health.isAlert, isTrue);
      expect(health.subtitle, contains('CC overdue'));

      final bills = DailyMasteryEngine.buildUpcomingBills(
        rules: const [],
        loans: const [],
        transactions: const [],
        periodYm: '2027-01',
        accounts: onboard.accounts,
        positions: onJan8.positions,
      );
      expect(bills.length, 1);
      expect(bills.first.isCreditCard, isTrue);
      expect(bills.first.isOverdue, isTrue);
      expect(bills.first.amountIdr, 1200000);

      final safe = DailyMasteryEngine.computeSafeToSpend(
        computed: onJan8,
        rules: const [],
        loans: const [],
        goals: const [],
        transactions: const [],
        periodYm: '2027-01',
        todayIso: '2027-01-08',
        accounts: onboard.accounts,
      );
      // CC debt is already deducted inside netFreePoolCashIdr (10M - 1.2M = 8.8M).
      expect(safe.upcomingUnpaidBillsIdr, 0);
      expect(safe.spendablePoolIdr, 8800000);
    });
  });

  group('v5.9 #3 — Multi-Category Splits Engine, Repo, & OCR', () {
    test('3-category split reconciles to Rp 0 across balance, core/family, 50/30/20, drift, trailing burn, and 6M history', () {
      final cats = [
        _cat('groceries', 'Groceries', isEssential: true, isCoreLiving: true),
        _cat('household', 'Household', isEssential: true, isCoreLiving: true),
        _cat('fun', 'Fun', isEssential: false, isCoreLiving: false),
      ];
      final accs = [_bank(openingBalanceIdr: 5000000)];
      final txs = <LedgerTransaction>[
        const LedgerTransaction(
          id: 'inc_1',
          txDate: '2026-12-01',
          txType: TxType.income,
          accountId: 'bca',
          amountIdr: 1000000,
          categoryId: 'groceries',
          merchant: 'Bonus',
          createdAt: _v59Ts,
          updatedAt: _v59Ts,
        ),
        const LedgerTransaction(
          id: 'hist_g',
          txDate: '2026-11-10',
          txType: TxType.expense,
          accountId: 'bca',
          amountIdr: 200000,
          categoryId: 'groceries',
          merchant: 'Nov Market',
          createdAt: _v59Ts,
          updatedAt: _v59Ts,
        ),
        const LedgerTransaction(
          id: 'split_dec',
          txDate: '2026-12-20',
          txType: TxType.expense,
          accountId: 'bca',
          amountIdr: 900000,
          categoryId: 'groceries',
          merchant: 'Supermarket Run',
          createdAt: _v59Ts,
          updatedAt: _v59Ts,
          splits: [
            TransactionSplit(
              id: 'sp1',
              transactionId: 'split_dec',
              accountId: 'bca',
              amountIdr: 500000,
              categoryId: 'groceries',
            ),
            TransactionSplit(
              id: 'sp2',
              transactionId: 'split_dec',
              accountId: 'bca',
              amountIdr: 250000,
              categoryId: 'household',
            ),
            TransactionSplit(
              id: 'sp3',
              transactionId: 'split_dec',
              accountId: 'bca',
              amountIdr: 150000,
              categoryId: 'fun',
            ),
          ],
        ),
      ];

      final comp = NaivesLedgerEngine.compute(
        snapshot: _snap(accounts: accs, categories: cats, transactions: txs),
        periodYm: '2026-12',
        asOfDateIso: '2026-12-29',
      );
      expect(comp.positions['bca']!.balanceIdr, 5000000 + 1000000 - 200000 - 900000);
      expect(comp.categorySpendIdr['groceries'], 500000);
      expect(comp.categorySpendIdr['household'], 250000);
      expect(comp.categorySpendIdr['fun'], 150000);
      expect(comp.coreExpenseIdr, 750000);
      expect(comp.familySupportIdr, 150000);
      expect(comp.totalExpenseIdr, 900000);

      final b50 = DailyMasteryEngine.compute503020(
        computed: comp,
        categories: cats,
        goals: const [],
      );
      expect(b50.needsIdr, 750000);
      expect(b50.wantsIdr, 150000);
      expect(b50.futureIdr, 100000);

      // Groceries jumped from 200k avg to 500k (+150%) -> drift callout triggers.
      expect(
        comp.momDriftCallouts.any((d) => d.categoryId == 'groceries'),
        isTrue,
      );

      // With no closed months, runway uses trailing 30d core burn (only groceries+household = 750k).
      // (Note: 2026-11-10 is > 29 days prior to 2026-12-20!)
      // Liquid = 4.9M / 750k = 6.5 mo -> runwayMonthsX10 == 65.
      expect(comp.runwayMonthsX10, 65);

      final history = NaivesLedgerEngine.computeCashflowHistory(
        snapshot: _snap(accounts: accs, categories: cats, transactions: txs),
        selectedYm: '2026-12',
        lens: HouseholdLens.household,
      );
      expect(history.last.expenseIdr, 900000);
    });

    test('deleteCategoryIfUnused protects split-only category & SQLite round-trips 3-line splits cleanly', () async {
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      await repo.init();
      await repo.loadOrSeed(includeDemoData: false);
      try {
        await repo.upsertAccount(_bank());
        await repo.upsertCategory(_cat('cat_a', 'Groceries'));
        await repo.upsertCategory(_cat('cat_b', 'Household'));
        await repo.upsertCategory(_cat('cat_c', 'Personal Care'));

        await repo.upsertTransaction(const LedgerTransaction(
          id: 'tx_split_db',
          txDate: '2026-12-29',
          txType: TxType.expense,
          accountId: 'bca',
          amountIdr: 600000,
          categoryId: 'cat_a',
          merchant: 'Hypermart',
          createdAt: _v59Ts,
          updatedAt: _v59Ts,
          splits: [
            TransactionSplit(
              id: 's1',
              transactionId: 'tx_split_db',
              accountId: 'bca',
              amountIdr: 300000,
              categoryId: 'cat_a',
            ),
            TransactionSplit(
              id: 's2',
              transactionId: 'tx_split_db',
              accountId: 'bca',
              amountIdr: 200000,
              categoryId: 'cat_b',
            ),
            TransactionSplit(
              id: 's3',
              transactionId: 'tx_split_db',
              accountId: 'bca',
              amountIdr: 100000,
              categoryId: 'cat_c',
            ),
          ],
        ));

        // cat_b and cat_c are ONLY referenced in transaction_splits -> delete blocked!
        expect(await repo.deleteCategoryIfUnused('cat_b'), isFalse);
        expect(await repo.deleteCategoryIfUnused('cat_c'), isFalse);

        final snap = await repo.loadSnapshot();
        final reloaded =
            snap!.transactions.firstWhere((t) => t.id == 'tx_split_db');
        expect(reloaded.splits.length, 3);
        expect(
          reloaded.splits.map((s) => s.categoryId).toSet(),
          {'cat_a', 'cat_b', 'cat_c'},
        );

        final ops = await repo.loadPendingOps();
        expect(
          ops.any((o) => o.entityTable == 'transactions' && o.entityId == 'tx_split_db'),
          isTrue,
        );
      } finally {
        await repo.close();
      }
    });

    test('NaivesOcrService.parseModelJson parses multi-category splits and legacy single-category JSON', () {
      final cats = [
        _cat('groceries', 'Groceries'),
        _cat('household', 'Household'),
      ];
      final multi = NaivesOcrService.parseModelJson(
        '''
        ```json
        {
          "merchant": "Superindo",
          "date_iso": "2026-12-28",
          "total_amount": 125000,
          "summary": "food and soap",
          "splits": [
            {"category": "Groceries", "amount": 75000, "label": "produce"},
            {"category": "Household", "amount": 50000, "label": "detergent"}
          ]
        }
        ```
        ''',
        categories: cats,
        clock: fixedClock,
      );
      expect(multi.suggestedSplits.length, 2);
      expect(multi.suggestedSplits[0].categoryId, 'groceries');
      expect(multi.suggestedSplits[0].amountIdr, 75000);
      expect(multi.suggestedSplits[1].categoryId, 'household');
      expect(multi.suggestedSplits[1].amountIdr, 50000);

      final single = NaivesOcrService.parseModelJson(
        '{"merchant":"Kopi","date_iso":"2026-12-28","total_amount":25000,"summary":"coffee"}',
        categories: cats,
        clock: fixedClock,
      );
      expect(single.suggestedSplits, isEmpty);
      expect(single.amountIdr, 25000);
    });
  });

  group('v5.9 Responsive Widget QA — CC Cycle & Multi-Category Split Builder', () {
    for (final cfg in [
      (size: const Size(390, 844), dark: true, label: '390x844 Sumi'),
      (size: const Size(412, 915), dark: false, label: '412x915 Washi'),
    ]) {
      testWidgets('CashTab CC cycle breakdown & OverviewTab Upcoming CC bill render with 0 overflows (${cfg.label})', (tester) async {
        tester.view.physicalSize = cfg.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = await buildStore(demo: false);
        try {
          await store.repository.upsertAccount(_bank(openingBalanceIdr: 15000000));
          await store.repository.upsertAccount(_cc(openingBalanceIdr: 1000000));
          await store.repository.upsertCategory(_cat('food', 'Food'));
          await store.repository.upsertTransaction(const LedgerTransaction(
            id: 'cc_post',
            txDate: '2026-12-22',
            txType: TxType.expense,
            accountId: 'cc_bri',
            amountIdr: 450000,
            categoryId: 'food',
            merchant: 'Post Cut Dinner',
            createdAt: _v59Ts,
            updatedAt: _v59Ts,
          ));
          await store.reload();

          String? routedCc;
          await tester.pumpWidget(
            wrapThemed(
              CashTab(
                store: store,
                onToast: (_, {onUndo}) {},
                onOpenQuickRecord: ({
                  TxType presetType = TxType.expense,
                  LedgerTransaction? editing,
                  String? targetCcId,
                  String? targetLoanId,
                }) {
                  routedCc = targetCcId;
                },
              ),
              dark: cfg.dark,
              size: cfg.size,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Due 5 Jan'), findsOneWidget);
          expect(find.textContaining('Billed due: Rp 1.000.000'), findsOneWidget);
          expect(find.textContaining('Unbilled: Rp 450'), findsOneWidget);

          final payBtn = find.text('Pay Bill').first;
          await tester.ensureVisible(payBtn);
          await tester.tap(payBtn);
          await tester.pumpAndSettle();
          expect(routedCc, 'cc_bri');
          expect(tester.takeException(), isNull);

          // OverviewTab Upcoming CC Bill pill routes to ccPayment.
          routedCc = null;
          await tester.pumpWidget(
            wrapThemed(
              OverviewTab(
                store: store,
                onToast: (_, {onUndo}) {},
                onOpenQuickRecord: ({presetType = TxType.expense, targetCcId}) {
                  routedCc = targetCcId;
                },
              ),
              dark: cfg.dark,
              size: cfg.size,
            ),
          );
          await tester.pumpAndSettle();
          final ccBillPill = find.textContaining('KK BRI');
          await tester.ensureVisible(ccBillPill);
          await tester.tap(ccBillPill);
          await tester.pumpAndSettle();
          expect(routedCc, 'cc_bri');
          expect(tester.takeException(), isNull);
        } finally {
          await store.repository.close();
          store.dispose();
        }
      });
    }

    testWidgets('QuickRecordSheet CC quick-fill chips & 3-line multi-category split round-trip cleanly into CashTab Ledger', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await buildStore(demo: false);
      try {
        await store.repository.upsertAccount(_bank(openingBalanceIdr: 10000000));
        await store.repository.upsertAccount(_cc(openingBalanceIdr: 1000000));
        await store.repository.upsertCategory(_cat('groceries', 'Groceries'));
        await store.repository.upsertCategory(_cat('household', 'Household'));
        await store.repository.upsertCategory(_cat('care', 'Personal Care'));
        await store.repository.upsertTransaction(const LedgerTransaction(
          id: 'cc_post_q',
          txDate: '2026-12-22',
          txType: TxType.expense,
          accountId: 'cc_bri',
          amountIdr: 500000,
          categoryId: 'groceries',
          merchant: 'Unbilled Mart',
          createdAt: _v59Ts,
          updatedAt: _v59Ts,
        ));
        await store.reload();

        // 1. CC Payment pre-fill & quick-fill chips.
        await tester.pumpWidget(
          wrapThemed(
            Builder(
              builder: (ctx) => Column(
                children: [
                  ElevatedButton(
                    onPressed: () => showQuickRecordSheet(
                      ctx,
                      store: store,
                      onToast: (_, {onUndo}) {},
                      presetType: TxType.ccPayment,
                      targetCcId: 'cc_bri',
                    ),
                    child: const Text('Open CC Pay'),
                  ),
                  ElevatedButton(
                    onPressed: () => showQuickRecordSheet(
                      ctx,
                      store: store,
                      onToast: (_, {onUndo}) {},
                      presetType: TxType.expense,
                    ),
                    child: const Text('Open Expense'),
                  ),
                ],
              ),
            ),
            dark: true,
            size: const Size(390, 844),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open CC Pay'));
        await tester.pumpAndSettle();
        expect(find.text('Rp 1.000.000'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('cc_pay_full_chip')));
        await tester.pumpAndSettle();
        expect(find.text('Rp 1.500.000'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('cc_pay_billed_chip')));
        await tester.pumpAndSettle();
        expect(find.text('Rp 1.000.000'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.close_rounded).first);
        await tester.pumpAndSettle();

        // 2. Build a 3-line multi-category split (900.000 = 500k + 250k + 150k).
        await tester.tap(find.text('Open Expense'));
        await tester.pumpAndSettle();
        final splitToggle = find.byKey(const ValueKey('quick_record_split_toggle'));
        await Scrollable.ensureVisible(tester.element(splitToggle), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(splitToggle);
        await tester.pumpAndSettle();

        final addLine = find.byKey(const ValueKey('split_add_line_btn'));
        await Scrollable.ensureVisible(tester.element(addLine), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(addLine);
        await tester.pumpAndSettle();
        expect(find.text('Split Receipt (3)'), findsOneWidget);

        await tester.enterText(find.byKey(const ValueKey('split_amount_0')), '500000');
        await tester.enterText(find.byKey(const ValueKey('split_amount_1')), '250000');
        await tester.enterText(find.byKey(const ValueKey('split_amount_2')), '150000');
        await tester.pumpAndSettle();

        final useSum = find.byKey(const ValueKey('split_use_sum_btn'));
        await Scrollable.ensureVisible(tester.element(useSum), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(useSum);
        await tester.pumpAndSettle();
        expect(find.text('Balanced ✓'), findsOneWidget);

        // Save using Log button (checkmark on numpad or header Save? Tap ✓!).
        final merchField = find.widgetWithText(TextField, 'Merchant / Note');
        if (merchField.evaluate().isNotEmpty) {
          await tester.enterText(merchField, 'Mega Mart');
          await tester.pumpAndSettle();
        }
        final saveKey = find.text('Log');
        await Scrollable.ensureVisible(tester.element(saveKey), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(saveKey);
        await tester.pumpAndSettle();

        final saved = store.snapshot.transactions
            .firstWhere((t) => t.amountIdr == 900000);
        expect(saved.splits.length, 3);
        expect(saved.splits.map((s) => s.amountIdr).toList(), [500000, 250000, 150000]);

        final splitCat0 = store.categoryById(saved.splits[0].categoryId!).name;
        final splitCat1 = store.categoryById(saved.splits[1].categoryId!).name;
        final splitCat2 = store.categoryById(saved.splits[2].categoryId!).name;

        // 3. Re-render CashTab Ledger and verify split badge & category search.
        store.setCashSub(2);
        store.setLedgerSearch(splitCat1);
        await tester.pumpWidget(
          wrapThemed(
            CashTab(
              store: store,
              onToast: (_, {onUndo}) {},
              onOpenQuickRecord: ({
                TxType presetType = TxType.expense,
                LedgerTransaction? editing,
                String? targetCcId,
                String? targetLoanId,
              }) {},
            ),
            dark: true,
            size: const Size(390, 844),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Split 3 cats'), findsOneWidget);
        expect(find.textContaining(splitCat0), findsWidgets);
        expect(find.textContaining(splitCat1), findsWidgets);
        expect(find.textContaining(splitCat2), findsWidgets);
        expect(tester.takeException(), isNull);
      } finally {
        await store.repository.close();
        store.dispose();
      }
    });
  });
}
