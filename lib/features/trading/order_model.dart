/// Parses numeric JSON values returned as either JSON numbers or numeric strings.
/// Runflare/PostgREST deployments may serialize PostgreSQL numeric columns as strings.
double? parseApiDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

int? parseApiInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? double.tryParse(value.trim())?.toInt();
  return null;
}

/// مدل سفارش — تنها منبع حقیقت برای نمایش سفارش‌ها در UI.
/// همه فیلدهای عددی nullable با fallback امن پارس می‌شوند تا سفارش‌های
/// pending (که entry_price ندارند و فقط pending_price دارند) خطا نیندازند.
class OrderModel {
  final String id;
  final String userId;
  final String symbol;
  final String side;
  final String orderType;
  final double size;

  /// قیمت ورود — در دیتابیس nullable است (مثلاً سفارش‌های pending هنوز
  /// پر نشده‌اند). null به معنای «قیمت ورود موجود نیست» است، نه صفر.
  final double? entryPrice;

  /// فقط برای سفارش‌های pending (Limit/Stop)
  final double? pendingPrice;

  /// قیمت خروج: ستون فعلی قطعی `closed_price` است؛ اگر null بود، از
  /// `exit_price` خوانده می‌شود (هر دو در قرارداد جدول orders موجودند).
  final double? exitPrice;

  final double? takeProfit;
  final double? stopLoss;
  final String status;
  final double? pnl;
  final double commission;
  final int leverage;
  final double margin;

  /// زمان ساخت — در دیتابیس nullable است؛ null یعنی زمان واقعی در دسترس
  /// نیست (fallback فقط برای جلوگیری از crash است، نه زمان واقعی).
  final DateTime? createdAt;

  final DateTime? closedAt;

  OrderModel({
    required this.id,
    required this.userId,
    required this.symbol,
    required this.side,
    required this.orderType,
    required this.size,
    this.entryPrice,
    this.pendingPrice,
    this.exitPrice,
    this.takeProfit,
    this.stopLoss,
    required this.status,
    this.pnl,
    required this.commission,
    this.leverage = 1,
    this.margin = 0,
    this.createdAt,
    this.closedAt,
  });

  static String _str(dynamic v, [String fallback = '']) =>
      v is String ? v : fallback;

  static DateTime? _parseDate(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    return DateTime.tryParse(v.toString());
  }

  factory OrderModel.fromJson(Map<String, dynamic> json) {
    final size = parseApiDouble(json['size']) ?? 0.0;
    final entryPrice = parseApiDouble(json['entry_price']);
    final pendingPrice = parseApiDouble(json['pending_price']);
    // اولویت فعلی مدل: closed_price؛ در نبود آن، exit_price.
    final exitPrice =
        parseApiDouble(json['closed_price']) ??
        parseApiDouble(json['exit_price']);
    final takeProfit = parseApiDouble(json['take_profit']);
    final stopLoss = parseApiDouble(json['stop_loss']);
    final pnl = parseApiDouble(json['pnl']);
    final commission = parseApiDouble(json['commission']) ?? 0.0;
    final leverage = parseApiInt(json['leverage']) ?? 1;
    final margin = parseApiDouble(json['margin']) ?? 0.0;

    return OrderModel(
      id: _str(json['id']),
      userId: _str(json['user_id']),
      symbol: _str(json['symbol']),
      side: _str(json['side']),
      orderType: _str(json['order_type'], 'market'),
      size: size,
      entryPrice: entryPrice,
      pendingPrice: pendingPrice,
      exitPrice: exitPrice,
      takeProfit: takeProfit,
      stopLoss: stopLoss,
      status: _str(json['status'], 'open'),
      pnl: pnl,
      commission: commission,
      leverage: leverage,
      margin: margin,
      createdAt: _parseDate(json['created_at']),
      closedAt: _parseDate(json['closed_at']),
    );
  }
}
