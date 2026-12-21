import 'dart:async';

import 'package:flutter/material.dart';
import 'package:trust_money/core/runflare_client.dart';

import 'package:trust_money/core/app_toast.dart';
import 'package:trust_money/core/helpers.dart';
import 'package:trust_money/core/text_formatters.dart';
import 'package:trust_money/features/trading/biquote_stream.dart';
import 'package:trust_money/features/trading/instrument_utils.dart';
import 'package:trust_money/features/trading/order_model.dart';

class PositionsScreen extends StatefulWidget {
  const PositionsScreen({super.key});
  @override
  State<PositionsScreen> createState() => _PositionsScreenState();
}

class _PositionsScreenState extends State<PositionsScreen> {
  Map<String, dynamic>? _summary;
  String? _summaryError;
  List<OrderModel> _myOrders = [];
  final Map<String, double?> _livePrices = {};
  final Map<String, String> _marketStates = {};
  // آخرین زمان دریافت tick به تفکیک نماد — برای گیت «قیمت تازه»
  final Map<String, DateTime> _lastTickAt = {};
  // اندازه قرارداد (contract_size) هر نماد از جدول instruments — برای محاسبه PnL
  final Map<String, double> _contractSizes = {};
  final BiquoteStreamService _stream = BiquoteStreamService();
  StreamSubscription<Map<String, dynamic>>? _tickSub;
  StreamSubscription<AuthState>? _authSub;
  RealtimeChannel? _ordersChannel;
  RealtimeChannel? _profileChannel;
  bool _loadingOrders = false;
  bool _loadingSummary = false;
  int _loadGeneration = 0;

  // رنگ‌های تم ترندو
  static const Color bgColor = Color(0xFF131722);
  static const Color cardColor = Color(0xFF1E222D);
  static const Color borderColor = Color(0xFF2A2E39);
  static const Color textColor = Colors.white;
  static const Color greyText = Color(0xFF787B86);
  static const Color green = Color(0xFF26A69A);
  static const Color red = Color(0xFFEF5350);

  int _precisionFor(String symbol) => switch (symbol) {
    'EURUSD' || 'GBPUSD' => 5,
    'UKOIL' || 'USOIL' => 3,
    _ => 2,
  };

  @override
  void initState() {
    super.initState();
    final signedIn = runflare.auth.currentSession != null;
    _authSub = runflare.auth.onAuthStateChange.listen((auth) {
      if (!mounted) return;
      _loadGeneration++;
      _loadingOrders = false;
      _loadingSummary = false;
      if (auth.session != null) {
        _refresh();
        _connectStream();
        _loadInstruments();
        _setupRealtimeOrders();
        _setupProfileRealtime();
      } else {
        final channel = _ordersChannel;
        final profileChannel = _profileChannel;
        _ordersChannel = null;
        _profileChannel = null;
        if (channel != null) unawaited(runflare.removeChannel(channel));
        if (profileChannel != null) unawaited(runflare.removeChannel(profileChannel));
        unawaited(_tickSub?.cancel());
        _tickSub = null;
        setState(() {
          _summary = null;
          _summaryError = null;
          _myOrders = [];
          _contractSizes.clear();
          _livePrices.clear();
          _marketStates.clear();
          _lastTickAt.clear();
        });
      }
    });
    if (signedIn) {
      _refresh().then((_) => _connectStream());
      _loadInstruments();
      _setupRealtimeOrders();
      _setupProfileRealtime();
    }
  }

  /// بارگذاری اندازه قرارداد نمادها از جدول instruments برای محاسبه PnL
  Future<void> _loadInstruments() async {
    if (runflare.auth.currentUser == null) return;
    try {
      final res = await runflare
          .from('instruments')
          .select('symbol, contract_size');
      if (!mounted) return;
      final Map<String, double> sizes = {};
      for (final row in res as List) {
        final map = row as Map;
        final sym = map['symbol'] as String?;
        final cs = parseApiDouble(map['contract_size']);
        if (sym != null && cs != null && cs > 0) sizes[sym] = cs;
      }
      setState(() => _contractSizes.addAll(sizes));
    } catch (e) {
      // Runflare request failures are logged centrally by RunflareClient.
    }
  }

