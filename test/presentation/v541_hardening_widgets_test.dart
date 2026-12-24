import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/data/sync/sync_remote_gateway.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/screens/fixed_asset_crud_sheet.dart';
import 'package:fin_os/presentation/screens/mastery_sheets.dart';
import 'package:fin_os/presentation/screens/pool_checkpoint_sheet.dart';
import 'package:fin_os/presentation/screens/portfolio_trade_sheets.dart';
import 'package:fin_os/presentation/screens/quick_record_sheet.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:fin_os/presentation/theme/naives_theme.dart';
import 'package:fin_os/presentation/widgets/household_sync_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

class _PreV51Gateway extends HouseholdSyncGateway {
  _PreV51Gateway();

  final HouseholdSession _session = const HouseholdSession(
    userId: '01950000-0000-7000-8000-000000000099',
    email: 'vian@example.com',
    householdId: 'hh_pre51',
    householdName: 'Pre-v5.1 Household',
    role: 'owner',
    displayName: 'Vian',
  );

  @override
  bool get isConfigured => true;

  @override
  HouseholdSession? get currentSession => _session;

  @override
  Future<HouseholdSession?> restoreSession() async => _session;

  @override
  Future<HouseholdSession> signInWithPassword({
    required String email,
    required String password,
  }) async =>
      _session;

  @override
  Future<HouseholdSession> signUpWithPassword({
    required String email,
    required String password,
    String displayName = '',
  }) async =>
      _session;

  @override
  Future<void> signOut() async {}

  @override
  Future<HouseholdSession> createHousehold({
    required String name,
    String displayName = '',
  }) async =>
      _session;

  @override
  Future<HouseholdSession> ensureDefaultHousehold({
    String displayName = '',
    String preferredRole = 'owner',
  }) async =>
      _session;

  @override
  Future<HouseholdInviteResult> generateInviteCode({
    required String householdId,
    int ttlMinutes = 15,
  }) async =>
      HouseholdInviteResult(
        inviteId: 'inv_pre51',
        householdId: householdId,
        plaintextCode: '654321',
        codeHash: 'hash',
        expiresAtUtc: DateTime.utc(2026, 12, 25),
      );

  @override
  Future<HouseholdSession> joinHouseholdByCode({
    required String code,
    String displayName = '',
  }) async =>
      _session;

  @override
  Future<void> upsertRemoteRow({
    required String table,
    required Map<String, dynamic> row,
  }) async {}

  @override
  Future<List<Map<String, dynamic>>> fetchDeltaRows({
    required String table,
    required String householdId,
    required int sinceMs,
  }) async =>
      const [];

  @override
  Future<int?> fetchServerNowMs() async =>
      DateTime.utc(2026, 12, 22, 5, 0, 0).millisecondsSinceEpoch;

  @override
  Future<
      ({bool reachable, bool supportsV45, int schemaVersion, int? serverNowMs})?>
      probeCloudHealth() async => (
            reachable: true,
            supportsV45: true,
            schemaVersion: 45,
            serverNowMs: await fetchServerNowMs(),
          );

