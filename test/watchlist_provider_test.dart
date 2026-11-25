import 'package:flutter_test/flutter_test.dart';

import 'package:trust_money/features/watchlist/watchlist_provider.dart';

void main() {
  group('WatchlistProvider', () {
    test('applyTick updates the per-symbol cell notifier', () {
      final provider = WatchlistProvider();
      final cell = provider.cellNotifier('XAUUSD');
      expect(cell.value, (null, null));

      provider.applyTick('XAUUSD', 2500.5, marketState: 'open');
      expect(cell.value.$1, 2500.5);
      expect(cell.value.$2, 'open');

      provider.dispose();
    });

    test('repeated identical ticks do not notify', () {
      final provider = WatchlistProvider();
      final cell = provider.cellNotifier('BTCUSD');
      provider.applyTick('BTCUSD', 100.0);

      var notified = 0;
      cell.addListener(() => notified++);

      // Same price and same state: nothing should change.
      provider.applyTick('BTCUSD', 100.0);
      expect(notified, 0);

      // Real change: the notifier fires exactly once.
      provider.applyTick('BTCUSD', 101.0);
      expect(notified, 1);

      provider.dispose();
    });

    test('stale flag sets the closed state', () {
      final provider = WatchlistProvider();
      final cell = provider.cellNotifier('US30');

      provider.applyTick('US30', 42000, stale: true);
      expect(cell.value.$2, 'closed');

      provider.dispose();
    });

    test('setSparkline stores data and notifies listeners', () {
      final provider = WatchlistProvider();
      var notified = 0;
      provider.addListener(() => notified++);

      provider.setSparkline('ETHUSD', [1, 2, 3]);
      expect(provider.sparklines['ETHUSD'], [1, 2, 3]);
      expect(notified, 1);

      provider.dispose();
    });
  });
}
