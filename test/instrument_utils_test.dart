import 'package:flutter_test/flutter_test.dart';
import 'package:trust_money/features/trading/instrument_utils.dart';

void main() {
  group('commissionEstimate — سناریوهای الزامی (فرمول سرور)', () {
    const cases = <(String, double, double)>[
      ('XAUUSD', 0.01, 0.40),
      ('XAUUSD', 0.02, 0.80),
      ('XAGUSD', 0.1, 4.00),
      ('XAGUSD', 0.2, 8.00),
      ('BTCUSD', 0.01, 0.40),
      ('BTCUSD', 0.02, 0.80),
      ('ETHUSD', 0.01, 0.40),
      ('ETHUSD', 0.02, 0.80),
      ('UKOIL', 0.01, 0.40),
      ('US30', 0.02, 0.80),
      ('USOIL', 0.03, 1.20),
    ];

    for (final c in cases) {
      test('${c.$1} size=${c.$2} → \$${c.$3}', () {
        expect(commissionEstimate(c.$1, c.$2), closeTo(c.$3, 1e-9));
      });
    }

    test('حجم نامعتبر عدد گمراه‌کننده نشان نمی‌دهد', () {
      expect(commissionEstimate('XAUUSD', 0), 0);
      expect(commissionEstimate('XAUUSD', -1), 0);
      expect(commissionEstimate('XAUUSD', double.nan), 0);
      expect(commissionEstimate('XAUUSD', double.infinity), 0);
      // نماد ناشناخته: به‌جای step_size فرضی، صفر برمی‌گرداند.
      expect(commissionEstimate('UNKNOWN', 0.01), 0);
    });

    test('حجم خارج از گام یا بیشتر از max_size تخمین معتبر تولید نمی‌کند', () {
      expect(commissionEstimate('XAUUSD', 0.015), 0); // بین 0.01 و 0.02
      expect(commissionEstimate('BTCUSD', 0.0001), 0); // کمتر از گام جدید 0.01
      expect(commissionEstimate('ETHUSD', 0.001), 0); // کمتر از گام جدید 0.01
      expect(commissionEstimate('XAUUSD', 1.01), 0); // بیشتر از max_size
      // نسخه null-safe نیز همین رفتار را دارد.
      expect(commissionEstimateOrNull('XAUUSD', 0.015), isNull);
      expect(commissionEstimateOrNull('BTCUSD', 0.0001), isNull);
      expect(commissionEstimateOrNull('ETHUSD', 0.001), isNull);
      expect(commissionEstimateOrNull('XAUUSD', 1.01), isNull);
      expect(commissionEstimateOrNull('XAUUSD', 0.02), closeTo(0.80, 1e-9));
    });
  });

  group('stepFrom — افزای/کاهش دقیقاً یک گام', () {
    final xau = kInstrumentSpecs['XAUUSD']!; // step 0.01 / max 1.00
    final btc = kInstrumentSpecs['BTCUSD']!; // step 0.01 / max 1.00

    test('افزایش دقیقاً یک step_size اضافه می‌کند', () {
      expect(stepFrom(0.01, 1, xau), closeTo(0.02, 1e-12));
      expect(stepFrom(0.01, 1, btc), closeTo(0.02, 1e-12));
    });

    test('کاهش دقیقاً یک step_size کم می‌کند', () {
      expect(stepFrom(0.03, -1, xau), closeTo(0.02, 1e-12));
      expect(stepFrom(0.03, -1, btc), closeTo(0.02, 1e-12));
    });

    test('حجم هیچ‌وقت از min_size پایین‌تر نمی‌رود', () {
      expect(stepFrom(0.01, -1, xau), closeTo(0.01, 1e-12));
      expect(stepFrom(0.005, -1, xau), closeTo(0.01, 1e-12));
      expect(stepFrom(0.01, -3, btc), closeTo(0.01, 1e-12));
    });

    test('حجم هیچ‌وقت از max_size بالاتر نمی‌رود', () {
      expect(stepFrom(0.99, 1, xau), closeTo(1.00, 1e-12));
      expect(stepFrom(1.00, 1, xau), closeTo(1.00, 1e-12));
      expect(stepFrom(1.00, 3, btc), closeTo(1.00, 1e-12));
      expect(stepFrom(1.05, -1, xau), closeTo(0.99, 1e-12));
    });

    test('چند گام پشت سر هم', () {
      expect(stepFrom(0.01, 3, xau), closeTo(0.04, 1e-12));
    });
  });

  group('decimalsForStep — تعداد اعشار متناسب با گام', () {
    test('گام‌های هفت نماد فعال همگی 0.01 هستند', () {
      for (final s in kInstrumentSpecs.values) {
        expect(decimalsForStep(s.stepSize), 2);
      }
      // تابع به‌طور مستقل برای هر گامی درست کار می‌کند.
      expect(decimalsForStep(0.0001), 4);
      expect(decimalsForStep(0.001), 3);
      expect(decimalsForStep(0.1), 1);
    });

    test('برای گام نامعتبر ایمن است', () {
      expect(decimalsForStep(0), 2);
      expect(decimalsForStep(-1), 2);
    });
  });

  group('isValidSize — اعتبارسنجی اولیه حجم', () {
    final eth = kInstrumentSpecs['ETHUSD']!; // min 0.01 / max 1.00 / step 0.01

    test('مضرب‌های صحیح گام پذیرفته می‌شوند', () {
      expect(isValidSize(0.01, eth), isTrue);
      expect(isValidSize(0.03, eth), isTrue);
      expect(isValidSize(1.00, eth), isTrue);
    });

    test(
      'صفر، منفی، کمتر از min_size، بیشتر از max_size و خارج از گام رد می‌شوند',
      () {
        expect(isValidSize(0, eth), isFalse);
        expect(isValidSize(-0.01, eth), isFalse);
        expect(isValidSize(0.005, eth), isFalse);
        expect(isValidSize(0.015, eth), isFalse);
        expect(isValidSize(1.01, eth), isFalse);
        expect(isValidSize(double.nan, eth), isFalse);
      },
    );
  });

  group('formatSizeFor / sizeText — قالب‌بندی نمایشی حجم', () {
    test('بر اساس گام همان نماد فرمت می‌شود', () {
      expect(formatSizeFor('BTCUSD', 0.01), '0.01');
      expect(formatSizeFor('ETHUSD', 0.02), '0.02');
      expect(formatSizeFor('XAUUSD', 0.01), '0.01');
      expect(formatSizeFor('US30', 0.02), '0.02');
      expect(formatSizeFor('XAGUSD', 0.1), '0.10');
      expect(formatSizeFor('XAGUSD', 0.2), '0.20');
    });

    test(
      'برای نماد ناشناخته بدون crash با حفظ دقت واقعی نمایش داده می‌شود',
      () {
        expect(formatSizeFor('UNKNOWN', 0.0001), '0.0001');
        expect(formatSizeFor('UNKNOWN', 0.01), '0.01');
      },
    );
  });

  group(
    'formatSizeFor — نمایش سفارش‌های تاریخی (قبل از یکپارچه‌سازی step_size)',
    () {
      test('BTCUSD قدیمی با حجم 0.0001 بدون گرد شدن نمایش داده می‌شود', () {
        expect(formatSizeFor('BTCUSD', 0.0001), '0.0001');
      });

      test('ETHUSD قدیمی با حجم 0.001 بدون گرد شدن نمایش داده می‌شود', () {
        expect(formatSizeFor('ETHUSD', 0.001), '0.001');
      });

      test('XAGUSD قدیمی با حجم 0.1 نمایش داده می‌شود', () {
        // 0.1 با قوانین فعلی هم عدد صحیحی از گام 0.01 است؛ پس با دقت گام
        // (۲ رقم) نمایش داده می‌شود.
        expect(formatSizeFor('XAGUSD', 0.1), '0.10');
      });

      test(
        'حجم‌های تاریخی که با گام فعلی هم‌راستا نیستند دقت خود را حفظ می‌کنند',
        () {
          expect(formatSizeFor('XAUUSD', 0.0001), '0.0001');
          expect(formatSizeFor('XAUUSD', 0.001), '0.001');
          expect(formatSizeFor('BTCUSD', 0.0015), '0.0015');
          expect(formatSizeFor('ETHUSD', 0.0002), '0.0002');
        },
      );

      test('حجم‌های جدید مطابق قوانین فعلی نمایش داده می‌شوند', () {
        expect(formatSizeFor('BTCUSD', 0.01), '0.01');
        expect(formatSizeFor('ETHUSD', 1.00), '1.00');
        expect(formatSizeFor('XAUUSD', 0.5), '0.50');
        expect(formatSizeFor('USOIL', 0.03), '0.03');
      });

      test('حجم صفر/نامعتبر خطا تولید نمی‌کند', () {
        expect(formatSizeFor('XAUUSD', 0), '0');
        expect(formatSizeFor('XAUUSD', -0.0001), '-0.0001');
      });
    },
  );

  group('محافظت در برابر ورودی‌های نامعتبر', () {
    final xau = kInstrumentSpecs['XAUUSD']!;
    final badSpec = const InstrumentSpec(
      minSize: 0,
      maxSize: 1.00,
      stepSize: 0.01,
    );
    final nanSpec = const InstrumentSpec(
      minSize: double.nan,
      maxSize: 1.00,
      stepSize: 0.01,
    );
    final minMaxSpec = const InstrumentSpec(
      minSize: 1.00,
      maxSize: 0.01,
      stepSize: 0.01,
    );

    test('stepFrom با current نامتناهی رفتار قابل پیش‌بینی دارد', () {
      expect(stepFrom(double.nan, 1, xau), closeTo(0.01, 1e-12));
      expect(stepFrom(double.infinity, 1, xau), closeTo(0.01, 1e-12));
      expect(stepFrom(double.nan, -1, xau), closeTo(0.01, 1e-12));
      expect(stepFrom(double.infinity, -1, xau), closeTo(0.01, 1e-12));
    });

    test('مشخصات نامعتبر باعث اعتبارسنجی اشتباه نمی‌شود', () {
      expect(isValidSize(0.01, badSpec), isFalse);
      expect(isValidSize(0.01, nanSpec), isFalse);
      expect(isValidSize(0.5, minMaxSpec), isFalse);
      expect(isValidInstrumentSpec(badSpec), isFalse);
      expect(isValidInstrumentSpec(nanSpec), isFalse);
      expect(isValidInstrumentSpec(minMaxSpec), isFalse);
      expect(isValidInstrumentSpec(xau), isTrue);
      // با مشخصات نامعتبر، amount از بدون تغییر برمی‌گردد.
      expect(stepFrom(0.02, 1, badSpec), 0.02);
      expect(stepFrom(0.02, 1, nanSpec), 0.02);
      expect(stepFrom(0.02, 1, minMaxSpec), 0.02);
    });

    test('قوانین هفت نماد یکسان و هماهنگ با Supabase هستند', () {
      const names = [
        'BTCUSD',
        'ETHUSD',
        'UKOIL',
        'US30',
        'USOIL',
        'XAGUSD',
        'XAUUSD',
      ];
      for (final name in names) {
        final spec = kInstrumentSpecs[name]!;
        expect(spec.minSize, 0.01, reason: '$name min_size');
        expect(spec.maxSize, 1.00, reason: '$name max_size');
        expect(spec.stepSize, 0.01, reason: '$name step_size');
      }
    });
  });

  group('livePnlEstimate — تخمین نمایشی PnL لحظه‌ای', () {
    test('خرید: سود وقتی قیمت بالاتر از ورود است', () {
      expect(
        livePnlEstimate(
          entryPrice: 2000,
          currentPrice: 2010,
          size: 0.1,
          contractSize: 100,
          isBuy: true,
        ),
        closeTo(100, 1e-9),
      );
    });

    test('خرید: ضرر وقتی قیمت پایین‌تر است', () {
      expect(
        livePnlEstimate(
          entryPrice: 2000,
          currentPrice: 1990,
          size: 0.1,
          contractSize: 100,
          isBuy: true,
        ),
        closeTo(-100, 1e-9),
      );
    });

    test('فروش: جهت معکوس است', () {
      expect(
        livePnlEstimate(
          entryPrice: 2000,
          currentPrice: 1990,
          size: 0.1,
          contractSize: 100,
          isBuy: false,
        ),
        closeTo(100, 1e-9),
      );
    });

    test('ورودی‌های نامعتبر → null (UI «—» نمایش می‌دهد)', () {
      expect(
        livePnlEstimate(
          entryPrice: double.nan,
          currentPrice: 2000,
          size: 0.1,
          contractSize: 100,
          isBuy: true,
        ),
        isNull,
      );
      expect(
        livePnlEstimate(
          entryPrice: 2000,
          currentPrice: double.infinity,
          size: 0.1,
          contractSize: 100,
          isBuy: true,
        ),
        isNull,
      );
      expect(
        livePnlEstimate(
          entryPrice: 2000,
          currentPrice: 2000,
          size: 0,
          contractSize: 100,
          isBuy: true,
        ),
        isNull,
      );
      expect(
        livePnlEstimate(
          entryPrice: 2000,
          currentPrice: 2000,
          size: 0.1,
          contractSize: 0,
          isBuy: true,
        ),
        isNull,
      );
      expect(
        livePnlEstimate(
          entryPrice: 2000,
          currentPrice: 2000,
          size: -0.1,
          contractSize: 100,
          isBuy: true,
        ),
        isNull,
      );
    });
  });
}
