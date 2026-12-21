import 'dart:async';

import 'package:flutter/material.dart';
import 'package:trust_money/core/runflare_client.dart';

import 'package:trust_money/core/app_toast.dart';
import 'package:trust_money/core/helpers.dart';
import 'package:trust_money/core/text_formatters.dart';
import 'package:trust_money/core/theme.dart';
import 'package:trust_money/features/trading/instrument_utils.dart';
import 'package:trust_money/features/trading/order_model.dart';
import 'package:trust_money/features/trading/trading_data.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<OrderModel> _orders = [];
  bool _loading = true;
  String _timeFilter = 'all'; // all | today | week | month | threemonths | custom
  String? _symbolFilter;
  DateTimeRange? _customRange;
  RealtimeChannel? _realtimeChannel;
  bool _loggedIn = false;
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    _loggedIn = runflare.auth.currentSession != null;
    _authSub = runflare.auth.onAuthStateChange.listen((auth) {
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
    _realtimeChannel = runflare
        .channel('public:orders')
        .onTableChanges(
          event: RealtimeEvent.all,
          schema: 'public',
          table: 'orders',
          callback: (payload) {
            _loadOrders();
          },
        )
        .subscribe();
  }

  Future<void> _loadOrders() async {
    if (runflare.auth.currentUser == null) {
      setState(() {
        _orders = [];
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await runflare.rpc('get_orders', params: {'p_status': null});
      setState(() {
        _orders = (res as List).map((e) => OrderModel.fromJson(e)).toList();
        _loading = false;
      });
    } catch (e) {
      // Non-Runflare diagnostic logging disabled.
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
        await runflare.rpc('close_order', params: {'p_order_id': order.id});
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
      await runflare.rpc('cancel_order', params: {'p_id': order.id});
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
        await runflare.rpc(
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
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final timeFiltered = _orders.where((o) =>
      _matchesTime(o.closedAt ?? o.createdAt ?? o.openedAt, now)).toList()
      ..sort((a, b) {
        final at = a.closedAt ?? a.createdAt ?? a.openedAt;
        final bt = b.closedAt ?? b.createdAt ?? b.openedAt;
        return (bt ?? DateTime.fromMillisecondsSinceEpoch(0))
            .compareTo(at ?? DateTime.fromMillisecondsSinceEpoch(0));
      });
    final visible = _symbolFilter == null
        ? timeFiltered
        : timeFiltered.where((o) => o.symbol == _symbolFilter).toList();
    final closed = timeFiltered.where((o) => o.status == 'closed').toList();
    final selectedClosed = visible.where((o) => o.status == 'closed');
    final totalProfit = selectedClosed.fold<double>(0, (sum, o) => sum + (o.pnl ?? 0));
    final bySymbol = <String, double>{};
    for (final order in closed) {
      bySymbol[order.symbol] = (bySymbol[order.symbol] ?? 0) + (order.pnl ?? 0);
    }
    const upColor = Color(0xFF26A69A);
    const downColor = Color(0xFFEF5350);
    final grouped = <DateTime, List<OrderModel>>{};
    for (final order in visible) {
      final date = order.closedAt ?? order.createdAt ?? order.openedAt;
      if (date == null) continue;
      final local = date.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      grouped.putIfAbsent(day, () => []).add(order);
    }
    final days = grouped.keys.toList()..sort((a, b) => b.compareTo(a));

    if (!_loggedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('History')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 48, color: Colors.white24),
              const SizedBox(height: 16),
              const Text('Please sign in to view your order history',
                  style: TextStyle(color: Colors.white70, fontSize: 15),
                  textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              for (final filter in const [
                ('all', 'All'), ('today', 'Today'), ('week', 'Week'),
                ('month', 'Month'), ('threemonths', '3 months'),
              ]) ...[
                ChoiceChip(
                  label: Text(filter.$2, style: const TextStyle(fontSize: 12)),
                  selected: _timeFilter == filter.$1,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() {
                    _timeFilter = filter.$1;
                    _customRange = null;
                  }),
                ),
                const SizedBox(width: 6),
              ],
              ChoiceChip(
                label: Text(
                  _timeFilter == 'custom' && _customRange != null
                    ? '${_shortDate(_customRange!.start)} – ${_shortDate(_customRange!.end)}'
                    : 'Custom date',
                  style: const TextStyle(fontSize: 12)),
                selected: _timeFilter == 'custom',
                visualDensity: VisualDensity.compact,
                onSelected: (_) => _selectCustomRange(),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: kCardColor, borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kBorderColor)),
              child: Row(children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Total profit', style: TextStyle(fontSize: 12, color: kGreyText)),
                  const SizedBox(height: 4),
                  Text('${totalProfit >= 0 ? '+' : ''}\u0024${totalProfit.toStringAsFixed(2)}',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800,
                      color: totalProfit >= 0 ? upColor : downColor)),
                ]),
                const Spacer(),
                if (_loading) const CircularProgressIndicator(strokeWidth: 2)
                else Text('${visible.length} trades',
                  style: TextStyle(fontSize: 12, color: kGreyText)),
              ]),
            ),
          ),
          if (bySymbol.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Row(children: [
                const Text('Symbols', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const Spacer(),
                if (_symbolFilter != null)
                  TextButton(onPressed: () => setState(() => _symbolFilter = null),
                    child: const Text('Show all')),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final itemWidth = (constraints.maxWidth - 8) / 2;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final asset in kAssets)
                        if (bySymbol.containsKey(asset.symbol))
                          SizedBox(
                            width: itemWidth,
                            child: _symbolCard(
                              asset,
                              bySymbol[asset.symbol]!,
                              selected: _symbolFilter == asset.symbol,
                              onTap: () => setState(() {
                                _symbolFilter = _symbolFilter == asset.symbol
                                    ? null
                                    : asset.symbol;
                              }),
                            ),
                          ),
                    ],
                  );
                },
              ),
            ),
          ],
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (visible.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: Text('No orders found')),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 20),
              child: Column(
                children: [
                  for (final day in days) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                      child: Row(children: [
                        Text(_dayLabel(day), style: TextStyle(color: kGreyText,
                          fontSize: 14, fontWeight: FontWeight.w700)),
                        const Spacer(),
                        Text(_dayProfit(grouped[day]!), style: TextStyle(
                          color: _dayProfitValue(grouped[day]!) >= 0 ? upColor : downColor,
                          fontWeight: FontWeight.w700)),
                      ]),
                    ),
                    for (final order in grouped[day]!)
                      _orderCard(order, upColor, downColor),
                  ],
                ],
              ),
            ),
        ],
      ),
    ));
  }

  Widget _symbolCard(Asset asset, double pnl,
      {required bool selected, required VoidCallback onTap}) {
    final color = pnl >= 0 ? const Color(0xFF26A69A) : const Color(0xFFEF5350);
    return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? Theme.of(context).colorScheme.primary.withValues(alpha: .14) : kCardColor,
            border: Border.all(color: selected ? Theme.of(context).colorScheme.primary : kBorderColor,
              width: selected ? 1.4 : 1),
            borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Image.network(asset.imageUrl, width: 38, height: 38, fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Container(width: 38, height: 38,
                  color: asset.color.withValues(alpha: .15),
                  child: Icon(asset.icon, color: asset.color))),
            ),
            const SizedBox(width: 9),
            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(asset.displayName.toUpperCase(), maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11)),
                Text(asset.symbol, style: TextStyle(color: kGreyText,
                  fontWeight: FontWeight.w600, fontSize: 10)),
                const SizedBox(height: 3),
                Text('${pnl >= 0 ? '+' : ''}\u0024${pnl.toStringAsFixed(2)}',
                  style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w800)),
              ])),
          ]),
        ),
      ),
    );
  }

  Widget _orderCard(OrderModel o, Color upColor, Color downColor) {
    final pnl = o.status == 'closed' ? o.pnl : null;
    final pnlColor = (pnl ?? 0) >= 0 ? upColor : downColor;
    final statusColor = o.status == 'closed' ? upColor
        : o.status == 'cancelled' ? Colors.grey : Theme.of(context).colorScheme.primary;
    final time = o.closedAt ?? o.createdAt ?? o.openedAt;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(_fmtDate(time), style: TextStyle(fontSize: 11, color: kGreyText)),
            const SizedBox(width: 8),
            Text(o.status.toUpperCase(), style: TextStyle(fontSize: 10,
              fontWeight: FontWeight.w700, color: statusColor)),
            const Spacer(),
            Text(pnl == null ? '—' :
              '${pnl >= 0 ? '+' : '-'}\u0024${pnl.abs().toStringAsFixed(2)}',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pnlColor)),
          ]),
          const SizedBox(height: 6),
          Text('${_symName(o.symbol)} ${o.side.toUpperCase()} ${formatSizeFor(o.symbol, o.size)}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('${o.status == 'pending' ? (o.pendingPrice?.toStringAsFixed(2) ?? '—') : (o.entryPrice?.toStringAsFixed(2) ?? '—')} → ${o.exitPrice?.toStringAsFixed(2) ?? (o.status == 'open' ? 'open' : '---')}',
            style: TextStyle(color: kGreyText, fontSize: 12)),
          const SizedBox(height: 6),
          Row(children: [
            Text('S/L: ${o.stopLoss ?? '-'}', style: const TextStyle(fontSize: 11)),
            const SizedBox(width: 12),
            Text('T/P: ${o.takeProfit ?? '-'}', style: const TextStyle(fontSize: 11)),
            const Spacer(),
            Text('Commission: \u0024${o.commission.toStringAsFixed(2)}',
              style: const TextStyle(fontSize: 11)),
          ]),
          if (o.status == 'open')
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              OutlinedButton(onPressed: () => _closeOrder(o), child: const Text('CLOSE')),
              const SizedBox(width: 8),
              OutlinedButton(onPressed: () => _editOrder(o), child: const Text('EDIT')),
            ]),
          if (o.status == 'pending')
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              OutlinedButton(onPressed: () => _cancelOrder(o), child: const Text('CANCEL')),
              const SizedBox(width: 8),
              OutlinedButton(onPressed: () => _editOrder(o), child: const Text('EDIT')),
            ]),
        ]),
      ),
    );
  }

  Future<void> _selectCustomRange() async {
    final now = DateTime.now();
    final initial = _customRange ?? DateTimeRange(
      start: DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6)),
      end: DateTime(now.year, now.month, now.day));
    final range = await showDateRangePicker(
      context: context, firstDate: DateTime(2000), lastDate: DateTime(now.year + 5),
      initialDateRange: initial, helpText: 'Select date range', saveText: 'Apply');
    if (!mounted || range == null) return;
    setState(() {
      _customRange = DateTimeRange(
        start: DateTime(range.start.year, range.start.month, range.start.day),
        end: DateTime(range.end.year, range.end.month, range.end.day, 23, 59, 59));
      _timeFilter = 'custom';
    });
  }

  double _dayProfitValue(List<OrderModel> orders) => orders
      .where((o) => o.status == 'closed')
      .fold<double>(0, (sum, o) => sum + (o.pnl ?? 0));

  String _dayProfit(List<OrderModel> orders) {
    final value = _dayProfitValue(orders);
    return '${value >= 0 ? '+' : ''}\u0024${value.toStringAsFixed(2)}';
  }

  String _dayLabel(DateTime day) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[day.month - 1]} ${day.day}';
  }

  String _shortDate(DateTime date) =>
      '${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}/${date.year}';


  bool _matchesTime(DateTime? time, DateTime now) {
    if (_timeFilter == 'all') return true;
    if (time == null) return false;
    final value = time.toLocal();
    switch (_timeFilter) {
      case 'today':
        return value.year == now.year && value.month == now.month && value.day == now.day;
      case 'week':
        return !value.isBefore(now.subtract(const Duration(days: 7)));
      case 'month':
        return !value.isBefore(DateTime(now.year, now.month, 1));
      case 'threemonths':
        return !value.isBefore(DateTime(now.year, now.month - 2, 1));
      case 'custom':
        final range = _customRange;
        return range != null && !value.isBefore(range.start) && !value.isAfter(range.end);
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
