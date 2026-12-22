import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/finance_models.dart';
import '../money/money_math.dart';

class ParsedReceipt {
  const ParsedReceipt({
    required this.merchant,
    required this.amountMinor,
    required this.currency,
    required this.date,
    required this.category,
    required this.summary,
  });

  final String merchant;
  final int amountMinor;
  final CurrencyCode currency;
  final DateTime date;
  final String category;
  final String summary;
}

/// BYOK AI Receipt OCR service.
/// Calls user-configured Gemini or OpenRouter/OpenAI-compatible vision endpoints
/// directly from the device using the user's Keystore/Keychain API key.
class ReceiptOcrService {
  ReceiptOcrService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const String _prompt = '''
Extract the receipt total as strict JSON with NO markdown fences and these keys only:
{
  "merchant": "store or restaurant name",
  "date_iso": "YYYY-MM-DD",
  "total_amount": 125000,
  "currency": "IDR",
  "category": "Food & Dining|Transport|Bills & Utilities|Shopping|Health|General",
  "summary": "short 1-line item summary"
}
If currency is Indonesian Rupiah (Rp/IDR), output integer Rupiah with no separators.
''';

  Future<ParsedReceipt> parseReceiptImage({
    required List<int> imageBytes,
    required String mimeType,
    required AppConfig config,
    required String apiKey,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw StateError('No OCR API key configured in Security Settings.');
    }
    final b64 = base64Encode(imageBytes);
    final rawText = config.ocrProvider == 'gemini'
        ? await _callGemini(
            b64: b64,
            mimeType: mimeType,
            config: config,
            apiKey: apiKey.trim(),
          )
        : await _callOpenAiCompatible(
            b64: b64,
            mimeType: mimeType,
            config: config,
            apiKey: apiKey.trim(),
          );

    return parseModelJson(rawText);
  }

  Future<String> _callGemini({
    required String b64,
    required String mimeType,
    required AppConfig config,
    required String apiKey,
  }) async {
    final base = config.ocrBaseUrl.replaceAll(RegExp(r'/$'), '');
    final uri = Uri.parse(
      '$base/models/${config.ocrModel}:generateContent?key=$apiKey',
    );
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
      throw Exception('Gemini OCR failed (HTTP ${resp.statusCode})');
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
    required AppConfig config,
    required String apiKey,
  }) async {
    final base = config.ocrBaseUrl.replaceAll(RegExp(r'/$'), '');
    final uri = Uri.parse('$base/chat/completions');
    final resp = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $apiKey',
          },
          body: jsonEncode({
            'model': config.ocrModel,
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

  static ParsedReceipt parseModelJson(String rawText) {
    var cleaned = rawText.trim();
    cleaned = cleaned
        .replaceFirst(RegExp(r'^```json\s*', caseSensitive: false), '')
        .replaceFirst(RegExp(r'^```\s*'), '')
        .replaceFirst(RegExp(r'\s*```$'), '')
        .trim();

    final map = jsonDecode(cleaned) as Map<String, dynamic>;
    final curStr = (map['currency'] as String? ?? 'IDR').toUpperCase();
    final currency =
        curStr == 'USD' ? CurrencyCode.usd : CurrencyCode.idr;

    final rawTotal = map['total_amount'];
    int amountMinor;
    if (rawTotal is num) {
      amountMinor = currency == CurrencyCode.idr
          ? rawTotal.round()
          : (rawTotal * 100).round();
    } else {
      amountMinor =
          MoneyMath.parseToMinor(rawTotal?.toString() ?? '0', currency)?.abs() ??
              0;
    }

    final date = MoneyMath.parseIndonesianDate(
          map['date_iso'] as String? ?? '',
        ) ??
        DateTime.now();

    return ParsedReceipt(
      merchant: (map['merchant'] as String? ?? 'Receipt').trim(),
      amountMinor: amountMinor,
      currency: currency,
      date: date,
      category: (map['category'] as String? ?? 'General').trim(),
      summary: (map['summary'] as String? ?? '').trim(),
    );
  }
}
