import 'dart:async';
import 'package:signalr_netcore/signalr_client.dart';

/// Singleton SignalR client for Biquote ticks.
///
/// Biquote exposes a SignalR hub at https://biquote.io/hubs/tick.
/// Server pushes `ReceiveTick` events for every subscribed symbol;
/// subscribe/unsubscribe are hub methods.
class BiquoteStreamService {
  static final BiquoteStreamService _instance = BiquoteStreamService._internal();
  factory BiquoteStreamService() => _instance;
  BiquoteStreamService._internal();

  HubConnection? _connection;
  StreamController<Map<String, dynamic>> _tickController =
      StreamController<Map<String, dynamic>>.broadcast();
  final Set<String> _subscribedSymbols = {};
  bool _isConnected = false;

  /// Stream of tick data. Each event is a map with at least:
  /// { symbol, bid, ask, mid, spread, dayDiffPercent, ... }
  ///
  /// Because this service is a singleton shared by multiple screens, the
  /// controller is recreated lazily if it was closed by [dispose] (e.g.
  /// when one screen disposes while another still needs live prices).
  Stream<Map<String, dynamic>> get tickStream =>
      _tickController.isClosed
          ? (_tickController = StreamController<Map<String, dynamic>>.broadcast())
              .stream
          : _tickController.stream;

  bool get isConnected => _isConnected;

  Future<void> connect() async {
    if (_isConnected) return;

    _connection = HubConnectionBuilder()
        .withUrl('https://biquote.io/hubs/tick')
        .withAutomaticReconnect()
        .build();

    _connection!.on('ReceiveTick', (args) {
      if (args == null || args.isEmpty) return;
      final data = args[0];
      if (data is Map<String, dynamic>) {
        _tickController.add(data);
      } else if (data is Map) {
        _tickController.add(Map<String, dynamic>.from(data));
      }
    });

    _connection!.onclose(({error}) {
      _isConnected = false;
    });

    _connection!.onreconnecting(({error}) {
      _isConnected = false;
    });

    _connection!.onreconnected(({connectionId}) {
      _isConnected = true;
      if (_subscribedSymbols.isNotEmpty) {
        _subscribeTo(_subscribedSymbols.toList());
      }
    });

    try {
      await _connection!.start();
      _isConnected = true;
      if (_subscribedSymbols.isNotEmpty) {
        await _subscribeTo(_subscribedSymbols.toList());
      }
    } catch (e) {
      _isConnected = false;
      rethrow;
    }
  }

  Future<void> subscribe(List<String> symbols) async {
    _subscribedSymbols.addAll(symbols);
    if (!_isConnected) {
      await connect();
    } else {
      await _subscribeTo(symbols);
    }
  }

  Future<void> unsubscribe(List<String> symbols) async {
    _subscribedSymbols.removeAll(symbols);
    if (_isConnected && _connection != null) {
      try {
        await _connection!.invoke('Unsubscribe', args: [symbols]);
      } catch (_) {}
    }
  }

  Future<void> _subscribeTo(List<String> symbols) async {
    if (_connection == null) return;
    try {
      await _connection!.invoke('Subscribe', args: [symbols]);
    } catch (_) {}
  }

  Future<void> dispose() async {
    await _connection?.stop();
    _isConnected = false;
    if (!_tickController.isClosed) {
      await _tickController.close();
    }
  }
}
