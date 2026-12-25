import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'idr_formatters.dart';
import 'models.dart';
import 'uuid_v7.dart';
import 'wib_clock.dart';

class ParsedCsvTransaction {
  const ParsedCsvTransaction({
    required this.isoDate,
    required this.merchant,
    required this.signedAmountIdr,
    required this.refNo,
    required this.txType,
    required this.categoryId,
    required this.sourceHash,
    required this.twinDedupeKey,
  });

  final String isoDate;
  final String merchant;
  final int signedAmountIdr;
  final String refNo;
  final TxType txType;
  final String categoryId;
  final String sourceHash;
  final String? twinDedupeKey;

  int get absAmountIdr => signedAmountIdr.abs();
}

class CsvBatchResult {
  const CsvBatchResult({
    required this.toInsert,
    required this.skippedDuplicates,
    required this.skippedInvalid,
  });

  final List<LedgerTransaction> toInsert;
  final int skippedDuplicates;
  final int skippedInvalid;
}

class ParsedNotificationAlert {
  const ParsedNotificationAlert({
    required this.sourcePackage,
    required this.rawTitle,
    required this.rawBody,
    required this.parsedDate,
    required this.parsedAmountIdr,
    required this.parsedMerchant,
    required this.suggestedAccountId,
    required this.suggestedCategoryId,
    required this.extractedRefNo,
    required this.dedupeKey,
    required this.isBrimoPrimaryTitle,
  });

  final String sourcePackage;
  final String rawTitle;
  final String rawBody;
  final String parsedDate;
  final int parsedAmountIdr;
  final String parsedMerchant;
  final String suggestedAccountId;
  final String suggestedCategoryId;
  final String? extractedRefNo;
  final String dedupeKey;
  final bool isBrimoPrimaryTitle;
}

/// Pure Dart RFC-4180 CSV parser, SHA-256 deterministic deduplication,
/// Indonesian category regex matcher, and BRImo QRIS / KK BRI twin-alert merger.
/// ZERO Flutter UI imports.
class CsvDedupeEngine {
  /// Whitelisted Indonesian banking/e-wallet Android packages for opt-in M4 auto-capture.
  static const Map<String, String> whitelistedPackages = {
    'id.co.bri.brimo': 'cc_bri',
    'com.bri.creditcard': 'cc_bri',
    'id.co.bri.creditcard': 'cc_bri',
    'com.bca.mybca.omni.android': 'bca',
    'com.bca': 'bca',
    'id.bmri.livin': 'mandiri',
    'id.krom.android': 'krom',
    'com.jago.digitalBanking': 'jago',
    'id.co.bankbkemobile.digitalbank': 'seabank',
    'com.gojek.gopay': 'gopay',
    'com.gojek.app': 'gopay',
    'com.shopee.id': 'shopeepay',
    'com.shopeepay.id': 'shopeepay',
    'ovo.id': 'ovo',
    'id.dana': 'dana',
  };

