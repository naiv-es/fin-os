import 'dart:math' as math;

import 'idr_formatters.dart';
import 'models.dart';
import 'wib_clock.dart';

/// Per-account computed position.
class AccountPosition {
  const AccountPosition({
    required this.accountId,
    required this.balanceIdr,
    required this.statementDebtIdr,
    required this.cicilanRemainingIdr,
    required this.availableLimitIdr,
    required this.utilizationPct,
  });

  final String accountId;

  /// For bank/ewallet/cash/clearing/rdn/fixed_asset: current book balance.
  /// For cc: total used credit (`statementDebtIdr + cicilanRemainingIdr`).
  /// For loan: remaining principal liability.
  final int balanceIdr;

  /// For cc: current statement debt (may be negative if refunded/overpaid — NEVER clamped).
  final int statementDebtIdr;

  /// For cc: unpaid cicilan principal locking limit and Net Worth immediately.
  final int cicilanRemainingIdr;

  /// For cc: `creditLimitIdr - balanceIdr`.
  final int availableLimitIdr;

  /// For cc: rounded utilization percentage (0..999).
  final int utilizationPct;
}

class HoldingValuation {
  const HoldingValuation({
    required this.holding,
    required this.marketValueIdr,
    required this.costBasisFrozenIdr,
    required this.marketPnlIdr,
    required this.fxPnlIdr,
    required this.totalPnlIdr,
    required this.nativeReturnPct,
  });

  final PortfolioHolding holding;
  final int marketValueIdr;
  final int costBasisFrozenIdr;
  final int marketPnlIdr;
  final int fxPnlIdr;
  final int totalPnlIdr;
  final double nativeReturnPct;
}

class MomCategoryDrift {
  const MomCategoryDrift({
    required this.categoryId,
    required this.currentIdr,
    required this.rollingAvgIdr,
    required this.deltaPct,
  });

  final String categoryId;
  final int currentIdr;
  final int rollingAvgIdr;
  final double deltaPct;
}

class ReconciliationClue {
  const ReconciliationClue({
    required this.kind,
    required this.message,
    this.amountIdr,
    this.relatedId,
  });

  final String kind; // recurring | cicilan | flip | pending | transfer_fee
  final String message;
  final int? amountIdr;
  final String? relatedId;
}

class ReconciliationDiagnosis {
  const ReconciliationDiagnosis({
    required this.accountId,
    required this.bookBalanceIdr,
    required this.actualBalanceIdr,
    required this.driftIdr,
    required this.clues,
  });

  final String accountId;
  final int bookBalanceIdr;
  final int actualBalanceIdr;
  final int driftIdr; // actual - book
  final List<ReconciliationClue> clues;
}

class SptExportBundle {
  const SptExportBundle({
    required this.asOfDate,
    required this.hartaCashBankRdnIdr,
    required this.hartaInvestmentsIdr,
    required this.hartaFixedAssetsIdr,
    required this.kewajibanCcCicilanIdr,
    required this.kewajibanLoansIdr,
    required this.csvContent,
    required this.markdownContent,
  });

  final String asOfDate;
  final int hartaCashBankRdnIdr;
  final int hartaInvestmentsIdr;
  final int hartaFixedAssetsIdr;
  final int kewajibanCcCicilanIdr;
  final int kewajibanLoansIdr;
  final String csvContent;
  final String markdownContent;

  int get totalHartaIdr =>
      hartaCashBankRdnIdr + hartaInvestmentsIdr + hartaFixedAssetsIdr;
  int get totalKewajibanIdr => kewajibanCcCicilanIdr + kewajibanLoansIdr;
}

class LedgerComputation {
  const LedgerComputation({
    required this.periodYm,
    this.lens = HouseholdLens.household,
    required this.positions,
    required this.liquidCashIdr,
    required this.rdnCashIdr,
    required this.shortTermDebtIdr,
    required this.longTermDebtIdr,
    required this.flipClearingBalanceIdr,
    required this.maxCcUtilizationPct,
    required this.holdingValuations,
    required this.holdingsMarketValueIdr,
    required this.costBasisFrozenIdr,
    required this.marketPnlIdr,
    required this.fxPnlIdr,
    required this.portfolioTotalIdr,
    required this.totalInvestableAssetsIdr,
    required this.totalInvestableLiabilitiesIdr,
    required this.investableNetWorthIdr,
    required this.fixedAssetsIdr,
    required this.idrExposureIdr,
    required this.usdExposureIdr,
    required this.allocationByClass,
    required this.incomeIdr,
    required this.coreExpenseIdr,
    required this.familySupportIdr,
    required this.totalExpenseIdr,
    required this.burnForFireIdr,
    required this.investedIdr,
    required this.surplusIdr,
    required this.untracedAbsIdr,
    required this.savingsRateBps,
    required this.tracingAccuracyBps,
    required this.runwayMonthsX10,
    required this.grade,
    required this.categorySpendIdr,
    required this.momDriftCallouts,
    required this.fireTargetIdr,
    required this.fireProgressPct,
    this.spouseTransferOutIdr = 0,
    this.spouseTransferInIdr = 0,
    this.eliminatedSpouseTransferIdr = 0,
  });

