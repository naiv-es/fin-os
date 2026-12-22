/// Pure Dart live Asia/Jakarta (WIB, UTC+7) clock and ISO-8601 date utilities.
/// ZERO Flutter UI imports.
class WibClock {
  WibClock({DateTime Function()? nowUtc})
      : _nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  static const Duration wibOffset = Duration(hours: 7);

  final DateTime Function() _nowUtc;

  /// Current wall-clock DateTime in Asia/Jakarta (UTC+7), represented as UTC fields
  /// so year/month/day/hour/minute/second always reflect exact WIB regardless of device TZ.
  DateTime nowWib() => _nowUtc().add(wibOffset);

  /// Current WIB date as strict ISO `YYYY-MM-DD`.
  String todayIso() => formatIsoDate(nowWib());

  /// Current WIB year-month as `YYYY-MM`.
  String currentYm() => todayIso().substring(0, 7);

  /// Current WIB day of month (`1..31`).
  int dayOfMonth() => nowWib().day;

  /// Current WIB timestamp as `YYYY-MM-DDTHH:MM:SS+07:00`.
  String nowIsoTimestamp() {
    final dt = nowWib();
    return '${formatIsoDate(dt)}T${_p2(dt.hour)}:${_p2(dt.minute)}:${_p2(dt.second)}+07:00';
  }

  static String formatIsoDate(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${_p2(dt.month)}-${_p2(dt.day)}';

  static String _p2(int v) => v.toString().padLeft(2, '0');

  /// Number of calendar days in a `YYYY-MM` period.
  static int daysInMonth(String ym) {
    final parts = ym.split('-');
    if (parts.length != 2) return 30;
    final y = int.tryParse(parts[0]) ?? 2026;
    final m = int.tryParse(parts[1]) ?? 1;
    // Day 0 of next month gives last day of current month.
    return DateTime.utc(y, m + 1, 0).day;
  }

  /// Shifts a `YYYY-MM` period by [deltaMonths].
  static String shiftYm(String ym, int deltaMonths) {
    final parts = ym.split('-');
    final y = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 2026;
    final m = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 1;
    final dt = DateTime.utc(y, m + deltaMonths, 1);
    return '${dt.year.toString().padLeft(4, '0')}-${_p2(dt.month)}';
  }

  /// Human-readable short month label, e.g., `2026-12` -> `Dec 2026`.
  static String formatMonthLabel(String ym) {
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
    final parts = ym.split('-');
    if (parts.length != 2) return ym;
    final y = parts[0];
    final m = int.tryParse(parts[1]) ?? 1;
    final idx = (m - 1).clamp(0, 11);
    return '${months[idx]} $y';
  }

  /// Short 3-letter month name from `YYYY-MM`, e.g., `2026-12` -> `Dec`.
  static String shortMonthName(String ym) =>
      formatMonthLabel(ym).split(' ').first;

  /// Clamps day to valid day-of-month for [ym] and returns `YYYY-MM-DD`.
  static String dateInYm(String ym, int day) {
    final clamped = day.clamp(1, daysInMonth(ym));
    return '$ym-${_p2(clamped)}';
  }

  static const Map<String, int> _idMonths = {
    'jan': 1,
    'januari': 1,
    'january': 1,
    'feb': 2,
    'februari': 2,
    'february': 2,
    'mar': 3,
    'maret': 3,
    'march': 3,
    'apr': 4,
    'april': 4,
    'mei': 5,
    'may': 5,
    'jun': 6,
    'juni': 6,
    'june': 6,
    'jul': 7,
    'juli': 7,
    'july': 7,
    'agu': 8,
    'agt': 8,
    'agustus': 8,
    'aug': 8,
    'august': 8,
    'sep': 9,
    'sept': 9,
    'september': 9,
    'okt': 10,
    'oktober': 10,
    'oct': 10,
    'october': 10,
    'nov': 11,
    'november': 11,
    'des': 12,
    'desember': 12,
    'dec': 12,
    'december': 12,
  };

  /// Parses Indonesian/ISO date strings to strict `YYYY-MM-DD`.
  /// Supports `YYYY-MM-DD`, ISO timestamps, `DD/MM/YYYY`, `DD-MM-YYYY`, and `22 Des 2026`.
  String normalizeDateToIso(String raw, {String? fallbackIso}) {
    final s = raw.trim();
    if (s.isEmpty) return fallbackIso ?? todayIso();

    final isoMatch = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s);
    if (isoMatch != null) {
      final y = int.parse(isoMatch.group(1)!);
      final m = int.parse(isoMatch.group(2)!).clamp(1, 12);
      final d = int.parse(isoMatch.group(3)!).clamp(1, 31);
      return formatIsoDate(DateTime.utc(y, m, d));
    }

    final dmyMatch =
        RegExp(r'^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{2,4})').firstMatch(s);
    if (dmyMatch != null) {
      final d = int.parse(dmyMatch.group(1)!);
      final m = int.parse(dmyMatch.group(2)!);
      var y = int.parse(dmyMatch.group(3)!);
      if (y < 100) y += 2000;
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return formatIsoDate(DateTime.utc(y, m, d));
      }
    }

    final textMatch =
        RegExp(r'^(\d{1,2})\s+([A-Za-z]+)\s+(\d{4})').firstMatch(s);
    if (textMatch != null) {
      final d = int.parse(textMatch.group(1)!);
      final mon = _idMonths[textMatch.group(2)!.toLowerCase()];
      final y = int.parse(textMatch.group(3)!);
      if (mon != null && d >= 1 && d <= 31) {
        return formatIsoDate(DateTime.utc(y, mon, d));
      }
    }

    final parsed = DateTime.tryParse(s);
    if (parsed != null) {
      return formatIsoDate(parsed);
    }

    return fallbackIso ?? todayIso();
  }
}
