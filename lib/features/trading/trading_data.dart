import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:swm_chart/swm_chart.dart';

class Asset {
  final String symbol;
  final String displayName;
  final String shortName;
  final String imageUrl;
  final String? quoteImageUrl;
  final IconData icon;
  final Color color;

  const Asset({
    required this.symbol,
    required this.displayName,
    required this.shortName,
    required this.imageUrl,
    this.quoteImageUrl,
    required this.icon,
    required this.color,
  });
}

const List<Asset> kAssets = [
  Asset(
    symbol: 'XAUUSD',
    displayName: 'Gold',
    shortName: 'XAU',
    imageUrl: 'https://file.trendofx.com/broker/img/xauusd12.png',
    icon: Icons.monetization_on,
    color: Color(0xFFFFC107),
  ),
  Asset(
    symbol: 'XAGUSD',
    displayName: 'Silver',
    shortName: 'XAG',
    imageUrl: 'https://file.trendofx.com/broker/img/xagusd3.png',
    icon: Icons.circle,
    color: Color(0xFFB0BEC5),
  ),
  Asset(
    symbol: 'US30',
    displayName: 'Dow Jones',
    shortName: 'US30',
    imageUrl: 'https://file.trendofx.com/broker/img/us30.png',
    icon: Icons.trending_up,
    color: Color(0xFF1565C0),
  ),
  Asset(
    symbol: 'BTCUSD',
    displayName: 'Bitcoin',
    shortName: 'BTC',
    imageUrl:
        'https://fa.trendo.com/wp-content/webp-express/webp-images/uploads/2026/06/bitcoin3-1.png.webp',
    icon: Icons.currency_bitcoin,
    color: Color(0xFFF7931A),
  ),
  Asset(
    symbol: 'UKOIL',
    displayName: 'Brent Crude',
    shortName: 'BRENT',
    imageUrl: 'https://file.trendofx.com/broker/img/ukousd.png',
    icon: Icons.local_gas_station,
    color: Color(0xFF2E7D32),
  ),
  Asset(
    symbol: 'USOIL',
    displayName: 'WTI Crude',
    shortName: 'WTI',
    imageUrl: 'https://file.trendofx.com/broker/img/usousd.png',
    icon: Icons.local_gas_station,
    color: Color(0xFF1B5E20),
  ),

  Asset(
    symbol: 'ETHUSD',
    displayName: 'Ethereum',
    shortName: 'ETH',
    imageUrl: 'https://file.trendofx.com/broker/img/ethusd.png',
    icon: Icons.circle,
    color: Color(0xFF627EEA),
  ),
];

class AssetSelection extends ChangeNotifier {
  Asset _asset = kAssets.first;
  Asset get asset => _asset;
  void select(Asset asset) {
    if (asset.symbol == _asset.symbol) return;
    _asset = asset;
    notifyListeners();
  }
}

final AssetSelection selection = AssetSelection();

int pricePrecision(String symbol) => switch (symbol) {
  'EURUSD' || 'GBPUSD' => 5,
  'UKOIL' || 'USOIL' => 3,
  'US30' => 2,
  _ => 2,
};

// مشخصات نمادها (InstrumentSpec، kInstrumentSpecs، instrumentSpecFor،
// decimalsForStep، commissionEstimate و کمک‌کننده‌های حجم) در ماژول مستقل
// lib/instrument_utils.dart قرار دارند تا بدون نیاز به راه‌اندازی Supabase
// قابل تست واحد باشند.

// رنگ‌های تم تیره Trendo — هماهنگ با صفحه پوزیشن

// لوریج ثابت سیستم — همه سفارش‌ها با این لوریج ثبت می‌شوند
const int kDefaultLeverage = 300;

PriceFormat priceFormatFor(String symbol) {
  final p = pricePrecision(symbol);
  return PriceFormat.price(precision: p, minMove: 1 / math.pow(10, p));
}

// ============================================================
// ۴. سرویس Biquote
// ============================================================
class MarketData {
  const MarketData(this.bars, this.volumes);
  final List<CandlestickData> bars;
  final List<double> volumes;
  bool get hasVolume => volumes.any((v) => v > 0);
  static const empty = MarketData([], []);
}

class BiquoteService {
  static const String _baseUrl = 'https://biquote.io/api';

  static Future<MarketData> fetchCandles({
    required String symbol,
    required String interval,
    int limit = 500,
  }) async {
    final url = '$_baseUrl/$symbol/ohlc?interval=$interval&limit=$limit';
    try {
      final res = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return MarketData.empty;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final bars = data['bars'] as List<dynamic>? ?? [];
      final byTime = <int, (CandlestickData, double)>{};
      for (final bar in bars) {
        final b = bar as Map<String, dynamic>;
        final t =
            DateTime.parse(b['openTime'] as String).millisecondsSinceEpoch ~/
            1000;
        final v = b['volume'] ?? b['tickVolume'] ?? b['vol'] ?? b['v'];
        byTime[t] = (
          CandlestickData(
            time: t,
            open: (b['open'] as num).toDouble(),
            high: (b['high'] as num).toDouble(),
            low: (b['low'] as num).toDouble(),
            close: (b['close'] as num).toDouble(),
          ),
          v is num ? v.toDouble() : 0.0,
        );
      }
      final times = byTime.keys.toList()..sort();
      return MarketData(
        [for (final t in times) byTime[t]!.$1],
        [for (final t in times) byTime[t]!.$2],
      );
    } catch (e) {
      return MarketData.empty;
    }
  }

  static Future<double?> fetchLatestPrice(String symbol) async {
    try {
      final res = await http
          .get(Uri.parse('$_baseUrl/$symbol'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      return (data['mid'] as num?)?.toDouble() ??
          (data['last'] as num?)?.toDouble() ??
          (data['price'] as num?)?.toDouble();
    } catch (e) {
      return null;
    }
  }
}

const List<String> kChartIntervals = [
  '1m',
  '3m',
  '5m',
  '15m',
  '30m',
  '1h',
  '2h',
  '4h',
  '6h',
  '8h',
  '12h',
  '1D',
];

// interval -> seconds lookup (full set)
const Map<String, int> kIntervalSeconds = {
  '1m': 60,
  '3m': 180,
  '5m': 300,
  '15m': 900,
  '30m': 1800,
  '1h': 3600,
  '2h': 7200,
  '4h': 14400,
  '6h': 21600,
  '8h': 28800,
  '12h': 43200,
  '1D': 86400,
};

CandlestickData? mergeTick(
  CandlestickData last,
  double price,
  String interval,
) {
  final lastTime = last.time.toInt();
  final tf = kIntervalSeconds[interval] ?? 0;
  final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
  final steps = tf == 0 ? 0 : math.max(0, (now - lastTime) ~/ tf);
  if (steps == 0) {
    return CandlestickData(
      time: lastTime,
      open: last.open,
      high: math.max(last.high, price),
      low: math.min(last.low, price),
      close: price,
    );
  }
  return CandlestickData(
    time: lastTime + steps * tf,
    open: last.close,
    high: math.max(last.close, price),
    low: math.min(last.close, price),
    close: price,
  );
}

// ============================================================
// ۷. PositionsScreen — Account summary & open/pending orders
// (Trendo-style dark theme)
// ============================================================
