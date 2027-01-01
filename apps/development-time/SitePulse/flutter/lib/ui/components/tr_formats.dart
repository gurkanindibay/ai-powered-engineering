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

/// Exactly two decimals with a Turkish decimal comma, e.g. `%37,78`.
String trPercentFixed(Decimal value) =>
    '%${value.toStringAsFixed(2).replaceAll('.', ',')}';

/// A collection rate as every screen writes it: `%17,6`, and `%80` when whole.
String trRate(Decimal value) {
  final text = value.toStringAsFixed(1).replaceAll('.', ',');
  return '%${text.endsWith(',0') ? text.substring(0, text.length - 2) : text}';
}

/// The liability type code of a debt as the word shown to users.
String expenseTypeLabel(String code) => switch (code) {
  'CAPITAL_DUES' => 'Demirbaş aidatı',
  'OPERATIONAL_DUES' => 'İşletme aidatı',
  _ => 'Aidat',
};

/// An ISO day (`2026-11-19`) as `19.11.2026`; other text is returned unchanged.
String trDay(String day) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(day);
  return m == null ? day : '${m[3]}.${m[2]}.${m[1]}';
}

/// An ISO instant as the Turkish calendar day (UTC+3), formatted as dd.MM.yyyy.
String trDayInTurkey(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return trDay(value);
  final turkey = parsed.toUtc().add(const Duration(hours: 3));
  return trDay(turkey.toIso8601String());
}

/// A stored share percentage with up to two decimals, e.g. `%33,33` or `%25`.
String trShare(Decimal value) =>
    '%${value.toStringAsFixed(2).replaceAll('.', ',').replaceAll(RegExp(r',?0+$'), '')}';

/// The backend duplicate-unit refusal as `A Blok D:1, D:2 zaten var`.
String? trDuplicateUnitsRefusal(String text) {
  final match = RegExp(
    r'^Units already exist in block (.+?)(?: Blok)?: (\[\d+(?:,\s*\d+)*\])$',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return null;
  final block = match.group(1)!.trim();
  final blockLabel = block.toUpperCase().endsWith(' BLOK') ? block : '$block Blok';
  final numbers = RegExp(r'\d+')
      .allMatches(match.group(2)!)
      .map((m) => 'D:${m.group(0)}')
      .join(', ');
  return '$blockLabel $numbers zaten var';
}
