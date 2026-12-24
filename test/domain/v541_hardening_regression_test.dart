import 'package:fin_os/data/naives_household_sync_adapter.dart';
import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/data/sync/sync_engine.dart';
import 'package:fin_os/data/sync/sync_remote_gateway.dart';
import 'package:fin_os/domain/coretax_spt_engine.dart';
import 'package:fin_os/domain/daily_mastery_engine.dart';
import 'package:fin_os/domain/idr_formatters.dart';
import 'package:fin_os/domain/ips_rebalance_engine.dart';
import 'package:fin_os/domain/ledger_engine.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/uuid_v7.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _ConfigurableSchemaGateway extends HouseholdSyncGateway {
  _ConfigurableSchemaGateway({required this.schemaVersion});

  int schemaVersion;
  final List<({String table, Map<String, dynamic> row})> upserts = [];
  final HouseholdSession _session = const HouseholdSession(
    userId: '01950000-0000-7000-8000-000000000001',
    email: 'vian@example.com',
    householdId: 'hh_v541',
    householdName: 'Test Household',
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
  Future<HouseholdSession> signUpWithPassword({
    required String email,
    required String password,
    String displayName = '',
  }) async =>
      _session;

  @override
  Future<HouseholdSession> signInWithPassword({
    required String email,
    required String password,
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
        inviteId: 'inv_1',
        householdId: householdId,
        plaintextCode: '123456',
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
  }) async {
    upserts.add((table: table, row: Map<String, dynamic>.from(row)));
  }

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
      probeCloudHealth() async {
    return (
      reachable: true,
      supportsV45: true,
      schemaVersion: schemaVersion,
      serverNowMs: await fetchServerNowMs(),
    );
  }

  @override
  Stream<RemoteChangeEvent> subscribeHouseholdChanges({
    required String householdId,
    void Function(String status)? onStatus,
  }) {
    return const Stream<RemoteChangeEvent>.empty();
  }
}

