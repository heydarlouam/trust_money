import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:trust_money/core/app_toast.dart';
import 'package:trust_money/core/helpers.dart';
import 'package:trust_money/core/supabase_client.dart';
import 'package:trust_money/core/text_formatters.dart';
import 'package:trust_money/core/theme.dart';
import 'package:trust_money/features/trading/instrument_utils.dart';
import 'package:trust_money/features/trading/order_model.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<OrderModel> _orders = [];
  bool _loading = true;
  String _timeFilter = 'all'; // all | today | week | month | threemonths
  RealtimeChannel? _realtimeChannel;
  bool _loggedIn = false;
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    _loggedIn = supabase.auth.currentSession != null;
    _authSub = supabase.auth.onAuthStateChange.listen((auth) {
      if (!mounted) return;
      final hasSession = auth.session != null;
      if (hasSession == _loggedIn) return;
      setState(() => _loggedIn = hasSession);
      if (hasSession) {
        _loadOrders();
        _setupRealtime();
      } else {
        _realtimeChannel?.unsubscribe();
        _realtimeChannel = null;
        setState(() {
          _orders = [];
          _loading = false;
        });
      }
    });
    if (_loggedIn) {
      _loadOrders();
      _setupRealtime();
    }
  }

  @override
  void dispose() {
    _realtimeChannel?.unsubscribe();
    _authSub?.cancel();
    super.dispose();
  }

  void _setupRealtime() {
    _realtimeChannel = supabase
        .channel('public:orders')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'orders',
          callback: (payload) {
            _loadOrders();
          },
        )
        .subscribe();
  }

  Future<void> _loadOrders() async {
    if (supabase.auth.currentUser == null) {
      setState(() {
        _orders = [];
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await supabase.rpc('get_orders', params: {'p_status': null});
      setState(() {
        _orders = (res as List).map((e) => OrderModel.fromJson(e)).toList();
        _loading = false;
      });
    } catch (e) {
      debugPrint('Error loading orders: $e');
      setState(() => _loading = false);
    }
  }

  Future<void> _closeOrder(OrderModel order) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Close ${order.symbol}'),
        content: const Text('Close at current market price (server-side).'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Close Order'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await supabase.rpc('close_order', params: {'p_order_id': order.id});
        if (mounted) {
          showTopToast(context, 'Close request sent to engine', ok: true);
        }
        _loadOrders();
      } catch (e) {
        if (mounted) {
          showTopToast(context, orderErrorMessage(e));
        }
      }
    }
  }

  Future<void> _cancelOrder(OrderModel order) async {
    try {
      await supabase.rpc('cancel_order', params: {'p_id': order.id});
      _loadOrders();
    } catch (e) {
      if (mounted) {
        showTopToast(context, orderErrorMessage(e));
      }
    }
  }

  Future<void> _editOrder(OrderModel order) async {
    // تعریف کنترلرها در ابتدای متد برای جلوگیری از خطای Undefined
    final tpCtrl = TextEditingController(
      text: order.takeProfit?.toString() ?? '',
    );
    final slCtrl = TextEditingController(
      text: order.stopLoss?.toString() ?? '',
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit ${order.symbol}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: tpCtrl,
              decoration: const InputDecoration(labelText: 'Take Profit'),
              keyboardType: TextInputType.number,
              inputFormatters: const [NumericTextFormatter()],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: slCtrl,
              decoration: const InputDecoration(labelText: 'Stop Loss'),
              keyboardType: TextInputType.number,
              inputFormatters: const [NumericTextFormatter()],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        // اصلاح نام پارامترها برای هماهنگی با تابع دیتابیس
        await supabase.rpc(
          'edit_order',
          params: {
            'p_order_id': order.id,
            'p_take_profit': tpCtrl.text.isEmpty
                ? null
                : double.parse(tpCtrl.text),
            'p_stop_loss': slCtrl.text.isEmpty
                ? null
                : double.parse(slCtrl.text),
          },
        );
        _loadOrders();
      } catch (e) {
        if (mounted) {
          showTopToast(context, orderErrorMessage(e));
        }
      }
    }
  }

  @override
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final visible = _orders
        .where((o) => _matchesTime(o.createdAt, now))
        .toList();
    final closed = visible.where((o) => o.status == 'closed').toList();
    final totalProfit = closed.fold<double>(0, (s, o) => s + (o.pnl ?? 0));
    final bySymbol = <String, double>{};
    for (final o in closed) {
      bySymbol[o.symbol] = (bySymbol[o.symbol] ?? 0) + (o.pnl ?? 0);
    }
    const upColor = Color(0xFF26A69A);
    const downColor = Color(0xFFEF5350);

    if (!_loggedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('History')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 48, color: Colors.white24),
              const SizedBox(height: 16),
              const Text(
                'Please sign in to view your order history',
                style: TextStyle(color: Colors.white70, fontSize: 15),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: Column(
        children: [
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                for (final f in const [
                  ('all', 'All'),
                  ('today', 'Today'),
                  ('week', 'Week'),
                  ('month', 'Month'),
                  ('threemonths', '3 months'),
                ]) ...[
                  ChoiceChip(
                    label: Text(f.$2, style: const TextStyle(fontSize: 12)),
                    selected: _timeFilter == f.$1,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _timeFilter = f.$1),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: kCardColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kBorderColor),
              ),
              child: Row(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Total profit',
                        style: TextStyle(fontSize: 12, color: kGreyText),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${totalProfit >= 0 ? '+' : ''}\$${totalProfit.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: totalProfit >= 0 ? upColor : downColor,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  if (_loading)
                    const CircularProgressIndicator(strokeWidth: 2)
                  else
                    Text(
                      '${visible.length} trades',
                      style: TextStyle(fontSize: 12, color: kGreyText),
                    ),
                ],
              ),
            ),
          ),
          if (bySymbol.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Symbols',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  for (final e in bySymbol.entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Text(
                            _symName(e.key),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: kGreyText.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              e.key.toLowerCase(),
                              style: const TextStyle(
                                fontSize: 10,
                                color: Colors.grey,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${e.value >= 0 ? '+' : ''}\$${e.value.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: e.value >= 0 ? upColor : downColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : visible.isEmpty
                ? const Center(child: Text('No orders found'))
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 8, bottom: 16),
                    itemCount: visible.length,
                    itemBuilder: (ctx, i) {
                      final o = visible[i];
                      final pnl = o.status == 'closed' ? o.pnl : null;
                      final pnlColor = (pnl ?? 0) >= 0 ? upColor : downColor;
                      final statusColor = o.status == 'closed'
                          ? upColor
                          : o.status == 'cancelled'
                          ? Colors.grey
                          : Theme.of(context).colorScheme.primary;
                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    _fmtDate(o.createdAt),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: kGreyText,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    o.status.toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: statusColor,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    pnl == null
                                        ? '—'
                                        : '${pnl >= 0 ? '+' : ''}\$${pnl.abs().toStringAsFixed(2)}',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: pnlColor,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${_symName(o.symbol)} ${o.side.toUpperCase()} ${formatSizeFor(o.symbol, o.size)}',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${o.status == 'pending' ? (o.pendingPrice?.toStringAsFixed(2) ?? '—') : (o.entryPrice?.toStringAsFixed(2) ?? '—')} → ${o.exitPrice?.toStringAsFixed(2) ?? (o.status == 'open' ? 'open' : '---')}',
                                style: TextStyle(
                                  color: kGreyText,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Text(
                                    'S/L: ${o.stopLoss ?? '-'}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    'T/P: ${o.takeProfit ?? '-'}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  const Spacer(),
                                  Text(
                                    'Lev ×${o.leverage} • Commission: \$${o.commission.toStringAsFixed(2)}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ],
                              ),

                              if (o.status == 'open')
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    OutlinedButton(
                                      onPressed: () => _closeOrder(o),
                                      child: const Text('CLOSE'),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton(
                                      onPressed: () => _editOrder(o),
                                      child: const Text('EDIT'),
                                    ),
                                  ],
                                ),
                              if (o.status == 'pending')
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    OutlinedButton(
                                      onPressed: () => _cancelOrder(o),
                                      child: const Text('CANCEL'),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton(
                                      onPressed: () => _editOrder(o),
                                      child: const Text('EDIT'),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  bool _matchesTime(DateTime? t, DateTime now) {
    switch (_timeFilter) {
      case 'today':
        return t != null &&
            t.year == now.year &&
            t.month == now.month &&
            t.day == now.day;
      case 'week':
        return t != null && !t.isBefore(now.subtract(const Duration(days: 7)));
      case 'month':
        return t != null && !t.isBefore(DateTime(now.year, now.month, 1));
      case 'threemonths':
        return t != null && !t.isBefore(DateTime(now.year, now.month - 2, 1));
      default:
        return true;
    }
  }

  String _symName(String symbol) {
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

  String _fmtDate(DateTime? dt) {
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
}

// ============================================================
// ۳. کلاس‌های دارایی و انتخاب
// ============================================================
