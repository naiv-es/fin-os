import 'dart:math' as math;

import 'ledger_engine.dart';
import 'models.dart';

/// Upcoming bill item for the next-30-days bills strip (recurring rules & loan installments).
class UpcomingBillItem {
  const UpcomingBillItem({
    required this.id,
    required this.title,
    required this.amountIdr,
    required this.dueDay,
    required this.isLoan,
    required this.isPosted,
    this.isShortTermLoan = false,
    this.isCreditCard = false,
    this.dueDateIso,
    this.isOverdue = false,
  });

  final String id;
  final String title;
  final int amountIdr;
  final int dueDay;
  final bool isLoan;
  final bool isPosted;
  final bool isShortTermLoan;
  final bool isCreditCard;
  final String? dueDateIso;
  final bool isOverdue;
}

/// Calm daily spending allowance:
/// `min((Net Free Spend Pool − Upcoming Unpaid Bills − Monthly Goal Reserves) ÷ Days Left, optional budget-cap daily)`.
class SafeToSpendResult {
  const SafeToSpendResult({
    required this.netFreeLiquidCashIdr,
    required this.upcomingUnpaidBillsIdr,
    required this.monthlyGoalReservesIdr,
    required this.spendablePoolIdr,
    required this.daysRemainingInMonth,
    required this.safeToSpendTodayIdr,
    this.budgetCapRemainingIdr,
    this.budgetCappedDailyIdr,
    this.isBudgetCapped = false,
  });

  final int netFreeLiquidCashIdr;
  final int upcomingUnpaidBillsIdr;
  final int monthlyGoalReservesIdr;
  final int spendablePoolIdr;
  final int daysRemainingInMonth;
  final int safeToSpendTodayIdr;
  final int? budgetCapRemainingIdr;
  final int? budgetCappedDailyIdr;
  final bool isBudgetCapped;
}

/// Truthful Overview health status replacing the misleading hardcoded alert ribbon.
class OverviewHealthStatus {
  const OverviewHealthStatus({
    required this.isAlert,
    required this.gradeGlyph,
    required this.headline,
    required this.subtitle,
  });

  final bool isAlert;
  final String gradeGlyph;
  final String headline;
  final String subtitle;
}

/// Simple 50/30/20 Needs / Wants / Future breakdown for everyday clarity.
class Budget503020 {
  const Budget503020({
    required this.needsIdr,
    required this.wantsIdr,
    required this.futureIdr,
    required this.needsPct,
    required this.wantsPct,
    required this.futurePct,
  });

  final int needsIdr;
  final int wantsIdr;
  final int futureIdr;
  final double needsPct;
  final double wantsPct;
  final double futurePct;
}

/// Pure-Dart everyday money mastery calculations (Safe-to-Spend, Upcoming Bills, 50/30/20).
/// Zero Flutter/Material/Supabase imports (Gate 1 compliant).
class DailyMasteryEngine {
  DailyMasteryEngine._();

  static int daysRemainingInMonth(String todayIso) {
    final parts = todayIso.split('-');
    if (parts.length < 3) return 15;
    final y = int.tryParse(parts[0]) ?? 2026;
    final m = (int.tryParse(parts[1]) ?? 12).clamp(1, 12);
    final d = (int.tryParse(parts[2]) ?? 1).clamp(1, 31);
    final lastDay = DateTime.utc(y, m + 1, 0).day;
    return math.max(1, lastDay - d + 1);
  }

