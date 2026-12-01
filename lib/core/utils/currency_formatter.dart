import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

String formatRupiah(int number) {
  return NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  ).format(number);
}

String formatDate(DateTime date) {
  return DateFormat('dd MMM yyyy', 'id_ID').format(date);
}

String formatNumberId(int number) {
  return NumberFormat.decimalPattern('id_ID').format(number);
}

int parseFormattedAmount(String text) {
  final digitsOnly = text.replaceAll(RegExp(r'[^0-9]'), '');
  if (digitsOnly.isEmpty) return 0;
  return int.tryParse(digitsOnly) ?? 0;
}

/// Formats an integer amount into compact Indonesian shorthand (e.g. 1.5jt, 70k).
String formatCompactNumber(int value) {
  final abs = value.abs();
  final sign = value < 0 ? '-' : '';
  if (abs >= 1000000) {
    final val = abs / 1000000;
    final formatted = val.toStringAsFixed(val.truncateToDouble() == val ? 0 : 1);
    return '$sign${formatted}jt';
  }
  if (abs >= 1000) {
    final val = abs / 1000;
    final formatted = val.toStringAsFixed(val.truncateToDouble() == val ? 0 : 1);
    return '$sign${formatted}k';
  }
  return '$sign$abs';
}

/// Formats numeric text input with Indonesian dot thousand separators (e.g. 500.000).
class ThousandsSeparatorInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      return const TextEditingValue(text: '');
    }
    final value = int.tryParse(digits) ?? 0;
    final formatted = formatNumberId(value);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}
