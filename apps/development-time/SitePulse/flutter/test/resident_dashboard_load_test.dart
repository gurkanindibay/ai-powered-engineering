// A dashboard response that is slow to arrive must still reach the resident: the
// web app can stall for seconds at start-up, and a dropped response left a debtor
// looking at a zero balance.
@Tags(['finance'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

const _dashboard = {
  'total_debt': '1423.33',
  'is_overdue': true,
  'advance_payment': '0',
  'dues': [
    {
      'id': '1',
      'period': 'Eylül 2026',
      'principal_amount': '1400.00',
      'delay_penalty': '23.33',
      'total_amount': '1423.33',
      'due_date': '2026-11-16',
      'days_overdue': 10,
      'status': 'OVERDUE',
    },
  ],
  'transactions': [
    {
      'id': '1',
      'title': 'Eylül 2026 Aidatı',
      'subtitle': '',
      'amount': '1400.00',
      'date': '16.11.2026',
      'is_credit': false,
    },
  ],
};

void main() {
  late http.Client previous;
  setUp(() {
    previous = ApiClient.transport;
    ApiClient.clearSession();
  });
  tearDown(() {
    ApiClient.clearSession();
    ApiClient.transport = previous;
  });

  // covers: SC-01-03-03
  testWidgets(
    'a dashboard response slower than five seconds is still applied',
    (tester) async {
      ApiClient.transport = MockClient((request) async {
        if (!request.url.path.endsWith('/dashboard')) {
          return http.Response('[]', 200);
        }
        await Future<void>.delayed(const Duration(seconds: 7));
        return http.Response.bytes(utf8.encode(jsonEncode(_dashboard)), 200);
      });
      final controller = DashboardController(isTestMode: true);
      controller.setActiveUnitForTesting(ApartmentUnit.empty.copyWith(id: '1'));

      final fetch = controller.fetchResidentDashboard('1');
      await tester.pump(const Duration(seconds: 6));
      expect(controller.residentDashboardLoad.isAnswered('1'), isFalse);

      await tester.pump(const Duration(seconds: 2));
      await fetch;
      expect(controller.residentDashboardLoad.isAnswered('1'), isTrue);
      expect(controller.primaryDues.totalAmount, Decimal.parse('1423.33'));
      expect(controller.accountTransactions, hasLength(1));

      controller.dispose();
      await tester.pump(const Duration(seconds: 30));
    },
  );

  testWidgets('a server error does not count as an answer', (tester) async {
    ApiClient.transport = MockClient((request) async {
      return request.url.path.endsWith('/dashboard')
          ? http.Response('', 500)
          : http.Response('[]', 200);
    });
    final controller = DashboardController(isTestMode: true);
    controller.setActiveUnitForTesting(ApartmentUnit.empty.copyWith(id: '1'));

    await controller.fetchResidentDashboard('1');
    expect(controller.residentDashboardLoad.isAnswered('1'), isFalse);

    controller.dispose();
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('a refused dashboard request counts as answered', (tester) async {
    // A former tenant is refused the unit dashboard; the home will not change.
    ApiClient.transport = MockClient((request) async {
      return request.url.path.endsWith('/dashboard')
          ? http.Response('{}', 404)
          : http.Response('[]', 200);
    });
    final controller = DashboardController(isTestMode: true);
    controller.setActiveUnitForTesting(ApartmentUnit.empty.copyWith(id: '1'));
    var notified = false;

    final fetch = controller.fetchResidentDashboard('1');
    controller.addListener(() {
      if (controller.residentDashboardLoad.isAnswered('1')) notified = true;
    });
    await fetch;
    expect(controller.residentDashboardLoad.isAnswered('1'), isTrue);
    expect(notified, isTrue);
    expect(controller.primaryDues.totalAmount, Decimal.zero);
    expect(controller.accountTransactions, isEmpty);

    controller.dispose();
    await tester.pump(const Duration(seconds: 30));
  });
}
