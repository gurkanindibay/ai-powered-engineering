import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/tr_formats.dart';

void main() {
  test('when a period and a share are shown then Turkish wording is used', () {
    expect(trMonthLabel('2026-09'), 'Eylül 2026');
    expect(trMonthLabel('other'), 'other');
    expect(sortablePeriodKey('Eylül 2026'), '2026-09');
    expect(trPercent(Decimal.parse('69.2')), '%69,2');
    expect(trPercent(null), '—');
  });

  test('expense types, days and installment shares read as Turkish', () {
    expect(expenseTypeLabel('OPERATIONAL_DUES'), 'İşletme aidatı');
    expect(trDay('2026-11-19'), '19.11.2026');
    expect(trDayInTurkey('2026-12-31T21:20:00Z'), '01.01.2027');
    expect(trDayInTurkey('2026-12-31T20:59:00Z'), '31.12.2026');
    expect(trShare(Decimal.parse('33.33')), '%33,33');
    expect(trShare(Decimal.parse('25.00')), '%25');
  });
}
