import 'dart:math' as math;

import 'models.dart';

/// Freshness classification for a holding's manually updated market price.
enum PriceStaleness {
  fresh('Fresh', 0),
  aging('Aging', 7),
  stale('Stale', 15),
  unknown('No Date', -1);

  const PriceStaleness(this.label, this.minDays);
  final String label;
  final int minDays;
}

/// 1-tap Indonesian brokerage/tax presets used in the `+ Trade` logger.
enum TradeTaxPreset {
  none(
    'none',
    'No Preset / Custom',
    feeBps: 0,
    taxBps: 0,
    helper: 'Enter broker fee & tax manually',
  ),
  idxBuy(
    'idx_buy',
    'IDX Buy (0.15% fee)',
    feeBps: 15,
    taxBps: 0,
    helper: 'Typical Stockbit / IPOT / Mirae buy fee',
  ),
  idxSell(
    'idx_sell',
    'IDX Sell (0.25% + 0.10% PPh)',
    feeBps: 25,
    taxBps: 10,
    helper: 'Broker fee 0.25% + PPh Final 0.10% (IDX equity)',
  ),
  cryptoDomestic(
    'crypto_domestic',
    'Crypto Domestic (PMK 50: 0.21%)',
    feeBps: 0,
    taxBps: 21,
    helper: 'PMK 50/2025 domestic PAKD final tax (0% VAT)',
  ),
  cryptoForeign(
    'crypto_foreign',
    'Crypto Foreign (PMK 50: 1.0%)',
    feeBps: 0,
    taxBps: 100,
    helper: 'PMK 50/2025 foreign PPMSE final tax (0% VAT)',
  ),
  sbnCoupon(
    'sbn_coupon',
    'SBN / FR Coupon (10% PPh)',
    feeBps: 0,
    taxBps: 1000,
    helper: 'Indonesian government bond coupon final tax',
  ),
  depositoInterest(
    'deposito_interest',
    'Deposito Interest (20% PPh)',
    feeBps: 0,
    taxBps: 2000,
    helper: 'Bank deposit / RDL interest final tax',
  ),
  idxDividend(
    'idx_dividend',
    'IDX Dividend (10% PPh)',
    feeBps: 0,
    taxBps: 1000,
    helper: 'Use 0% if reinvested & reported tax-exempt',
  );

  const TradeTaxPreset(
    this.key,
    this.label, {
    required this.feeBps,
    required this.taxBps,
    required this.helper,
  });

  final String key;
  final String label;
  final int feeBps;
  final int taxBps;
  final String helper;

  /// Computes fee & tax in native currency from gross notional amount.
  ({double feeNative, double taxNative}) compute(double grossNative) {
    final g = grossNative > 0 ? grossNative : 0.0;
    return (
      feeNative: (g * feeBps) / 10000.0,
      taxNative: (g * taxBps) / 10000.0,
    );
  }
}

/// Dated IDR cashflow used by the XIRR solver (negative = outflow/buy, positive = inflow/sell/dividend/terminal).
class XirrCashFlow {
  const XirrCashFlow({required this.dateIso, required this.amountIdr});

  final String dateIso;
  final double amountIdr;
}

/// Deterministic event-sourced replay snapshot for a single `PortfolioHolding`.
class HoldingReplayResult {
  const HoldingReplayResult({
    required this.holding,
    required this.activities,
    required this.isEventSourced,
    required this.quantity,
    required this.avgCostNative,
    required this.tradeFxRate,
    required this.marketValueIdr,
    required this.costBasisFrozenIdr,
    required this.unrealizedMarketPnlIdr,
    required this.unrealizedFxPnlIdr,
    required this.realizedPnlIdr,
    required this.dividendsIdr,
    required this.feesIdr,
    required this.taxesIdr,
    required this.totalReturnIdr,
    required this.nativeReturnPct,
    required this.xirrPct,
    required this.cashFlows,
    required this.daysSincePriceUpdate,
    required this.priceStaleness,
  });

  final PortfolioHolding holding;
  final List<PortfolioActivity> activities;
  final bool isEventSourced;
  final double quantity;
  final double avgCostNative;
  final int tradeFxRate;
  final int marketValueIdr;
  final int costBasisFrozenIdr;
  final int unrealizedMarketPnlIdr;
  final int unrealizedFxPnlIdr;
  final int realizedPnlIdr;
  final int dividendsIdr;
  final int feesIdr;
  final int taxesIdr;

