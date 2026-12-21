import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:swm_chart/swm_chart.dart';

import 'package:trust_money/features/trading/biquote_stream.dart';
import 'package:trust_money/features/trading/trading_data.dart';
import 'package:trust_money/features/watchlist/watchlist_provider.dart';

class WatchlistScreen extends StatelessWidget {
  const WatchlistScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => WatchlistProvider()),
        // `selection` (AssetSelection) is a shared app-wide ChangeNotifier
        // (used by both Trading and Watchlist); expose it here so this screen
        // can watch it via context.
        ChangeNotifierProvider.value(value: selection),
      ],
      child: const _WatchlistShell(),
    );
  }
}

class _WatchlistShell extends StatefulWidget {
  const _WatchlistShell();

  @override
  State<_WatchlistShell> createState() => _WatchlistShellState();
}

class _WatchlistShellState extends State<_WatchlistShell> {
  final BiquoteStreamService _stream = BiquoteStreamService();
  StreamSubscription<Map<String, dynamic>>? _tickSub;
  Timer? _sparkTimer;

  @override
  void initState() {
    super.initState();
    _loadSparklines();
    _connectStream();
    _sparkTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _loadSparklines(),
    );
  }

  Future<void> _loadSparklines() async {
    final provider = context.read<WatchlistProvider>();
    await Future.wait([
      for (final a in kAssets)
        BiquoteService.fetchCandles(
          symbol: a.symbol,
          interval: '30m',
          limit: 48,
        ).then((data) {
          if (data.bars.length < 2 || !mounted) return;
          provider.setSparkline(a.symbol, [for (final b in data.bars) b.close]);
        }),
    ]);
  }

  Future<void> _connectStream() async {
    final provider = context.read<WatchlistProvider>();
    try {
      _tickSub?.cancel();
      _tickSub = _stream.tickStream.listen((tick) {
        provider.applyTick(
          tick['symbol'] as String? ?? '',
          (tick['mid'] as num?)?.toDouble(),
          marketState: tick['marketState'] as String?,
          stale: tick['stale'] == true,
        );
      });
      await _stream.connect();
      await _stream.subscribe(kAssets.map((a) => a.symbol).toList());
    } catch (e) {
      // Non-Runflare diagnostic logging disabled.
    }
  }

  @override
  void dispose() {
    _tickSub?.cancel();
    // _stream.dispose(); → حذف شد: سرویس Singleton است و اتصال
    // WebSocket مشترک نباید با dispose شدن یک صفحه قطع شود.
    _sparkTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.watch<WatchlistProvider>();
    final selected = context.watch<AssetSelection>().asset;
    final selectedIndex = kAssets.indexWhere(
      (a) => a.symbol == selected.symbol,
    );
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
                ValueListenableBuilder<(double?, String?)>(
                  valueListenable: provider.cellNotifier(selected.symbol),
                  builder: (context, cell, _) {
                    final price =
                        cell.$1 ?? provider.sparklines[selected.symbol]?.last;
                    return Text(
                      price == null
                          ? '---'
                          : price.toStringAsFixed(
                              pricePrecision(selected.symbol),
                            ),
                      style: theme.textTheme.bodySmall,
                    );
                  },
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
    final provider = context.read<WatchlistProvider>();
    final isSelected = context.watch<AssetSelection>().asset.symbol == a.symbol;
    Widget trailing = ValueListenableBuilder<(double?, String?)>(
      valueListenable: provider.cellNotifier(a.symbol),
      builder: (context, cell, _) {
        final prices = provider.sparklines[a.symbol];
        final price = cell.$1 ?? prices?.last;
        if (prices == null || price == null) {
          return const Text('---');
        }
        final change = (price - prices.first) / prices.first * 100;
        final up = change >= 0;
        final color = up ? kSparklineUpColor : kSparklineDownColor;
        return Row(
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
                  if (cell.$2 == 'closed')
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
      },
    );

    return ListTile(
      selected: isSelected,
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