  final String periodYm;
  final HouseholdLens lens;
  final Map<String, AccountPosition> positions;
  final int liquidCashIdr;
  final int rdnCashIdr;
  final int shortTermDebtIdr;
  final int longTermDebtIdr;
  final int flipClearingBalanceIdr;
  final int maxCcUtilizationPct;
  final List<HoldingValuation> holdingValuations;
  final int holdingsMarketValueIdr;
  final int costBasisFrozenIdr;
  final int marketPnlIdr;
  final int fxPnlIdr;
  final int portfolioTotalIdr;
  final int totalInvestableAssetsIdr;
  final int totalInvestableLiabilitiesIdr;
  final int investableNetWorthIdr;
  final int fixedAssetsIdr;
  final int idrExposureIdr;
  final int usdExposureIdr;
  final Map<String, int> allocationByClass;
  final int incomeIdr;
  final int coreExpenseIdr;
  final int familySupportIdr;
  final int totalExpenseIdr;
  final int burnForFireIdr;
  final int investedIdr;
  final int surplusIdr;
  final int untracedAbsIdr;
  final int savingsRateBps;
  final int tracingAccuracyBps;
  final int runwayMonthsX10;
  final String grade;
  final Map<String, int> categorySpendIdr;
  final List<MomCategoryDrift> momDriftCallouts;
  final int fireTargetIdr;
  final double fireProgressPct;
  final int spouseTransferOutIdr;
  final int spouseTransferInIdr;
  final int eliminatedSpouseTransferIdr;

  int get netLiquidIdr => liquidCashIdr - shortTermDebtIdr;
  double get savingsRatePct => savingsRateBps / 100.0;
  double get tracingAccuracyPct => tracingAccuracyBps / 100.0;
  double get runwayMonths => runwayMonthsX10 / 10.0;
}

/// Pure Dart accounting engine enforcing every Naives Accountant v3/v4 invariant,
/// including 3-lens (`Me | Partner | Household`) ownership views and automatic
/// inter-spouse `spouse_transfer` elimination (`Net = Rp 0` in Consolidated view).
/// ZERO Flutter UI imports. Pure integer IDR math.
class NaivesLedgerEngine {
  static bool matchesOwnerLens({
    required String? ownerUserId,
    required HouseholdLens lens,
    required String? currentUserId,
  }) {
    if (lens == HouseholdLens.household) return true;
    final me = (currentUserId != null && currentUserId.isNotEmpty)
        ? currentUserId
        : null;
    if (lens == HouseholdLens.me) {
      if (me == null) return true;
      return ownerUserId == null || ownerUserId.isEmpty || ownerUserId == me;
    }
    // HouseholdLens.partner
    if (me == null) {
      return ownerUserId != null && ownerUserId.isNotEmpty;
    }
    return ownerUserId != null && ownerUserId.isNotEmpty && ownerUserId != me;
  }

  static List<Account> filterAccountsForLens({
    required List<Account> accounts,
    required HouseholdLens lens,
    String? currentUserId,
  }) {
    if (lens == HouseholdLens.household) return accounts;
    return accounts
        .where(
          (a) => matchesOwnerLens(
            ownerUserId: a.ownerUserId,
            lens: lens,
            currentUserId: currentUserId,
          ),
        )
        .toList();
  }

  static List<PortfolioHolding> filterHoldingsForLens({
    required List<PortfolioHolding> holdings,
    required HouseholdLens lens,
    String? currentUserId,
  }) {
    if (lens == HouseholdLens.household) return holdings;
    return holdings
        .where(
          (h) => matchesOwnerLens(
            ownerUserId: h.ownerUserId,
            lens: lens,
            currentUserId: currentUserId,
          ),
        )
        .toList();
  }

  static List<CicilanPlan> filterCicilanForLens({
    required List<CicilanPlan> plans,
    required Set<String> visibleAccountIds,
    required HouseholdLens lens,
  }) {
    if (lens == HouseholdLens.household) return plans;
    return plans
        .where((c) => visibleAccountIds.contains(c.ccAccountId))
        .toList();
  }

