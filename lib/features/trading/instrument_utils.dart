/// مشخصات نمادهای معاملاتی و کمک‌کننده‌های مستقل مربوط به حجم و کمیسیون
/// تخمینی.
///
/// این ماژول فقط منطق نمایشی/تخمینی دارد و برای تست واحد نیازی به راه‌اندازی
/// Supabase ندارد. مرجع قطعی مالی و اعتبارسنجی نهایی همچنان Supabase است.
library;

/// مشخصات معامله هر نماد — مطابق جدول `instruments` در Supabase.
class InstrumentSpec {
  const InstrumentSpec({
    required this.minSize,
    required this.maxSize,
    required this.stepSize,
  });

  /// کوچک‌ترین حجم قابل ثبت (min_size).
  final double minSize;

  /// بزرگ‌ترین حجم قابل ثبت (max_size).
  final double maxSize;

  /// گام حجم (step_size) — کمیسیون واقعی در Supabase بر اساس همین گام
  /// محاسبه می‌شود: Commission = (OrderSize / step_size) × 0.40
  final double stepSize;
}

/// مقادیر ثابت تأییدشده — دقیقاً منطبق بر جدول `instruments` Supabase.
/// زمانی که بارگذاری زنده در دسترس نباشد به‌عنوان fallback استفاده می‌شود.
const Map<String, InstrumentSpec> kInstrumentSpecs = {
  'BTCUSD': InstrumentSpec(minSize: 0.01, maxSize: 1.00, stepSize: 0.01),
  'ETHUSD': InstrumentSpec(minSize: 0.01, maxSize: 1.00, stepSize: 0.01),
  'UKOIL': InstrumentSpec(minSize: 0.01, maxSize: 1.00, stepSize: 0.01),
  'US30': InstrumentSpec(minSize: 0.01, maxSize: 1.00, stepSize: 0.01),
  'USOIL': InstrumentSpec(minSize: 0.01, maxSize: 1.00, stepSize: 0.01),
  'XAGUSD': InstrumentSpec(minSize: 0.01, maxSize: 1.00, stepSize: 0.01),
  'XAUUSD': InstrumentSpec(minSize: 0.01, maxSize: 1.00, stepSize: 0.01),
};

/// مشخصاتی که در زمان اجرا از جدول `instruments` خوانده شده‌اند؛ در صورت
/// موفقیت بر مقادیر ثابت مقدم‌اند.
final Map<String, InstrumentSpec> _runtimeInstrumentSpecs = {};

/// مشخصات نماد؛ اگر نماد ناشناخته باشد `null` برمی‌گرداند (سکوت نمی‌کند تا
/// از یک step_size فرضی استفاده نشود).
InstrumentSpec? instrumentSpecFor(String symbol) =>
    _runtimeInstrumentSpecs[symbol] ?? kInstrumentSpecs[symbol];

/// جایگزینی مشخصات بارگذاری‌شده از Supabase (در صورت موفقیت).
void applyRuntimeInstrumentSpecs(Map<String, InstrumentSpec> specs) {
  _runtimeInstrumentSpecs
    ..clear()
    ..addAll(specs);
}

/// تعداد رقم اعشار لازم برای نمایش مقادیر بر اساس گام نماد.
int decimalsForStep(double step) {
  if (!(step > 0)) return 2;
  final s = step.toString();
  final i = s.indexOf('.');
  return i < 0 ? 0 : s.length - i - 1;
}

/// آیا مشخصات نماد سالم است؟ هر سه فیلد باید مثبت و متناهی باشند و
/// max_size نباید از min_size کوچک‌تر باشد.
bool isValidInstrumentSpec(InstrumentSpec spec) {
  return spec.minSize.isFinite &&
      spec.minSize > 0 &&
      spec.maxSize.isFinite &&
      spec.maxSize > 0 &&
      spec.maxSize >= spec.minSize &&
      spec.stepSize.isFinite &&
      spec.stepSize > 0;
}

/// کمیسیون تخمینی برای نمایش در UI — هماهنگ با فرمول سرور:
/// `Commission = (OrderSize / InstrumentStepSize) × 0.40`
///
/// فقط یک تخمین نمایشی است؛ هرگز در ثبت سفارش یا محاسبات مالی استفاده
/// نمی‌شود. برای حجم نامعتبر (صفر، منفی، NaN، Infinity، نماد ناشناخته یا
/// خارج از گام step_size) صفر برمی‌گرداند تا عدد گمراه‌کننده نمایش داده نشود.
double commissionEstimate(String symbol, double lots) =>
    commissionEstimateOrNull(symbol, lots) ?? 0;

/// مثل [commissionEstimate] اما برای حجم نامعتبر `null` برمی‌گرداند تا UI
/// بتواند «—» نمایش دهد.
double? commissionEstimateOrNull(String symbol, double lots) {
  final spec = instrumentSpecFor(symbol);
  if (spec == null) return null;
  if (!isValidSize(lots, spec)) return null;
  return (lots / spec.stepSize) * 0.40;
}

