/// Pure Dart Indonesian Rupiah (`id_ID`) integer formatters and decimal-safe parsers.
/// ZERO Flutter UI imports. All IDR amounts are exact `int` (zero floating-point drift).
class IdrFormatters {
  /// Formats absolute integer with Indonesian dot thousand separators:
  /// `185732270` -> `185.732.270`.
  static String formatInt(int value) {
    final absStr = value.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < absStr.length; i++) {
      final remaining = absStr.length - i;
      if (i > 0 && remaining % 3 == 0) {
        buf.write('.');
      }
      buf.write(absStr[i]);
    }
    return buf.toString();
  }

  /// Formats integer Rupiah in unified `id_ID` locale:
  /// `185732270` -> `Rp 185.732.270`, `-54500` -> `-Rp 54.500`.
  static String formatRp(
    int value, {
    bool masked = false,
    bool showPlus = false,
  }) {
    if (masked) return 'Rp •••••••';
    final sign = value < 0
        ? '-'
        : (showPlus && value > 0)
            ? '+'
            : '';
    return '${sign}Rp ${formatInt(value)}';
  }

  /// Formats compact Indonesian Rupiah:
  /// `53500000` -> `Rp 53,5 Jt`, `3000000000` -> `Rp 3,00 M`, `650000` -> `Rp 650 Rb`.
  static String formatCompactRp(
    int value, {
    bool masked = false,
    bool showPlus = false,
  }) {
    if (masked) return 'Rp •••';
    final a = value.abs();
    final sign = value < 0
        ? '-'
        : (showPlus && value > 0)
            ? '+'
            : '';
    if (a >= 1000000000) {
      final v = (a / 1000000000).toStringAsFixed(2).replaceAll('.', ',');
      return '${sign}Rp $v M';
    }
    if (a >= 1000000) {
      final v = (a / 1000000).toStringAsFixed(1).replaceAll('.', ',');
      return '${sign}Rp $v Jt';
    }
    if (a >= 1000) {
      final v = (a / 1000).round();
      return '${sign}Rp $v Rb';
    }
    return '${sign}Rp $a';
  }

  /// Formats a percentage with Indonesian comma decimal separator, e.g. `54,2%`.
  static String formatPercent(
    double value, {
    int decimals = 1,
    bool showPlus = false,
  }) {
    final sign = showPlus && value > 0 ? '+' : '';
    final formatted = value.toStringAsFixed(decimals).replaceAll('.', ',');
    return '$sign$formatted%';
  }

  /// Formats basis points (e.g., `5420` -> `54,2%`).
  static String formatBpsPercent(int bps, {int decimals = 1}) =>
      formatPercent(bps / 100.0, decimals: decimals);

  /// Formats signed integer with Indonesian dot thousand separators:
  /// `0` -> `'0'`, `-1250000` -> `'-1.250.000'`, `1250000` -> `'1.250.000'`.
  static String formatSignedInt(int value) {
    if (value == 0) return '0';
    return value < 0 ? '-${formatInt(value)}' : formatInt(value);
  }

  /// Formats live user-typed digits as Indonesian dot-separated integer (`1250000` -> `1.250.000`).
  static String formatLiveInput(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';
    final parsed = int.tryParse(digits);
    if (parsed == null) return '';
    return formatInt(parsed);
  }

  /// Formats live user-typed signed digits preserving a single leading `-`
  /// (`'-1250000'` -> `'-1.250.000'`, `'-'` -> `'-'`, `''` -> `''`).
  static String formatSignedLiveInput(String raw) {
    final isNeg = raw.trimLeft().startsWith('-');
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return isNeg ? '-' : '';
    final parsed = int.tryParse(digits);
    if (parsed == null) return isNeg ? '-' : '';
    return isNeg && parsed != 0 ? '-${formatInt(parsed)}' : formatInt(parsed);
  }

  /// Reads formatted IDR input back to exact integer (`1.250.000` -> `1250000`).
  static int readFormattedInt(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return 0;
    return int.tryParse(digits) ?? 0;
  }

  /// Decimal-safe Indonesian money parser:
  /// - `"Rp 41.062,00"` -> `41062`
  /// - `"IDR 400,000.00"` -> `400000`
  /// - `"-Rp 54.500"` -> `-54500`
  /// - `"(Rp 125.000,00)"` -> `-125000`
  /// - `"1.250.000"` -> `1250000`
  static int parseIndonesianMoney(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 0;
    final s = raw.trim();
    final isNeg = s.contains('-') ||
        RegExp(r'\(.*\)').hasMatch(s) ||
        RegExp(r'\bDB\b|\bDR\b', caseSensitive: false).hasMatch(s);

    var cleaned = s.replaceAll(RegExp(r'[^0-9.,]'), '');
    if (cleaned.isEmpty) return 0;

    // Strip trailing 2-digit fractional decimals (,00 or .00 or ,50) before integer parse.
    // Guard: only treat .XX or ,XX as decimal when followed by exactly 2 digits at end.
    cleaned = cleaned.replaceFirst(RegExp(r'[.,]\d{2}$'), '');

    final intDigits = cleaned.replaceAll(RegExp(r'[.,]'), '');
    final intVal = int.tryParse(intDigits) ?? 0;
    return isNeg ? -intVal : intVal;
  }

  /// Evaluates simple calculator expressions from Quick Record numpad (`"25000+15000-5000"` -> `35000`).
  static int evalCalculatorExpression(String expr) {
    if (expr.trim().isEmpty) return 0;
    final safe = expr.replaceAll(RegExp(r'[^0-9+\-]'), '');
    if (safe.isEmpty) return 0;
    final matches = RegExp(r'[+\-]?\d+').allMatches(safe);
    var total = 0;
    for (final m in matches) {
      total += int.tryParse(m.group(0)!) ?? 0;
    }
    return total < 0 ? 0 : total;
  }

  /// Formats a live calculator expression with dot thousands separators for preview
  /// (`"25000+14500"` -> `"25.000 + 14.500 ="`). Returns `''` when no operator is present.
  static String formatCalculatorExpression(String expr) {
    final safe = expr.replaceAll(RegExp(r'[^0-9+\-]'), '');
    if (safe.isEmpty || (!safe.contains('+') && !safe.contains('-'))) {
      return '';
    }
    final buf = StringBuffer();
    final tokens = RegExp(r'\d+|[+\-]').allMatches(safe);
    for (final m in tokens) {
      final tok = m.group(0)!;
      if (tok == '+' || tok == '-') {
        if (buf.isNotEmpty) buf.write(' ');
        buf.write(tok);
        buf.write(' ');
      } else {
        final parsed = int.tryParse(tok);
        buf.write(parsed != null ? formatInt(parsed) : tok);
      }
    }
    final text = buf.toString().trimRight();
    if (text.endsWith('+') || text.endsWith('-')) return text;
    return '$text =';
  }
}