  static List<LedgerTransaction> filterTransactionsForLens({
    required List<LedgerTransaction> transactions,
    required Set<String> visibleAccountIds,
    required HouseholdLens lens,
    String? currentUserId,
  }) {
    if (lens == HouseholdLens.household) return transactions;
    return transactions.where((t) {
      if (currentUserId != null && currentUserId.isNotEmpty) {
        final authorId = (t.createdByUserId != null && t.createdByUserId!.isNotEmpty)
            ? t.createdByUserId
            : t.ownerUserId;
        if (authorId != null &&
            authorId.isNotEmpty &&
            matchesOwnerLens(
              ownerUserId: authorId,
              lens: lens,
              currentUserId: currentUserId,
            )) {
          return true;
        }
      }
      if (visibleAccountIds.contains(t.accountId)) return true;
      if (t.toAccountId != null && visibleAccountIds.contains(t.toAccountId)) {
        return true;
      }
      if (t.splits.any((sp) => visibleAccountIds.contains(sp.accountId))) {
        return true;
      }
      return false;
    }).toList();
  }

  static LedgerComputation compute({
    required NaivesLedgerSnapshot snapshot,
    required String periodYm,
    HouseholdLens lens = HouseholdLens.household,
    String? currentUserId,
  }) {
    final settings = snapshot.settings;
    final resolvedUserId = currentUserId ?? settings.ownerUserId;
    final categoryById = {for (final c in snapshot.categories) c.id: c};
    final visibleAccounts = filterAccountsForLens(
      accounts: snapshot.accounts,
      lens: lens,
      currentUserId: resolvedUserId,
    );
    final visibleAccountIds = {for (final a in visibleAccounts) a.id};
    final visibleHoldings = filterHoldingsForLens(
      holdings: snapshot.holdings,
      lens: lens,
      currentUserId: resolvedUserId,
    );
    final visibleTransactions = filterTransactionsForLens(
      transactions: snapshot.transactions,
      visibleAccountIds: visibleAccountIds,
      lens: lens,
      currentUserId: resolvedUserId,
    );
    final positions = <String, AccountPosition>{};

    // 1. Account balances with strict opening_balance_date cutoff anchor.
    // Compute positions across ALL snapshot accounts so individual account lookup
    // never misses, while balance-sheet totals strictly sum `visibleAccounts`.
    for (final a in snapshot.accounts) {
      final cutoff = a.openingBalanceDate;

      if (a.accountType == AccountType.cc) {
        var stmtDebt = a.openingBalanceIdr;
        for (final t in snapshot.transactions) {
          if (t.txDate.compareTo(cutoff) < 0) continue;

          if (t.splits.isNotEmpty) {
            for (final sp in t.splits) {
              if (sp.accountId == a.id) {
                if (t.txType.isInflow) {
                  stmtDebt -= sp.amountIdr;
                } else {
                  stmtDebt += sp.amountIdr;
                }
              }
            }
          } else if (t.accountId == a.id) {
            if (t.txType == TxType.expense ||
                t.txType == TxType.installmentBill) {
              stmtDebt += t.amountIdr + t.feeIdr;
            } else if (t.txType.isInflow) {
              // Refunds / cashback reduce statement debt cleanly (can go negative!).
              stmtDebt -= t.amountIdr;
            } else if (t.txType == TxType.reconciliationAdj) {
              stmtDebt += t.reconciliationSignedDeltaIdr;
            }
          }
          if (t.toAccountId == a.id && t.txType == TxType.ccPayment) {
            stmtDebt -= t.amountIdr;
          }
        }

        var cicilanRem = 0;
        for (final ci in snapshot.cicilanPlans) {
          if (ci.ccAccountId == a.id && !ci.isPaidOff) {
            cicilanRem += ci.remainingPrincipalIdr;
          }
        }

        // Never clamp stmtDebt with max(0, ...) so credit balances stay exact.
        final totalUsed = stmtDebt + cicilanRem;
        final limit = a.creditLimitIdr ?? 0;
        final avail = limit - totalUsed;
        final util = limit > 0
            ? ((totalUsed * 100) / limit).round().clamp(0, 999)
            : 0;

        positions[a.id] = AccountPosition(
          accountId: a.id,
          balanceIdr: totalUsed,
          statementDebtIdr: stmtDebt,
          cicilanRemainingIdr: cicilanRem,
          availableLimitIdr: avail,
          utilizationPct: util,
        );
      } else if (a.accountType == AccountType.fixedAsset) {
        positions[a.id] = AccountPosition(
          accountId: a.id,
          balanceIdr: a.openingBalanceIdr,
          statementDebtIdr: 0,
          cicilanRemainingIdr: 0,
          availableLimitIdr: 0,
          utilizationPct: 0,
        );
      } else if (a.accountType == AccountType.loan) {
        var remaining = a.openingBalanceIdr;
        for (final t in snapshot.transactions) {
          if (t.txDate.compareTo(cutoff) < 0) continue;
          if (t.toAccountId == a.id &&
              (t.txType == TxType.transfer || t.txType == TxType.ccPayment)) {
            remaining -= t.amountIdr;
          } else if (t.accountId == a.id &&
              t.txType == TxType.reconciliationAdj) {
            remaining += t.reconciliationSignedDeltaIdr;
          }
        }
        positions[a.id] = AccountPosition(
          accountId: a.id,
          balanceIdr: remaining,
          statementDebtIdr: remaining,
          cicilanRemainingIdr: 0,
          availableLimitIdr: 0,
          utilizationPct: 0,
        );
      } else {
        // bank | ewallet | cash | clearing | rdn
        var bal = a.openingBalanceIdr;
        for (final t in snapshot.transactions) {
          if (t.txDate.compareTo(cutoff) < 0) continue;

          if (t.splits.isNotEmpty) {
            for (final sp in t.splits) {
              if (sp.accountId == a.id) {
                bal += t.txType.isInflow ? sp.amountIdr : -sp.amountIdr;
              }
            }
          } else if (t.accountId == a.id) {
            if (t.txType.isInflow) {
              bal += t.amountIdr;
            } else if (t.txType == TxType.reconciliationAdj) {
              bal += t.reconciliationSignedDeltaIdr;
            } else {
              // expense, transfer, spouse_transfer, cc_payment, investment_funding, rdn_withdrawal
              bal -= (t.amountIdr + t.feeIdr);
            }
          }

          if (t.toAccountId == a.id &&
              (t.txType == TxType.transfer ||
                  t.txType == TxType.spouseTransfer ||
                  t.txType == TxType.investmentFunding ||
                  t.txType == TxType.rdnWithdrawal)) {
            bal += t.amountIdr;
          }
        }
        positions[a.id] = AccountPosition(
          accountId: a.id,
          balanceIdr: bal,
          statementDebtIdr: 0,
          cicilanRemainingIdr: 0,
          availableLimitIdr: 0,
          utilizationPct: 0,
        );
      }
    }

    // 2. Balance-sheet buckets (strictly excluding fixed_asset from Investable FIRE Net Worth).
    var liquidCash = 0;
    var rdnCash = 0;
    var shortTermDebt = 0;
    var longTermDebt = 0;
    var fixedAssets = 0;
    var flipBal = 0;
    var maxCcUtil = 0;

    for (final a in visibleAccounts) {
      final p = positions[a.id]!;
      switch (a.accountType) {
        case AccountType.cc:
          shortTermDebt += p.balanceIdr;
          if (p.utilizationPct > maxCcUtil) maxCcUtil = p.utilizationPct;
        case AccountType.rdn:
          rdnCash += p.balanceIdr;
        case AccountType.clearing:
          flipBal += p.balanceIdr;
          liquidCash += p.balanceIdr;
        case AccountType.bank:
        case AccountType.ewallet:
        case AccountType.cash:
          liquidCash += p.balanceIdr;
        case AccountType.fixedAsset:
          fixedAssets += p.balanceIdr;
        case AccountType.loan:
          longTermDebt += p.balanceIdr;
      }
    }

    // 3. Portfolio valuation separating Market P&L vs FX P&L via frozen trade_fx_rate.
    final holdingValuations = <HoldingValuation>[];
    var holdingsMv = 0;
    var costIdrFrozen = 0;
    var marketPnl = 0;
    var fxPnl = 0;
    var idrExposure = rdnCash;
    var usdExposure = 0;
    final alloc = <String, int>{};
    if (rdnCash > 0) {
      alloc['RDN / RDL Cash'] = rdnCash;
    }

    for (final h in visibleHoldings) {
      final curRate = h.currency == Currency.usd ? settings.usdIdr : 1;
      final trRate = h.currency == Currency.usd
          ? (h.tradeFxRate > 0 ? h.tradeFxRate : settings.usdIdr)
          : 1;

      final mv = (h.quantity * h.currentPriceNative * curRate).round();
      final cbFrozen = (h.quantity * h.avgCostNative * trRate).round();
      final mPnl =
          (h.quantity * (h.currentPriceNative - h.avgCostNative) * curRate)
              .round();
      final fPnl = (h.quantity * h.avgCostNative * (curRate - trRate)).round();
      final nativeRet = h.avgCostNative > 0
          ? ((h.currentPriceNative - h.avgCostNative) / h.avgCostNative) * 100.0
          : 0.0;

      holdingValuations.add(HoldingValuation(
        holding: h,
        marketValueIdr: mv,
        costBasisFrozenIdr: cbFrozen,
        marketPnlIdr: mPnl,
        fxPnlIdr: fPnl,
        totalPnlIdr: mv - cbFrozen,
        nativeReturnPct: nativeRet,
      ));

      holdingsMv += mv;
      costIdrFrozen += cbFrozen;
      marketPnl += mPnl;
      fxPnl += fPnl;

      if (h.currency == Currency.usd) {
        usdExposure += mv;
      } else {
        idrExposure += mv;
      }
      alloc[h.assetClass.dbValue] = (alloc[h.assetClass.dbValue] ?? 0) + mv;
    }

    final portfolioTotal = holdingsMv + rdnCash;
    final totalInvestableAssets = liquidCash + portfolioTotal;
    final totalInvestableLiabilities = shortTermDebt + longTermDebt;
    final investableNetWorth =
        totalInvestableAssets - totalInvestableLiabilities;

    // 4. Strict YYYY-MM period cashflow aggregation with inter-spouse elimination.
    var income = 0;
    var coreExp = 0;
    var familyExp = 0;
    var invested = 0;
    var untracedAbs = 0;
    var spouseOut = 0;
    var spouseIn = 0;
    var eliminatedSpouse = 0;
    final catSpend = <String, int>{};

    for (final t in snapshot.transactions) {
      if (!t.txDate.startsWith(periodYm)) continue;

      if (t.txType == TxType.spouseTransfer) {
        if (lens == HouseholdLens.household) {
          // Consolidated Household view eliminates inter-spouse principal (Net = Rp 0).
          eliminatedSpouse += t.amountIdr;
          if (t.feeIdr > 0) {
            coreExp += t.feeIdr;
            catSpend['fees'] = (catSpend['fees'] ?? 0) + t.feeIdr;
          }
        } else {
          final fromOwned = visibleAccountIds.contains(t.accountId);
          final toOwned =
              t.toAccountId != null && visibleAccountIds.contains(t.toAccountId);
          if (fromOwned && !toOwned) {
            spouseOut += t.amountIdr;
            familyExp += t.amountIdr;
            catSpend['spouse_transfer'] =
                (catSpend['spouse_transfer'] ?? 0) + t.amountIdr;
            if (t.feeIdr > 0) {
              coreExp += t.feeIdr;
              catSpend['fees'] = (catSpend['fees'] ?? 0) + t.feeIdr;
            }
          } else if (toOwned && !fromOwned) {
            spouseIn += t.amountIdr;
            income += t.amountIdr;
          } else if (fromOwned && toOwned) {
            eliminatedSpouse += t.amountIdr;
            if (t.feeIdr > 0) {
              coreExp += t.feeIdr;
              catSpend['fees'] = (catSpend['fees'] ?? 0) + t.feeIdr;
            }
          }
        }
        continue;
      }

      // Lens scoping for all non-spouse-transfer transactions.
      var effectiveAmount = t.amountIdr;
      var includeFee = true;
      if (lens != HouseholdLens.household) {
        if (t.splits.isNotEmpty) {
          effectiveAmount = t.splits
              .where((sp) => visibleAccountIds.contains(sp.accountId))
              .fold(0, (s, sp) => s + sp.amountIdr);
          includeFee = visibleAccountIds.contains(t.accountId);
          if (effectiveAmount == 0 && (!includeFee || t.feeIdr == 0)) continue;
        } else if (!visibleAccountIds.contains(t.accountId)) {
          continue;
        }
      }

      if (t.txType.isInflow) {
        income += effectiveAmount;
      } else if (t.txType == TxType.expense ||
          t.txType == TxType.installmentBill) {
        final cat = categoryById[t.categoryId];
        final isFamily = t.ownerScope == OwnerScope.familySupport ||
            t.categoryId == 'family' ||
            (cat != null && !cat.isCoreLiving && cat.id == 'family');
        if (isFamily) {
          familyExp += effectiveAmount;
        } else {
          coreExp += effectiveAmount;
        }
        catSpend[t.categoryId] =
            (catSpend[t.categoryId] ?? 0) + effectiveAmount;
      } else if (t.txType == TxType.reconciliationAdj) {
        if (t.isUntraced) {
          untracedAbs += effectiveAmount;
        }
        final signed = t.reconciliationSignedDeltaIdr;
        if (signed < 0) {
          final absDrift = signed.abs();
          coreExp += absDrift;
          catSpend['reconcile'] = (catSpend['reconcile'] ?? 0) + absDrift;
        }
      } else if (t.txType == TxType.investmentFunding) {
        invested += effectiveAmount;
      }

      if (includeFee && t.feeIdr > 0) {
        coreExp += t.feeIdr;
        catSpend['fees'] = (catSpend['fees'] ?? 0) + t.feeIdr;
      }
    }

    final totalExp = coreExp + familyExp;
    final burnForFire = settings.excludeFamilyFromFire ? coreExp : totalExp;
    final surplus = income - totalExp;

    // 5. Evaluation Scorecard (exact integer basis points & tenths of months).
    final savingsRateBps = income > 0
        ? (((income - burnForFire) * 10000) / income).round().clamp(-10000, 10000)
        : 0;
    final tracingAccuracyBps = totalExp > 0
        ? (((totalExp - untracedAbs) * 10000) / totalExp)
            .round()
            .clamp(0, 10000)
        : 10000;

    // 3-month rolling core burn for Emergency Runway.
    final prior3 = snapshot.monthlyClosings
        .where((c) => c.periodYm.compareTo(periodYm) < 0)
        .toList()
      ..sort((a, b) => b.periodYm.compareTo(a.periodYm));
    final burnSamples = <int>[
      for (final c in prior3.take(2))
        if (c.coreExpenseIdr > 0) c.coreExpenseIdr,
      if (coreExp > 0) coreExp else settings.coreMonthlyBudgetIdr,
    ];
    final avgCoreBurn = burnSamples.isEmpty
        ? math.max(1, settings.coreMonthlyBudgetIdr)
        : math.max(
            1,
            (burnSamples.reduce((a, b) => a + b) / burnSamples.length).round(),
          );
    final netLiquid = liquidCash - shortTermDebt;
    final runwayX10 = netLiquid <= 0
        ? 0
        : ((netLiquid * 10) / avgCoreBurn).round().clamp(0, 9990);

    final String grade;
    if (savingsRateBps >= 4000 &&
        tracingAccuracyBps >= 9500 &&
        maxCcUtil < 30) {
      grade = 'A';
    } else if (savingsRateBps >= 2500 &&
        tracingAccuracyBps >= 9000 &&
        maxCcUtil < 60) {
      grade = 'B';
    } else if (savingsRateBps >= 1000) {
      grade = 'C';
    } else {
      grade = 'D';
    }

    // 6. MoM Category Drift callouts (> +20% vs 3-month rolling average).
    final momDrifts = _computeMomCategoryDrift(
      transactions: visibleTransactions,
      periodYm: periodYm,
      currentCatSpend: catSpend,
    );

    final fireTarget = settings.fireAnnualExpenseIdr * 25;
    final firePct = fireTarget > 0
        ? ((investableNetWorth / fireTarget) * 100.0).clamp(0.0, 100.0)
        : 0.0;

    return LedgerComputation(
      periodYm: periodYm,
      lens: lens,
      positions: positions,
      liquidCashIdr: liquidCash,
      rdnCashIdr: rdnCash,
      shortTermDebtIdr: shortTermDebt,
      longTermDebtIdr: longTermDebt,
      flipClearingBalanceIdr: flipBal,
      maxCcUtilizationPct: maxCcUtil,
      holdingValuations: holdingValuations,
      holdingsMarketValueIdr: holdingsMv,
      costBasisFrozenIdr: costIdrFrozen,
      marketPnlIdr: marketPnl,
      fxPnlIdr: fxPnl,
      portfolioTotalIdr: portfolioTotal,
      totalInvestableAssetsIdr: totalInvestableAssets,
      totalInvestableLiabilitiesIdr: totalInvestableLiabilities,
      investableNetWorthIdr: investableNetWorth,
      fixedAssetsIdr: fixedAssets,
      idrExposureIdr: idrExposure,
      usdExposureIdr: usdExposure,
      allocationByClass: alloc,
      incomeIdr: income,
      coreExpenseIdr: coreExp,
      familySupportIdr: familyExp,
      totalExpenseIdr: totalExp,
      burnForFireIdr: burnForFire,
      investedIdr: invested,
      surplusIdr: surplus,
      untracedAbsIdr: untracedAbs,
      spouseTransferOutIdr: spouseOut,
      spouseTransferInIdr: spouseIn,
      eliminatedSpouseTransferIdr: eliminatedSpouse,
      savingsRateBps: savingsRateBps,
      tracingAccuracyBps: tracingAccuracyBps,
      runwayMonthsX10: runwayX10,
      grade: grade,
      categorySpendIdr: catSpend,
      momDriftCallouts: momDrifts,
      fireTargetIdr: fireTarget,
      fireProgressPct: firePct,
    );
  }

