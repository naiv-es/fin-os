import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/screens/cash_tab.dart';
import 'package:fin_os/presentation/screens/crud_sheets.dart';
import 'package:fin_os/presentation/screens/loan_crud_sheet.dart';
import 'package:fin_os/presentation/screens/pool_checkpoint_sheet.dart';
import 'package:fin_os/presentation/screens/quick_record_sheet.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:fin_os/presentation/theme/naives_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 22, 5, 0, 0),
  );

  Future<NaivesStore> buildStore({bool demo = true}) async {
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
    double textScale = 1.0,
    VoidCallback? noopToast,
  }) {
    return MaterialApp(
      theme: NaivesTheme.build(
        dark ? NaivesColors.sumiDark : NaivesColors.washiLight,
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(body: child),
      ),
    );
  }

  group('v5.1B Pooled Cash & Checkpoint Repository + Store', () {
    test('ensureMainCashPoolAccount anchors at 2020-01-01 and heals legacy cutoff', () async {
      final store = await buildStore(demo: false);
      try {
        final pool = await store.ensureMainCashPoolAccount();
        expect(pool.isPoolMaster, isTrue);
        expect(pool.isInCashPool, isTrue);
        expect(pool.openingBalanceDate, '2020-01-01');

        // Simulate an older zero-balance pool master with a 2026 cutoff date.
        await store.saveAccount(
          pool.copyWith(openingBalanceDate: '2026-12-22'),
        );
        final healed = await store.ensureMainCashPoolAccount();
        expect(healed.id, pool.id);
        expect(healed.openingBalanceDate, '2020-01-01');
      } finally {
        await store.repository.close();
        store.dispose();
      }
    });

    test('recordPoolCheckpoint posts single drift adj on poolMaster & Undo restores exact total', () async {
      final store = await buildStore(demo: true);
      try {
        final pool = await store.ensureMainCashPoolAccount();
        final beforePool = store.computed.pooledCashIdr;
        final beforeTxCount = store.snapshot.transactions.length;

        // Zero drift posts no transaction.
        final noAdj = await store.commitPoolCheckpoint(
          poolMaster: pool,
          actualTotalPoolIdr: beforePool,
          note: 'Zero drift check',
        );
        expect(noAdj, isNull);
        expect(store.snapshot.transactions.length, beforeTxCount);

        // -150.000 drift posts ONE reconciliation_adj row on poolMaster.
        final adj = await store.commitPoolCheckpoint(
          poolMaster: pool,
          actualTotalPoolIdr: beforePool - 150000,
          actualBalancesByAccountId: {pool.id: -150000},
          note: 'December spot check',
        );
        expect(adj, isNotNull);
        expect(adj!.txType, TxType.reconciliationAdj);
        expect(adj.accountId, pool.id);
        expect(store.computed.pooledCashIdr, beforePool - 150000);
        expect(store.snapshot.transactions.length, beforeTxCount + 1);

        // Undo removes the single adjustment cleanly.
        await store.deleteTransaction(adj);
        expect(store.computed.pooledCashIdr, beforePool);
      } finally {
        await store.repository.close();
        store.dispose();
      }
    });
  });

  group('v5.1B CashTab, Pool Checkpoint, Loan CRUD & QuickRecord UI', () {
    testWidgets('CashTab shows Hero Contra-Liquidity card, collapses Source Breakdown by default, and sets up Pool', (tester) async {
      final store = await buildStore(demo: true);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        await store.repository.close();
        store.dispose();
      });

      final toasts = <String>[];
      await tester.pumpWidget(
        wrapThemed(
          ListenableBuilder(
            listenable: store,
            builder: (_, _) => CashTab(
              store: store,
              onToast: (msg, {onUndo}) => toasts.add(msg),
              onOpenQuickRecord: ({
                presetType = TxType.expense,
                editing,
                targetCcId,
                targetLoanId,
              }) {},
            ),
          ),
          dark: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cashflow & Cards'), findsOneWidget);
      expect(find.text('NET FREE LIQUID CASH'), findsOneWidget);
      expect(find.text('30s Pool Checkpoint'), findsOneWidget);
      expect(find.text('+ Pool Setup'), findsOneWidget);
      expect(find.textContaining('Source Breakdown'), findsOneWidget);
      // Collapsed by default: account names inside pool should not be visible yet.
      expect(find.text('Tap to inspect or reconcile individual banks'), findsOneWidget);

      // Tap + Pool Setup -> creates pool master and hides button.
      await tester.tap(find.text('+ Pool Setup'));
      await tester.pumpAndSettle();
      expect(store.activePoolMaster, isNotNull);
      expect(find.text('+ Pool Setup'), findsNothing);
      expect(find.text('💧 Pool Active'), findsOneWidget);

      // Expand Source Breakdown -> shows pooled accounts & toggle.
      await tester.tap(find.textContaining('Source Breakdown'));
      await tester.pumpAndSettle();
      expect(find.text('Tap to collapse source accounts'), findsOneWidget);
      expect(find.text('Pool Master'), findsOneWidget);
    });

    testWidgets('Loan CRUD creates loan linked to FixedAsset and CashTab displays derived remaining principal + Pay Installment', (tester) async {
      final store = await buildStore(demo: true);
      await store.saveFixedAsset(
        FixedAsset(
          id: 'asset_hrv',
          name: 'Honda HR-V',
          assetCategory: FixedAssetCategory.vehicle,
          purchaseDate: '2025-01-10',
          purchasePriceIdr: 350000000,
          currentValueIdr: 310000000,
          createdAt: fixedClock.nowIsoTimestamp(),
          updatedAt: fixedClock.nowIsoTimestamp(),
        ),
      );
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        await store.repository.close();
        store.dispose();
      });

      String? routedLoanId;
      TxType? routedType;

      await tester.pumpWidget(
        wrapThemed(
          ListenableBuilder(
            listenable: store,
            builder: (ctx, _) => Column(
              children: [
                TextButton(
                  onPressed: () => showLoanPayableCrudSheet(
                    ctx,
                    store: store,
                    onToast: (msg, {onUndo}) {},
                  ),
                  child: const Text('Open Loan Sheet'),
                ),
                Expanded(
                  child: CashTab(
                    store: store,
                    onToast: (msg, {onUndo}) {},
                    onOpenQuickRecord: ({
                      presetType = TxType.expense,
                      editing,
                      targetCcId,
                      targetLoanId,
                    }) {
                      routedType = presetType;
                      routedLoanId = targetLoanId;
                    },
                  ),
                ),
              ],
            ),
          ),
          dark: false,
        ),
      );
      await tester.pumpAndSettle();

      // Create a loan through the CRUD sheet.
      await tester.tap(find.text('Open Loan Sheet'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Loan / Payable Name'),
        'KKB HRV',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Initial Principal (Rp)'),
        '100000000',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Monthly Payment (Rp)'),
        '5000000',
      );
      await tester.ensureVisible(find.text('Create Loan'));
      await tester.tap(find.text('Create Loan'));
      await tester.pumpAndSettle();

      expect(store.visibleLoanPayables.length, 1);
      final loan = store.visibleLoanPayables.first;
      expect(loan.name, 'KKB HRV');
      expect(loan.initialPrincipalIdr, 100000000);

      // Post a loan payment directly (P 4M + I 1M) and confirm CashTab derives Rem Rp 96M.
      final pool = await store.ensureMainCashPoolAccount();
      await store.recordLoanPayment(
        loanId: loan.id,
        fromAccountId: pool.id,
        amountIdr: 5000000,
        principalIdr: 4000000,
        interestIdr: 1000000,
        txDate: fixedClock.todayIso(),
        paymentSourceTag: 'myBCA',
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('KKB HRV'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('KKB HRV'), findsOneWidget);
      expect(find.text('Rem Rp 96.000.000'), findsOneWidget);

      await tester.ensureVisible(find.text('Pay Installment'));
      await tester.tap(find.text('Pay Installment'));
      await tester.pumpAndSettle();
      expect(routedType, TxType.loanPayment);
      expect(routedLoanId, loan.id);

      // Switch to Ledger tab and verify Source Rail filter & P+I micro-pill.
      store.setCashSub(2);
      await tester.pumpAndSettle();
      expect(find.textContaining('P Rp 4,0 Jt • I Rp 1,0 Jt'), findsOneWidget);
      expect(find.text('🏷 myBCA'), findsOneWidget);
    });

    testWidgets('QuickRecordSheet keeps Merchant as first TextField, supports Source Tag, and Pool Checkpoint sheet renders', (tester) async {
      final store = await buildStore(demo: true);
      await store.ensureMainCashPoolAccount();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        await store.repository.close();
        store.dispose();
      });

      await tester.pumpWidget(
        wrapThemed(
          Builder(
            builder: (ctx) => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: () => showQuickRecordSheet(
                    ctx,
                    store: store,
                    onToast: (msg, {onUndo}) {},
                  ),
                  child: const Text('Open Quick Record'),
                ),
                TextButton(
                  onPressed: () => showPoolCheckpointSheet(
                    ctx,
                    store: store,
                    onToast: (msg, {onUndo}) {},
                  ),
                  child: const Text('Open Checkpoint'),
                ),
                TextButton(
                  onPressed: () => showAccountCrudSheet(
                    ctx,
                    store: store,
                    onToast: (msg, {onUndo}) {},
                  ),
                  child: const Text('Open Account CRUD'),
                ),
              ],
            ),
          ),
          dark: true,
        ),
      );
      await tester.pumpAndSettle();

      // Quick Record: Merchant is first TextField & Source: Any pill present.
      await tester.tap(find.text('Open Quick Record'));
      await tester.pumpAndSettle();
      final firstField = tester.widget<TextField>(find.byType(TextField).first);
      expect(
        firstField.decoration?.hintText?.toLowerCase() ?? '',
        contains('merchant'),
      );
      expect(find.text('Source: Any'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pumpAndSettle();

      // Pool Checkpoint sheet opens and confirms Rp 0 drift.
      await tester.tap(find.text('Open Checkpoint'));
      await tester.pumpAndSettle();
      expect(find.text('30s Pool Checkpoint'), findsOneWidget);
      expect(find.text('Confirm Rp 0 Drift'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Account CRUD displays Include in Main Cash Pool switch.
      await tester.tap(find.text('Open Account CRUD'));
      await tester.pumpAndSettle();
      expect(find.text('Include in Main Cash Pool'), findsOneWidget);
    });

    testWidgets('Gate 5 Responsive QA: CashTab 0 overflows at 390x844 & 412x915 @ 1.15x in Sumi & Washi', (tester) async {
      final store = await buildStore(demo: true);
      await store.ensureMainCashPoolAccount();
      await store.saveLoanPayable(
        LoanPayable(
          id: 'loan_qa',
          name: 'KPR Rumah Utama BSD Cluster',
          lender: 'BCA Mortgage',
          loanType: LoanType.mortgage,
          initialPrincipalIdr: 850000000,
          monthlyPaymentIdr: 7200000,
          totalMonths: 180,
          dueDay: 15,
          startDate: '2025-01-15',
          createdAt: fixedClock.nowIsoTimestamp(),
          updatedAt: fixedClock.nowIsoTimestamp(),
        ),
      );
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        await store.repository.close();
        store.dispose();
      });

      final configs = <({Size size, bool dark, String label})>[
        (size: const Size(390, 844), dark: true, label: 'iPhone 16 Sumi'),
        (size: const Size(390, 844), dark: false, label: 'iPhone 16 Washi'),
        (size: const Size(412, 915), dark: true, label: 'Xiaomi 15T Sumi'),
        (size: const Size(412, 915), dark: false, label: 'Xiaomi 15T Washi'),
      ];

      for (final cfg in configs) {
        await tester.binding.setSurfaceSize(cfg.size);
        await tester.pumpWidget(
          MaterialApp(
            theme: NaivesTheme.build(
              cfg.dark ? NaivesColors.sumiDark : NaivesColors.washiLight,
            ),
            home: MediaQuery(
              data: MediaQueryData(
                size: cfg.size,
                textScaler: const TextScaler.linear(1.15),
              ),
              child: Scaffold(
                body: CashTab(
                  store: store,
                  onToast: (msg, {onUndo}) {},
                  onOpenQuickRecord: ({
                    presetType = TxType.expense,
                    editing,
                    targetCcId,
                    targetLoanId,
                  }) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Overflow on ${cfg.label} Cash & Bills',
        );

        await tester.tap(find.text('Ledger'));
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Overflow on ${cfg.label} Ledger',
        );

        // Reset back to Cash & Bills for next viewport config.
        store.setCashSub(0);
      }
    });
  });
}
