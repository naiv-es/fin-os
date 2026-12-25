import 'dart:math' as math;

import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/idr_formatters.dart';
import 'package:fin_os/domain/ledger_engine.dart';
import 'package:fin_os/domain/merchant_suggester.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/screens/cash_tab.dart';
import 'package:fin_os/presentation/screens/naives_shell.dart';
import 'package:fin_os/presentation/screens/quick_record_sheet.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:fin_os/presentation/theme/naives_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

const _seedTs = '2026-01-01T09:00:00+07:00';

Account _acc({
  required String id,
  required String name,
  required AccountType type,
  String institution = 'TestBank',
  int openingBalanceIdr = 0,
  int? creditLimitIdr,
  String? ownerUserId,
  RecordVisibility visibility = RecordVisibility.shared,
  bool isInCashPool = false,
  bool isPoolMaster = false,
}) {
  return Account(
    id: id,
    name: name,
    institution: institution,
    accountType: type,
    openingBalanceIdr: openingBalanceIdr,
    openingBalanceDate: '2026-01-01',
    creditLimitIdr: creditLimitIdr,
    ownerUserId: ownerUserId,
    visibility: visibility,
    isInCashPool: isInCashPool,
    isPoolMaster: isPoolMaster,
    createdAt: _seedTs,
    updatedAt: _seedTs,
  );
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 25, 5, 0, 0),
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

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    final sheetScroll = find.byType(SingleChildScrollView);
    if (sheetScroll.evaluate().isNotEmpty) {
      final isInScroll = find
          .descendant(of: sheetScroll.last, matching: finder)
          .evaluate()
          .isNotEmpty;
      if (isInScroll) {
        for (var i = 0; i < 8; i++) {
          final scrollBox = tester.renderObject(sheetScroll.last) as RenderBox;
          final scrollTop = scrollBox.localToGlobal(Offset.zero).dy;
          final scrollBottom = scrollTop + scrollBox.size.height;
          final box = tester.renderObject(finder) as RenderBox;
          final center = box.localToGlobal(box.size.center(Offset.zero));
          if (center.dy >= scrollTop + 20 && center.dy <= scrollBottom - 20) {
            break;
          }
          final dy = center.dy > scrollBottom - 20 ? -180.0 : 180.0;
          await tester.drag(sheetScroll.last, Offset(0, dy));
          await tester.pumpAndSettle();
        }
      }
    } else {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
    }
    await tester.tap(finder);
  }

  NaivesLedgerSnapshot buildSyntheticSnapshot({
    required int txCount,
    int seed = 570,
  }) {
    final rng = math.Random(seed);
    final accounts = <Account>[
      _acc(
        id: 'v_pool',
        name: 'Vian Cash Pool',
        type: AccountType.bank,
        openingBalanceIdr: 10000000,
        ownerUserId: 'user-vian',
        isInCashPool: true,
        isPoolMaster: true,
      ),
      _acc(
        id: 'v_bca',
        name: 'BCA Vian',
        type: AccountType.bank,
        openingBalanceIdr: 25000000,
        ownerUserId: 'user-vian',
        isInCashPool: true,
      ),
      _acc(
        id: 'v_cc',
        name: 'KK BCA',
        type: AccountType.cc,
        openingBalanceIdr: 0,
        creditLimitIdr: 30000000,
        ownerUserId: 'user-vian',
      ),
      _acc(
        id: 'v_rdn',
        name: 'RDN Bibit',
        type: AccountType.rdn,
        openingBalanceIdr: 5000000,
        ownerUserId: 'user-vian',
      ),
      _acc(
        id: 's_pool',
        name: 'Shella Cash Pool',
        type: AccountType.bank,
        openingBalanceIdr: 8000000,
        ownerUserId: 'user-shella',
        isInCashPool: true,
        isPoolMaster: true,
      ),
      _acc(
        id: 's_bca',
        name: 'BCA Shella',
        type: AccountType.bank,
        openingBalanceIdr: 12000000,
        ownerUserId: 'user-shella',
        isInCashPool: true,
      ),
      _acc(
        id: 's_rdn',
        name: 'RDN Shella',
        type: AccountType.rdn,
        openingBalanceIdr: 3000000,
        ownerUserId: 'user-shella',
      ),
      _acc(
        id: 's_priv',
        name: 'Shella Private',
        type: AccountType.bank,
        openingBalanceIdr: 4000000,
        ownerUserId: 'user-shella',
        visibility: RecordVisibility.private,
        isInCashPool: true,
      ),
    ];

    final categories = <CategoryItem>[
      const CategoryItem(
        id: 'meals',
        name: 'Meals',
        emoticon: '🍽️',
        categoryGroup: CategoryGroup.expense,
      ),
      const CategoryItem(
        id: 'coffee',
        name: 'Coffee',
        emoticon: '☕',
        categoryGroup: CategoryGroup.expense,
      ),
      const CategoryItem(
        id: 'family_home',
        name: 'Household',
        emoticon: '🏠',
        categoryGroup: CategoryGroup.expense,
        isCoreLiving: false,
      ),
      const CategoryItem(
        id: 'income',
        name: 'Salary',
        emoticon: '💰',
        categoryGroup: CategoryGroup.income,
      ),
    ];

    final loans = <LoanPayable>[
      const LoanPayable(
        id: 'loan-car',
        name: 'Car Loan',
        lender: 'BCA Finance',
        loanType: LoanType.autoLoan,
        initialPrincipalIdr: 120000000,
        monthlyPaymentIdr: 4500000,
        totalMonths: 36,
        dueDay: 10,
        startDate: '2026-01-10',
        ownerUserId: 'user-vian',
        createdAt: _seedTs,
        updatedAt: _seedTs,
      ),
    ];

    final fixedAssets = <FixedAsset>[
      const FixedAsset(
        id: 'asset-car',
        name: 'Family Car',
        assetCategory: FixedAssetCategory.vehicle,
        purchaseDate: '2026-01-10',
        purchasePriceIdr: 250000000,
        currentValueIdr: 225000000,
        ownerUserId: 'user-vian',
        createdAt: _seedTs,
        updatedAt: _seedTs,
      ),
    ];

    final months = [
      '2026-07',
      '2026-08',
      '2026-09',
      '2026-10',
      '2026-11',
      '2026-12',
    ];
    final liquidIds = ['v_pool', 'v_bca', 's_pool', 's_bca', 's_priv'];
    final allAccIds = accounts.map((a) => a.id).toList();
    final expCatIds = ['meals', 'coffee', 'family_home'];

    final txs = <LedgerTransaction>[];
    for (var i = 0; i < txCount; i++) {
      final ym = months[rng.nextInt(months.length)];
      final day = (1 + rng.nextInt(26)).toString().padLeft(2, '0');
      final txDate = '$ym-$day';
      final type = TxType.values[i % TxType.values.length];
      final ownerIsVian = rng.nextBool();
      final ownerId = ownerIsVian ? 'user-vian' : 'user-shella';
      final visibility =
          rng.nextInt(5) == 0 ? RecordVisibility.private : RecordVisibility.shared;
      final scope =
          rng.nextInt(3) == 0 ? OwnerScope.household : OwnerScope.personal;
      var accountId = allAccIds[rng.nextInt(allAccIds.length)];
      String? toAccountId;
      String categoryId = 'meals';
      String? refNo;
      String note = '';
      String? linkedLoanId;
      var principalIdr = 0;
      var interestIdr = 0;
      final feeIdr = rng.nextInt(4) == 0 ? (rng.nextInt(5) + 1) * 2500 : 0;
      final amountIdr = (rng.nextInt(200) + 1) * 10000;
      var splits = const <TransactionSplit>[];

      switch (type) {
        case TxType.expense:
          categoryId = expCatIds[rng.nextInt(expCatIds.length)];
          if (rng.nextInt(4) == 0) {
            final a1 = (amountIdr * 0.6).round();
            final a2 = amountIdr - a1;
            splits = [
              TransactionSplit(
                id: 'sp-${i}a',
                transactionId: 'tx-$i',
                accountId: 'v_bca',
                amountIdr: a1,
                categoryId: expCatIds[rng.nextInt(expCatIds.length)],
                ownerUserId: 'user-vian',
              ),
              TransactionSplit(
                id: 'sp-${i}b',
                transactionId: 'tx-$i',
                accountId: 's_bca',
                amountIdr: a2,
                categoryId: expCatIds[rng.nextInt(expCatIds.length)],
                ownerUserId: 'user-shella',
              ),
            ];
          }
          break;
        case TxType.income:
        case TxType.dividend:
        case TxType.p2pYield:
          categoryId = 'income';
          break;
        case TxType.transfer:
        case TxType.spouseTransfer:
          accountId = ownerIsVian ? 'v_bca' : 's_bca';
          toAccountId = ownerIsVian ? 's_bca' : 'v_bca';
          break;
        case TxType.ccPayment:
          accountId = 'v_bca';
          toAccountId = 'v_cc';
          break;
        case TxType.investmentFunding:
          accountId = ownerIsVian ? 'v_bca' : 's_bca';
          toAccountId = ownerIsVian ? 'v_rdn' : 's_rdn';
          break;
        case TxType.rdnWithdrawal:
          accountId = ownerIsVian ? 'v_rdn' : 's_rdn';
          toAccountId = ownerIsVian ? 'v_bca' : 's_bca';
          break;
        case TxType.installmentBill:
          accountId = 'v_cc';
          categoryId = expCatIds[rng.nextInt(expCatIds.length)];
          break;
        case TxType.reconciliationAdj:
          accountId = liquidIds[rng.nextInt(liquidIds.length)];
          final isPositive = rng.nextBool();
          refNo = isPositive ? 'POOL_RECON_POS_$i' : 'POOL_RECON_NEG_$i';
          note = isPositive ? '[+] Actual > Book' : '[-] Actual < Book';
          break;
        case TxType.loanPayment:
          accountId = 'v_bca';
          linkedLoanId = 'loan-car';
          principalIdr = (amountIdr * 0.8).round();
          interestIdr = amountIdr - principalIdr;
          break;
        case TxType.assetPurchase:
          if (rng.nextBool()) {
            accountId = ownerIsVian ? 'v_rdn' : 's_rdn';
            refNo = 'RDN_PORTFOLIO_$i';
          } else {
            accountId = 'v_bca';
          }
          break;
      }

      txs.add(
        LedgerTransaction(
          id: 'tx-$i',
          txDate: txDate,
          txType: type,
          accountId: accountId,
          toAccountId: toAccountId,
          amountIdr: amountIdr,
          feeIdr: feeIdr,
          categoryId: categoryId,
          merchant: 'Merchant ${i % 17}',
          note: note,
          refNo: refNo,
          linkedLoanId: linkedLoanId,
          principalIdr: principalIdr,
          interestIdr: interestIdr,
          ownerScope: scope,
          ownerUserId: ownerId,
          visibility: visibility,
          splits: splits,
          createdAt: '${txDate}T10:00:00+07:00',
          updatedAt: '${txDate}T10:00:00+07:00',
          updatedAtMs: 1700000000000 + i,
        ),
      );
    }

    return NaivesLedgerSnapshot(
      settings: const NaivesSettings(ownerUserId: 'user-vian'),
      accounts: accounts,
      categories: categories,
      cicilanPlans: const [],
      transactions: txs,
      recurringRules: const [],
      holdings: const [],
      activities: const [],
      pendingCaptures: const [],
      reconciliationLogs: const [],
      monthlyClosings: const [],
      fixedAssets: fixedAssets,
      loanPayables: loans,
    );
  }

  group('Wave 1 Domain Parity & Performance', () {
    test(
      'computeCashflowHistory single-pass matches per-month compute() to Rp 0 across all 13 TxTypes & 3 lenses',
      () {
        final snapshot = buildSyntheticSnapshot(txCount: 200, seed: 20261225);
        for (final lens in HouseholdLens.values) {
          final history = NaivesLedgerEngine.computeCashflowHistory(
            snapshot: snapshot,
            selectedYm: '2026-12',
            lens: lens,
            currentUserId: 'user-vian',
            months: 6,
          );
          expect(history, hasLength(6));

          for (final point in history) {
            final expected = NaivesLedgerEngine.compute(
              snapshot: snapshot,
              periodYm: point.periodYm,
              lens: lens,
              currentUserId: 'user-vian',
            );
            expect(
              point.incomeIdr,
              expected.earnedIncomeIdr,
              reason: 'income drift lens=$lens ym=${point.periodYm}',
            );
            expect(
              point.expenseIdr,
              expected.livingAndInterestExpenseIdr,
              reason: 'expense drift lens=$lens ym=${point.periodYm}',
            );
            expect(
              point.investedIdr,
              math.max(0, expected.netInvestedIdr),
              reason: 'invested drift lens=$lens ym=${point.periodYm}',
            );
            expect(
              point.surplusIdr,
              expected.economicSurplusIdr,
              reason: 'surplus drift lens=$lens ym=${point.periodYm}',
            );
          }

          final currentComputed = NaivesLedgerEngine.compute(
            snapshot: snapshot,
            periodYm: '2026-12',
            lens: lens,
            currentUserId: 'user-vian',
          );
          for (final fullFamily in [false, true]) {
            final withoutCache = NaivesLedgerEngine.computeNetWorthTrend(
              snapshot: snapshot,
              current: currentComputed,
              fullFamilyMode: fullFamily,
              todayIso: '2026-12-25',
              currentUserId: 'user-vian',
            );
            final withCache = NaivesLedgerEngine.computeNetWorthTrend(
              snapshot: snapshot,
              current: currentComputed,
              fullFamilyMode: fullFamily,
              todayIso: '2026-12-25',
              currentUserId: 'user-vian',
              cachedHistory: history,
            );
            expect(withCache, equals(withoutCache));
          }
        }
      },
    );

    test('1,000 transactions compute() + computeCashflowHistory() finishes under 250ms', () {
      final snapshot = buildSyntheticSnapshot(txCount: 1000, seed: 99);
      final sw = Stopwatch()..start();
      final computed = NaivesLedgerEngine.compute(
        snapshot: snapshot,
        periodYm: '2026-12',
        lens: HouseholdLens.household,
        currentUserId: 'user-vian',
      );
      final history = NaivesLedgerEngine.computeCashflowHistory(
        snapshot: snapshot,
        selectedYm: '2026-12',
        lens: HouseholdLens.household,
        currentUserId: 'user-vian',
        months: 6,
      );
      sw.stop();

      expect(computed.periodYm, '2026-12');
      expect(history, hasLength(6));
      expect(sw.elapsedMilliseconds, lessThan(250));
    });
  });

  group('Wave 1 & 2 Pure Helpers', () {
    test('IdrFormatters.formatCalculatorExpression formats multi-term math cleanly', () {
      expect(IdrFormatters.formatCalculatorExpression(''), '');
      expect(IdrFormatters.formatCalculatorExpression('25000'), '');
      expect(
        IdrFormatters.formatCalculatorExpression('25000+14500'),
        '25.000 + 14.500 =',
      );
      expect(
        IdrFormatters.formatCalculatorExpression('50000-5000'),
        '50.000 - 5.000 =',
      );
      expect(
        IdrFormatters.formatCalculatorExpression('25000+'),
        '25.000 +',
      );
    });

    test('MerchantSuggester.topRoutines respects limit and pre-sorted ordering', () {
      final index = MerchantSuggester.buildIndex(
        transactions: [
          for (var i = 0; i < 4; i++)
            LedgerTransaction(
              id: 'fc-$i',
              txDate: '2026-12-${10 + i}',
              txType: TxType.expense,
              accountId: 'cash_pool_main',
              amountIdr: 25000,
              categoryId: 'coffee',
              merchant: 'Fore Coffee',
              ownerUserId: 'user-vian',
              createdAt: '2026-12-10T09:00:00+07:00',
              updatedAt: '2026-12-10T09:00:00+07:00',
            ),
          for (var i = 0; i < 2; i++)
            LedgerTransaction(
              id: 'am-$i',
              txDate: '2026-12-${18 + i}',
              txType: TxType.expense,
              accountId: 'cash_pool_main',
              amountIdr: 42000,
              categoryId: 'meals',
              merchant: 'Alfamart',
              ownerUserId: 'user-vian',
              createdAt: '2026-12-18T09:00:00+07:00',
              updatedAt: '2026-12-18T09:00:00+07:00',
            ),
          const LedgerTransaction(
            id: 'sh-1',
            txDate: '2026-12-20',
            txType: TxType.expense,
            accountId: 'cash_pool_main',
            amountIdr: 300000,
            categoryId: 'transport',
            merchant: 'Shell',
            ownerUserId: 'user-vian',
            createdAt: '2026-12-20T09:00:00+07:00',
            updatedAt: '2026-12-20T09:00:00+07:00',
          ),
          const LedgerTransaction(
            id: 'gr-1',
            txDate: '2026-12-01',
            txType: TxType.expense,
            accountId: 'cash_pool_main',
            amountIdr: 18000,
            categoryId: 'transport',
            merchant: 'Grab',
            ownerUserId: 'user-vian',
            createdAt: '2026-12-01T09:00:00+07:00',
            updatedAt: '2026-12-01T09:00:00+07:00',
          ),
        ],
        txType: TxType.expense,
        currentUserId: 'user-vian',
      );
      final routines = MerchantSuggester.topRoutines(index, limit: 3);
      expect(routines, hasLength(3));
      expect(routines.first.canonicalName, 'Fore Coffee');
      expect(routines[1].canonicalName, 'Alfamart');
      expect(routines[2].canonicalName, 'Shell');
      expect(MerchantSuggester.topRoutines(index, limit: 0), isEmpty);
    });

    test('groupTransactionsByDate formats labels, daily subtotals, and group bounds', () {
      final accounts = {
        'v_bca': _acc(
          id: 'v_bca',
          name: 'BCA',
          type: AccountType.bank,
          ownerUserId: 'user-vian',
        ),
        's_bca': _acc(
          id: 's_bca',
          name: 'BCA S',
          type: AccountType.bank,
          ownerUserId: 'user-shella',
        ),
      };
      final txs = [
        const LedgerTransaction(
          id: '1',
          txDate: '2026-12-25',
          txType: TxType.expense,
          accountId: 'v_bca',
          amountIdr: 45000,
          feeIdr: 2500,
          categoryId: 'meals',
          merchant: 'Lunch',
          createdAt: '2026-12-25T12:00:00+07:00',
          updatedAt: '2026-12-25T12:00:00+07:00',
        ),
        const LedgerTransaction(
          id: '2',
          txDate: '2026-12-25',
          txType: TxType.income,
          accountId: 'v_bca',
          amountIdr: 500000,
          categoryId: 'income',
          merchant: 'Reimburse',
          createdAt: '2026-12-25T09:00:00+07:00',
          updatedAt: '2026-12-25T09:00:00+07:00',
        ),
        const LedgerTransaction(
          id: '3',
          txDate: '2026-12-24',
          txType: TxType.spouseTransfer,
          accountId: 'v_bca',
          toAccountId: 's_bca',
          amountIdr: 1000000,
          feeIdr: 2500,
          categoryId: 'transfer',
          merchant: 'Monthly Transfer',
          createdAt: '2026-12-24T10:00:00+07:00',
          updatedAt: '2026-12-24T10:00:00+07:00',
        ),
        const LedgerTransaction(
          id: '4',
          txDate: '2026-12-22',
          txType: TxType.expense,
          accountId: 'v_bca',
          amountIdr: 30000,
          categoryId: 'coffee',
          merchant: 'Coffee',
          createdAt: '2026-12-22T08:00:00+07:00',
          updatedAt: '2026-12-22T08:00:00+07:00',
        ),
      ];

      final grouped = NaivesLedgerEngine.groupTransactionsByDate(
        transactions: txs,
        todayIso: '2026-12-25',
        yesterdayIso: '2026-12-24',
        isHouseholdLens: true,
        validAccountIds: {'v_bca', 's_bca'},
        allAccountsById: accounts,
      );

      expect(grouped, hasLength(7));
      final h1 = grouped[0] as LedgerDateHeaderItem;
      expect(h1.label, 'Today');
      expect(h1.spendIdr, 47500);
      expect(h1.inflowIdr, 500000);
      expect(h1.count, 2);

      final r1 = grouped[1] as LedgerTxRowItem;
      final r2 = grouped[2] as LedgerTxRowItem;
      expect(r1.isFirstInGroup, isTrue);
      expect(r1.isLastInGroup, isFalse);
      expect(r2.isFirstInGroup, isFalse);
      expect(r2.isLastInGroup, isTrue);

      final h2 = grouped[3] as LedgerDateHeaderItem;
      expect(h2.label, 'Yesterday');
      expect(h2.spendIdr, 2500); // household eliminates principal, keeps fee

      final h3 = grouped[5] as LedgerDateHeaderItem;
      expect(h3.label, 'Tue, 22 Dec');
      expect(h3.spendIdr, 30000);
    });
  });

  group('Wave 1 Fast-Path Store Operations', () {
    test('toggleTheme, togglePrivacy, saveTransaction/deleteTransaction & watermark persist durably', () async {
      final store = await buildStore(demo: false);
      addTearDown(() async {
        await store.repository.close();
        store.dispose();
      });

      final initialDark = store.settings.isSumiDark;
      final initialPriv = store.settings.privacyMode;
      await store.toggleTheme();
      await store.togglePrivacy();
      expect(store.settings.isSumiDark, !initialDark);
      expect(store.settings.privacyMode, !initialPriv);

      await store.repository.saveSettings(
        store.settings.copyWith(
          ownerUserId: 'user-vian',
          householdId: 'hh-1',
          actorDisplayName: 'Vian',
        ),
      );
      await store.reload();

      await store.ensureMainCashPoolAccount();
      final pool = store.ownPoolMaster!;
      final nowTs = fixedClock.nowIsoTimestamp();

      // Partner transaction seeded at repository layer (write isolation blocks store.saveTransaction).
      await store.repository.upsertTransaction(
        LedgerTransaction(
          id: 'partner-newer',
          txDate: '2026-12-25',
          txType: TxType.expense,
          accountId: pool.id,
          amountIdr: 55000,
          categoryId: 'meals',
          merchant: 'Shella Bakery',
          householdId: 'hh-1',
          ownerUserId: 'partner-uuid-test',
          visibility: RecordVisibility.shared,
          createdAt: nowTs,
          updatedAt: nowTs,
        ),
      );
      await store.reload();
      final partnerMs = store.snapshot.transactions
          .firstWhere((t) => t.id == 'partner-newer')
          .updatedAtMs;
      expect(partnerMs, greaterThan(0));

      final ownTx = LedgerTransaction(
        id: 'own-fast-1',
        txDate: '2026-12-25',
        txType: TxType.expense,
        accountId: pool.id,
        amountIdr: 35000,
        categoryId: 'meals',
        merchant: 'Fast Path Ramen',
        createdAt: nowTs,
        updatedAt: nowTs,
      );
      await store.saveTransaction(ownTx);

      // Immediately visible in memory & persisted in SQLite.
      expect(store.snapshot.transactions.any((t) => t.id == 'own-fast-1'), isTrue);
      expect(store.computed.totalExpenseIdr, greaterThanOrEqualTo(35000));
      final fresh1 = await store.repository.loadSnapshot();
      expect(fresh1!.transactions.any((t) => t.id == 'own-fast-1'), isTrue);

      // Watermark persists across reload.
      await store.markPartnerActivitySeen();
      expect(store.settings.lastSeenPartnerTxMs, partnerMs);
      final fresh2 = await store.repository.loadSnapshot();
      expect(fresh2!.settings.lastSeenPartnerTxMs, partnerMs);
      expect(fresh2.settings.isSumiDark, !initialDark);
      expect(fresh2.settings.privacyMode, !initialPriv);

      // Delete reverts cleanly both in memory and in SQLite.
      await store.deleteTransaction(ownTx);
      expect(store.snapshot.transactions.any((t) => t.id == 'own-fast-1'), isFalse);
      final fresh3 = await store.repository.loadSnapshot();
      expect(fresh3!.transactions.any((t) => t.id == 'own-fast-1'), isFalse);
    });
  });

  group('Wave 2 Micro-Craft Widget Tests', () {
    for (final cfg in [
      (size: const Size(390, 844), dark: true, label: '390x844 Sumi'),
      (size: const Size(412, 915), dark: false, label: '412x915 Washi'),
    ]) {
      testWidgets(
        'QuickRecordSheet routine chips, Yest. pill, calc preview & Log & Add Another (${cfg.label})',
        (tester) async {
          final store = await buildStore(demo: false);
          await store.ensureMainCashPoolAccount();
          final pool = store.ownPoolMaster!;
          final nowTs = fixedClock.nowIsoTimestamp();

          await store.saveTransaction(
            LedgerTransaction(
              id: 'seed-coffee',
              txDate: '2026-12-20',
              txType: TxType.expense,
              accountId: pool.id,
              amountIdr: 25000,
              categoryId: 'coffee',
              merchant: 'Fore Coffee',
              paymentSourceTag: 'GoPay',
              ownerScope: OwnerScope.household,
              createdAt: nowTs,
              updatedAt: nowTs,
            ),
          );

          await tester.binding.setSurfaceSize(cfg.size);
          addTearDown(() async {
            await tester.binding.setSurfaceSize(null);
            await store.repository.close();
            store.dispose();
          });

          await tester.pumpWidget(
            wrapThemed(
              Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => showQuickRecordSheet(
                    ctx,
                    store: store,
                    onToast: (msg, {onUndo}) {},
                  ),
                  child: const Text('Open QR'),
                ),
              ),
              dark: cfg.dark,
              size: cfg.size,
              textScale: 1.15,
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Open QR'));
          await tester.pumpAndSettle();

          // Routine chips visible when merchant empty.
          expect(find.byKey(const ValueKey('merchant_routine_chips')), findsOneWidget);

          // Enter live expression 25000 + 14500 = 39500.
          await tapVisible(tester, find.text('2'));
          await tapVisible(tester, find.text('5'));
          await tapVisible(tester, find.text('000'));
          await tapVisible(tester, find.text('+'));
          await tapVisible(tester, find.text('1'));
          await tapVisible(tester, find.text('4'));
          await tapVisible(tester, find.text('5'));
          await tapVisible(tester, find.text('0'));
          await tapVisible(tester, find.text('0'));
          await tester.pumpAndSettle();

          expect(find.text('25.000 + 14.500 ='), findsOneWidget);
          expect(find.textContaining('39.500'), findsWidgets);

          // Tap routine chip: fills merchant/category/source without overwriting amount.
          await tapVisible(
            tester,
            find.descendant(
              of: find.byKey(const ValueKey('merchant_routine_chips')),
              matching: find.byType(ActionChip),
            ).first,
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('merchant_routine_chips')), findsNothing);
          expect(find.textContaining('39.500'), findsWidgets);

          // Tap Yest. date pill.
          await tapVisible(tester, find.text('Yest.'));
          await tester.pumpAndSettle();

          // Log & Add Another keeps sheet open and persists first entry.
          await tapVisible(tester, find.byKey(const ValueKey('quick_record_log_next')));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('quick_record_log_next')), findsOneWidget);

          final saved1 = store.snapshot.transactions
              .firstWhere((t) => t.id != 'seed-coffee');
          expect(saved1.merchant, 'Fore Coffee');
          expect(saved1.amountIdr, 39500);
          expect(saved1.txDate, '2026-12-24');
          expect(saved1.paymentSourceTag, 'GoPay');

          // Sheet preserved Yest. date — log second quick entry and close.
          await tapVisible(tester, find.text('1'));
          await tapVisible(tester, find.text('5'));
          await tapVisible(tester, find.text('000'));
          await tester.enterText(find.byType(TextField).first, 'Bakmi GM');
          await tester.pumpAndSettle();
          await tapVisible(tester, find.text('Log'));
          await tester.pumpAndSettle();

          expect(find.byKey(const ValueKey('quick_record_log_next')), findsNothing);
          final saved2 = store.snapshot.transactions
              .firstWhere((t) => t.merchant == 'Bakmi GM');
          expect(saved2.amountIdr, 15000);
          expect(saved2.txDate, '2026-12-24');

          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'NaivesShell long-press FAB speed menu respects read-only partner view and lazy IndexedStack preserves CashTab state',
      (tester) async {
        final store = await buildStore(demo: true);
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
              child: NaivesShell(store: store),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Long-press center + FAB in default lens opens Quick Actions speed menu.
        final fab = find.byIcon(Icons.add_rounded);
        await tester.longPress(fab);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('fab_speed_menu')), findsOneWidget);
        expect(find.text('Scan Receipt (OCR)'), findsOneWidget);
        expect(find.text('Spouse Transfer'), findsOneWidget);
        await tester.tapAt(const Offset(20, 40));
        await tester.pumpAndSettle();

        // Lazy IndexedStack: switch to Cash -> Ledger, enter search query, switch to Overview and back.
        store.setTab(1);
        store.setCashSub(2);
        await tester.pumpAndSettle();
        final searchField = find.byType(TextField).first;
        await tester.enterText(searchField, 'Kopi');
        await tester.pumpAndSettle();

        store.setTab(0);
        await tester.pumpAndSettle();
        store.setTab(1);
        await tester.pumpAndSettle();

        final textWidget = tester.widget<TextField>(find.byType(TextField).first);
        expect(textWidget.controller?.text, 'Kopi');

        // Partner lens blocks long-press speed menu (lock icon shown).
        store.setLens(HouseholdLens.partner);
        await tester.pumpAndSettle();
        expect(store.isReadOnlyPartnerView, isTrue);
        final lockedFab = find.bySemanticsLabel(
          'Quick Record locked (read-only partner view)',
        );
        await tester.longPress(lockedFab);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('fab_speed_menu')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CashTab Ledger renders date headers, swipe Duplicate/Delete with Undo, and partner unread dot',
      (tester) async {
        final store = await buildStore(demo: false);
        await store.repository.saveSettings(
          store.settings.copyWith(
            ownerUserId: 'user-vian',
            householdId: 'hh-1',
            actorDisplayName: 'Vian',
          ),
        );
        await store.reload();
        await store.ensureMainCashPoolAccount();
        final pool = store.ownPoolMaster!;
        final nowTs = fixedClock.nowIsoTimestamp();

        await store.saveTransaction(
          LedgerTransaction(
            id: 'own-row-1',
            txDate: '2026-12-23',
            txType: TxType.expense,
            accountId: pool.id,
            amountIdr: 40000,
            categoryId: 'meals',
            merchant: 'Sate Ayam',
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        );
        await store.repository.upsertTransaction(
          LedgerTransaction(
            id: 'partner-row-1',
            txDate: '2026-12-23',
            txType: TxType.expense,
            accountId: pool.id,
            amountIdr: 75000,
            categoryId: 'meals',
            merchant: 'Shella Market',
            householdId: 'hh-1',
            ownerUserId: 'partner-id-xyz',
            visibility: RecordVisibility.shared,
            createdAt: nowTs,
            updatedAt: nowTs,
          ),
        );
        await store.reload();
        final partnerMs = store.snapshot.transactions
            .firstWhere((t) => t.id == 'partner-row-1')
            .updatedAtMs;
        // Set non-zero watermark older than partner row so unread dot renders locally.
        await store.updateSettings(
          store.settings.copyWith(lastSeenPartnerTxMs: partnerMs - 1000),
        );
        store.setLens(HouseholdLens.household);
        store.setCashSub(2);

        String? lastToast;
        VoidCallback? lastUndo;
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          await store.repository.close();
          store.dispose();
        });

        await tester.pumpWidget(
          wrapThemed(
            ListenableBuilder(
              listenable: store,
              builder: (ctx, _) => CashTab(
                store: store,
                onToast: (msg, {onUndo}) {
                  lastToast = msg;
                  lastUndo = onUndo;
                },
                onOpenQuickRecord: ({
                  TxType presetType = TxType.expense,
                  LedgerTransaction? editing,
                  String? targetCcId,
                  String? targetLoanId,
                }) {},
              ),
            ),
            dark: true,
            textScale: 1.15,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('ledger_date_header_2026-12-23')), findsOneWidget);
        expect(find.byKey(const ValueKey('partner_unread_dot_partner-row-1')), findsOneWidget);
        expect(find.byKey(const ValueKey('partner_unread_dot_own-row-1')), findsNothing);

        // Swipe right on own row -> Duplicate to Today WIB with Undo.
        await tester.drag(
          find.byKey(const ValueKey('ledger_row_own-row-1')),
          const Offset(350, 0),
        );
        await tester.pumpAndSettle();
        expect(
          store.snapshot.transactions.where((t) => t.merchant == 'Sate Ayam' && t.txDate == '2026-12-25'),
          hasLength(1),
        );
        expect(lastToast, contains('Duplicated'));
        expect(lastUndo, isNotNull);

        // Swipe left on partner row -> blocked cleanly.
        await tester.drag(
          find.byKey(const ValueKey('ledger_row_partner-row-1')),
          const Offset(-350, 0),
        );
        await tester.pumpAndSettle();
        expect(store.snapshot.transactions.any((t) => t.id == 'partner-row-1'), isTrue);

        // Swipe left on own row -> deleted with Undo, Undo restores it.
        await tester.ensureVisible(
          find.byKey(const ValueKey('ledger_row_own-row-1')),
        );
        await tester.pumpAndSettle();
        await tester.drag(
          find.byKey(const ValueKey('ledger_row_own-row-1')),
          const Offset(-350, 0),
        );
        await tester.pumpAndSettle();
        expect(store.snapshot.transactions.any((t) => t.id == 'own-row-1'), isFalse);
        expect(lastUndo, isNotNull);
        lastUndo!();
        await tester.pumpAndSettle();
        expect(store.snapshot.transactions.any((t) => t.id == 'own-row-1'), isTrue);

        expect(tester.takeException(), isNull);
      },
    );
  });
}