  static List<MomCategoryDrift> _computeMomCategoryDrift({
    required List<LedgerTransaction> transactions,
    required String periodYm,
    required Map<String, int> currentCatSpend,
  }) {
    final prevYms = {
      WibClock.shiftYm(periodYm, -1),
      WibClock.shiftYm(periodYm, -2),
      WibClock.shiftYm(periodYm, -3),
    };
    final prevTotals = <String, int>{};
    final prevMonthPresence = <String, Set<String>>{};

    for (final t in transactions) {
      if (t.txType != TxType.expense && t.txType != TxType.installmentBill) {
        continue;
      }
      if (t.txDate.length < 7) continue;
      final ym = t.txDate.substring(0, 7);
      if (!prevYms.contains(ym)) continue;
      prevTotals[t.categoryId] = (prevTotals[t.categoryId] ?? 0) + t.amountIdr;
      prevMonthPresence.putIfAbsent(t.categoryId, () => <String>{}).add(ym);
    }

    final callouts = <MomCategoryDrift>[];
    for (final entry in currentCatSpend.entries) {
      final histTotal = prevTotals[entry.key] ?? 0;
      final monthsCount = prevMonthPresence[entry.key]?.length ?? 0;
      if (histTotal <= 0 || monthsCount == 0) continue;
      final avg = (histTotal / monthsCount).round();
      if (avg <= 0) continue;
      final deltaPct = ((entry.value - avg) / avg) * 100.0;
      if (deltaPct > 20.0) {
        callouts.add(MomCategoryDrift(
          categoryId: entry.key,
          currentIdr: entry.value,
          rollingAvgIdr: avg,
          deltaPct: deltaPct,
        ));
      }
    }
    callouts.sort((a, b) => b.deltaPct.compareTo(a.deltaPct));
    return callouts;
  }

