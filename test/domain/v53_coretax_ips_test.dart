import 'package:fin_os/domain/coretax_spt_engine.dart';
import 'package:fin_os/domain/ips_rebalance_engine.dart';
import 'package:fin_os/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('v5.3 CoretaxSptEngine — Historical 31 Dec (PER-11/PJ/2025)', () {
    test('Time-travels strictly to YYYY-12-31, emits dual columns, and nets negative pool master offset', () {
      const settings = NaivesSettings(usdIdr: 16000);
      final snap = NaivesLedgerSnapshot(
        settings: settings,
        accounts: const [
          Account(
            id: 'bca',
            name: 'BCA Utama',
            institution: 'BCA',
            accountType: AccountType.bank,
            openingBalanceIdr: 10000000,
            openingBalanceDate: '2025-01-01',
            isInCashPool: true,
            createdAt: '2025-01-01T00:00:00+07:00',
            updatedAt: '2025-01-01T00:00:00+07:00',
          ),
          Account(
            id: 'pool_vian',
            name: 'Main Cash Pool',
            institution: 'Pool',
            accountType: AccountType.cash,
            openingBalanceIdr: 0,
            openingBalanceDate: '2020-01-01',
            isInCashPool: true,
            isPoolMaster: true,
            createdAt: '2025-01-01T00:00:00+07:00',
            updatedAt: '2025-01-01T00:00:00+07:00',
          ),
        ],
        categories: const [
          CategoryItem(
            id: 'meals',
            name: 'Meals',
            emoticon: '🍜',
            categoryGroup: CategoryGroup.expense,
          ),
        ],
        transactions: const [
          // 2025 pool expense -> -2.000.000 on pool master (must net against BCA!)
          LedgerTransaction(
            id: 'tx_2025',
            txDate: '2025-11-15',
            txType: TxType.expense,
            accountId: 'pool_vian',
            amountIdr: 2000000,
            categoryId: 'meals',
            merchant: 'Dinner',
            createdAt: '2025-11-15T12:00:00+07:00',
            updatedAt: '2025-11-15T12:00:00+07:00',
          ),
          // 2026 expense MUST be excluded from 2025-12-31 SPT!
          LedgerTransaction(
            id: 'tx_2026',
            txDate: '2026-01-05',
            txType: TxType.expense,
            accountId: 'bca',
            amountIdr: 5000000,
            categoryId: 'meals',
            merchant: 'Future Expense',
            createdAt: '2026-01-05T12:00:00+07:00',
            updatedAt: '2026-01-05T12:00:00+07:00',
          ),
          // 2025 loan payment (4M principal)
          LedgerTransaction(
            id: 'lp_2025',
            txDate: '2025-12-10',
            txType: TxType.loanPayment,
            accountId: 'bca',
            amountIdr: 4000000,
            linkedLoanId: 'loan_car',
            principalIdr: 4000000,
            interestIdr: 0,
            categoryId: 'meals',
            merchant: 'KKB Dec 2025',
            createdAt: '2025-12-10T12:00:00+07:00',
            updatedAt: '2025-12-10T12:00:00+07:00',
          ),
          // 2026 loan payment MUST be excluded from 2025-12-31 loan balance!
          LedgerTransaction(
            id: 'lp_2026',
            txDate: '2026-01-10',
            txType: TxType.loanPayment,
            accountId: 'bca',
            amountIdr: 4000000,
            linkedLoanId: 'loan_car',
            principalIdr: 4000000,
            interestIdr: 0,
            categoryId: 'meals',
            merchant: 'KKB Jan 2026',
            createdAt: '2026-01-10T12:00:00+07:00',
            updatedAt: '2026-01-10T12:00:00+07:00',
          ),
        ],
        cicilanPlans: const [],
        holdings: const [
          PortfolioHolding(
            id: 'h_bbca',
            symbol: 'BBCA.JK',
            name: 'BCA',
            assetClass: PortfolioAssetClass.idxStocks,
            broker: 'Stockbit',
            currency: Currency.idr,
            quantity: 0,
            avgCostNative: 0,
            currentPriceNative: 10000,
            tradeFxRate: 1,
            updatedAt: '2025-05-01T00:00:00+07:00',
          ),
        ],
        activities: const [
          PortfolioActivity(
            id: 'act_2025',
            holdingId: 'h_bbca',
            activityDate: '2025-05-01',
            activityType: PortfolioActivityType.buy,
            quantity: 100,
            unitPriceNative: 9000,
            createdAt: '2025-05-01T10:00:00+07:00',
          ),
          // 2026 buy MUST be excluded from 2025-12-31!
          PortfolioActivity(
            id: 'act_2026',
            holdingId: 'h_bbca',
            activityDate: '2026-02-01',
            activityType: PortfolioActivityType.buy,
            quantity: 500,
            unitPriceNative: 9500,
            createdAt: '2026-02-01T10:00:00+07:00',
          ),
        ],
        recurringRules: const [],
        monthlyClosings: const [],
        pendingCaptures: const [],
        reconciliationLogs: const [],
        fixedAssets: const [
          FixedAsset(
            id: 'fa_2025',
            name: 'Honda HR-V',
            assetCategory: FixedAssetCategory.vehicle,
            purchaseDate: '2025-03-01',
            purchasePriceIdr: 350000000,
            currentValueIdr: 310000000,
            sptCode: '043',
            createdAt: '2025-03-01T00:00:00+07:00',
            updatedAt: '2025-12-01T00:00:00+07:00',
          ),
          // 2026 asset MUST be excluded from 2025-12-31!
          FixedAsset(
            id: 'fa_2026',
            name: 'MacBook M5',
            assetCategory: FixedAssetCategory.techGear,
            purchaseDate: '2026-04-01',
            purchasePriceIdr: 40000000,
            currentValueIdr: 40000000,
            createdAt: '2026-04-01T00:00:00+07:00',
            updatedAt: '2026-04-01T00:00:00+07:00',
          ),
        ],
        loanPayables: const [
          LoanPayable(
            id: 'loan_car',
            name: 'KKB HR-V',
            lender: 'BCA Finance',
            loanType: LoanType.autoLoan,
            initialPrincipalIdr: 100000000,
            startDate: '2025-03-01',
            linkedAssetId: 'fa_2025',
            createdAt: '2025-03-01T00:00:00+07:00',
            updatedAt: '2025-03-01T00:00:00+07:00',
          ),
        ],
      );

      final report = CoretaxSptEngine.generateHistorical31Dec(
        snapshot: snap,
        taxYear: 2025,
        yearEndUsdIdr: 15800,
      );

      // BCA started 10M - 4M (lp_2025) = 6M; pool_vian was -2M -> netted to BCA = 4M, offset applied = 2M.
      expect(report.pooledOffsetAppliedIdr, 2000000);
      expect(report.hartaRows.every((r) => r.nilaiSaatIniIdr > 0), isTrue);

      // Only 2025 stock buy (100 shares @ 9000 cost, 10000 market).
      final stock = report.hartaRows.firstWhere((r) => r.kodeHarta == '031');
      expect(stock.hargaPerolehanIdr, 900000);
      expect(stock.nilaiSaatIniIdr, 1000000);

      // Only 2025 fixed asset (dual columns).
      final car = report.hartaRows.firstWhere((r) => r.kodeHarta == '043');
      expect(car.hargaPerolehanIdr, 350000000);
      expect(car.nilaiSaatIniIdr, 310000000);
      expect(report.hartaRows.any((r) => r.namaHarta == 'MacBook M5'), isFalse);

      // Loan remaining as of 2025-12-31 = 100M - 4M = 96M (excludes 2026 payment!).
      final loanRow = report.kewajibanRows.single;
      expect(loanRow.saldoAkhir31DesIdr, 96000000);

      expect(report.csvContent, contains('Harga_Perolehan_IDR,Nilai_Saat_Ini_31_Des_IDR'));
      expect(report.markdownContent, contains('PER-11/PJ/2025'));
    });
  });

  group('v5.3 IpsRebalanceEngine — Inflow Plan & Depreciation Helper', () {
    test('Directs new cash inflow strictly to underweight buckets without taxable sells', () {
      final plan = IpsRebalanceEngine.computeInflowPlan(
        allocationByClassIdr: const {
          'IDX Stocks': 50000000, // overweight
          'US / Global': 10000000, // underweight
          'Reksadana & SBN': 10000000, // underweight
        },
        targetsPct: const {
          'IDX Stocks': 30,
          'US / Global': 40,
          'Reksadana & SBN': 30,
        },
        newCashInflowIdr: 10000000,
      );
      final idxRow = plan.firstWhere((r) => r.bucketKey == 'IDX Stocks');
      expect(idxRow.suggestedInflowIdr, 0);
      final totalSuggested = plan.fold<int>(0, (s, r) => s + r.suggestedInflowIdr);
      expect((totalSuggested - 10000000).abs(), lessThanOrEqualTo(2));
    });

    test('Straight-line depreciation honors salvage floor (10%) and leaves purchasePriceIdr intact', () {
      const car = FixedAsset(
        id: 'fa_1',
        name: 'Car',
        assetCategory: FixedAssetCategory.vehicle,
        purchaseDate: '2025-01-01',
        purchasePriceIdr: 200000000,
        currentValueIdr: 200000000,
        depreciationRateBps: 2000, // 20% / yr
        createdAt: '2025-01-01T00:00:00+07:00',
        updatedAt: '2025-01-01T00:00:00+07:00',
      );
      final after1Yr = IpsRebalanceEngine.suggestedDepreciatedValue(car, '2026-01-01');
      expect(after1Yr, 160000000);
      final after10Yr = IpsRebalanceEngine.suggestedDepreciatedValue(car, '2035-01-01');
      expect(after10Yr, 20000000); // 10% salvage floor
    });
  });
}