  /// Enforces Total Return Attribution Law:
  /// `totalReturnIdr == unrealizedMarketPnlIdr + unrealizedFxPnlIdr + realizedPnlIdr + dividendsIdr - feesIdr - taxesIdr`.
  final int totalReturnIdr;
  final double nativeReturnPct;
  final double? xirrPct;
  final List<XirrCashFlow> cashFlows;
  final int? daysSincePriceUpdate;
  final PriceStaleness priceStaleness;
}

/// Portfolio-wide rollup combining event-sourced replays, XIRR, benchmark & RDN alerts.
class PortfolioSummary {
  const PortfolioSummary({
    required this.holdingResults,
    required this.totalMarketValueIdr,
    required this.totalCostBasisFrozenIdr,
    required this.totalUnrealizedMarketPnlIdr,
    required this.totalUnrealizedFxPnlIdr,
    required this.totalRealizedPnlIdr,
    required this.totalDividendsIdr,
    required this.totalFeesIdr,
    required this.totalTaxesIdr,
    required this.totalReturnIdr,
    required this.portfolioXirrPct,
    required this.xirrByAssetClass,
    required this.benchmarkSbnPct,
    required this.negativeRdnAccounts,
    required this.staleHoldingsCount,
    required this.eventSourcedCount,
  });

  final Map<String, HoldingReplayResult> holdingResults;
  final int totalMarketValueIdr;
  final int totalCostBasisFrozenIdr;
  final int totalUnrealizedMarketPnlIdr;
  final int totalUnrealizedFxPnlIdr;
  final int totalRealizedPnlIdr;
  final int totalDividendsIdr;
  final int totalFeesIdr;
  final int totalTaxesIdr;
  final int totalReturnIdr;
  final double? portfolioXirrPct;
  final Map<PortfolioAssetClass, double?> xirrByAssetClass;
  final double benchmarkSbnPct;
  final List<Account> negativeRdnAccounts;
  final int staleHoldingsCount;
  final int eventSourcedCount;

  bool get hasRdnCashWarning => negativeRdnAccounts.isNotEmpty;
}

/// Pure-Dart event-sourced portfolio replay & GIPS/Sharesight-style XIRR engine.
/// Zero Flutter/Material/Supabase imports (Gate 1 compliant).
class PortfolioReplayEngine {
  PortfolioReplayEngine._();

  static const double defaultSbnBenchmarkPct = 6.0;

  /// Synthesizes a single baseline opening `BUY` activity from a legacy holding
  /// that has no activity rows yet, preserving quantity, avgCostNative & tradeFxRate
  /// to exact Rp 0 difference.
  static PortfolioActivity synthesizeOpeningBuy(
    PortfolioHolding holding, {
    String? fallbackDateIso,
    required String createdAtIso,
  }) {
    final dateIso = fallbackDateIso ??
        (holding.updatedAt.length >= 10
            ? holding.updatedAt.substring(0, 10)
            : '2026-01-01');
    return PortfolioActivity(
      id: 'opening_${holding.id}',
      holdingId: holding.id,
      activityDate: dateIso,
      activityType: PortfolioActivityType.buy,
      quantity: holding.quantity,
      unitPriceNative: holding.avgCostNative,
      feeNative: 0,
      taxNative: 0,
      fxRate: holding.currency == Currency.usd
          ? (holding.tradeFxRate > 0 ? holding.tradeFxRate : 1)
          : 1,
      note: 'Baseline opening position (v5.2)',
      createdAt: createdAtIso,
      householdId: holding.householdId,
      ownerUserId: holding.ownerUserId,
      visibility: holding.visibility,
      createdByUserId: holding.createdByUserId,
      createdByName: holding.createdByName,
    );
  }

  /// Sorts activities deterministically by `(activityDate, createdAt, id)`.
  static List<PortfolioActivity> sortChronological(
    Iterable<PortfolioActivity> activities,
  ) {
    final list = activities.where((a) => !a.isDeleted).toList()
      ..sort((a, b) {
        final dc = a.activityDate.compareTo(b.activityDate);
        if (dc != 0) return dc;
        final cc = a.createdAt.compareTo(b.createdAt);
        if (cc != 0) return cc;
        return a.id.compareTo(b.id);
      });
    return list;
  }