  /// Automatic Missing-Data Reconciliation ("Trace Gap Detector").
  static ReconciliationDiagnosis diagnoseReconciliation({
    required NaivesLedgerSnapshot snapshot,
    required LedgerComputation computed,
    required String accountId,
    required int actualBalanceIdr,
  }) {
    final account = snapshot.accounts.firstWhere((a) => a.id == accountId);
    final pos = computed.positions[accountId]!;
    final bookBal = account.accountType == AccountType.cc
        ? pos.statementDebtIdr
        : pos.balanceIdr;
    final drift = actualBalanceIdr - bookBal;
    final clues = <ReconciliationClue>[];

    if (drift != 0) {
      // 1. Unposted recurring bills due for this account.
      for (final r in snapshot.recurringRules) {
        if (r.isActive &&
            r.accountId == accountId &&
            r.lastPostedYm != computed.periodYm) {
          clues.add(ReconciliationClue(
            kind: 'recurring',
            message:
                'Unposted recurring bill: ${r.title} (${IdrFormatters.formatRp(r.amountIdr)})',
            amountIdr: r.amountIdr,
            relatedId: r.id,
          ));
        }
      }

      // 2. Unposted cicilan bills due on this credit card.
      if (account.accountType == AccountType.cc) {
        for (final ci in snapshot.cicilanPlans) {
          if (ci.ccAccountId == accountId &&
              !ci.isPaidOff &&
              ci.paidMonths < ci.totalMonths) {
            final postedThisMonth = snapshot.transactions.any((t) =>
                t.linkedCicilanId == ci.id &&
                t.txDate.startsWith(computed.periodYm));
            if (!postedThisMonth) {
              clues.add(ReconciliationClue(
                kind: 'cicilan',
                message:
                    'Unposted cicilan installment: ${ci.title} (${IdrFormatters.formatRp(ci.monthlyIdr)})',
                amountIdr: ci.monthlyIdr,
                relatedId: ci.id,
              ));
            }
          }
        }
      }

      // 3. Hanging Flip Clearing != Rp 0.
      if (computed.flipClearingBalanceIdr != 0) {
        clues.add(ReconciliationClue(
          kind: 'flip',
          message:
              'Flip Clearing rail is non-zero (${IdrFormatters.formatRp(computed.flipClearingBalanceIdr)}) — complete the clearing leg.',
          amountIdr: computed.flipClearingBalanceIdr,
          relatedId: 'flip',
        ));
      }

      // 4. Pending items in pending_captures matching account or exact drift amount.
      for (final pc in snapshot.pendingCaptures) {
        if (pc.status != PendingCaptureStatus.pending) continue;
        if (pc.suggestedAccountId == accountId ||
            pc.parsedAmountIdr == drift.abs()) {
          clues.add(ReconciliationClue(
            kind: 'pending',
            message:
                'Pending inbox alert: ${pc.parsedMerchant} (${IdrFormatters.formatRp(pc.parsedAmountIdr)})',
            amountIdr: pc.parsedAmountIdr,
            relatedId: pc.id,
          ));
        }
      }

      // 5. Exact BI-FAST (Rp 2.500) or online transfer (Rp 6.500) fee drift.
      final absDrift = drift.abs();
      if (absDrift == 2500) {
        clues.add(const ReconciliationClue(
          kind: 'transfer_fee',
          message: 'Exact match for Indonesian BI-FAST transfer fee (Rp 2.500)!',
          amountIdr: 2500,
        ));
      } else if (absDrift == 6500) {
        clues.add(const ReconciliationClue(
          kind: 'transfer_fee',
          message:
              'Exact match for Indonesian online interbank transfer fee (Rp 6.500)!',
          amountIdr: 6500,
        ));
      }
    }

    return ReconciliationDiagnosis(
      accountId: accountId,
      bookBalanceIdr: bookBal,
      actualBalanceIdr: actualBalanceIdr,
      driftIdr: drift,
      clues: clues,
    );
  }

