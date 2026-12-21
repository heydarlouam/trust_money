import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:swm_chart/swm_chart.dart';

import 'package:trust_money/core/app_toast.dart';
import 'package:trust_money/features/trading/biquote_stream.dart';
import 'package:trust_money/features/trading/trading_data.dart';

class ProScreen extends StatefulWidget {
  const ProScreen({super.key});
  @override
  State<ProScreen> createState() => ProScreenState();
}

class ProScreenState extends State<ProScreen> {
  static const _intervals = [
    '1m',
    '5m',
    '15m',
    '30m',
    '1h',
    '4h',
    '1D',
    '1W',
    '1M',
  ];
  late final ProChartController pro = ProChartController(
    symbol: selection.asset.symbol,
    interval: '1h',
    showVolume: false,
  );
  final BiquoteStreamService _stream = BiquoteStreamService();
  StreamSubscription<Map<String, dynamic>>? _tickSub;
  String? _subscribedSymbol;
  String _interval = '1h';
  bool _loading = true;
  bool _isDarkTheme = true;
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    _applyPriceFormat();
    _applyProTheme();
    selection.addListener(_onAssetChanged);
    _connectStream();
    _load(_interval);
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
    final newSymbol = selection.asset.symbol;
    final oldSymbol = _subscribedSymbol;
    if (oldSymbol != null && oldSymbol != newSymbol) {
      _stream.unsubscribe([oldSymbol]);
    }
    _subscribedSymbol = newSymbol;
    _stream.subscribe([newSymbol]);
    pro.symbol = newSymbol;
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
    // هیچ اندیکاتور یا drawing پیش‌فرضی اضافه نمی‌شود.
    // چارت خالی از اندیکاتور و drawing شروع می‌شود.
  }

  Future<void> _connectStream() async {
    try {
      _tickSub?.cancel();
      _tickSub = _stream.tickStream.listen(_onStreamTick);
      await _stream.connect();
      final sym = selection.asset.symbol;
      _subscribedSymbol = sym;
      await _stream.subscribe([sym]);
    } catch (e) {
      // Non-Runflare diagnostic logging disabled.
    }
  }

  void _onStreamTick(Map<String, dynamic> tick) {
    final symbol = tick['symbol'] as String?;
    if (symbol == null || symbol != selection.asset.symbol) return;
    final mid = (tick['mid'] as num?)?.toDouble();
    if (mid == null || mid <= 0) return;
    if (_loading || pro.bars.isEmpty) return;
    final bar = mergeTick(pro.bars.last, mid, _interval);
    if (bar != null) pro.update(bar);
  }

  void _snack(String text) => showTopToast(context, text);

  /// تغییر تم ProScreen بین Dark و Light
  void _toggleTheme() {
    setState(() {
      _isDarkTheme = !_isDarkTheme;
    });
    _applyProTheme();
  }

  /// اعمال تم روی چارت ProScreen
  void _applyProTheme() {
    final dark = _isDarkTheme;
    final bg = dark ? const Color(0xFF131722) : Colors.white;
    final text = dark ? const Color(0xFFD1D4DC) : const Color(0xFF191919);
    final grid = dark ? const Color(0xFF2A2E39) : const Color(0xFFEFF2F5);
    final border = dark ? const Color(0xFF2A2E39) : const Color(0xFFD6DCDE);

    final chart = pro.chart;
    final o = chart.options;
    chart.applyOptions(
      o.copyWith(
        layout: o.layout.copyWith(backgroundColor: bg, textColor: text),
        grid: GridOptions(
          vertLines: GridLineOptions(color: grid),
          horzLines: GridLineOptions(color: grid),
        ),
        rightPriceScale: o.rightPriceScale.copyWith(borderColor: border),
        timeScale: o.timeScale.copyWith(borderColor: border),
      ),
    );
  }

  @override
  void dispose() {
    selection.removeListener(_onAssetChanged);
    _tickSub?.cancel();
    // _stream.dispose(); → حذف شد: سرویس Singleton است و اتصال
    // WebSocket مشترک نباید با dispose شدن یک صفحه قطع شود.
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      SwmProChart(
        controller: pro,
        intervals: _intervals,
        showDrawingToolbar: true,
        onIntervalChanged: _load,
        onSymbolTap: () => _snack('Pick the asset in the Watchlist tab'),
        actions: [
          IconButton(
            tooltip: _isDarkTheme ? 'Light theme' : 'Dark theme',
            icon: Icon(_isDarkTheme ? Icons.light_mode : Icons.dark_mode),
            onPressed: _toggleTheme,
          ),
        ],
      ),
      if (_loading) const Center(child: CircularProgressIndicator()),
    ],
  );
}

// ============================================================
// ۸. ProfilePage (نمایش و ویرایش پروفایل)
// ============================================================
