import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:flutter/foundation.dart' show debugPrint;

/// Wrapper برای SignalR JavaScript در Flutter Web.
///
/// از کتابخانه رسمی مایکروسافت (@microsoft/signalr) که در web/index.html
/// لود می‌شود استفاده می‌کند (window.signalR).
///
/// نکته مهم: کلاس‌های جاوااسکریپت مانند [HubConnectionBuilder] فقط با `new`
/// ساخته می‌شوند و dart:js_interop امکان فراخوانی مستقیم سازنده را ندارد.
/// بنابراین ساخت connection از طریق helper کوچک جاوااسکریپت
/// (window.__trustMoneySignalR.createConnection) انجام می‌شود.

extension type _JsHubConnection._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> start();
  external void on(String methodName, JSFunction callback);
  external void onreconnected(JSFunction callback);
  external void onreconnecting(JSFunction callback);
  external void onclose(JSFunction callback);
  external JSPromise<JSAny?> invoke(String methodName, JSArray<JSAny?> args);
  external JSPromise<JSAny?> stop();
}

class BiquoteStreamWeb {
  static final BiquoteStreamWeb _instance = BiquoteStreamWeb._internal();
  factory BiquoteStreamWeb() => _instance;
  BiquoteStreamWeb._internal();

  static const String _helperGlobal = '__trustMoneySignalR';

  _JsHubConnection? _connection;
  Future<void>? _connecting;
  StreamController<Map<String, dynamic>> _tickController =
      StreamController<Map<String, dynamic>>.broadcast();
  bool _disposed = false;

  void _ensureController() {
    if (_tickController.isClosed) {
      _tickController = StreamController<Map<String, dynamic>>.broadcast();
    }
    _disposed = false;
  }

  /// نمادهای خواسته‌شده توسط کل اپ (union خواسته همه صفحات).
  final Set<String> _desired = {};

  /// نمادهایی که در جلسه فعلی اتصال واقعاً روی سیم Subscribe شده‌اند.
  final Set<String> _subscribed = {};

  /// شمارنده و آخرین زمان tick به تفکیک نماد (لاگ تشخیصی).
  final Map<String, int> _tickCounts = {};
  final Map<String, DateTime> _lastTickAt = {};

  bool _isConnected = false;

  /// سری‌سازی عملیات wire تا هیچ دو عملیات Subscribe/Unsubscribe
  /// هم‌زمان و تکراری روی سیم نرود.
  Future<void> _wireQueue = Future.value();

  Future<void> _enqueueWire(Future<void> Function() op) {
    final next = _wireQueue.then((_) => op());
    _wireQueue = next.catchError((_) {});
    return next;
  }

  Stream<Map<String, dynamic>> get tickStream {
    _ensureController();
    return _tickController.stream;
  }
  bool get isConnected => _isConnected;

  /// برقراری اتصال SignalR.
  ///
  /// هم‌زمان ایمن: اگر اتصالی در جریان باشد همان Future برگردانده می‌شود
  /// تا چند اتصال هم‌زمان ساخته نشود.
  Future<void> connect() async {
    _ensureController();
    if (_disposed) return;
    if (_isConnected) return;
    // اگر اتصالی وجود دارد (مثلاً در حال reconnect خودکار) اتصال جدید نساز.
    if (_connection != null) return;
    final inFlight = _connecting;
    if (inFlight != null) return inFlight;

    final connectFuture = _doConnect();
    _connecting = connectFuture;
    try {
      await connectFuture;
    } finally {
      _connecting = null;
    }
  }