  /// Classifies staleness of a holding's `lastPriceUpdatedAt` vs `asOfDateIso`.
  static ({int? days, PriceStaleness staleness}) evaluateStaleness(
    String? lastPriceUpdatedAt,
    String asOfDateIso,
  ) {
    final raw = lastPriceUpdatedAt?.trim();
    if (raw == null || raw.isEmpty) {
      return (days: null, staleness: PriceStaleness.unknown);
    }
    final priceDate = _parseDateUtc(raw.length >= 10 ? raw.substring(0, 10) : raw);
    final asOf = _parseDateUtc(
      asOfDateIso.length >= 10 ? asOfDateIso.substring(0, 10) : asOfDateIso,
    );
    if (priceDate == null || asOf == null) {
      return (days: null, staleness: PriceStaleness.unknown);
    }
    final days = math.max(0, asOf.difference(priceDate).inDays);
    if (days < 7) return (days: days, staleness: PriceStaleness.fresh);
    if (days <= 14) return (days: days, staleness: PriceStaleness.aging);
    return (days: days, staleness: PriceStaleness.stale);
  }

  /// Replays a single holding deterministically from its active activities.
  /// If no active activities exist, falls back cleanly to the holding snapshot
  /// (`isEventSourced: false`) so legacy holdings keep exact Rp 0 drift.
  static HoldingReplayResult replayHolding({
    required PortfolioHolding holding,
    required Iterable<PortfolioActivity> allActivities,
    required int liveUsdIdr,
    required String asOfDateIso,
  }) {
    final sorted = sortChronological(
      allActivities.where((a) => a.holdingId == holding.id && !a.isDeleted),
    );
    final curRate = holding.currency == Currency.usd ? liveUsdIdr : 1;
    final stalenessInfo = evaluateStaleness(
      holding.lastPriceUpdatedAt,
      asOfDateIso,
    );

    if (sorted.isEmpty) {
      final trRate = holding.currency == Currency.usd
          ? (holding.tradeFxRate > 0 ? holding.tradeFxRate : liveUsdIdr)
          : 1;
      final mv = (holding.quantity * holding.currentPriceNative * curRate).round();
      final cbFrozen = (holding.quantity * holding.avgCostNative * trRate).round();
      final mPnl = (holding.quantity *
              (holding.currentPriceNative - holding.avgCostNative) *
              curRate)
          .round();
      final fPnl =
          (holding.quantity * holding.avgCostNative * (curRate - trRate)).round();
      final nativeRet = holding.avgCostNative > 0
          ? ((holding.currentPriceNative - holding.avgCostNative) /
                  holding.avgCostNative) *
              100.0
          : 0.0;
      return HoldingReplayResult(
        holding: holding,
        activities: const [],
        isEventSourced: false,
        quantity: holding.quantity,
        avgCostNative: holding.avgCostNative,
        tradeFxRate: trRate,
        marketValueIdr: mv,
        costBasisFrozenIdr: cbFrozen,
        unrealizedMarketPnlIdr: mPnl,
        unrealizedFxPnlIdr: fPnl,
        realizedPnlIdr: 0,
        dividendsIdr: 0,
        feesIdr: 0,
        taxesIdr: 0,
        totalReturnIdr: mPnl + fPnl,
        nativeReturnPct: nativeRet,
        xirrPct: null,
        cashFlows: const [],
        daysSincePriceUpdate: stalenessInfo.days,
        priceStaleness: stalenessInfo.staleness,
      );
    }

    var qty = 0.0;
    var avgCostNative = 0.0;
    var tradeFx = holding.currency == Currency.usd
        ? (holding.tradeFxRate > 0 ? holding.tradeFxRate : liveUsdIdr)
        : 1;

    var realizedPnlExact = 0.0;
    var dividendsExact = 0.0;
    var feesExact = 0.0;
    var taxesExact = 0.0;
    final cashFlows = <XirrCashFlow>[];

    for (final act in sorted) {
      final fx = holding.currency == Currency.usd
          ? (act.fxRate > 0 ? act.fxRate : liveUsdIdr)
          : 1;
      switch (act.activityType) {
        case PortfolioActivityType.buy:
          if (act.quantity <= 0) break;
          final prevCostNative = qty * avgCostNative;
          final addCostNative = act.quantity * act.unitPriceNative;
          final nextQty = qty + act.quantity;
          if (holding.currency == Currency.usd && nextQty > 0) {
            final prevCostIdr = prevCostNative * tradeFx;
            final addCostIdr = addCostNative * fx;
            final totalNative = prevCostNative + addCostNative;
            if (totalNative > 0) {
              tradeFx = ((prevCostIdr + addCostIdr) / totalNative).round();
            } else {
              tradeFx = fx;
            }
          }
          qty = nextQty;
          avgCostNative = nextQty > 0
              ? (prevCostNative + addCostNative) / nextQty
              : 0.0;
          final feeIdr = act.feeNative * fx;
          final taxIdr = act.taxNative * fx;
          feesExact += feeIdr;
          taxesExact += taxIdr;
          final totalOutIdr = (addCostNative * fx) + feeIdr + taxIdr;
          if (totalOutIdr > 0) {
            cashFlows.add(XirrCashFlow(
              dateIso: act.activityDate,
              amountIdr: -totalOutIdr,
            ));
          }

        case PortfolioActivityType.sell:
          if (act.quantity <= 0 || qty <= 0) break;
          final sellQty = math.min(act.quantity, qty);
          final costRemovedNative = sellQty * avgCostNative;
          final grossProceedsNative = sellQty * act.unitPriceNative;
          final costRemovedIdr = costRemovedNative * tradeFx;
          final grossProceedsIdr = grossProceedsNative * fx;
          realizedPnlExact += grossProceedsIdr - costRemovedIdr;
          final feeIdr = act.feeNative * fx;
          final taxIdr = act.taxNative * fx;
          feesExact += feeIdr;
          taxesExact += taxIdr;
          qty = math.max(0.0, qty - sellQty);
          if (qty < 1e-10) {
            qty = 0.0;
            avgCostNative = 0.0;
          }
          final netInIdr = grossProceedsIdr - feeIdr - taxIdr;
          if (netInIdr != 0) {
            cashFlows.add(XirrCashFlow(
              dateIso: act.activityDate,
              amountIdr: netInIdr,
            ));
          }

        case PortfolioActivityType.dividend:
          final grossDivNative = act.quantity > 0
              ? (act.quantity * act.unitPriceNative)
              : act.unitPriceNative;
          final grossDivIdr = grossDivNative * fx;
          final feeIdr = act.feeNative * fx;
          final taxIdr = act.taxNative * fx;
          dividendsExact += grossDivIdr;
          feesExact += feeIdr;
          taxesExact += taxIdr;
          final netDivIdr = grossDivIdr - feeIdr - taxIdr;
          if (netDivIdr != 0) {
            cashFlows.add(XirrCashFlow(
              dateIso: act.activityDate,
              amountIdr: netDivIdr,
            ));
          }

        case PortfolioActivityType.fee:
          final rawFeeNative =
              act.feeNative > 0 ? act.feeNative : act.unitPriceNative;
          final feeIdr = rawFeeNative * fx;
          feesExact += feeIdr;
          if (feeIdr > 0) {
            cashFlows.add(XirrCashFlow(
              dateIso: act.activityDate,
              amountIdr: -feeIdr,
            ));
          }

        case PortfolioActivityType.tax:
          final rawTaxNative =
              act.taxNative > 0 ? act.taxNative : act.unitPriceNative;
          final taxIdr = rawTaxNative * fx;
          taxesExact += taxIdr;
          if (taxIdr > 0) {
            cashFlows.add(XirrCashFlow(
              dateIso: act.activityDate,
              amountIdr: -taxIdr,
            ));
          }

        case PortfolioActivityType.split:
          final ratio = act.quantity;
          if (ratio > 0 && qty > 0) {
            qty = qty * ratio;
            avgCostNative = avgCostNative / ratio;
          }
      }
    }

    final mv = (qty * holding.currentPriceNative * curRate).round();
    final cbFrozen = (qty * avgCostNative * tradeFx).round();
    final mPnl = (qty * (holding.currentPriceNative - avgCostNative) * curRate).round();
    final fPnl = (qty * avgCostNative * (curRate - tradeFx)).round();
    final realizedPnl = realizedPnlExact.round();
    final dividends = dividendsExact.round();
    final fees = feesExact.round();
    final taxes = taxesExact.round();
    // Exact Total Return Attribution Law:
    final totalReturn = mPnl + fPnl + realizedPnl + dividends - fees - taxes;
    final nativeRet = avgCostNative > 0
        ? ((holding.currentPriceNative - avgCostNative) / avgCostNative) * 100.0
        : 0.0;

    final flowsWithTerminal = [
      ...cashFlows,
      if (mv > 0) XirrCashFlow(dateIso: asOfDateIso, amountIdr: mv.toDouble()),
    ];
    final xirr = computeXirr(flowsWithTerminal);

    return HoldingReplayResult(
      holding: holding,
      activities: sorted,
      isEventSourced: true,
      quantity: qty,
      avgCostNative: avgCostNative,
      tradeFxRate: holding.currency == Currency.usd ? tradeFx : 1,
      marketValueIdr: mv,
      costBasisFrozenIdr: cbFrozen,
      unrealizedMarketPnlIdr: mPnl,
      unrealizedFxPnlIdr: fPnl,
      realizedPnlIdr: realizedPnl,
      dividendsIdr: dividends,
      feesIdr: fees,
      taxesIdr: taxes,
      totalReturnIdr: totalReturn,
      nativeReturnPct: nativeRet,
      xirrPct: xirr,
      cashFlows: flowsWithTerminal,
      daysSincePriceUpdate: stalenessInfo.days,
      priceStaleness: stalenessInfo.staleness,
    );
  }