/// اعمال [steps] گام (امضادار) روی حجم فعلی؛ هرگز از min_size کمتر و از
/// max_size بیشتر نمی‌شود. اگر حجم فعلی نامتناهی/منفی باشد از صفر شروع
/// می‌شود؛ اگر از max_size بیشتر باشد ابتدا به max_size محدود می‌شود؛ اگر
/// مشخصات نماد نامعتبر باشد حجم بدون تغییر برمی‌گردد.
double stepFrom(double current, int steps, InstrumentSpec spec) {
  if (!isValidInstrumentSpec(spec)) return current;
  var base = current;
  if (!base.isFinite || base < 0) base = 0;
  if (base > spec.maxSize) base = spec.maxSize;
  final v = base + steps * spec.stepSize;
  if (v < spec.minSize) return spec.minSize;
  if (v > spec.maxSize) return spec.maxSize;
  return v;
}

/// اعتبارسنجی اولیه حجم مطابق مشخصات نماد (min_size / max_size / step_size).
/// فقط برای تجربه کاربری است؛ اعتبارسنجی نهایی بر عهده RPC `place_order` است.
/// با مشخصات نامعتبر همیشه false برمی‌گرداند تا اعتبارسنجی اشتباه رخ ندهد.
bool isValidSize(double lots, InstrumentSpec spec) {
  if (!isValidInstrumentSpec(spec)) return false;
  if (!lots.isFinite || lots <= 0) return false;
  if (lots < spec.minSize || lots > spec.maxSize) return false;
  final steps = lots / spec.stepSize;
  return (steps - steps.roundToDouble()).abs() <= 1e-9;
}

/// تخمین نمایشی PnL لحظه‌ای برای یک پوزیشن باز — فرمول همراستا با موتور:
/// `PnL = (قیمت فعلی - قیمت ورود) × حجم × contract_size` (با جهت خرید/فروش).
/// فقط برای نمایش است؛ مقدار مرجع قطعی همچنان سمت موتور/Supabase محاسبه
/// می‌شود. اگر هر ورودی نامعتبر باشد `null` برمی‌گرداند تا UI «—» نمایش دهد.
double? livePnlEstimate({
  required double entryPrice,
  required double currentPrice,
  required double size,
  required double contractSize,
  required bool isBuy,
}) {
  if (!entryPrice.isFinite || !currentPrice.isFinite) return null;
  if (!size.isFinite || size <= 0) return null;
  if (!contractSize.isFinite || contractSize <= 0) return null;
  final diff = currentPrice - entryPrice;
  final raw = diff * size * contractSize;
  return isBuy ? raw : -raw;
}

/// قالب‌بندی نمایشی یک مقدار حجم با دقت متناسب با گام نماد.
String sizeText(double size, double stepSize) =>
    size.toStringAsFixed(decimalsForStep(stepSize));

/// سقف ارقام اعشاری برای نمایش دقیق حجم‌های تاریخی بدون گرد شدن. کوچک‌ترین
/// گام ثبت‌شده در تاریخ این برنامه 0.0001 بوده؛ ۴ رقم کفایت می‌کند اما برای
/// اطمینان از عدم گرد شدن هر مقدار ضمنی، ۶ رقم در نظر گرفته شده است.
const int _kMaxDisplayDecimals = 6;

/// کوچک‌ترین تعداد ارقام اعشاری لازم برای نمایش دقیق [value] بدون گرد شدن
/// (تا سقف [_kMaxDisplayDecimals]).
int _decimalsNeeded(double value) {
  for (var n = 0; n <= _kMaxDisplayDecimals; n++) {
    if (double.parse(value.toStringAsFixed(n)) == value) return n;
  }
  return _kMaxDisplayDecimals;
}

/// قالب‌بندی حجم با حفظ دقت واقعی مقدار (بدون گرد شدن).
String _preservePrecision(double size) =>
    size.toStringAsFixed(_decimalsNeeded(size));

/// قالب‌بندی نمایشی حجم سفارش (فقط نمایش؛ مقدار واقعی تغییری نمی‌کند).
///
/// - حجم‌های جدید (هم‌راستا با مشخصات فعلی نماد) با دقت گام همان نماد نمایش
///   داده می‌شوند (مثلاً 0.01، 1.00).
/// - سفارش‌های تاریخی که قبل از یکپارچه‌سازی step_size ثبت شده‌اند و با گام
///   فعلی هم‌راستا نیستند (مثلاً BTCUSD با 0.0001 یا ETHUSD با 0.001)
///   دقیقاً با همان دقت ثبت‌شده نمایش داده می‌شوند تا اعشار آن‌ها گرد یا حذف
///   نشود.
String formatSizeFor(String symbol, double size) {
  final spec = instrumentSpecFor(symbol);
  if (spec == null) return _preservePrecision(size);
  if (isValidSize(size, spec)) return sizeText(size, spec.stepSize);
  return _preservePrecision(size);
}