  /// اشتراک realtime روی جدول orders کاربر — به‌روزرسانی بلافاصلهٔ UI
  /// پس از هر تغییری که موتور Python در سفارش‌ها ایجاد می‌کند.
  void _setupRealtimeOrders() {
    final user = runflare.auth.currentUser;
    if (user == null) return;
    final oldChannel = _ordersChannel;
    if (oldChannel != null) unawaited(runflare.removeChannel(oldChannel));
    _ordersChannel = runflare
        .channel('public:orders:${user.id}')
        .onTableChanges(
          event: RealtimeEvent.all,
          schema: 'public',
          table: 'orders',
          filter: RealtimeFilter(
            type: RealtimeFilterType.eq,
            column: 'user_id',
            value: user.id,
          ),
          callback: (payload) {
            if (!mounted) return;
            _loadMyOrders();
          },
        )
        .subscribe();
  }

  /// ReceiveAccount is emitted by the backend once per second on the shared
  /// account WebSocket; use it instead of repeatedly requesting /account.
  void _setupProfileRealtime() {
    final user = runflare.auth.currentUser;
    if (user == null) return;
    final oldChannel = _profileChannel;
    if (oldChannel != null) unawaited(runflare.removeChannel(oldChannel));
    _profileChannel = runflare
        .channel('positions-account-${user.id}')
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
            if (!mounted || payload.newRecord.isEmpty) return;
            final row = payload.newRecord;
            setState(() {
              _summary = {
                'balance': row['balance'],
                'equity': row['equity'],
                'used_margin': row['used_margin'],
                'free_margin': row['free_margin'],
                'margin_level': row['margin_level'],
                'floating_pnl': row['equity'] is num && row['balance'] is num
                    ? (row['equity'] as num) - (row['balance'] as num)
                    : (double.tryParse(row['equity']?.toString() ?? '') ?? 0) -
                        (double.tryParse(row['balance']?.toString() ?? '') ?? 0),
                'liquidated': row['liquidated'] == true,
              };
              _summaryError = null;
            });
          },
        )
        .subscribe();
  }

  @override
  void dispose() {
    _tickSub?.cancel();
    _authSub?.cancel();
    final channel = _ordersChannel;
    final profileChannel = _profileChannel;
    _ordersChannel = null;
    _profileChannel = null;
    if (channel != null) unawaited(runflare.removeChannel(channel));
    if (profileChannel != null) unawaited(runflare.removeChannel(profileChannel));
    // _stream.dispose(); → حذف شد: سرویس Singleton است و اتصال
    // WebSocket مشترک نباید با dispose شدن یک صفحه قطع شود.
    super.dispose();
  }

  Future<void> _refresh() async {
    if (runflare.auth.currentUser == null) return;
    await Future.wait([_loadSummary(), _loadMyOrders()]);
    // Live prices now come from WebSocket.
  }

  Future<void> _loadSummary({bool retried = false}) async {
    if (_loadingSummary) return;
    final user = runflare.auth.currentUser;
    if (user == null) return;
    _loadingSummary = true;
    final generation = _loadGeneration;
    try {
      final res = await runflare.rpc('get_account_summary');
      if (!mounted || generation != _loadGeneration) return;
      final Map<String, dynamic>? row;
      if (res is List) {
        row = res.isEmpty ? null : (res.first as Map).cast<String, dynamic>();
      } else if (res is Map) {
        row = res.cast<String, dynamic>();
      } else {
        row = null;
      }
      if (row != null) {
        setState(() {
          _summary = row;
          _summaryError = null;
        });
      } else {
        await _fallbackSummary(user.id, generation);
      }
    } catch (e) {
      // Runflare request failures are logged centrally by RunflareClient.
      if (!retried) {
        await Future.delayed(const Duration(milliseconds: 700));
        if (mounted && generation == _loadGeneration) {
          _loadingSummary = false;
          await _loadSummary(retried: true);
        }
      } else {
        await _fallbackSummary(user.id, generation);
        if (mounted) {
          setState(
            () => _summaryError =
                'Summary unavailable — showing cached server data: $e',
          );
        }
      }
    } finally {
      if (generation == _loadGeneration) _loadingSummary = false;
    }
  }

  /// Safety net: اگر get_account_summary در دسترس نباشد، مقادیر کش‌شدهٔ
  /// موتور را از ردیف profile می‌خوانیم. هیچ محاسبهٔ client-side انجام
  /// نمی‌شود — PnL/balance/margin مرجع موتور Python هستند.
  Future<void> _fallbackSummary(String userId, int generation) async {
    try {
      final prof = await runflare
          .from('profiles')
          .select(
            'balance, liquidated, equity, used_margin, free_margin, '
            'margin_level',
          )
          .eq('id', userId)
          .single();
      if (!mounted || generation != _loadGeneration) return;
      setState(
        () => _summary = {
          'balance': prof['balance'],
          'equity': prof['equity'],
          'used_margin': prof['used_margin'],
          'free_margin': prof['free_margin'],
          'margin_level': prof['margin_level'],
          'liquidated': prof['liquidated'] == true,
        },
      );
    } catch (e) {
      // Runflare request failures are logged centrally by RunflareClient.
      if (!mounted || generation != _loadGeneration) return;
      setState(
        () => _summary = {
          'balance': null,
          'equity': null,
          'used_margin': null,
          'free_margin': null,
          'margin_level': null,
          'floating_pnl': null,
          'liquidated': false,
        },
      );
    }
  }

  Future<void> _loadMyOrders({bool retried = false}) async {
    if (_loadingOrders) return;
    final user = runflare.auth.currentUser;
    if (user == null) return;
    _loadingOrders = true;
    final generation = _loadGeneration;
    try {
      final res = await runflare.rpc('get_orders', params: {'p_status': null});
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _myOrders = (res as List).map((e) => OrderModel.fromJson(e)).toList();
        });
        // Subscribe to new open symbols
        if (_tickSub != null) {
          final syms = _myOrders
              .where((o) => o.status == 'open')
              .map((o) => o.symbol)
              .toSet()
              .toList();
          if (syms.isNotEmpty) _stream.subscribe(syms);
        }
      }
    } catch (e) {
      // Runflare request failures are logged centrally by RunflareClient.
      if (!retried) {
        await Future.delayed(const Duration(milliseconds: 700));
        if (mounted && generation == _loadGeneration) {
          _loadingOrders = false;
          await _loadMyOrders(retried: true);
        }
      }
    } finally {
      if (generation == _loadGeneration) _loadingOrders = false;
    }
  }

  Future<void> _connectStream() async {
    if (runflare.auth.currentUser == null) return;
    try {
      await _tickSub?.cancel();
      if (!mounted) return;
      _tickSub = _stream.tickStream.listen((tick) {
        final symbol = tick['symbol'] as String?;
        if (symbol == null) return;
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
        if (mid > 0) {
          _lastTickAt[symbol] = DateTime.now();
          if (mounted) {
            setState(() => _livePrices[symbol] = mid);
          }
        }
      });
      await _stream.connect();
      final symbols = _myOrders
          .where((o) => o.status == 'open')
          .map((o) => o.symbol)
          .toSet()
          .toList();
      if (symbols.isNotEmpty) await _stream.subscribe(symbols);
    } catch (e) {
      // Market stream diagnostics are intentionally quiet during API testing.
    }
  }

  // PnL نمایشی صرفاً از سمت سرور (ردیف profile یا سفارش) می‌آید؛
  // هیچ محاسبهٔ client-side نباید وجود داشته باشد.

  static const Duration _maxTickAge = Duration(seconds: 5);

  /// قیمت تنها زمانی «زنده» محسوب می‌شود که اخیراً tick دریافت شده باشد.
  bool _isFresh(String symbol) {
    final t = _lastTickAt[symbol];
    return t != null && DateTime.now().difference(t) < _maxTickAge;
  }

  bool _canTrade(String symbol) =>
      _marketStates[symbol] != 'closed' && _isFresh(symbol);

  String _fmtNum(double? v) => v == null ? '0.00' : v.toStringAsFixed(2);

  String _fmtDateTime(DateTime? dt) {
    if (dt == null) return '—';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    String two(int v) => v.toString().padLeft(2, '0');
    return '${months[dt.month - 1]} ${dt.day} ${two(dt.hour)}:${two(dt.minute)}';
  }

  String _symbolDisplayName(String symbol) {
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

  Future<void> _closeAllPositions() async {
    if (_summary?['liquidated'] == true) {
      showTopToast(context, 'Account is liquidated. Trading is disabled.');
      return;
    }
    final openOrders = _myOrders.where((o) => o.status == 'open').toList();
    final closedSymbols = openOrders
        .where((o) => !_canTrade(o.symbol))
        .map((o) => o.symbol)
        .toSet();
    if (closedSymbols.isNotEmpty) {
      showTopToast(
        context,
        'Cannot close ${closedSymbols.join(', ')} — market(s) closed',
        info: true,
      );
      return;
    }
    final openCount = openOrders.length;
    if (openCount == 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardColor,
        title: const Text(
          'Close all positions',
          style: TextStyle(color: textColor),
        ),
        content: Text(
          'Close $openCount open position(s)? Each will be sent to the engine.',
          style: const TextStyle(color: textColor),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: greyText)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: red),
            child: const Text('Close All'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    // فقط درخواست بستن دستی برای هر پوزیشن open ارسال می‌شود؛
    // موتور Python واقعاً می‌بندد. هیچ منطق اجرایی در Flutter نیست.
    for (final o in openOrders) {
      try {
        await runflare.rpc('close_order', params: {'p_order_id': o.id});
      } catch (e) {
        if (mounted) showTopToast(context, 'Error closing ${o.symbol}: $e');
      }
    }
    await _refresh();
    if (mounted) {
      showTopToast(context, 'Close requests sent to engine', ok: true);
    }
  }

  Future<void> _closeMyPosition(OrderModel order) async {
    if (_summary?['liquidated'] == true) {
      showTopToast(context, 'Account is liquidated. Trading is disabled.');
      return;
    }
    if (!_canTrade(order.symbol)) {
      showTopToast(context, 'Market is closed for ${order.symbol}', info: true);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardColor,
        title: Text(
          'Close ${order.symbol}',
          style: const TextStyle(color: textColor),
        ),
        content: const Text(
          'Close at current market price (server-side).',
          style: TextStyle(color: textColor),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: greyText)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: red),
            child: const Text('Close Order'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await runflare.rpc('close_order', params: {'p_order_id': order.id});
      if (mounted) {
        showTopToast(context, 'Close request sent to engine', ok: true);
      }
      await _refresh();
    } catch (e) {
      if (mounted) {
        showTopToast(context, orderErrorMessage(e));
      }
    }
  }

  Future<void> _cancelMyOrder(OrderModel order) async {
    try {
      await runflare.rpc('cancel_order', params: {'p_id': order.id});
      await _refresh();
    } catch (e) {
      if (mounted) {
        showTopToast(context, orderErrorMessage(e));
      }
    }
  }

  Future<void> _editMyOrder(OrderModel order) async {
    final precision = _precisionFor(order.symbol);
    final tpCtrl = TextEditingController(
      text: order.takeProfit != null
          ? order.takeProfit!.toStringAsFixed(precision)
          : '0.00',
    );
    final slCtrl = TextEditingController(
      text: order.stopLoss != null
          ? order.stopLoss!.toStringAsFixed(precision)
          : '0.00',
    );

    // رنگ‌های تم ترندو
    const bgColor = Color(0xFF131722);
    const panelColor = Color(0xFF1E222D);
    const textColor = Colors.white;
    const greyText = Color(0xFF787B86);
    const borderColor = Color(0xFF2A2E39);
    const green = Color(0xFF26A69A);
    const red = Color(0xFFEF5350);

    // استپر عددی: هر بار کلیک، 1 واحد به مقدار فعلی اضافه/کم می‌کند
    Widget numRow(TextEditingController ctrl) {
      const double step = 1.0; // گام یک واحد کامل
      return Container(
        decoration: BoxDecoration(
          color: panelColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.remove, size: 18, color: textColor),
              onPressed: () {
                var v = double.tryParse(ctrl.text) ?? 0;
                v -= step;
                if (v < 0) v = 0;
                ctrl.text = v.toStringAsFixed(precision);
              },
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
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add, size: 18, color: textColor),
              onPressed: () {
                var v = double.tryParse(ctrl.text) ?? 0;
                v += step;
                ctrl.text = v.toStringAsFixed(precision);
              },
            ),
          ],
        ),
      );
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Container(
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // هدر رنگی
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: order.side == 'buy' ? green : red,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(11),
                  ),
                ),
                child: Text(
                  '${_symbolDisplayName(order.symbol)} ${order.side.toUpperCase()}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              // بدنه
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _infoRow(
                      'Size',
                      formatSizeFor(order.symbol, order.size),
                      textColor,
                    ),
                    _infoRow('ID', order.id.substring(0, 8), textColor),
                    _infoRow(
                      'Opened at',
                      order.entryPrice?.toStringAsFixed(precision) ?? '—',
                      textColor,
                    ),
                    _infoRow(
                      'On date',
                      _fmtDateTime(order.createdAt),
                      textColor,
                    ),
                    const SizedBox(height: 8),
                    const Divider(height: 1, color: borderColor),
                    const SizedBox(height: 8),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6, top: 4),
                      child: Text(
                        'Take profit',
                        style: TextStyle(
                          fontSize: 12,
                          color: greyText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    numRow(tpCtrl),
                    const SizedBox(height: 12),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6, top: 4),
                      child: Text(
                        'Stop loss',
                        style: TextStyle(
                          fontSize: 12,
                          color: greyText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    numRow(slCtrl),
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: order.side == 'buy' ? green : red,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text(
                          'Submit',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (saved != true || !mounted) return;
    final tp = tpCtrl.text.isEmpty ? null : double.tryParse(tpCtrl.text);
    final sl = slCtrl.text.isEmpty ? null : double.tryParse(slCtrl.text);

    try {
      await runflare.rpc(
        'edit_order',
        params: {
          'p_order_id': order.id,
          'p_take_profit': tp,
          'p_stop_loss': sl,
        },
      );
      await _refresh();
    } catch (e) {
      if (mounted) {
        showTopToast(context, orderErrorMessage(e));
      }
    }
  }

  // ویجت کمکی برای نمایش ردیف‌های اطلاعات ثابت
  Widget _infoRow(String label, String value, Color textColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: Color(0xFF787B86)),
          ),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _positionCard(OrderModel o) {
    final precision = _precisionFor(o.symbol);
    final isOpen = o.status == 'open';
    final isPending = o.status == 'pending';
    // برای سفارش‌های pending که entry_price/A 0 است، pending_price نمایش داده
    // می‌شود؛ در غیر این صورت entry_price (مقدار واقعی ذخیره‌شده).
    final displayPrice = isPending
        ? (o.pendingPrice?.toStringAsFixed(precision) ?? '—')
        : (o.entryPrice?.toStringAsFixed(precision) ?? '—');
    // PnL هر کارت فقط از داده همان سفارش خوانده می‌شود؛ floating_pnl حساب
    // تجمیعی است و نباید به هر موقعیت نسبت داده شود.
    final last = _livePrices[o.symbol];
    // PnL لحظه‌ای نمایشی — فقط برای پوزیشن‌های باز که قیمت زنده و
    // contract_size معلوم دارند؛ مرجع قطعی همچنان سمت موتور/Supabase است.
    // اگر در دسترس نبود، همان pnl ذخیره‌شدهٔ سفارش نمایش داده می‌شود
    // (برای open معمولاً null → «—»).
    final contractSize = _contractSizes[o.symbol];
    final livePnl =
        (isOpen && o.entryPrice != null && last != null && contractSize != null)
        ? livePnlEstimate(
            entryPrice: o.entryPrice!,
            currentPrice: last,
            size: o.size,
            contractSize: contractSize,
            isBuy: o.side == 'buy',
          )
        : null;
    final pnlDisplay = livePnl ?? o.pnl;
    final pnlDisplayUp = pnlDisplay != null && pnlDisplay >= 0;
    final pnlDisplayColor = pnlDisplayUp ? green : red;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: o.side == 'buy'
                      ? green.withValues(alpha: 0.15)
                      : red.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  o.side.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: o.side == 'buy' ? green : red,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${_symbolDisplayName(o.symbol)} ${formatSizeFor(o.symbol, o.size)}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
              const Spacer(),
              Text(
                pnlDisplay == null
                    ? '—'
                    : '${pnlDisplayUp ? '+' : ''}\$${pnlDisplay.abs().toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: pnlDisplayColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                displayPrice,
                style: const TextStyle(fontSize: 12, color: textColor),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Icon(Icons.arrow_forward, size: 12, color: greyText),
              ),
              if (isOpen)
                Text(
                  last == null ? '—' : last.toStringAsFixed(precision),
                  style: const TextStyle(fontSize: 12, color: textColor),
                )
              else
                Text(
                  o.exitPrice?.toStringAsFixed(precision) ?? '—',
                  style: const TextStyle(fontSize: 12, color: textColor),
                ),
              const Spacer(),
              if (o.stopLoss != null)
                Text(
                  'S/L ${o.stopLoss!.toStringAsFixed(precision)}',
                  style: const TextStyle(fontSize: 11, color: greyText),
                ),
              if (o.takeProfit != null) ...[
                const SizedBox(width: 8),
                Text(
                  'T/P ${o.takeProfit!.toStringAsFixed(precision)}',
                  style: const TextStyle(fontSize: 11, color: greyText),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Commission: \$${o.commission.toStringAsFixed(2)} • Margin: '
            '\$${o.margin.toStringAsFixed(2)}',
            style: const TextStyle(fontSize: 11, color: greyText),
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: borderColor),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                _fmtDateTime(o.createdAt),
                style: const TextStyle(fontSize: 11, color: greyText),
              ),
              const Spacer(),
              if (isOpen) ...[
                if (_canTrade(o.symbol))
                  _actionBtn('CLOSE', red, () => _closeMyPosition(o))
                else
                  _actionBtn('MARKET CLOSED', greyText, () {}),
                const SizedBox(width: 8),
                _actionBtn('EDIT', greyText, () => _editMyOrder(o)),
              ] else ...[
                _actionBtn('CANCEL', red, () => _cancelMyOrder(o)),
                const SizedBox(width: 8),
                _actionBtn('EDIT', greyText, () => _editMyOrder(o)),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _actionBtn(String label, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          border: Border.all(color: color.withValues(alpha: 0.5)),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    final balance = parseApiDouble(s?['balance']);
    final equity = parseApiDouble(s?['equity']);
    final used = parseApiDouble(s?['used_margin']);
    final free = parseApiDouble(s?['free_margin']);
    final level = parseApiDouble(s?['margin_level']);
    final openOrders = _myOrders.where((o) => o.status == 'open').toList();
    final pendingOrders = _myOrders
        .where((o) => o.status == 'pending')
        .toList();

    Widget statRow(
      String label,
      String value, {
      bool bold = false,
      Color? valueColor,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(label, style: const TextStyle(fontSize: 12.5, color: greyText)),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: valueColor ?? textColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: const Text(
          'Account',
          style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: textColor),
            onPressed: _refresh,
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          color: green,
          backgroundColor: cardColor,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // کارت خلاصه حساب
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  children: [
                    statRow('Balance', '\$${_fmtNum(balance)}'),
                    statRow(
                      'Equity',
                      '\$${_fmtNum(equity)}',
                      bold: true,
                      valueColor: green,
                    ),
                    statRow('Margin', '\$${_fmtNum(used)}'),
                    statRow('Free margin', '\$${_fmtNum(free)}'),
                    statRow(
                      'Margin level',
                      level == null ? '—' : level.toStringAsFixed(2),
                    ),
                    if (_summaryError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _summaryError!,
                          style: const TextStyle(color: red, fontSize: 11),
                        ),
                      ),
                    if (s?['liquidated'] == true)
                      Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: red.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: red.withValues(alpha: 0.6)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              color: red,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Account liquidated: all positions were closed '
                                'and balance is \$0. Trading is disabled.',
                                style: TextStyle(
                                  color: red,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // هدر سفارشات
              Row(
                children: [
                  const Text(
                    'Positions',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: textColor,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: openOrders.isEmpty ? null : _closeAllPositions,
                    icon: const Icon(Icons.close, size: 16, color: red),
                    label: const Text(
                      'Close all',
                      style: TextStyle(fontSize: 12, color: red),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              if (_myOrders.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: Text(
                      'No open positions',
                      style: TextStyle(fontSize: 13, color: greyText),
                    ),
                  ),
                )
              else ...[
                for (final o in openOrders) _positionCard(o),
                for (final o in pendingOrders) _positionCard(o),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
