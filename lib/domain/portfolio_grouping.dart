// Pure-Dart portfolio grouping, sorting, and RDN custody cash reconciliation.
// ZERO Flutter / Material / Supabase imports (Gate 1 compliant).

import 'ledger_engine.dart';
import 'models.dart';
import 'portfolio_engine.dart';

enum PortfolioGroupMode {
  assetClass('Class'),
  riskTier('Tier'),
  broker('Broker');

  const PortfolioGroupMode(this.label);
  final String label;
}

enum PortfolioSortMode {
  valueDesc('Value ↓'),
  returnPctDesc('Return %'),
  nameAsc('A–Z');

  const PortfolioSortMode(this.label);
  final String label;

  PortfolioSortMode get next => switch (this) {
        PortfolioSortMode.valueDesc => PortfolioSortMode.returnPctDesc,
        PortfolioSortMode.returnPctDesc => PortfolioSortMode.nameAsc,
        PortfolioSortMode.nameAsc => PortfolioSortMode.valueDesc,
      };
}

enum PortfolioRiskTier {
  cashYield('Cash & Yield', 'Liquid RDN & Deposito'),
  fixedIncome('Fixed Income & Funds', 'Reksadana & SBN'),
  growth('Growth Equities', 'IDX & Global Stocks'),
  alternatives('Alternatives', 'Gold, Crypto & P2P');

  const PortfolioRiskTier(this.label, this.subtitle);
  final String label;
  final String subtitle;
}

PortfolioRiskTier riskTierForAssetClass(PortfolioAssetClass cls) =>
    switch (cls) {
      PortfolioAssetClass.deposito => PortfolioRiskTier.cashYield,
      PortfolioAssetClass.reksadana ||
      PortfolioAssetClass.sbnObligasi ||
      PortfolioAssetClass.reksadanaSbn =>
        PortfolioRiskTier.fixedIncome,
      PortfolioAssetClass.idxStocks ||
      PortfolioAssetClass.usGlobal =>
        PortfolioRiskTier.growth,
      PortfolioAssetClass.gold ||
      PortfolioAssetClass.crypto ||
      PortfolioAssetClass.p2pLending =>
        PortfolioRiskTier.alternatives,
    };

class PortfolioRdnEntry {
  const PortfolioRdnEntry({
    required this.account,
    required this.balanceIdr,
  });

  final Account account;
  final int balanceIdr;
}

class PortfolioGroupSection {
  const PortfolioGroupSection({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.colorKey,
    required this.isRdnCash,
    required this.totalIdr,
    required this.weightPct,
    required this.costBasisIdr,
    required this.totalPnlIdr,
    required this.returnPct,
    required this.staleCount,
    required this.holdings,
    required this.rdnEntries,
  });

  final String key;
  final String title;
  final String subtitle;
  final String colorKey;
  final bool isRdnCash;
  final int totalIdr;
  final double weightPct;
  final int costBasisIdr;
  final int totalPnlIdr;
  final double returnPct;
  final int staleCount;
  final List<HoldingValuation> holdings;
  final List<PortfolioRdnEntry> rdnEntries;

  int get itemCount => holdings.length + rdnEntries.length;
}

/// Groups portfolio holdings + live RDN/RDL custody cash into calm Kakeibo sections.
/// Guarantee: when [filterAssetClassKey] is null,
/// `SUM(section.totalIdr) == portfolioTotalIdr` to Rp 0.
class PortfolioGrouper {
  PortfolioGrouper._();

  static const String rdnCashBucketKey = 'RDN / RDL Cash';

