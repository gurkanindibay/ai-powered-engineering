import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

void main() {
  group('Dues period accrual progress', () {
    // covers: SC-07-07-05
    test('fully accrued open period cannot accrue again', () {
      final period = DuesPeriodItem.fromJson({
        'id': '42',
        'site_id': 'site-1',
        'period_name': 'Aralık 2026',
        'due_date': '2026-12-15',
        'status': 'OPEN',
        'accrued_units_count': 12,
        'total_units_count': 12,
      });

      expect(period.isFullyAccrued, isTrue);
      expect(period.canAccrue, isFalse);
      expect(period.accrualProgressLabel, contains('12/12'));
    });

    test('partially accrued open period remains actionable', () {
      final period = DuesPeriodItem.fromJson({
        'id': '43',
        'site_id': 'site-1',
        'period_name': 'Kasım 2026',
        'due_date': '2026-11-15',
        'status': 'OPEN',
        'accrued_units_count': 10,
        'total_units_count': 12,
      });

      expect(period.isPartiallyAccrued, isTrue);
      expect(period.canAccrue, isTrue);
      expect(period.accrualProgressLabel, contains('10/12'));
    });

    test(
      'closed period cannot accrue even when some unit charges are missing',
      () {
        final period = DuesPeriodItem.fromJson({
          'id': '44',
          'site_id': 'site-1',
          'period_name': 'Ekim 2026',
          'due_date': '2026-10-15',
          'status': 'CLOSED',
          'accrued_units_count': 10,
          'total_units_count': 12,
        });

        expect(period.canAccrue, isFalse);
      },
    );
  });
}
