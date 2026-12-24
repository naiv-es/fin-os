import 'package:fin_os/domain/daily_mastery_engine.dart';
import 'package:fin_os/domain/ledger_engine.dart';
import 'package:fin_os/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('v5.4 DailyMasteryEngine — Safe-to-Spend, Upcoming Bills & 50/30/20', () {
    test('Computes exact Safe-to-Spend Today after unpaid bills and monthly goal reserves', () {
      const settings = NaivesSettings(usdIdr: 16200);
      final snap = NaivesLedgerSnapshot(
        settings: settings,
        accounts: const [
          Account(
            id: 'bca',
            name: 'BCA',
            institution: 'BCA',
            accountType: AccountType.bank,
            openingBalanceIdr: 10000000,
            openingBalanceDate: '2026-12-01',
            isInCashPool: true,
            createdAt: '2026-12-01T00:00:00+07:00',
            updatedAt: '2026-12-01T00:00:00+07:00',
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
          CategoryItem(
            id: 'fun',
            name: 'Fun',
            emoticon: '🎮',
            categoryGroup: CategoryGroup.expense,
            isEssential: false,
            isCoreLiving: false,
          ),
        ],
        transactions: const [
          LedgerTransaction(
            id: 't1',
            txDate: '2026-12-10',
            txType: TxType.income,
            accountId: 'bca',
            amountIdr: 10000000,
            categoryId: 'meals',
            merchant: 'Salary',
            createdAt: '2026-12-10T00:00:00+07:00',
            updatedAt: '2026-12-10T00:00:00+07:00',
          ),
          LedgerTransaction(
            id: 't2',
            txDate: '2026-12-12',
            txType: TxType.expense,
            accountId: 'bca',
            amountIdr: 5000000,
            categoryId: 'meals',
            merchant: 'Groceries',
            createdAt: '2026-12-12T00:00:00+07:00',
            updatedAt: '2026-12-12T00:00:00+07:00',
          ),
          LedgerTransaction(
            id: 't3',
            txDate: '2026-12-15',
            txType: TxType.expense,
            accountId: 'bca',
            amountIdr: 2000000,
            categoryId: 'fun',
            merchant: 'Concert',
            createdAt: '2026-12-15T00:00:00+07:00',
            updatedAt: '2026-12-15T00:00:00+07:00',
          ),
        ],
        cicilanPlans: const [],
        holdings: const [],
        activities: const [],
        recurringRules: const [
          RecurringRule(
            id: 'r1',
            title: 'Internet',
            accountId: 'bca',
            amountIdr: 500000,
            categoryId: 'meals',
            dayOfMonth: 28,
            isActive: true,
          ),
          RecurringRule(
            id: 'r2',
            title: 'Already Paid',
            accountId: 'bca',
            amountIdr: 300000,
            categoryId: 'meals',
            dayOfMonth: 5,
            lastPostedYm: '2026-12',
            isActive: true,
          ),
        ],
        monthlyClosings: const [],
        pendingCaptures: const [],
        reconciliationLogs: const [],
        savingsGoals: const [
          SavingsGoal(
            id: 'g1',
            name: 'Holiday',
            targetIdr: 20000000,
            monthlyAutoIdr: 1500000,
            createdAt: '2026-12-01T00:00:00+07:00',
            updatedAt: '2026-12-01T00:00:00+07:00',
          ),
        ],
      );

      final comp = NaivesLedgerEngine.compute(
        snapshot: snap,
        periodYm: '2026-12',
        asOfDateIso: '2026-12-22',
      );
      // Net free liquid cash = 10M + 10M - 5M - 2M = 13M
      // Unpaid bills = 500k (r2 already posted)
      // Goal reserves = 1.5M
      // Spendable = 13M - 500k - 1.5M = 11M
      // Days remaining in Dec from Dec 22 inclusive = 31 - 22 + 1 = 10 days
      final safe = DailyMasteryEngine.computeSafeToSpend(
        computed: comp,
        rules: snap.recurringRules,
        loans: snap.loanPayables,
        goals: snap.savingsGoals,
        transactions: snap.transactions,
        periodYm: '2026-12',
        todayIso: '2026-12-22',
      );
      expect(safe.upcomingUnpaidBillsIdr, 500000);
      expect(safe.monthlyGoalReservesIdr, 1500000);
      expect(safe.daysRemainingInMonth, 10);
      expect(safe.spendablePoolIdr, 11000000);
      expect(safe.safeToSpendTodayIdr, 1100000);

      final b50 = DailyMasteryEngine.compute503020(
        computed: comp,
        categories: snap.categories,
        goals: snap.savingsGoals,
      );
      expect(b50.needsIdr, 5000000);
      expect(b50.wantsIdr, 2000000);
      // Actual retained cash savings (income 10M - needs 5M - wants 2M = 3M), not planned goal target (1.5M).
      expect(b50.futureIdr, 3000000);
      expect(b50.needsPct, closeTo(50.0, 0.1));
      expect(b50.wantsPct, closeTo(20.0, 0.1));
      expect(b50.futurePct, closeTo(30.0, 0.1));
    });
  });
}
