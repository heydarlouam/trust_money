import 'package:flutter/foundation.dart';

/// Live price & market-state state for the watchlist.
///
/// One [ValueNotifier] per symbol allows individual rows to rebuild only
/// when their own symbol ticks, instead of rebuilding the whole screen on
/// every price update.
class WatchlistProvider extends ChangeNotifier {
  final Map<String, List<double>> _sparklines = {};
  final Map<String, double> _last = {};
  final Map<String, String> _marketStates = {};
  final Map<String, ValueNotifier<(double?, String?)>> _cellNotifiers = {};

  Map<String, List<double>> get sparklines => _sparklines;

  double? lastPrice(String symbol) => _last[symbol];

  ValueNotifier<(double?, String?)> cellNotifier(String symbol) =>
      _cellNotifiers.putIfAbsent(symbol, () => ValueNotifier((null, null)));

  /// Applies one BiQuote tick. No-ops when nothing actually changed.
  void applyTick(
    String symbol,
    double? mid, {
    String? marketState,
    bool stale = false,
  }) {
    var changed = false;
    if (mid != null && mid > 0 && mid != _last[symbol]) {
      _last[symbol] = mid;
      changed = true;
    }
    // Mirror the original screen logic: a market state wins; `stale` only
    // applies when no explicit state is present.
    final resolved = marketState ?? (stale ? 'closed' : null);
    if (resolved != null && resolved != _marketStates[symbol]) {
      _marketStates[symbol] = resolved;
      changed = true;
    }
    if (changed) {
      cellNotifier(symbol).value = (_last[symbol], _marketStates[symbol]);
    }
  }

  void setSparkline(String symbol, List<double> closes) {
    _sparklines[symbol] = closes;
    notifyListeners();
  }

  @override
  void dispose() {
    for (final notifier in _cellNotifiers.values) {
      notifier.dispose();
    }
    super.dispose();
  }
}
