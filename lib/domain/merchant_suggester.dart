// Pure Dart merchant auto-recommendation & smart auto-fill index.
// ZERO Flutter UI imports.

import 'csv_dedupe_engine.dart';
import 'models.dart';

class MerchantSuggestion {
  const MerchantSuggestion({
    required this.canonicalName,
    required this.normalizedKey,
    required this.usageCount,
    required this.lastUsedDate,
    this.preferredCategoryId,
    this.preferredSourceTag,
    required this.preferredScope,
    required this.lastAmountIdr,
    required this.ownUsageCount,
  });

  final String canonicalName;
  final String normalizedKey;
  final int usageCount;
  final String lastUsedDate;
  final String? preferredCategoryId;
  final String? preferredSourceTag;
  final OwnerScope preferredScope;
  final int lastAmountIdr;
  final int ownUsageCount;
}

class _PreferenceStat {
  _PreferenceStat(this.count, this.lastDate);
  int count;
  String lastDate;
}

class _MerchantAccumulator {
  _MerchantAccumulator(this.normalizedKey);

  final String normalizedKey;
  int usageCount = 0;
  int ownUsageCount = 0;
  String lastUsedDate = '';
  int lastAmountIdr = 0;
  bool lastAmountFromTx = false;

  final Map<String, _PreferenceStat> variants = {};
  final Map<String, _PreferenceStat> categories = {};
  final Map<String, _PreferenceStat> sourceTags = {};
  final Map<OwnerScope, _PreferenceStat> scopes = {};

  void record({
    required String display,
    required String isoDate,
    required int amountIdr,
    required String categoryId,
    required String? sourceTag,
    required OwnerScope scope,
    required bool isOwn,
    required bool isTransaction,
  }) {
    usageCount++;
    if (isOwn) ownUsageCount++;

    final existingVar = variants[display];
    if (existingVar == null) {
      variants[display] = _PreferenceStat(1, isoDate);
    } else {
      existingVar.count++;
      if (isoDate.compareTo(existingVar.lastDate) > 0) {
        existingVar.lastDate = isoDate;
      }
    }

    if (categoryId.isNotEmpty) {
      final existingCat = categories[categoryId];
      if (existingCat == null) {
        categories[categoryId] = _PreferenceStat(1, isoDate);
      } else {
        existingCat.count++;
        if (isoDate.compareTo(existingCat.lastDate) > 0) {
          existingCat.lastDate = isoDate;
        }
      }
    }

    final cleanTag = sourceTag?.trim() ?? '';
    if (cleanTag.isNotEmpty) {
      final existingTag = sourceTags[cleanTag];
      if (existingTag == null) {
        sourceTags[cleanTag] = _PreferenceStat(1, isoDate);
      } else {
        existingTag.count++;
        if (isoDate.compareTo(existingTag.lastDate) > 0) {
          existingTag.lastDate = isoDate;
        }
      }
    }

    final existingScope = scopes[scope];
    if (existingScope == null) {
      scopes[scope] = _PreferenceStat(1, isoDate);
    } else {
      existingScope.count++;
      if (isoDate.compareTo(existingScope.lastDate) > 0) {
        existingScope.lastDate = isoDate;
      }
    }

    final isNewerDate = isoDate.compareTo(lastUsedDate) > 0;
    final sameDateUpgradeFromRecurring =
        isoDate == lastUsedDate && isTransaction && !lastAmountFromTx;
    if (isNewerDate ||
        sameDateUpgradeFromRecurring ||
        (isoDate == lastUsedDate && isTransaction == lastAmountFromTx)) {
      if (isoDate.compareTo(lastUsedDate) >= 0) {
        lastUsedDate = isoDate;
      }
      if (amountIdr > 0) {
        lastAmountIdr = amountIdr;
        lastAmountFromTx = isTransaction;
      }
    } else if (lastAmountIdr == 0 && amountIdr > 0) {
      lastAmountIdr = amountIdr;
      lastAmountFromTx = isTransaction;
    }
  }

