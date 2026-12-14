import 'package:intl/intl.dart';

final NumberFormat _krwFmt = NumberFormat('#,##0', 'en_US');
final NumberFormat _usdFmt = NumberFormat('#,##0.00', 'en_US');
final NumberFormat _intFmt = NumberFormat('#,##0', 'en_US');

double? toDoubleOrNull(Object? value) {
  if (value == null) return null;
  if (value is num) return value.isNaN ? null : value.toDouble();
  final s = value.toString().trim();
  if (s.isEmpty) return null;
  return double.tryParse(s);
}

String formatKrw(Object? value) {
  final n = toDoubleOrNull(value);
  if (n == null) return '-';
  return '${_krwFmt.format(n.round())}원';
}

String formatUsd(Object? value) {
  final n = toDoubleOrNull(value);
  if (n == null) return '-';
  return '\$${_usdFmt.format(n)}';
}

String formatMoney(Object? value, [String currency = 'USD']) {
  return currency.toUpperCase() == 'KRW' ? formatKrw(value) : formatUsd(value);
}

String formatSignedMoney(Object? value, [String currency = 'USD']) {
  final n = toDoubleOrNull(value);
  if (n == null) return '-';
  final abs = n.abs();
  final formatted = currency.toUpperCase() == 'KRW'
      ? '${_krwFmt.format(abs.round())}원'
      : '\$${_usdFmt.format(abs)}';
  if (n > 0) return '+$formatted';
  if (n < 0) return '-$formatted';
  return formatted;
}

String formatChangeArrow(Object? value, [String currency = 'USD']) {
  final n = toDoubleOrNull(value);
  if (n == null) return '';
  final abs = n.abs();
  final formatted = currency.toUpperCase() == 'KRW'
      ? '${_krwFmt.format(abs.round())}원'
      : '\$${_usdFmt.format(abs)}';
  if (n > 0) return '▲ $formatted';
  if (n < 0) return '▼ $formatted';
  return formatted;
}

/// Formats a decimal ratio (e.g. 0.1234 -> "+12.34%").
String formatRatioPercent(Object? ratio) {
  final n = toDoubleOrNull(ratio);
  if (n == null) return '';
  final pct = n * 100;
  final sign = pct > 0 ? '+' : '';
  return '$sign${pct.toStringAsFixed(2)}%';
}

/// Formats an already-percentage value (e.g. 5.23 -> "+5.23%").
String formatSignedPercent(Object? percent) {
  final n = toDoubleOrNull(percent);
  if (n == null) return '';
  final sign = n > 0 ? '+' : '';
  return '$sign${n.toStringAsFixed(2)}%';
}

String formatQuantity(Object? qty) {
  final n = toDoubleOrNull(qty);
  if (n == null) return '-';
  if (n == n.truncateToDouble()) {
    return '${_intFmt.format(n.toInt())}주';
  }
  final fixed = n.toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'), '');
  return '$fixed주';
}

String formatVolume(Object? volume) {
  final n = toDoubleOrNull(volume);
  if (n == null) return '-';
  return _intFmt.format(n.round());
}

String formatTimeOnly(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return iso;
  return DateFormat('HH:mm:ss').format(dt);
}

String formatDateTimeShort(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return iso;
  return DateFormat('yyyy.MM.dd HH:mm').format(dt);
}

String formatCandleLabel(String timestamp, String interval) {
  if (timestamp.isEmpty) return '';
  if (interval == '1d') {
    return timestamp.length >= 10 ? timestamp.substring(0, 10) : timestamp;
  }
  final dt = DateTime.tryParse(timestamp)?.toLocal();
  if (dt == null) return timestamp;
  return DateFormat('MM/dd HH:mm').format(dt);
}
