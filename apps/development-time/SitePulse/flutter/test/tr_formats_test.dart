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
}
