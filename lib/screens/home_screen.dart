import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:pipsend_charts/pipsend_charts.dart';

// ============================================================
// 1. مدل دارایی
// ============================================================
class Asset {
  final String symbol;
  final String displayName;
  final String shortName;
  final IconData icon;
  final Color color;

  const Asset({
    required this.symbol,
    required this.displayName,
    required this.shortName,
    required this.icon,
    required this.color,
  });
}

const List<Asset> kAssets = [
  Asset(
    symbol: 'XAUUSD',
    displayName: 'طلا',
    shortName: 'XAU',
    icon: Icons.monetization_on,
    color: Color(0xFFFFC107),
  ),
  Asset(
    symbol: 'XAGUSD',
    displayName: 'نقره',
    shortName: 'XAG',
    icon: Icons.circle,
    color: Color(0xFFB0BEC5),
  ),
  Asset(
    symbol: 'XPTUSD',
    displayName: 'پلاتین',
    shortName: 'XPT',
    icon: Icons.workspace_premium,
    color: Color(0xFF90CAF9),
  ),
  Asset(
    symbol: 'BTCUSD',
    displayName: 'بیت‌کوین',
    shortName: 'BTC',
    icon: Icons.currency_bitcoin,
    color: Color(0xFFF7931A),
  ),
  Asset(
    symbol: 'ETHUSD',
    displayName: 'اتریوم',
    shortName: 'ETH',
    icon: Icons.diamond,
    color: Color(0xFF627EEA),
  ),
  Asset(
    symbol: 'SOLUSD',
    displayName: 'سولانا',
    shortName: 'SOL',
    icon: Icons.bolt,
    color: Color(0xFF9945FF),
  ),
  Asset(
    symbol: 'EURUSD',
    displayName: 'یورو / دلار',
    shortName: 'EUR',
    icon: Icons.euro,
    color: Color(0xFF1976D2),
  ),
  Asset(
    symbol: 'GBPUSD',
    displayName: 'پوند / دلار',
    shortName: 'GBP',
    icon: Icons.currency_pound,
    color: Color(0xFF388E3C),
  ),
  Asset(
    symbol: 'US30',
    displayName: 'داوجونز',
    shortName: 'US30',
    icon: Icons.business,
    color: Color(0xFF0288D1),
  ),
];

// ============================================================
// 2. سرویس Biquote (REST)
// ============================================================
class BiquoteService {
  static const String _baseUrl = 'https://biquote.io/api';

  /// دریافت کندل‌های تاریخی
  static Future<List<CandleData>> fetchCandles({
    required String symbol,
    required String interval,
    int limit = 500,
  }) async {
    final url = '$_baseUrl/$symbol/ohlc?interval=$interval&limit=$limit';
    debugPrint('[API] درخواست: $url');

    try {
      final res = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 15));

      debugPrint('[API] status=${res.statusCode}');

      if (res.statusCode != 200) return [];

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final bars = data['bars'] as List<dynamic>?;
      if (bars == null || bars.isEmpty) return [];

      final List<CandleData> candles = [];
      for (final bar in bars) {
        final b = bar as Map<String, dynamic>;
        final openTime = DateTime.parse(b['openTime'] as String);
        candles.add(
          CandleData(
            timestamp: openTime.millisecondsSinceEpoch,
            open: (b['open'] as num).toDouble(),
            high: (b['high'] as num).toDouble(),
            low: (b['low'] as num).toDouble(),
            close: (b['close'] as num).toDouble(),
            volume: 0,
          ),
        );
      }

      candles.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      return candles;
    } catch (e) {
      debugPrint('[API] خطا: $e');
      return [];
    }
  }

  /// دریافت قیمت لحظه‌ای (mid)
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
      debugPrint('[POLL] خطا: $e');
      return null;
    }
  }
}

// ============================================================
// 3. صفحه انتخاب دارایی
// ============================================================
class AssetSelectionPage extends StatefulWidget {
  const AssetSelectionPage({super.key});

  @override
  State<AssetSelectionPage> createState() => _AssetSelectionPageState();
}

