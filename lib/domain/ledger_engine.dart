import 'dart:math' as math;

import 'idr_formatters.dart';
import 'models.dart';
import 'portfolio_engine.dart';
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
    this.billedDueIdr = 0,
    this.unbilledCycleIdr = 0,
    this.lastStatementDateIso,
    this.nextStatementDateIso,
    this.currentDueDateIso,
    this.nextCycleDueDateIso,
    this.isStatementOverdue = false,
    this.daysUntilDue,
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

  /// For cc: closed-statement amount still unpaid after FIFO credits/payments.
  final int billedDueIdr;

  /// For cc: unbilled current-cycle net activity (`billedDueIdr + unbilledCycleIdr == statementDebtIdr`).
  final int unbilledCycleIdr;

  final String? lastStatementDateIso;
  final String? nextStatementDateIso;
  final String? currentDueDateIso;
  final String? nextCycleDueDateIso;
  final bool isStatementOverdue;

  /// Signed calendar days from `asOfDateIso` to `currentDueDateIso` (`0` = today, negative = overdue).
  final int? daysUntilDue;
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

/// Derived non-CC loan payable position (zero drift: always recomputed from ledger).
class LoanPosition {
  const LoanPosition({
    required this.loan,
    required this.remainingPrincipalIdr,
    required this.principalPaidIdr,
    required this.interestPaidIdr,
    required this.paymentCount,
    required this.isEffectivelyPaidOff,
  });

  final LoanPayable loan;
  final int remainingPrincipalIdr;
  final int principalPaidIdr;
  final int interestPaidIdr;
  final int paymentCount;
  final bool isEffectivelyPaidOff;
}

/// Fixed asset balance-sheet position with linked contra-loan netting.
class FixedAssetPosition {
  const FixedAssetPosition({
    required this.asset,
    required this.linkedLoanPrincipalIdr,
    required this.netEquityIdr,
    this.estimatedDepreciatedValueIdr,
  });

  final FixedAsset asset;
  final int linkedLoanPrincipalIdr;
  final int netEquityIdr;
  final int? estimatedDepreciatedValueIdr;
}

class LedgerComputation {
  const LedgerComputation({
    required this.periodYm,
    this.lens = HouseholdLens.household,
    required this.positions,
    required this.liquidCashIdr,
    this.pooledCashIdr = 0,
    this.reserveCashIdr = 0,
    required this.rdnCashIdr,
    required this.shortTermDebtIdr,
    this.shortTermPersonalPayablesIdr = 0,
    required this.longTermDebtIdr,
    this.assetBackedDebtIdr = 0,
    this.unsecuredLongTermDebtIdr = 0,
    this.underwaterAssetDebtIdr = 0,
    this.netFixedAssetEquityIdr = 0,
    this.loanPositions = const {},
    this.fixedAssetPositions = const {},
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
    this.totalAllLiabilitiesIdr = 0,
    this.totalFamilyNetWorthIdr = 0,
    required this.idrExposureIdr,
    required this.usdExposureIdr,
    required this.allocationByClass,
    required this.incomeIdr,
    this.earnedIncomeIdr = 0,
    required this.coreExpenseIdr,
    required this.familySupportIdr,
    required this.totalExpenseIdr,
    this.livingAndInterestExpenseIdr = 0,
    required this.burnForFireIdr,
    required this.investedIdr,
    this.grossInvestedIdr = 0,
    this.rdnWithdrawnIdr = 0,
    this.netInvestedIdr = 0,
    this.debtPrincipalPaidIdr = 0,
    this.loanInterestPaidIdr = 0,
    this.capExAssetPurchaseIdr = 0,
    required this.surplusIdr,
    this.economicSurplusIdr = 0,
    this.freeCashFlowIdr = 0,
    required this.untracedAbsIdr,
    required this.savingsRateBps,
    this.cashSavingsRateBps = 0,
    this.coreFireSavingsRateBps = 0,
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
    this.hasOverdueCc = false,
    this.portfolioSummary,
  });

  final String periodYm;
  final HouseholdLens lens;
  final Map<String, AccountPosition> positions;
  final int liquidCashIdr;
  final int pooledCashIdr;
  final int reserveCashIdr;
  final int rdnCashIdr;
  final int shortTermDebtIdr;
  final int shortTermPersonalPayablesIdr;
  final int longTermDebtIdr;
  final int assetBackedDebtIdr;
  final int unsecuredLongTermDebtIdr;
  final int underwaterAssetDebtIdr;
  final int netFixedAssetEquityIdr;
  final Map<String, LoanPosition> loanPositions;
  final Map<String, FixedAssetPosition> fixedAssetPositions;
  final int flipClearingBalanceIdr;
  final int maxCcUtilizationPct;
  final bool hasOverdueCc;
  final List<HoldingValuation> holdingValuations;
  final PortfolioSummary? portfolioSummary;
  final int holdingsMarketValueIdr;
  final int costBasisFrozenIdr;
  final int marketPnlIdr;
  final int fxPnlIdr;
  final int portfolioTotalIdr;
  final int totalInvestableAssetsIdr;
  final int totalInvestableLiabilitiesIdr;
  final int investableNetWorthIdr;
  final int fixedAssetsIdr;
  final int totalAllLiabilitiesIdr;
  final int totalFamilyNetWorthIdr;
  final int idrExposureIdr;
  final int usdExposureIdr;
  final Map<String, int> allocationByClass;
  final int incomeIdr;
  final int earnedIncomeIdr;
  final int coreExpenseIdr;
  final int familySupportIdr;
  final int totalExpenseIdr;
  final int livingAndInterestExpenseIdr;
  final int burnForFireIdr;
  final int investedIdr;
  final int grossInvestedIdr;
  final int rdnWithdrawnIdr;
  final int netInvestedIdr;
  final int debtPrincipalPaidIdr;
  final int loanInterestPaidIdr;
  final int capExAssetPurchaseIdr;
  final int surplusIdr;
  final int economicSurplusIdr;
  final int freeCashFlowIdr;
  final int untracedAbsIdr;
  final int savingsRateBps;
  final int cashSavingsRateBps;
  final int coreFireSavingsRateBps;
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
  int get netFreeLiquidCashIdr => liquidCashIdr - shortTermDebtIdr;
  int get netFreePoolCashIdr => pooledCashIdr - shortTermDebtIdr;
  double get savingsRatePct => savingsRateBps / 100.0;
  double get cashSavingsRatePct => cashSavingsRateBps / 100.0;
  double get coreFireSavingsRatePct => coreFireSavingsRateBps / 100.0;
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

  static List<FixedAsset> filterFixedAssetsForLens({
    required List<FixedAsset> assets,
    required HouseholdLens lens,
    String? currentUserId,
  }) {
    if (lens == HouseholdLens.household) return assets;
    return assets
        .where(
          (a) => matchesOwnerLens(
            ownerUserId: a.ownerUserId,
            lens: lens,
            currentUserId: currentUserId,
          ),
        )
        .toList();
  }

  static List<LoanPayable> filterLoanPayablesForLens({
    required List<LoanPayable> loans,
    required HouseholdLens lens,
    String? currentUserId,
  }) {
    if (lens == HouseholdLens.household) return loans;
    return loans
        .where(
          (l) => matchesOwnerLens(
            ownerUserId: l.ownerUserId,
            lens: lens,
            currentUserId: currentUserId,
          ),
        )
        .toList();
  }

  static List<RecurringRule> filterRecurringRulesForLens({
    required List<RecurringRule> rules,
    required Set<String> visibleAccountIds,
    required HouseholdLens lens,
    String? currentUserId,
  }) {
    if (lens == HouseholdLens.household) return rules;
    return rules.where((r) {
      final owner = r.ownerUserId?.trim() ?? '';
      if (owner.isNotEmpty) {
        return matchesOwnerLens(
          ownerUserId: owner,
          lens: lens,
          currentUserId: currentUserId,
        );
      }
      return visibleAccountIds.contains(r.accountId);
    }).toList();
  }

