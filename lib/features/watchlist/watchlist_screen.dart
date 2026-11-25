import 'dart:async';

import 'package:flutter/material.dart';
import 'package:swm_chart/swm_chart.dart';

import 'package:trust_money/features/trading/biquote_stream.dart';
import 'package:trust_money/features/trading/trading_data.dart';

class WatchlistScreen extends StatefulWidget {
  const WatchlistScreen({super.key});
  @override
  State<WatchlistScreen> createState() => _WatchlistScreenState();
}

class _WatchlistScreenState extends State<WatchlistScreen> {
  final Map<String, List<double>> _prices = {};
  final Map<String, double> _last = {};
  final Map<String, String> _marketStates = {};
  final BiquoteStreamService _stream = BiquoteStreamService();
  StreamSubscription<Map<String, dynamic>>? _tickSub;
  Timer? _sparkTimer;

  @override
  void initState() {
    super.initState();
    selection.addListener(_onSelection);
    _loadSparklines();
    _connectStream();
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

  Future<void> _connectStream() async {
    try {
      _tickSub?.cancel();
      _tickSub = _stream.tickStream.listen((tick) {
        final symbol = tick['symbol'] as String?;
        if (symbol == null) return;
        final state = tick['marketState'] as String?;
        if (state != null) {
          _marketStates[symbol] = state;
        } else if (tick['stale'] == true) {
          _marketStates[symbol] = 'closed';
        }
        final mid = (tick['mid'] as num?)?.toDouble();
        if (mid != null && mid > 0 && mounted) {
          setState(() => _last[symbol] = mid);
        }
      });
      await _stream.connect();
      await _stream.subscribe(kAssets.map((a) => a.symbol).toList());
    } catch (e) {
      debugPrint('Watchlist stream failed: $e');
    }
  }

  @override
  void dispose() {
    selection.removeListener(_onSelection);
    _tickSub?.cancel();
    // _stream.dispose(); → حذف شد: سرویس Singleton است و اتصال
    // WebSocket مشترک نباید با dispose شدن یک صفحه قطع شود.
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
                if (_marketStates[a.symbol] == 'closed')
                  Text(
                    'Closed',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.orange,
                    ),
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
                  errorBuilder: (_, _, _) =>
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
                            errorBuilder: (_, _, _) =>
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
                            errorBuilder: (_, _, _) => Icon(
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