  static List<PortfolioGroupSection> buildGroups({
    required List<HoldingValuation> valuations,
    required PortfolioSummary? summary,
    required List<PortfolioRdnEntry> rdnEntries,
    required int portfolioTotalIdr,
    PortfolioGroupMode groupMode = PortfolioGroupMode.assetClass,
    PortfolioSortMode sortMode = PortfolioSortMode.valueDesc,
    String? filterAssetClassKey,
  }) {
    final activeFilter = filterAssetClassKey?.trim();
    final hasFilter = activeFilter != null && activeFilter.isNotEmpty;

    final filteredHoldings = hasFilter
        ? valuations
            .where((hv) => hv.holding.assetClass.dbValue == activeFilter)
            .toList()
        : List<HoldingValuation>.of(valuations);

    final filteredRdn = (!hasFilter || activeFilter == rdnCashBucketKey)
        ? List<PortfolioRdnEntry>.of(rdnEntries)
        : const <PortfolioRdnEntry>[];

    final holdingsByKey = <String, List<HoldingValuation>>{};
    final metaByKey = <String, ({String title, String subtitle, String colorKey})>{};

    for (final hv in filteredHoldings) {
      final cls = hv.holding.assetClass;
      final String key;
      final String title;
      final String subtitle;
      final String colorKey;

      switch (groupMode) {
        case PortfolioGroupMode.assetClass:
          key = cls.dbValue;
          title = cls.dbValue;
          subtitle = cls.isLegacyCombined
              ? 'Legacy combined bucket'
              : riskTierForAssetClass(cls).label;
          colorKey = cls.dbValue;
        case PortfolioGroupMode.riskTier:
          final tier = riskTierForAssetClass(cls);
          key = tier.label;
          title = tier.label;
          subtitle = tier.subtitle;
          colorKey = tier.name;
        case PortfolioGroupMode.broker:
          final rawBroker = hv.holding.broker.trim();
          final norm = rawBroker.isEmpty ? 'Other' : rawBroker;
          key = 'broker:${norm.toLowerCase()}';
          title = norm;
          subtitle = 'Platform / Custody';
          colorKey = norm;
      }

      holdingsByKey.putIfAbsent(key, () => []).add(hv);
      metaByKey.putIfAbsent(
        key,
        () => (title: title, subtitle: subtitle, colorKey: colorKey),
      );
    }

    // Attach RDN / RDL Cash into Cash & Yield in Tier mode, or as its own
    // dedicated visible group in Asset Class & Broker modes.
    final rdnByKey = <String, List<PortfolioRdnEntry>>{};
    if (filteredRdn.isNotEmpty) {
      if (groupMode == PortfolioGroupMode.riskTier) {
        final cashKey = PortfolioRiskTier.cashYield.label;
        rdnByKey[cashKey] = filteredRdn;
        metaByKey.putIfAbsent(
          cashKey,
          () => (
            title: PortfolioRiskTier.cashYield.label,
            subtitle: PortfolioRiskTier.cashYield.subtitle,
            colorKey: PortfolioRiskTier.cashYield.name,
          ),
        );
      } else {
        rdnByKey[rdnCashBucketKey] = filteredRdn;
        metaByKey.putIfAbsent(
          rdnCashBucketKey,
          () => (
            title: rdnCashBucketKey,
            subtitle: 'Brokerage settlement cash',
            colorKey: rdnCashBucketKey,
          ),
        );
      }
    }

    final allKeys = <String>{...holdingsByKey.keys, ...rdnByKey.keys};
    final sections = <PortfolioGroupSection>[];

    for (final key in allKeys) {
      final list = List<HoldingValuation>.of(holdingsByKey[key] ?? const []);
      list.sort((a, b) => _compareHoldings(a, b, sortMode));
      final rdns = List<PortfolioRdnEntry>.of(rdnByKey[key] ?? const [])
        ..sort((a, b) => b.balanceIdr.compareTo(a.balanceIdr));

      var holdingMv = 0;
      var costBasis = 0;
      var stale = 0;
      for (final hv in list) {
        holdingMv += hv.marketValueIdr;
        costBasis += hv.costBasisFrozenIdr;
        final replay = summary?.holdingResults[hv.holding.id];
        if (replay?.priceStaleness == PriceStaleness.stale) {
          stale++;
        }
      }
      final rdnSum = rdns.fold<int>(0, (s, e) => s + e.balanceIdr);
      final total = holdingMv + rdnSum;
      final pnl = holdingMv - costBasis;
      final retPct = costBasis > 0 ? (pnl / costBasis) * 100.0 : 0.0;
      final weightPct =
          portfolioTotalIdr > 0 ? (total / portfolioTotalIdr) * 100.0 : 0.0;
      final meta = metaByKey[key]!;

      sections.add(
        PortfolioGroupSection(
          key: key,
          title: meta.title,
          subtitle: meta.subtitle,
          colorKey: meta.colorKey,
          isRdnCash: list.isEmpty && rdns.isNotEmpty,
          totalIdr: total,
          weightPct: weightPct,
          costBasisIdr: costBasis,
          totalPnlIdr: pnl,
          returnPct: retPct,
          staleCount: stale,
          holdings: list,
          rdnEntries: rdns,
        ),
      );
    }

    sections.sort((a, b) {
      if (groupMode == PortfolioGroupMode.broker && a.isRdnCash != b.isRdnCash) {
        return a.isRdnCash ? 1 : -1;
      }
      final byTotal = b.totalIdr.compareTo(a.totalIdr);
      if (byTotal != 0) return byTotal;
      return a.title.compareTo(b.title);
    });

    return sections;
  }

  static int _compareHoldings(
    HoldingValuation a,
    HoldingValuation b,
    PortfolioSortMode mode,
  ) {
    switch (mode) {
      case PortfolioSortMode.valueDesc:
        final cmp = b.marketValueIdr.compareTo(a.marketValueIdr);
        if (cmp != 0) return cmp;
        return a.holding.symbol.compareTo(b.holding.symbol);
      case PortfolioSortMode.returnPctDesc:
        final cmp = b.nativeReturnPct.compareTo(a.nativeReturnPct);
        if (cmp != 0) return cmp;
        return b.marketValueIdr.compareTo(a.marketValueIdr);
      case PortfolioSortMode.nameAsc:
        return a.holding.symbol
            .toLowerCase()
            .compareTo(b.holding.symbol.toLowerCase());
    }
  }
}