class _AssetSelectionPageState extends State<AssetSelectionPage> {
  final Map<String, double> _latestPrices = {};
  final Map<String, double> _prevPrices = {};
  final Map<String, Timer> _pollTimers = {};

  @override
  void initState() {
    super.initState();
    for (final asset in kAssets) {
      _startPollingForAsset(asset);
    }
  }

  void _startPollingForAsset(Asset asset) {
    // دریافت اولیه
    BiquoteService.fetchLatestPrice(asset.symbol).then((price) {
      if (price != null && mounted) {
        setState(() => _latestPrices[asset.symbol] = price);
      }
    });

    // نظرسنجی هر ۱۰ ثانیه
    _pollTimers[asset.symbol] = Timer.periodic(const Duration(seconds: 10), (
      _,
    ) async {
      final price = await BiquoteService.fetchLatestPrice(asset.symbol);
      if (price != null && mounted) {
        setState(() {
          final prev = _latestPrices[asset.symbol];
          if (prev != null) _prevPrices[asset.symbol] = prev;
          _latestPrices[asset.symbol] = price;
        });
      }
    });
  }

  @override
  void dispose() {
    for (final timer in _pollTimers.values) {
      timer.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF12121A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E1E2E),
        foregroundColor: Colors.white,
        title: const Text('انتخاب دارایی'),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: kAssets.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final asset = kAssets[index];
          return _AssetListTile(
            asset: asset,
            latestPrice: _latestPrices[asset.symbol],
            prevPrice: _prevPrices[asset.symbol],
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => ChartPage(asset: asset)),
              );
            },
          );
        },
      ),
    );
  }
}

// ============================================================
// 4. ردیف دارایی (لیست)
// ============================================================
class _AssetListTile extends StatelessWidget {
  final Asset asset;
  final VoidCallback onTap;
  final double? latestPrice;
  final double? prevPrice;

  const _AssetListTile({
    required this.asset,
    required this.onTap,
    this.latestPrice,
    this.prevPrice,
  });

