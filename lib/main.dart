import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:swm_chart/swm_chart.dart';

void main() => runApp(const DemoApp());

// ============================================================
// 1. Assets and shared selection
// ============================================================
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
    displayName: 'طلا',
    shortName: 'XAU',
    imageUrl:
        'https://upload.wikimedia.org/wikipedia/commons/0/07/Gold_bar.png',
    icon: Icons.monetization_on,
    color: Color(0xFFFFC107),
  ),
  Asset(
    symbol: 'XAGUSD',
    displayName: 'نقره',
    shortName: 'XAG',
    imageUrl:
        'https://upload.wikimedia.org/wikipedia/commons/a/a1/Chip_silver_bullion_bar.jpg',
    icon: Icons.circle,
    color: Color(0xFFB0BEC5),
  ),
  Asset(
    symbol: 'BTCUSD',
    displayName: 'بیت‌کوین',
    shortName: 'BTC',
    imageUrl:
        'https://coin-images.coingecko.com/coins/images/1/large/bitcoin.png?1696501400',
    icon: Icons.currency_bitcoin,
    color: Color(0xFFF7931A),
  ),
  Asset(
    symbol: 'ETHUSD',
    displayName: 'اتریوم',
    shortName: 'ETH',
    imageUrl:
        'https://coin-images.coingecko.com/coins/images/279/large/ethereum.png?1696501628',
    icon: Icons.diamond,
    color: Color(0xFF627EEA),
  ),
  Asset(
    symbol: 'EURUSD',
    displayName: 'یورو / دلار',
    shortName: 'EUR',
    imageUrl: 'https://flagcdn.io/4x3/64/eu.png',
    quoteImageUrl: 'https://flagcdn.io/4x3/64/us.png',
    icon: Icons.euro,
    color: Color(0xFF1976D2),
  ),
  Asset(
    symbol: 'GBPUSD',
    displayName: 'پوند / دلار',
    shortName: 'GBP',
    imageUrl: 'https://flagcdn.io/4x3/64/gb.png',
    quoteImageUrl: 'https://flagcdn.io/4x3/64/us.png',
    icon: Icons.currency_pound,
    color: Color(0xFF388E3C),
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
  _ => 2,
};

PriceFormat priceFormatFor(String symbol) {
  final p = pricePrecision(symbol);
  return PriceFormat.price(precision: p, minMove: 1 / math.pow(10, p));
}

// ============================================================
// 2. Biquote service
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
    debugPrint('[API] request: $url');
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
      debugPrint('[API] error: $e');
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
// 3. App
// ============================================================
class DemoApp extends StatelessWidget {
  const DemoApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Stock World Monitor Charts',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          const TradingScreen(),
          const Scaffold(body: SafeArea(child: ProScreen())),
          Scaffold(
            appBar: AppBar(title: const Text('Yield curve')),
            body: const SafeArea(child: YieldCurveScreen()),
          ),
          Scaffold(
            appBar: AppBar(title: const Text('Options chain')),
            body: const SafeArea(child: OptionsChainScreen()),
          ),
          Scaffold(
            appBar: AppBar(
              title: ListenableBuilder(
                listenable: selection,
                builder: (_, __) =>
                    Text('Pro tools · ${selection.asset.symbol}'),
              ),
            ),
            body: const SafeArea(child: ToolsScreen()),
          ),
          Scaffold(
            appBar: AppBar(title: const Text('Watchlist')),
            body: const SafeArea(child: WatchlistScreen()),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.candlestick_chart),
            label: 'Trading',
          ),
          NavigationDestination(
            icon: Icon(Icons.dashboard_customize),
            label: 'Pro',
          ),
          NavigationDestination(icon: Icon(Icons.show_chart), label: 'Yields'),
          NavigationDestination(
            icon: Icon(Icons.stacked_bar_chart),
            label: 'Options',
          ),
          NavigationDestination(icon: Icon(Icons.draw), label: 'Tools'),
          NavigationDestination(
            icon: Icon(Icons.donut_large),
            label: 'Watchlist',
          ),
        ],
      ),
    );
  }
}

List<double?> rsi(List<double> closes, [int period = 14]) {
  final out = List<double?>.filled(closes.length, null);
  if (closes.length <= period) return out;
  var gain = 0.0, loss = 0.0;
  for (var i = 1; i <= period; i++) {
    final d = closes[i] - closes[i - 1];
    if (d > 0)
      gain += d;
    else
      loss -= d;
  }
  gain /= period;
  loss /= period;
  out[period] = loss == 0 ? 100 : 100 - 100 / (1 + gain / loss);
  for (var i = period + 1; i < closes.length; i++) {
    final d = closes[i] - closes[i - 1];
    gain = (gain * (period - 1) + math.max(d, 0)) / period;
    loss = (loss * (period - 1) + math.max(-d, 0)) / period;
    out[i] = loss == 0 ? 100 : 100 - 100 / (1 + gain / loss);
  }
  return out;
}

List<double?> sma(List<double> closes, int period) {
  final out = List<double?>.filled(closes.length, null);
  var sum = 0.0;
  for (var i = 0; i < closes.length; i++) {
    sum += closes[i];
    if (i >= period) sum -= closes[i - period];
    if (i >= period - 1) out[i] = sum / period;
  }
  return out;
}

// ============================================================
// 4. Trading tab
// ============================================================
enum MainType { candles, bars, line, area, baseline }

class TradingScreen extends StatefulWidget {
  const TradingScreen({super.key});
  @override
  State<TradingScreen> createState() => _TradingScreenState();
}

class _TradingScreenState extends State<TradingScreen> {
  static const _up = Color(0xFF26A69A);
  static const _down = Color(0xFFEF5350);
  String _interval = '5m';

  late final ChartController _chart;
  late SeriesApi _main;
  late final LineSeriesApi _sma;
  late final HistogramSeriesApi _volume;
  late final LineSeriesApi _rsi;
  late SeriesMarkersPlugin _markers;

  final List<CandlestickData> _bars = [];
  final List<HistogramData> _volumes = [];
  Timer? _timer;
  bool _loading = true;
  int _loadId = 0;
  bool _loadingHistory = false;
  bool _noMoreHistory = false;
  MainType _type = MainType.candles;
  PriceScaleMode _mode = PriceScaleMode.normal;
  bool? _dark;

  num? _hoveredTime;