  MerchantSuggestion build({Set<String>? validCategoryIds}) {
    final sortedVariants = variants.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.count.compareTo(a.value.count);
        if (byCount != 0) return byCount;
        final aMixed = MerchantSuggester._isMixedCase(a.key) ? 0 : 1;
        final bMixed = MerchantSuggester._isMixedCase(b.key) ? 0 : 1;
        final byCase = aMixed.compareTo(bMixed);
        if (byCase != 0) return byCase;
        final byDate = b.value.lastDate.compareTo(a.value.lastDate);
        if (byDate != 0) return byDate;
        return a.key.compareTo(b.key);
      });

    String? bestCategoryId;
    final candidateCats = categories.entries.where((e) =>
        validCategoryIds == null || validCategoryIds.contains(e.key)).toList()
      ..sort((a, b) {
        final byCount = b.value.count.compareTo(a.value.count);
        if (byCount != 0) return byCount;
        final byDate = b.value.lastDate.compareTo(a.value.lastDate);
        if (byDate != 0) return byDate;
        return a.key.compareTo(b.key);
      });
    if (candidateCats.isNotEmpty) {
      bestCategoryId = candidateCats.first.key;
    }

    String? bestSourceTag;
    if (sourceTags.isNotEmpty) {
      final sortedTags = sourceTags.entries.toList()
        ..sort((a, b) {
          final byCount = b.value.count.compareTo(a.value.count);
          if (byCount != 0) return byCount;
          final byDate = b.value.lastDate.compareTo(a.value.lastDate);
          if (byDate != 0) return byDate;
          return a.key.compareTo(b.key);
        });
      bestSourceTag = sortedTags.first.key;
    }

    var bestScope = OwnerScope.personal;
    if (scopes.isNotEmpty) {
      final sortedScopes = scopes.entries.toList()
        ..sort((a, b) {
          final byCount = b.value.count.compareTo(a.value.count);
          if (byCount != 0) return byCount;
          final byDate = b.value.lastDate.compareTo(a.value.lastDate);
          if (byDate != 0) return byDate;
          return a.key.index.compareTo(b.key.index);
        });
      bestScope = sortedScopes.first.key;
    }

    return MerchantSuggestion(
      canonicalName: sortedVariants.first.key,
      normalizedKey: normalizedKey,
      usageCount: usageCount,
      lastUsedDate: lastUsedDate,
      preferredCategoryId: bestCategoryId,
      preferredSourceTag: bestSourceTag,
      preferredScope: bestScope,
      lastAmountIdr: lastAmountIdr,
      ownUsageCount: ownUsageCount,
    );
  }
}

class _RankedSuggestion {
  const _RankedSuggestion(this.tier, this.suggestion);
  final int tier;
  final MerchantSuggestion suggestion;
}

/// Builds a privacy-safe, deduplicated merchant suggestion index from historical
/// transactions and active recurring rules so Quick Record stays uniform without dropdowns.
class MerchantSuggester {
  const MerchantSuggester._();

  static String _modeBucket(TxType txType) {
    if (txType == TxType.expense || txType == TxType.installmentBill) {
      return 'expense';
    }
    if (txType == TxType.income ||
        txType == TxType.dividend ||
        txType == TxType.p2pYield) {
      return 'inflow';
    }
    return 'other';
  }

  static bool _isMixedCase(String text) {
    var hasUpper = false;
    var hasLower = false;
    for (var i = 0; i < text.length; i++) {
      final code = text.codeUnitAt(i);
      if (code >= 65 && code <= 90) hasUpper = true;
      if (code >= 97 && code <= 122) hasLower = true;
      if (hasUpper && hasLower) return true;
    }
    return false;
  }

  static String _cleanDisplay(String raw) =>
      raw.trim().replaceAll(RegExp(r'\s+'), ' ');

  static bool _isPrivateToOther({
    required RecordVisibility visibility,
    required String? ownerUserId,
    required String? currentUserId,
  }) {
    if (visibility != RecordVisibility.private) return false;
    if (currentUserId == null || currentUserId.isEmpty) return false;
    if (ownerUserId == null || ownerUserId.isEmpty) return false;
    return ownerUserId != currentUserId;
  }