void main() {
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 22, 5, 0, 0),
  );
  const ts = '2026-12-22T12:00:00+07:00';

  group('v5.4.1 Hardening — Signed Formatters & IPS Persistence', () {
    test('formatSignedInt and formatSignedLiveInput preserve minus cleanly', () {
      expect(IdrFormatters.formatSignedInt(0), '0');
      expect(IdrFormatters.formatSignedInt(1250000), '1.250.000');
      expect(IdrFormatters.formatSignedInt(-1250000), '-1.250.000');
      expect(IdrFormatters.formatSignedLiveInput('-'), '-');
      expect(IdrFormatters.formatSignedLiveInput('--1250000'), '-1.250.000');
      expect(IdrFormatters.formatSignedLiveInput('-004500'), '-4.500');
      expect(IdrFormatters.formatSignedLiveInput('1250000'), '1.250.000');
    });

    test('setIpsConfig persists and reloads ipsTargetsJson and ipsInflowPlanIdr', () async {
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      final store = NaivesStore(
        repository: repo,
        notifications: NaivesNotificationService(
          clock: fixedClock,
          enabledForPlatform: false,
        ),
        clock: fixedClock,
      );
      await store.init(includeDemoData: false, startWithSplash: false);
      try {
        await store.setIpsConfig(
          targetsPct: {'IDX Stocks': 40.0, 'US / Global': 35.0, 'Gold': 25.0},
          inflowPlanIdr: 15000000,
        );
        final reloaded = await repo.loadSnapshot();
        expect(reloaded!.settings.ipsInflowPlanIdr, 15000000);
        final parsed =
            IpsRebalanceEngine.parseTargetsJson(reloaded.settings.ipsTargetsJson);
        expect(parsed['IDX Stocks'], 40.0);
        expect(parsed['US / Global'], 35.0);
        expect(parsed['Gold'], 25.0);
        expect(parsed['Crypto'], 0.0);
      } finally {
        await repo.close();
        store.dispose();
      }
    });
  });

  group('v5.4.1 Hardening — Drift RDN Portfolio Legs, Deletes & Pool Checkpoints', () {
    test('RDN-synced FEE, TAX, and 0-cost BUY with fees succeed without CHECK violation and never pollute FCF/burn', () async {
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      await repo.init();
      await repo.loadOrSeed(includeDemoData: false);
      try {
        await repo.upsertAccount(const Account(
          id: 'rdn_sb',
          name: 'RDN Stockbit',
          institution: 'Stockbit',
          accountType: AccountType.rdn,
          openingBalanceIdr: 1000000,
          openingBalanceDate: '2026-12-01',
          isInCashPool: false,
          createdAt: ts,
          updatedAt: ts,
        ));
        await repo.upsertAccount(const Account(
          id: 'bank_bca',
          name: 'BCA Main',
          institution: 'BCA',
          accountType: AccountType.bank,
          openingBalanceIdr: 10000000,
          openingBalanceDate: '2026-12-01',
          isInCashPool: true,
          createdAt: ts,
          updatedAt: ts,
        ));
        await repo.upsertTransaction(const LedgerTransaction(
          id: 'tx_sal',
          txDate: '2026-12-05',
          txType: TxType.income,
          accountId: 'bank_bca',
          amountIdr: 10000000,
          categoryId: 'income',
          merchant: 'Salary',
          createdAt: ts,
          updatedAt: ts,
        ));
        await repo.upsertTransaction(const LedgerTransaction(
          id: 'tx_fund',
          txDate: '2026-12-06',
          txType: TxType.investmentFunding,
          accountId: 'bank_bca',
          toAccountId: 'rdn_sb',
          amountIdr: 500000,
          categoryId: 'transfer',
          merchant: 'Fund RDN',
          createdAt: ts,
          updatedAt: ts,
        ));
        const holding = PortfolioHolding(
          id: 'h_bbca',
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
        await repo.upsertHolding(holding);

        // 0-cost BUY with Rp 15.000 fee -> amountIdr must become 15000, feeIdr 0.
        final buyAct = await repo.recordPortfolioActivityAndUpdateHolding(
          activity: const PortfolioActivity(
            id: 'act_buy0',
            holdingId: 'h_bbca',
            activityType: PortfolioActivityType.buy,
            activityDate: '2026-12-10',
            quantity: 100,
            unitPriceNative: 0,
            feeNative: 15000,
            taxNative: 0,
            fxRate: 1,
            createdAt: ts,
          ),
          liveUsdIdr: 16200,
          syncRdnCash: true,
          rdnAccountId: 'rdn_sb',
        );
        // FEE activity -> amountIdr = 25000, feeIdr = 0.
        await repo.recordPortfolioActivityAndUpdateHolding(
          activity: const PortfolioActivity(
            id: 'act_fee',
            holdingId: 'h_bbca',
            activityType: PortfolioActivityType.fee,
            activityDate: '2026-12-11',
            quantity: 0,
            unitPriceNative: 25000,
            fxRate: 1,
            createdAt: ts,
          ),
          liveUsdIdr: 16200,
          syncRdnCash: true,
          rdnAccountId: 'rdn_sb',
        );
        // TAX activity -> amountIdr = 10000, feeIdr = 0.
        await repo.recordPortfolioActivityAndUpdateHolding(
          activity: const PortfolioActivity(
            id: 'act_tax',
            holdingId: 'h_bbca',
            activityType: PortfolioActivityType.tax,
            activityDate: '2026-12-12',
            quantity: 0,
            unitPriceNative: 10000,
            fxRate: 1,
            createdAt: ts,
          ),
          liveUsdIdr: 16200,
          syncRdnCash: true,
          rdnAccountId: 'rdn_sb',
        );

        final snap = (await repo.loadSnapshot())!;
        final comp = NaivesLedgerEngine.compute(
          snapshot: snap,
          periodYm: '2026-12',
          asOfDateIso: '2026-12-22',
        );
        // RDN started 1,000,000 + 500,000 funding - 15,000 - 25,000 - 10,000 = 1,450,000.
        expect(comp.positions['rdn_sb']!.balanceIdr, 1450000);
        // Core living expense, CapEx, and FCF remain unpolluted by RDN portfolio legs.
        expect(comp.coreExpenseIdr, 0);
        expect(comp.capExAssetPurchaseIdr, 0);
        expect(comp.freeCashFlowIdr, 10000000 - 500000);

        // Editing BUY -> SPLIT must soft-delete the old linked RDN transaction.
        expect(buyAct.linkedTxId, isNotNull);
        await repo.recordPortfolioActivityAndUpdateHolding(
          activity: buyAct.copyWith(
            activityType: PortfolioActivityType.split,
            quantity: 2,
            unitPriceNative: 0,
            feeNative: 0,
          ),
          liveUsdIdr: 16200,
          syncRdnCash: true,
          rdnAccountId: 'rdn_sb',
        );
        final afterSplit = (await repo.loadSnapshot())!;
        expect(
          afterSplit.transactions
              .where((t) => t.id == buyAct.linkedTxId && !t.isDeleted),
          isEmpty,
        );

        // deleteHolding() cascades soft-delete to remaining linked RDN txs.
        await repo.deleteHolding('h_bbca');
        final afterDel = (await repo.loadSnapshot())!;
        final liveRdnLegs = afterDel.transactions
            .where((t) =>
                !t.isDeleted &&
                (t.refNo?.startsWith('RDN_PORTFOLIO_') ?? false))
            .toList();
        expect(liveRdnLegs, isEmpty);
      } finally {
        await repo.close();
      }
    });

    test('recordPoolCheckpoint writes RECON_POS_POOL/RECON_NEG_POOL and legacy POOL_RECON_POS parses positive', () async {
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      await repo.init();
      await repo.loadOrSeed(includeDemoData: false);
      try {
        const pool = Account(
          id: 'cash_pool_main',
          name: 'Main Cash Pool',
          institution: 'Pool',
          accountType: AccountType.cash,
          openingBalanceIdr: 0,
          openingBalanceDate: '2020-01-01',
          isInCashPool: true,
          isPoolMaster: true,
          createdAt: ts,
          updatedAt: ts,
        );
        await repo.upsertAccount(pool);
        final posTx = await repo.recordPoolCheckpoint(
          poolMaster: pool,
          bookTotalPoolIdr: 500000,
          actualTotalPoolIdr: 700000,
        );
        expect(posTx!.refNo, 'RECON_POS_POOL');
        expect(posTx.reconciliationSignedDeltaIdr, 200000);

        final negTx = await repo.recordPoolCheckpoint(
          poolMaster: pool,
          bookTotalPoolIdr: 700000,
          actualTotalPoolIdr: 650000,
        );
        expect(negTx!.refNo, 'RECON_NEG_POOL');
        expect(negTx.reconciliationSignedDeltaIdr, -50000);

        const legacyPos = LedgerTransaction(
          id: 'leg_pos',
          txDate: '2026-12-01',
          txType: TxType.reconciliationAdj,
          accountId: 'cash_pool_main',
          amountIdr: 123000,
          categoryId: 'reconcile',
          merchant: 'Legacy Drift',
          refNo: 'POOL_RECON_POS',
          createdAt: ts,
          updatedAt: ts,
        );
        expect(legacyPos.reconciliationSignedDeltaIdr, 123000);
      } finally {
        await repo.close();
      }
    });
  });

  group('v5.4.1 Hardening — Coretax SPT, Sync Deferral, Mastery, Splits & Adapter', () {
    test('CoretaxSptEngine time-slices future accounts/cicilan, notes pool offset, emits overdraft, keeps zero-activity legacy holdings', () {
      final snap = NaivesLedgerSnapshot(
        settings: const NaivesSettings(usdIdr: 16200),
        accounts: const [
          Account(
            id: 'pool_master',
            name: 'Main Cash Pool',
            institution: 'Pool',
            accountType: AccountType.cash,
            openingBalanceIdr: -3000000,
            openingBalanceDate: '2020-01-01',
            isInCashPool: true,
            isPoolMaster: true,
            createdAt: ts,
            updatedAt: ts,
          ),
          Account(
            id: 'bca',
            name: 'BCA',
            institution: 'BCA',
            accountType: AccountType.bank,
            openingBalanceIdr: 1000000,
            openingBalanceDate: '2025-01-01',
            isInCashPool: true,
            createdAt: ts,
            updatedAt: ts,
          ),
          Account(
            id: 'future_bank',
            name: 'Future Bank',
            institution: 'Neo',
            accountType: AccountType.bank,
            openingBalanceIdr: 99000000,
            openingBalanceDate: '2026-02-01',
            isInCashPool: true,
            createdAt: ts,
            updatedAt: ts,
          ),
          Account(
            id: 'cc_bri',
            name: 'KK BRI',
            institution: 'BRI',
            accountType: AccountType.cc,
            openingBalanceIdr: 0,
            openingBalanceDate: '2025-01-01',
            createdAt: ts,
            updatedAt: ts,
          ),
        ],
        categories: const [],
        transactions: const [
          LedgerTransaction(
            id: 'ci_bill_2026',
            txDate: '2026-02-15',
            txType: TxType.installmentBill,
            accountId: 'cc_bri',
            amountIdr: 1000000,
            categoryId: 'bills',
            merchant: 'Cicilan 2026',
            linkedCicilanId: 'c_old',
            installmentNo: 3,
            createdAt: ts,
            updatedAt: ts,
          ),
        ],
        cicilanPlans: const [
          CicilanPlan(
            id: 'c_old',
            ccAccountId: 'cc_bri',
            title: 'Old Laptop',
            principalIdr: 6000000,
            monthlyIdr: 1000000,
            totalMonths: 6,
            paidMonths: 3, // includes 1 bill in Feb 2026 -> 2 as of 2025-12-31
            startDate: '2025-10-01',
            nextDueDate: '2026-03-15',
            categoryId: 'bills',
            createdAt: ts,
            updatedAt: ts,
          ),
          CicilanPlan(
            id: 'c_future',
            ccAccountId: 'cc_bri',
            title: '2026 Phone',
            principalIdr: 12000000,
            monthlyIdr: 1000000,
            totalMonths: 12,
            paidMonths: 0,
            startDate: '2026-03-01',
            nextDueDate: '2026-04-01',
            categoryId: 'bills',
            createdAt: ts,
            updatedAt: ts,
          ),
        ],
        holdings: const [
          PortfolioHolding(
            id: 'legacy_h',
            symbol: 'BBRI',
            name: 'BRI Legacy',
            assetClass: PortfolioAssetClass.idxStocks,
            broker: 'Stockbit',
            currency: Currency.idr,
            quantity: 100,
            avgCostNative: 4000,
            currentPriceNative: 4500,
            tradeFxRate: 1,
            updatedAt: '2026-03-10T10:00:00+07:00',
          ),
        ],
        activities: const [],
        monthlyClosings: const [],
        pendingCaptures: const [],
        reconciliationLogs: const [],
        recurringRules: const [],
      );

      final report = CoretaxSptEngine.generateHistorical31Dec(
        snapshot: snap,
        taxYear: 2025,
        yearEndUsdIdr: 16000,
      );

      expect(
        report.hartaRows.any((r) => r.namaHarta.contains('Future Bank')),
        isFalse,
      );
      expect(
        report.kewajibanRows.any((r) => r.namaUtang.contains('2026 Phone')),
        isFalse,
      );
      final oldCi =
          report.kewajibanRows.firstWhere((r) => r.namaUtang == 'KK BRI');
      expect(oldCi.saldoAkhir31DesIdr, 4000000);
      final overdraft =
          report.kewajibanRows.firstWhere((r) => r.kodeUtang == '101');
      expect(overdraft.saldoAkhir31DesIdr, 2000000);
      expect(overdraft.kategori, 'Overdraft_Pool');
      expect(
        report.hartaRows.any((r) => r.namaHarta.contains('BBRI')),
        isTrue,
      );
      expect(report.markdownContent, contains('Kurs Tengah BI'));
    });

    test('SyncEngine defers loan_payment, asset_purchase, and SPLIT when remote schema < 51, then flushes on 51', () async {
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      await repo.init();
      await repo.loadOrSeed(includeDemoData: false);
      final gw = _ConfigurableSchemaGateway(schemaVersion: 45);
      final engine = SyncEngine(repository: repo, gateway: gw);
      try {
        await engine.init();
        expect(engine.needsV51SqlUpgrade, isTrue);

        await repo.upsertAccount(const Account(
          id: 'bca',
          name: 'BCA',
          institution: 'BCA',
          accountType: AccountType.bank,
          openingBalanceIdr: 5000000,
          openingBalanceDate: '2026-12-01',
          isInCashPool: true,
          createdAt: ts,
          updatedAt: ts,
        ));
        await repo.upsertTransaction(const LedgerTransaction(
          id: 'tx_lp',
          txDate: '2026-12-10',
          txType: TxType.loanPayment,
          accountId: 'bca',
          amountIdr: 1000000,
          principalIdr: 800000,
          interestIdr: 200000,
          categoryId: 'transfer',
          merchant: 'Car Loan',
          createdAt: ts,
          updatedAt: ts,
        ));
        await repo.upsertTransaction(const LedgerTransaction(
          id: 'tx_ap',
          txDate: '2026-12-11',
          txType: TxType.assetPurchase,
          accountId: 'bca',
          amountIdr: 2000000,
          categoryId: 'transfer',
          merchant: 'Laptop',
          createdAt: ts,
          updatedAt: ts,
        ));
        await repo.upsertHolding(const PortfolioHolding(
          id: 'h1',
          symbol: 'BBCA',
          name: 'BCA',
          assetClass: PortfolioAssetClass.idxStocks,
          broker: 'Stockbit',
          currency: Currency.idr,
          quantity: 0,
          avgCostNative: 0,
          currentPriceNative: 10000,
          tradeFxRate: 1,
          updatedAt: ts,
        ));
        await repo.recordPortfolioActivityAndUpdateHolding(
          activity: const PortfolioActivity(
            id: 'act_split',
            holdingId: 'h1',
            activityType: PortfolioActivityType.split,
            activityDate: '2026-12-12',
            quantity: 2,
            unitPriceNative: 0,
            fxRate: 1,
            createdAt: ts,
          ),
          liveUsdIdr: 16200,
        );

        await engine.flushPendingOps();
        expect(
          gw.upserts.where(
            (u) => u.table == 'transactions' || u.table == 'portfolio_activities',
          ),
          isEmpty,
        );
        final pendingPre = await repo.loadPendingOps();
        expect(
          pendingPre.every((op) => op.status != PendingOpStatus.failed),
          isTrue,
        );
        expect(pendingPre.any((op) => op.entityId == 'tx_lp'), isTrue);
        expect(pendingPre.any((op) => op.entityId == 'tx_ap'), isTrue);
        expect(pendingPre.any((op) => op.entityId == 'act_split'), isTrue);

        // Upgrade cloud schema to v51 -> next sync flushes all deferred ops cleanly!
        gw.schemaVersion = 51;
        await engine.syncNow();
        expect(engine.needsV51SqlUpgrade, isFalse);
        expect(
          gw.upserts.any((u) => u.table == 'transactions' && u.row['id'] == 'tx_lp'),
          isTrue,
        );
        expect(
          gw.upserts.any((u) => u.table == 'transactions' && u.row['id'] == 'tx_ap'),
          isTrue,
        );
        expect(
          gw.upserts.any((u) => u.table == 'portfolio_activities' && u.row['id'] == 'act_split'),
          isTrue,
        );
      } finally {
        engine.dispose();
        await repo.close();
      }
    });

    test('DailyMasteryEngine excludes reserves and short-term loans from Safe-to-Spend, uses actual FCF for 50/30/20', () {
      final snap = NaivesLedgerSnapshot(
        settings: const NaivesSettings(usdIdr: 16200),
        accounts: const [
          Account(
            id: 'pool_bca',
            name: 'BCA Pool',
            institution: 'BCA',
            accountType: AccountType.bank,
            openingBalanceIdr: 5000000,
            openingBalanceDate: '2026-12-01',
            isInCashPool: true,
            createdAt: ts,
            updatedAt: ts,
          ),
          Account(
            id: 'emergency',
            name: 'HYSA Reserve',
            institution: 'Krom',
            accountType: AccountType.bank,
            openingBalanceIdr: 50000000,
            openingBalanceDate: '2026-12-01',
            isInCashPool: false,
            createdAt: ts,
            updatedAt: ts,
          ),
        ],
        categories: const [
          CategoryItem(
            id: 'meals',
            name: 'Meals',
            emoticon: '🍜',
            categoryGroup: CategoryGroup.expense,
            isEssential: true,
            isCoreLiving: true,
          ),
        ],
        transactions: const [
          LedgerTransaction(
            id: 't_inc',
            txDate: '2026-12-01',
            txType: TxType.income,
            accountId: 'pool_bca',
            amountIdr: 10000000,
            categoryId: 'meals',
            merchant: 'Salary',
            createdAt: ts,
            updatedAt: ts,
          ),
          LedgerTransaction(
            id: 't_exp',
            txDate: '2026-12-05',
            txType: TxType.expense,
            accountId: 'pool_bca',
            amountIdr: 6000000,
            categoryId: 'meals',
            merchant: 'Rent & Food',
            createdAt: ts,
            updatedAt: ts,
          ),
        ],
        loanPayables: const [
          LoanPayable(
            id: 'st_loan',
            name: 'Family IOU',
            loanType: LoanType.personalPayable,
            maturityTier: MaturityTier.shortTerm,
            initialPrincipalIdr: 1000000,
            monthlyPaymentIdr: 1000000,
            totalMonths: 1,
            dueDay: 28,
            startDate: '2026-12-01',
            createdAt: ts,
            updatedAt: ts,
          ),
        ],
        savingsGoals: const [
          SavingsGoal(
            id: 'g1',
            name: 'Trip',
            targetIdr: 10000000,
            monthlyAutoIdr: 999999,
            createdAt: ts,
            updatedAt: ts,
          ),
        ],
        cicilanPlans: const [],
        holdings: const [],
        activities: const [],
        monthlyClosings: const [],
        pendingCaptures: const [],
        reconciliationLogs: const [],
        recurringRules: const [],
      );

      final comp = NaivesLedgerEngine.compute(
        snapshot: snap,
        periodYm: '2026-12',
        asOfDateIso: '2026-12-22',
      );
      final safe = DailyMasteryEngine.computeSafeToSpend(
        computed: comp,
        rules: snap.recurringRules,
        loans: snap.loanPayables,
        goals: snap.savingsGoals,
        transactions: snap.transactions,
        periodYm: '2026-12',
        todayIso: '2026-12-22',
      );
      expect(safe.netFreeLiquidCashIdr, 8000000);
      expect(safe.upcomingUnpaidBillsIdr, 0);

      final b50 = DailyMasteryEngine.compute503020(
        computed: comp,
        categories: snap.categories,
        goals: snap.savingsGoals,
      );
      expect(b50.futureIdr, 4000000);
    });

    test('NaivesStore blocks locked-period writes and dedupes pooled CSV against Main Cash Pool', () async {
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      final store = NaivesStore(
        repository: repo,
        notifications: NaivesNotificationService(
          clock: fixedClock,
          enabledForPlatform: false,
        ),
        clock: fixedClock,
      );
      await store.init(includeDemoData: false, startWithSplash: false);
      try {
        final pool = await store.ensureMainCashPoolAccount();
        const bca = Account(
          id: 'bca_pool',
          name: 'BCA Pool',
          institution: 'BCA',
          accountType: AccountType.bank,
          openingBalanceIdr: 5000000,
          openingBalanceDate: '2026-12-01',
          isInCashPool: true,
          createdAt: ts,
          updatedAt: ts,
        );
        await store.saveAccount(bca);
        await store.saveLoanPayable(const LoanPayable(
          id: 'ln1',
          name: 'Motor Loan',
          loanType: LoanType.bikeLoan,
          initialPrincipalIdr: 10000000,
          monthlyPaymentIdr: 1000000,
          totalMonths: 10,
          startDate: '2026-12-01',
          createdAt: ts,
          updatedAt: ts,
        ));
        await store.saveHolding(const PortfolioHolding(
          id: 'h_lock',
          symbol: 'TLKM',
          name: 'Telkom',
          assetClass: PortfolioAssetClass.idxStocks,
          broker: 'Stockbit',
          currency: Currency.idr,
          quantity: 0,
          avgCostNative: 0,
          currentPriceNative: 3000,
          tradeFxRate: 1,
          updatedAt: ts,
        ));

        await store.saveTransaction(LedgerTransaction(
          id: UuidV7.generate(),
          txDate: '2026-12-20',
          txType: TxType.expense,
          accountId: pool.id,
          amountIdr: 25000,
          categoryId: 'meals',
          merchant: 'Fore Coffee',
          createdAt: ts,
          updatedAt: ts,
        ));
        const csv = '''Date,Description,Amount,Ref
20/12/2026,"FORE COFFEE QRIS","-Rp 25.000,00",CSVREF001
21/12/2026,"INDOMARET","-Rp 35.000,00",CSVREF002''';
        final imported =
            await store.importBankCsv(rawCsv: csv, accountId: bca.id);
        expect(imported.added, 1);
        expect(imported.skipped, 1);

        final tx20 = store.snapshot.transactions
            .firstWhere((t) => t.merchant == 'Fore Coffee');
        await repo.saveMonthlyClosing(const MonthlyClosing(
          periodYm: '2026-12',
          closedAt: ts,
          closingUsdIdr: 16200,
          liquidCashIdr: 0,
          shortTermDebtIdr: 0,
          portfolioIdr: 0,
          investableNetWorthIdr: 0,
          incomeIdr: 0,
          coreExpenseIdr: 0,
          investedIdr: 0,
          savingsRateBps: 0,
          tracingAccuracyBps: 10000,
          runwayMonthsX10: 0,
          grade: 'A',
          isLocked: true,
        ));
        await store.reload();

        await expectLater(
          store.saveTransaction(tx20.copyWith(amountIdr: 30000)),
          throwsStateError,
        );
        await expectLater(
          store.deleteTransaction(tx20),
          throwsStateError,
        );
        await expectLater(
          store.postAllDueRecurring(),
          throwsStateError,
        );
        await expectLater(
          store.recordLoanPayment(
            loanId: 'ln1',
            fromAccountId: pool.id,
            amountIdr: 1000000,
            principalIdr: 1000000,
            interestIdr: 0,
            txDate: '2026-12-22',
          ),
          throwsStateError,
        );
        await expectLater(
          store.commitPoolCheckpoint(
            poolMaster: pool,
            actualTotalPoolIdr: 4000000,
          ),
          throwsStateError,
        );
        await expectLater(
          store.addPortfolioActivity(
            const PortfolioActivity(
              id: 'act_lock',
              holdingId: 'h_lock',
              activityType: PortfolioActivityType.buy,
              activityDate: '2026-12-22',
              quantity: 100,
              unitPriceNative: 3000,
              fxRate: 1,
              createdAt: ts,
            ),
            syncRdnCash: true,
            rdnAccountId: bca.id,
          ),
          throwsStateError,
        );
        await expectLater(
          store.createFixedAssetWithAcquisition(
            asset: const FixedAsset(
              id: 'fa_lock',
              name: 'Locked Laptop',
              assetCategory: FixedAssetCategory.techGear,
              purchaseDate: '2026-12-22',
              purchasePriceIdr: 10000000,
              currentValueIdr: 10000000,
              createdAt: ts,
              updatedAt: ts,
            ),
            mode: FixedAssetAcquisitionMode.boughtCashOrCc,
            paymentAccountId: pool.id,
          ),
          throwsStateError,
        );
      } finally {
        await repo.close();
        store.dispose();
      }
    });

    test('Multi-category transaction_splits.category_id attributes spend and NaivesHouseholdSyncAdapter includes shared v5.1 tables', () {
      final snap = NaivesLedgerSnapshot(
        settings: const NaivesSettings(usdIdr: 16200),
        accounts: const [
          Account(
            id: 'bca',
            name: 'BCA',
            institution: 'BCA',
            accountType: AccountType.bank,
            openingBalanceIdr: 1000000,
            openingBalanceDate: '2026-12-01',
            isInCashPool: true,
            createdAt: ts,
            updatedAt: ts,
          ),
        ],
        categories: const [
          CategoryItem(
            id: 'groceries',
            name: 'Groceries',
            emoticon: '🛒',
            categoryGroup: CategoryGroup.expense,
            isCoreLiving: true,
          ),
          CategoryItem(
            id: 'parents',
            name: 'Parents',
            emoticon: '👪',
            categoryGroup: CategoryGroup.expense,
            isCoreLiving: false,
          ),
        ],
        transactions: const [
          LedgerTransaction(
            id: 'tx_multi',
            txDate: '2026-12-10',
            txType: TxType.expense,
            accountId: 'bca',
            amountIdr: 500000,
            categoryId: 'groceries',
            merchant: 'Supermarket',
            ownerScope: OwnerScope.household,
            createdAt: ts,
            updatedAt: ts,
            splits: [
              TransactionSplit(
                id: 'sp1',
                transactionId: 'tx_multi',
                accountId: 'bca',
                amountIdr: 300000,
                categoryId: 'groceries',
              ),
              TransactionSplit(
                id: 'sp2',
                transactionId: 'tx_multi',
                accountId: 'bca',
                amountIdr: 200000,
                categoryId: 'parents',
              ),
            ],
          ),
        ],
        fixedAssets: const [
          FixedAsset(
            id: 'fa_shared',
            name: 'Family Car',
            assetCategory: FixedAssetCategory.vehicle,
            purchaseDate: '2025-01-01',
            purchasePriceIdr: 200000000,
            currentValueIdr: 180000000,
            visibility: RecordVisibility.shared,
            createdAt: ts,
            updatedAt: ts,
          ),
          FixedAsset(
            id: 'fa_priv',
            name: 'Private Watch',
            assetCategory: FixedAssetCategory.valuables,
            purchaseDate: '2025-01-01',
            purchasePriceIdr: 5000000,
            currentValueIdr: 5000000,
            visibility: RecordVisibility.private,
            createdAt: ts,
            updatedAt: ts,
          ),
        ],
        loanPayables: const [
          LoanPayable(
            id: 'ln_shared',
            name: 'Car Loan',
            loanType: LoanType.autoLoan,
            initialPrincipalIdr: 100000000,
            monthlyPaymentIdr: 3000000,
            totalMonths: 36,
            startDate: '2025-01-01',
            visibility: RecordVisibility.shared,
            createdAt: ts,
            updatedAt: ts,
          ),
          LoanPayable(
            id: 'ln_priv',
            name: 'Private Loan',
            loanType: LoanType.personalPayable,
            initialPrincipalIdr: 2000000,
            monthlyPaymentIdr: 1000000,
            totalMonths: 2,
            startDate: '2026-01-01',
            visibility: RecordVisibility.private,
            createdAt: ts,
            updatedAt: ts,
          ),
        ],
        savingsGoals: const [
          SavingsGoal(
            id: 'g_shared',
            name: 'House Fund',
            targetIdr: 50000000,
            visibility: RecordVisibility.shared,
            createdAt: ts,
            updatedAt: ts,
          ),
          SavingsGoal(
            id: 'g_priv',
            name: 'Surprise Gift',
            targetIdr: 2000000,
            visibility: RecordVisibility.private,
            createdAt: ts,
            updatedAt: ts,
          ),
        ],
        cicilanPlans: const [],
        holdings: const [],
        activities: const [],
        monthlyClosings: const [],
        pendingCaptures: const [],
        reconciliationLogs: const [],
        recurringRules: const [],
      );

      final comp = NaivesLedgerEngine.compute(
        snapshot: snap,
        periodYm: '2026-12',
        asOfDateIso: '2026-12-22',
      );
      expect(comp.coreExpenseIdr, 300000);
      expect(comp.familySupportIdr, 200000);
      expect(comp.categorySpendIdr['groceries'], 300000);
      expect(comp.categorySpendIdr['parents'], 200000);

      final filtered = NaivesHouseholdSyncAdapter.filterForHouseholdSync(snap);
      expect(filtered.fixedAssets.map((e) => e.id).toList(), ['fa_shared']);
      expect(filtered.loanPayables.map((e) => e.id).toList(), ['ln_shared']);
      expect(filtered.savingsGoals.map((e) => e.id).toList(), ['g_shared']);
    });
  });
}
