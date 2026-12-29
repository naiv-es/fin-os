import 'dart:io';

import 'package:fin_os/data/naives_notification_service.dart';
import 'package:fin_os/data/naives_repository.dart';
import 'package:fin_os/data/sync/sync_engine.dart';
import 'package:fin_os/data/sync/sync_remote_gateway.dart';
import 'package:fin_os/domain/coretax_spt_engine.dart';
import 'package:fin_os/domain/models.dart';
import 'package:fin_os/domain/portfolio_engine.dart';
import 'package:fin_os/domain/portfolio_grouping.dart';
import 'package:fin_os/domain/wib_clock.dart';
import 'package:fin_os/presentation/screens/crud_sheets.dart';
import 'package:fin_os/presentation/screens/portfolio_tab.dart';
import 'package:fin_os/presentation/state/naives_store.dart';
import 'package:fin_os/presentation/theme/naives_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

const _v58Ts = '2026-12-27T09:00:00+07:00';
const _v58OwnerA = '01950000-0000-7000-8000-000000000001';
const _v58OwnerB = '01950000-0000-7000-8000-000000000002';

class _V58SchemaGateway extends HouseholdSyncGateway {
  _V58SchemaGateway({required this.schemaVersion});

  int schemaVersion;
  final List<({String table, Map<String, dynamic> row})> upserts = [];
  final HouseholdSession _session = const HouseholdSession(
    userId: _v58OwnerA,
    email: 'vian@example.com',
    householdId: 'hh_v58',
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
        inviteId: 'inv_v58',
        householdId: householdId,
        plaintextCode: '654321',
        codeHash: 'hash_v58',
        expiresAtUtc: DateTime.utc(2026, 12, 28),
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
      DateTime.utc(2026, 12, 27, 2, 0, 0).millisecondsSinceEpoch;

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
  }) =>
      const Stream<RemoteChangeEvent>.empty();
}

