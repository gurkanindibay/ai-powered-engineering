@Tags(['finance', 'core'])
library;

import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/payments/closed_month_notice.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

DuesPeriodItem _period(String name, String status) => DuesPeriodItem.fromJson({
  'id': name,
  'site_id': '1',
  'period_name': name,
  'due_date': '2026-09-10',
  'status': status,
});

void main() {
  // covers: SC-09-04-16
  test('a closed month names where the money is booked', () {
    final notice = closedMonthNotice(
      [_period('Eylül 2026', 'CLOSED'), _period('Kasım 2026', 'ACTIVE')],
      'Eylül 2026',
      DateTime(2026, 11, 19),
    );
    expect(notice, contains('Eylül 2026 dönemi kapalı'));
    expect(notice, contains('19.11.2026 tarihiyle Kasım 2026'));
    expect(
      closedMonthNotice(
        [_period('Kasım 2026', 'ACTIVE')],
        'Kasım 2026',
        DateTime(2026, 11, 19),
      ),
      isNull,
    );
  });

  // covers: SC-09-04-92
  test('the closed-month refusal names the month, not the period key', () {
    final message = PeriodRefusalCatalogue.forCode(
      PeriodRefusalCode.rc1,
      period: closedPeriodName(DateTime(2026, 9, 30)),
      valueDate: '30.09.2026',
    ).messageTr;
    expect(message, contains('Eylül 2026 kapalı'));
    expect(message, isNot(contains('2026-09')));
  });
}
