import 'package:intl/intl.dart';

enum CurrencyCode { idr, usd }

class QuantityScale {
  /// 1 unit = 100,000,000 micro-units (supports IDX whole shares, Reksadana 4dp,
  /// gold grams, and Bitcoin 8dp satoshis with zero floating-point drift).
  static const int factor = 100000000;
  static final BigInt bigFactor = BigInt.from(factor);

  static int fromDouble(double value) => (value * factor).round();

  static double toDouble(int microUnits) => microUnits / factor;

  static int parseDecimal(String raw) {
    final cleaned = raw.trim().replaceAll(',', '.');
    final parsed = double.tryParse(cleaned);
    if (parsed == null) return 0;
    return (parsed * factor).round();
  }

  /// Exact integer valuation: (quantityMicro * unitPriceMinor) / 1e8 rounded half-up.
  static int valueMinor(int quantityMicro, int unitPriceMinor) {
    final numerator = BigInt.from(quantityMicro) * BigInt.from(unitPriceMinor);
    if (numerator == BigInt.zero) return 0;
    final half = bigFactor ~/ BigInt.two;
    final adjusted = numerator.isNegative ? numerator - half : numerator + half;
    return (adjusted ~/ bigFactor).toInt();
  }

  /// Exact weighted average cost per 1.0 unit in minor currency units.
  static int unitCostMinor(int totalCostMinor, int quantityMicro) {
    if (quantityMicro <= 0) return 0;
    final numerator = BigInt.from(totalCostMinor) * bigFactor;
    final denom = BigInt.from(quantityMicro);
    return ((numerator + (denom ~/ BigInt.two)) ~/ denom).toInt();
  }

  static String format(int microUnits) {
    final value = toDouble(microUnits);
    if (value == value.roundToDouble()) {
      return NumberFormat('#,##0', 'en_US').format(value.round());
    }
    if (value.abs() < 1) {
      return value
          .toStringAsFixed(6)
          .replaceFirst(RegExp(r'0+$'), '')
          .replaceFirst(RegExp(r'\.$'), '');
    }
    return value
        .toStringAsFixed(4)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
}

class MoneyMath {
  /// Converts minor units (IDR whole Rupiah, USD cents) into exact IDR whole Rupiah.
  static int toIdrMinor(
    int amountMinor,
    CurrencyCode currency,
    int usdIdrRate,
  ) {
    if (currency == CurrencyCode.idr) return amountMinor;
    // amountMinor is USD cents -> (cents * usdIdrRate) / 100 rounded
    final num = BigInt.from(amountMinor) * BigInt.from(usdIdrRate);
    final hundred = BigInt.from(100);
    final half = BigInt.from(50);
    final adjusted = num.isNegative ? num - half : num + half;
    return (adjusted ~/ hundred).toInt();
  }

  static String format(int amountMinor, CurrencyCode currency) {
    final neg = amountMinor < 0;
    final abs = amountMinor.abs();
    final sign = neg ? '-' : '';
    switch (currency) {
      case CurrencyCode.idr:
        return '${sign}Rp ${NumberFormat('#,##0', 'id_ID').format(abs)}';
      case CurrencyCode.usd:
        final dollars = abs / 100.0;
        return '$sign\$${NumberFormat('#,##0.00', 'en_US').format(dollars)}';
    }
  }

  static String formatCompact(int amountMinor, CurrencyCode currency) {
    final neg = amountMinor < 0;
    final abs = amountMinor.abs();
    final sign = neg ? '-' : '';
    if (currency == CurrencyCode.idr) {
      if (abs >= 1000000000) {
        return '${sign}Rp ${(abs / 1000000000).toStringAsFixed(2)}B';
      }
      if (abs >= 1000000) {
        return '${sign}Rp ${(abs / 1000000).toStringAsFixed(1)}M';
      }
      if (abs >= 1000) {
        return '${sign}Rp ${(abs / 1000).toStringAsFixed(0)}K';
      }
      return '${sign}Rp $abs';
    }
    final dollars = abs / 100.0;
    if (dollars >= 1000000) {
      return '$sign\$${(dollars / 1000000).toStringAsFixed(2)}M';
    }
    if (dollars >= 1000) {
      return '$sign\$${(dollars / 1000).toStringAsFixed(1)}K';
    }
    return '$sign\$${dollars.toStringAsFixed(2)}';
  }

