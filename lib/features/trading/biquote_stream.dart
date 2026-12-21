import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:signalr_netcore/signalr_client.dart';
import 'biquote_stream_web_stub.dart'
    if (dart.library.js_interop) 'biquote_stream_web.dart';

/// Singleton SignalR client for Biquote ticks.
///
/// Biquote exposes a SignalR hub at https://biquote.io/hubs/tick.
/// Server pushes `ReceiveTick` events for every subscribed symbol;
/// subscribe/unsubscribe are hub methods.
class BiquoteStreamService {
  static final BiquoteStreamService _instance =
      BiquoteStreamService._internal();
  factory BiquoteStreamService() => _instance;
  BiquoteStreamService._internal();

  HubConnection? _connection;
  StreamController<Map<String, dynamic>> _tickController =
      StreamController<Map<String, dynamic>>.broadcast();

  /// نمادهای خواسته‌شده توسط کل اپ (union خواسته همه صفحات).
  final Set<String> _desired = {};

  /// نمادهایی که در جلسه فعلی اتصال واقعاً روی سیم Subscribe شده‌اند.
  final Set<String> _subscribed = {};
  bool _isConnected = false;
  Future<void>? _connecting;
  final BiquoteStreamWeb _webStream = BiquoteStreamWeb();

  /// Stream of tick data. Each event is a map with at least:
  /// { symbol, bid, ask, mid, spread, dayDiffPercent, ... }
  ///
  /// Because this service is a singleton shared by multiple screens, the
  /// controller is recreated lazily if it was closed by [dispose] (e.g.
  /// when one screen disposes while another still needs live prices).
  Stream<Map<String, dynamic>> get tickStream {
    if (!kIsWeb && _tickController.isClosed) {
      // اگر dispose() قبلاً controller را بسته باشد، یک controller تازه
      // می‌سازیم تا stream مربوط به صفحه‌ای که هنوز به آن نیاز دارد
      // (singleton مشترک) دوباره قابل استفاده باشد.
      _tickController = StreamController<Map<String, dynamic>>.broadcast();
    }
    return kIsWeb ? _webStream.tickStream : _tickController.stream;
  }

  bool get isConnected => kIsWeb ? _webStream.isConnected : _isConnected;

  Future<void> connect() async {
    final pending = _connecting;
    if (pending != null) return pending;
    if (kIsWeb) {
      final future = _webStream.connect();
      _connecting = future;
      try {
        await future;
      } finally {
        if (identical(_connecting, future)) _connecting = null;
      }
      return;
    }
    if (_isConnected) return;
    if (_connection != null) return; // reconnect خودکار در جریان است.

    final future = _connectNative();
    _connecting = future;
    try {
      await future;
    } finally {
      if (identical(_connecting, future)) _connecting = null;
    }
  }

  Future<void> _connectNative() async {
    if (_isConnected || _connection != null) return;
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
      _connection = null;
      _subscribed.clear();
    });

    _connection!.onreconnecting(({error}) {
      _isConnected = false;
    });

    _connection!.onreconnected(({connectionId}) {
      _isConnected = true;
      _resubscribeAllAfterConnect();
    });

    try {
      await _connection!.start();
      _isConnected = true;
      await _resubscribeAllAfterConnect();
    } catch (e) {
      _isConnected = false;
      // پس از شروع ناموفق، اتصال را null می‌کنیم تا تلاش بعدی بتواند
      // دوباره connection بسازد (در غیر این صورت برای همیشه stuck می‌ماند).
      _connection = null;
      _subscribed.clear();
      rethrow;
    }
  }

  Future<void> subscribe(List<String> symbols) async {
    if (kIsWeb) {
      await _webStream.subscribe(symbols);
      return;
    }
    if (symbols.isEmpty) return;
    // فقط نمادهایی که برای اولین بار خواسته شده‌اند.
    final added = <String>[];
    for (final s in symbols) {
      if (_desired.add(s)) added.add(s);
    }
    final toWire = added.where((s) => !_subscribed.contains(s)).toList();
    if (toWire.isEmpty) return;
    if (_isConnected) {
      await _subscribeTo(toWire);
    } else if (_connection == null) {
      await connect();
      // پس از connect، همه _desired ارسال می‌شود.
    }
  }

  Future<void> unsubscribe(List<String> symbols) async {
    if (kIsWeb) {
      await _webStream.unsubscribe(symbols);
      return;
    }
    if (symbols.isEmpty) return;
    _desired.removeAll(symbols);
    if (!_isConnected || _connection == null) return;
    // محاسبه بعد از بررسی وضعیت؛ عملیات هم‌زمان با صف ساده نمی‌تواند
    // دو بار یکسان بفرستد چون وضعیت _subscribed قبل از invoke بررسی می‌شود.
    final toRemove = symbols.where(_subscribed.contains).toList();
    if (toRemove.isEmpty) return;
    try {
      await _connection!.invoke('Unsubscribe', args: [toRemove]);
      _subscribed.removeAll(toRemove);
    } catch (_) {}
  }

  Future<void> _resubscribeAllAfterConnect() async {
    _subscribed.clear();
    final all = _desired.toList();
    if (all.isEmpty) return;
    await _subscribeTo(all);
  }

  Future<void> _subscribeTo(List<String> symbols) async {
    if (symbols.isEmpty) return;
    final conn = _connection;
    if (conn == null) return;
    try {
      await conn.invoke('Subscribe', args: [symbols]);
      _subscribed.addAll(symbols);
    } catch (_) {}
  }

  /// App-scoped singleton: do not call from an individual screen's dispose.
  Future<void> dispose() async {
    final connection = _connection;
    _connection = null;
    _isConnected = false;
    _subscribed.clear();
    _desired.clear();
    if (connection != null) {
      try {
        await connection.stop();
      } catch (_) {}
    }
    if (!kIsWeb && !_tickController.isClosed) {
      await _tickController.close();
    }
  }
}
