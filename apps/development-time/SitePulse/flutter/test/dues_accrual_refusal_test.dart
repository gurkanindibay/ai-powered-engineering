import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';

void main() {
  late http.Client previous;
  setUp(() => previous = ApiClient.transport);
  tearDown(() => ApiClient.transport = previous);

  test('when accrual is refused with RC-3 then the result carries the '
      'catalogue text', () async {
    ApiClient.transport = MockClient(
      (request) async => http.Response(
        json.encode({
          'error': {
            'code': 'CONFLICT',
            'message':
                'RC-3 (CL-1): An earlier billing period cannot be accrued '
                'after a later period is closed',
          },
        }),
        409,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );

    final result = await DashboardController(
      startAuthenticated: true,
    ).accrueMonthlyDues(period: 'Ağustos 2026', siteId: 's1');

    expect(
      result['message'],
      PeriodRefusalCatalogue.forCode(PeriodRefusalCode.rc3).messageTr,
    );
  });
}
