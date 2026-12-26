import 'package:decimal/decimal.dart';

import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/opening_balance_models.dart';

const _months = [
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

/// "1 Mayıs 2026".
String dayTitle(DateTime date) =>
    '${date.day} ${_months[date.month - 1]} ${date.year}';

/// "Mayıs 2026" for a `yyyy-MM` key.
String monthKeyTitle(String key) {
  final parts = key.split('-');
  final month = parts.length == 2 ? int.tryParse(parts[1]) : null;
  if (month == null || month < 1 || month > 12) return key;
  return '${_months[month - 1]} ${parts[0]}';
}

/// The first fiscal year of an opening date, as shown in step 1.
String firstYearText(DateTime date, int startMonth) {
  final year = firstFiscalYear(date, startMonth);
  return 'İlk mali yıl ${year.year}: ${dayTitle(year.start)} – '
      '${dayTitle(year.end)}';
}

/// An amount as typed text, without the currency sign.
String amountText(Decimal amount) =>
    amount.toStringAsFixed(2).replaceAll('.', ',');

String openingUnitLabel(OpeningUnit unit) =>
    unitLabel(unit.block, unit.unitNumber);

/// One line of a flat's list: what it is and, for a debt, its month and due date.
String openingLineTitle(OpeningLine line) => [
  line.isDebt ? openingDebtLabel : 'Devir alacağı',
  line.debtor.label,
  if (line.periodKey != null) monthKeyTitle(line.periodKey!),
  if (line.dueDate != null) 'vade ${screenDate(line.dueDate!)}',
].join(' · ');
