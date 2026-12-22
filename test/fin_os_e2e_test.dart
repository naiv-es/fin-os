import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:fin_os/core/engine/ledger_engine.dart';
import 'package:fin_os/core/models/finance_models.dart';
import 'package:fin_os/core/money/money_math.dart';
import 'package:fin_os/core/repository/finance_repository.dart';
import 'package:fin_os/core/services/backup_crypto_service.dart';
import 'package:fin_os/core/services/receipt_ocr_service.dart';
import 'package:fin_os/core/services/security_service.dart';
import 'package:fin_os/core/state/fin_os_store.dart';
import 'package:fin_os/main.dart';

void main() {
  sqfliteFfiInit();

  group('1. Exact Math & Indonesian Parsers', () {
    test('parses Indonesian Rp, dot-thousands, comma decimals & dates', () {
      expect(MoneyMath.parseToMinor('Rp 1.250.000', CurrencyCode.idr), 1250000);
      expect(MoneyMath.parseToMinor('(250.000)', CurrencyCode.idr), -250000);
      expect(MoneyMath.parseToMinor('-Rp 54.500', CurrencyCode.idr), -54500);
      expect(MoneyMath.parseToMinor('1.250,50', CurrencyCode.usd), 125050);
      expect(MoneyMath.parseToMinor('\$1,250.75', CurrencyCode.usd), 125075);

      expect(
        MoneyMath.parseIndonesianDate('22/12/2026'),
        DateTime(2026, 12, 22),
      );
      expect(
        MoneyMath.parseIndonesianDate('22 Des 2026'),
        DateTime(2026, 12, 22),
      );
    });

    test('exact QuantityScale valuation avoids IEEE-754 drift', () {
      // 0.035 BTC @ $94,500.00 (9,450,000 cents) = $3,307.50 (330,750 cents)
      final qty = QuantityScale.fromDouble(0.035);
      final val = QuantityScale.valueMinor(qty, 9450000);
      expect(val, 330750);
    });
  });

  group('2. Two-Ledger Accounting Invariants (Zero Double-Counting)', () {
    test('CC & 12x Cicilan split maintains exact liability, budget & Net Worth',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('finos_cicilan_');
      final dbPath = p.join(tempDir.path, 'test.db');
      final repo = SqliteFinanceRepository(
        dbPathOverride: dbPath,
        databaseFactoryOverride: databaseFactoryFfi,
      );
      final store = FinOsStore(
        repository: repo,
        securityVault: InMemorySecurityVault(),
      );
      await store.init();

      final initialNw = store.netWorth.trueNetWorthIdr;
      final initialMonthSpend = store.netWorth.monthlyExpenseIdr;
      final initialCcAvail =
          store.accountPositions['acc_cc_bca']!.availableCreditMinor;
      final initialCcTotal = store.accountPositions['acc_cc_bca']!.balanceMinor;

      // Create Rp 12,000,000 12x cicilan -> immediate limit & NW drop, 0 current month budget spike
      await store.addInstallmentPlan(
        accountId: 'acc_cc_bca',
        title: 'MacBook 12x 0%',
        totalPrincipalMinor: 12000000,
        totalMonths: 12,
        category: 'Gadgets',
      );

      expect(
        store.accountPositions['acc_cc_bca']!.balanceMinor,
        initialCcTotal + 12000000,
      );
      expect(
        store.accountPositions['acc_cc_bca']!.availableCreditMinor,
        initialCcAvail - 12000000,
      );
      expect(store.netWorth.trueNetWorthIdr, initialNw - 12000000);
      expect(store.netWorth.monthlyExpenseIdr, initialMonthSpend);

      // Post Month 1 cicilan bill (Rp 1,000,000):
      // Remaining deferred cicilan drops 1M, statement due rises 1M -> total CC debt & NW unchanged!
      // Monthly budget spend increases by exactly Rp 1,000,000!
      final plan = store.snapshot.installments
          .firstWhere((i) => i.title == 'MacBook 12x 0%');
      await store.postNextInstallment(plan.id);

      expect(
        store.accountPositions['acc_cc_bca']!.balanceMinor,
        initialCcTotal + 12000000,
      );
      expect(store.netWorth.trueNetWorthIdr, initialNw - 12000000);
      expect(store.netWorth.monthlyExpenseIdr, initialMonthSpend + 1000000);

      // Pay Rp 1,000,000 from BCA Bank to BCA CC:
      // Cash drops 1M, CC debt drops 1M -> Net Worth & Monthly Spend stay IDENTICAL!
      final bcaBefore = store.accountPositions['acc_bca']!.balanceMinor;
      await store.payCreditCard(
        fromLiquidAccountId: 'acc_bca',
        toCardAccountId: 'acc_cc_bca',
        amountMinor: 1000000,
      );

      expect(
        store.accountPositions['acc_bca']!.balanceMinor,
        bcaBefore - 1000000,
      );
      expect(
        store.accountPositions['acc_cc_bca']!.balanceMinor,
        initialCcTotal + 11000000,
      );
      expect(store.netWorth.trueNetWorthIdr, initialNw - 12000000);
      expect(store.netWorth.monthlyExpenseIdr, initialMonthSpend + 1000000);

      await repo.close();
      await tempDir.delete(recursive: true);
    });

    test('Weighted Average Cost & Realized P&L match exact arithmetic', () {
      final d = DateTime(2026, 12, 1);
      final snap = FinanceSnapshot(
        config: AppConfig.defaults(),
        accounts: const [],
        transactions: const [],
        installments: const [],
        budgets: const [],
        assets: [
          InvestmentAsset(
            id: 'a1',
            symbol: 'BMRI.JK',
            name: 'Bank Mandiri',
            assetClass: AssetClass.idxStock,
            broker: 'Stockbit',
            currency: CurrencyCode.idr,
            currentPriceMinor: 12000,
            lastPriceUpdatedAt: d,
          ),
        ],
        activities: [
          InvestmentActivity(
            id: '1',
            assetId: 'a1',
            type: ActivityType.buy,
            quantityMicro: QuantityScale.fromDouble(1000),
            unitPriceMinor: 9000,
            date: d,
          ),
          InvestmentActivity(
            id: '2',
            assetId: 'a1',
            type: ActivityType.buy,
            quantityMicro: QuantityScale.fromDouble(1000),
            unitPriceMinor: 11000,
            date: d.add(const Duration(days: 1)),
          ),
          InvestmentActivity(
            id: '3',
            assetId: 'a1',
            type: ActivityType.sell,
            quantityMicro: QuantityScale.fromDouble(500),
            unitPriceMinor: 12000,
            date: d.add(const Duration(days: 2)),
          ),
        ],
        liabilities: const [],
        snapshots: const [],
        csvPresets: const [],
      );

      final h = LedgerEngine.computeHoldings(snap).first;
      expect(h.quantityMicro, QuantityScale.fromDouble(1500));
      expect(h.avgCostMinor, 10000);
      expect(h.costBasisMinor, 15000000);
      expect(h.marketValueMinor, 18000000);
      expect(h.unrealizedPnlMinor, 3000000);
      expect(h.realizedPnlMinor, 1000000);
    });
  });

  group('3. Real SQLite Persistence, AES-256-GCM Backups, CSV & OCR', () {
    test('persists across full SQLite close & reopen across all tables',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('finos_persist_');
      final dbPath = p.join(tempDir.path, 'finos.db');

      final repo1 = SqliteFinanceRepository(
        dbPathOverride: dbPath,
        databaseFactoryOverride: databaseFactoryFfi,
      );
      final store1 = FinOsStore(
        repository: repo1,
        securityVault: InMemorySecurityVault(),
      );
      await store1.init();

      await store1.addTransaction(
        accountId: 'acc_bca',
        type: CashTxType.expense,
        amountMinor: 275000,
        currency: CurrencyCode.idr,
        category: 'Food & Dining',
        merchant: 'SQLite Persistence Cafe',
      );
      await store1.updateAssetPrice('ast_bbca', 10800);
      await store1.recordMonthlyNetWorthSnapshot();
      final expectedNw = store1.netWorth.trueNetWorthIdr;
      await repo1.close();

      // Reopen fresh instance from the exact same SQLite database file
      final repo2 = SqliteFinanceRepository(
        dbPathOverride: dbPath,
        databaseFactoryOverride: databaseFactoryFfi,
      );
      final store2 = FinOsStore(
        repository: repo2,
        securityVault: InMemorySecurityVault(),
      );
      await store2.init();

      expect(
        store2.snapshot.transactions
            .any((t) => t.merchant == 'SQLite Persistence Cafe'),
        true,
      );
      expect(
        store2.snapshot.assets
            .firstWhere((a) => a.id == 'ast_bbca')
            .currentPriceMinor,
        10800,
      );
      expect(store2.netWorth.trueNetWorthIdr, expectedNw);

      await repo2.close();
      await tempDir.delete(recursive: true);
    });

    test('AES-256-GCM backup encrypts, rejects bad passphrase & restores',
        () async {
      final snap = FinanceSnapshot.starter();
      final encrypted = await BackupCryptoService.encryptSnapshot(
        snap,
        'SuperSecretPass123!',
      );
      expect(encrypted.contains('BCA Tahapan'), false);
      expect(encrypted.contains('finos-enc-v1'), true);

      await expectLater(
        () => BackupCryptoService.decryptSnapshot(encrypted, 'WrongPass999'),
        throwsA(anything),
      );

      final decrypted = await BackupCryptoService.decryptSnapshot(
        encrypted,
        'SuperSecretPass123!',
      );
      expect(decrypted.accounts.length, snap.accounts.length);
      expect(decrypted.assets.length, snap.assets.length);
    });

    test('Indonesian CSV importer parses split Debit/Credit & dedupes safely',
        () async {
      final store = FinOsStore(
        repository: InMemoryFinanceRepository(),
        securityVault: InMemorySecurityVault(),
      );
      await store.init();

      const rawCsv = 'Tanggal;Keterangan;Debit;Kredit\n'
          '20/12/2026;Kopi Tuku QRIS;Rp 42.000;\n'
          '21/12/2026;Refund Tokopedia;;Rp 150.000\n';

      const preset = CsvPreset(
        id: 'p_bca',
        name: 'BCA Split',
        delimiter: ';',
        hasHeader: true,
        dateColumn: 0,
        descriptionColumn: 1,
        debitColumn: 2,
        creditColumn: 3,
        defaultAccountId: 'acc_bca',
      );

      final first = await store.importCsv(rawCsv: rawCsv, preset: preset);
      expect(first.transactions.length, 2);
      expect(first.transactions.first.type, CashTxType.expense);
      expect(first.transactions.first.amountMinor, 42000);
      expect(first.transactions.last.type, CashTxType.income);
      expect(first.transactions.last.amountMinor, 150000);

      final second = await store.importCsv(rawCsv: rawCsv, preset: preset);
      expect(second.transactions.length, 0);
      expect(second.duplicateRows, 2);
    });

    test('BYOK Receipt OCR parses both Gemini and OpenRouter JSON responses',
        () async {
      final mockClient = MockClient((req) async {
        if (req.url.host.contains('generativelanguage')) {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'text':
                            '```json\n{"merchant":"Kopi Kenangan","date_iso":"2026-12-22","total_amount":48000,"currency":"IDR","category":"Food & Dining","summary":"2x Latte"}\n```',
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content':
                      '{"merchant":"Shell SPBU","date_iso":"2026-12-21","total_amount":185000,"currency":"IDR","category":"Transport","summary":"V-Power"}',
                },
              },
            ],
          }),
          200,
        );
      });

      final ocr = ReceiptOcrService(client: mockClient);
      final gemini = await ocr.parseReceiptImage(
        imageBytes: [1, 2, 3],
        mimeType: 'image/jpeg',
        config: AppConfig.defaults(),
        apiKey: 'test-key',
      );
      expect(gemini.merchant, 'Kopi Kenangan');
      expect(gemini.amountMinor, 48000);

      final openRouter = await ocr.parseReceiptImage(
        imageBytes: [1, 2, 3],
        mimeType: 'image/jpeg',
        config: AppConfig.defaults().copyWith(
          ocrProvider: 'openrouter',
          ocrBaseUrl: 'https://openrouter.ai/api/v1',
          ocrModel: 'google/gemini-2.5-flash',
        ),
        apiKey: 'test-key',
      );
      expect(openRouter.merchant, 'Shell SPBU');
      expect(openRouter.amountMinor, 185000);
    });
  });

  group('4. Frontend <-> SQLite Backend Integration', () {
    testWidgets(
        'Biometric lock, 5-tab navigation & Quick Capture write to SQLite',
        (tester) async {
      late Directory tempDir;
      late SqliteFinanceRepository repo;
      late FinOsStore store;

      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('finos_ui_');
        final dbPath = p.join(tempDir.path, 'ui.db');
        repo = SqliteFinanceRepository(
          dbPathOverride: dbPath,
          databaseFactoryOverride: databaseFactoryFfi,
        );
        final vault = InMemorySecurityVault();
        store = FinOsStore(repository: repo, securityVault: vault);
        await store.init();
        await store
            .updateConfig(store.config.copyWith(biometricLockEnabled: true));
        store.lockApp();
      });

      await tester.pumpWidget(FinOsApp(store: store));
      await tester.pumpAndSettle();

      // Biometric lock gate blocks access until unlocked
      expect(find.text('FinOS Locked'), findsOneWidget);
      await tester.tap(find.text('Unlock FinOS'));
      await tester.pumpAndSettle();

      expect(find.text('TRUE NET WORTH (ZERO DOUBLE-COUNT)'), findsOneWidget);

      // Navigate across all 5 tabs cleanly
      await tester.tap(find.text('Cash'));
      await tester.pumpAndSettle();
      expect(find.text('Cashflow & Cards'), findsOneWidget);

      await tester.tap(find.text('Portfolio').last);
      await tester.pumpAndSettle();
      expect(find.text('TOTAL PORTFOLIO VALUE'), findsOneWidget);

      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();
      expect(find.text('BYOK AI Receipt Scanner'), findsOneWidget);

      await tester.tap(find.text('Vault'));
      await tester.pumpAndSettle();
      expect(find.text('Biometric App Lock'), findsOneWidget);

      // Open Quick Capture FAB, enter real expense, confirm persisted in SQLite!
      await tester.tap(find.text('Log'));
      await tester.pumpAndSettle();
      expect(find.text('Quick Capture'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Amount (IDR)'),
        '99000',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Merchant / Note'),
        'UI Verified Ramen',
      );

      await tester.runAsync(() async {
        await tester.tap(find.text('Save Entry'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      FinanceSnapshot? reloaded;
      await tester.runAsync(() async {
        reloaded = await repo.loadSnapshot();
        await repo.close();
        await tempDir.delete(recursive: true);
      });

      expect(
        reloaded!.transactions.any(
          (t) => t.merchant == 'UI Verified Ramen' && t.amountMinor == 99000,
        ),
        true,
      );
    });
  });
}
