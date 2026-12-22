import '../models/finance_models.dart';
import '../money/money_math.dart';

class ParsedCsvPreview {
  const ParsedCsvPreview({
    required this.headers,
    required this.rows,
    required this.delimiter,
  });

  final List<String> headers;
  final List<List<String>> rows;
  final String delimiter;
}

class CsvImportResult {
  const CsvImportResult({
    required this.transactions,
    required this.skippedRows,
    required this.duplicateRows,
  });

  final List<CashTransaction> transactions;
  final int skippedRows;
  final int duplicateRows;
}

/// RFC-4180 CSV parser & Indonesian statement normalizer.
/// Never fabricates bank headers: inspects raw file rows and maps columns explicitly.
class CsvImporterService {
  static String detectDelimiter(String raw) {
    final firstLine = raw.split(RegExp(r'\r?\n')).firstWhere(
          (l) => l.trim().isNotEmpty,
          orElse: () => '',
        );
    final commas = ','.allMatches(firstLine).length;
    final semis = ';'.allMatches(firstLine).length;
    final tabs = '\t'.allMatches(firstLine).length;
    if (tabs > commas && tabs > semis) return '\t';
    if (semis > commas) return ';';
    return ',';
  }

  static List<List<String>> parseTable(String raw, {String? delimiter}) {
    var content = raw;
    if (content.startsWith('\uFEFF')) {
      content = content.substring(1);
    }
    final sep = delimiter ?? detectDelimiter(content);
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < content.length; i++) {
      final ch = content[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < content.length && content[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == sep) {
          row.add(field.toString().trim());
          field.clear();
        } else if (ch == '\r') {
          continue;
        } else if (ch == '\n') {
          row.add(field.toString().trim());
          field.clear();
          if (row.any((c) => c.isNotEmpty)) {
            rows.add(row);
          }
          row = <String>[];
        } else {
          field.write(ch);
        }
      }
    }

    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString().trim());
      if (row.any((c) => c.isNotEmpty)) {
        rows.add(row);
      }
    }
    return rows;
  }

  static ParsedCsvPreview inspect(String raw, {bool hasHeader = true}) {
    final delimiter = detectDelimiter(raw);
    final table = parseTable(raw, delimiter: delimiter);
    if (table.isEmpty) {
      return ParsedCsvPreview(
        headers: const [],
        rows: const [],
        delimiter: delimiter,
      );
    }
    if (hasHeader) {
      return ParsedCsvPreview(
        headers: table.first,
        rows: table.skip(1).toList(),
        delimiter: delimiter,
      );
    }
    final headers = List<String>.generate(
      table.first.length,
      (i) => 'Column ${i + 1}',
    );
    return ParsedCsvPreview(
      headers: headers,
      rows: table,
      delimiter: delimiter,
    );
  }

  static String txFingerprint(DateTime date, int amountMinor, String merchant) {
    final d = date.toIso8601String().substring(0, 10);
    final m = merchant.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    return '$d|$amountMinor|$m';
  }

  static CsvImportResult mapRows({
    required List<List<String>> rows,
    required CsvPreset preset,
    required CashAccount account,
    required Set<String> existingFingerprints,
  }) {
    final created = <CashTransaction>[];
    final seen = {...existingFingerprints};
    var skipped = 0;
    var duplicates = 0;
    var seq = 0;

    for (final row in rows) {
      if (preset.dateColumn >= row.length ||
          preset.descriptionColumn >= row.length) {
        skipped++;
        continue;
      }

      final date = MoneyMath.parseIndonesianDate(row[preset.dateColumn]);
      final desc = row[preset.descriptionColumn].trim();
      if (date == null || desc.isEmpty) {
        skipped++;
        continue;
      }

      int? signedMinor;
      if (preset.debitColumn != null || preset.creditColumn != null) {
        final debitStr =
            preset.debitColumn != null && preset.debitColumn! < row.length
                ? row[preset.debitColumn!]
                : '';
        final creditStr =
            preset.creditColumn != null && preset.creditColumn! < row.length
                ? row[preset.creditColumn!]
                : '';
        final debit = MoneyMath.parseToMinor(debitStr, account.currency);
        final credit = MoneyMath.parseToMinor(creditStr, account.currency);
        if (debit != null && debit.abs() > 0) {
          signedMinor = -debit.abs();
        } else if (credit != null && credit.abs() > 0) {
          signedMinor = credit.abs();
        }
      } else if (preset.amountColumn != null &&
          preset.amountColumn! < row.length) {
        signedMinor = MoneyMath.parseToMinor(
          row[preset.amountColumn!],
          account.currency,
        );
      }

      if (signedMinor == null || signedMinor == 0) {
        skipped++;
        continue;
      }
      if (preset.invertSign) {
        signedMinor = -signedMinor;
      }

      final isIncome = signedMinor > 0;
      final absAmount = signedMinor.abs();
      final fp = txFingerprint(date, absAmount, desc);
      if (seen.contains(fp)) {
        duplicates++;
        continue;
      }
      seen.add(fp);

      final inferredCategory = _inferCategory(desc, isIncome);
      created.add(
        CashTransaction(
          id: 'csv_${DateTime.now().microsecondsSinceEpoch}_${seq++}',
          accountId: account.id,
          type: isIncome ? CashTxType.income : CashTxType.expense,
          amountMinor: absAmount,
          currency: account.currency,
          category: inferredCategory,
          merchant: desc,
          date: date,
          source: 'csv',
          note: 'Imported via ${preset.name}',
        ),
      );
    }

    return CsvImportResult(
      transactions: created,
      skippedRows: skipped,
      duplicateRows: duplicates,
    );
  }

  static String _inferCategory(String desc, bool isIncome) {
    final lower = desc.toLowerCase();
    if (isIncome) {
      if (lower.contains('gaji') || lower.contains('payroll')) return 'Salary';
      if (lower.contains('dividen')) return 'Dividend';
      return 'Other Income';
    }
    if (lower.contains('pertamina') ||
        lower.contains('spbu') ||
        lower.contains('shell') ||
        lower.contains('gojek') ||
        lower.contains('grab')) {
      return 'Transport';
    }
    if (lower.contains('kopi') ||
        lower.contains('coffee') ||
        lower.contains('indomaret') ||
        lower.contains('alfamart') ||
        lower.contains('gofood') ||
        lower.contains('resto')) {
      return 'Food & Dining';
    }
    if (lower.contains('pln') ||
        lower.contains('listrik') ||
        lower.contains('telkom') ||
        lower.contains('biznet')) {
      return 'Bills & Utilities';
    }
    return 'General';
  }
}
