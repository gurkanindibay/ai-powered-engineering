import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

void main() {
  test('when per_unit rows are present then only positive outstanding rows '
      'count as owing', () {
    final summary = DuesPeriodSummary.fromJson({
      'period_id': 'p1',
      'accrued': '1000.00',
      'collected': '600.00',
      'outstanding': '400.00',
      'per_unit': [
        {'unit_id': 'a', 'outstanding': '150.00'},
        {'unit_id': 'b', 'outstanding': '0.00'},
        {'unit_id': 'c', 'outstanding': '-20.00'},
        {'unit_id': 'd', 'outstanding': '250.00'},
      ],
    });

    expect(summary.unitsOwing, 2);
    expect(summary.accrued, Decimal.parse('1000.00'));
    expect(summary.collected, Decimal.parse('600.00'));
    expect(summary.outstanding, Decimal.parse('400.00'));
  });

  test('when per_unit is missing or not a list then no unit is owing', () {
    expect(DuesPeriodSummary.fromJson({'period_id': 'p1'}).unitsOwing, 0);
    expect(
      DuesPeriodSummary.fromJson({'period_id': 'p1', 'per_unit': 'x'})
          .unitsOwing,
      0,
    );
  });
}