  /// Rolls up all visible holdings, asset-class XIRRs, benchmark comparison,
  /// stale price count, and negative RDN cash alerts.
  static PortfolioSummary summarize({
    required Iterable<PortfolioHolding> holdings,
    required Iterable<PortfolioActivity> activities,
    required int liveUsdIdr,
    required String asOfDateIso,
    Iterable<Account> rdnAccounts = const [],
    Map<String, int> rdnBalancesById = const {},
    double benchmarkSbnPct = defaultSbnBenchmarkPct,
  }) {
    final results = <String, HoldingReplayResult>{};
    var mv = 0;
    var cb = 0;
    var mPnl = 0;
    var fPnl = 0;
    var realized = 0;
    var divs = 0;
    var fees = 0;
    var taxes = 0;
    var staleCount = 0;
    var eventCount = 0;

    final allFlows = <XirrCashFlow>[];
    final classFlows = <PortfolioAssetClass, List<XirrCashFlow>>{};

    for (final h in holdings) {
      if (h.isDeleted) continue;
      final res = replayHolding(
        holding: h,
        allActivities: activities,
        liveUsdIdr: liveUsdIdr,
        asOfDateIso: asOfDateIso,
      );
      results[h.id] = res;
      mv += res.marketValueIdr;
      cb += res.costBasisFrozenIdr;
      mPnl += res.unrealizedMarketPnlIdr;
      fPnl += res.unrealizedFxPnlIdr;
      realized += res.realizedPnlIdr;
      divs += res.dividendsIdr;
      fees += res.feesIdr;
      taxes += res.taxesIdr;
      if (res.priceStaleness == PriceStaleness.stale) staleCount++;
      if (res.isEventSourced) {
        eventCount++;
        allFlows.addAll(res.cashFlows);
        classFlows
            .putIfAbsent(h.assetClass, () => <XirrCashFlow>[])
            .addAll(res.cashFlows);
      }
    }

    final classXirrs = <PortfolioAssetClass, double?>{
      for (final e in classFlows.entries) e.key: computeXirr(e.value),
    };

    final negRdn = rdnAccounts
        .where((a) => !a.isArchived && a.accountType == AccountType.rdn)
        .where((a) => (rdnBalancesById[a.id] ?? 0) < 0)
        .toList();

    return PortfolioSummary(
      holdingResults: results,
      totalMarketValueIdr: mv,
      totalCostBasisFrozenIdr: cb,
      totalUnrealizedMarketPnlIdr: mPnl,
      totalUnrealizedFxPnlIdr: fPnl,
      totalRealizedPnlIdr: realized,
      totalDividendsIdr: divs,
      totalFeesIdr: fees,
      totalTaxesIdr: taxes,
      totalReturnIdr: mPnl + fPnl + realized + divs - fees - taxes,
      portfolioXirrPct: computeXirr(allFlows),
      xirrByAssetClass: classXirrs,
      benchmarkSbnPct: benchmarkSbnPct,
      negativeRdnAccounts: negRdn,
      staleHoldingsCount: staleCount,
      eventSourcedCount: eventCount,
    );
  }