  Future<void> _doConnect() async {
    // گرفتن helper و signalR از window
    final helper = globalContext[_helperGlobal];
    if (helper == null) {
      debugPrint(
        'BiquoteStreamWeb: __trustMoneySignalR missing. Check index.html.',
      );
      return;
    }
    final createFn = (helper as JSObject)['createConnection'] as JSFunction?;
    if (createFn == null) {
      debugPrint('BiquoteStreamWeb: createConnection missing on helper.');
      return;
    }

    try {
      // معادل: new signalR.HubConnectionBuilder().withUrl('https://biquote.io/hubs/tick')
      //        .withAutomaticReconnect().build()
      final connObj = createFn.callAsFunction() as JSObject?;
      if (connObj == null) {
        debugPrint('BiquoteStreamWeb: failed to construct HubConnection.');
        return;
      }
      final conn = _JsHubConnection._(connObj);
      _connection = conn;

      // گوش دادن به رویداد ReceiveTick
      final onTick = ((JSAny? tick) {
        if (tick == null) return;
        try {
          final obj = (tick as JSObject).dartify();
          if (obj is Map) {
            final map = Map<String, dynamic>.from(obj);
            final sym = map['symbol'] as String?;
            if (sym != null) {
              _tickCounts[sym] = (_tickCounts[sym] ?? 0) + 1;
              _lastTickAt[sym] = DateTime.now();
              final total = _tickCounts.values.fold<int>(0, (a, b) => a + b);
              if (total <= 6 || total % 50 == 0) {
                final parts = _tickCounts.entries
                    .map((e) {
                      final last = _lastTickAt[e.key]!;
                      final hm = last.toIso8601String().substring(11, 19);
                      return '${e.key}=#${e.value}(last $hm)';
                    })
                    .join(', ');
                debugPrint('BiquoteStreamWeb ticks ($total): $parts');
              }
            }
            if (!_tickController.isClosed) _tickController.add(map);
          } else {
            debugPrint('BiquoteStreamWeb: unexpected tick payload: $obj');
          }
        } catch (e) {
          debugPrint('BiquoteStreamWeb: error parsing tick: $e');
        }
      }).toJS;
      conn.on('ReceiveTick', onTick);

      // گزارش وضعیت اتصال و اشتراک مجدد پس از reconnect
      conn.onreconnected(
        ((JSAny? _) {
          _isConnected = true;
          debugPrint('BiquoteStreamWeb: reconnected');
          _resubscribeAllAfterConnect();
        }).toJS,
      );
      conn.onreconnecting(
        ((JSAny? _) {
          _isConnected = false;
          debugPrint('BiquoteStreamWeb: reconnecting');
        }).toJS,
      );
      conn.onclose(
        ((JSAny? _) {
          _isConnected = false;
          _connection = null;
          _subscribed.clear();
          debugPrint('BiquoteStreamWeb: connection closed');
        }).toJS,
      );

      await conn.start().toDart;
      _isConnected = true;
      debugPrint('BiquoteStreamWeb: connected');

      // اشتراک همه نمادهای خواسته‌شده
      await _resubscribeAllAfterConnect();
    } catch (e) {
      _isConnected = false;
      _connection = null;
      debugPrint('BiquoteStreamWeb connect failed: $e');
      rethrow;
    }
  }

  Future<void> subscribe(List<String> symbols) async {
    if (symbols.isEmpty) return;
    // فقط نمادهایی که برای اولین بار خواسته شده‌اند.
    final added = <String>[];
    for (final s in symbols) {
      if (_desired.add(s)) added.add(s);
    }
    final toWire = added.where((s) => !_subscribed.contains(s)).toList();
    if (toWire.isEmpty) return;
    if (_isConnected) {
      await _wireSubscribe(toWire);
    } else if (_connection == null) {
      await connect();
      // پس از connect، همه _desired ارسال می‌شود.
    }
    // در غیر این صورت: اتصال در حال برقراری/reconnect است؛ desired ثبت شد و
    // بلافاصله پس از وصل شدن (onreconnected) ارسال می‌شود.
  }

  Future<void> unsubscribe(List<String> symbols) async {
    if (symbols.isEmpty) return;
    _desired.removeAll(symbols);
    if (!_isConnected) return;
    await _enqueueWire(() async {
      // محاسبه در داخل صف تا با عملیات هم‌زمان دیگر تداخل نکند.
      final toRemove = symbols.where(_subscribed.contains).toList();
      if (toRemove.isEmpty) return;
      try {
        final jsList = toRemove.map((s) => s.toJS).toList().toJS;
        await _connection!.invoke('Unsubscribe', [jsList].toJS).toDart;
        _subscribed.removeAll(toRemove);
        debugPrint('BiquoteStreamWeb: unsubscribed $toRemove');
      } catch (e) {
        debugPrint('BiquoteStreamWeb unsubscribe failed: $e');
      }
    });
  }

  Future<void> _resubscribeAllAfterConnect() async {
    _subscribed.clear();
    final all = _desired.toList();
    if (all.isEmpty) return;
    await _wireSubscribe(all);
  }

  Future<void> _wireSubscribe(List<String> symbols) async {
    if (symbols.isEmpty) return;
    final conn = _connection;
    if (conn == null) return;
    await _enqueueWire(() async {
      try {
        final jsList = symbols.map((s) => s.toJS).toList().toJS;
        await conn.invoke('Subscribe', [jsList].toJS).toDart;
        _subscribed.addAll(symbols);
        debugPrint('BiquoteStreamWeb: subscribed to $symbols');
      } catch (e) {
        debugPrint('BiquoteStreamWeb subscribe failed: $e');
      }
    });
  }

  /// This service is app-scoped and shared by multiple screens. Disposing a
  /// screen must not call this method; it is reserved for explicit app shutdown.
  Future<void> dispose() async {
    _disposed = true;
    final connection = _connection;
    _connection = null;
    _isConnected = false;
    _subscribed.clear();
    _desired.clear();
    if (connection != null) {
      try {
        await connection.stop().toDart;
      } catch (_) {
        // A failed stop must not prevent local cleanup.
      }
    }
    if (!_tickController.isClosed) await _tickController.close();
  }
}
