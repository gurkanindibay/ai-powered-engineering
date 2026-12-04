import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_data/data/mappers/site_manager_overview_mapper.dart';

void main() {
  group('parseSiteManagerOverview', () {
    test('uses the first available period when selected period is empty', () {
      final overview = parseSiteManagerOverview({
        'selected_period': '',
        'available_periods': ['October 2026', 'November 2026'],
      }, currentFlatCount: 0);

      expect(overview.selectedPeriod, 'October 2026');
      expect(overview.availablePeriods, ['October 2026', 'November 2026']);
    });

    test('drops duplicate block and unit rows when deriving advance total', () {
      final overview = parseSiteManagerOverview({
        'summary': {'total_advance_balance': '0.00'},
        'flats': [
          {
            'id': 'flat-a-1',
            'block': 'A Blok',
            'unit_no': 1,
            'advance_balance': '100.00',
          },
          {
            'id': 'flat-a-1-duplicate',
            'block': 'A',
            'unit_no': 1,
            'advance_balance': '900.00',
          },
          {
            'id': 'flat-b-2',
            'block': 'B Blok',
            'unit_no': 2,
            'advance_balance': '50.00',
          },
        ],
      }, currentFlatCount: 0);

      expect(overview.flats, hasLength(2));
      expect(overview.summary?.totalAdvanceBalance, Decimal.parse('150.00'));
    });
  });
}