  /// Strict RFC-4180 single-row CSV parser handling quoted commas and escaped quotes `""`.
  /// Example: `22/12/2026,"PLANET BAN, Ceger","-Rp 35.000,00",REF276482`
  /// -> `['22/12/2026', 'PLANET BAN, Ceger', '-Rp 35.000,00', 'REF276482']`.
  static List<String> parseCsvRow(String line) {
    final out = <String>[];
    final cur = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          cur.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        out.add(cur.toString().trim());
        cur.clear();
      } else {
        cur.write(ch);
      }
    }
    out.add(cur.toString().trim());
    return out;
  }

  /// Parses multi-line CSV text into rows (supports CRLF and LF, skips empty lines).
  static List<List<String>> parseCsvTable(String rawCsv) {
    final rows = <List<String>>[];
    final lines = rawCsv.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      rows.add(parseCsvRow(line));
    }
    return rows;
  }

  /// Normalizes merchant names for deterministic SHA-256 hashing.
  static String normalizeMerchant(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Extracts last 6 alphanumeric characters of a reference number for twin-alert matching.
  static String? extractLast6Ref(String? refNo) {
    if (refNo == null) return null;
    final clean = refNo.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    if (clean.length < 4) return null;
    return clean.length <= 6 ? clean : clean.substring(clean.length - 6);
  }

  /// Deterministic SHA-256 `source_hash` over `(isoDate, amountIdr, normalizedMerchant, accountId, refNo)`.
  static String computeSourceHash({
    required String isoDate,
    required int amountIdr,
    required String merchant,
    required String accountId,
    String? refNo,
  }) {
    final payload = [
      isoDate.trim(),
      amountIdr.abs().toString(),
      normalizeMerchant(merchant),
      accountId.trim().toLowerCase(),
      (refNo ?? '').trim().toUpperCase(),
    ].join('|');
    return sha256.convert(utf8.encode(payload)).toString();
  }

  /// Twin-alert key `(last6(refNo), exactAmountIdr, isoDate)` for merging
  /// `BRImo QRIS` + `Notification BRI` alerts into ONE `Kartu Kredit BRI` entry.
  static String? computeTwinAlertDedupeKey({
    required String? refNo,
    required int amountIdr,
    required String isoDate,
  }) {
    final last6 = extractLast6Ref(refNo);
    if (last6 == null) return null;
    return '$last6|${amountIdr.abs()}|${isoDate.trim()}';
  }

  /// Auto-categorizes a merchant using the user's regex rules in [categories].
  static String autoCategorize({
    required String merchant,
    required TxType txType,
    required List<CategoryItem> categories,
  }) {
    if (txType.isInflow) return 'income';
    if (txType.isBalanceSheetTransfer) return 'transfer';
    if (txType == TxType.reconciliationAdj) return 'reconcile';

    for (final c in categories) {
      if (c.isArchived) continue;
      if (c.id == 'income' || c.id == 'transfer' || c.id == 'reconcile') {
        continue;
      }
      final pat = c.regexPattern;
      if (pat == null || pat.trim().isEmpty) continue;
      if (RegExp(pat, caseSensitive: false).hasMatch(merchant)) {
        return c.id;
      }
    }
    return 'meals';
  }

  /// Parses an Indonesian bank/CC CSV statement and filters out duplicates against [existingTransactions].
  /// Expects standard 3-or-4-column CSV (`Date,Description,Amount[,Ref]`) with optional header row.
  static CsvBatchResult parseAndDedupeBankCsv({
    required String rawCsv,
    required String accountId,
    required List<CategoryItem> categories,
    required List<LedgerTransaction> existingTransactions,
    bool hasHeader = true,
    WibClock? clock,
  }) {
    final clk = clock ?? WibClock();
    final nowTs = clk.nowIsoTimestamp();
    final table = parseCsvTable(rawCsv);
    if (table.isEmpty) {
      return const CsvBatchResult(
        toInsert: [],
        skippedDuplicates: 0,
        skippedInvalid: 0,
      );
    }

    var startIndex = 0;
    if (hasHeader && table.isNotEmpty) {
      final first = table.first.join(',').toLowerCase();
      if (first.contains('date') ||
          first.contains('tanggal') ||
          first.contains('merchant') ||
          first.contains('desc') ||
          first.contains('nominal') ||
          first.contains('amount')) {
        startIndex = 1;
      }
    }

    final seenHashes = <String>{
      for (final t in existingTransactions)
        if (t.sourceHash != null && t.sourceHash!.isNotEmpty) t.sourceHash!,
    };
    final seenTwinKeys = <String>{};
    for (final t in existingTransactions) {
      final tk = computeTwinAlertDedupeKey(
        refNo: t.refNo,
        amountIdr: t.amountIdr,
        isoDate: t.txDate,
      );
      if (tk != null) seenTwinKeys.add(tk);
    }

    final toInsert = <LedgerTransaction>[];
    var skippedDup = 0;
    var skippedInvalid = 0;

    for (var i = startIndex; i < table.length; i++) {
      final cols = table[i];
      if (cols.length < 3) {
        skippedInvalid++;
        continue;
      }
      final isoDate = clk.normalizeDateToIso(cols[0]);
      final desc = cols[1].trim();
      final signed = IdrFormatters.parseIndonesianMoney(cols[2]);
      final absAmt = signed.abs();
      final ref = cols.length >= 4 ? cols[3].trim() : '';

      if (desc.isEmpty || absAmt <= 0) {
        skippedInvalid++;
        continue;
      }

      final hash = computeSourceHash(
        isoDate: isoDate,
        amountIdr: absAmt,
        merchant: desc,
        accountId: accountId,
        refNo: ref,
      );
      final twinKey = computeTwinAlertDedupeKey(
        refNo: ref,
        amountIdr: absAmt,
        isoDate: isoDate,
      );

      final exactTupleDup = existingTransactions.any((t) =>
          t.accountId == accountId &&
          t.txDate == isoDate &&
          t.amountIdr == absAmt &&
          normalizeMerchant(t.merchant) == normalizeMerchant(desc));

      if (seenHashes.contains(hash) ||
          (twinKey != null && seenTwinKeys.contains(twinKey)) ||
          exactTupleDup) {
        skippedDup++;
        continue;
      }

      seenHashes.add(hash);
      if (twinKey != null) seenTwinKeys.add(twinKey);

      final txType = signed < 0 ? TxType.expense : TxType.income;
      final catId = autoCategorize(
        merchant: desc,
        txType: txType,
        categories: categories,
      );
      final scope =
          catId == 'family' ? OwnerScope.familySupport : OwnerScope.personal;

      toInsert.add(LedgerTransaction(
        id: UuidV7.generate(),
        txDate: isoDate,
        txType: txType,
        accountId: accountId,
        amountIdr: absAmt,
        categoryId: catId,
        merchant: desc,
        refNo: ref.isEmpty ? null : ref,
        source: TxSource.csv,
        sourceHash: hash,
        ownerScope: scope,
        createdAt: nowTs,
        updatedAt: nowTs,
      ));
    }

    return CsvBatchResult(
      toInsert: toInsert,
      skippedDuplicates: skippedDup,
      skippedInvalid: skippedInvalid,
    );
  }

  /// Parses an Indonesian bank/e-wallet push notification into a candidate `PendingCapture`.
  /// Supports BRImo QRIS + Notification BRI twin alerts, myBCA, Livin', Krom, GoPay, ShopeePay.
  static ParsedNotificationAlert? parseNotificationAlert({
    required String sourcePackage,
    required String rawTitle,
    required String rawBody,
    required List<CategoryItem> categories,
    WibClock? clock,
  }) {
    if (!whitelistedPackages.containsKey(sourcePackage)) return null;
    final clk = clock ?? WibClock();
    final combined = '$rawTitle $rawBody';

    // Extract Rp / IDR amount.
    final amtMatch = RegExp(
      r'(?:Rp\.?|IDR)\s*([0-9.,]+)',
      caseSensitive: false,
    ).firstMatch(combined);
    if (amtMatch == null) return null;
    final amountIdr = IdrFormatters.parseIndonesianMoney(amtMatch.group(0)).abs();
    if (amountIdr <= 0) return null;

    // Extract reference number (e.g. Ref 276578668940, No. Ref: ..., #668940).
    final refMatch = RegExp(
      r'(?:ref(?:\s*no)?\.?|no\.?\s*ref|rrn|trace|#)\s*[:#]?\s*([A-Za-z0-9]{6,24})',
      caseSensitive: false,
    ).firstMatch(combined);
    final extractedRef = refMatch?.group(1);

    // Extract date if present, otherwise live WIB today.
    final dateMatch = RegExp(r'\b(\d{4}-\d{2}-\d{2}|\d{1,2}[/\-]\d{1,2}[/\-]\d{4})\b')
        .firstMatch(combined);
    final isoDate = dateMatch != null
        ? clk.normalizeDateToIso(dateMatch.group(1)!)
        : clk.todayIso();

    // Extract merchant name ("di <Merchant>", "at <Merchant>", "ke <Merchant>").
    final merchMatch = RegExp(
      r'\b(?:di|at|ke|merchant[:\s]+)\s+([A-Za-z0-9][A-Za-z0-9 &.,\-\x27/]{2,45}?)(?=\s+(?:ref|no\.|sebesar|pada|tgl|rp|idr|\d{1,2}[/\-]\d{1,2}[/\-]\d{2,4}|\d{4}-\d{2}-\d{2}|\()|[.,\n]|$)',
      caseSensitive: false,
    ).firstMatch(rawBody);
    var merchant = merchMatch?.group(1)?.trim() ?? '';
    if (merchant.isEmpty) {
      merchant = rawTitle.trim().isNotEmpty ? rawTitle.trim() : 'Bank Alert';
    }

    final isBrimoPrimary = sourcePackage == 'id.co.bri.brimo' &&
        !rawTitle.toLowerCase().contains('notification bri');

    final isBriFamily = sourcePackage.contains('bri') ||
        combined.toLowerCase().contains('kartu kredit bri') ||
        combined.toLowerCase().contains('qris');
    final suggestedAcc = isBriFamily && sourcePackage.contains('bri')
        ? 'cc_bri'
        : whitelistedPackages[sourcePackage]!;

    final catId = autoCategorize(
      merchant: merchant,
      txType: TxType.expense,
      categories: categories,
    );

    final twinKey = computeTwinAlertDedupeKey(
      refNo: extractedRef,
      amountIdr: amountIdr,
      isoDate: isoDate,
    );
    final dedupeKey = twinKey ??
        computeSourceHash(
          isoDate: isoDate,
          amountIdr: amountIdr,
          merchant: merchant,
          accountId: suggestedAcc,
          refNo: extractedRef,
        ).substring(0, 24);

    return ParsedNotificationAlert(
      sourcePackage: sourcePackage,
      rawTitle: rawTitle,
      rawBody: rawBody,
      parsedDate: isoDate,
      parsedAmountIdr: amountIdr,
      parsedMerchant: merchant,
      suggestedAccountId: suggestedAcc,
      suggestedCategoryId: catId,
      extractedRefNo: extractedRef,
      dedupeKey: dedupeKey,
      isBrimoPrimaryTitle: isBrimoPrimary,
    );
  }

  /// Merges a newly parsed alert with an existing pending capture sharing the same `dedupeKey`.
  /// Specifically retains the cleaner BRImo QRIS merchant title and routes to `cc_bri`.
  static PendingCapture mergeTwinPendingCapture({
    required PendingCapture existing,
    required ParsedNotificationAlert incoming,
  }) {
    final keepIncomingMerchant = incoming.isBrimoPrimaryTitle ||
        existing.parsedMerchant.toLowerCase().contains('notification bri') ||
        existing.parsedMerchant.toLowerCase().contains('transaksi kartu kredit');
    final bestMerchant =
        keepIncomingMerchant ? incoming.parsedMerchant : existing.parsedMerchant;
    final bestAccount =
        (existing.suggestedAccountId == 'cc_bri' ||
                incoming.suggestedAccountId == 'cc_bri')
            ? 'cc_bri'
            : (existing.suggestedAccountId ?? incoming.suggestedAccountId);
    final bestRef = (incoming.extractedRefNo != null &&
            incoming.extractedRefNo!.length >
                (existing.extractedRefNo?.length ?? 0))
        ? incoming.extractedRefNo
        : existing.extractedRefNo;

    return existing.copyWith(
      parsedMerchant: bestMerchant,
      suggestedAccountId: bestAccount,
      suggestedCategoryId: keepIncomingMerchant
          ? incoming.suggestedCategoryId
          : existing.suggestedCategoryId,
      extractedRefNo: bestRef,
      rawBody:
          '${existing.rawBody} | Merged twin alert (#${extractLast6Ref(bestRef) ?? 'match'})',
    );
  }

  /// Cross-pool duplicate guard (Trap T2): checks whether an incoming bank CSV or
  /// notification transaction already exists on ANY account in [pooledAccountIds]
  /// (e.g. manually entered on `Main Cash Pool` with `paymentSourceTag = 'BCA'`,
  /// then imported later from a BCA CSV).
  static LedgerTransaction? findPooledDuplicate({
    required String txDate,
    required int amountIdr,
    required String merchant,
    String? refNo,
    String? sourceTag,
    required Iterable<LedgerTransaction> existingTransactions,
    required Set<String> pooledAccountIds,
  }) {
    final normIncomingMerch = normalizeMerchant(merchant);
    final incomingRef6 = extractLast6Ref(refNo);
    final normIncomingTag = normalizeMerchant(sourceTag ?? '');

    for (final existing in existingTransactions) {
      if (existing.isDeleted) continue;
      if (!pooledAccountIds.contains(existing.accountId)) continue;
      if (existing.txDate != txDate || existing.amountIdr != amountIdr) {
        continue;
      }

      final existingRef6 = extractLast6Ref(existing.refNo);
      if (incomingRef6 != null &&
          existingRef6 != null &&
          incomingRef6 == existingRef6) {
        return existing;
      }

      final normExistingMerch = normalizeMerchant(existing.merchant);
      final merchMatches = normIncomingMerch.isNotEmpty &&
          normExistingMerch.isNotEmpty &&
          (normExistingMerch == normIncomingMerch ||
              normExistingMerch.contains(normIncomingMerch) ||
              normIncomingMerch.contains(normExistingMerch));
      if (merchMatches) return existing;

      final normExistingTag = normalizeMerchant(existing.paymentSourceTag ?? '');
      if (normIncomingTag.isNotEmpty &&
          normExistingTag.isNotEmpty &&
          normIncomingTag == normExistingTag) {
        return existing;
      }
    }
    return null;
  }
}