  /// Evaluates an accurate, context-aware Overview status banner and grade seal.
  /// Avoids showing fake `'D'` before payday or blaming CC/Flip when neither is high.
  static OverviewHealthStatus evaluateOverviewHealth({
    required LedgerComputation computed,
    required String actorName,
    required bool isBudgetOverPace,
    required String Function(int) formatCompactRp,
    required String Function(int) formatBpsPercent,
  }) {
    final ccOverdue = computed.hasOverdueCc;
    final ccHigh = computed.maxCcUtilizationPct >= 60;
    final flipHanging = computed.flipClearingBalanceIdr != 0;
    final hasIncome = computed.earnedIncomeIdr > 0;
    final prePayday = !hasIncome && computed.totalExpenseIdr >= 0;
    final negativeSurplus = hasIncome && computed.surplusIdr < 0;

    final reasons = <String>[];
    if (ccOverdue) reasons.add('CC overdue');
    if (ccHigh) reasons.add('CC util ${computed.maxCcUtilizationPct}%');
    if (flipHanging) {
      reasons.add('Flip ${formatCompactRp(computed.flipClearingBalanceIdr)}');
    }
    if (negativeSurplus) {
      reasons.add('Deficit ${formatCompactRp(computed.surplusIdr)}');
    }
    if (isBudgetOverPace && !negativeSurplus) {
      reasons.add('Over core pace');
    }

    if (reasons.isNotEmpty) {
      final isHardAlert = ccOverdue || ccHigh || flipHanging || negativeSurplus;
      return OverviewHealthStatus(
        isAlert: isHardAlert,
        gradeGlyph: prePayday ? '•' : computed.grade,
        headline: reasons.first == 'Over core pace'
            ? 'Spending pace above target'
            : 'Attention: ${reasons.first}',
        subtitle: reasons.join(' • '),
      );
    }

    if (prePayday) {
      return OverviewHealthStatus(
        isAlert: false,
        gradeGlyph: '•',
        headline: 'Awaiting income, $actorName.',
        subtitle:
            'Tracing ${formatBpsPercent(computed.tracingAccuracyBps)} • ${computed.runwayMonths.toStringAsFixed(1)} mo runway',
      );
    }

    return OverviewHealthStatus(
      isAlert: false,
      gradeGlyph: computed.grade,
      headline: 'Good rhythm, $actorName.',
      subtitle:
          'Tracing ${formatBpsPercent(computed.tracingAccuracyBps)} • ${computed.runwayMonths.toStringAsFixed(1)} mo runway',
    );
  }

  static List<UpcomingBillItem> buildUpcomingBills({
    required Iterable<RecurringRule> rules,
    required Iterable<LoanPayable> loans,
    required Iterable<Transaction> transactions,
    required String periodYm,
    Iterable<Account> accounts = const [],
    Map<String, AccountPosition> positions = const {},
  }) {
    final items = <UpcomingBillItem>[];
    for (final r in rules) {
      if (r.isDeleted || !r.isActive || r.txType != TxType.expense) continue;
      final isPosted = r.lastPostedYm == periodYm;
      items.add(
        UpcomingBillItem(
          id: r.id,
          title: r.title,
          amountIdr: r.amountIdr,
          dueDay: r.dayOfMonth.clamp(1, 31),
          isLoan: false,
          isPosted: isPosted,
        ),
      );
    }

    final paidLoanIds = <String>{
      for (final t in transactions)
        if (!t.isDeleted &&
            t.txType == TxType.loanPayment &&
            t.linkedLoanId != null &&
            t.txDate.startsWith(periodYm))
          t.linkedLoanId!,
    };

    for (final l in loans) {
      if (l.isDeleted || l.isPaidOff || l.monthlyPaymentIdr <= 0) continue;
      items.add(
        UpcomingBillItem(
          id: l.id,
          title: l.name,
          amountIdr: l.monthlyPaymentIdr,
          dueDay: (l.dueDay ?? 15).clamp(1, 31),
          isLoan: true,
          isPosted: paidLoanIds.contains(l.id),
          isShortTermLoan: l.maturityTier == MaturityTier.shortTerm,
        ),
      );
    }

    for (final acc in accounts) {
      if (acc.isDeleted || acc.isArchived || acc.accountType != AccountType.cc) {
        continue;
      }
      final pos = positions[acc.id];
      if (pos == null || pos.billedDueIdr <= 0) continue;
      items.add(
        UpcomingBillItem(
          id: acc.id,
          title: acc.name,
          amountIdr: pos.billedDueIdr,
          dueDay: (acc.dueDay ?? 1).clamp(1, 31),
          isLoan: false,
          isCreditCard: true,
          isPosted: false,
          dueDateIso: pos.currentDueDateIso,
          isOverdue: pos.isStatementOverdue,
        ),
      );
    }

    items.sort((a, b) {
      if (a.isPosted != b.isPosted) return a.isPosted ? 1 : -1;
      if (a.isOverdue != b.isOverdue) return a.isOverdue ? -1 : 1;
      return a.dueDay.compareTo(b.dueDay);
    });
    return items;
  }