  /// Annualized Money-Weighted Return (XIRR) in **percent** (e.g. `12.5` for `+12.5%`).
  /// Uses Act/365F discounting with Newton-Raphson primary solver and bounded
  /// Bisection fallback (`[-0.99, 10.0]`) so it never diverges or returns NaN.
  static double? computeXirr(List<XirrCashFlow> rawFlows) {
    final parsed = <({DateTime date, double amount})>[];
    for (final f in rawFlows) {
      if (f.amountIdr.abs() < 1e-6 || !f.amountIdr.isFinite) continue;
      final d = _parseDateUtc(f.dateIso);
      if (d == null) continue;
      parsed.add((date: d, amount: f.amountIdr));
    }
    if (parsed.length < 2) return null;
    final hasNeg = parsed.any((f) => f.amount < 0);
    final hasPos = parsed.any((f) => f.amount > 0);
    if (!hasNeg || !hasPos) return null;

    parsed.sort((a, b) => a.date.compareTo(b.date));
    final d0 = parsed.first.date;
    final totalDays = parsed.last.date.difference(d0).inDays;
    if (totalDays < 1) return null;

    final years = [
      for (final f in parsed) f.date.difference(d0).inDays / 365.0,
    ];
    final amounts = [for (final f in parsed) f.amount];

    double npv(double r) {
      var sum = 0.0;
      final base = 1.0 + r;
      if (base <= 0) return double.nan;
      for (var i = 0; i < amounts.length; i++) {
        sum += amounts[i] / math.pow(base, years[i]);
      }
      return sum;
    }

    double dNpv(double r) {
      var sum = 0.0;
      final base = 1.0 + r;
      if (base <= 0) return double.nan;
      for (var i = 0; i < amounts.length; i++) {
        if (years[i] == 0) continue;
        sum -= years[i] * amounts[i] / math.pow(base, years[i] + 1.0);
      }
      return sum;
    }

    // 1. Newton-Raphson across multiple initial guesses.
    for (final guess in const [0.1, 0.0, 0.25, -0.25, 0.5]) {
      var r = guess;
      for (var iter = 0; iter < 60; iter++) {
        if (r <= -0.999 || r > 50.0 || !r.isFinite) break;
        final f = npv(r);
        if (!f.isFinite) break;
        if (f.abs() < 1e-4) {
          return r * 100.0;
        }
        final df = dNpv(r);
        if (!df.isFinite || df.abs() < 1e-12) break;
        final next = r - f / df;
        if ((next - r).abs() < 1e-9 && next > -0.99 && next < 10.0) {
          final check = npv(next);
          if (check.isFinite && check.abs() < 1.0) {
            return next * 100.0;
          }
          break;
        }
        r = next;
      }
    }

    // 2. Robust Bisection fallback over [-0.99, 10.0].
    var lo = -0.99;
    var hi = 10.0;
    var fLo = npv(lo);
    var fHi = npv(hi);
    if (!fLo.isFinite || !fHi.isFinite || fLo * fHi > 0) {
      return null;
    }
    for (var iter = 0; iter < 120; iter++) {
      final mid = (lo + hi) * 0.5;
      final fMid = npv(mid);
      if (!fMid.isFinite) return null;
      if (fMid.abs() < 1e-4 || (hi - lo).abs() < 1e-9) {
        return mid * 100.0;
      }
      if (fLo * fMid <= 0) {
        hi = mid;
        fHi = fMid;
      } else {
        lo = mid;
        fLo = fMid;
      }
    }
    return ((lo + hi) * 0.5) * 100.0;
  }

  static DateTime? _parseDateUtc(String iso) {
    final clean = iso.length >= 10 ? iso.substring(0, 10) : iso;
    final parts = clean.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime.utc(y, m, d);
  }
}
