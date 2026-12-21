import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:trust_money/core/runflare_client.dart';
import 'package:swm_chart/swm_chart.dart';

import 'package:trust_money/core/app_toast.dart';
import 'package:trust_money/core/helpers.dart';
import 'package:trust_money/core/text_formatters.dart';
import 'package:trust_money/core/theme.dart';
import 'package:trust_money/features/trading/biquote_stream.dart';
import 'package:trust_money/features/trading/instrument_utils.dart';
import 'package:trust_money/features/trading/order_model.dart';
import 'package:trust_money/features/trading/trading_data.dart';
import 'package:uuid/uuid.dart';

class TradingScreen extends StatefulWidget {
  const TradingScreen({super.key});
  @override
  State<TradingScreen> createState() => _TradingScreenState();
}

class _TradingScreenState extends State<TradingScreen> {
  static const _up = Color(0xFF26A69A);
  static const _down = Color(0xFFEF5350);
  String _intervalLabel = '5m';

  late final ChartController _chart;
  late SeriesApi _main;

  final List<CandlestickData> _bars = [];
  bool _loading = true;
  int _loadId = 0;
  bool _loadingHistory = false;
  bool _noMoreHistory = false;
  MainType _type = MainType.candles;
  PriceScaleMode _mode = PriceScaleMode.normal;
  bool? _dark;
  double? _balance;
  bool _liquidated = false;
  bool _submitting = false;
  late final TextEditingController _sizeCtrl;
  // آخرین متن حجم به تفکیک نماد — برای برگرداندن بعد از تغییر نماد.
  final Map<String, String> _rememberedSizes = {};
  // جلوگیری از درخواست تکراری بارگذاری مشخصات نمادها (حداکثر یک بار).
  bool _instrumentSpecsLoaded = false;
  final _priceCtrl = TextEditingController(text: '0.00');
  final _tpCtrl = TextEditingController(text: '0.00');
  final _slCtrl = TextEditingController(text: '0.00');
  String _orderType = 'market';
  bool _showOrderPanel = false;
  final Map<String, double?> _livePrices = {};
  final Map<String, String> _marketStates = {};
  // آخرین زمان دریافت tick به تفکیک نماد — برای گیت «قیمت تازه»
  final Map<String, DateTime> _lastTickAt = {};
  final BiquoteStreamService _stream = BiquoteStreamService();
  StreamSubscription<Map<String, dynamic>>? _tickSub;
  String? _subscribedSymbol;
  List<OrderModel> _myOrders = [];
  final List<PriceLineApi> _priceLines = []; // خطوطی که باید پاک شوند
  TradingLines? _openTradeLines;
  TradeHistoryOverlay? _tradeHistoryOverlay;
  final Map<String, double> _contractSizes = {
    'BTCUSD': 1,
    'ETHUSD': 1,
    'UKOIL': 1000,
    'US30': 1,
    'USOIL': 1000,
    'XAGUSD': 5000,
    'XAUUSD': 100,
  };
  final Set<String> _historyCandleExpansionAttempted = {};
  // اشتراک realtime روی جدول profiles برای به‌روزرسانی لحظه‌ای موجودی
  RealtimeChannel? _profileChannel;
  RealtimeChannel? _ordersRealtimeChannel;
  Timer? _ordersRefreshTimer;
  StreamSubscription<AuthState>? _authSub;
  bool _hasAuthedLoads = false;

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
    _chart.subscribeCrosshairMove(_onCrosshairMove);
    _chart.timeScale().subscribeVisibleLogicalRangeChange(_onRangeChange);
    _sizeCtrl = TextEditingController(
      text: _defaultSizeText(selection.asset.symbol),
    );
    _loadInstrumentSpecsFromSupabase();
    selection.addListener(_onAssetChanged);
    _connectStream();
    _startAuthedLoads();
    _startOrdersRefresh();
    _load();
    if (runflare.auth.currentSession != null) {
      _loadOrdersForChart().then((_) {
        if (mounted) _renderOrdersOnChart();
      });
    }
  }

  /// پیش‌فرض معتبر حجم برای نماد (min_size با دقت گام همان نماد).
  String _defaultSizeText(String symbol) {
    final spec = instrumentSpecFor(symbol);
    if (spec == null) return '0.00';
    return sizeText(spec.minSize, spec.stepSize);
  }

  /// بارگذاری min_size / step_size از جدول `instruments` در Supabase.
  ///
  /// - فقط بعد از احراز هویت اجرا می‌شود؛ قبل از ورود هیچ درخواستی ارسال
  ///   نمی‌شود و پس از ورود توسط `_startAuthedLoads` اجرا می‌شود.
  /// - حداکثر یک بار در هر اجرای برنامه اجرا می‌شود (جلوگیری از درخواست
  ///   تکراری).
  /// - در صورت خطا یا عدم دسترسی خواندن، مقادیر ثابت تأییدشده
  ///   (kInstrumentSpecs) به‌عنوان fallback حفظ می‌شوند.
  /// - پس از بارگذاری موفق، حجم فعلی نماد انتخاب‌شده دوباره با مشخصات تازه
  ///   اعتبارسنجی می‌شود و اگر معتبر نبود به min_size همان نماد برمی‌گردد.
  Future<void> _loadInstrumentSpecsFromSupabase() async {
    if (_instrumentSpecsLoaded) return;
    if (runflare.auth.currentSession == null) return;
    _instrumentSpecsLoaded = true;
    try {
      final res = await runflare
          .from('instruments')
          .select('symbol, min_size, max_size, step_size, contract_size');
      final specs = <String, InstrumentSpec>{};
      for (final row in res as List) {
        final map = row as Map;
        final sym = map['symbol'] as String?;
        final minSize = parseApiDouble(map['min_size']);
        final maxSize = parseApiDouble(map['max_size']);
        final stepSize = parseApiDouble(map['step_size']);
        final contractSize = parseApiDouble(map['contract_size']);
        if (sym != null &&
            minSize != null &&
            maxSize != null &&
            stepSize != null &&
            minSize > 0 &&
            maxSize > 0 &&
            maxSize >= minSize &&
            stepSize > 0) {
          specs[sym] = InstrumentSpec(
            minSize: minSize,
            maxSize: maxSize,
            stepSize: stepSize,
          );
          if (contractSize != null && contractSize > 0) {
            _contractSizes[sym] = contractSize;
          }
        }
      }
      if (specs.isNotEmpty) {
        applyRuntimeInstrumentSpecs(specs);
        // اعتبارسنجی مجدد حجم فعلی با مشخصات تازه بارگذاری‌شده.
        final curSymbol = selection.asset.symbol;
        final curSpec = instrumentSpecFor(curSymbol);
        if (curSpec != null) {
          final lots = double.tryParse(_sizeCtrl.text);
          if (lots == null || !isValidSize(lots, curSpec)) {
            _sizeCtrl.text = sizeText(curSpec.minSize, curSpec.stepSize);
            if (mounted) setState(() {});
          }
        }
      }
    } catch (e) {
      // Runflare request failures are logged centrally by RunflareClient.
    }
  }

  /// بارگذاری‌های وابسته به حساب کاربری. اگر هنوز وارد نشده باشیم، منتظر
  /// رویداد ورود می‌مانیم تا بلافاصله بعد از ورود اجرا شوند (و قبل از ورود
  /// هیچ درخواستی به Supabase ارسال نمی‌شود).
  void _startAuthedLoads() {
    _hasAuthedLoads = runflare.auth.currentSession != null;
    _authSub?.cancel();
    _authSub = runflare.auth.onAuthStateChange.listen((auth) {
      final hasSession = auth.session != null;
      if (hasSession == _hasAuthedLoads) return;
      _hasAuthedLoads = hasSession;
      if (!hasSession) {
        final channel = _profileChannel;
        final ordersChannel = _ordersRealtimeChannel;
        _profileChannel = null;
        _ordersRealtimeChannel = null;
        if (channel != null) unawaited(runflare.removeChannel(channel));
        if (ordersChannel != null) unawaited(runflare.removeChannel(ordersChannel));
        _balance = null;
        _liquidated = false;
        _myOrders = [];
        if (mounted) setState(() {});
        return;
      }
      if (!mounted) return;
      _loadInstrumentSpecsFromSupabase();
      _loadBalance();
      _setupProfileRealtime();
      _setupOrdersRealtime();
      _loadOrdersForChart().then((_) {
        if (mounted) _renderOrdersOnChart();
      });
    });
    if (!_hasAuthedLoads) return;
    _loadBalance();
    _setupProfileRealtime();
    _setupOrdersRealtime();
  }

  Future<void> _loadBalance() async {
    if (runflare.auth.currentSession == null) return;
    final user = runflare.auth.currentUser;
    if (user == null) return;
    try {
      final data = await runflare
          .from('profiles')
          .select('balance, liquidated')
          .eq('id', user.id)
          .single();
      if (mounted) {
        setState(() {
          _balance = parseApiDouble(data['balance']);
          _liquidated = data['liquidated'] == true;
        });
      }
    } catch (_) {}
  }

  /// اشتراک realtime روی ردیف profile کاربر — هر تغییر balance/liquidated
  /// بلافاصله در UI منعکس می‌شود (جایگزین تکیه صرف به polling).
  void _setupProfileRealtime() {
    final user = runflare.auth.currentUser;
    if (user == null) return;
    final previous = _profileChannel;
    if (previous != null) unawaited(runflare.removeChannel(previous));
    _profileChannel = runflare
        .channel('profile-balance-${user.id}')
        .onTableChanges(
          event: RealtimeEvent.update,
          schema: 'public',
          table: 'profiles',
          filter: RealtimeFilter(
            type: RealtimeFilterType.eq,
            column: 'id',
            value: user.id,
          ),
          callback: (payload) {
            if (!mounted) return;
            setState(() {
              final row = payload.newRecord;
              final bal = parseApiDouble(row['balance']);
              if (bal != null) _balance = bal;
              _liquidated = row['liquidated'] == true || _liquidated;
            });
          },
        )
        .subscribe();
  }

  void _setupOrdersRealtime() {
    final user = runflare.auth.currentUser;
    if (user == null) return;
    final previous = _ordersRealtimeChannel;
    if (previous != null) unawaited(runflare.removeChannel(previous));
    _ordersRealtimeChannel = runflare
        .channel('trading-orders-${user.id}')
        .onTableChanges(
          event: RealtimeEvent.all,
          schema: 'public',
          table: 'orders',
          filter: RealtimeFilter(
            type: RealtimeFilterType.eq,
            column: 'user_id',
            value: user.id,
          ),
          callback: (_) async {
            await _loadOrdersForChart();
            if (mounted) _renderOrdersOnChart();
          },
        )
        .subscribe();
  }

  // پردازش سفارش‌های pending (fill/TP-SL/liquidation) صرفاً در موتور C#
  // انجام می‌شود؛ Flutter دیگر process_pending_orders را صدا نمی‌زند.

  static const Duration _maxTickAge = Duration(seconds: 5);

  /// قیمت تنها زمانی «زنده» محسوب می‌شود که اخیراً tick دریافت شده باشد؛
  /// در غیر این صورت ممکن است quote قدیمی به‌عنوان لحظه‌ای نمایش داده شود.
  bool _isFresh(String symbol) {
    final t = _lastTickAt[symbol];
    return t != null && DateTime.now().difference(t) < _maxTickAge;
  }

  bool _canTrade(String symbol) {
    // بدون ورود به حساب، معامله مجاز نیست
    if (runflare.auth.currentSession == null) return false;
    if (_marketStates[symbol] == 'closed') return false;
    // بدون tick زنده و تازه، قیمتی برای ارسال به RPC وجود ندارد.
    if (!_isFresh(symbol)) return false;
    return _livePrices[symbol] != null;
  }

  /// اجرای سفارش با قفل موقت دکمه‌ها؛ تا پایان ثبت سفارش (موفقیت یا خطا)
  /// دکمه Buy/Sell غیرفعال می‌مانند.
  Future<void> _runPlaceOrder(String side) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await _placeOrder(side);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<bool> _placeOrder(
    String side, {
    double? size,
    String orderType = 'market',
    double? price,
    double? takeProfit,
    double? stopLoss,
  }) async {
    if (!_canTrade(selection.asset.symbol)) {
      showTopToast(
        context,
        'Market is closed or price is stale for this symbol',
        info: true,
      );
      return false;
    }
    if (_liquidated) {
      showTopToast(context, 'Account is liquidated. Trading is disabled.');
      return false;
    }
    if (_bars.isEmpty) return false;
    final lots = size ?? double.tryParse(_sizeCtrl.text);
    if (lots == null || lots <= 0) {
      showTopToast(context, 'Enter a valid size');
      return false;
    }
    // اعتبارسنجی اولیه حجم مطابق مشخصات نماد (min_size / step_size)؛
    // اعتبارسنجی نهایی همچنان با RPC place_order است.
    final spec = instrumentSpecFor(selection.asset.symbol);
    if (spec == null) {
      showTopToast(context, 'Unknown symbol. Cannot place order.', info: true);
      return false;
    }
    if (!isValidSize(lots, spec)) {
      showTopToast(
        context,
        'Size must be between ${spec.minSize} and ${spec.maxSize} and a '
        'multiple of ${spec.stepSize}',
        info: true,
      );
      return false;
    }
    if (orderType != 'market') {
      final p = price;
      if (p == null || p <= 0) {
        showTopToast(context, 'Enter a valid price');
        return false;
      }
    }
    // Unique client-supplied id makes the RPC idempotent (retry-safe).
    final clientRequestId = Uuid().v4();
    final params = {
      'p_symbol': selection.asset.symbol,
      'p_side': side,
      'p_size': lots,
      'p_leverage': kDefaultLeverage,
      'p_order_type': orderType,
      'p_pending_price': orderType == 'market' ? null : price,
      'p_take_profit': (takeProfit == null || takeProfit <= 0)
          ? null
          : takeProfit,
      'p_stop_loss': (stopLoss == null || stopLoss <= 0) ? null : stopLoss,
      'p_client_request_id': clientRequestId,
    };
    try {
      dynamic res;
      try {
        res = await runflare.rpc('place_order', params: params);
      } on RunflareApiException catch (e) {
        // Market prices come from the Python engine; if none are ready yet,
        // wait briefly and retry once (idempotent via client_request_id).
        // SQL raises 'Missing, invalid or stale quote for <symbol>'; older
        // deployments used 'No market price'. Retry once for both.
        if (!e.message.contains('No market price') &&
            !e.message.contains('Missing, invalid or stale quote')) {
          rethrow;
        }
        await Future.delayed(const Duration(milliseconds: 900));
        res = await runflare.rpc('place_order', params: params);
      }
      // place_order returns the created order row; rejected rows carry the
      // reason in reject_reason instead of throwing an exception.
      if (res is Map) {
        final status = res['status'] as String?;
        if (status == 'rejected') {
          final reason = res['reject_reason'] as String?;
          final msg = switch (reason) {
            'insufficient_margin' =>
              'Insufficient margin. Reduce your position size.',
            'insufficient_commission' => 'Insufficient balance for commission.',
            _ => 'Order rejected${reason != null ? ': $reason' : ''}',
          };
          if (mounted) showTopToast(context, msg);
          return false;
        }
      }
      if (mounted) {
        showTopToast(context, 'Order placed successfully', ok: true);
      }
      // Refresh immediately so the newly opened position is visible on the
      // Trading chart even when the realtime transport has not emitted yet.
      await _loadOrdersForChart();
      if (mounted) _renderOrdersOnChart();
      return true;
    } catch (e) {
      if (mounted) showTopToast(context, orderErrorMessage(e));
      return false;
    }
  }

  String symbolDisplayName(String symbol) {
    const map = {
      'XAUUSD': 'GOLD',
      'XAGUSD': 'SILVER',
      'BTCUSD': 'BITCOIN',
      'ETHUSD': 'ETHEREUM',
      'EURUSD': 'EUR/USD',
      'GBPUSD': 'GBP/USD',
      'UKOIL': 'BRENT OIL',
      'USOIL': 'WTI OIL',
      'US30': 'DOW JONES',
    };
    return map[symbol] ?? symbol;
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

  void _pushAll() {
    _setMainData();
    if (_type == MainType.baseline && _bars.isNotEmpty) {
      final o = (_main as BaselineSeriesApi).options;
      (_main as BaselineSeriesApi).applyOptions(
        o.copyWith(baseValue: _bars[_bars.length ~/ 2].close),
      );
    }
  }

  Future<void> _load() async {
    final myId = ++_loadId;
    setState(() => _loading = true);
    final data = await BiquoteService.fetchCandles(
      symbol: selection.asset.symbol,
      interval: _intervalLabel,
      limit: 500,
    );
    if (!mounted || myId != _loadId) return;
    _bars
      ..clear()
      ..addAll(data.bars);
    _noMoreHistory = false;
    _pushAll();
    _chart.timeScale().scrollToRealTime();
    await _ensureHistoryCandlesLoaded();
    _renderOrdersOnChart();
    setState(() => _loading = false);
  }

  void _onAssetChanged() {
    final newSymbol = selection.asset.symbol;
    final oldSymbol = _subscribedSymbol;
    if (oldSymbol != null && oldSymbol != newSymbol) {
      _stream.unsubscribe([oldSymbol]);
    }
    _subscribedSymbol = newSymbol;
    // حجم فعلی را برای نماد قبلی به خاطر می‌سپاریم و برای نماد جدید مقدار
    // معتبر (به‌خاطر سپرده‌شده یا پیش‌فرض min_size) برمی‌گردانیم تا هرگز
    // حجم نامعتبر برای نماد جدید ارسال نشود.
    if (oldSymbol != null && oldSymbol != newSymbol) {
      final prevText = _sizeCtrl.text.trim();
      if (prevText.isNotEmpty) _rememberedSizes[oldSymbol] = prevText;
    }
    final spec = instrumentSpecFor(newSymbol);
    final remembered = _rememberedSizes[newSymbol];
    if (remembered != null && spec != null) {
      // قبل از بازیابی، حجم ذخیره‌شده با مشخصات نماد جدید اعتبارسنجی
      // می‌شود؛ نامعتبر بودن منجر به گرد کردن بی‌صدای حجم نمی‌شود و به
      // جای آن min_size همان نماد قرار می‌گیرد.
      final rememberedLots = double.tryParse(remembered);
      if (rememberedLots != null && isValidSize(rememberedLots, spec)) {
        _sizeCtrl.text = remembered.trim();
      } else {
        _sizeCtrl.text = sizeText(spec.minSize, spec.stepSize);
      }
    } else if (spec != null) {
      _sizeCtrl.text = sizeText(spec.minSize, spec.stepSize);
    } else {
      _sizeCtrl.text = '0.00';
    }
    _stream.subscribe([newSymbol]);
    _disposeChartTradeOverlays();
    _chart.removeSeries(_main);
    _main = _createMain(_type);
    _bars.clear();
    _hoveredTime = null;
    _load();
    _loadOrdersForChart().then((_) {
      if (mounted) _renderOrdersOnChart();
    });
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
      // Market stream diagnostics are intentionally quiet during API testing.
    }
  }

  void _onStreamTick(Map<String, dynamic> tick) {
    final symbol = tick['symbol'] as String?;
    if (symbol == null || symbol != selection.asset.symbol) return;

    final state = tick['marketState'] as String?;
    if (state != null) {
      _marketStates[symbol] = state;
    } else if (tick['stale'] == true) {
      _marketStates[symbol] = 'closed';
    }

    final mid =
        parseApiDouble(tick['mid']) ??
        ((parseApiDouble(tick['bid']) ?? 0) +
                (parseApiDouble(tick['ask']) ?? 0)) /
            2;
    if (mid <= 0) return;

    _lastTickAt[symbol] = DateTime.now();
    _livePrices[symbol] = mid;
    _applyTickToChart(mid);
  }

  void _applyTickToChart(double price) {
    if (_bars.isEmpty || _loading) return;

    final last = _bars.last;
    final bar = mergeTick(last, price, _intervalLabel);
    if (bar == null) return;
    final newBar = bar.time != last.time;
    if (newBar) {
      _bars.add(bar);
    } else {
      _bars[_bars.length - 1] = bar;
    }
    _updateMain(bar);
    if (_hoveredTime == null && mounted) setState(() {});
  }

  /// Keep chart trade markers in sync when a position is closed from another tab.
  /// This is a client-side refresh only; it does not change the API or backend.
  void _startOrdersRefresh() {
    _ordersRefreshTimer?.cancel();
    _ordersRefreshTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
      if (!mounted || runflare.auth.currentSession == null || _loading) return;
      await _loadOrdersForChart();
      if (mounted) _renderOrdersOnChart();
    });
  }

  /// بارگذاری سفارش‌های کاربر برای نمایش روی چارت
  Future<void> _loadOrdersForChart() async {
    if (runflare.auth.currentSession == null) return;
    final user = runflare.auth.currentUser;
    if (user == null) return;
    try {
      final res = await runflare.rpc('get_orders', params: {'p_status': null});
      if (!mounted) return;
      final rawOrders = res as List;
      final parsedOrders = rawOrders
          .map((e) => OrderModel.fromJson(e as Map<String, dynamic>))
          .toList();
      final closedOrders = parsedOrders.where((o) => o.status == 'closed').toList();
      debugPrint(
        '[TRADE_HISTORY][LOAD] symbol=${selection.asset.symbol} '
        'rawCount=${rawOrders.length} parsedCount=${parsedOrders.length} '
        'closedCount=${closedOrders.length}',
      );
      for (final o in closedOrders.take(30)) {
        debugPrint(
          '[TRADE_HISTORY][ORDER] id=${o.id} symbol=${o.symbol} side=${o.side} '
          'status=${o.status} entry=${o.entryPrice} exit=${o.exitPrice} '
          'opened=${o.openedAt?.toIso8601String()} '
          'created=${o.createdAt?.toIso8601String()} '
          'closed=${o.closedAt?.toIso8601String()} pnl=${o.pnl}',
        );
      }
      setState(() => _myOrders = parsedOrders);
      await _ensureHistoryCandlesLoaded();
    } catch (e) {
      // Runflare request failures are logged centrally by RunflareClient.
    }
  }

  /// Load older candles when closed trades predate the initial 500-bar window.
  /// This keeps historical entry/exit markers anchored to real candles rather
  /// than dropping them because their timestamps are outside the loaded data.
  Future<void> _ensureHistoryCandlesLoaded() async {
    if (_bars.isEmpty) return;
    final symbol = selection.asset.symbol;
    final history = _myOrders.where(
      (o) =>
          o.symbol == symbol &&
          o.status == 'closed' &&
          (o.openedAt ?? o.createdAt) != null,
    );
    if (history.isEmpty) return;
    final oldestEntry = history
        .map(
          (o) => (o.openedAt ?? o.createdAt)!
              .toUtc()
              .millisecondsSinceEpoch ~/
              1000,
        )
        .reduce((a, b) => a < b ? a : b);
    if (oldestEntry >= _bars.first.time.toInt()) return;

    final key = '$symbol|$_intervalLabel';
    if (!_historyCandleExpansionAttempted.add(key)) return;

    try {
      final data = await BiquoteService.fetchCandles(
        symbol: symbol,
        interval: _intervalLabel,
        limit: 5000,
      );
      if (!mounted || symbol != selection.asset.symbol || data.bars.isEmpty) {
        return;
      }
      if (data.bars.first.time >= _bars.first.time) return;
      _bars
        ..clear()
        ..addAll(data.bars);
      _pushAll();
      _renderOrdersOnChart();
    } catch (_) {
      // Keep the existing chart usable if the extended candle request fails.
    }
  }

  /// رسم خطوط ورود، سود/زیان و نقاط تاریخچه روی نمودار.
  void _renderOrdersOnChart() {
    for (final line in _priceLines) {
      try {
        _main.removePriceLine(line);
      } catch (_) {}
    }
    _priceLines.clear();

    if (_bars.isEmpty) {
      _openTradeLines?.clear();
      _tradeHistoryOverlay?.setSegments(const []);
      return;
    }

    final symbol = selection.asset.symbol;
    final chartFirstTime = _bars.first.time.toInt();
    final chartLastTime = _bars.last.time.toInt();
    debugPrint(
      '[TRADE_HISTORY][CHART] symbol=$symbol bars=${_bars.length} '
      'range=${DateTime.fromMillisecondsSinceEpoch(chartFirstTime * 1000, isUtc: true).toIso8601String()}'
      '..${DateTime.fromMillisecondsSinceEpoch(chartLastTime * 1000, isUtc: true).toIso8601String()} '
      'orders=${_myOrders.length}',
    );
    final symbolOrders = _myOrders.where((o) => o.symbol.toUpperCase() == symbol.toUpperCase()).toList();
    debugPrint(
      '[TRADE_HISTORY][FILTER] selected=$symbol matchingSymbol=${symbolOrders.length} '
      'closed=${symbolOrders.where((o) => o.status == 'closed').length} '
      'open=${symbolOrders.where((o) => o.status == 'open').length}',
    );
    final openOrders = _myOrders
        .where((o) => o.symbol == symbol && o.status == 'open')
        .toList();

    // برچسب P/L در سمت چپ؛ مقدار حجم در محاسبه لحاظ می‌شود اما نمایش داده نمی‌شود.
    _openTradeLines ??= TradingLines(
      _main,
      showAxisLabels: false,
      formatQuantity: (_) => '',
      formatPnl: (pnl) =>
          '${pnl >= 0 ? '+' : '−'}${pnl.abs().toStringAsFixed(2)}',
    );
    _openTradeLines!.clear();

    for (final o in openOrders) {
      final isBuy = o.side == 'buy';
      final mainColor = isBuy ? _up : _down;

      if (o.entryPrice != null) {
        _priceLines.add(
          _main.createPriceLine(
            PriceLineOptions(
              price: o.entryPrice!,
              color: mainColor,
              lineWidth: 2,
              lineStyle: LineStyle.solid,
              axisLabelVisible: true,
              title: '${isBuy ? "BUY" : "SELL"} ${formatSizeFor(o.symbol, o.size)}',
            ),
          ),
        );

        final contractSize = _contractSizes[o.symbol];
        if (contractSize != null && contractSize > 0) {
          _openTradeLines!.add(
            TradingLine(
              id: 'position-${o.id}',
              price: o.entryPrice!,
              kind: TradingLineKind.position,
              quantity: o.size * contractSize,
              side: isBuy ? TradeSide.buy : TradeSide.sell,
              color: mainColor,
              label: 'P/L',
              draggable: false,
            ),
          );
        }
      }

      if (o.stopLoss != null) {
        _priceLines.add(
          _main.createPriceLine(
            PriceLineOptions(
              price: o.stopLoss!,
              color: _down,
              lineWidth: 1,
              lineStyle: LineStyle.dashed,
              axisLabelVisible: true,
              title: 'SL',
            ),
          ),
        );
      }

      if (o.takeProfit != null) {
        _priceLines.add(
          _main.createPriceLine(
            PriceLineOptions(
              price: o.takeProfit!,
              color: _up,
              lineWidth: 1,
              lineStyle: LineStyle.dashed,
              axisLabelVisible: true,
              title: 'TP',
            ),
          ),
        );
      }
    }

    // نقاط ورود/خروج و اتصال خط‌چین برای معاملات بسته‌شده.
    final segments = <TradeHistorySegment>[];
    for (final o in symbolOrders) {
      final entryPrice = o.entryPrice;
      // برای closed فقط زمان اجرای واقعی ورود معتبر است؛ created_at ممکن است
      // زمان ثبت سفارش pending باشد. برای open، fallback حفظ می‌شود.
      final isOpen = o.status == 'open';
      final openedAt = o.openedAt ?? (isOpen ? o.createdAt : null);
      if (entryPrice == null || openedAt == null) {
        debugPrint(
          '[TRADE_HISTORY][SKIP] id=${o.id} reason=missing_entry '
          'entryPrice=$entryPrice openedAt=$openedAt status=${o.status}',
        );
        continue;
      }

      final entryTimestamp = openedAt.toUtc().millisecondsSinceEpoch ~/ 1000;
      final isBuy = o.side == 'buy';
      final exitPrice = o.exitPrice;
      final closedAt = o.closedAt;
      final exitTimestamp =
          closedAt == null ? null : closedAt.toUtc().millisecondsSinceEpoch ~/ 1000;

      // Closed trades are drawn only when their lifetime intersects the
      // currently loaded candle window. Open positions may sit beyond the
      // latest candle while the feed is between candle updates.
      if (!isOpen && (exitPrice == null || exitTimestamp == null)) {
        debugPrint(
          '[TRADE_HISTORY][SKIP] id=${o.id} reason=missing_exit '
          'exitPrice=$exitPrice closedAt=$closedAt',
        );
        continue;
      }
      if (!isOpen &&
          exitTimestamp != null &&
          (exitTimestamp < chartFirstTime || entryTimestamp > chartLastTime)) {
        debugPrint(
          '[TRADE_HISTORY][OUT_OF_RANGE] id=${o.id} '
          'entryTs=$entryTimestamp exitTs=$exitTimestamp '
          'chartFirst=$chartFirstTime chartLast=$chartLastTime',
        );
        continue;
      }
      final entryTime = _nearestBarTime(entryTimestamp, chartFirstTime, chartLastTime);
      if (entryTime == null) {
        debugPrint('[TRADE_HISTORY][OUT_OF_RANGE] id=${o.id} role=entry entryTs=$entryTimestamp');
        continue;
      }

      if (!isOpen && exitPrice != null && exitTimestamp != null) {
        final exitTime = _nearestBarTime(exitTimestamp, chartFirstTime, chartLastTime);
        if (exitTime != null) {
          segments.add(
            TradeHistorySegment(
              entryTime: entryTime,
              entryPrice: entryPrice,
              exitTime: exitTime,
              exitPrice: exitPrice,
              color: (o.pnl ?? 0) >= 0 ? _up : _down,
            ),
          );
          debugPrint(
            '[TRADE_HISTORY][SEGMENT] id=${o.id} '
            'entry=(${entryTime},$entryPrice) exit=(${exitTime},$exitPrice)',
          );
        }
      } else if (isOpen) {
        segments.add(
          TradeHistorySegment(
            entryTime: entryTime,
            entryPrice: entryPrice,
            color: isBuy ? _up : _down,
          ),
        );
      }
    }

    _tradeHistoryOverlay ??= TradeHistoryOverlay();
    // Attach first so setSegments() requests a repaint through the chart host.
    if (!_tradeHistoryOverlay!.isAttached) {
      _main.attachPrimitive(_tradeHistoryOverlay!);
    }
    debugPrint(
      '[TRADE_HISTORY][OVERLAY] symbol=$symbol segments=${segments.length} '
      'attached=${_tradeHistoryOverlay!.isAttached}',
    );
    _tradeHistoryOverlay!.setSegments(segments);
  }

  void _disposeChartTradeOverlays() {
    _openTradeLines?.dispose();
    _openTradeLines = null;
    final overlay = _tradeHistoryOverlay;
    if (overlay != null) {
      _main.detachPrimitive(overlay);
      _tradeHistoryOverlay = null;
    }
  }

  /// نزدیک‌ترین زمان کندل به timestamp داده‌شده
  int? _nearestBarTime(int ts, int firstTime, int lastTime) {
    if (_bars.isEmpty) return null;
    // Never relocate a historical event onto an unrelated edge candle.
    if (ts < firstTime || ts > lastTime) return null;
    // نزدیک‌ترین کندل
    int closest = _bars.first.time.toInt();
    int minDiff = (closest - ts).abs();
    for (final b in _bars) {
      final t = b.time.toInt();
      final d = (t - ts).abs();
      if (d < minDiff) {
        minDiff = d;
        closest = t;
      }
    }
    return closest;
  }

  void _onRangeChange(LogicalRange? range) {
    if (range == null ||
        _loadingHistory ||
        _noMoreHistory ||
        _loading ||
        _bars.isEmpty) {
      return;
    }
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
      interval: _intervalLabel,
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
      _pushAll();
    });
  }

  void _onCrosshairMove(ChartEventParams p) =>
      setState(() => _hoveredTime = p.time);

  void _switchType(MainType type) {
    if (type == _type) return;
    _disposeChartTradeOverlays();
    _chart.removeSeries(_main);
    setState(() => _type = type);
    _main = _createMain(type);
    _pushAll();
    _renderOrdersOnChart();
  }

  /// تغییر تایم‌فریم و بارگذاری مجدد کندل‌ها
  Future<void> _changeInterval(String newInterval) async {
    if (newInterval == _intervalLabel) return;
    setState(() => _intervalLabel = newInterval);
    await _load();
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
    _tickSub?.cancel();
    _authSub?.cancel();
    _ordersRefreshTimer?.cancel();
    _ordersRefreshTimer = null;
    final profileChannel = _profileChannel;
    final ordersChannel = _ordersRealtimeChannel;
    _profileChannel = null;
    _ordersRealtimeChannel = null;
    if (profileChannel != null) unawaited(runflare.removeChannel(profileChannel));
    if (ordersChannel != null) unawaited(runflare.removeChannel(ordersChannel));
    // _stream.dispose(); → حذف شد: سرویس Singleton است و اتصال
    // WebSocket مشترک نباید با dispose شدن یک صفحه قطع شود.
    _disposeChartTradeOverlays();
    _chart.dispose();
    _sizeCtrl.dispose();
    _priceCtrl.dispose();
    _tpCtrl.dispose();
    _slCtrl.dispose();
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
    final color = (bar?.isUp ?? true) ? _up : _down;
    final dark = _dark ?? false;
    final precision = pricePrecision(selection.asset.symbol);

    final bg = _chart.options.layout.backgroundColor;

    Widget chartBody() => Stack(
      children: [
        SwmChart(controller: _chart),
        if (_loading) const Center(child: CircularProgressIndicator()),
      ],
    );

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, cons) {
            final header = _buildTrendoHeader(
              context,
              bar,
              color,
              precision,
              dark,
            );
            final tradeBar = _showOrderPanel
                ? _buildOrderPanel(context, precision)
                : _buildTradeBar(context, precision);
            return Column(
              children: [
                header,
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: chartBody(),
                  ),
                ),
                tradeBar,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTrendoHeader(
    BuildContext context,
    CandlestickData? bar,
    Color color,
    int precision,
    bool dark,
  ) {
    final asset = selection.asset;
    final textColor = _chart.options.layout.textColor;
    // final divider = Theme.of(context).dividerColor;
    return Container(
      decoration: BoxDecoration(
        color: _chart.options.layout.backgroundColor,
        //border: Border(bottom: BorderSide(color: divider)),
      ),
      child: SizedBox(
        height: 46,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(right: 10),
          child: Row(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.candlestick_chart,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        asset.symbol,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        asset.displayName,
                        style: TextStyle(
                          fontSize: 12,
                          color: textColor.withValues(alpha: 0.7),
                        ),
                      ),
                      const SizedBox(width: 8),
                      PopupMenuButton<String>(
                        tooltip: 'Timeframe',
                        initialValue: _intervalLabel,
                        onSelected: _changeInterval,
                        itemBuilder: (_) => [
                          for (final i in const [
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
                          ])
                            PopupMenuItem(value: i, child: Text(i)),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: textColor.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _intervalLabel,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: textColor,
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.arrow_drop_down,
                                size: 14,
                                color: textColor,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      _Legend('O', bar?.open ?? 0, color, precision),
                      const SizedBox(width: 10),
                      _Legend('H', bar?.high ?? 0, color, precision),
                      const SizedBox(width: 10),
                      _Legend('L', bar?.low ?? 0, color, precision),
                      const SizedBox(width: 10),
                      _Legend('C', bar?.close ?? 0, color, precision),
                    ],
                  ),
                ],
              ),
              IconButton(
                tooltip: 'New Order',
                icon: Icon(
                  _showOrderPanel ? Icons.close : Icons.add_circle_outline,
                  size: 20,
                  color: textColor,
                ),
                onPressed: () =>
                    setState(() => _showOrderPanel = !_showOrderPanel),
              ),
              PopupMenuButton<PriceScaleMode>(
                tooltip: 'Price scale mode',
                icon: Icon(Icons.straighten, size: 20, color: textColor),
                initialValue: _mode,
                onSelected: _switchMode,
                itemBuilder: (_) => [
                  for (final m in PriceScaleMode.values)
                    PopupMenuItem(value: m, child: Text(m.name)),
                ],
              ),
              IconButton(
                tooltip: 'Fit content',
                icon: Icon(Icons.fit_screen, size: 20, color: textColor),
                onPressed: () => _chart.timeScale().fitContent(),
              ),
              IconButton(
                tooltip: 'Go to real time',
                icon: Icon(Icons.last_page, size: 20, color: textColor),
                onPressed: () => _chart.timeScale().scrollToRealTime(),
              ),
              IconButton(
                tooltip: 'Theme',
                icon: Icon(
                  dark ? Icons.light_mode : Icons.dark_mode,
                  size: 20,
                  color: textColor,
                ),
                onPressed: () {
                  setState(() => _dark = !dark);
                  _applyTheme(!dark);
                },
              ),
              PopupMenuButton<MainType>(
                tooltip: 'Series type',
                icon: Icon(Icons.candlestick_chart, size: 20, color: textColor),
                initialValue: _type,
                onSelected: _switchType,
                itemBuilder: (_) => [
                  for (final t in MainType.values)
                    PopupMenuItem(value: t, child: Text(t.name)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Compact trade bar rendered below the chart: market BUY / SELL with a
  /// Lots field (stepping by the instrument step_size) in between, plus
  /// symbol price and balance.
  Widget _buildTradeBar(BuildContext context, int precision) {
    final surface = Theme.of(context).colorScheme.surface;
    final divider = Theme.of(context).dividerColor;
    final symbol = selection.asset.symbol;
    final price =
        _livePrices[symbol] ?? (_bars.isEmpty ? null : _bars.last.close);
    final lots = double.tryParse(_sizeCtrl.text);
    final estCommission = lots == null
        ? null
        : commissionEstimateOrNull(symbol, lots);
    return Container(
      decoration: BoxDecoration(
        color: surface,
        border: Border(top: BorderSide(color: divider)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 5, 14, 7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        symbolDisplayName(symbol),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        price == null ? '—' : price.toStringAsFixed(precision),
                        style: TextStyle(fontSize: 12, color: kGreyText),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Balance',
                      style: TextStyle(fontSize: 11, color: kGreyText),
                    ),
                    Text(
                      '\$${(_balance ?? 0).toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (_liquidated)
                      Text(
                        'Liquidated',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Colors.red.shade400,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF26A69A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 20.5),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed:
                        _canTrade(selection.asset.symbol) &&
                            !_liquidated &&
                            !_submitting
                        ? () => _runPlaceOrder('buy')
                        : null,
                    child: const Text(
                      'BUY',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Decrease size by one step',
                          icon: const Icon(
                            Icons.remove_circle_outline,
                            size: 22,
                          ),
                          onPressed: () => _stepSize(-1),
                        ),
                        SizedBox(
                          width: 84,
                          child: TextField(
                            controller: _sizeCtrl,
                            textAlign: TextAlign.center,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: const [
                              NumericTextFormatter(allowDecimal: true),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Lots',
                              isDense: true,
                            ),
                            onChanged: (v) {
                              _rememberedSizes[selection.asset.symbol] = v;
                              setState(() {});
                            },
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Increase size by one step',
                          icon: const Icon(Icons.add_circle_outline, size: 22),
                          onPressed: () => _stepSize(1),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      estCommission == null
                          ? 'Estimated Commission: —'
                          : 'Estimated Commission: \$${estCommission.toStringAsFixed(2)}',
                      style: TextStyle(fontSize: 11, color: kGreyText),
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEF5350),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 20.5),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed:
                        _canTrade(selection.asset.symbol) &&
                            !_liquidated &&
                            !_submitting
                        ? () => _runPlaceOrder('sell')
                        : null,
                    child: const Text(
                      'SELL',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Adds [steps] (signed count of instrument steps) to the Lots field,
  /// never going below min_size. The stepper buttons pass ±1 (one full step).
  void _stepSize(int steps) {
    final spec = instrumentSpecFor(selection.asset.symbol);
    if (spec == null) return;
    final cur = double.tryParse(_sizeCtrl.text) ?? 0;
    final next = stepFrom(cur, steps, spec);
    _sizeCtrl.text = sizeText(next, spec.stepSize);
    _rememberedSizes[selection.asset.symbol] = _sizeCtrl.text;
    setState(() {});
  }

  /// Submits the order using the selected order type and panel fields.
  /// The UI uses combined labels (Buy Limit / Sell Stop ...) but the RPC
  /// expects a plain type ('market' | 'limit' | 'stop') plus a separate side.
  Future<void> _submitOrder() async {
    if (_submitting) return;
    final t = _orderType;
    final (realType, side) = switch (t) {
      'buy_limit' => ('limit', 'buy'),
      'sell_limit' => ('limit', 'sell'),
      'buy_stop' => ('stop', 'buy'),
      'sell_stop' => ('stop', 'sell'),
      _ => ('market', 'buy'),
    };
    setState(() => _submitting = true);
    try {
      final ok = await _placeOrder(
        side,
        size: double.tryParse(_sizeCtrl.text),
        orderType: realType,
        price: double.tryParse(_priceCtrl.text),
        takeProfit: double.tryParse(_tpCtrl.text),
        stopLoss: double.tryParse(_slCtrl.text),
      );
      if (ok && mounted) setState(() => _showOrderPanel = false);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// Steps an arbitrary numeric field by delta, clamped at [min], and
  /// formatted with [precision] decimals.
  void _stepCtrl(
    TextEditingController ctrl,
    double delta, {
    required int precision,
    double min = 0,
    double max = double.infinity,
  }) {
    var v = double.tryParse(ctrl.text) ?? 0;
    if (v > max) v = max;
    v += delta;
    if (v < min) v = min;
    if (v > max) v = max;
    ctrl.text = v.toStringAsFixed(precision);
    setState(() {});
  }

  /// Fills a field with the current live market price of the asset.
  Future<void> _applyLivePrice(
    TextEditingController ctrl,
    int precision,
  ) async {
    final p = await BiquoteService.fetchLatestPrice(selection.asset.symbol);
    if (!mounted) return;
    if (p != null) {
      ctrl.text = p.toStringAsFixed(precision);
      setState(() {});
    } else {
      showTopToast(context, 'Could not fetch live price');
    }
  }

  Widget _buildOrderPanel(BuildContext context, int precision) {
    final symbol = selection.asset.symbol;
    final spec = instrumentSpecFor(symbol);
    final lastPrice =
        _livePrices[symbol] ?? (_bars.isEmpty ? null : _bars.last.close);
    final showPrice = _orderType != 'market';
    final isBuy = !(_orderType.startsWith('sell'));

    // رنگ‌های تم ترندو
    const bgColor = Color(0xFF131722);
    const panelColor = Color(0xFF1E222D);
    const green = Color(0xFF26A69A);
    const red = Color(0xFFEF5350);
    const textColor = Colors.white;
    const greyText = Color(0xFF787B86);

    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6, top: 12),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          color: greyText,
          fontWeight: FontWeight.w600,
        ),
      ),
    );

    Widget numRow(
      TextEditingController ctrl, {
      required int fieldPrecision,
      double step = 0.01,
      double min = 0,
      double max = double.infinity,
      bool livePlus = false,
      ValueChanged<String>? onChanged,
    }) {
      return Container(
        decoration: BoxDecoration(
          color: panelColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFF2A2E39)),
        ),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.remove, size: 18, color: textColor),
              onPressed: () => _stepCtrl(
                ctrl,
                -step,
                precision: fieldPrecision,
                min: min,
                max: max,
              ),
            ),
            Expanded(
              child: TextField(
                controller: ctrl,
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: const [
                  NumericTextFormatter(allowDecimal: true),
                ],
                style: const TextStyle(
                  color: textColor,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: onChanged,
              ),
            ),
            IconButton(
              icon: Icon(
                livePlus ? Icons.sync : Icons.add,
                size: 18,
                color: textColor,
              ),
              onPressed: livePlus
                  ? () => _applyLivePrice(ctrl, fieldPrecision)
                  : () => _stepCtrl(
                      ctrl,
                      step,
                      precision: fieldPrecision,
                      min: min,
                      max: max,
                    ),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: const BoxDecoration(color: bgColor),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.6,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // --- هدر نماد ---
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: selection.asset.color.withValues(alpha: 0.2),
                  child: Icon(
                    selection.asset.icon,
                    size: 18,
                    color: selection.asset.color,
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      symbolDisplayName(symbol),
                      style: const TextStyle(
                        color: textColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      symbol,
                      style: const TextStyle(color: greyText, fontSize: 12),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),

            // --- انتخاب نوع سفارش ---
            DropdownButtonFormField<String>(
              initialValue: _orderType,
              dropdownColor: panelColor,
              icon: const Icon(Icons.keyboard_arrow_down, color: textColor),
              decoration: InputDecoration(
                filled: true,
                fillColor: panelColor,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
              ),
              style: const TextStyle(color: textColor, fontSize: 13),
              items: const [
                DropdownMenuItem(
                  value: 'market',
                  child: Text('Market Execution'),
                ),
                DropdownMenuItem(value: 'buy_limit', child: Text('Buy Limit')),
                DropdownMenuItem(
                  value: 'sell_limit',
                  child: Text('Sell Limit'),
                ),
                DropdownMenuItem(value: 'buy_stop', child: Text('Buy Stop')),
                DropdownMenuItem(value: 'sell_stop', child: Text('Sell Stop')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _orderType = v);
              },
            ),

            // --- Bid / Ask ---
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: red.withValues(alpha: 0.5)),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'Bid',
                          style: TextStyle(color: red, fontSize: 11),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          lastPrice?.toStringAsFixed(precision) ?? '—',
                          style: const TextStyle(
                            color: textColor,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: green.withValues(alpha: 0.5)),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'Ask',
                          style: TextStyle(color: green, fontSize: 11),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          lastPrice != null
                              ? (lastPrice + 0.10).toStringAsFixed(precision)
                              : '—',
                          style: const TextStyle(
                            color: textColor,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            // --- فیلدها ---
            if (showPrice) ...[
              label('Price'),
              numRow(_priceCtrl, fieldPrecision: precision, livePlus: true),
            ],
            label('Take profit'),
            numRow(_tpCtrl, fieldPrecision: precision, livePlus: true),
            label('Stop loss'),
            numRow(_slCtrl, fieldPrecision: precision, livePlus: true),
            label('Size:'),
            numRow(
              _sizeCtrl,
              fieldPrecision: spec == null ? 2 : decimalsForStep(spec.stepSize),
              step: spec?.stepSize ?? 0,
              min: spec?.minSize ?? 0,
              max: spec?.maxSize ?? double.infinity,
              onChanged: (v) {
                _rememberedSizes[symbol] = v;
                setState(() {});
              },
            ),

            // --- دکمه Place ---
            const SizedBox(height: 24),
            SizedBox(
              height: 50,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: isBuy ? green : red,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: _submitting ? null : _submitOrder,
                child: Text(
                  'Place',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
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
          TextSpan(text: '$label ', style: TextStyle(fontSize: 9)),
          TextSpan(
            text: value.toStringAsFixed(precision),
            style: TextStyle(color: color, fontSize: 9),
          ),
        ],
      ),
    );
  }
}

enum MainType { candles, bars, line, area, baseline }

List<double?> rsi(List<double> closes, [int period = 14]) {
  final out = List<double?>.filled(closes.length, null);
  if (closes.length <= period) return out;
  var gain = 0.0, loss = 0.0;
  for (var i = 1; i <= period; i++) {
    final d = closes[i] - closes[i - 1];
    if (d > 0) {
      gain += d;
    } else {
      loss -= d;
    }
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
// 8. Watchlist tab
// ============================================================


/// A trade's entry point and optional exit point on the candle timeline.
class TradeHistorySegment {
  const TradeHistorySegment({
    required this.entryTime,
    required this.entryPrice,
    this.exitTime,
    this.exitPrice,
    required this.color,
  });

  final int entryTime;
  final double entryPrice;
  final int? exitTime;
  final double? exitPrice;
  final Color color;
}

/// Draws small entry/exit dots and a dashed connector, without BUY/SELL arrows.
class TradeHistoryOverlay extends ChartPrimitive {
  List<TradeHistorySegment> _segments = const [];

  bool get isAttached => host != null;

  void setSegments(List<TradeHistorySegment> segments) {
    _segments = List.unmodifiable(segments);
    requestUpdate();
  }

  @override
  PrimitiveZOrder get zOrder => PrimitiveZOrder.top;

  @override
  void paint(PrimitivePaintContext ctx) {
    final canvas = ctx.canvas;
    for (final segment in _segments) {
      final entryX = ctx.timeToCoordinate(segment.entryTime);
      final entryY = ctx.priceToCoordinate(segment.entryPrice);
      if (entryX == null || entryY == null) continue;

      final exitTime = segment.exitTime;
      final exitPrice = segment.exitPrice;
      if (exitTime != null && exitPrice != null) {
        final exitX = ctx.timeToCoordinate(exitTime);
        final exitY = ctx.priceToCoordinate(exitPrice);
        if (exitX != null && exitY != null) {
          _drawDashedLine(
            canvas,
            Offset(entryX, entryY),
            Offset(exitX, exitY),
            segment.color,
          );
          _drawPoint(canvas, Offset(exitX, exitY), segment.color, isExit: true);
        }
      }
      _drawPoint(canvas, Offset(entryX, entryY), segment.color);
    }
  }

  void _drawDashedLine(Canvas canvas, Offset from, Offset to, Color color) {
    final dx = to.dx - from.dx;
    final dy = to.dy - from.dy;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length <= 0) return;
    final paint = Paint()
      ..color = color.withValues(alpha: 0.95)
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    const dashLength = 5.0;
    const gapLength = 4.0;
    for (var start = 0.0; start < length; start += dashLength + gapLength) {
      final end = math.min(start + dashLength, length).toDouble();
      final a = start / length;
      final b = end / length;
      canvas.drawLine(
        Offset(from.dx + dx * a, from.dy + dy * a),
        Offset(from.dx + dx * b, from.dy + dy * b),
        paint,
      );
    }
  }

  void _drawPoint(Canvas canvas, Offset point, Color color, {bool isExit = false}) {
    // Dark halo keeps both markers readable over green and red candles.
    canvas.drawCircle(
      point,
      isExit ? 6.0 : 5.5,
      Paint()..color = const Color(0xFF131722),
    );
    canvas.drawCircle(
      point,
      isExit ? 5.0 : 4.5,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9,
    );
    // Entry is a hollow marker; exit has a stronger filled center.
    canvas.drawCircle(
      point,
      isExit ? 2.7 : 2.0,
      Paint()..color = color,
    );
  }
}