  @override
  Stream<RemoteChangeEvent> subscribeHouseholdChanges({
    required String householdId,
    void Function(String status)? onStatus,
  }) =>
      const Stream<RemoteChangeEvent>.empty();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 22, 5, 0, 0),
  );
  const ts = '2026-12-22T12:00:00+07:00';

  Future<NaivesStore> buildStore({
    bool demo = false,
    HouseholdSyncGateway? syncGateway,
  }) async {
    final repo = NaivesRepository.inMemory(clock: fixedClock);
    final store = NaivesStore(
      repository: repo,
      notifications: NaivesNotificationService(
        clock: fixedClock,
        enabledForPlatform: false,
      ),
      syncGateway: syncGateway,
      clock: fixedClock,
    );
    await store.init(includeDemoData: demo, startWithSplash: false);
    return store;
  }

  Widget wrapHost({
    required Widget Function(BuildContext ctx) builder,
    bool dark = true,
  }) {
    return MaterialApp(
      theme: NaivesTheme.build(
        dark ? NaivesColors.sumiDark : NaivesColors.washiLight,
      ),
      home: MediaQuery(
        data: const MediaQueryData(size: Size(412, 915)),
        child: Scaffold(
          body: Builder(builder: builder),
        ),
      ),
    );
  }

  group('v5.4.1 Hardening — Widget Regression Tests', () {
    testWidgets('PoolCheckpointSheet shows Rp 0 drift for negative pool master + positive bank in Combined & Per-Bank modes', (tester) async {
      final store = await buildStore(demo: false);
      addTearDown(() async {
        await store.repository.close();
        store.dispose();
      });

      final pool = await store.ensureMainCashPoolAccount();
      await store.saveAccount(pool.copyWith(openingBalanceIdr: -2000000));
      await store.saveAccount(const Account(
        id: 'bca_pos',
        name: 'BCA Main',
        institution: 'BCA',
        accountType: AccountType.bank,
        openingBalanceIdr: 5000000,
        openingBalanceDate: '2026-12-01',
        isInCashPool: true,
        createdAt: ts,
        updatedAt: ts,
      ));

      await tester.pumpWidget(wrapHost(
        builder: (ctx) => Center(
          child: ElevatedButton(
            onPressed: () => showPoolCheckpointSheet(
              ctx,
              store: store,
              onToast: (_, {onUndo}) {},
            ),
            child: const Text('Open Pool'),
          ),
        ),
      ));
      await tester.tap(find.text('Open Pool'));
      await tester.pumpAndSettle();

      // Combined Total default: net pool = 5M - 2M = 3M -> Rp 0 drift!
      expect(find.text('Combined Total'), findsOneWidget);
      expect(find.text('Per-Bank Sum'), findsOneWidget);
      expect(find.text('Rp 0'), findsOneWidget);

      // Switch to Per-Bank Sum: helper explains -Rp 2M unallocated delta; entering real Rp 3M yields Rp 0 drift.
      await tester.tap(find.text('Per-Bank Sum'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Main Cash Pool unallocated delta'),
        findsOneWidget,
      );
      final bankField = find.widgetWithText(TextField, '5.000.000');
      await tester.enterText(bankField, '3000000');
      await tester.pumpAndSettle();
      expect(find.text('Rp 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('FixedAssetCrudSheet saves loan principal > Rp 300M and APR bps cleanly', (tester) async {
      final store = await buildStore(demo: false);
      addTearDown(() async {
        await store.repository.close();
        store.dispose();
      });
      await store.ensureMainCashPoolAccount();

      final toasts = <String>[];
      await tester.pumpWidget(wrapHost(
        builder: (ctx) => Center(
          child: ElevatedButton(
            onPressed: () => showFixedAssetCrudSheet(
              ctx,
              store: store,
              onToast: (m, {onUndo}) => toasts.add(m),
            ),
            child: const Text('Add Asset'),
          ),
        ),
      ));
      await tester.tap(find.text('Add Asset'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Loan + DP'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Asset Name'),
        'Hyundai Stargazer',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Purchase Price (SPT)'),
        '500000000',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Fair Value Today'),
        '500000000',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Down Payment (Rp)'),
        '50000000',
      );
      await tester.pump();
      // Loan Principal is auto-computed read-only InputDecorator (500M - 50M = 450M).
      expect(find.text('Rp 450.000.000'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Monthly (Rp)'),
        '9500000',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Loan APR % (optional)'),
        '8.5',
      );

      final saveBtn = find.widgetWithText(ElevatedButton, 'Create Asset');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(store.snapshot.fixedAssets.length, 1);
      expect(store.snapshot.loanPayables.length, 1);
      final savedLoan = store.snapshot.loanPayables.first;
      expect(savedLoan.initialPrincipalIdr, 450000000);
      expect(savedLoan.interestRateBps, 850);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CategoryManagerSheet opens system category (transfer/fees/reconcile) without crash and locks delete', (tester) async {
      final store = await buildStore(demo: false);
      addTearDown(() async {
        await store.repository.close();
        store.dispose();
      });

      await tester.pumpWidget(wrapHost(
        builder: (ctx) => Center(
          child: ElevatedButton(
            onPressed: () => showCategoryManagerSheet(
              ctx,
              store: store,
              onToast: (_, {onUndo}) {},
            ),
            child: const Text('Cats'),
          ),
        ),
      ));
      await tester.tap(find.text('Cats'));
      await tester.pumpAndSettle();

      final transferTile = find.text('Transfer / Funding');
      await tester.scrollUntilVisible(transferTile, 150);
      await tester.tap(transferTile.first);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Delete'), findsNothing);
    });

    testWidgets('showHoldingHistorySheet renders activity ListView inside Material without exception', (tester) async {
      final store = await buildStore(demo: false);
      addTearDown(() async {
        await store.repository.close();
        store.dispose();
      });

      const h = PortfolioHolding(
        id: 'h_hist',
        symbol: 'BBCA',
        name: 'Bank Central Asia',
        assetClass: PortfolioAssetClass.idxStocks,
        broker: 'Stockbit',
        currency: Currency.idr,
        quantity: 0,
        avgCostNative: 0,
        currentPriceNative: 10000,
        tradeFxRate: 1,
        updatedAt: ts,
      );
      await store.saveHolding(h);
      await store.addPortfolioActivity(
        const PortfolioActivity(
          id: 'act_h1',
          holdingId: 'h_hist',
          activityType: PortfolioActivityType.buy,
          activityDate: '2026-12-10',
          quantity: 100,
          unitPriceNative: 9500,
          fxRate: 1,
          createdAt: ts,
        ),
      );

      await tester.pumpWidget(wrapHost(
        builder: (ctx) => Center(
          child: ElevatedButton(
            onPressed: () => showHoldingHistorySheet(
              ctx,
              store: store,
              holding: h,
              onToast: (_, {onUndo}) {},
            ),
            child: const Text('History'),
          ),
        ),
      ));
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();

      expect(find.textContaining('BUY'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('HouseholdSyncCard shows pre-v5.1 schema upgrade warning banner', (tester) async {
      final gw = _PreV51Gateway();
      final store = await buildStore(demo: false, syncGateway: gw);
      addTearDown(() async {
        await store.repository.close();
        store.dispose();
      });
      expect(store.needsV51SqlUpgrade, isTrue);

      await tester.pumpWidget(wrapHost(
        builder: (ctx) => SingleChildScrollView(
          child: HouseholdSyncCard(
            store: store,
            onToast: (_, {onUndo}) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('Schema upgrade recommended'), findsOneWidget);
      expect(find.textContaining('SUPABASE_V5_UPGRADE.sql'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('QuickRecordSheet auto-splits loan P+I from APR, syncs numpad edits, and blocks mismatched P+I on edit', (tester) async {
      final store = await buildStore(demo: false);
      addTearDown(() async {
        await store.repository.close();
        store.dispose();
      });

      final pool = await store.ensureMainCashPoolAccount();
      await store.saveLoanPayable(const LoanPayable(
        id: 'ln_apr',
        name: 'Car KKB',
        loanType: LoanType.autoLoan,
        initialPrincipalIdr: 120000000,
        monthlyPaymentIdr: 4000000,
        interestRateBps: 1200, // 12% APR -> ~1% / mo = Rp 1.200.000 interest
        totalMonths: 36,
        startDate: '2026-12-01',
        createdAt: ts,
        updatedAt: ts,
      ));

      final toasts = <String>[];
      // 1. Open create sheet preset to loanPayment.
      await tester.pumpWidget(wrapHost(
        builder: (ctx) => Center(
          child: ElevatedButton(
            onPressed: () => showQuickRecordSheet(
              ctx,
              store: store,
              onToast: (m, {onUndo}) => toasts.add(m),
              presetType: TxType.loanPayment,
              targetLoanId: 'ln_apr',
            ),
            child: const Text('Pay Loan'),
          ),
        ),
      ));
      await tester.tap(find.text('Pay Loan'));
      await tester.pumpAndSettle();

      final principalField = find.widgetWithText(TextField, 'Principal (Rp)');
      final interestField = find.widgetWithText(TextField, 'Interest (Rp)');
      expect(
        tester.widget<TextField>(principalField).controller!.text,
        '2.800.000',
      );
      expect(
        tester.widget<TextField>(interestField).controller!.text,
        '1.200.000',
      );

      // Tap numpad 'C', then '5','000','000' -> total 5M, interest stays 1.2M, principal becomes 3.8M.
      await tester.ensureVisible(find.text('C'));
      await tester.tap(find.text('C'));
      await tester.pump();
      await tester.tap(find.text('5'));
      await tester.tap(find.text('000'));
      await tester.tap(find.text('000'));
      await tester.pump();
      expect(
        tester.widget<TextField>(principalField).controller!.text,
        '3.800.000',
      );
      expect(
        tester.widget<TextField>(interestField).controller!.text,
        '1.200.000',
      );

      // Close sheet via Navigator pop.
      Navigator.of(tester.element(find.text('C'))).pop();
      await tester.pumpAndSettle();

      // 2. Edit an existing loan payment and make P + I != amount -> must block save!
      final existing = await store.recordLoanPayment(
        loanId: 'ln_apr',
        fromAccountId: pool.id,
        amountIdr: 4000000,
        principalIdr: 2800000,
        interestIdr: 1200000,
        txDate: '2026-12-20',
      );
      toasts.clear();
      await tester.pumpWidget(wrapHost(
        builder: (ctx) => Center(
          child: ElevatedButton(
            onPressed: () => showQuickRecordSheet(
              ctx,
              store: store,
              onToast: (m, {onUndo}) => toasts.add(m),
              editing: existing,
            ),
            child: const Text('Edit Loan Tx'),
          ),
        ),
      ));
      await tester.tap(find.text('Edit Loan Tx'));
      await tester.pumpAndSettle();

      // Type invalid principal (keeps interest stale? Force mismatch by changing principal then clearing interest to 0 and typing wrong amount via numpad).
      final editPrincipal = find.widgetWithText(TextField, 'Principal (Rp)');
      await tester.enterText(editPrincipal, '1000000');
      await tester.pump();
      // Auto-adjusted interest = 3.000.000; now tap '+' '1' on numpad after both touched -> stays 1M + 3M != 4.000.001!
      final editInterest = find.widgetWithText(TextField, 'Interest (Rp)');
      await tester.enterText(editInterest, '2500000');
      await tester.pump();
      // Since principal was already touched, Principal stays 1.000.000 and Interest stays 2.500.000 while editing auto-synced -> tap '1' to change total?
      // Wait: onChanged always mirrors the opposite field, so changing principal/interest keeps sum==total.
      // Instead, tap numpad '5' once BOTH fields are touched -> total changes while P and I stay fixed -> triggers mismatch!
      await tester.ensureVisible(find.text('1'));
      await tester.tap(find.text('1'));
      await tester.pump();

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(toasts.any((m) => m.contains('must equal')), isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