void _seedLegacySixClassDatabase(String dbPath) {
  final db = sqlite3.open(dbPath);
  try {
    db.execute('PRAGMA foreign_keys = ON');
    db.execute('''
      CREATE TABLE app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    db.execute('''
      CREATE TABLE categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        emoticon TEXT NOT NULL,
        category_group TEXT NOT NULL CHECK (category_group IN ('expense', 'income', 'transfer', 'fee', 'reconciliation')),
        monthly_budget_idr INTEGER DEFAULT NULL,
        regex_pattern TEXT DEFAULT NULL,
        is_core_living INTEGER NOT NULL DEFAULT 1,
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_archived INTEGER NOT NULL DEFAULT 0,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');
    db.execute('''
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
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');
    db.execute('''
      CREATE TABLE cicilan_plans (
        id TEXT PRIMARY KEY,
        cc_account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        title TEXT NOT NULL,
        category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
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
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');
    db.execute('''
      CREATE TABLE transactions (
        id TEXT PRIMARY KEY,
        tx_date TEXT NOT NULL,
        tx_type TEXT NOT NULL CHECK (
          tx_type IN (
            'expense', 'income', 'transfer', 'cc_payment',
            'investment_funding', 'rdn_withdrawal', 'dividend',
            'p2p_yield', 'installment_bill', 'reconciliation_adj',
            'spouse_transfer', 'loan_payment', 'asset_purchase'
          )
        ),
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        to_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        amount_idr INTEGER NOT NULL,
        fee_idr INTEGER NOT NULL DEFAULT 0,
        category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
        merchant TEXT NOT NULL,
        note TEXT DEFAULT '',
        ref_no TEXT DEFAULT NULL,
        source TEXT NOT NULL DEFAULT 'manual',
        source_hash TEXT DEFAULT NULL,
        linked_cicilan_id TEXT DEFAULT NULL REFERENCES cicilan_plans(id) ON DELETE SET NULL,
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
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');
    db.execute('''
      CREATE TABLE transaction_splits (
        id TEXT PRIMARY KEY,
        transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        amount_idr INTEGER NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');
    db.execute('''
      CREATE TABLE recurring_rules (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        tx_type TEXT NOT NULL CHECK (tx_type IN ('expense', 'income', 'transfer', 'spouse_transfer')),
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        to_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
        amount_idr INTEGER NOT NULL,
        category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
        day_of_month INTEGER NOT NULL,
        owner_scope TEXT NOT NULL DEFAULT 'personal',
        last_posted_ym TEXT DEFAULT NULL,
        is_active INTEGER NOT NULL DEFAULT 1,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');
    // Pre-v5.8 portfolio_holdings with old 6-value CHECK constraint.
    db.execute('''
      CREATE TABLE portfolio_holdings (
        id TEXT PRIMARY KEY,
        symbol TEXT NOT NULL,
        name TEXT NOT NULL,
        asset_class TEXT NOT NULL CHECK (
          asset_class IN (
            'IDX Stocks', 'US / Global', 'Reksadana & SBN',
            'Crypto', 'P2P Lending', 'Gold'
          )
        ),
        broker TEXT NOT NULL,
        currency TEXT NOT NULL CHECK (currency IN ('IDR', 'USD')),
        quantity REAL NOT NULL,
        avg_cost_native REAL NOT NULL,
        current_price_native REAL NOT NULL,
        trade_fx_rate INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL,
        rdn_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE SET NULL,
        last_price_updated_at TEXT DEFAULT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');
    db.execute('''
      CREATE TABLE portfolio_activities (
        id TEXT PRIMARY KEY,
        holding_id TEXT NOT NULL REFERENCES portfolio_holdings(id) ON DELETE CASCADE,
        activity_date TEXT NOT NULL,
        activity_type TEXT NOT NULL CHECK (activity_type IN ('BUY', 'SELL', 'DIVIDEND', 'FEE', 'TAX', 'SPLIT')),
        quantity REAL NOT NULL DEFAULT 0,
        unit_price_native REAL NOT NULL DEFAULT 0,
        fee_native REAL NOT NULL DEFAULT 0,
        tax_native REAL NOT NULL DEFAULT 0,
        fx_rate INTEGER NOT NULL DEFAULT 1,
        linked_tx_id TEXT DEFAULT NULL REFERENCES transactions(id) ON DELETE SET NULL,
        note TEXT DEFAULT '',
        created_at TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');
    db.execute('''
      CREATE TABLE reconciliation_logs (
        id TEXT PRIMARY KEY,
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        checked_at TEXT NOT NULL,
        book_balance_idr INTEGER NOT NULL,
        actual_balance_idr INTEGER NOT NULL,
        drift_idr INTEGER NOT NULL,
        adjustment_tx_id TEXT DEFAULT NULL REFERENCES transactions(id) ON DELETE SET NULL,
        note TEXT DEFAULT '',
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared',
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');
    db.execute('''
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
        grade TEXT NOT NULL CHECK (grade IN ('A', 'B', 'C', 'D')),
        is_locked INTEGER NOT NULL DEFAULT 1 CHECK (is_locked IN (0, 1)),
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        visibility TEXT NOT NULL DEFAULT 'shared' CHECK (visibility IN ('shared', 'private')),
        updated_at_ms INTEGER NOT NULL DEFAULT 0,
        deleted_at_ms INTEGER DEFAULT NULL
      )
    ''');
    db.execute('''
      CREATE TABLE pending_captures (
        id TEXT PRIMARY KEY,
        captured_at TEXT NOT NULL,
        source_package TEXT NOT NULL,
        raw_title TEXT NOT NULL,
        raw_body TEXT NOT NULL,
        parsed_date TEXT NOT NULL,
        parsed_amount_idr INTEGER NOT NULL,
        parsed_merchant TEXT NOT NULL,
        suggested_account_id TEXT DEFAULT NULL REFERENCES accounts(id) ON DELETE SET NULL,
        suggested_category_id TEXT DEFAULT NULL REFERENCES categories(id) ON DELETE SET NULL,
        extracted_ref_no TEXT DEFAULT NULL,
        dedupe_key TEXT NOT NULL UNIQUE,
        status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'dismissed'))
      )
    ''');
    db.execute('''
      CREATE TABLE pending_ops (
        op_id TEXT PRIMARY KEY,
        entity_table TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        op_type TEXT NOT NULL CHECK (op_type IN ('upsert', 'delete')),
        payload_json TEXT NOT NULL,
        household_id TEXT DEFAULT NULL,
        owner_user_id TEXT DEFAULT NULL,
        updated_at_ms INTEGER NOT NULL,
        created_at_ms INTEGER NOT NULL,
        retry_count INTEGER NOT NULL DEFAULT 0,
        last_error TEXT DEFAULT NULL,
        status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'in_flight', 'synced', 'failed'))
      )
    ''');
    db.execute('''
      INSERT INTO accounts (id, name, institution, account_type, opening_balance_idr, opening_balance_date, created_at, updated_at, owner_user_id)
      VALUES ('rdn_legacy', 'RDN Stockbit', 'Stockbit', 'rdn', 2500000, '2026-12-01', '$_v58Ts', '$_v58Ts', '$_v58OwnerA')
    ''');
    db.execute('''
      INSERT INTO portfolio_holdings (id, symbol, name, asset_class, broker, currency, quantity, avg_cost_native, current_price_native, trade_fx_rate, updated_at, rdn_account_id, owner_user_id)
      VALUES
        ('h_legacy_idx', 'BBCA', 'Bank Central Asia', 'IDX Stocks', 'Stockbit', 'IDR', 1000, 9000, 10000, 1, '$_v58Ts', 'rdn_legacy', '$_v58OwnerA'),
        ('h_legacy_mix', 'SUC-MIX', 'Legacy Combined Fund', 'Reksadana & SBN', 'Bibit', 'IDR', 100, 1000, 1100, 1, '$_v58Ts', NULL, '$_v58OwnerA')
    ''');
    db.execute('''
      INSERT INTO portfolio_activities (id, holding_id, activity_date, activity_type, quantity, unit_price_native, fx_rate, created_at, owner_user_id)
      VALUES ('act_legacy_1', 'h_legacy_idx', '2026-12-05', 'BUY', 1000, 9000, 1, '$_v58Ts', '$_v58OwnerA')
    ''');
    db.execute('PRAGMA user_version = 4');
  } finally {
    db.close();
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final fixedClock = WibClock(
    nowUtc: () => DateTime.utc(2026, 12, 27, 2, 0, 0),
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

  Future<void> seedAllNineClassesAndTwoRdns(NaivesStore store) async {
    await store.updateSettings(store.settings.copyWith(ownerUserId: _v58OwnerA));
    await store.repository.upsertAccount(const Account(
      id: 'rdn_stockbit',
      name: 'RDN Stockbit',
      institution: 'Stockbit',
      accountType: AccountType.rdn,
      openingBalanceIdr: 3000000,
      openingBalanceDate: '2026-12-01',
      ownerUserId: _v58OwnerA,
      createdAt: _v58Ts,
      updatedAt: _v58Ts,
    ));
    await store.repository.upsertAccount(const Account(
      id: 'rdn_ibkr',
      name: 'RDN Partner Bibit',
      institution: 'Bibit',
      accountType: AccountType.rdn,
      openingBalanceIdr: 1500000,
      openingBalanceDate: '2026-12-01',
      ownerUserId: _v58OwnerB,
      createdAt: _v58Ts,
      updatedAt: _v58Ts,
    ));

    final holdings = <PortfolioHolding>[
      const PortfolioHolding(
        id: 'h_dep',
        symbol: 'KROM-DEP',
        name: 'Krom Deposito 6M',
        assetClass: PortfolioAssetClass.deposito,
        broker: 'Krom',
        currency: Currency.idr,
        quantity: 1,
        avgCostNative: 50000000,
        currentPriceNative: 50500000,
        tradeFxRate: 1,
        ownerUserId: _v58OwnerA,
        updatedAt: _v58Ts,
      ),
      const PortfolioHolding(
        id: 'h_rd',
        symbol: 'RDPU-SUC',
        name: 'Sucorinvest MMF',
        assetClass: PortfolioAssetClass.reksadana,
        broker: 'Bibit',
        currency: Currency.idr,
        quantity: 1000,
        avgCostNative: 1500,
        currentPriceNative: 1620,
        tradeFxRate: 1,
        ownerUserId: _v58OwnerA,
        updatedAt: _v58Ts,
      ),
      const PortfolioHolding(
        id: 'h_sbn',
        symbol: 'ORI026',
        name: 'ORI026 Retail Bond',
        assetClass: PortfolioAssetClass.sbnObligasi,
        broker: 'Bibit',
        currency: Currency.idr,
        quantity: 20,
        avgCostNative: 1000000,
        currentPriceNative: 1020000,
        tradeFxRate: 1,
        ownerUserId: _v58OwnerB,
        updatedAt: _v58Ts,
      ),
      const PortfolioHolding(
        id: 'h_legacy',
        symbol: 'MIX-OLD',
        name: 'Legacy Combined',
        assetClass: PortfolioAssetClass.reksadanaSbn,
        broker: 'Bareksa',
        currency: Currency.idr,
        quantity: 10,
        avgCostNative: 500000,
        currentPriceNative: 510000,
        tradeFxRate: 1,
        ownerUserId: _v58OwnerA,
        updatedAt: _v58Ts,
      ),
      const PortfolioHolding(
        id: 'h_idx',
        symbol: 'BBCA',
        name: 'Bank Central Asia',
        assetClass: PortfolioAssetClass.idxStocks,
        broker: 'Stockbit',
        currency: Currency.idr,
        quantity: 1000,
        avgCostNative: 9000,
        currentPriceNative: 10200,
        tradeFxRate: 1,
        ownerUserId: _v58OwnerA,
        updatedAt: _v58Ts,
      ),
      const PortfolioHolding(
        id: 'h_us',
        symbol: 'VOO',
        name: 'Vanguard S&P 500',
        assetClass: PortfolioAssetClass.usGlobal,
        broker: 'IBKR',
        currency: Currency.usd,
        quantity: 5,
        avgCostNative: 480,
        currentPriceNative: 540,
        tradeFxRate: 15800,
        ownerUserId: _v58OwnerA,
        updatedAt: _v58Ts,
      ),
      const PortfolioHolding(
        id: 'h_gold',
        symbol: 'ANTAM',
        name: 'Antam Fine Gold',
        assetClass: PortfolioAssetClass.gold,
        broker: 'Pegadaian',
        currency: Currency.idr,
        quantity: 10,
        avgCostNative: 1300000,
        currentPriceNative: 1450000,
        tradeFxRate: 1,
        ownerUserId: _v58OwnerB,
        updatedAt: _v58Ts,
      ),
      const PortfolioHolding(
        id: 'h_btc',
        symbol: 'BTC',
        name: 'Bitcoin',
        assetClass: PortfolioAssetClass.crypto,
        broker: 'Pintu',
        currency: Currency.idr,
        quantity: 0.01,
        avgCostNative: 900000000,
        currentPriceNative: 1200000000,
        tradeFxRate: 1,
        ownerUserId: _v58OwnerA,
        updatedAt: _v58Ts,
      ),
      const PortfolioHolding(
        id: 'h_p2p',
        symbol: 'AMR-P2P',
        name: 'Amartha UMKM',
        assetClass: PortfolioAssetClass.p2pLending,
        broker: 'Amartha',
        currency: Currency.idr,
        quantity: 1,
        avgCostNative: 10000000,
        currentPriceNative: 10400000,
        tradeFxRate: 1,
        ownerUserId: _v58OwnerB,
        updatedAt: _v58Ts,
      ),
    ];
    for (final h in holdings) {
      await store.repository.upsertHolding(h);
    }
    await store.reload();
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

  group('v5.8 PortfolioGrouper Rp 0 Parity', () {
    test('9 classes + 2 RDNs reconcile to Rp 0 across all modes, sorts, and lenses', () async {
      final store = await buildStore(demo: false);
      try {
        await seedAllNineClassesAndTwoRdns(store);
        for (final lens in HouseholdLens.values) {
          store.setLens(lens);
          final comp = store.computed;
          final rdnEntries = store.visibleAccounts
              .where((a) => !a.isArchived && a.accountType == AccountType.rdn)
              .map(
                (a) => PortfolioRdnEntry(
                  account: a,
                  balanceIdr: comp.positions[a.id]?.balanceIdr ?? 0,
                ),
              )
              .toList();

          for (final mode in PortfolioGroupMode.values) {
            for (final sort in PortfolioSortMode.values) {
              final sections = PortfolioGrouper.buildGroups(
                valuations: comp.holdingValuations,
                summary: comp.portfolioSummary,
                rdnEntries: rdnEntries,
                portfolioTotalIdr: comp.portfolioTotalIdr,
                groupMode: mode,
                sortMode: sort,
              );
              final sumTotal =
                  sections.fold<int>(0, (acc, s) => acc + s.totalIdr);
              expect(
                sumTotal,
                comp.portfolioTotalIdr,
                reason: 'lens=$lens mode=$mode sort=$sort must match Rp 0',
              );

              if (mode == PortfolioGroupMode.riskTier) {
                expect(
                  sections.any(
                    (s) => s.title == PortfolioGrouper.rdnCashBucketKey,
                  ),
                  isFalse,
                );
                final cashTier = sections.firstWhere(
                  (s) => s.title == PortfolioRiskTier.cashYield.label,
                );
                expect(cashTier.rdnEntries, isNotEmpty);
              } else {
                expect(
                  sections.any(
                    (s) => s.title == PortfolioGrouper.rdnCashBucketKey,
                  ),
                  isTrue,
                );
              }
            }
          }
        }
      } finally {
        await store.repository.close();
        store.dispose();
      }
    });
  });

  group('v5.8 Coretax SPT & Tax Preset', () {
    test('maps Deposito 014, Reksadana 036, SBN 037, legacy 021 and 20% PPh Final', () async {
      final store = await buildStore(demo: false);
      try {
        await seedAllNineClassesAndTwoRdns(store);
        final snap = await store.repository.loadSnapshot();
        final report = CoretaxSptEngine.generateHistorical31Dec(
          snapshot: snap!,
          taxYear: 2026,
        );
        String codeForSymbol(String sym) => report.hartaRows
            .firstWhere((r) => r.namaHarta.startsWith('$sym -'))
            .kodeHarta;

        expect(codeForSymbol('KROM-DEP'), '014');
        expect(codeForSymbol('RDPU-SUC'), '036');
        expect(codeForSymbol('ORI026'), '037');
        expect(codeForSymbol('MIX-OLD'), '021');

        final tax = TradeTaxPreset.depositoInterest.compute(1000000);
        expect(tax.feeNative, 0);
        expect(tax.taxNative, 200000);
      } finally {
        await store.repository.close();
        store.dispose();
      }
    });
  });

  group('v5.8 Lossless SQLite Migration', () {
    test('widens legacy 6-class CHECK preserving rows, activities, and clean FKs', () async {
      final tmp = await Directory.systemTemp.createTemp('naives_v58_mig_');
      final dbPath = p.join(tmp.path, 'legacy_v57.db');
      try {
        _seedLegacySixClassDatabase(dbPath);

        // Confirm legacy DB rejects Deposito prior to migration.
        final rawBefore = sqlite3.open(dbPath);
        try {
          expect(
            () => rawBefore.execute('''
              INSERT INTO portfolio_holdings (id, symbol, name, asset_class, broker, currency, quantity, avg_cost_native, current_price_native, updated_at)
              VALUES ('h_probe', 'DEP', 'Probe', 'Deposito', 'Krom', 'IDR', 1, 1000, 1000, '$_v58Ts')
            '''),
            throwsA(isA<SqliteException>()),
          );
        } finally {
          rawBefore.close();
        }

        final repo = NaivesRepository(dbPathOverride: dbPath, clock: fixedClock);
        await repo.init();
        try {
          final snap = await repo.loadSnapshot();
          expect(snap, isNotNull);
          expect(
            snap!.holdings.map((h) => h.id).toSet(),
            containsAll({'h_legacy_idx', 'h_legacy_mix'}),
          );
          expect(
            snap.holdings.firstWhere((h) => h.id == 'h_legacy_mix').assetClass,
            PortfolioAssetClass.reksadanaSbn,
          );
          expect(
            snap.activities.any((a) => a.id == 'act_legacy_1'),
            isTrue,
          );

          // All 3 new asset classes insert cleanly after migration.
          for (final entry in [
            ('h_new_dep', 'DEP1', PortfolioAssetClass.deposito),
            ('h_new_rd', 'RD1', PortfolioAssetClass.reksadana),
            ('h_new_sbn', 'SBN1', PortfolioAssetClass.sbnObligasi),
          ]) {
            await repo.upsertHolding(PortfolioHolding(
              id: entry.$1,
              symbol: entry.$2,
              name: entry.$2,
              assetClass: entry.$3,
              broker: 'Test',
              currency: Currency.idr,
              quantity: 1,
              avgCostNative: 1000000,
              currentPriceNative: 1000000,
              tradeFxRate: 1,
              ownerUserId: _v58OwnerA,
              updatedAt: _v58Ts,
            ));
          }

          final fkIssues = await repo.driftDb.queryMaps('PRAGMA foreign_key_check');
          expect(fkIssues, isEmpty);
          final masterRows = await repo.driftDb.queryMaps(
            "SELECT name, sql FROM sqlite_master WHERE sql LIKE '%_rebuild_%'",
          );
          expect(masterRows, isEmpty);
        } finally {
          await repo.close();
        }
      } finally {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      }
    });
  });

  group('v5.8 SyncEngine Rolling-Upgrade Shield', () {
    test('defers Deposito holding & child activity on schema 55, flushes cleanly on 56', () async {
      final repo = NaivesRepository.inMemory(clock: fixedClock);
      await repo.init();
      await repo.loadOrSeed(includeDemoData: false);
      final gw = _V58SchemaGateway(schemaVersion: 55);
      final engine = SyncEngine(repository: repo, gateway: gw);
      try {
        await engine.init();
        expect(engine.needsV58PortfolioSqlUpgrade, isTrue);

        await repo.upsertHolding(const PortfolioHolding(
          id: 'h_idx_ok',
          symbol: 'BBRI',
          name: 'BRI',
          assetClass: PortfolioAssetClass.idxStocks,
          broker: 'Stockbit',
          currency: Currency.idr,
          quantity: 100,
          avgCostNative: 5000,
          currentPriceNative: 5200,
          tradeFxRate: 1,
          ownerUserId: _v58OwnerA,
          updatedAt: _v58Ts,
        ));
        await repo.upsertHolding(const PortfolioHolding(
          id: 'h_dep_defer',
          symbol: 'KROM-DEP',
          name: 'Krom Deposito',
          assetClass: PortfolioAssetClass.deposito,
          broker: 'Krom',
          currency: Currency.idr,
          quantity: 1,
          avgCostNative: 50000000,
          currentPriceNative: 50000000,
          tradeFxRate: 1,
          ownerUserId: _v58OwnerA,
          updatedAt: _v58Ts,
        ));
        await repo.recordPortfolioActivityAndUpdateHolding(
          activity: const PortfolioActivity(
            id: 'act_dep_div',
            holdingId: 'h_dep_defer',
            activityType: PortfolioActivityType.dividend,
            activityDate: '2026-12-27',
            quantity: 0,
            unitPriceNative: 250000,
            taxNative: 50000,
            fxRate: 1,
            ownerUserId: _v58OwnerA,
            createdAt: _v58Ts,
          ),
          liveUsdIdr: 16200,
        );

        await engine.flushPendingOps();
        expect(
          gw.upserts.any(
            (u) => u.table == 'portfolio_holdings' && u.row['id'] == 'h_idx_ok',
          ),
          isTrue,
        );
        expect(
          gw.upserts.any(
            (u) =>
                u.table == 'portfolio_holdings' && u.row['id'] == 'h_dep_defer',
          ),
          isFalse,
        );
        expect(
          gw.upserts.any(
            (u) =>
                u.table == 'portfolio_activities' &&
                u.row['id'] == 'act_dep_div',
          ),
          isFalse,
        );

        final opsAfter55 = await repo.loadPendingOps();
        expect(
          opsAfter55.every((op) => op.status != PendingOpStatus.failed),
          isTrue,
        );
        expect(
          opsAfter55.any((op) => op.entityId == 'h_dep_defer'),
          isTrue,
        );
        expect(
          opsAfter55.any((op) => op.entityId == 'act_dep_div'),
          isTrue,
        );

        // Upgrade remote schema -> v56 and confirm FK-safe flush.
        gw.schemaVersion = 56;
        await engine.syncNow();
        expect(engine.needsV58PortfolioSqlUpgrade, isFalse);

        final depHoldingIdx = gw.upserts.indexWhere(
          (u) =>
              u.table == 'portfolio_holdings' && u.row['id'] == 'h_dep_defer',
        );
        final depActIdx = gw.upserts.indexWhere(
          (u) =>
              u.table == 'portfolio_activities' && u.row['id'] == 'act_dep_div',
        );
        expect(depHoldingIdx, greaterThanOrEqualTo(0));
        expect(depActIdx, greaterThan(depHoldingIdx));
      } finally {
        engine.dispose();
        await repo.close();
      }
    });
  });

  group('v5.8 PortfolioTab & Smart Simple Mode Widget QA', () {
    for (final cfg in [
      (size: const Size(390, 844), dark: true, label: '390x844 Sumi'),
      (size: const Size(412, 915), dark: false, label: '412x915 Washi'),
    ]) {
      testWidgets('Investments tab controls render cleanly with zero overflows (${cfg.label})', (tester) async {
        tester.view.physicalSize = cfg.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = await buildStore(demo: false);
        try {
          await seedAllNineClassesAndTwoRdns(store);
          store.setWealthSub(1);

          await tester.pumpWidget(
            wrapThemed(
              PortfolioTab(
                store: store,
                onToast: (_, {onUndo}) {},
              ),
              dark: cfg.dark,
              size: cfg.size,
              textScale: 1.15,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('INVESTMENT CAPITAL'), findsOneWidget);
          expect(find.text('Asset Market P&L'), findsNothing);

          // Toggle calm 2-line hero details drawer.
          await tester.tap(find.byKey(const ValueKey('portfolio_hero_details_toggle')));
          await tester.pumpAndSettle();
          expect(find.text('Asset Market P&L'), findsOneWidget);
          expect(find.text('FX Translation P&L'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('portfolio_hero_details_toggle')));
          await tester.pumpAndSettle();
          expect(find.text('Asset Market P&L'), findsNothing);

          // Toggle Donut / Bar visualization.
          final donutBtn = find.byKey(const ValueKey('portfolio_alloc_donut'));
          await tester.ensureVisible(donutBtn);
          await tester.tap(donutBtn);
          await tester.pumpAndSettle();
          final barBtn = find.byKey(const ValueKey('portfolio_alloc_bar'));
          await tester.tap(barBtn);
          await tester.pumpAndSettle();

          // Filter to Deposito and clear.
          final depChip = find.byKey(const ValueKey('portfolio_filter_Deposito'));
          await tester.ensureVisible(depChip);
          await tester.tap(depChip);
          await tester.pumpAndSettle();
          expect(find.textContaining('Krom Deposito 6M'), findsOneWidget);
          await tester.tap(depChip);
          await tester.pumpAndSettle();

          // Switch group mode Class -> Tier -> Broker.
          expect(find.text('RDN / RDL Cash'), findsOneWidget);
          final tierBtn = find.descendant(
            of: find.byKey(const ValueKey('portfolio_group_bar')),
            matching: find.text('Tier'),
          );
          await tester.ensureVisible(tierBtn);
          await tester.tap(tierBtn);
          await tester.pumpAndSettle();
          expect(find.text('Cash & Yield'), findsOneWidget);

          final brokerBtn = find.descendant(
            of: find.byKey(const ValueKey('portfolio_group_bar')),
            matching: find.text('Broker'),
          );
          await tester.tap(brokerBtn);
          await tester.pumpAndSettle();
          expect(find.text('RDN / RDL Cash'), findsOneWidget);

          final classBtn = find.descendant(
            of: find.byKey(const ValueKey('portfolio_group_bar')),
            matching: find.text('Class'),
          );
          await tester.tap(classBtn);
          await tester.pumpAndSettle();

          // Collapse & expand Deposito group card.
          final depGroupHeader =
              find.byKey(const ValueKey('portfolio_group_Deposito'));
          await tester.ensureVisible(depGroupHeader);
          await tester.tap(depGroupHeader);
          await tester.pumpAndSettle();
          expect(find.textContaining('Krom Deposito 6M'), findsNothing);
          await tester.tap(depGroupHeader);
          await tester.pumpAndSettle();
          expect(find.textContaining('Krom Deposito 6M'), findsOneWidget);

          // Cycle sort pill.
          final sortPill = find.byKey(const ValueKey('portfolio_sort_pill'));
          await Scrollable.ensureVisible(
            tester.element(sortPill),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(sortPill);
          await tester.pumpAndSettle();
          expect(find.text('Return %'), findsOneWidget);
          await tester.tap(sortPill);
          await tester.pumpAndSettle();
          expect(find.text('A–Z'), findsOneWidget);

          expect(tester.takeException(), isNull);
        } finally {
          await store.repository.close();
          store.dispose();
        }
      });
    }

    testWidgets('showHoldingCrudSheet Deposito Smart Simple Mode saves durable holding with blank code', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await buildStore(demo: false);
      try {
        await tester.pumpWidget(
          wrapThemed(
            Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => showHoldingCrudSheet(
                    ctx,
                    store: store,
                    onToast: (_, {onUndo}) {},
                  ),
                  child: const Text('Open Holding Sheet'),
                ),
              ),
            ),
            dark: true,
            size: const Size(390, 844),
            textScale: 1.15,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Holding Sheet'));
        await tester.pumpAndSettle();

        // Switch Class dropdown to Deposito.
        await tester.tap(find.text('IDX Stocks').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Deposito').last);
        await tester.pumpAndSettle();

        // Qty & Frozen Trade-Date FX must be hidden; Principal & Current Value visible.
        expect(find.text('Qty'), findsNothing);
        expect(find.textContaining('Frozen Trade-Date FX'), findsNothing);
        expect(find.text('Principal (Rp)'), findsOneWidget);
        expect(find.text('Current Value (Rp)'), findsOneWidget);

        // Leave Code blank and enter Principal = 50000000.
        final principalField = find.widgetWithText(TextField, 'Principal (Rp)');
        await tester.enterText(principalField, '50000000');
        await tester.pumpAndSettle();

        final saveBtn = find.text('Add Holding');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final reloaded = await store.repository.loadSnapshot();
        final dep = reloaded!.holdings.firstWhere(
          (h) => h.assetClass == PortfolioAssetClass.deposito,
        );
        expect(dep.symbol, 'KROM-DEP');
        expect(dep.broker, 'Krom');
        expect(dep.quantity, 1.0);
        expect(dep.avgCostNative, 50000000);
        expect(dep.currentPriceNative, 50000000);
        expect(dep.currency, Currency.idr);
        expect(tester.takeException(), isNull);
      } finally {
        await store.repository.close();
        store.dispose();
      }
    });
  });
}
