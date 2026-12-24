import 'dart:convert';
import 'dart:math' as math;

import 'models.dart';

/// Tax-aware IPS rebalancing recommendation for a single asset class bucket.
class IpsAllocationRow {
  const IpsAllocationRow({
    required this.bucketKey,
    required this.currentIdr,
    required this.currentPct,
    required this.targetPct,
    required this.driftPct,
    required this.suggestedInflowIdr,
  });

  final String bucketKey;
  final int currentIdr;
  final double currentPct;
  final double targetPct;
  final double driftPct; // currentPct - targetPct
  final int suggestedInflowIdr;
}

/// Pure-Dart IPS rebalancing & manual fixed-asset depreciation helper.
/// Zero Flutter/Material/Supabase imports (Gate 1 compliant).
class IpsRebalanceEngine {
  IpsRebalanceEngine._();

  static const Map<String, double> defaultTargetsPct = {
    'IDX Stocks': 30.0,
    'US / Global': 30.0,
    'Reksadana & SBN': 25.0,
    'Gold': 5.0,
    'Crypto': 5.0,
    'RDN / RDL Cash': 5.0,
  };

  /// Parses persisted JSON target percentages safely, falling back to
  /// [defaultTargetsPct] when empty or malformed.
  static Map<String, double> parseTargetsJson(String rawJson) {
    if (rawJson.trim().isEmpty) {
      return Map<String, double>.from(defaultTargetsPct);
    }
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) {
        return Map<String, double>.from(defaultTargetsPct);
      }
      final out = <String, double>{};
      for (final entry in decoded.entries) {
        final key = entry.key.toString();
        final v = entry.value;
        if (v is num && v.isFinite && v >= 0) {
          out[key] = v.toDouble();
        }
      }
      if (out.isEmpty) {
        return Map<String, double>.from(defaultTargetsPct);
      }
      // Ensure every default bucket exists if older saved config omitted one.
      for (final entry in defaultTargetsPct.entries) {
        out.putIfAbsent(entry.key, () => 0.0);
      }
      return out;
    } catch (_) {
      return Map<String, double>.from(defaultTargetsPct);
    }
  }

  /// Serializes target percentages cleanly for `app_settings` storage.
  static String encodeTargetsJson(Map<String, double> targets) {
    final clean = <String, double>{};
    for (final entry in targets.entries) {
      clean[entry.key] = entry.value.isFinite && entry.value >= 0
          ? entry.value.clamp(0.0, 100.0)
          : 0.0;
    }
    return jsonEncode(clean);
  }

  /// Computes underweight/overweight drift and allocates `newCashInflowIdr`
  /// proportionally to underweight buckets first (avoiding unnecessary taxable sells).
  static List<IpsAllocationRow> computeInflowPlan({
    required Map<String, int> allocationByClassIdr,
    required Map<String, double> targetsPct,
    int newCashInflowIdr = 10000000,
  }) {
    final keys = <String>{...targetsPct.keys, ...allocationByClassIdr.keys};
    final currentTotal = allocationByClassIdr.values.fold<int>(0, (s, v) => s + math.max(0, v));
    final futureTotal = currentTotal + math.max(0, newCashInflowIdr);
    final sumTargets = targetsPct.values.fold<double>(0.0, (s, v) => s + math.max(0.0, v));
    final norm = sumTargets > 0 ? (100.0 / sumTargets) : 1.0;

    final gaps = <String, double>{};
    var totalGap = 0.0;
    for (final k in keys) {
      final cur = math.max(0, allocationByClassIdr[k] ?? 0);
      final tgtPct = math.max(0.0, targetsPct[k] ?? 0.0) * norm;
      final desiredAfterInflow = futureTotal * (tgtPct / 100.0);
      final gap = math.max(0.0, desiredAfterInflow - cur);
      gaps[k] = gap;
      totalGap += gap;
    }

    final rows = <IpsAllocationRow>[];
    for (final k in keys) {
      final cur = math.max(0, allocationByClassIdr[k] ?? 0);
      final curPct = currentTotal > 0 ? (cur / currentTotal) * 100.0 : 0.0;
      final tgtPct = math.max(0.0, targetsPct[k] ?? 0.0) * norm;
      final suggested = (totalGap > 0 && newCashInflowIdr > 0)
          ? ((gaps[k]! / totalGap) * newCashInflowIdr).round()
          : 0;
      rows.add(
        IpsAllocationRow(
          bucketKey: k,
          currentIdr: cur,
          currentPct: curPct,
          targetPct: tgtPct,
          driftPct: curPct - tgtPct,
          suggestedInflowIdr: suggested,
        ),
      );
    }

    rows.sort((a, b) => b.suggestedInflowIdr.compareTo(a.suggestedInflowIdr));
    return rows;
  }

  /// Calculates straight-line suggested fair value based on `depreciationRateBps`
  /// (annual bps, e.g. `1500` = `15%/yr`) and elapsed days since `purchaseDate`.
  /// Never mutates historical `purchasePriceIdr`!
  static int suggestedDepreciatedValue(FixedAsset asset, String asOfDateIso) {
    final base = asset.purchasePriceIdr > 0
        ? asset.purchasePriceIdr
        : asset.currentValueIdr;
    if (base <= 0 || asset.depreciationRateBps <= 0) {
      return asset.currentValueIdr;
    }
    final pDate = _parseDate(asset.purchaseDate);
    final aDate = _parseDate(asOfDateIso);
    if (pDate == null || aDate == null || !aDate.isAfter(pDate)) {
      return base;
    }
    final yearsElapsed = aDate.difference(pDate).inDays / 365.0;
    final annualRate = asset.depreciationRateBps / 10000.0;
    // Cap cumulative depreciation at 90% (10% salvage value floor).
    final depFrac = (yearsElapsed * annualRate).clamp(0.0, 0.90);
    return (base * (1.0 - depFrac)).round();
  }

  static DateTime? _parseDate(String iso) {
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
