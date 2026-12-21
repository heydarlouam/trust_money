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

  final DateTime? openedAt;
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
    this.openedAt,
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
    final size = (json['size'] as num?)?.toDouble() ?? 0.0;
    final entryPrice = (json['entry_price'] as num?)?.toDouble();
    final pendingPrice = (json['pending_price'] as num?)?.toDouble();
    // اولویت فعلی مدل: closed_price؛ در نبود آن، exit_price.
    final exitPrice =
        (json['closed_price'] as num?)?.toDouble() ??
        (json['exit_price'] as num?)?.toDouble();
    final takeProfit = (json['take_profit'] as num?)?.toDouble();
    final stopLoss = (json['stop_loss'] as num?)?.toDouble();
    final pnl = (json['pnl'] as num?)?.toDouble();
    final commission = (json['commission'] as num?)?.toDouble() ?? 0.0;
    final leverage = (json['leverage'] as num?)?.toInt() ?? 1;
    final margin = (json['margin'] as num?)?.toDouble() ?? 0.0;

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
      createdAt: _parseDate(json['created_at'] ?? json['createdAt']),
      // Only accept an explicit execution/open timestamp here. created_at
      // is order submission time and can be earlier than a pending fill.
      openedAt: _parseDate(
        json['openTime'] ?? json['open_time'] ?? json['opened_at'] ?? json['openedAt'],
      ),
      closedAt: _parseDate(
        json['closeTime'] ?? json['close_time'] ?? json['closed_at'] ?? json['closedAt'],
      ),
    );
  }
}
