import 'dart:async';

/// Stub غیر-وب برای BiquoteStreamWeb.
///
/// پیاده‌سازی واقعی از `dart:js_interop` استفاده می‌کند که فقط روی Flutter
/// Web کامپایل می‌شود. در پلتفرم‌های غیر-وب، [BiquoteStreamService] از
/// SignalR Dart (`biquote_stream.dart`) استفاده می‌کند و این کلاس هرگز ساخته
/// نمی‌شود؛ تنها برای این وجود دارد که import شرطی در هر دو پلتفرم
/// کامپایل شود و API یکسان ارائه دهد.
class BiquoteStreamWeb {
  BiquoteStreamWeb._internal();
  factory BiquoteStreamWeb() => _instance;
  static final BiquoteStreamWeb _instance = BiquoteStreamWeb._internal();

  final StreamController<Map<String, dynamic>> _tickController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get tickStream => _tickController.stream;
  bool get isConnected => false;

  Future<void> connect() async {}
  Future<void> subscribe(List<String> symbols) async {}
  Future<void> unsubscribe(List<String> symbols) async {}
  Future<void> dispose() async {
    if (!_tickController.isClosed) {
      await _tickController.close();
    }
  }
}