  @override
  void initState() {
    super.initState();
    _chart = ChartController(
      options: const ChartOptions(
        timeScale: TimeScaleOptions(
          timeVisible: true,
          secondsVisible: false,
          rightOffset: 5,
          barSpacing: 8,
        ),
      ),
    );
    _main = _createMain(_type);
    _sma = _chart.addLineSeries(
      const LineSeriesOptions(
        color: Color(0xFFFF9800),
        lineWidth: 1,
        lastValueVisible: false,
        priceLineVisible: false,
        crosshairMarkerVisible: false,
        title: 'SMA 20',
      ),
    );
    _volume = _chart.addHistogramSeries(
      const HistogramSeriesOptions(
        priceScaleId: 'volume',
        priceFormat: PriceFormat.volume(),
        lastValueVisible: false,
        priceLineVisible: false,
      ),
    );
    _chart
        .priceScale('volume')
        .applyOptions(
          const PriceScaleOptions(
            scaleMargins: ScaleMargins(top: 0.8, bottom: 0),
          ),
        );
    _rsi = _chart.addLineSeries(
      LineSeriesOptions(
        color: const Color(0xFF7E57C2),
        lineWidth: 1.5,
        priceLineVisible: false,
        title: 'RSI 14',
        autoscaleInfoProvider: (_) =>
            const AutoscaleInfo(priceRange: PriceRange(0, 100)),
      ),
      1,
    );
    _chart.panes()[0].setStretchFactor(3);
    _rsi.createPriceLine(
      const PriceLineOptions(
        price: 70,
        color: Color(0x99EF5350),
        lineStyle: LineStyle.dashed,
      ),
    );
    _rsi.createPriceLine(
      const PriceLineOptions(
        price: 30,
        color: Color(0x9926A69A),
        lineStyle: LineStyle.dashed,
      ),
    );
    _chart
        .priceScale('right', 1)
        .applyOptions(
          const PriceScaleOptions(
            scaleMargins: ScaleMargins(top: 0.1, bottom: 0.1),
          ),
        );
    _chart.subscribeCrosshairMove(_onCrosshairMove);
    _chart.timeScale().subscribeVisibleLogicalRangeChange(_onRangeChange);
    selection.addListener(_onAssetChanged);
    _load();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _onTick());
  }

  SeriesApi _createMain(MainType type) {
    final format = priceFormatFor(selection.asset.symbol);
    final api = switch (type) {
      MainType.candles => _chart.addCandlestickSeries(
        CandlestickSeriesOptions(borderVisible: false, priceFormat: format),
      ),
      MainType.bars => _chart.addBarSeries(
        BarSeriesOptions(priceFormat: format),
      ),
      MainType.line => _chart.addLineSeries(
        LineSeriesOptions(
          lineWidth: 2,
          lineType: LineType.curved,
          priceFormat: format,
        ),
      ),
      MainType.area => _chart.addAreaSeries(
        AreaSeriesOptions(
          lineColor: const Color(0xFF2962FF),
          topColor: const Color(0x662962FF),
          bottomColor: const Color(0x002962FF),
          lineWidth: 2,
          lastPriceAnimation: LastPriceAnimationMode.continuous,
          priceFormat: format,
        ),
      ),
      MainType.baseline => _chart.addBaselineSeries(
        BaselineSeriesOptions(lineWidth: 2, priceFormat: format),
      ),
    };
    _markers = createSeriesMarkers(api);
    return api;
  }

  SeriesData _mainItem(CandlestickData b) => switch (_type) {
    MainType.candles => b,
    MainType.bars => BarData(
      time: b.time,
      open: b.open,
      high: b.high,
      low: b.low,
      close: b.close,
    ),
    MainType.line => LineData(time: b.time, value: b.close),
    MainType.area => AreaData(time: b.time, value: b.close),
    MainType.baseline => BaselineData(time: b.time, value: b.close),
  };

  void _setMainData() {
    final api = _main;
    final items = _bars.map(_mainItem).toList();
    switch (api) {
      case CandlestickSeriesApi s:
        s.setData(items.cast());
      case BarSeriesApi s:
        s.setData(items.cast());
      case LineSeriesApi s:
        s.setData(items.cast());
      case AreaSeriesApi s:
        s.setData(items.cast());
      case BaselineSeriesApi s:
        s.setData(items.cast());
    }
  }

  void _updateMain(CandlestickData bar) {
    final item = _mainItem(bar);
    switch (_main) {
      case CandlestickSeriesApi s:
        s.update(item as CandlestickData);
      case BarSeriesApi s:
        s.update(item as BarData);
      case LineSeriesApi s:
        s.update(item as LineData);
      case AreaSeriesApi s:
        s.update(item as AreaData);
      case BaselineSeriesApi s:
        s.update(item as BaselineData);
    }
  }

  HistogramData _volumeFor(CandlestickData bar, double value) => HistogramData(
    time: bar.time,
    value: value,
    color: (bar.isUp ? _up : _down).withValues(alpha: 0.5),
  );

  List<double> get _closes => _bars.map((b) => b.close).toList();

  void _pushAll() {
    _setMainData();
    _volume.setData(_volumes);
    _pushIndicators();
    if (_type == MainType.baseline && _bars.isNotEmpty) {
      final o = (_main as BaselineSeriesApi).options;
      (_main as BaselineSeriesApi).applyOptions(
        o.copyWith(baseValue: _bars[_bars.length ~/ 2].close),
      );
    }
  }

  void _pushIndicators() {
    final closes = _closes;
    final s = sma(closes, 20);
    final r = rsi(closes);
    _sma.setData([
      for (var i = 0; i < _bars.length; i++)
        if (s[i] != null) LineData(time: _bars[i].time, value: s[i]!),
    ]);
    _rsi.setData([
      for (var i = 0; i < _bars.length; i++)
        if (r[i] != null) LineData(time: _bars[i].time, value: r[i]!),
    ]);
    _markers.setMarkers(_rsiMarkers(r));
  }

  List<SeriesMarker> _rsiMarkers(List<double?> r) {
    final markers = <SeriesMarker>[];
    for (var i = 1; i < r.length; i++) {
      final prev = r[i - 1], cur = r[i];
      if (prev == null || cur == null) continue;
      if (prev < 30 && cur >= 30) {
        markers.add(
          SeriesMarker(
            time: _bars[i].time,
            position: SeriesMarkerPosition.belowBar,
            shape: SeriesMarkerShape.arrowUp,
            color: _up,
            text: 'Buy',
          ),
        );
      } else if (prev > 70 && cur <= 70) {
        markers.add(
          SeriesMarker(
            time: _bars[i].time,
            position: SeriesMarkerPosition.aboveBar,
            shape: SeriesMarkerShape.arrowDown,
            color: _down,
            text: 'Sell',
          ),
        );
      }
    }
    return markers;
  }

  Future<void> _load() async {
    final myId = ++_loadId;
    setState(() => _loading = true);
    final data = await BiquoteService.fetchCandles(
      symbol: selection.asset.symbol,
      interval: _interval,
      limit: 500,
    );
    if (!mounted || myId != _loadId) return;
    _bars
      ..clear()
      ..addAll(data.bars);
    _volumes
      ..clear()
      ..addAll([
        for (var i = 0; i < data.bars.length; i++)
          _volumeFor(data.bars[i], data.volumes[i]),
      ]);
    _noMoreHistory = false;
    _pushAll();
    _chart.timeScale().scrollToRealTime();
    setState(() => _loading = false);
  }

  void _onAssetChanged() {
    _markers.detach();
    _chart.removeSeries(_main);
    _main = _createMain(_type);
    _bars.clear();
    _volumes.clear();
    _sma.setData(const []);
    _volume.setData(const []);
    _rsi.setData(const []);
    _hoveredTime = null;
    _load();
  }

  Future<void> _onTick() async {
    if (_loading || _bars.isEmpty) return;
    final symbol = selection.asset.symbol;
    final price = await BiquoteService.fetchLatestPrice(symbol);
    if (price == null ||
        !mounted ||
        _loading ||
        _bars.isEmpty ||
        symbol != selection.asset.symbol)
      return;
    final last = _bars.last;
    final bar = mergeTick(last, price, _interval);
    if (bar == null) return;
    final newBar = bar.time != last.time;
    final HistogramData vol;
    if (newBar) {
      vol = _volumeFor(bar, 0);
      _bars.add(bar);
      _volumes.add(vol);
    } else {
      vol = _volumeFor(bar, _volumes.last.value);
      _bars[_bars.length - 1] = bar;
      _volumes[_volumes.length - 1] = vol;
    }
    _updateMain(bar);
    _volume.update(vol);
    final closes = _closes;
    final s = sma(closes, 20).last;
    final r = rsi(closes);
    if (s != null) _sma.update(LineData(time: bar.time, value: s));
    if (r.last != null) _rsi.update(LineData(time: bar.time, value: r.last!));
    if (newBar) _markers.setMarkers(_rsiMarkers(r));
    if (_hoveredTime == null) setState(() {});
  }

  void _onRangeChange(LogicalRange? range) {
    if (range == null ||
        _loadingHistory ||
        _noMoreHistory ||
        _loading ||
        _bars.isEmpty)
      return;
    final info = _main.barsInLogicalRange(range);
    if (info == null || info.barsBefore > 20) return;
    if (_bars.length >= 5000) {
      _noMoreHistory = true;
      return;
    }
    _loadingHistory = true;
    final myId = _loadId;
    final symbol = selection.asset.symbol;
    BiquoteService.fetchCandles(
      symbol: symbol,
      interval: _interval,
      limit: math.min(_bars.length + 500, 5000),
    ).then((data) {
      _loadingHistory = false;
      if (!mounted || myId != _loadId || _bars.isEmpty) return;
      final firstTime = _bars.first.time;
      final older = <int>[
        for (var i = 0; i < data.bars.length; i++)
          if (data.bars[i].time < firstTime) i,
      ];
      if (older.isEmpty) {
        _noMoreHistory = true;
        return;
      }
      _bars.insertAll(0, [for (final i in older) data.bars[i]]);
      _volumes.insertAll(0, [
        for (final i in older) _volumeFor(data.bars[i], data.volumes[i]),
      ]);
      _pushAll();
    });
  }

  void _onCrosshairMove(ChartEventParams p) =>
      setState(() => _hoveredTime = p.time);

  void _switchType(MainType type) {
    if (type == _type) return;
    _markers.detach();
    _chart.removeSeries(_main);
    setState(() => _type = type);
    _main = _createMain(type);
    _pushAll();
  }

  void _switchMode(PriceScaleMode mode) {
    setState(() => _mode = mode);
    final scale = _chart.priceScale();
    scale.applyOptions(scale.options.copyWith(mode: mode));
  }

  void _applyTheme(bool dark) {
    final bg = dark ? const Color(0xFF131722) : Colors.white;
    final text = dark ? const Color(0xFFD1D4DC) : const Color(0xFF191919);
    final grid = dark ? const Color(0xFF2A2E39) : const Color(0xFFEFF2F5);
    final border = dark ? const Color(0xFF2A2E39) : const Color(0xFFD6DCDE);
    final label = dark ? const Color(0xFF363A45) : const Color(0xFF131722);
    final o = _chart.options;
    _chart.applyOptions(
      o.copyWith(
        layout: o.layout.copyWith(
          backgroundColor: bg,
          textColor: text,
          panes: PaneOptions(separatorColor: border),
        ),
        crosshair: o.crosshair.copyWith(
          vertLine: o.crosshair.vertLine.copyWith(labelBackgroundColor: label),
          horzLine: o.crosshair.horzLine.copyWith(labelBackgroundColor: label),
        ),
        grid: GridOptions(
          vertLines: GridLineOptions(color: grid),
          horzLines: GridLineOptions(color: grid),
        ),
        rightPriceScale: o.rightPriceScale.copyWith(
          borderColor: border,
          mode: _mode,
        ),
        timeScale: o.timeScale.copyWith(borderColor: border),
      ),
    );
    _chart
        .priceScale('right', 1)
        .applyOptions(
          _chart
              .priceScale('right', 1)
              .options
              .copyWith(
                mode: PriceScaleMode.normal,
                scaleMargins: const ScaleMargins(top: 0.1, bottom: 0.1),
              ),
        );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (_dark != dark) {
      _dark = dark;
      _applyTheme(dark);
    }
  }

  @override
  void dispose() {
    selection.removeListener(_onAssetChanged);
    _timer?.cancel();
    _chart.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasBars = _bars.isNotEmpty;
    final index = !hasBars
        ? -1
        : (_hoveredTime == null
              ? _bars.length - 1
              : _bars.indexWhere((b) => b.time == _hoveredTime));
    final i = index < 0 ? _bars.length - 1 : index;
    final bar = hasBars ? _bars[i] : null;
    final vol = hasBars ? _volumes[i] : null;
    final rsiValue = bar == null
        ? null
        : _rsi
              .data()
              .whereType<LineData>()
              .where((d) => d.time == bar.time)
              .firstOrNull
              ?.value;
    final color = (bar?.isUp ?? true) ? _up : _down;
    final dark = _dark ?? false;
    final precision = pricePrecision(selection.asset.symbol);

    return Scaffold(
      appBar: AppBar(
        title: Text('${selection.asset.symbol} · $_interval'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Timeframe',
            icon: const Icon(Icons.schedule),
            initialValue: _interval,
            onSelected: (value) {
              if (value == _interval) return;
              setState(() {
                _interval = value;
                _bars.clear();
                _volumes.clear();
                _hoveredTime = null;
              });
              _load();
            },
            itemBuilder: (_) => [
              for (final interval in kChartIntervals)
                PopupMenuItem(value: interval, child: Text(interval)),
            ],
          ),
          PopupMenuButton<MainType>(
            tooltip: 'Series type',
            icon: const Icon(Icons.candlestick_chart),
            initialValue: _type,
            onSelected: _switchType,
            itemBuilder: (_) => [
              for (final t in MainType.values)
                PopupMenuItem(value: t, child: Text(t.name)),
            ],
          ),
          PopupMenuButton<PriceScaleMode>(
            tooltip: 'Price scale mode',
            icon: const Icon(Icons.straighten),
            initialValue: _mode,
            onSelected: _switchMode,
            itemBuilder: (_) => [
              for (final m in PriceScaleMode.values)
                PopupMenuItem(value: m, child: Text(m.name)),
            ],
          ),
          IconButton(
            tooltip: 'Fit content',
            icon: const Icon(Icons.fit_screen),
            onPressed: () => _chart.timeScale().fitContent(),
          ),
          IconButton(
            tooltip: 'Go to real time',
            icon: const Icon(Icons.last_page),
            onPressed: () => _chart.timeScale().scrollToRealTime(),
          ),
          IconButton(
            tooltip: 'Theme',
            icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
            onPressed: () {
              setState(() => _dark = !dark);
              _applyTheme(!dark);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Container(
          color: _chart.options.layout.backgroundColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: DefaultTextStyle(
                  style: TextStyle(
                    color: _chart.options.layout.textColor,
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  child: bar == null
                      ? const Text(' ')
                      : Wrap(
                          spacing: 10,
                          children: [
                            _Legend('O', bar.open, color, precision),
                            _Legend('H', bar.high, color, precision),
                            _Legend('L', bar.low, color, precision),
                            _Legend('C', bar.close, color, precision),
                            if (vol != null && vol.value > 0)
                              Text(
                                'Vol ${(vol.value / 1000).toStringAsFixed(1)}K',
                              ),
                            if (rsiValue != null)
                              _Legend(
                                'RSI',
                                rsiValue,
                                const Color(0xFF7E57C2),
                                2,
                              ),
                          ],
                        ),
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    SwmChart(controller: _chart),
                    if (_loading)
                      const Center(child: CircularProgressIndicator()),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.label, this.value, this.color, this.precision);
  final String label;
  final double value;
  final Color color;
  final int precision;
  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$label '),
          TextSpan(
            text: value.toStringAsFixed(precision),
            style: TextStyle(color: color),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// 5. Pro tab
// ============================================================
class ProScreen extends StatefulWidget {
  const ProScreen({super.key});
  @override
  State<ProScreen> createState() => ProScreenState();
}

class ProScreenState extends State<ProScreen> {
  static const _intervals = kChartIntervals;

  late final ProChartController pro = ProChartController(
    symbol: selection.asset.symbol,
    interval: '1h',
  );
  Timer? _ticks;
  String _interval = '1h';
  String? _saved;
  bool _loading = true;
  bool _indicatorsAdded = false;
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    _applyPriceFormat();
    selection.addListener(_onAssetChanged);
    _load(_interval);
    _ticks = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
  }

  void _applyPriceFormat() {
    final s = pro.mainSeries;
    if (s is CandlestickSeriesApi) {
      s.applyOptions(
        s.options.copyWith(priceFormat: priceFormatFor(selection.asset.symbol)),
      );
    }
  }

  void _onAssetChanged() {
    pro.symbol = selection.asset.symbol;
    pro.drawings.select(null);
    pro.drawings.layer.drawings = [];
    pro.trading.clear();
    _applyPriceFormat();
    _load(_interval);
  }

  Future<void> _load(String interval) async {
    final myId = ++_loadId;
    _interval = interval;
    setState(() => _loading = true);
    final data = await BiquoteService.fetchCandles(
      symbol: selection.asset.symbol,
      interval: interval,
      limit: 500,
    );
    if (!mounted || myId != _loadId) return;
    pro.setData(data.bars, volumes: data.hasVolume ? data.volumes : null);
    final n = data.bars.length;
    if (n > 0) {
      pro.chart.timeScale().setVisibleLogicalRange(
        LogicalRange(math.max(0, n - 120).toDouble(), n + 5.0),
      );
      _decorate(data);
    }
    setState(() => _loading = false);
  }

  void _decorate(MarketData data) {
    if (!_indicatorsAdded) {
      _indicatorsAdded = true;
      pro.addIndicator(IndicatorCatalog.byId('ema')!, values: {'period': 50});
      pro.addIndicator(IndicatorCatalog.byId('supertrend')!);
      pro.addIndicator(IndicatorCatalog.byId('rsi')!);
      pro.chart.panes()[0].setStretchFactor(2.5);
    }
    final bars = pro.bars;
    final n = bars.length;
    if (n < 120 || pro.drawings.drawings.isNotEmpty) return;
    final last = bars.last.close;
    pro.drawings.add(
      PositionDrawing(
        id: 'long',
        anchors: [
          DrawingAnchor((n - 48).toDouble(), bars[n - 48].close),
          DrawingAnchor((n - 22).toDouble(), bars[n - 48].close * 1.012),
        ],
      )..completed(),
    );
    if (data.hasVolume) {
      pro.drawings.add(
        AnchoredVwapDrawing(
          id: 'vwap',
          anchors: [DrawingAnchor((n - 110).toDouble(), 0)],
          source: pro.mainSeries,
          volume: pro.volumeSeries,
        ),
      );
    }
    pro.trading.add(
      TradingLine(
        id: 'alert',
        kind: TradingLineKind.alert,
        price: last * 1.018,
        label: 'Alert',
      ),
    );
  }

  Future<void> _tick() async {
    if (_loading || pro.bars.isEmpty) return;
    final symbol = selection.asset.symbol;
    final price = await BiquoteService.fetchLatestPrice(symbol);
    if (price == null ||
        !mounted ||
        _loading ||
        pro.bars.isEmpty ||
        symbol != selection.asset.symbol)
      return;
    final bar = mergeTick(pro.bars.last, price, _interval);
    if (bar != null) pro.update(bar);
  }

  void _save() {
    _saved = jsonEncode(pro.saveState());
    _snack(
      'Saved ${_saved!.length} bytes: ${pro.indicators.length} indicators, ${pro.drawings.drawings.length} drawings',
    );
  }

  void _restore() {
    final saved = _saved;
    if (saved == null) return _snack('Nothing saved yet');
    pro.restoreState(jsonDecode(saved) as Map<String, Object?>);
    _snack('Restored');
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );

  @override
  void dispose() {
    selection.removeListener(_onAssetChanged);
    _ticks?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      SwmProChart(
        controller: pro,
        intervals: _intervals,
        onIntervalChanged: _load,
        onSymbolTap: () => _snack('Pick the asset in the Watchlist tab'),
        actions: [
          IconButton(
            tooltip: 'Save chart',
            icon: const Icon(Icons.save_outlined),
            onPressed: _save,
          ),
          IconButton(
            tooltip: 'Restore chart',
            icon: const Icon(Icons.restore),
            onPressed: _restore,
          ),
        ],
      ),
      if (_loading) const Center(child: CircularProgressIndicator()),
    ],
  );
}

// ============================================================
// 6. Yields and Options tabs
// ============================================================
class YieldCurveScreen extends StatefulWidget {
  const YieldCurveScreen({super.key});
  @override
  State<YieldCurveScreen> createState() => _YieldCurveScreenState();
}

class _YieldCurveScreenState extends State<YieldCurveScreen> {
  late final ChartController _chart = ChartController.yieldCurve(
    options: ChartOptions(
      timeScale: const TimeScaleOptions(
        ignoreWhitespaceIndices: true,
        fixLeftEdge: true,
        fixRightEdge: true,
      ),
      leftPriceScale: const PriceScaleOptions(visible: true),
      rightPriceScale: const PriceScaleOptions(visible: false),
      localization: LocalizationOptions(
        priceFormatter: (v) => '${v.toStringAsFixed(2)}%',
      ),
    ),
    yieldCurve: const YieldCurveOptions(minimumTimeRange: 360),
  );

  static const _maturities = [1, 2, 3, 6, 12, 24, 36, 60, 84, 120, 240, 360];
  static const _today = [
    5.52,
    5.50,
    5.46,
    5.33,
    5.05,
    4.72,
    4.53,
    4.36,
    4.33,
    4.29,
    4.50,
    4.40,
  ];
  static const _yearAgo = [
    4.70,
    4.75,
    4.80,
    4.95,
    4.85,
    4.40,
    4.17,
    3.94,
    3.89,
    3.82,
    4.02,
    3.85,
  ];

  @override
  void initState() {
    super.initState();
    _chart
        .addAreaSeries(
          const AreaSeriesOptions(
            lineColor: Color(0xFF2962FF),
            topColor: Color(0x552962FF),
            bottomColor: Color(0x002962FF),
            lineWidth: 2,
            lineType: LineType.curved,
            pointMarkersVisible: true,
            title: 'Today',
          ),
        )
        .setData([
          for (var i = 0; i < _maturities.length; i++)
            AreaData(time: _maturities[i], value: _today[i]),
        ]);
    _chart
        .addLineSeries(
          const LineSeriesOptions(
            color: Color(0xFFFF9800),
            lineWidth: 2,
            lineStyle: LineStyle.dashed,
            lineType: LineType.curved,
            title: '1Y ago',
          ),
        )
        .setData([
          for (var i = 0; i < _maturities.length; i++)
            LineData(time: _maturities[i], value: _yearAgo[i]),
        ]);
    _chart.timeScale().fitContent();
  }

  @override
  void dispose() {
    _chart.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SwmChart(controller: _chart);
}

class OptionsChainScreen extends StatefulWidget {
  const OptionsChainScreen({super.key});
  @override
  State<OptionsChainScreen> createState() => _OptionsChainScreenState();
}

class _OptionsChainScreenState extends State<OptionsChainScreen> {
  late final ChartController _chart = ChartController.options(precision: 0);
  @override
  void initState() {
    super.initState();
    const spot = 100.0;
    final strikes = [for (var k = 70.0; k <= 130; k += 2.5) k];
    _chart
        .addLineSeries(
          const LineSeriesOptions(
            color: Color(0xFF7E57C2),
            lineWidth: 2,
            title: 'IV %',
          ),
        )
        .setData([
          for (final k in strikes)
            LineData(time: k, value: 18 + 0.02 * (k - spot) * (k - spot) / 2.5),
        ]);
    _chart
        .addHistogramSeries(
          const HistogramSeriesOptions(
            priceScaleId: 'oi',
            priceFormat: PriceFormat.volume(),
            lastValueVisible: false,
            priceLineVisible: false,
          ),
        )
        .setData([
          for (final k in strikes)
            HistogramData(
              time: k,
              value: 5000 / (1 + ((k - spot) / 8) * ((k - spot) / 8)),
              color: k < spot
                  ? const Color(0x8026A69A)
                  : const Color(0x80EF5350),
            ),
        ]);
    _chart
        .priceScale('oi')
        .applyOptions(
          const PriceScaleOptions(
            scaleMargins: ScaleMargins(top: 0.7, bottom: 0),
          ),
        );
    _chart.timeScale().fitContent();
  }

  @override
  void dispose() {
    _chart.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SwmChart(controller: _chart);
}

// ============================================================
// 7. Pro tools tab
// ============================================================
enum ToolsMode {
  drawings('Drawings', Icons.draw),
  overlays('Overlays', Icons.layers),
  indicators('Indicators', Icons.insights),
  orders('Orders', Icons.swap_vert),
  trend('Trend', Icons.trending_up),
  analysis('Analysis', Icons.auto_graph),
  sessions('Sessions', Icons.align_horizontal_left),
  forecast('Forecast', Icons.query_stats),
  heikinAshi('Heikin-Ashi', Icons.candlestick_chart),
  renko('Renko', Icons.view_week),
  compare('Compare', Icons.compare_arrows),
  sync('Sync', Icons.link);

  const ToolsMode(this.label, this.icon);
  final String label;
  final IconData icon;
}

class ToolsScreen extends StatefulWidget {
  const ToolsScreen({super.key, this.mode = ToolsMode.drawings});
  final ToolsMode mode;
  @override
  State<ToolsScreen> createState() => ToolsScreenState();
}

class ToolsScreenState extends State<ToolsScreen> {
  String _interval = '1h';
  static const _count = 90;
  static const _minBars = 150;

  late ToolsMode _mode = widget.mode;
  List<CandlestickData> _bars = [];
  List<CandlestickData> _long = [];
  List<double>? _longVolumes;
  List<(Asset, List<LineData>)>? _compare;
  bool _loadingCompare = false;
  bool _loading = true;
  int _loadId = 0;
  int _gen = 0;
  ChartController? _chart;
  ChartController? _chart2;
  CrosshairSync? _sync;

  String get _name => selection.asset.symbol;

  @override
  void initState() {
    super.initState();
    selection.addListener(_load);
    _load();
  }

  Future<void> _load() async {
    final myId = ++_loadId;
    setState(() => _loading = true);
    final data = await BiquoteService.fetchCandles(
      symbol: selection.asset.symbol,
      interval: _interval,
      limit: 500,
    );
    if (!mounted || myId != _loadId) return;
    setState(() {
      _long = data.bars;
      _longVolumes = data.hasVolume ? data.volumes : null;
      _bars = _long.length >= _count
          ? _long.sublist(_long.length - _count)
          : _long;
      _compare = null;
      _loading = false;
      _build();
    });
  }

  ToolsMode get mode => _mode;
  set mode(ToolsMode value) {
    if (value == _mode) return;
    setState(() {
      _mode = value;
      _build();
    });
  }

  void _build() {
    _sync?.dispose();
    _sync = null;
    _chart?.dispose();
    _chart2?.dispose();
    _chart2 = null;
    _chart = null;
    _gen++;
    if (_long.length < _minBars) return;
    final format = priceFormatFor(selection.asset.symbol);
    final chart = ChartController(
      options: const ChartOptions(
        timeScale: TimeScaleOptions(
          timeVisible: true,
          secondsVisible: false,
          rightOffset: 4,
        ),
      ),
    );
    final data = switch (_mode) {
      ToolsMode.drawings || ToolsMode.overlays => _bars,
      ToolsMode.heikinAshi => heikinAshi(_long),
      ToolsMode.renko => renko(_long, boxSize: _renkoBox),
      _ => _long,
    };
    final candles = chart.addCandlestickSeries(
      CandlestickSeriesOptions(borderVisible: false, priceFormat: format),
    )..setData(data);
    chart.timeScale().fitContent();
    _chart = chart;
    switch (_mode) {
      case ToolsMode.drawings:
        _addDrawings(chart);
      case ToolsMode.overlays:
        _addOverlays(chart, candles);
      case ToolsMode.indicators:
        _addIndicators(chart, candles);
      case ToolsMode.orders:
        _addOrders(chart, candles);
      case ToolsMode.heikinAshi:
        createLegend(
          chart,
          LegendOptions(title: '$_name · $_interval · Heikin-Ashi'),
        );
      case ToolsMode.renko:
        createLegend(
          chart,
          LegendOptions(title: '$_name · Renko $_renkoBox', showChange: false),
        );
      case ToolsMode.compare:
        _addComparisons(chart);
      case ToolsMode.trend:
        _addTrend(chart, candles);
      case ToolsMode.analysis:
        _addAnalysis(chart, candles);
      case ToolsMode.sessions:
        _addSessions(chart, candles);
      case ToolsMode.forecast:
        _addForecast(chart, candles);
      case ToolsMode.sync:
        _addSync(chart, candles);
    }
  }

  double get _renkoBox =>
      double.parse((_long.last.close * 0.0017).toStringAsPrecision(1));

  void _pointAt(ChartController chart, SeriesApi series, int back) {
    final bar = _long[_long.length - back];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chart == chart)
        chart.setCrosshairPosition(bar.close, bar.time, series);
    });
  }

  List<TaPoint> get _taBars {
    final r = math.Random(11);
    final vols = _longVolumes;
    return [
      for (final (i, b) in _long.indexed)
        TaPoint(
          date: DateTime.fromMillisecondsSinceEpoch(
            b.time.toInt() * 1000,
            isUtc: true,
          ),
          open: b.open,
          high: b.high,
          low: b.low,
          close: b.close,
          volume: vols != null
              ? vols[i]
              : 200 + r.nextDouble() * 800 + (b.high - b.low) * 4,
        ),
    ];
  }

  void _addTrend(ChartController chart, CandlestickSeriesApi candles) {
    chart.addIndicator(Supertrend(), source: candles);
    chart.addIndicator(Hma(21), source: candles);
    chart.addIndicator(Adx(), source: candles);
    chart.addIndicator(StochRsi(), source: candles);
    chart.panes()[0].setStretchFactor(2.2);
    createLegend(chart, const LegendOptions(mode: LegendMode.tooltip));
    _pointAt(chart, candles, 120);
  }

  void _addAnalysis(ChartController chart, CandlestickSeriesApi candles) {
    final bars = _taBars;
    final times = [for (final b in _long) b.time];
    final zigzag = Ta.zigzag(bars, deviation: 1);
    chart
        .addLineSeries(
          const LineSeriesOptions(
            title: 'ZigZag 1%',
            color: Color(0x99787B86),
            lineWidth: 1,
            lastValueVisible: false,
            priceLineVisible: false,
            crosshairMarkerVisible: false,
          ),
        )
        .setData([
          for (final (i, v) in zigzag.line.indexed)
            if (v != null) LineData(time: times[i], value: v),
        ]);
    final editor = DrawingEditor(chart);
    final count = Ta.elliottWaves(bars, deviation: 1);
    if (count != null) {
      final points = [count.start, ...count.waves];
      editor.add(
        PathDrawing(
          id: 'elliott',
          anchors: [
            for (final p in points) DrawingAnchor(p.index.toDouble(), p.price),
          ],
          labels: [for (final p in points) p.label],
          style: const DrawingStyle(color: Color(0xFF7E57C2)),
        ),
      );
    }
    for (final line in Ta.autoTrendlines(bars)) {
      editor.add(
        TrendLineDrawing(
          id: line.support ? 'support' : 'resistance',
          anchors: [
            DrawingAnchor(line.a.toDouble(), line.pa),
            DrawingAnchor(line.b.toDouble(), line.pb),
          ],
          extendRight: true,
          style: DrawingStyle(
            color: line.support
                ? const Color(0xFF089981)
                : const Color(0xFFF23645),
            lineWidth: 2,
          ),
        ),
      );
    }
    final last = _long.last.close;
    candles.attachPrimitive(
      PriceLevelsPrimitive(
        levels: [
          for (final l
              in Ta.supportResistance(bars, maxLevels: 3) ??
                  const <SupportResistanceLevel>[])
            PriceLevel(
              price: l.price,
              label: '${l.price < last ? 'S' : 'R'} ×${l.strength}',
              color: l.price < last
                  ? const Color(0xFF089981)
                  : const Color(0xFFF23645),
              lineStyle: LineStyle.dotted,
              axisLabel: true,
            ),
        ],
      ),
    );
    final patterns = <CandlePatternMatch>[];
    for (final p in Ta.candlePatterns(bars).reversed) {
      if (p.bullish == null || patterns.length == 3) continue;
      if (patterns.isEmpty || patterns.last.index - p.index >= 6)
        patterns.add(p);
    }
    createSeriesMarkers(candles, [
      for (final p in patterns.reversed)
        SeriesMarker(
          time: times[p.index],
          position: p.bullish!
              ? SeriesMarkerPosition.belowBar
              : SeriesMarkerPosition.aboveBar,
          shape: p.bullish!
              ? SeriesMarkerShape.arrowUp
              : SeriesMarkerShape.arrowDown,
          color: p.bullish! ? const Color(0xFF089981) : const Color(0xFFF23645),
          text: _patternName(p.type),
        ),
    ]);
    createLegend(
      chart,
      LegendOptions(title: '$_name · $_interval · Ta', showOhlc: false),
    );
  }

  static String _patternName(CandlePatternType type) {
    final name = type.name.replaceFirst(RegExp('^(bullish|bearish)'), '');
    return name[0].toUpperCase() +
        name
            .substring(1)
            .replaceAllMapped(
              RegExp('[A-Z]'),
              (m) => ' ${m[0]!.toLowerCase()}',
            );
  }

  void _addSessions(ChartController chart, CandlestickSeriesApi candles) {
    final bars = _taBars;
    final times = [for (final b in _long) b.time];
    final seconds = kIntervalSeconds[_interval] ?? 3600;
    final barsPerDay = math.max(1, 86400 ~/ seconds);
    final barsIntoDay = (_long.last.time.toInt() % 86400) ~/ seconds;
    final from = math.max(0, bars.length - barsPerDay * 3 - barsIntoDay - 1);
    final sessions = Ta.sessionVolumeProfiles(bars.sublist(from), buckets: 20);
    candles.attachPrimitive(
      SessionVolumeProfilePrimitive(
        sessions: [
          for (final s in sessions)
            SessionProfile(
              from: times[from + s.from],
              to: times[from + s.to],
              bins: [
                for (final b in s.profile.buckets)
                  VolumeProfileBin(
                    low: b.priceLow,
                    high: b.priceHigh,
                    volume: b.volume,
                    upVolume: b.upVolume,
                  ),
              ],
            ),
        ],
      ),
    );
    chart.timeScale().setVisibleLogicalRange(
      LogicalRange((from - 1).toDouble(), (_long.length + 2).toDouble()),
    );
    createLegend(
      chart,
      LegendOptions(
        title: '$_name · $_interval · Session volume profile, value area 70%',
      ),
    );
  }

  void _addForecast(ChartController chart, CandlestickSeriesApi candles) {
    final last = _long.last;
    final vol =
        Ta.standardDeviation(_taBars, period: 50).last! / last.close * 0.6;
    const steps = 30;
    candles.attachPrimitive(
      FanPrimitive(
        anchorTime: last.time,
        anchorValue: last.close,
        steps: [
          for (var k = 1; k <= steps; k++)
            () {
              final mid = last.close * (1 + 0.0004 * k);
              final w = last.close * vol * math.sqrt(k.toDouble());
              return FanStep(
                mid: mid,
                ranges: [
                  (mid - 1.28 * w, mid + 1.28 * w),
                  (mid - 1.96 * w, mid + 1.96 * w),
                ],
              );
            }(),
        ],
      ),
    );
    chart.timeScale().applyOptions(
      chart.timeScale().options.copyWith(rightOffset: steps + 2),
    );
    chart.timeScale().setVisibleLogicalRange(
      LogicalRange(
        (_long.length - 90).toDouble(),
        (_long.length + steps + 2).toDouble(),
      ),
    );
    createLegend(
      chart,
      LegendOptions(title: '$_name · $_interval · 30-bar forecast, 80% / 95%'),
    );
  }

  void _addSync(ChartController chart, CandlestickSeriesApi candles) {
    final other = ChartController(
      options: const ChartOptions(
        timeScale: TimeScaleOptions(
          timeVisible: true,
          secondsVisible: false,
          rightOffset: 4,
        ),
      ),
    );
    final h4 = other.addCandlestickSeries(
      CandlestickSeriesOptions(
        borderVisible: false,
        priceFormat: priceFormatFor(selection.asset.symbol),
      ),
    )..setData(resample(_long, const Timeframe.hours(4)));
    other.timeScale().fitContent();
    _chart2 = other;
    createLegend(chart, LegendOptions(title: '$_name · $_interval'));
    createLegend(other, LegendOptions(title: '$_name · 4h (resampled)'));
    _sync = CrosshairSync([(chart, candles), (other, h4)]);
    _pointAt(chart, candles, 50);
  }

  void _addIndicators(ChartController chart, CandlestickSeriesApi candles) {
    chart.addIndicator(Bollinger(), source: candles);
    chart.addIndicator(
      Ema(50, color: const Color(0xFFE91E63)),
      source: candles,
    );
    chart.addIndicator(Rsi(14), source: candles);
    chart.addIndicator(Macd(), source: candles);
    chart.panes()[0].setStretchFactor(2.2);
    createLegend(chart, LegendOptions(title: '$_name · $_interval'));
    _pointAt(chart, candles, 30);
  }

  void _addOrders(ChartController chart, CandlestickSeriesApi candles) {
    final last = _long.last.close;
    final p = pricePrecision(selection.asset.symbol);
    final scale = math.pow(10, p).toDouble();
    double at(double pct) =>
        (last * (1 + pct / 100) * scale).roundToDouble() / scale;
    TradingLines(
        candles,
        onAlert: (alert, price) => debugPrint('Alert ${alert.id} at $price'),
      )
      ..add(
        TradingLine(
          id: 'pos',
          kind: TradingLineKind.position,
          price: at(-0.9),
          quantity: 0.5,
        ),
      )
      ..add(
        TradingLine(
          id: 'tp',
          kind: TradingLineKind.takeProfit,
          price: at(1.6),
          quantity: 0.5,
        ),
      )
      ..add(
        TradingLine(
          id: 'sl',
          kind: TradingLineKind.stopLoss,
          price: at(-2.2),
          quantity: 0.5,
        ),
      )
      ..add(
        TradingLine(
          id: 'buy',
          kind: TradingLineKind.order,
          price: at(-1.6),
          quantity: 0.25,
        ),
      )
      ..add(
        TradingLine(
          id: 'alert',
          kind: TradingLineKind.alert,
          price: at(0.8),
          label: 'Alert ↑',
        ),
      );
    createLegend(chart, LegendOptions(title: '$_name · $_interval'));
  }

  void _addComparisons(ChartController chart) {
    final cmp = _compare;
    if (cmp == null) {
      _loadCompare();
      createLegend(chart, LegendOptions(title: '$_name · $_interval'));
      return;
    }
    for (final (asset, data) in cmp) {
      chart.addComparison(data, title: asset.shortName);
    }
    createLegend(
      chart,
      LegendOptions(
        title:
            '$_name vs ${cmp.map((c) => c.$1.shortName).join(', ')} · $_interval',
      ),
    );
  }

  Future<void> _loadCompare() async {
    if (_loadingCompare) return;
    _loadingCompare = true;
    final myId = _loadId;
    final others = kAssets
        .where((a) => a.symbol != selection.asset.symbol)
        .take(2)
        .toList();
    final results = await Future.wait([
      for (final a in others)
        BiquoteService.fetchCandles(
          symbol: a.symbol,
          interval: _interval,
          limit: 500,
        ),
    ]);
    _loadingCompare = false;
    if (!mounted || myId != _loadId) return;
    setState(() {
      _compare = [
        for (final (i, a) in others.indexed)
          (
            a,
            [
              for (final b in results[i].bars)
                LineData(time: b.time, value: b.close),
            ],
          ),
      ];
      if (_mode == ToolsMode.compare) _build();
    });
  }

  int _extreme(int from, int to, {required bool high}) {
    var best = from;
    for (var i = from; i < to; i++) {
      final better = high
          ? _bars[i].high > _bars[best].high
          : _bars[i].low < _bars[best].low;
      if (better) best = i;
    }
    return best;
  }

  DrawingAnchor _at(int i, {required bool high}) =>
      DrawingAnchor(i.toDouble(), high ? _bars[i].high : _bars[i].low);

  void _addDrawings(ChartController chart) {
    final editor = DrawingEditor(chart);
    final n = _bars.length;
    final low1 = _extreme(n - 54, n - 34, high: false);
    final high1 = _extreme(n - 34, n - 14, high: true);
    final low2 = _extreme(n - 14, n, high: false);
    final peak = _extreme(0, n - 40, high: true);
    final box = _bars.sublist(n - 12, n - 1);
    final boxHigh = box.map((b) => b.high).reduce(math.max);
    final boxLow = box.map((b) => b.low).reduce(math.min);
    const blue = Color(0xFF2962FF);
    editor
      ..add(
        FibRetracementDrawing(
          id: 'fib',
          anchors: [_at(peak, high: true), _at(low1, high: false)],
        ),
      )
      ..add(
        TrendLineDrawing(
          id: 'trend',
          anchors: [_at(low1, high: false), _at(low2, high: false)],
          extendRight: true,
          style: const DrawingStyle(color: blue, lineWidth: 2),
        ),
      )
      ..add(
        RectangleDrawing(
          id: 'range',
          anchors: [
            DrawingAnchor((n - 12).toDouble(), boxHigh),
            DrawingAnchor((n - 2).toDouble(), boxLow),
          ],
          style: const DrawingStyle(
            color: Color(0xFFFF9800),
            fillColor: Color(0x22FF9800),
          ),
        ),
      )
      ..add(
        HorizontalLineDrawing(
          id: 'resistance',
          anchors: [DrawingAnchor((n - 1).toDouble(), _bars[high1].high)],
          label: 'Resistance',
          style: const DrawingStyle(
            color: Color(0xFFF23645),
            lineStyle: LineStyle.dashed,
          ),
        ),
      )
      ..add(
        PathDrawing.elliottImpulse(
          id: 'elliott',
          anchors: [
            for (final (from, to, high) in [
              (0, 4, false),
              (4, 10, true),
              (10, 14, false),
              (14, 22, true),
              (22, 26, false),
              (26, 34, true),
            ])
              _at(_extreme(from, to, high: high), high: high),
          ],
          style: const DrawingStyle(color: Color(0xFF7E57C2)),
        ),
      )
      ..add(
        TextDrawing(
          id: 'note',
          anchors: [
            DrawingAnchor(
              (n - 24).toDouble(),
              _bars[low1].low - (_bars[peak].high - _bars[low1].low) * 0.08,
            ),
          ],
          text: 'Breakout?',
          style: const DrawingStyle(color: Colors.white, fontSize: 12),
          backgroundColor: blue,
        ),
      )
      ..select('trend');
  }

  void _addOverlays(ChartController chart, CandlestickSeriesApi candles) {
    final closes = [for (final b in _bars) b.close];
    final mid = sma(closes, 20);
    final band = <BandPoint>[];
    for (var i = 19; i < _bars.length; i++) {
      final window = closes.sublist(i - 19, i + 1);
      final mean = mid[i]!;
      final sd = math.sqrt(
        window.map((c) => (c - mean) * (c - mean)).reduce((a, b) => a + b) / 20,
      );
      band.add(
        BandPoint(
          time: _bars[i].time,
          upper: mean + 2 * sd,
          lower: mean - 2 * sd,
        ),
      );
    }
    candles.attachPrimitive(
      BandFillPrimitive(
        points: band,
        options: const BandFillOptions(
          fillColor: Color(0x1A2962FF),
          upperLineColor: Color(0xFF2962FF),
          lowerLineColor: Color(0xFF2962FF),
        ),
      ),
    );
    chart
        .addLineSeries(
          const LineSeriesOptions(
            color: Color(0xFFFF9800),
            lineWidth: 1,
            lastValueVisible: false,
            priceLineVisible: false,
            crosshairMarkerVisible: false,
          ),
        )
        .setData([
          for (var i = 0; i < _bars.length; i++)
            if (mid[i] != null) LineData(time: _bars[i].time, value: mid[i]!),
        ]);
    final prev = _bars.sublist(_bars.length - 48, _bars.length - 24);
    final h = prev.map((b) => b.high).reduce(math.max);
    final l = prev.map((b) => b.low).reduce(math.min);
    final p = (h + l + prev.last.close) / 3;
    final from = _bars[_bars.length - 24].time;
    PriceLevel level(double price, String label, Color color) => PriceLevel(
      price: price,
      label: label,
      color: color,
      lineStyle: LineStyle.dashed,
      fromTime: from,
      axisLabel: true,
      id: label,
    );
    candles.attachPrimitive(
      PriceLevelsPrimitive(
        levels: [
          level(2 * p - l, 'R1', const Color(0xFFF23645)),
          level(p, 'P', const Color(0xFF787B86)),
          level(2 * p - h, 'S1', const Color(0xFF089981)),
        ],
      ),
    );
    final lo = _bars.map((b) => b.low).reduce(math.min);
    final hi = _bars.map((b) => b.high).reduce(math.max);
    const binCount = 24;
    final step = (hi - lo) / binCount;
    final volume = List<double>.filled(binCount, 0),
        up = List<double>.filled(binCount, 0);
    final random = math.Random(7);
    final vols = _longVolumes;
    final offset = _long.length - _bars.length;
    for (final (i, b) in _bars.indexed) {
      final bin = ((b.close - lo) / step).floor().clamp(0, binCount - 1);
      final v = vols != null
          ? vols[offset + i]
          : 500 + random.nextDouble() * 1500;
      volume[bin] += v;
      if (b.isUp) up[bin] += v;
    }
    candles.attachPrimitive(
      VolumeProfilePrimitive(
        bins: [
          for (var i = 0; i < binCount; i++)
            VolumeProfileBin(
              low: lo + i * step,
              high: lo + (i + 1) * step,
              volume: volume[i],
              upVolume: up[i],
            ),
        ],
        options: const VolumeProfileOptions(widthFraction: 0.25),
      ),
    );
  }

  @override
  void dispose() {
    selection.removeListener(_load);
    _sync?.dispose();
    _chart2?.dispose();
    _chart?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 2),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final interval in kChartIntervals)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(interval),
                      selected: interval == _interval,
                      onSelected: (_) {
                        if (interval == _interval) return;
                        setState(() {
                          _interval = interval;
                          _long = [];
                          _bars = [];
                          _longVolumes = null;
                          _compare = null;
                        });
                        _load();
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final m in ToolsMode.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      avatar: Icon(m.icon, size: 16),
                      label: Text(m.label),
                      selected: m == _mode,
                      onSelected: (_) => mode = m,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: _chart == null
              ? Center(
                  child: _loading
                      ? const SizedBox.shrink()
                      : const Text('Not enough data for this asset'),
                )
              : SwmChart(key: ValueKey('chart $_gen'), controller: _chart!),
        ),
        if (_chart2 != null) ...[
          const Divider(height: 1),
          Expanded(
            child: SwmChart(
              key: ValueKey('chart2 $_gen'),
              controller: _chart2!,
            ),
          ),
        ],
      ],
    );
  }
}

// ============================================================
// 8. Watchlist tab
// ============================================================
class WatchlistScreen extends StatefulWidget {
  const WatchlistScreen({super.key});
  @override
  State<WatchlistScreen> createState() => _WatchlistScreenState();
}

class _WatchlistScreenState extends State<WatchlistScreen> {
  final Map<String, List<double>> _prices = {};
  final Map<String, double> _last = {};
  Timer? _priceTimer;
  Timer? _sparkTimer;

  @override
  void initState() {
    super.initState();
    selection.addListener(_onSelection);
    _loadSparklines();
    _loadPrices();
    _priceTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _loadPrices(),
    );
    _sparkTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _loadSparklines(),
    );
  }

  void _onSelection() => setState(() {});

  Future<void> _loadSparklines() async {
    await Future.wait([
      for (final a in kAssets)
        BiquoteService.fetchCandles(
          symbol: a.symbol,
          interval: '30m',
          limit: 48,
        ).then((data) {
          if (data.bars.length < 2 || !mounted) return;
          setState(
            () => _prices[a.symbol] = [for (final b in data.bars) b.close],
          );
        }),
    ]);
  }

  Future<void> _loadPrices() async {
    await Future.wait([
      for (final a in kAssets)
        BiquoteService.fetchLatestPrice(a.symbol).then((p) {
          if (p == null || !mounted) return;
          setState(() => _last[a.symbol] = p);
        }),
    ]);
  }

  @override
  void dispose() {
    selection.removeListener(_onSelection);
    _priceTimer?.cancel();
    _sparkTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = selection.asset;
    final selectedIndex = kAssets.indexWhere(
      (a) => a.symbol == selected.symbol,
    );
    final selectedPrice =
        _last[selected.symbol] ?? _prices[selected.symbol]?.last;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        Center(
          child: SwmDonut(
            size: 200,
            innerRadius: 62,
            thickness: 26,
            slices: [
              for (final a in kAssets) SwmDonutSlice(value: 1, color: a.color),
            ],
            selected: selectedIndex,
            onSelect: (i) {
              if (i != null) selection.select(kAssets[i]);
            },
            center: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(selected.symbol, style: theme.textTheme.titleMedium),
                Text(
                  selectedPrice == null
                      ? '---'
                      : selectedPrice.toStringAsFixed(
                          pricePrecision(selected.symbol),
                        ),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final a in kAssets) _row(context, a),
      ],
    );
  }

  Widget _row(BuildContext context, Asset a) {
    final theme = Theme.of(context);
    final prices = _prices[a.symbol];
    final price = _last[a.symbol] ?? prices?.last;
    Widget trailing;
    if (prices == null || price == null) {
      trailing = const Text('---');
    } else {
      final change = (price - prices.first) / prices.first * 100;
      final up = change >= 0;
      final color = up ? kSparklineUpColor : kSparklineDownColor;
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwmSparkline(
            values: prices,
            width: 90,
            height: 32,
            baseline: prices.first,
            curved: true,
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 72,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  price.toStringAsFixed(pricePrecision(a.symbol)),
                  style: theme.textTheme.bodyMedium,
                ),
                Text(
                  '${up ? '+' : ''}${change.toStringAsFixed(2)}%',
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return ListTile(
      selected: a.symbol == selection.asset.symbol,
      selectedTileColor: theme.colorScheme.primary.withValues(alpha: 0.08),
      onTap: () => selection.select(a),
      leading: CircleAvatar(
        radius: 19,
        backgroundColor: a.color.withValues(alpha: 0.14),
        child: ClipOval(
          child: a.quoteImageUrl == null
              ? Image.network(
                  a.imageUrl,
                  width: 36,
                  height: 36,
                  cacheWidth: 72,
                  cacheHeight: 72,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      Icon(a.icon, size: 20, color: a.color),
                )
              : SizedBox(
                  width: 36,
                  height: 36,
                  child: Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      Positioned(
                        left: -2,
                        top: 6,
                        child: ClipOval(
                          child: Image.network(
                            a.imageUrl,
                            width: 25,
                            height: 25,
                            cacheWidth: 50,
                            cacheHeight: 50,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                Icon(a.icon, size: 20, color: a.color),
                          ),
                        ),
                      ),
                      Positioned(
                        right: -2,
                        bottom: 6,
                        child: ClipOval(
                          child: Image.network(
                            a.quoteImageUrl!,
                            width: 25,
                            height: 25,
                            cacheWidth: 50,
                            cacheHeight: 50,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Icon(
                              Icons.attach_money,
                              size: 16,
                              color: a.color,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
      minLeadingWidth: 38,
      title: Text(
        a.symbol,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(a.displayName),
      trailing: trailing,
    );
  }
}