  /// Parses Indonesian or international money strings into exact minor units:
  /// Handles "Rp 1.250.000", "1.250.000,50", "(250.000)", "-1,250.50", "125000".
  static int? parseToMinor(String raw, CurrencyCode currency) {
    var s = raw.trim();
    if (s.isEmpty) return null;

    var negative = false;
    if (s.startsWith('(') && s.endsWith(')')) {
      negative = true;
      s = s.substring(1, s.length - 1).trim();
    }
    if (s.startsWith('-') || s.toUpperCase().endsWith('DB')) {
      negative = true;
    }
    s = s
        .replaceAll(RegExp(r'IDR|RP|USD|\$|DB|CR', caseSensitive: false), '')
        .replaceAll(RegExp(r'[^0-9.,]'), '');
    if (s.isEmpty) return null;

    // Detect decimal vs thousand separator cleanly
    final lastDot = s.lastIndexOf('.');
    final lastComma = s.lastIndexOf(',');
    String normalized;

    if (lastDot != -1 && lastComma != -1) {
      if (lastComma > lastDot) {
        // Indonesian/EU: 1.250.000,50
        normalized = s.replaceAll('.', '').replaceAll(',', '.');
      } else {
        // US: 1,250,000.50
        normalized = s.replaceAll(',', '');
      }
    } else if (lastComma != -1) {
      final after = s.length - lastComma - 1;
      if (after == 2 || after == 1) {
        normalized = s.replaceAll(',', '.');
      } else {
        normalized = s.replaceAll(',', '');
      }
    } else if (lastDot != -1) {
      final after = s.length - lastDot - 1;
      final dotCount = '.'.allMatches(s).length;
      if (dotCount > 1 || after == 3) {
        // 1.250.000 or 250.000 -> Indonesian thousands
        normalized = s.replaceAll('.', '');
      } else {
        normalized = s;
      }
    } else {
      normalized = s;
    }

    final val = double.tryParse(normalized);
    if (val == null) return null;
    final minor = currency == CurrencyCode.idr
        ? val.round()
        : (val * 100).round();
    return negative ? -minor : minor;
  }

  /// Parses common Indonesian & ISO date strings:
  /// "2026-12-22", "22/12/2026", "22-12-2026", "22 Des 2026", "22 Dec 2026".
  static DateTime? parseIndonesianDate(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final iso = DateTime.tryParse(s);
    if (iso != null) return DateTime(iso.year, iso.month, iso.day);

    final slash = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})$').firstMatch(s);
    if (slash != null) {
      final d = int.parse(slash.group(1)!);
      final m = int.parse(slash.group(2)!);
      var y = int.parse(slash.group(3)!);
      if (y < 100) y += 2000;
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return DateTime(y, m, d);
      }
    }

    const months = {
      'jan': 1,
      'feb': 2,
      'mar': 3,
      'apr': 4,
      'mei': 5,
      'may': 5,
      'jun': 6,
      'jul': 7,
      'agu': 8,
      'agt': 8,
      'aug': 8,
      'sep': 9,
      'okt': 10,
      'oct': 10,
      'nov': 11,
      'des': 12,
      'dec': 12,
    };
    final named =
        RegExp(r'^(\d{1,2})\s+([A-Za-z]{3,})\s+(\d{2,4})$').firstMatch(s);
    if (named != null) {
      final d = int.parse(named.group(1)!);
      final mKey = named.group(2)!.substring(0, 3).toLowerCase();
      var y = int.parse(named.group(3)!);
      if (y < 100) y += 2000;
      final m = months[mKey];
      if (m != null) return DateTime(y, m, d);
    }

    return null;
  }
}