  @override
  Widget build(BuildContext context) {
    Color priceColor = Colors.white70;
    if (latestPrice != null && prevPrice != null) {
      if (latestPrice! > prevPrice!) {
        priceColor = const Color(0xFF26A69A);
      } else if (latestPrice! < prevPrice!) {
        priceColor = const Color(0xFFEF5350);
      }
    }

    return Material(
      color: const Color(0xFF1E1E2E),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: asset.color.withValues(alpha: 0.15),
                child: Icon(asset.icon, color: asset.color, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      asset.displayName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      asset.shortName,
                      style: TextStyle(
                        color: asset.color.withValues(alpha: 0.8),
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    latestPrice != null
                        ? '\$${latestPrice!.toStringAsFixed(2)}'
                        : '---',
                    style: TextStyle(
                      color: priceColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (latestPrice != null && prevPrice != null)
                    Text(
                      '${latestPrice! >= prevPrice! ? '+' : ''}'
                      '${((latestPrice! - prevPrice!) / prevPrice! * 100).toStringAsFixed(2)}%',
                      style: TextStyle(
                        color: priceColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// 5. صفحه نمودار
// ============================================================
enum _ChartDrawTool { trendLine, fibonacci, clearDrawings }

class ChartPage extends StatefulWidget {
  final Asset asset;

  const ChartPage({super.key, required this.asset});

  @override
  State<ChartPage> createState() => _ChartPageState();
}

class _ChartPageState extends State<ChartPage> {
  List<CandleData> _candles = [];
  Timer? _pollTimer;

  String _selectedTimeframe = '1h';
  bool _loading = false;
  String _lastError = '';
  double? _latestPrice;
  bool _liveActive = false;

  ChartType _chartType = ChartType.candlestick;
  bool _showSma = false;
  bool _showEma = false;
  bool _showBollinger = false;
  bool _showRsi = false;
  bool _showMacd = false;

  final TradingLineManager _priceLineManager = TradingLineManager();
  String? _priceLineId;
  final TrendLineManager _trendLineManager = TrendLineManager();
  final FibonacciManager _fibonacciManager = FibonacciManager();
  _ChartDrawTool? _activeDrawTool;

  static const Color _candleUpColor = Color(0xFF26A69A);
  static const Color _candleDownColor = Color(0xFFEF5350);
  static const Color _surfaceColor = Color(0xFF1E1E2E);
  static const Color _surfaceAlt = Color(0xFF2A2A3C);

  static const Map<String, String> _timeframeMap = {
    '1m': '1m',
    '5m': '5m',
    '15m': '15m',
    '30m': '30m',
    '1h': '1h',
    '4h': '4h',
    '1D': '1d',
    '1W': '1w',
    '1M': '1M',
  };

  @override
  void initState() {
    super.initState();
    _loadCandles();
    _startPolling();
  }

  void _startPolling() {
    // دریافت اولیه
    BiquoteService.fetchLatestPrice(widget.asset.symbol).then((price) {
      if (price != null && mounted) {
        setState(() {
          _latestPrice = price;
          _liveActive = true;
          _applyTick(price);
        });
      }
    });

    // نظرسنجی هر ۵ ثانیه
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      final price = await BiquoteService.fetchLatestPrice(widget.asset.symbol);
      if (price != null && mounted) {
        setState(() {
          _latestPrice = price;
          _liveActive = true;
          _applyTick(price);
        });
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _applyTick(double mid) {
    final tfSeconds = _getTimeframeSeconds();
    final bucketMs =
        (DateTime.now().millisecondsSinceEpoch ~/ (tfSeconds * 1000)) *
        (tfSeconds * 1000);

    _updatePriceLine(mid);

    if (_candles.isEmpty || _candles.last.timestamp < bucketMs) {
      _candles.add(
        CandleData(
          timestamp: bucketMs,
          open: mid,
          high: mid,
          low: mid,
          close: mid,
          volume: 1,
        ),
      );
      if (_candles.length > 750) _candles.removeAt(0);
      return;
    }

    if (_candles.last.timestamp > bucketMs) return;

    final last = _candles.last;
    final high = (last.high ?? mid) > mid ? (last.high ?? mid) : mid;
    final low = (last.low ?? mid) < mid ? (last.low ?? mid) : mid;
    _candles[_candles.length - 1] = CandleData(
      timestamp: last.timestamp,
      open: last.open ?? mid,
      high: high,
      low: low,
      close: mid,
      volume: (last.volume ?? 0) + 1,
    );
  }

  void _updatePriceLine(double price) {
    final prevClose = _candles.length >= 2
        ? _candles[_candles.length - 2].close
        : null;
    final up = prevClose == null || price >= prevClose;
    final color = up ? _candleUpColor : _candleDownColor;

    final id = _priceLineId;
    if (id == null || !_priceLineManager.hasLine(id)) {
      _priceLineId = _priceLineManager.addLine(
        TradingLine(
          price: price,
          type: TradingLineType.custom,
          style: _buildPriceLineStyle(color),
          options: TradingLineOptions(
            showLabel: false,
            showPrice: true,
            draggable: false,
            deletable: false,
            priceFormatter: (p) => p.toStringAsFixed(2),
          ),
        ),
      );
      return;
    }

    _priceLineManager.updateLine(
      id,
      (line) => line.copyWith(style: line.style.copyWith(color: color)),
    );
    _priceLineManager.updateLinePrice(id, price);
  }

  TradingLineStyle _buildPriceLineStyle(Color color) {
    return TradingLineStyle(
      color: color,
      lineWidth: 1.2,
      dashPattern: const [4, 4],
      priceColor: Colors.white,
      priceFontSize: 10.5,
      priceBackgroundColor: color,
    );
  }

  DrawingPlacement? get _currentPlacement {
    switch (_activeDrawTool) {
      case _ChartDrawTool.trendLine:
        return const DrawingPlacement(
          pointCount: 2,
          preview: PlacementPreviewShape.line,
          color: Color(0xFF42A5F5),
        );
      case _ChartDrawTool.fibonacci:
        return const DrawingPlacement(
          pointCount: 2,
          preview: PlacementPreviewShape.rectangle,
          color: Color(0xFFAB47BC),
        );
      case _ChartDrawTool.clearDrawings:
      case null:
        return null;
    }
  }

  void _onPlacementComplete(List<PlacementPoint> points) {
    if (points.length < 2 || _activeDrawTool == null) return;
    final a = points[0];
    final b = points[1];

    if (_activeDrawTool == _ChartDrawTool.trendLine) {
      if (a.timestamp != b.timestamp) {
        _trendLineManager.addTrendLine(
          TrendLine(
            startTime: a.timestamp,
            startPrice: a.price,
            endTime: b.timestamp,
            endPrice: b.price,
            style: TrendLineStyle(
              color: const Color(0xFF42A5F5),
              lineWidth: 1.6,
              labelStyle: const TextStyle(color: Colors.white70, fontSize: 10),
            ),
            options: const TrendLineOptions(draggable: true, showAngle: true),
          ),
        );
      }
    } else {
      final high = a.price >= b.price ? a.price : b.price;
      final low = a.price < b.price ? a.price : b.price;
      final t0 = a.timestamp <= b.timestamp ? a.timestamp : b.timestamp;
      final t1 = a.timestamp <= b.timestamp ? b.timestamp : a.timestamp;
      if (high > low && t0 != t1) {
        _fibonacciManager.addFibonacci(
          FibonacciRetracement(
            highPrice: high,
            lowPrice: low,
            startTime: t0,
            endTime: t1,
            options: const FibonacciOptions(draggable: true),
            style: const FibonacciStyle(
              labelStyle: TextStyle(color: Colors.white70, fontSize: 10),
            ),
          ),
        );
      }
    }
    if (mounted) setState(() {});
  }

  void _toggleDrawTool(_ChartDrawTool? tool) {
    if (tool == _ChartDrawTool.clearDrawings) {
      _clearDrawings();
      return;
    }
    setState(() {
      _activeDrawTool = identical(_activeDrawTool, tool) ? null : tool;
    });
  }

  void _clearDrawings() {
    setState(() {
      _trendLineManager.clear();
      _fibonacciManager.clear();
      _activeDrawTool = null;
    });
  }

  IconData get _chartTypeIcon {
    switch (_chartType) {
      case ChartType.candlestick:
        return Icons.candlestick_chart;
      case ChartType.bar:
        return Icons.bar_chart;
      case ChartType.line:
        return Icons.show_chart;
      case ChartType.heikinAshi:
        return Icons.waterfall_chart;
    }
  }

  void _cycleChartType() {
    setState(() {
      _chartType = switch (_chartType) {
        ChartType.candlestick => ChartType.line,
        ChartType.line => ChartType.heikinAshi,
        ChartType.heikinAshi => ChartType.candlestick,
        ChartType.bar => ChartType.candlestick,
      };
    });
  }

  void _showIndicatorsSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _surfaceColor,
      barrierColor: Colors.black54,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: Text(
                      'ایندیکتورها',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  _indicatorSwitch('SMA (20)', _showSma, (v) {
                    setState(() => _showSma = v);
                    setSheetState(() {});
                  }),
                  _indicatorSwitch('EMA (50)', _showEma, (v) {
                    setState(() => _showEma = v);
                    setSheetState(() {});
                  }),
                  _indicatorSwitch('Bollinger (20, 2)', _showBollinger, (v) {
                    setState(() => _showBollinger = v);
                    setSheetState(() {});
                  }),
                  _indicatorSwitch('RSI (14)', _showRsi, (v) {
                    setState(() => _showRsi = v);
                    setSheetState(() {});
                  }),
                  _indicatorSwitch('MACD (12, 26, 9)', _showMacd, (v) {
                    setState(() => _showMacd = v);
                    setSheetState(() {});
                  }),
                  const SizedBox(height: 8),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _indicatorSwitch(
    String label,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return SwitchListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      title: Text(
        label,
        style: const TextStyle(color: Colors.white70, fontSize: 13),
      ),
      value: value,
      activeTrackColor: const Color(0xFFD32F2F),
      activeThumbColor: Colors.white,
      inactiveTrackColor: _surfaceAlt,
      inactiveThumbColor: Colors.white38,
      onChanged: onChanged,
    );
  }

  Future<void> _loadCandles() async {
    setState(() {
      _loading = true;
      _lastError = '';
    });

    final interval = _timeframeMap[_selectedTimeframe]!;
    final candles = await BiquoteService.fetchCandles(
      symbol: widget.asset.symbol,
      interval: interval,
      limit: 500,
    );

    if (!mounted) return;

    setState(() {
      _loading = false;
      if (candles.isEmpty) {
        _lastError =
            'داده‌ای برای ${widget.asset.displayName} ($_selectedTimeframe) دریافت نشد';
      } else {
        _candles = candles;
        _latestPrice = candles.last.close;
        if (candles.last.close != null) {
          _updatePriceLine(candles.last.close!);
        }
      }
    });
  }

  int _getTimeframeSeconds() {
    switch (_selectedTimeframe) {
      case '1m':
        return 60;
      case '5m':
        return 300;
      case '15m':
        return 900;
      case '30m':
        return 1800;
      case '1h':
        return 3600;
      case '4h':
        return 14400;
      case '1D':
        return 86400;
      case '1W':
        return 604800;
      case '1M':
        return 2592000;
      default:
        return 60;
    }
  }

  void _onTimeframeChanged(String tf) {
    if (tf == _selectedTimeframe) return;
    setState(() => _selectedTimeframe = tf);
    _loadCandles();
  }

  ChartStyle _buildChartStyle() {
    return ChartStyle(
      volumeHeightFactor: 0.15,
      priceLabelWidth: 60,
      timeLabelHeight: 22,
      timeLabelStyle: const TextStyle(color: Colors.white54, fontSize: 10),
      priceLabelStyle: const TextStyle(color: Colors.white70, fontSize: 11),
      chartType: _chartType,
      lineWidth: 1.8,
      lineColor: widget.asset.color,
      priceGainColor: _candleUpColor,
      priceLossColor: _candleDownColor,
      showVolume: true,
      volumeColor: const Color(0x26FFFFFF),
      gridStyle: const GridStyle(
        showHorizontalGrid: true,
        horizontalGridColor: Color(0x1FFFFFFF),
        horizontalStrokeWidth: 0.5,
        showVerticalGrid: true,
        verticalGridColor: Color(0x0DFFFFFF),
        verticalStrokeWidth: 0.5,
      ),
      selectionHighlightColor: const Color(0x14FFFFFF),
      crosshairLabelColor: _surfaceAlt,
      crosshairDashed: true,
      overlayBackgroundColor: const Color(0xF02A2A3C),
      candleBorderRadius: 1.5,
      adaptiveLabels: true,
    );
  }

  List<Indicator> get _indicators {
    return [
      if (_showSma)
        SMAIndicator(
          period: 20,
          style: const SMAStyle(lineColor: Color(0xFFFFC107), lineWidth: 1.6),
        ),
      if (_showEma)
        EMAIndicator(
          period: 50,
          style: const EMAStyle(lineColor: Color(0xFF42A5F5), lineWidth: 1.6),
        ),
      if (_showBollinger)
        BollingerBandsIndicator(
          period: 20,
          stdDev: 2,
          style: const BollingerBandsStyle(
            upperBandColor: Color(0x80EF5350),
            middleBandColor: Color(0x80FFFFFF),
            lowerBandColor: Color(0x8026A69A),
            upperBandWidth: 1,
            middleBandWidth: 1,
            lowerBandWidth: 1,
            fillBands: true,
            fillColor: Color(0x0FFFFFFF),
          ),
        ),
      if (_showRsi)
        RSIIndicator(
          period: 14,
          panel: IndicatorPanel.separate(height: 0.18),
          style: const RSIStyle(
            lineColor: Color(0xFFAB47BC),
            referenceLinesColor: Color(0x26FFFFFF),
          ),
        ),
      if (_showMacd)
        MACDIndicator(
          fastPeriod: 12,
          slowPeriod: 26,
          signalPeriod: 9,
          panel: IndicatorPanel.separate(height: 0.22),
          style: const MACDStyle(
            macdLineColor: Color(0xFF42A5F5),
            signalLineColor: Color(0xFFFF9800),
            histogramPositiveColor: Color(0xFF26A69A),
            histogramNegativeColor: Color(0xFFEF5350),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E1E2E),
        foregroundColor: Colors.white,
        title: Row(
          children: [
            Icon(widget.asset.icon, color: widget.asset.color, size: 20),
            const SizedBox(width: 8),
            Text('${widget.asset.displayName} (${widget.asset.shortName})'),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(_chartTypeIcon),
            tooltip: 'نوع نمودار',
            onPressed: _cycleChartType,
          ),
          IconButton(
            icon: const Icon(Icons.functions),
            tooltip: 'ایندیکتورها',
            onPressed: _showIndicatorsSheet,
          ),
          PopupMenuButton<_ChartDrawTool?>(
            icon: Icon(_activeDrawTool == null ? Icons.edit : Icons.edit_off),
            tooltip: _activeDrawTool == null
                ? 'ابزارهای رسم'
                : 'خروج از حالت رسم',
            color: _surfaceAlt,
            onSelected: _toggleDrawTool,
            itemBuilder: (context) => [
              PopupMenuItem<_ChartDrawTool?>(
                value: _ChartDrawTool.trendLine,
                child: Row(
                  children: [
                    const Icon(
                      Icons.show_chart,
                      color: Color(0xFF42A5F5),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'خط روند',
                      style: TextStyle(fontSize: 13, color: Colors.white70),
                    ),
                    if (_activeDrawTool == _ChartDrawTool.trendLine)
                      const Icon(Icons.check, size: 16, color: Colors.white70),
                  ],
                ),
              ),
              PopupMenuItem<_ChartDrawTool?>(
                value: _ChartDrawTool.fibonacci,
                child: Row(
                  children: [
                    const Icon(
                      Icons.functions,
                      color: Color(0xFFAB47BC),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'فیبوناچی',
                      style: TextStyle(fontSize: 13, color: Colors.white70),
                    ),
                    if (_activeDrawTool == _ChartDrawTool.fibonacci)
                      const Icon(Icons.check, size: 16, color: Colors.white70),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem<_ChartDrawTool?>(
                value: _ChartDrawTool.clearDrawings,
                child: const Row(
                  children: [
                    Icon(
                      Icons.delete_sweep_outlined,
                      color: Colors.white70,
                      size: 18,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'پاک کردن ترسیم‌ها',
                      style: TextStyle(fontSize: 13, color: Colors.white70),
                    ),
                  ],
                ),
              ),
              if (_activeDrawTool != null)
                PopupMenuItem<_ChartDrawTool?>(
                  value: null,
                  child: const Row(
                    children: [
                      Icon(
                        Icons.pan_tool_alt_outlined,
                        color: Colors.white70,
                        size: 18,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'خروج از حالت رسم',
                        style: TextStyle(fontSize: 13, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'به‌روزرسانی',
            onPressed: _loadCandles,
          ),
        ],
      ),
      body: Column(
        children: [
          // نوار تایم‌فریم
          Container(
            height: 48,
            color: const Color(0xFF1E1E2E),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: _timeframeMap.keys.map((tf) {
                final selected = tf == _selectedTimeframe;
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 8,
                  ),
                  child: ChoiceChip(
                    label: Text(
                      tf,
                      style: TextStyle(
                        color: selected ? Colors.white : Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                    selected: selected,
                    selectedColor: const Color(0xFFD32F2F),
                    backgroundColor: const Color(0xFF2A2A3C),
                    onSelected: (_) => _onTimeframeChanged(tf),
                  ),
                );
              }).toList(),
            ),
          ),

          if (_activeDrawTool != null)
            Container(
              height: 28,
              width: double.infinity,
              alignment: Alignment.center,
              color: const Color(0xFFEF5350).withValues(alpha: 0.18),
              child: Text(
                _activeDrawTool == _ChartDrawTool.trendLine
                    ? 'حالت رسم: دو نقطه از نمودار را لمس کنید'
                    : 'حالت رسم فیبوناچی: دو نقطه را لمس کنید',
                style: const TextStyle(color: Colors.white, fontSize: 11),
              ),
            ),

          // نوار وضعیت
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: const Color(0xFF2A2A3C),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.circle,
                      size: 8,
                      color: _liveActive ? Colors.greenAccent : Colors.grey,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _liveActive ? 'Live' : 'Offline',
                      style: TextStyle(
                        color: _liveActive ? Colors.greenAccent : Colors.grey,
                        fontSize: 10,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'candles=${_candles.length}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                if (_lastError.isNotEmpty)
                  Expanded(
                    child: Text(
                      _lastError,
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 11,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  )
                else if (_latestPrice != null)
                  _PriceChangeLabel(
                    asset: widget.asset,
                    latestPrice: _latestPrice!,
                    candles: _candles,
                  ),
              ],
            ),
          ),

          Expanded(
            child: Container(
              color: const Color(0xFF12121A),
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _candles.length < 3
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _lastError.isNotEmpty
                              ? 'خطا: $_lastError'
                              : 'داده کافی برای نمایش نمودار وجود ندارد',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white54,
                            height: 1.5,
                          ),
                        ),
                      ),
                    )
                  : InteractiveChart(
                      candles: _candles,
                      style: _buildChartStyle(),
                      indicators: _indicators,
                      initialVisibleCandleCount: 120,
                      persistentCrosshair: true,
                      showWatermark: false,
                      overlays: [
                        ..._priceLineManager.lines,
                        ..._trendLineManager.trendLines,
                        ..._fibonacciManager.fibonaccis,
                      ],
                      placement: _currentPlacement,
                      onPlacementComplete: _onPlacementComplete,
                      crosshairTimeLabel: (timestamp) {
                        final t = DateTime.fromMillisecondsSinceEpoch(
                          timestamp,
                        );
                        String two(int v) => v.toString().padLeft(2, '0');
                        return '${t.year}/${two(t.month)}/${two(t.day)} '
                            '${two(t.hour)}:${two(t.minute)}';
                      },
                      overlayInfo: (candle) {
                        String f(double? v) =>
                            v == null ? '-' : v.toStringAsFixed(2);
                        final t = DateTime.fromMillisecondsSinceEpoch(
                          candle.timestamp,
                        );
                        String two(int v) => v.toString().padLeft(2, '0');
                        return {
                          'تاریخ': '${t.year}/${two(t.month)}/${two(t.day)}',
                          'ساعت': '${two(t.hour)}:${two(t.minute)}',
                          'باز': f(candle.open),
                          'بالاترین': f(candle.high),
                          'پایین‌ترین': f(candle.low),
                          'بسته': f(candle.close),
                        };
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PriceChangeLabel extends StatelessWidget {
  final Asset asset;
  final double latestPrice;
  final List<CandleData> candles;

  const _PriceChangeLabel({
    required this.asset,
    required this.latestPrice,
    required this.candles,
  });

  @override
  Widget build(BuildContext context) {
    String format(double v) => v.toStringAsFixed(2);
    final prevClose = candles.length >= 2
        ? candles[candles.length - 2].close
        : null;
    if (prevClose == null) {
      return Text(
        '${asset.shortName}/USD: \$${format(latestPrice)}',
        style: const TextStyle(color: Colors.white70, fontSize: 11),
      );
    }
    final change = latestPrice - prevClose;
    final pct = (change / prevClose) * 100;
    final color = change >= 0
        ? const Color(0xFF26A69A)
        : const Color(0xFFEF5350);
    final sign = change >= 0 ? '+' : '';
    return Text(
      '${asset.shortName}/USD: \$${format(latestPrice)} '
      '($sign${pct.toStringAsFixed(2)}%)',
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600),
    );
  }
}