  static SafeToSpendResult computeSafeToSpend({
    required LedgerComputation computed,
    required Iterable<RecurringRule> rules,
    required Iterable<LoanPayable> loans,
    required Iterable<SavingsGoal> goals,
    required Iterable<Transaction> transactions,
    required String periodYm,
    required String todayIso,
    Iterable<Account> accounts = const [],
    int? monthlyBudgetCapIdr,
  }) {
    final bills = buildUpcomingBills(
      rules: rules,
      loans: loans,
      transactions: transactions,
      periodYm: periodYm,
      accounts: accounts,
      positions: computed.positions,
    );
    // Short-term loans & Credit Card billed statements are already 100% deducted
    // inside computed.shortTermDebtIdr; skip them here to avoid double-counting.
    final unpaidBills = bills
        .where((b) => !b.isPosted && !b.isShortTermLoan && !b.isCreditCard)
        .fold<int>(0, (s, b) => s + math.max(0, b.amountIdr));
    final goalReserves = goals
        .where((g) => !g.isDeleted && !g.isArchived)
        .fold<int>(0, (s, g) => s + math.max(0, g.monthlyAutoIdr));
    final daysLeft = daysRemainingInMonth(todayIso);
    // Strictly exclude protected Emergency Reserves (`reserveCashIdr`).
    final spendable =
        computed.netFreePoolCashIdr - unpaidBills - goalReserves;
    final cashPerDay = (spendable / daysLeft).round();

    int? budgetRem;
    int? budgetDaily;
    var capped = false;
    var effectivePerDay = cashPerDay;
    if (monthlyBudgetCapIdr != null && monthlyBudgetCapIdr > 0) {
      budgetRem = monthlyBudgetCapIdr - computed.coreExpenseIdr;
      budgetDaily = (budgetRem / daysLeft).round();
      if (budgetDaily < cashPerDay) {
        effectivePerDay = budgetDaily;
        capped = true;
      }
    }

    return SafeToSpendResult(
      netFreeLiquidCashIdr: computed.netFreePoolCashIdr,
      upcomingUnpaidBillsIdr: unpaidBills,
      monthlyGoalReservesIdr: goalReserves,
      spendablePoolIdr: spendable,
      daysRemainingInMonth: daysLeft,
      safeToSpendTodayIdr: effectivePerDay,
      budgetCapRemainingIdr: budgetRem,
      budgetCappedDailyIdr: budgetDaily,
      isBudgetCapped: capped,
    );
  }

  static Budget503020 compute503020({
    required LedgerComputation computed,
    required Iterable<CategoryItem> categories,
    required Iterable<SavingsGoal> goals,
  }) {
    final catById = {for (final c in categories) c.id: c};
    var needs = 0;
    var wants = 0;
    for (final entry in computed.categorySpendIdr.entries) {
      if (entry.value <= 0) continue;
      if (entry.key == 'spouse_transfer' || entry.key == 'reconcile') continue;
      final cat = catById[entry.key];
      if (entry.key == 'loan_interest' || entry.key == 'fees') {
        needs += entry.value;
      } else if (cat != null && cat.isEssential && cat.isCoreLiving) {
        needs += entry.value;
      } else {
        wants += entry.value;
      }
    }
    // Use actual retained cash savings (freeCashFlowIdr) rather than planned goal targets.
    final retainedCashSavings = math.max<int>(0, computed.freeCashFlowIdr);
    final future = math.max<int>(0, computed.netInvestedIdr) +
        math.max<int>(0, computed.debtPrincipalPaidIdr) +
        retainedCashSavings;
    final total = needs + wants + future;
    final denom = math.max<int>(total, computed.earnedIncomeIdr);
    if (denom <= 0) {
      return const Budget503020(
        needsIdr: 0,
        wantsIdr: 0,
        futureIdr: 0,
        needsPct: 0,
        wantsPct: 0,
        futurePct: 0,
      );
    }
    return Budget503020(
      needsIdr: needs,
      wantsIdr: wants,
      futureIdr: future,
      needsPct: (needs / denom) * 100.0,
      wantsPct: (wants / denom) * 100.0,
      futurePct: (future / denom) * 100.0,
    );
  }
}

typedef Transaction = LedgerTransaction;
