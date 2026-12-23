import '../models/finance_models.dart';
import '../money/money_math.dart';

class AccountPosition {
  const AccountPosition({
    required this.account,
    required this.balanceMinor,
    required this.statementDebtMinor,
    required this.cicilanPrincipalMinor,
  });

  final CashAccount account;

  /// For liquid accounts: positive available cash.
  /// For credit cards / paylater: total liability (statementDebt + remaining cicilan principal).
  final int balanceMinor;
  final int statementDebtMinor;
  final int cicilanPrincipalMinor;

  int get availableCreditMinor {
    if (!account.type.isLiability) return balanceMinor;
    return (account.creditLimitMinor - balanceMinor).clamp(
      0,
      account.creditLimitMinor,
    );
  }

  double get utilizationRatio {
    if (!account.type.isLiability || account.creditLimitMinor <= 0) return 0;
    return (balanceMinor / account.creditLimitMinor).clamp(0.0, 1.0);
  }
}

class HoldingValuation {
  const HoldingValuation({
    required this.asset,
    required this.quantityMicro,
    required this.avgCostMinor,
    required this.costBasisMinor,
    required this.marketValueMinor,
    required this.unrealizedPnlMinor,
    required this.realizedPnlMinor,
    required this.dividendsMinor,
    required this.marketValueIdr,
    required this.costBasisIdr,
  });

  final InvestmentAsset asset;
  final int quantityMicro;
  final int avgCostMinor;
  final int costBasisMinor;
  final int marketValueMinor;
  final int unrealizedPnlMinor;
  final int realizedPnlMinor;
  final int dividendsMinor;
  final int marketValueIdr;
  final int costBasisIdr;

  double get returnPercent =>
      costBasisMinor > 0 ? (unrealizedPnlMinor / costBasisMinor) * 100.0 : 0.0;
}

class NetWorthSummary {
  const NetWorthSummary({
    required this.liquidCashIdr,
    required this.shortTermDebtIdr,
    required this.netLiquidIdr,
    required this.portfolioIdr,
    required this.longTermDebtIdr,
    required this.trueNetWorthIdr,
    required this.monthlyIncomeIdr,
    required this.monthlyExpenseIdr,
    required this.monthlyInvestmentFundingIdr,
    required this.allocationByClassIdr,
  });

  final int liquidCashIdr;
  final int shortTermDebtIdr;
  final int netLiquidIdr;
  final int portfolioIdr;
  final int longTermDebtIdr;
  final int trueNetWorthIdr;
  final int monthlyIncomeIdr;
  final int monthlyExpenseIdr;
  final int monthlyInvestmentFundingIdr;
  final Map<AssetClass, int> allocationByClassIdr;

  int get monthlySavingsIdr => monthlyIncomeIdr - monthlyExpenseIdr;
}

class FireProjection {
  const FireProjection({
    required this.fireTargetIdr,
    required this.progressRatio,
    required this.yearsToFire,
    required this.reached,
  });

  final int fireTargetIdr;
  final double progressRatio;
  final int yearsToFire;
  final bool reached;
}

/// Pure, deterministic Two-Ledger accounting engine with zero floating-point drift.
class LedgerEngine {
  static Map<String, AccountPosition> computeAccountPositions(
    FinanceSnapshot snap,
  ) {
    final result = <String, AccountPosition>{};

    for (final acc in snap.accounts) {
      if (!acc.type.isLiability) {
        var bal = acc.openingBalanceMinor;
        for (final tx in snap.transactions) {
          if (tx.accountId == acc.id) {
            switch (tx.type) {
              case CashTxType.income:
                bal += tx.amountMinor;
              case CashTxType.expense:
              case CashTxType.transfer:
              case CashTxType.investmentFunding:
              case CashTxType.ccPayment:
              case CashTxType.installmentBill:
                bal -= tx.amountMinor;
            }
          }
          if (tx.toAccountId == acc.id && tx.type == CashTxType.transfer) {
            bal += tx.amountMinor;
          }
        }
        result[acc.id] = AccountPosition(
          account: acc,
          balanceMinor: bal,
          statementDebtMinor: 0,
          cicilanPrincipalMinor: 0,
        );
      } else {
        // Credit card / PayLater liability:
        // openingBalanceMinor = existing unpaid statement balance.
        var statementDebt = acc.openingBalanceMinor;
        for (final tx in snap.transactions) {
          if (tx.accountId == acc.id) {
            switch (tx.type) {
              case CashTxType.expense:
              case CashTxType.installmentBill:
                statementDebt += tx.amountMinor;
              case CashTxType.income:
                // Cashback or refund reduces card debt
                statementDebt -= tx.amountMinor;
              case CashTxType.transfer:
              case CashTxType.investmentFunding:
              case CashTxType.ccPayment:
                break;
            }
          }
          if (tx.toAccountId == acc.id && tx.type == CashTxType.ccPayment) {
            statementDebt -= tx.amountMinor;
          }
        }
        if (statementDebt < 0) statementDebt = 0;

        final remainingCicilan = snap.installments
            .where((p) => p.accountId == acc.id)
            .fold<int>(0, (sum, p) => sum + p.remainingPrincipalMinor);

        result[acc.id] = AccountPosition(
          account: acc,
          balanceMinor: statementDebt + remainingCicilan,
          statementDebtMinor: statementDebt,
          cicilanPrincipalMinor: remainingCicilan,
        );
      }
    }

    return result;
  }