  static List<MerchantSuggestion> buildIndex({
    required Iterable<LedgerTransaction> transactions,
    Iterable<RecurringRule> recurringRules = const [],
    TxType? txType,
    String? currentUserId,
    Set<String>? validCategoryIds,
  }) {
    final targetBucket = txType == null ? null : _modeBucket(txType);
    final accs = <String, _MerchantAccumulator>{};

    for (final tx in transactions) {
      if (tx.isDeleted ||
          tx.isUntraced ||
          tx.txType == TxType.reconciliationAdj) {
        continue;
      }
      if (_isPrivateToOther(
        visibility: tx.visibility,
        ownerUserId: tx.ownerUserId,
        currentUserId: currentUserId,
      )) {
        continue;
      }
      if (targetBucket != null && _modeBucket(tx.txType) != targetBucket) {
        continue;
      }
      final display = _cleanDisplay(tx.merchant);
      if (display.isEmpty) continue;
      final norm = CsvDedupeEngine.normalizeMerchant(display);
      if (norm.isEmpty) continue;

      final isOwn = currentUserId != null &&
          currentUserId.isNotEmpty &&
          tx.ownerUserId == currentUserId;
      accs.putIfAbsent(norm, () => _MerchantAccumulator(norm)).record(
            display: display,
            isoDate: tx.txDate,
            amountIdr: tx.amountIdr,
            categoryId: tx.categoryId,
            sourceTag: tx.paymentSourceTag,
            scope: tx.ownerScope,
            isOwn: isOwn,
            isTransaction: true,
          );
    }

    for (final rule in recurringRules) {
      if (rule.isDeleted || !rule.isActive) continue;
      if (_isPrivateToOther(
        visibility: rule.visibility,
        ownerUserId: rule.ownerUserId,
        currentUserId: currentUserId,
      )) {
        continue;
      }
      if (targetBucket != null && _modeBucket(rule.txType) != targetBucket) {
        continue;
      }
      final display = _cleanDisplay(rule.title);
      if (display.isEmpty) continue;
      final norm = CsvDedupeEngine.normalizeMerchant(display);
      if (norm.isEmpty) continue;

      final isOwn = currentUserId != null &&
          currentUserId.isNotEmpty &&
          rule.ownerUserId == currentUserId;
      final fallbackDate = (rule.lastPostedYm != null && rule.lastPostedYm!.isNotEmpty)
          ? '${rule.lastPostedYm}-${rule.dayOfMonth.clamp(1, 28).toString().padLeft(2, '0')}'
          : '';
      accs.putIfAbsent(norm, () => _MerchantAccumulator(norm)).record(
            display: display,
            isoDate: fallbackDate,
            amountIdr: rule.amountIdr,
            categoryId: rule.categoryId,
            sourceTag: null,
            scope: rule.ownerScope,
            isOwn: isOwn,
            isTransaction: false,
          );
    }

    final out = accs.values
        .map((a) => a.build(validCategoryIds: validCategoryIds))
        .toList()
      ..sort((a, b) {
        final byOwn = (a.ownUsageCount > 0 ? 0 : 1)
            .compareTo(b.ownUsageCount > 0 ? 0 : 1);
        if (byOwn != 0) return byOwn;
        final byCount = b.usageCount.compareTo(a.usageCount);
        if (byCount != 0) return byCount;
        final byDate = b.lastUsedDate.compareTo(a.lastUsedDate);
        if (byDate != 0) return byDate;
        return a.canonicalName.compareTo(b.canonicalName);
      });
    return out;
  }

  static List<MerchantSuggestion> suggest({
    required String query,
    required List<MerchantSuggestion> index,
    int limit = 4,
  }) {
    final trimmedQ = _cleanDisplay(query);
    if (trimmedQ.isEmpty || limit <= 0) return const [];
    final normQ = CsvDedupeEngine.normalizeMerchant(trimmedQ);
    if (normQ.isEmpty) return const [];
    final tokens = normQ.split(' ').where((t) => t.isNotEmpty).toList();

    final ranked = <_RankedSuggestion>[];
    for (final s in index) {
      if (s.canonicalName == trimmedQ) continue;
      final key = s.normalizedKey;
      final words = key.split(RegExp(r'[\s\-_/.,()]+')).where((w) => w.isNotEmpty);

      int? tier;
      if (key == normQ) {
        tier = 0;
      } else if (key.startsWith(normQ)) {
        tier = 1;
      } else if (words.any((w) => w.startsWith(normQ))) {
        tier = 2;
      } else if (key.contains(normQ)) {
        tier = 3;
      } else if (tokens.length >= 2 && tokens.every(key.contains)) {
        tier = 4;
      }

      if (tier != null) {
        ranked.add(_RankedSuggestion(tier, s));
      }
    }

    ranked.sort((a, b) {
      final byTier = a.tier.compareTo(b.tier);
      if (byTier != 0) return byTier;
      final byOwn = (a.suggestion.ownUsageCount > 0 ? 0 : 1)
          .compareTo(b.suggestion.ownUsageCount > 0 ? 0 : 1);
      if (byOwn != 0) return byOwn;
      final byCount = b.suggestion.usageCount.compareTo(a.suggestion.usageCount);
      if (byCount != 0) return byCount;
      final byDate =
          b.suggestion.lastUsedDate.compareTo(a.suggestion.lastUsedDate);
      if (byDate != 0) return byDate;
      return a.suggestion.canonicalName.compareTo(b.suggestion.canonicalName);
    });

    if (ranked.length <= limit) {
      return ranked.map((r) => r.suggestion).toList();
    }
    return ranked.take(limit).map((r) => r.suggestion).toList();
  }

  static MerchantSuggestion? findExactNormalizedMatch({
    required String query,
    required List<MerchantSuggestion> index,
  }) {
    final normQ = CsvDedupeEngine.normalizeMerchant(query);
    if (normQ.isEmpty) return null;
    for (final s in index) {
      if (s.normalizedKey == normQ) return s;
    }
    return null;
  }

  /// Returns top [limit] frequent/recent merchants from a pre-sorted [index]
  /// for zero-keystroke routine chips when the Merchant field is empty.
  static List<MerchantSuggestion> topRoutines(
    List<MerchantSuggestion> index, {
    int limit = 3,
  }) {
    if (index.isEmpty || limit <= 0) return const [];
    if (index.length <= limit) return List<MerchantSuggestion>.of(index);
    return index.take(limit).toList(growable: false);
  }
}