  /// Canonical profile owner of a transaction: prefers explicit transaction
  /// owner/author (`ownerUserId`, then `createdByUserId`) so expenses logged by
  /// a spouse are ALWAYS attributed to that spouse even if funded from a legacy
  /// shared-origin account. Falls back to the funding account's owner only when
  /// the transaction itself carries no owner/creator metadata.
  static String? resolveTransactionOwnerId({
    required LedgerTransaction tx,
    Map<String, Account>? accountById,
  }) {
    final owner = tx.ownerUserId?.trim() ?? '';
    if (owner.isNotEmpty) return owner;
    final creator = tx.createdByUserId?.trim() ?? '';
    if (creator.isNotEmpty) return creator;
    if (accountById != null) {
      final accOwner = accountById[tx.accountId]?.ownerUserId?.trim() ?? '';
      if (accOwner.isNotEmpty) return accOwner;
    }
    return null;
  }

  static List<LedgerTransaction> filterTransactionsForLens({
    required List<LedgerTransaction> transactions,
    required Set<String> visibleAccountIds,
    required HouseholdLens lens,
    String? currentUserId,
    Map<String, Account>? accountById,
  }) {
    if (lens == HouseholdLens.household) return transactions;
    return transactions.where((t) {
      // Inter-spouse transfers remain visible to BOTH sender and receiver so
      // each spouse sees their outflow/inflow leg in their personal ledger.
      if (t.txType == TxType.spouseTransfer) {
        if (visibleAccountIds.contains(t.accountId)) return true;
        if (t.toAccountId != null && visibleAccountIds.contains(t.toAccountId)) {
          return true;
        }
        final authorId = resolveTransactionOwnerId(
          tx: t,
          accountById: accountById,
        );
        return matchesOwnerLens(
          ownerUserId: authorId,
          lens: lens,
          currentUserId: currentUserId,
        );
      }

      // Strictly attribute non-spouse-transfer entries to the user who logged /
      // owns them when explicit owner/author metadata exists (never bleed a
      // spouse's logged expense into the partner's lens via funding account).
      final explicitOwner = (t.ownerUserId?.trim().isNotEmpty ?? false)
          ? t.ownerUserId!.trim()
          : ((t.createdByUserId?.trim().isNotEmpty ?? false)
              ? t.createdByUserId!.trim()
              : null);
      if (explicitOwner != null) {
        return matchesOwnerLens(
          ownerUserId: explicitOwner,
          lens: lens,
          currentUserId: currentUserId,
        );
      }
      if (accountById != null) {
        final accOwner = accountById[t.accountId]?.ownerUserId?.trim() ?? '';
        if (accOwner.isNotEmpty) {
          return matchesOwnerLens(
            ownerUserId: accOwner,
            lens: lens,
            currentUserId: currentUserId,
          );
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

  static DateTime? _parseIsoDate(String? raw) {
    if (raw == null || raw.length < 10) return null;
    final y = int.tryParse(raw.substring(0, 4));
    final m = int.tryParse(raw.substring(5, 7));
    final d = int.tryParse(raw.substring(8, 10));
    if (y == null || m == null || d == null) return null;
    return DateTime.utc(y, m, d);
  }

  static int? _estimateDepreciatedValue(FixedAsset asset, String periodYm) {
    if (asset.depreciationRateBps <= 0 || asset.purchasePriceIdr <= 0) {
      return null;
    }
    final purchased = _parseIsoDate(asset.purchaseDate);
    if (purchased == null) return null;
    final endDay = WibClock.daysInMonth(periodYm);
    final asOf = _parseIsoDate(WibClock.dateInYm(periodYm, endDay));
    if (asOf == null) return null;
    final days = asOf.difference(purchased).inDays;
    if (days <= 0) return asset.purchasePriceIdr;
    final years = days / 365.25;
    final rate = (asset.depreciationRateBps.clamp(0, 10000)) / 10000.0;
    final factor = math.pow(1.0 - rate, years).toDouble();
    final val = (asset.purchasePriceIdr * factor).round();
    return val < 0 ? 0 : val;
  }

  static bool _isCoreExpenseTx(
    LedgerTransaction t,
    Map<String, CategoryItem> categoryById,
  ) {
    if (t.txType == TxType.expense || t.txType == TxType.installmentBill) {
      final cat = categoryById[t.categoryId];
      final isFamily = t.ownerScope == OwnerScope.familySupport ||
          t.categoryId == 'family' ||
          (cat != null && !cat.isCoreLiving && cat.id == 'family');
      return !isFamily;
    }
    return false;
  }

  /// Deterministic Credit Card billing-cycle dates (`YYYY-MM-DD`) anchored to [asOfDateIso].
  /// If `dueDay > statementDay`, the due date falls in the same month as the statement cut;
  /// otherwise it falls in the following calendar month.
  static ({
    String lastStatementIso,
    String nextStatementIso,
    String? currentDueIso,
    String? nextCycleDueIso,
  }) computeCcCycleDates({
    required int statementDay,
    int? dueDay,
    required String asOfDateIso,
  }) {
    final safeStmtDay = statementDay.clamp(1, 31);
    final asOfYm =
        asOfDateIso.length >= 7 ? asOfDateIso.substring(0, 7) : '2026-12';
    final thisMonthStmt = WibClock.dateInYm(asOfYm, safeStmtDay);
    final String lastStmtIso;
    final String nextStmtIso;
    if (asOfDateIso.compareTo(thisMonthStmt) >= 0) {
      lastStmtIso = thisMonthStmt;
      nextStmtIso = WibClock.dateInYm(WibClock.shiftYm(asOfYm, 1), safeStmtDay);
    } else {
      lastStmtIso =
          WibClock.dateInYm(WibClock.shiftYm(asOfYm, -1), safeStmtDay);
      nextStmtIso = thisMonthStmt;
    }
    String? dueForStmt(String stmtIso) {
      if (dueDay == null) return null;
      final safeDue = dueDay.clamp(1, 31);
      final stmtYm = stmtIso.substring(0, 7);
      final dueYm = safeDue > safeStmtDay ? stmtYm : WibClock.shiftYm(stmtYm, 1);
      return WibClock.dateInYm(dueYm, safeDue);
    }

    return (
      lastStatementIso: lastStmtIso,
      nextStatementIso: nextStmtIso,
      currentDueIso: dueForStmt(lastStmtIso),
      nextCycleDueIso: dueForStmt(nextStmtIso),
    );
  }

  static LedgerComputation compute({
    required NaivesLedgerSnapshot snapshot,
    required String periodYm,
    HouseholdLens lens = HouseholdLens.household,
    String? currentUserId,
    String? asOfDateIso,
  }) {
    final resolvedAsOfDate = asOfDateIso ?? '$periodYm-28';
    final settings = snapshot.settings;
    final resolvedUserId = currentUserId ?? settings.ownerUserId;
    final categoryById = {for (final c in snapshot.categories) c.id: c};
    final accountById = {for (final a in snapshot.accounts) a.id: a};
    final activeTransactions =
        snapshot.transactions.where((t) => !t.isDeleted).toList();
    final activeAccounts =
        snapshot.accounts.where((a) => !a.isDeleted).toList();
    final activeHoldings =
        snapshot.holdings.where((h) => !h.isDeleted).toList();
    final activeCicilan =
        snapshot.cicilanPlans.where((c) => !c.isDeleted).toList();
    final activeFixedAssets = snapshot.fixedAssets
        .where((a) => !a.isDeleted && !a.isArchived)
        .toList();
    final activeLoans =
        snapshot.loanPayables.where((l) => !l.isDeleted).toList();

    final visibleAccounts = filterAccountsForLens(
      accounts: activeAccounts,
      lens: lens,
      currentUserId: resolvedUserId,
    );
    final visibleAccountIds = {for (final a in visibleAccounts) a.id};
    final visibleHoldings = filterHoldingsForLens(
      holdings: activeHoldings,
      lens: lens,
      currentUserId: resolvedUserId,
    );
    final visibleFixedAssets = filterFixedAssetsForLens(
      assets: activeFixedAssets,
      lens: lens,
      currentUserId: resolvedUserId,
    );
    final visibleLoans = filterLoanPayablesForLens(
      loans: activeLoans,
      lens: lens,
      currentUserId: resolvedUserId,
    );
    final visibleTransactions = filterTransactionsForLens(
      transactions: activeTransactions,
      visibleAccountIds: visibleAccountIds,
      lens: lens,
      currentUserId: resolvedUserId,
      accountById: accountById,
    );
    final positions = <String, AccountPosition>{};

    // 1. Account balances with strict opening_balance_date cutoff anchor.
    // Pre-bucket active transactions in ONE O(T) pass so balance computation scales
    // linearly instead of O(A x T). Each tx is added at most once per account ID.
    final txsByAccount = <String, List<LedgerTransaction>>{};
    for (final t in activeTransactions) {
      if (t.splits.isEmpty) {
        txsByAccount.putIfAbsent(t.accountId, () => []).add(t);
        final toId = t.toAccountId;
        if (toId != null && toId.isNotEmpty && toId != t.accountId) {
          txsByAccount.putIfAbsent(toId, () => []).add(t);
        }
      } else {
        final seen = <String>{t.accountId};
        final toId = t.toAccountId;
        if (toId != null && toId.isNotEmpty) seen.add(toId);
        for (final sp in t.splits) {
          if (!sp.isDeleted) seen.add(sp.accountId);
        }
        for (final accId in seen) {
          txsByAccount.putIfAbsent(accId, () => []).add(t);
        }
      }
    }

    // Compute positions across ALL active accounts so individual account lookup
    // never misses, while balance-sheet totals strictly sum `visibleAccounts`.
    for (final a in activeAccounts) {
      final cutoff = a.openingBalanceDate;
      final accTxs = txsByAccount[a.id] ?? const <LedgerTransaction>[];

      if (a.accountType == AccountType.cc) {
        var stmtDebt = a.openingBalanceIdr;
        final cycleDates = a.statementDay != null
            ? computeCcCycleDates(
                statementDay: a.statementDay!,
                dueDay: a.dueDay,
                asOfDateIso: resolvedAsOfDate,
              )
            : null;
        var closedStmt = 0;
        var postCharges = 0;
        var postCredits = 0;
        if (cycleDates != null) {
          final openingAnchor =
              cycleDates.currentDueIso ?? cycleDates.lastStatementIso;
          if (a.openingBalanceDate.compareTo(openingAnchor) <= 0) {
            closedStmt += a.openingBalanceIdr;
          } else if (a.openingBalanceIdr >= 0) {
            postCharges += a.openingBalanceIdr;
          } else {
            postCredits += a.openingBalanceIdr.abs();
          }
        }

        for (final t in accTxs) {
          if (t.txDate.compareTo(cutoff) < 0) continue;

          var txDelta = 0;
          if (t.splits.isNotEmpty) {
            for (final sp in t.splits) {
              if (sp.isDeleted) continue;
              if (sp.accountId == a.id) {
                if (t.txType.isInflow) {
                  txDelta -= sp.amountIdr;
                } else {
                  txDelta += sp.amountIdr;
                }
              }
            }
            // Fix A2: always charge transaction fee to primary account on split tender.
            if (t.feeIdr > 0 && t.accountId == a.id) {
              txDelta += t.feeIdr;
            }
          } else if (t.accountId == a.id) {
            if (t.txType == TxType.expense ||
                t.txType == TxType.installmentBill ||
                t.txType == TxType.loanPayment ||
                t.txType == TxType.assetPurchase) {
              txDelta += t.amountIdr + t.feeIdr;
            } else if (t.txType.isInflow) {
              // Refunds / cashback reduce statement debt cleanly (can go negative!).
              txDelta -= t.amountIdr;
            } else if (t.txType == TxType.reconciliationAdj) {
              txDelta += t.reconciliationSignedDeltaIdr;
            }
          }
          if (t.toAccountId == a.id && t.txType == TxType.ccPayment) {
            txDelta -= t.amountIdr;
          }

          stmtDebt += txDelta;
          if (cycleDates != null) {
            if (t.txDate.compareTo(cycleDates.lastStatementIso) <= 0) {
              closedStmt += txDelta;
            } else if (txDelta > 0) {
              postCharges += txDelta;
            } else if (txDelta < 0) {
              postCredits += txDelta.abs();
            }
          }
        }

        final int billedDue;
        final int unbilledCycle;
        if (cycleDates != null) {
          if (closedStmt > 0) {
            final applied = math.min(closedStmt, postCredits);
            billedDue = closedStmt - applied;
            final excessCredit = postCredits - applied;
            unbilledCycle = postCharges - excessCredit;
          } else {
            billedDue = 0;
            unbilledCycle = closedStmt + postCharges - postCredits;
          }
        } else {
          billedDue = stmtDebt > 0 ? stmtDebt : 0;
          unbilledCycle = stmtDebt < 0 ? stmtDebt : 0;
        }

        final currentDueIso = cycleDates?.currentDueIso;
        final isOverdue = billedDue > 0 &&
            currentDueIso != null &&
            resolvedAsOfDate.compareTo(currentDueIso) > 0;
        final dueDt = _parseIsoDate(currentDueIso);
        final asOfDt = _parseIsoDate(resolvedAsOfDate);
        final daysUntilDue = (dueDt != null && asOfDt != null)
            ? dueDt.difference(asOfDt).inDays
            : null;

        var cicilanRem = 0;
        for (final ci in activeCicilan) {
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
          billedDueIdr: billedDue,
          unbilledCycleIdr: unbilledCycle,
          lastStatementDateIso: cycleDates?.lastStatementIso,
          nextStatementDateIso: cycleDates?.nextStatementIso,
          currentDueDateIso: currentDueIso,
          nextCycleDueDateIso: cycleDates?.nextCycleDueIso,
          isStatementOverdue: isOverdue,
          daysUntilDue: daysUntilDue,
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
        for (final t in accTxs) {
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
        for (final t in accTxs) {
          if (t.txDate.compareTo(cutoff) < 0) continue;

          if (t.splits.isNotEmpty) {
            for (final sp in t.splits) {
              if (sp.isDeleted) continue;
              if (sp.accountId == a.id) {
                bal += t.txType.isInflow ? sp.amountIdr : -sp.amountIdr;
              }
            }
            // Fix A2: always deduct transaction fee from primary account on split tender.
            if (t.feeIdr > 0 && t.accountId == a.id) {
              bal -= t.feeIdr;
            }
          } else if (t.accountId == a.id) {
            if (t.txType.isInflow) {
              bal += t.amountIdr;
            } else if (t.txType == TxType.reconciliationAdj) {
              bal += t.reconciliationSignedDeltaIdr;
            } else {
              // expense, transfer, spouse_transfer, cc_payment, loan_payment,
              // asset_purchase, investment_funding, rdn_withdrawal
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

    // 2. Balance-sheet buckets (Liquid Cash Pool vs Reserves, CC, legacy Loans & Fixed Assets).
    var liquidCash = 0;
    var pooledCash = 0;
    var reserveCash = 0;
    var rdnCash = 0;
    var shortTermDebt = 0;
    var longTermDebt = 0;
    var legacyFixedAssets = 0;
    var flipBal = 0;
    var maxCcUtil = 0;
    var hasOverdueCc = false;

    for (final a in visibleAccounts) {
      // Archived accounts remain in `positions` for historical lookup and
      // unarchive preview, but NEVER inject ghost balances into live totals.
      if (a.isArchived) continue;
      final p = positions[a.id]!;
      switch (a.accountType) {
        case AccountType.cc:
          shortTermDebt += p.balanceIdr;
          if (p.utilizationPct > maxCcUtil) maxCcUtil = p.utilizationPct;
          if (p.isStatementOverdue) hasOverdueCc = true;
        case AccountType.rdn:
          rdnCash += p.balanceIdr;
        case AccountType.clearing:
          flipBal += p.balanceIdr;
          liquidCash += p.balanceIdr;
          if (a.isInCashPool) {
            pooledCash += p.balanceIdr;
          } else {
            reserveCash += p.balanceIdr;
          }
        case AccountType.bank:
        case AccountType.ewallet:
        case AccountType.cash:
          liquidCash += p.balanceIdr;
          if (a.isInCashPool) {
            pooledCash += p.balanceIdr;
          } else {
            reserveCash += p.balanceIdr;
          }
        case AccountType.fixedAsset:
          legacyFixedAssets += p.balanceIdr;
        case AccountType.loan:
          longTermDebt += p.balanceIdr;
      }
    }

    // 2b. Derived v5.1 Loan Payables (zero drift: recomputed directly from ledger transactions).
    final principalPaidByLoan = <String, int>{};
    final interestPaidByLoan = <String, int>{};
    final paymentCountByLoan = <String, int>{};
    for (final t in activeTransactions) {
      if (t.txType != TxType.loanPayment) continue;
      final loanId = t.linkedLoanId;
      if (loanId == null || loanId.isEmpty) continue;
      final hasSplit = t.principalIdr > 0 || t.interestIdr > 0;
      final pPaid = hasSplit ? t.principalIdr : t.amountIdr;
      final iPaid = hasSplit ? t.interestIdr : 0;
      principalPaidByLoan[loanId] = (principalPaidByLoan[loanId] ?? 0) + pPaid;
      interestPaidByLoan[loanId] = (interestPaidByLoan[loanId] ?? 0) + iPaid;
      paymentCountByLoan[loanId] = (paymentCountByLoan[loanId] ?? 0) + 1;
    }

    final loanPositions = <String, LoanPosition>{};
    for (final loan in activeLoans) {
      final pPaid = principalPaidByLoan[loan.id] ?? 0;
      final iPaid = interestPaidByLoan[loan.id] ?? 0;
      final count = paymentCountByLoan[loan.id] ?? 0;
      final rem = loan.isPaidOff
          ? 0
          : math.max(0, loan.initialPrincipalIdr - pPaid);
      loanPositions[loan.id] = LoanPosition(
        loan: loan,
        remainingPrincipalIdr: rem,
        principalPaidIdr: pPaid,
        interestPaidIdr: iPaid,
        paymentCount: count,
        isEffectivelyPaidOff: loan.isPaidOff || rem <= 0,
      );
    }

    // 2c. Fixed Assets + Q4A CPA Collateral Netting.
    // Asset-linked loans net against the linked asset's fair value first;
    // any underwater excess + 100% of unlinked loans hit Investable FIRE Net Worth.
    final visibleAssetById = {for (final a in visibleFixedAssets) a.id: a};
    final linkedLoanSumAllAssets = <String, int>{};
    for (final loan in activeLoans) {
      final lp = loanPositions[loan.id]!;
      if (lp.isEffectivelyPaidOff || lp.remainingPrincipalIdr <= 0) continue;
      final assetId = loan.linkedAssetId;
      if (assetId != null && assetId.isNotEmpty) {
        linkedLoanSumAllAssets[assetId] =
            (linkedLoanSumAllAssets[assetId] ?? 0) + lp.remainingPrincipalIdr;
      }
    }

    final fixedAssetPositions = <String, FixedAssetPosition>{};
    for (final asset in activeFixedAssets) {
      final linkedDebt = linkedLoanSumAllAssets[asset.id] ?? 0;
      fixedAssetPositions[asset.id] = FixedAssetPosition(
        asset: asset,
        linkedLoanPrincipalIdr: linkedDebt,
        netEquityIdr: asset.currentValueIdr - linkedDebt,
        estimatedDepreciatedValueIdr:
            _estimateDepreciatedValue(asset, periodYm),
      );
    }

    var shortTermPersonalPayables = 0;
    var unsecuredLongTermDebt = 0;
    var assetBackedDebt = 0;
    final linkedLoanSumVisible = <String, int>{};
    for (final loan in visibleLoans) {
      final lp = loanPositions[loan.id]!;
      if (lp.isEffectivelyPaidOff || lp.remainingPrincipalIdr <= 0) continue;
      final rem = lp.remainingPrincipalIdr;
      final assetId = loan.linkedAssetId;
      if (assetId != null && visibleAssetById.containsKey(assetId)) {
        assetBackedDebt += rem;
        linkedLoanSumVisible[assetId] =
            (linkedLoanSumVisible[assetId] ?? 0) + rem;
      } else if (loan.maturityTier == MaturityTier.shortTerm) {
        shortTermPersonalPayables += rem;
      } else {
        unsecuredLongTermDebt += rem;
      }
    }

    shortTermDebt += shortTermPersonalPayables;
    longTermDebt += unsecuredLongTermDebt;

    var fixedAssetsV5 = 0;
    var underwaterAssetDebt = 0;
    var positiveFixedAssetEquity = 0;
    for (final asset in visibleFixedAssets) {
      fixedAssetsV5 += asset.currentValueIdr;
      final linkedDebt = linkedLoanSumVisible[asset.id] ?? 0;
      if (linkedDebt > asset.currentValueIdr) {
        underwaterAssetDebt += (linkedDebt - asset.currentValueIdr);
      } else {
        positiveFixedAssetEquity += (asset.currentValueIdr - linkedDebt);
      }
    }

    final fixedAssets = legacyFixedAssets + fixedAssetsV5;
    final netFixedAssetEquity = legacyFixedAssets + positiveFixedAssetEquity;

    // 3. Event-sourced Portfolio Replay separating Market P&L, FX P&L, Realized P&L, Dividends, Fees, Taxes & XIRR.
    final rdnAccounts = visibleAccounts
        .where((a) => !a.isArchived && a.accountType == AccountType.rdn)
        .toList();
    final portfolioSummary = PortfolioReplayEngine.summarize(
      holdings: visibleHoldings,
      activities: snapshot.activities,
      liveUsdIdr: settings.usdIdr,
      asOfDateIso: resolvedAsOfDate,
      rdnAccounts: rdnAccounts,
      rdnBalancesById: {
        for (final a in rdnAccounts) a.id: positions[a.id]?.balanceIdr ?? 0,
      },
    );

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
      final res = portfolioSummary.holdingResults[h.id]!;
      final syncedHolding = res.isEventSourced
          ? h.copyWith(
              quantity: res.quantity,
              avgCostNative: res.avgCostNative,
              tradeFxRate: res.tradeFxRate,
            )
          : h;

      holdingValuations.add(HoldingValuation(
        holding: syncedHolding,
        marketValueIdr: res.marketValueIdr,
        costBasisFrozenIdr: res.costBasisFrozenIdr,
        marketPnlIdr: res.unrealizedMarketPnlIdr,
        fxPnlIdr: res.unrealizedFxPnlIdr,
        totalPnlIdr: res.marketValueIdr - res.costBasisFrozenIdr,
        nativeReturnPct: res.nativeReturnPct,
      ));

      holdingsMv += res.marketValueIdr;
      costIdrFrozen += res.costBasisFrozenIdr;
      marketPnl += res.unrealizedMarketPnlIdr;
      fxPnl += res.unrealizedFxPnlIdr;

      if (h.currency == Currency.usd) {
        usdExposure += res.marketValueIdr;
      } else {
        idrExposure += res.marketValueIdr;
      }
      alloc[h.assetClass.dbValue] =
          (alloc[h.assetClass.dbValue] ?? 0) + res.marketValueIdr;
    }

    final portfolioTotal = holdingsMv + rdnCash;
    final totalInvestableAssets = liquidCash + portfolioTotal;
    final totalInvestableLiabilities =
        shortTermDebt + longTermDebt + underwaterAssetDebt;
    final investableNetWorth =
        totalInvestableAssets - totalInvestableLiabilities;
    final totalAllLiabilities = shortTermDebt + longTermDebt + assetBackedDebt;
    final totalFamilyNetWorth =
        liquidCash + portfolioTotal + fixedAssets - totalAllLiabilities;

    // 4. Strict YYYY-MM period cashflow aggregation with inter-spouse elimination.
    var income = 0;
    var coreExp = 0;
    var familyExp = 0;
    var grossInvested = 0;
    var rdnWithdrawn = 0;
    var debtPrincipalPaid = 0;
    var loanInterestPaid = 0;
    var capExAssetPurchase = 0;
    var untracedAbs = 0;
    var spouseOut = 0;
    var spouseIn = 0;
    var eliminatedSpouse = 0;
    final catSpend = <String, int>{};

    for (final t in activeTransactions) {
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

      // Lens scoping for all non-spouse-transfer transactions:
      // Strictly attribute by transaction owner/creator (`ownerUserId ?? createdByUserId`)
      // with fallback to funding account owner, so expenses logged by Shella are
      // ALWAYS reported under Shella (never counted for Vian), and
      // UserA + UserB - SpouseTransfer == Household holds identically.
      final effectiveAmount = t.amountIdr;
      var includeFee = true;
      if (lens != HouseholdLens.household) {
        final txOwner = resolveTransactionOwnerId(
          tx: t,
          accountById: accountById,
        );
        if (!matchesOwnerLens(
          ownerUserId: txOwner,
          lens: lens,
          currentUserId: resolvedUserId,
        )) {
          continue;
        }
      }

      final isRdnPortfolioLeg =
          accountById[t.accountId]?.accountType == AccountType.rdn &&
              (t.txType == TxType.assetPurchase ||
                  (t.refNo?.startsWith('RDN_PORTFOLIO_') ?? false));
      if (isRdnPortfolioLeg) {
        // Brokerage fees/taxes are already capitalized in PortfolioReplayEngine.
        includeFee = false;
      }

      if (t.txType.isInflow) {
        income += effectiveAmount;
      } else if (t.txType == TxType.expense ||
          t.txType == TxType.installmentBill) {
        final hasSplitCategories = t.splits
            .any((sp) => !sp.isDeleted && (sp.categoryId?.isNotEmpty ?? false));
        if (hasSplitCategories) {
          for (final sp in t.splits) {
            if (sp.isDeleted) continue;
            final spCatId = (sp.categoryId != null && sp.categoryId!.isNotEmpty)
                ? sp.categoryId!
                : t.categoryId;
            final isCore = t.ownerScope != OwnerScope.familySupport &&
                (categoryById[spCatId]?.isCoreLiving ?? true);
            if (isCore) {
              coreExp += sp.amountIdr;
            } else {
              familyExp += sp.amountIdr;
            }
            catSpend[spCatId] = (catSpend[spCatId] ?? 0) + sp.amountIdr;
          }
        } else {
          final isCore = _isCoreExpenseTx(t, categoryById);
          if (isCore) {
            coreExp += effectiveAmount;
          } else {
            familyExp += effectiveAmount;
          }
          catSpend[t.categoryId] =
              (catSpend[t.categoryId] ?? 0) + effectiveAmount;
        }
      } else if (t.txType == TxType.loanPayment) {
        // Principal repayment reduces debt (Net Worth neutral);
        // interest is true economic cost and hits core living expenses.
        final hasSplit = t.principalIdr > 0 || t.interestIdr > 0;
        final int pAmt;
        final int iAmt;
        if (!hasSplit) {
          pAmt = effectiveAmount;
          iAmt = 0;
        } else if (effectiveAmount == t.amountIdr || t.amountIdr == 0) {
          pAmt = t.principalIdr;
          iAmt = t.interestIdr;
        } else {
          iAmt = ((t.interestIdr * effectiveAmount) / t.amountIdr).round();
          pAmt = math.max(0, effectiveAmount - iAmt);
        }
        debtPrincipalPaid += pAmt;
        loanInterestPaid += iAmt;
        if (iAmt > 0) {
          coreExp += iAmt;
          catSpend['loan_interest'] = (catSpend['loan_interest'] ?? 0) + iAmt;
        }
      } else if (t.txType == TxType.assetPurchase) {
        // Physical CapEx stays out of living expenses; RDN portfolio legs also
        // stay out of CapEx to avoid double-deducting Free Cash Flow after RDN funding.
        if (!isRdnPortfolioLeg) {
          capExAssetPurchase += effectiveAmount;
        }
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
        grossInvested += effectiveAmount;
      } else if (t.txType == TxType.rdnWithdrawal) {
        // Fix P5: net RDN withdrawals out of investedIdr.
        rdnWithdrawn += effectiveAmount;
      }

      if (includeFee && t.feeIdr > 0) {
        coreExp += t.feeIdr;
        catSpend['fees'] = (catSpend['fees'] ?? 0) + t.feeIdr;
      }
    }

    final netInvested = grossInvested - rdnWithdrawn;
    final totalExp = coreExp + familyExp;
    final surplus = income - totalExp;
    final earnedIncome = income - spouseIn;
    final livingAndInterestExp = totalExp - spouseOut;
    final economicSurplus = earnedIncome - livingAndInterestExp;
    final burnForFire =
        settings.excludeFamilyFromFire ? coreExp : livingAndInterestExp;
    final freeCashFlow =
        surplus - debtPrincipalPaid - netInvested - capExAssetPurchase;

    // 5. Evaluation Scorecard (exact integer basis points & tenths of months).
    // Fix A4: separate truthful cash & core FIRE savings rates excluding spouse transfers.
    final cashSavingsRateBps = earnedIncome > 0
        ? (((earnedIncome - livingAndInterestExp) * 10000) / earnedIncome)
            .round()
            .clamp(-10000, 10000)
        : 0;
    final coreFireSavingsRateBps = earnedIncome > 0
        ? (((earnedIncome - burnForFire) * 10000) / earnedIncome)
            .round()
            .clamp(-10000, 10000)
        : 0;
    final savingsRateBps = coreFireSavingsRateBps;
    final tracingAccuracyBps = totalExp > 0
        ? (((totalExp - untracedAbs) * 10000) / totalExp)
            .round()
            .clamp(0, 10000)
        : 10000;

    // Fix A3: Emergency Runway uses up to 3 prior closed months (no partial current month).
    // If < 2 closed months exist, fall back to trailing-30-day core expense ending on the
    // latest tx date in `periodYm` (or `settings.coreMonthlyBudgetIdr`).
    final priorClosed = snapshot.monthlyClosings
        .where((c) => !c.isDeleted && c.periodYm.compareTo(periodYm) < 0 && c.coreExpenseIdr > 0)
        .toList()
      ..sort((a, b) => b.periodYm.compareTo(a.periodYm));
    final int avgCoreBurn;
    if (priorClosed.length >= 2) {
      final sample = priorClosed.take(3).toList();
      final sum = sample.fold<int>(0, (s, c) => s + c.coreExpenseIdr);
      avgCoreBurn = math.max(1, (sum / sample.length).round());
    } else {
      final trailing30 = _computeTrailing30DayCoreBurn(
        transactions: visibleTransactions,
        visibleAccountIds: visibleAccountIds,
        lens: lens,
        periodYm: periodYm,
        categoryById: categoryById,
        currentUserId: resolvedUserId,
        accountById: accountById,
      );
      if (trailing30 > 0) {
        avgCoreBurn = trailing30;
      } else if (priorClosed.isNotEmpty) {
        avgCoreBurn = math.max(1, priorClosed.first.coreExpenseIdr);
      } else {
        avgCoreBurn = math.max(1, settings.coreMonthlyBudgetIdr);
      }
    }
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

    // Fix A8: Configurable FIRE Safe Withdrawal Rate (3.0%..4.0%, default 3.5%).
    final swrBps = settings.fireSwrBps.clamp(300, 400);
    final fireTarget = ((settings.fireAnnualExpenseIdr * 10000) / swrBps).round();
    final firePct = fireTarget > 0
        ? ((investableNetWorth / fireTarget) * 100.0).clamp(0.0, 100.0)
        : 0.0;

    return LedgerComputation(
      periodYm: periodYm,
      lens: lens,
      positions: positions,
      liquidCashIdr: liquidCash,
      pooledCashIdr: pooledCash,
      reserveCashIdr: reserveCash,
      rdnCashIdr: rdnCash,
      shortTermDebtIdr: shortTermDebt,
      shortTermPersonalPayablesIdr: shortTermPersonalPayables,
      longTermDebtIdr: longTermDebt,
      assetBackedDebtIdr: assetBackedDebt,
      unsecuredLongTermDebtIdr: unsecuredLongTermDebt,
      underwaterAssetDebtIdr: underwaterAssetDebt,
      netFixedAssetEquityIdr: netFixedAssetEquity,
      loanPositions: loanPositions,
      fixedAssetPositions: fixedAssetPositions,
      flipClearingBalanceIdr: flipBal,
      maxCcUtilizationPct: maxCcUtil,
      hasOverdueCc: hasOverdueCc,
      holdingValuations: holdingValuations,
      portfolioSummary: portfolioSummary,
      holdingsMarketValueIdr: holdingsMv,
      costBasisFrozenIdr: costIdrFrozen,
      marketPnlIdr: marketPnl,
      fxPnlIdr: fxPnl,
      portfolioTotalIdr: portfolioTotal,
      totalInvestableAssetsIdr: totalInvestableAssets,
      totalInvestableLiabilitiesIdr: totalInvestableLiabilities,
      investableNetWorthIdr: investableNetWorth,
      fixedAssetsIdr: fixedAssets,
      totalAllLiabilitiesIdr: totalAllLiabilities,
      totalFamilyNetWorthIdr: totalFamilyNetWorth,
      idrExposureIdr: idrExposure,
      usdExposureIdr: usdExposure,
      allocationByClass: alloc,
      incomeIdr: income,
      earnedIncomeIdr: earnedIncome,
      coreExpenseIdr: coreExp,
      familySupportIdr: familyExp,
      totalExpenseIdr: totalExp,
      livingAndInterestExpenseIdr: livingAndInterestExp,
      burnForFireIdr: burnForFire,
      investedIdr: netInvested,
      grossInvestedIdr: grossInvested,
      rdnWithdrawnIdr: rdnWithdrawn,
      netInvestedIdr: netInvested,
      debtPrincipalPaidIdr: debtPrincipalPaid,
      loanInterestPaidIdr: loanInterestPaid,
      capExAssetPurchaseIdr: capExAssetPurchase,
      surplusIdr: surplus,
      economicSurplusIdr: economicSurplus,
      freeCashFlowIdr: freeCashFlow,
      untracedAbsIdr: untracedAbs,
      spouseTransferOutIdr: spouseOut,
      spouseTransferInIdr: spouseIn,
      eliminatedSpouseTransferIdr: eliminatedSpouse,
      savingsRateBps: savingsRateBps,
      cashSavingsRateBps: cashSavingsRateBps,
      coreFireSavingsRateBps: coreFireSavingsRateBps,
      tracingAccuracyBps: tracingAccuracyBps,
      runwayMonthsX10: runwayX10,
      grade: grade,
      categorySpendIdr: catSpend,
      momDriftCallouts: momDrifts,
      fireTargetIdr: fireTarget,
      fireProgressPct: firePct,
    );
  }

  static int _computeTrailing30DayCoreBurn({
    required List<LedgerTransaction> transactions,
    required Set<String> visibleAccountIds,
    required HouseholdLens lens,
    required String periodYm,
    required Map<String, CategoryItem> categoryById,
    String? currentUserId,
    Map<String, Account>? accountById,
  }) {
    String? latestDateStr;
    for (final t in transactions) {
      if (t.isDeleted || !t.txDate.startsWith(periodYm)) continue;
      if (latestDateStr == null || t.txDate.compareTo(latestDateStr) > 0) {
        latestDateStr = t.txDate;
      }
    }
    final latestDt = _parseIsoDate(latestDateStr);
    if (latestDt == null) return 0;
    final startStr = WibClock.formatIsoDate(
      latestDt.subtract(const Duration(days: 29)),
    );
    final endStr = WibClock.formatIsoDate(latestDt);
    var burn = 0;
    for (final t in transactions) {
      if (t.isDeleted) continue;
      if (t.txDate.compareTo(startStr) < 0 || t.txDate.compareTo(endStr) > 0) {
        continue;
      }
      if (t.txType == TxType.spouseTransfer) {
        if (t.feeIdr > 0 &&
            (lens == HouseholdLens.household ||
                visibleAccountIds.contains(t.accountId))) {
          burn += t.feeIdr;
        }
        continue;
      }
      final effectiveAmount = t.amountIdr;
      const includeFee = true;
      if (lens != HouseholdLens.household) {
        final txOwner = resolveTransactionOwnerId(
          tx: t,
          accountById: accountById,
        );
        if (!matchesOwnerLens(
          ownerUserId: txOwner,
          lens: lens,
          currentUserId: currentUserId,
        )) {
          continue;
        }
      }
      if (t.txType == TxType.expense || t.txType == TxType.installmentBill) {
        final hasSplitCategories = t.splits
            .any((sp) => !sp.isDeleted && (sp.categoryId?.isNotEmpty ?? false));
        if (hasSplitCategories) {
          for (final sp in t.splits) {
            if (sp.isDeleted) continue;
            final spCatId = (sp.categoryId != null && sp.categoryId!.isNotEmpty)
                ? sp.categoryId!
                : t.categoryId;
            final isCore = t.ownerScope != OwnerScope.familySupport &&
                (categoryById[spCatId]?.isCoreLiving ?? true);
            if (isCore) burn += sp.amountIdr;
          }
        } else if (_isCoreExpenseTx(t, categoryById)) {
          burn += effectiveAmount;
        }
      } else if (_isCoreExpenseTx(t, categoryById)) {
        burn += effectiveAmount;
      } else if (t.txType == TxType.loanPayment) {
        if (t.interestIdr > 0) {
          burn += t.interestIdr;
        }
      } else if (t.txType == TxType.reconciliationAdj) {
        final signed = t.reconciliationSignedDeltaIdr;
        if (signed < 0) burn += signed.abs();
      }
      if (includeFee && t.feeIdr > 0) burn += t.feeIdr;
    }
    return burn;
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
      final hasSplitCats = t.splits
          .any((sp) => !sp.isDeleted && (sp.categoryId?.isNotEmpty ?? false));
      if (hasSplitCats) {
        for (final sp in t.splits) {
          if (sp.isDeleted) continue;
          final cid = (sp.categoryId != null && sp.categoryId!.isNotEmpty)
              ? sp.categoryId!
              : t.categoryId;
          prevTotals[cid] = (prevTotals[cid] ?? 0) + sp.amountIdr;
          prevMonthPresence.putIfAbsent(cid, () => <String>{}).add(ym);
        }
      } else {
        prevTotals[t.categoryId] = (prevTotals[t.categoryId] ?? 0) + t.amountIdr;
        prevMonthPresence.putIfAbsent(t.categoryId, () => <String>{}).add(ym);
      }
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
    final loans = computed.longTermDebtIdr + computed.assetBackedDebtIdr;

    String esc(String s) => '"${s.replaceAll('"', '""')}"';

    final csv = StringBuffer(
      'Section,Category,Name,Institution_Or_Broker,As_Of_Date,Value_IDR\n',
    );
    for (final a in snapshot.accounts) {
      if (a.isArchived || a.isDeleted) continue;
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
    for (final fa in snapshot.fixedAssets) {
      if (fa.isArchived || fa.isDeleted) continue;
      final code = (fa.sptCode != null && fa.sptCode!.isNotEmpty)
          ? fa.sptCode!
          : fa.assetCategory.defaultSptCode;
      csv.writeln(
        'Harta,Aset_Tetap_${code}_${fa.assetCategory.dbValue},'
        '${esc(fa.name)},${esc(fa.assetCategory.label)},$asOfDate,${fa.currentValueIdr}',
      );
    }
    for (final lp in computed.loanPositions.values) {
      if (lp.isEffectivelyPaidOff || lp.remainingPrincipalIdr <= 0) continue;
      final category = lp.loan.maturityTier == MaturityTier.shortTerm
          ? 'Utang_Jangka_Pendek_${lp.loan.loanType.dbValue}'
          : 'Pinjaman_${lp.loan.loanType.dbValue}';
      csv.writeln(
        'Kewajiban,$category,'
        '${esc(lp.loan.name)},${esc(lp.loan.lender)},$asOfDate,${lp.remainingPrincipalIdr}',
      );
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
        '- **Kartu Kredit, Cicilan & Utang Jangka Pendek:** ${IdrFormatters.formatRp(ccCicilan)}',
      )
      ..writeln(
        '- **Pinjaman Jangka Panjang & Aset:** ${IdrFormatters.formatRp(loans)}',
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
        '- **Total SPT Net Worth (Incl. Fixed Assets):** ${IdrFormatters.formatRp(computed.totalFamilyNetWorthIdr)}',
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

  /// Computes trailing [months] monthly cashflow strictly from ledger transactions
  /// under [lens] in a SINGLE O(T) pass — mathematically identical to calling
  /// [compute] per month, even before Monthly Close.
  static List<MonthlyCashflowPoint> computeCashflowHistory({
    required NaivesLedgerSnapshot snapshot,
    required String selectedYm,
    required HouseholdLens lens,
    String? currentUserId,
    int months = 6,
  }) {
    final safeMonths = math.max(1, months);
    final targetYms = <String>[
      for (var i = safeMonths - 1; i >= 0; i--)
        WibClock.shiftYm(selectedYm, -i),
    ];
    final ymIndex = <String, int>{
      for (var i = 0; i < targetYms.length; i++) targetYms[i]: i,
    };

    final resolvedUserId = currentUserId ?? snapshot.settings.ownerUserId;
    final categoryById = {for (final c in snapshot.categories) c.id: c};
    final accountById = {for (final a in snapshot.accounts) a.id: a};
    final activeAccounts =
        snapshot.accounts.where((a) => !a.isDeleted).toList();
    final visibleAccounts = filterAccountsForLens(
      accounts: activeAccounts,
      lens: lens,
      currentUserId: resolvedUserId,
    );
    final visibleAccountIds = {for (final a in visibleAccounts) a.id};

    final income = List<int>.filled(safeMonths, 0);
    final coreExp = List<int>.filled(safeMonths, 0);
    final familyExp = List<int>.filled(safeMonths, 0);
    final grossInvested = List<int>.filled(safeMonths, 0);
    final rdnWithdrawn = List<int>.filled(safeMonths, 0);
    final spouseOut = List<int>.filled(safeMonths, 0);
    final spouseIn = List<int>.filled(safeMonths, 0);

    for (final t in snapshot.transactions) {
      if (t.isDeleted || t.txDate.length < 7) continue;
      final idx = ymIndex[t.txDate.substring(0, 7)];
      if (idx == null) continue;

      if (t.txType == TxType.spouseTransfer) {
        if (lens == HouseholdLens.household) {
          if (t.feeIdr > 0) coreExp[idx] += t.feeIdr;
        } else {
          final fromOwned = visibleAccountIds.contains(t.accountId);
          final toOwned =
              t.toAccountId != null && visibleAccountIds.contains(t.toAccountId);
          if (fromOwned && !toOwned) {
            spouseOut[idx] += t.amountIdr;
            familyExp[idx] += t.amountIdr;
            if (t.feeIdr > 0) coreExp[idx] += t.feeIdr;
          } else if (toOwned && !fromOwned) {
            spouseIn[idx] += t.amountIdr;
            income[idx] += t.amountIdr;
          } else if (fromOwned && toOwned && t.feeIdr > 0) {
            coreExp[idx] += t.feeIdr;
          }
        }
        continue;
      }

      if (lens != HouseholdLens.household) {
        final txOwner = resolveTransactionOwnerId(
          tx: t,
          accountById: accountById,
        );
        if (!matchesOwnerLens(
          ownerUserId: txOwner,
          lens: lens,
          currentUserId: resolvedUserId,
        )) {
          continue;
        }
      }

      final isRdnPortfolioLeg =
          accountById[t.accountId]?.accountType == AccountType.rdn &&
              (t.txType == TxType.assetPurchase ||
                  (t.refNo?.startsWith('RDN_PORTFOLIO_') ?? false));
      final includeFee = !isRdnPortfolioLeg;

      if (t.txType.isInflow) {
        income[idx] += t.amountIdr;
      } else if (t.txType == TxType.expense ||
          t.txType == TxType.installmentBill) {
        final hasSplitCategories = t.splits
            .any((sp) => !sp.isDeleted && (sp.categoryId?.isNotEmpty ?? false));
        if (hasSplitCategories) {
          for (final sp in t.splits) {
            if (sp.isDeleted) continue;
            final spCatId = (sp.categoryId != null && sp.categoryId!.isNotEmpty)
                ? sp.categoryId!
                : t.categoryId;
            final isCore = t.ownerScope != OwnerScope.familySupport &&
                (categoryById[spCatId]?.isCoreLiving ?? true);
            if (isCore) {
              coreExp[idx] += sp.amountIdr;
            } else {
              familyExp[idx] += sp.amountIdr;
            }
          }
        } else {
          if (_isCoreExpenseTx(t, categoryById)) {
            coreExp[idx] += t.amountIdr;
          } else {
            familyExp[idx] += t.amountIdr;
          }
        }
      } else if (t.txType == TxType.loanPayment) {
        final hasSplit = t.principalIdr > 0 || t.interestIdr > 0;
        final iAmt = hasSplit ? t.interestIdr : 0;
        if (iAmt > 0) coreExp[idx] += iAmt;
      } else if (t.txType == TxType.reconciliationAdj) {
        final signed = t.reconciliationSignedDeltaIdr;
        if (signed < 0) coreExp[idx] += signed.abs();
      } else if (t.txType == TxType.investmentFunding) {
        grossInvested[idx] += t.amountIdr;
      } else if (t.txType == TxType.rdnWithdrawal) {
        rdnWithdrawn[idx] += t.amountIdr;
      }

      if (includeFee && t.feeIdr > 0) {
        coreExp[idx] += t.feeIdr;
      }
    }

    return [
      for (var i = 0; i < safeMonths; i++)
        MonthlyCashflowPoint(
          periodYm: targetYms[i],
          label: WibClock.shortMonthName(targetYms[i]),
          incomeIdr: income[i] - spouseIn[i],
          expenseIdr: (coreExp[i] + familyExp[i]) - spouseOut[i],
          investedIdr: math.max(0, grossInvested[i] - rdnWithdrawn[i]),
          surplusIdr: (income[i] - spouseIn[i]) -
              ((coreExp[i] + familyExp[i]) - spouseOut[i]),
          isCurrent: targetYms[i] == selectedYm,
        ),
    ];
  }

  /// Builds a truthful Net Worth trend matching [current.lens] and [fullFamilyMode]:
  /// - In Household + FIRE mode with saved closings, uses closed snapshots + current NW.
  /// - Otherwise reconstructs backwards from today's active NW using lens-scoped
  ///   monthly economic surplus deltas (reusing [cachedHistory] when provided).
  static List<({String label, int valueIdr})> computeNetWorthTrend({
    required NaivesLedgerSnapshot snapshot,
    required LedgerComputation current,
    required bool fullFamilyMode,
    required String todayIso,
    String? currentUserId,
    int months = 6,
    List<MonthlyCashflowPoint>? cachedHistory,
  }) {
    final activeNw = fullFamilyMode
        ? current.totalFamilyNetWorthIdr
        : current.investableNetWorthIdr;

    final sortedClosings = snapshot.monthlyClosings
        .where((mc) => !mc.isDeleted && mc.periodYm.compareTo(current.periodYm) <= 0)
        .toList()
      ..sort((a, b) => a.periodYm.compareTo(b.periodYm));

    if (current.lens == HouseholdLens.household &&
        !fullFamilyMode &&
        sortedClosings.isNotEmpty) {
      final points = <({String label, int valueIdr})>[
        for (final mc in sortedClosings)
          (
            label: WibClock.formatMonthLabel(mc.periodYm),
            valueIdr: mc.investableNetWorthIdr,
          ),
      ];
      if (sortedClosings.last.periodYm != current.periodYm) {
        points.add((label: todayIso, valueIdr: activeNw));
      } else {
        points[points.length - 1] = (label: todayIso, valueIdr: activeNw);
      }
      return points;
    }

    final history = cachedHistory ??
        computeCashflowHistory(
          snapshot: snapshot,
          selectedYm: current.periodYm,
          lens: current.lens,
          currentUserId: currentUserId,
          months: months,
        );
    if (history.isEmpty) {
      return [(label: todayIso, valueIdr: activeNw)];
    }
    final hasAnyFlow = history.any(
      (p) => p.incomeIdr != 0 || p.expenseIdr != 0 || p.investedIdr != 0,
    );
    if (!hasAnyFlow) {
      return [(label: todayIso, valueIdr: activeNw)];
    }
    final values = List<int>.filled(history.length, activeNw);
    for (var i = history.length - 2; i >= 0; i--) {
      values[i] = values[i + 1] - history[i + 1].surplusIdr;
    }
    return [
      for (var i = 0; i < history.length; i++)
        (
          label: i == history.length - 1 ? todayIso : history[i].label,
          valueIdr: values[i],
        ),
    ];
  }

  /// Flattens a date-descending ledger list into alternating date headers (with
  /// exact daily spend & inflow subtotals) and transaction row items for lazy rendering.
  static List<LedgerListItem> groupTransactionsByDate({
    required List<LedgerTransaction> transactions,
    required String todayIso,
    required String yesterdayIso,
    required bool isHouseholdLens,
    required Set<String> validAccountIds,
    required Map<String, Account> allAccountsById,
  }) {
    if (transactions.isEmpty) return const [];
    final out = <LedgerListItem>[];
    String? curDate;
    var daySpend = 0;
    var dayInflow = 0;
    var dayCount = 0;
    var dayStartIdx = -1;
    final currentYear = todayIso.length >= 4 ? todayIso.substring(0, 4) : '';

    void flushHeader() {
      if (curDate == null || dayStartIdx < 0) return;
      out[dayStartIdx] = LedgerDateHeaderItem(
        dateIso: curDate,
        label: _formatLedgerDateLabel(curDate, todayIso, yesterdayIso, currentYear),
        spendIdr: daySpend,
        inflowIdr: dayInflow,
        count: dayCount,
      );
    }

    for (final t in transactions) {
      if (t.txDate != curDate) {
        flushHeader();
        curDate = t.txDate;
        daySpend = 0;
        dayInflow = 0;
        dayCount = 0;
        dayStartIdx = out.length;
        out.add(
          LedgerDateHeaderItem(
            dateIso: curDate,
            label: curDate,
            spendIdr: 0,
            inflowIdr: 0,
            count: 0,
          ),
        );
      }

      final isRdnPortfolioLeg =
          allAccountsById[t.accountId]?.accountType == AccountType.rdn &&
              (t.txType == TxType.assetPurchase ||
                  (t.refNo?.startsWith('RDN_PORTFOLIO_') ?? false));
      if (t.txType == TxType.spouseTransfer) {
        if (isHouseholdLens) {
          if (t.feeIdr > 0) daySpend += t.feeIdr;
        } else {
          final fromOwned = validAccountIds.contains(t.accountId);
          final toOwned =
              t.toAccountId != null && validAccountIds.contains(t.toAccountId);
          if (fromOwned && !toOwned) {
            daySpend += t.amountIdr + t.feeIdr;
          } else if (toOwned && !fromOwned) {
            dayInflow += t.amountIdr;
          } else if (t.feeIdr > 0) {
            daySpend += t.feeIdr;
          }
        }
      } else {
        if (t.txType.isInflow) {
          dayInflow += t.amountIdr;
        } else if (t.txType == TxType.expense ||
            t.txType == TxType.installmentBill) {
          daySpend += t.amountIdr;
        } else if (t.txType == TxType.loanPayment) {
          if (t.interestIdr > 0) daySpend += t.interestIdr;
        } else if (t.txType == TxType.reconciliationAdj) {
          final signed = t.reconciliationSignedDeltaIdr;
          if (signed < 0) daySpend += signed.abs();
        }
        if (!isRdnPortfolioLeg && t.feeIdr > 0) {
          daySpend += t.feeIdr;
        }
      }

      dayCount++;
      out.add(
        LedgerTxRowItem(
          tx: t,
          isFirstInGroup: dayCount == 1,
          isLastInGroup: false,
        ),
      );
    }

    flushHeader();

    // Mark `isLastInGroup` so grouped paper cards round bottom corners accurately.
    for (var i = 0; i < out.length; i++) {
      final item = out[i];
      if (item is LedgerTxRowItem) {
        final isLast = i == out.length - 1 || out[i + 1] is LedgerDateHeaderItem;
        if (isLast) {
          out[i] = LedgerTxRowItem(
            tx: item.tx,
            isFirstInGroup: item.isFirstInGroup,
            isLastInGroup: true,
          );
        }
      }
    }
    return out;
  }

  static String _formatLedgerDateLabel(
    String dateIso,
    String todayIso,
    String yesterdayIso,
    String currentYear,
  ) {
    if (dateIso == todayIso) return 'Today';
    if (dateIso == yesterdayIso) return 'Yesterday';
    final dt = DateTime.tryParse(dateIso);
    if (dt == null) return dateIso;
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final wk = weekdays[(dt.weekday - 1).clamp(0, 6)];
    final mo = months[(dt.month - 1).clamp(0, 11)];
    if (dateIso.startsWith(currentYear)) {
      return '$wk, ${dt.day} $mo';
    }
    return '${dt.day} $mo ${dt.year}';
  }
}

sealed class LedgerListItem {
  const LedgerListItem();
}

class LedgerDateHeaderItem extends LedgerListItem {
  const LedgerDateHeaderItem({
    required this.dateIso,
    required this.label,
    required this.spendIdr,
    required this.inflowIdr,
    required this.count,
  });

  final String dateIso;
  final String label;
  final int spendIdr;
  final int inflowIdr;
  final int count;
}

class LedgerTxRowItem extends LedgerListItem {
  const LedgerTxRowItem({
    required this.tx,
    required this.isFirstInGroup,
    required this.isLastInGroup,
  });

  final LedgerTransaction tx;
  final bool isFirstInGroup;
  final bool isLastInGroup;
}

class MonthlyCashflowPoint {
  const MonthlyCashflowPoint({
    required this.periodYm,
    required this.label,
    required this.incomeIdr,
    required this.expenseIdr,
    required this.investedIdr,
    required this.surplusIdr,
    this.isCurrent = false,
  });

  final String periodYm;
  final String label;
  final int incomeIdr;
  final int expenseIdr;
  final int investedIdr;
  final int surplusIdr;
  final bool isCurrent;
}

