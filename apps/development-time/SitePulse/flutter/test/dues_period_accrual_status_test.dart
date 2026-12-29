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

    // covers: SC-07-07-06
    test('skipped units do not leave a completed period actionable', () {
      final period = DuesPeriodItem.fromJson({
        'id': '45',
        'site_id': 'site-1',
        'period_name': 'Eylül 2026',
        'due_date': '2026-09-15',
        'status': 'OPEN',
        'accrued_units_count': 11,
        'total_units_count': 12,
        'skipped_units_count': 1,
      });

      expect(period.isFullyAccrued, isTrue);
      expect(period.canAccrue, isFalse);
      expect(period.accrualProgressLabel, contains('1 daire atlandı'));
    });

    test('period with 0 billed units stays accruable even after prior skipped attempt', () {
      final period = DuesPeriodItem.fromJson({
        'id': '46',
        'site_id': 'site-1',
        'period_name': 'Ağustos 2026',
        'due_date': '2026-08-15',
        'status': 'OPEN',
        'accrued_units_count': 0,
        'total_units_count': 12,
        'skipped_units_count': 12,
      });

      expect(period.hasNoChargeableUnits, isTrue);
      expect(period.canAccrue, isTrue);
      expect(period.accrualActionLabel, 'Tahakkuk et');
      expect(period.accrualProgressLabel, contains('12 daire atlandı'));
    });

    test('period lookup is shared by action state and label', () {
      final period = DuesPeriodItem.fromJson({
        'id': '47',
        'site_id': 'site-1',
        'period_name': 'Temmuz 2026',
        'due_date': '2026-07-15',
        'status': 'OPEN',
        'accrued_units_count': 12,
        'total_units_count': 12,
      });

      expect(findDuesPeriod([period], 'Temmuz 2026'), same(period));
      expect(canAccrueDuesPeriod([period], 'Temmuz 2026'), isFalse);
      expect(
        duesPeriodAccrualActionLabel([period], 'Temmuz 2026'),
        'Tüm daireler tahakkuk edildi',
      );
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

    test('a vacant unit without an accrual is not called partial', () {
      final period = DuesPeriodItem.fromJson({
        'status': 'ACTIVE',
        'accrued_units_count': 6,
        'total_units_count': 7,
        'vacant_unaccrued_units_count': 1,
      });
      expect(
        period.accrualProgressLabel,
        'Aktif daireler tahakkuk edildi · 6/6 aktif daire · 1 boş daire tahakkuksuz',
      );
      expect(period.accrualActionLabel, 'Boş daireleri tahakkuk et');
      expect(period.canAccrue, isTrue);
    });
  });
}
