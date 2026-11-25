import 'package:flutter/services.dart';

/// Restricts a text field to numeric input written in English (Latin) digits.
///
/// - Persian (۰-۹) and Arabic-Indic (٠-٩) digits are automatically converted
///   to English digits (0-9).
/// - Any other character (letters, spaces, symbols) is removed, so only
///   English digits can ever appear in the field.
/// - When [allowDecimal] is true, a single decimal point ('.') is allowed.
class NumericTextFormatter extends TextInputFormatter {
  const NumericTextFormatter({this.allowDecimal = false});

  final bool allowDecimal;

  static const _persianDigits = '۰۱۲۳۴۵۶۷۸۹';
  static const _arabicIndicDigits = '٠١٢٣٤٥٦٧٨٩';
  static const _englishDigits = '0123456789';

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final buffer = StringBuffer();
    var hasDot = false;
    for (final rune in newValue.text.runes) {
      final ch = String.fromCharCode(rune);
      final p = _persianDigits.indexOf(ch);
      final a = _arabicIndicDigits.indexOf(ch);
      if (p >= 0) {
        buffer.write(_englishDigits[p]);
      } else if (a >= 0) {
        buffer.write(_englishDigits[a]);
      } else if (ch == '.') {
        if (allowDecimal && !hasDot) {
          buffer.write(ch);
          hasDot = true;
        }
      } else {
        final code = ch.codeUnitAt(0);
        if (code >= 0x30 && code <= 0x39) {
          buffer.write(ch);
        }
        // Any other character is dropped.
      }
    }
    final text = buffer.toString();
    final offset = text.length < newValue.selection.baseOffset
        ? text.length
        : newValue.selection.baseOffset;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}
