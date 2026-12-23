import 'package:decimal/decimal.dart';

/// Turkish wording for the months and percentages shown on finance screens.
const List<String> _trMonths = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];

/// `2026-09` as `Eylül 2026`; any other text is returned unchanged.
String trMonthLabel(String periodKey) {
  final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(periodKey);
  final month = match == null ? 0 : int.parse(match.group(2)!);
  if (month < 1 || month > 12) return periodKey;
  return '${_trMonths[month - 1]} ${match!.group(1)}';
}

/// `Eylül 2026` as `2026-09`, so file names sort by date.
String sortablePeriodKey(String periodName) {
  final parts = periodName.trim().split(' ');
  final month = _trMonths.indexOf(parts.first) + 1;
  if (parts.length != 2 || month == 0) {
    return periodName.trim().replaceAll(RegExp(r'[^A-Za-z0-9-]+'), '-');
  }
  return '${parts[1]}-${month.toString().padLeft(2, '0')}';
}

/// One decimal with a Turkish decimal comma, e.g. `%69,2`.
String trPercent(Decimal? value) => value == null
    ? '—'
    : '%${value.toStringAsFixed(1).replaceAll('.', ',')}';