  /// Generates SPT Tahunan 31 Dec Harta & Kewajiban CSV + Markdown export.
  /// Strictly separates Fixed Assets from Investable FIRE Net Worth.
  static SptExportBundle generateSptExport({
    required NaivesLedgerSnapshot snapshot,
    required LedgerComputation computed,
    required String asOfDate,
  }) {
    final cashBankRdn = computed.liquidCashIdr + computed.rdnCashIdr;
    final investments = computed.holdingsMarketValueIdr;
    final fixedAssets = computed.fixedAssetsIdr;
    final ccCicilan = computed.shortTermDebtIdr;
    final loans = computed.longTermDebtIdr;

    String esc(String s) => '"${s.replaceAll('"', '""')}"';

    final csv = StringBuffer(
      'Section,Category,Name,Institution_Or_Broker,As_Of_Date,Value_IDR\n',
    );
    for (final a in snapshot.accounts) {
      if (a.isArchived) continue;
      final bal = computed.positions[a.id]?.balanceIdr ?? 0;
      if (a.accountType == AccountType.bank ||
          a.accountType == AccountType.ewallet ||
          a.accountType == AccountType.cash ||
          a.accountType == AccountType.rdn ||
          a.accountType == AccountType.clearing) {
        csv.writeln(
          'Harta,Kas_Bank_RDN,${esc(a.name)},${esc(a.institution)},$asOfDate,$bal',
        );
      } else if (a.accountType == AccountType.fixedAsset) {
        csv.writeln(
          'Harta,Harta_Tetap_Kendaraan,${esc(a.name)},${esc(a.institution)},$asOfDate,$bal',
        );
      } else if (a.accountType == AccountType.cc) {
        csv.writeln(
          'Kewajiban,Kartu_Kredit_Cicilan,${esc(a.name)},${esc(a.institution)},$asOfDate,$bal',
        );
      } else if (a.accountType == AccountType.loan) {
        csv.writeln(
          'Kewajiban,Pinjaman_Jangka_Panjang,${esc(a.name)},${esc(a.institution)},$asOfDate,$bal',
        );
      }
    }
    for (final hv in computed.holdingValuations) {
      csv.writeln(
        'Harta,Investasi_${hv.holding.assetClass.dbValue.replaceAll(' ', '_')},'
        '${esc('${hv.holding.symbol} - ${hv.holding.name}')},'
        '${esc(hv.holding.broker)},$asOfDate,${hv.marketValueIdr}',
      );
    }

    final md = StringBuffer()
      ..writeln('# SPT Tahunan — Daftar Harta & Kewajiban ($asOfDate)')
      ..writeln()
      ..writeln('## Daftar Harta')
      ..writeln(
        '- **Kas, Bank, E-Wallet & RDN/RDL:** ${IdrFormatters.formatRp(cashBankRdn)}',
      )
      ..writeln(
        '- **Investasi (IDX, Global USD, Reksadana/SBN, Crypto, P2P):** ${IdrFormatters.formatRp(investments)}',
      )
      ..writeln(
        '- **Harta Tetap / Kendaraan (Excluded from FIRE):** ${IdrFormatters.formatRp(fixedAssets)}',
      )
      ..writeln(
        '- **Total Harta:** ${IdrFormatters.formatRp(cashBankRdn + investments + fixedAssets)}',
      )
      ..writeln()
      ..writeln('## Daftar Kewajiban')
      ..writeln(
        '- **Kartu Kredit & Unbilled Cicilan:** ${IdrFormatters.formatRp(ccCicilan)}',
      )
      ..writeln(
        '- **Pinjaman Jangka Panjang:** ${IdrFormatters.formatRp(loans)}',
      )
      ..writeln(
        '- **Total Kewajiban:** ${IdrFormatters.formatRp(ccCicilan + loans)}',
      )
      ..writeln()
      ..writeln('## Ringkasan Kekayaan Bersih')
      ..writeln(
        '- **Investable FIRE Net Worth (Excl. Fixed Assets):** ${IdrFormatters.formatRp(computed.investableNetWorthIdr)}',
      )
      ..writeln(
        '- **Total SPT Net Worth (Incl. Fixed Assets):** ${IdrFormatters.formatRp(computed.investableNetWorthIdr + fixedAssets)}',
      );

    return SptExportBundle(
      asOfDate: asOfDate,
      hartaCashBankRdnIdr: cashBankRdn,
      hartaInvestmentsIdr: investments,
      hartaFixedAssetsIdr: fixedAssets,
      kewajibanCcCicilanIdr: ccCicilan,
      kewajibanLoansIdr: loans,
      csvContent: csv.toString(),
      markdownContent: md.toString(),
    );
  }
}