  /// Replays chronological activities per asset using Weighted Average Cost & exact integer scaling.
  static List<HoldingValuation> computeHoldings(FinanceSnapshot snap) {
    final usdRate = snap.config.usdIdrRate;
    final list = <HoldingValuation>[];

    for (final asset in snap.assets) {
      final acts = snap.activities.where((a) => a.assetId == asset.id).toList()
        ..sort((a, b) => a.date.compareTo(b.date));

      var qtyMicro = 0;
      var totalCostMinor = 0;
      var realizedPnl = 0;
      var dividends = 0;

      for (final act in acts) {
        switch (act.type) {
          case ActivityType.buy:
            final gross =
                QuantityScale.valueMinor(act.quantityMicro, act.unitPriceMinor);
            qtyMicro += act.quantityMicro;
            totalCostMinor += gross + act.feeMinor + act.taxMinor;
          case ActivityType.sell:
            if (qtyMicro <= 0) break;
            final sellQty =
                act.quantityMicro > qtyMicro ? qtyMicro : act.quantityMicro;
            final avgUnit =
                QuantityScale.unitCostMinor(totalCostMinor, qtyMicro);
            final soldBasis = QuantityScale.valueMinor(sellQty, avgUnit);
            final proceeds =
                QuantityScale.valueMinor(sellQty, act.unitPriceMinor) -
                    act.feeMinor -
                    act.taxMinor;
            realizedPnl += proceeds - soldBasis;
            qtyMicro -= sellQty;
            totalCostMinor =
                (totalCostMinor - soldBasis).clamp(0, 9007199254740991);
          case ActivityType.dividend:
            final grossDiv = act.quantityMicro > 0
                ? QuantityScale.valueMinor(
                    act.quantityMicro,
                    act.unitPriceMinor,
                  )
                : act.unitPriceMinor;
            dividends += grossDiv - act.taxMinor - act.feeMinor;
          case ActivityType.fee:
            realizedPnl -= act.feeMinor > 0 ? act.feeMinor : act.unitPriceMinor;
          case ActivityType.tax:
            realizedPnl -= act.taxMinor > 0 ? act.taxMinor : act.unitPriceMinor;
        }
      }

      final avgCost = QuantityScale.unitCostMinor(totalCostMinor, qtyMicro);
      final marketVal =
          QuantityScale.valueMinor(qtyMicro, asset.currentPriceMinor);
      final unrealized = marketVal - totalCostMinor;

      list.add(
        HoldingValuation(
          asset: asset,
          quantityMicro: qtyMicro,
          avgCostMinor: avgCost,
          costBasisMinor: totalCostMinor,
          marketValueMinor: marketVal,
          unrealizedPnlMinor: unrealized,
          realizedPnlMinor: realizedPnl,
          dividendsMinor: dividends,
          marketValueIdr:
              MoneyMath.toIdrMinor(marketVal, asset.currency, usdRate),
          costBasisIdr:
              MoneyMath.toIdrMinor(totalCostMinor, asset.currency, usdRate),
        ),
      );
    }

    list.sort((a, b) => b.marketValueIdr.compareTo(a.marketValueIdr));
    return list;
  }

