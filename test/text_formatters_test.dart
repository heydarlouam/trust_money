import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:trust_money/core/text_formatters.dart';

void main() {
  const fmt = NumericTextFormatter();
  const fmtDecimal = NumericTextFormatter(allowDecimal: true);

  TextEditingValue apply(TextInputFormatter f, String input) =>
      f.formatEditUpdate(
        const TextEditingValue(),
        TextEditingValue(text: input),
      );

  test('converts Persian digits to English', () {
    expect(apply(fmt, '۱۲۳۴۵۶۷۸۹۰').text, '1234567890');
  });

  test('converts Arabic-Indic digits to English', () {
    expect(apply(fmt, '٠١٢٣٤٥٦٧٨٩').text, '0123456789');
  });

  test('keeps English digits and strips non-numeric characters', () {
    expect(apply(fmt, 'abc 1,2!').text, '12');
    expect(apply(fmt, '12ab34').text, '1234');
  });

  test('decimal point is kept only when allowed and only once', () {
    expect(apply(fmt, '1.5').text, '15');
    expect(apply(fmtDecimal, '1.5').text, '1.5');
    expect(apply(fmtDecimal, '1.2.3').text, '1.23');
    expect(apply(fmt, '5.').text, '5');
  });

  test('mixed Persian/English input is fully normalized', () {
    expect(apply(fmtDecimal, '۱۲.5abc').text, '12.5');
  });
}
