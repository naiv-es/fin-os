import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/finance_models.dart';
import '../money/money_math.dart';

class PriceRefreshReport {
  const PriceRefreshReport({
    required this.updatedAssets,
    required this.usdIdrUpdated,
    this.newUsdIdrRate,
    required this.errors,
  });

  final int updatedAssets;
  final bool usdIdrUpdated;
  final int? newUsdIdrRate;
  final List<String> errors;
}

/// Optional 1-tap online price & FX refresh service with graceful offline fallback.
class MarketPriceService {
  MarketPriceService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  static const Map<String, String> _coinGeckoIds = {
    'BTC': 'bitcoin',
    'ETH': 'ethereum',
    'SOL': 'solana',
    'USDT': 'tether',
    'USDC': 'usd-coin',
    'BNB': 'binancecoin',
  };

  Future<int?> fetchUsdIdrRate() async {
    try {
      final resp = await _client
          .get(Uri.parse('https://open.er-api.com/v6/latest/USD'))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      final map = jsonDecode(resp.body) as Map<String, dynamic>;
      final rates = map['rates'] as Map<String, dynamic>?;
      final idr = (rates?['IDR'] as num?)?.toDouble();
      return idr != null && idr > 1000 ? idr.round() : null;
    } catch (_) {
      return null;
    }
  }

  Future<int?> fetchCryptoPriceMinor(
    String symbol,
    CurrencyCode currency,
  ) async {
    final cgId = _coinGeckoIds[symbol.toUpperCase()];
    if (cgId == null) return null;
    final vs = currency == CurrencyCode.usd ? 'usd' : 'idr';
    try {
      final uri = Uri.parse(
        'https://api.coingecko.com/api/v3/simple/price?ids=$cgId&vs_currencies=$vs',
      );
      final resp = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final entry = data[cgId] as Map<String, dynamic>?;
      final price = (entry?[vs] as num?)?.toDouble();
      if (price == null || price <= 0) return null;
      return currency == CurrencyCode.idr
          ? price.round()
          : (price * 100).round();
    } catch (_) {
      return null;
    }
  }

  Future<int?> fetchYahooQuoteMinor(
    String symbol,
    CurrencyCode currency,
  ) async {
    try {
      final uri = Uri.parse(
        'https://query1.finance.yahoo.com/v8/finance/chart/${Uri.encodeComponent(symbol)}?interval=1d&range=1d',
      );
      final resp = await _client
          .get(uri, headers: {'User-Agent': 'FinOS/1.0'})
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final chart = data['chart'] as Map<String, dynamic>?;
      final results = chart?['result'] as List<dynamic>?;
      if (results == null || results.isEmpty) return null;
      final meta = (results.first as Map<String, dynamic>)['meta']
          as Map<String, dynamic>?;
      final price = (meta?['regularMarketPrice'] as num?)?.toDouble();
      if (price == null || price <= 0) return null;
      return currency == CurrencyCode.idr
          ? price.round()
          : (price * 100).round();
    } catch (_) {
      return null;
    }
  }

  Future<(Map<String, int>, PriceRefreshReport)> refreshAll(
    List<InvestmentAsset> assets,
  ) async {
    final errors = <String>[];
    final updates = <String, int>{};

    final fx = await fetchUsdIdrRate();
    if (fx == null) {
      errors.add('USD/IDR rate unreachable (kept cached rate)');
    }

    for (final a in assets) {
      int? latest;
      if (a.assetClass == AssetClass.crypto) {
        latest = await fetchCryptoPriceMinor(a.symbol, a.currency);
      } else if (a.assetClass == AssetClass.idxStock ||
          a.assetClass == AssetClass.usEquity) {
        latest = await fetchYahooQuoteMinor(a.symbol, a.currency);
      } else {
        continue; // Illiquid/manual assets (Reksadana, Gold, Property)
      }

      if (latest != null && latest > 0) {
        updates[a.id] = latest;
      } else {
        errors.add('${a.symbol}: offline or unsupported symbol');
      }
    }

    return (
      updates,
      PriceRefreshReport(
        updatedAssets: updates.length,
        usdIdrUpdated: fx != null,
        newUsdIdrRate: fx,
        errors: errors,
      ),
    );
  }
}
