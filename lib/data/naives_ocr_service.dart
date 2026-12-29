import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/csv_dedupe_engine.dart';
import '../domain/idr_formatters.dart';
import '../domain/models.dart';
import '../domain/wib_clock.dart';

class NaivesReceiptSplitItem {
  const NaivesReceiptSplitItem({
    required this.categoryId,
    required this.amountIdr,
    required this.label,
  });

  final String categoryId;
  final int amountIdr;
  final String label;
}

class NaivesParsedReceipt {
  const NaivesParsedReceipt({
    required this.merchant,
    required this.amountIdr,
    required this.txDateIso,
    required this.categoryId,
    required this.summary,
    this.suggestedSplits = const [],
  });

  final String merchant;
  final int amountIdr;
  final String txDateIso;
  final String categoryId;
  final String summary;
  final List<NaivesReceiptSplitItem> suggestedSplits;
}

/// BYOK Gemini Vision (`gemini-2.5-flash` default) / OpenAI-compatible Receipt OCR service.
/// API keys are stored strictly in OS Keystore/Keychain (`flutter_secure_storage`).
class NaivesOcrService {
  NaivesOcrService({http.Client? client, WibClock? clock})
      : _client = client ?? http.Client(),
        _clock = clock ?? WibClock();

  final http.Client _client;
  final WibClock _clock;

  static const String defaultModel = 'gemini-2.5-flash';
  static const String fastModel = 'gemini-2.5-flash-lite';

  static const String _prompt = '''
Extract the Indonesian receipt total as strict JSON with NO markdown fences and these keys only:
{
  "merchant": "store or restaurant name",
  "date_iso": "YYYY-MM-DD",
  "total_amount": 125000,
  "summary": "short 1-line item summary",
  "splits": [
    {"category": "Groceries", "amount": 75000, "label": "food items"},
    {"category": "Household", "amount": 50000, "label": "soap & tissue"}
  ]
}
Include "splits" ONLY when receipt line items span 2 or more distinct spending categories whose integer amounts sum exactly to total_amount; otherwise omit "splits".
Output exact integer Indonesian Rupiah (no decimals or thousand separators).
''';

  Future<NaivesParsedReceipt> scanReceipt({
    required List<int> imageBytes,
    required String mimeType,
    required NaivesSettings settings,
    required String apiKey,
    required List<CategoryItem> categories,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw StateError('No BYOK OCR API key saved in Vault Keystore.');
    }
    final b64 = base64Encode(imageBytes);
    final model = settings.ocrModel.trim().isEmpty
        ? defaultModel
        : settings.ocrModel.trim();

    final rawText = settings.ocrProvider == 'gemini'
        ? await _callGemini(
            b64: b64,
            mimeType: mimeType,
            baseUrl: settings.ocrBaseUrl,
            model: model,
            apiKey: apiKey.trim(),
          )
        : await _callOpenAiCompatible(
            b64: b64,
            mimeType: mimeType,
            baseUrl: settings.ocrBaseUrl,
            model: model,
            apiKey: apiKey.trim(),
          );

    return parseModelJson(
      rawText,
      categories: categories,
      clock: _clock,
    );
  }