  /// Computes exact True Net Worth with Zero Double-Counting between Cashflow & Portfolio.
  static NetWorthSummary computeNetWorth(
    FinanceSnapshot snap, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final usdRate = snap.config.usdIdrRate;
    final positions = computeAccountPositions(snap);
    final holdings = computeHoldings(snap);

    var liquidCashIdr = 0;
    var shortTermDebtIdr = 0;

    for (final pos in positions.values) {
      final inIdr = MoneyMath.toIdrMinor(
        pos.balanceMinor,
        pos.account.currency,
        usdRate,
      );
      if (pos.account.type.isLiability) {
        shortTermDebtIdr += inIdr;
      } else {
        liquidCashIdr += inIdr;
      }
    }

    var portfolioIdr = 0;
    final byClass = <AssetClass, int>{};
    for (final h in holdings) {
      portfolioIdr += h.marketValueIdr;
      byClass[h.asset.assetClass] =
          (byClass[h.asset.assetClass] ?? 0) + h.marketValueIdr;
    }

    final longTermDebtIdr = snap.liabilities.fold<int>(
      0,
      (sum, l) =>
          sum +
          MoneyMath.toIdrMinor(l.remainingPrincipalMinor, l.currency, usdRate),
    );

    var monthInc = 0;
    var monthExp = 0;
    var monthInvFunding = 0;

    for (final tx in snap.transactions) {
      if (tx.date.year != current.year || tx.date.month != current.month) {
        continue;
      }
      final idr = MoneyMath.toIdrMinor(tx.amountMinor, tx.currency, usdRate);
      switch (tx.type) {
        case CashTxType.income:
          monthInc += idr;
        case CashTxType.expense:
        case CashTxType.installmentBill:
          monthExp += idr;
        case CashTxType.investmentFunding:
          monthInvFunding += idr;
        case CashTxType.transfer:
        case CashTxType.ccPayment:
          // Internal movement — never counted as income or expense!
          break;
      }
    }

    final netLiquid = liquidCashIdr - shortTermDebtIdr;
    final trueNetWorth = netLiquid + portfolioIdr - longTermDebtIdr;

    return NetWorthSummary(
      liquidCashIdr: liquidCashIdr,
      shortTermDebtIdr: shortTermDebtIdr,
      netLiquidIdr: netLiquid,
      portfolioIdr: portfolioIdr,
      longTermDebtIdr: longTermDebtIdr,
      trueNetWorthIdr: trueNetWorth,
      monthlyIncomeIdr: monthInc,
      monthlyExpenseIdr: monthExp,
      monthlyInvestmentFundingIdr: monthInvFunding,
      allocationByClassIdr: byClass,
    );
  }

  /// Monthly budget spent per category (counts `expense` and posted `installmentBill` only).
  static Map<String, int> computeMonthlyCategorySpend(
    FinanceSnapshot snap, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final usdRate = snap.config.usdIdrRate;
    final map = <String, int>{};
    for (final tx in snap.transactions) {
      if (tx.date.year != current.year || tx.date.month != current.month) {
        continue;
      }
      if (tx.type != CashTxType.expense &&
          tx.type != CashTxType.installmentBill) {
        continue;
      }
      final idr = MoneyMath.toIdrMinor(tx.amountMinor, tx.currency, usdRate);
      map[tx.category] = (map[tx.category] ?? 0) + idr;
    }
    return map;
  }

  static FireProjection computeFire(
    FinanceSnapshot snap,
    NetWorthSummary summary,
  ) {
    final swr = snap.config.fireSafeWithdrawalBps / 10000.0;
    final target = swr > 0
        ? (snap.config.fireAnnualExpenseIdr / swr).round()
        : snap.config.fireAnnualExpenseIdr * 25;
    final currentWealth = summary.trueNetWorthIdr;
    final ratio = target > 0 ? (currentWealth / target).clamp(0.0, 1.0) : 1.0;

    if (currentWealth >= target) {
      return FireProjection(
        fireTargetIdr: target,
        progressRatio: 1.0,
        yearsToFire: 0,
        reached: true,
      );
    }

    final annualReturn = snap.config.fireExpectedReturnBps / 10000.0;
    final annualContribution =
        (summary.monthlySavingsIdr > 0 ? summary.monthlySavingsIdr : 0) * 12;
    var balance = currentWealth.toDouble();
    var years = 0;
    while (balance < target && years < 60) {
      balance = balance * (1 + annualReturn) + annualContribution;
      years++;
    }
    return FireProjection(
      fireTargetIdr: target,
      progressRatio: ratio,
      yearsToFire: years,
      reached: false,
    );
  }
}