  Future<String> _callGemini({
    required String b64,
    required String mimeType,
    required String baseUrl,
    required String model,
    required String apiKey,
  }) async {
    final base = baseUrl.replaceAll(RegExp(r'/$'), '');
    final uri = Uri.parse('$base/models/$model:generateContent?key=$apiKey');
    final resp = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': _prompt},
                  {
                    'inline_data': {'mime_type': mimeType, 'data': b64},
                  },
                ],
              },
            ],
            'generationConfig': {'responseMimeType': 'application/json'},
          }),
        )
        .timeout(const Duration(seconds: 25));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Gemini Vision OCR failed (HTTP ${resp.statusCode})');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final candidates = data['candidates'] as List<dynamic>? ?? const [];
    if (candidates.isEmpty) throw Exception('Empty OCR response from Gemini');
    final parts = ((candidates.first as Map<String, dynamic>)['content']
            as Map<String, dynamic>)['parts'] as List<dynamic>;
    return (parts.first as Map<String, dynamic>)['text'] as String;
  }

  Future<String> _callOpenAiCompatible({
    required String b64,
    required String mimeType,
    required String baseUrl,
    required String model,
    required String apiKey,
  }) async {
    final base = baseUrl.replaceAll(RegExp(r'/$'), '');
    final uri = Uri.parse('$base/chat/completions');
    final resp = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $apiKey',
          },
          body: jsonEncode({
            'model': model,
            'messages': [
              {
                'role': 'user',
                'content': [
                  {'type': 'text', 'text': _prompt},
                  {
                    'type': 'image_url',
                    'image_url': {'url': 'data:$mimeType;base64,$b64'},
                  },
                ],
              },
            ],
          }),
        )
        .timeout(const Duration(seconds: 25));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Vision OCR failed (HTTP ${resp.statusCode})');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final choices = data['choices'] as List<dynamic>? ?? const [];
    if (choices.isEmpty) throw Exception('Empty OCR response');
    return ((choices.first as Map<String, dynamic>)['message']
        as Map<String, dynamic>)['content'] as String;
  }

  static NaivesParsedReceipt parseModelJson(
    String rawText, {
    required List<CategoryItem> categories,
    WibClock? clock,
  }) {
    final clk = clock ?? WibClock();
    var cleaned = rawText.trim();
    cleaned = cleaned
        .replaceFirst(RegExp(r'^```json\s*', caseSensitive: false), '')
        .replaceFirst(RegExp(r'^```\s*'), '')
        .replaceFirst(RegExp(r'\s*```$'), '')
        .trim();

    final map = jsonDecode(cleaned) as Map<String, dynamic>;
    final rawTotal = map['total_amount'];
    final int amountIdr;
    if (rawTotal is num) {
      amountIdr = rawTotal.round().abs();
    } else {
      amountIdr =
          IdrFormatters.parseIndonesianMoney(rawTotal?.toString() ?? '0').abs();
    }

    final merchant = (map['merchant'] as String? ?? 'Receipt').trim();
    final txDateIso = clk.normalizeDateToIso(
      map['date_iso'] as String? ?? '',
    );
    final categoryId = CsvDedupeEngine.autoCategorize(
      merchant: merchant,
      txType: TxType.expense,
      categories: categories,
    );

    final suggestedSplits = <NaivesReceiptSplitItem>[];
    final rawSplits = map['splits'];
    if (rawSplits is List && amountIdr > 0) {
      final expenseCats = categories
          .where((c) => !c.isArchived && c.categoryGroup == CategoryGroup.expense)
          .toList();
      final parsedItems = <NaivesReceiptSplitItem>[];
      var valid = true;
      var sum = 0;
      for (final raw in rawSplits) {
        if (raw is! Map) {
          valid = false;
          break;
        }
        final rawAmt = raw['amount'];
        final amt = rawAmt is num
            ? rawAmt.round().abs()
            : IdrFormatters.parseIndonesianMoney(rawAmt?.toString() ?? '0')
                .abs();
        if (amt <= 0) {
          valid = false;
          break;
        }
        final rawCat = (raw['category'] as String? ?? '').trim();
        final label = (raw['label'] as String? ?? rawCat).trim();
        final catNorm = rawCat.toLowerCase();
        String? resolvedCatId;
        if (catNorm.isNotEmpty) {
          for (final c in expenseCats) {
            if (c.name.toLowerCase() == catNorm ||
                c.id.toLowerCase() == catNorm) {
              resolvedCatId = c.id;
              break;
            }
          }
          if (resolvedCatId == null) {
            for (final c in expenseCats) {
              final n = c.name.toLowerCase();
              if (n.contains(catNorm) || catNorm.contains(n)) {
                resolvedCatId = c.id;
                break;
              }
            }
          }
        }
        resolvedCatId ??= CsvDedupeEngine.autoCategorize(
          merchant: '$rawCat $label $merchant',
          txType: TxType.expense,
          categories: categories,
        );
        sum += amt;
        parsedItems.add(
          NaivesReceiptSplitItem(
            categoryId: resolvedCatId,
            amountIdr: amt,
            label: label,
          ),
        );
      }
      final distinctCats = parsedItems.map((e) => e.categoryId).toSet();
      if (valid &&
          parsedItems.length >= 2 &&
          sum == amountIdr &&
          distinctCats.length >= 2) {
        suggestedSplits.addAll(parsedItems);
      }
    }

    return NaivesParsedReceipt(
      merchant: merchant.isEmpty ? 'Receipt' : merchant,
      amountIdr: amountIdr,
      txDateIso: txDateIso,
      categoryId: categoryId,
      summary: (map['summary'] as String? ?? '').trim(),
      suggestedSplits: suggestedSplits,
    );
  }
}
