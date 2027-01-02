// A dashboard response that is slow to arrive must still reach the resident: the
// web app can stall for seconds at start-up, and a dropped response left a debtor
// looking at a zero balance.
@Tags(['finance'])
library;

import 'dart:convert';
import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/outstanding_dues.dart';
import 'package:sitepulse/ui/dashboard/views/resident_home_view.dart';
import 'package:sitepulse_data/data/services/resident_dashboard_cache.dart';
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
  // covers: SC-09-04-20
  test(
    'checkout preserves the debtor when owner and joint balances coexist',
    () {
      Map<String, dynamic> due(String id, String? role) => {
        'id': id,
        'period': 'Eylül 2026',
        'principal_amount': '100.00',
        'total_amount': '100.00',
        'due_date': '2026-11-16',
        'status': 'PENDING',
        if (role != null) 'debtor_type': role,
      };
      final snapshot = ResidentDashboardSnapshot.fromJson({
        'jointly_liable_total': '200.00',
        'dues': [
          due('owner', 'OWNER'),
          due('tenant', 'TENANT'),
          due('legacy', null),
          due('unknown', 'UNKNOWN'),
        ],
      }, '14');
      bool targetsTenant(int index, {bool owner = true}) =>
          paysJointTenantLiability(
            isOwner: owner,
            dues: snapshot.dues[index],
            jointlyLiableTotal: snapshot.jointlyLiableTotal,
          );
      expect(snapshot.dues[0].debtorType, DebtorType.owner);
      expect(snapshot.dues[1].debtorType, DebtorType.tenant);
      expect(targetsTenant(0), isFalse);
      expect(targetsTenant(1), isTrue);
      expect(targetsTenant(1, owner: false), isFalse);
      expect(targetsTenant(2), isFalse);
      expect(targetsTenant(3), isFalse);
    },
  );

  test(
    'dashboard title format resolves a block and unit after the last separator',
    () {
      final snapshot = ResidentDashboardSnapshot.fromJson({
        'site_title': 'Site • Phase 2 • A Blok D:1',
        'dues': [],
      }, '72');
      final unit = snapshot.applyToUnit(ApartmentUnit.empty.copyWith(id: '72'));
      expect(unit.siteName, 'Site • Phase 2');
      expect(unit.displayLabel, 'A Blok D:1');
    },
  );
  late http.Client previous;
  setUp(() {
    previous = ApiClient.transport;
    ApiClient.clearSession();
  });
  tearDown(() {
    ApiClient.clearSession();
    ApiClient.transport = previous;
  });

  // covers: SC-04-07-06
  test('only a live household confirmation enables invitations', () async {
    var response = <String, dynamic>{'has_active_household': true};
    var status = 200;
    ApiClient.transport = MockClient((request) async {
      if (!request.url.path.endsWith('/dashboard'))
        return http.Response('[]', 200);
      return http.Response(jsonEncode(response), status);
    });
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    controller.setActiveUnitForTesting(ApartmentUnit.empty.copyWith(id: '1'));
    final load = controller.residentDashboardLoad;

    await controller.fetchResidentDashboard('1');
    expect(load.hasActiveHousehold('1'), isTrue);
    expect(load.hasActiveHousehold('2'), isFalse);

    response = {'has_active_household': false};
    await controller.fetchResidentDashboard('1');
    expect(load.hasActiveHousehold('1'), isFalse);

    response = {};
    await controller.fetchResidentDashboard('1');
    expect(load.hasActiveHousehold('1'), isFalse);

    response = {'has_active_household': true};
    await controller.fetchResidentDashboard('1');
    status = 503;
    await controller.fetchResidentDashboard('1');
    expect(load.hasActiveHousehold('1'), isFalse);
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

  // covers: SC-13-10-11
  // covers: SC-01-04-17
  testWidgets('the statement entry names the jointly liable amount', (
    tester,
  ) async {
    ApiClient.transport = MockClient((request) async {
      return request.url.path.endsWith('/dashboard')
          ? http.Response.bytes(
              utf8.encode(
                jsonEncode({..._dashboard, 'jointly_liable_total': '750.00'}),
              ),
              200,
            )
          : http.Response('[]', 200);
    });
    final controller = DashboardController(isTestMode: true);
    controller.setActiveUnitForTesting(ApartmentUnit.empty.copyWith(id: '1'));
    await controller.fetchResidentDashboard('1');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ResidentHomeView(controller: controller, isOwner: true),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('Müşterek sorumluluk ₺750,00'), findsOneWidget);
    expect(
      find.textContaining('müşterek sorumluluk (KMK 22): ₺750,00'),
      findsOneWidget,
    );
    expect(find.textContaining('müteselsil'), findsNothing);
    controller.dispose();
    await tester.pump(const Duration(seconds: 30));
  });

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

  testWidgets('a stale response cannot update the new active unit', (
    tester,
  ) async {
    final response = Completer<http.Response>();
    ApiClient.transport = MockClient(
      (request) => request.url.path.endsWith('/dashboard')
          ? response.future
          : Future.value(http.Response('[]', 200)),
    );
    final controller = DashboardController(isTestMode: true);
    controller.setActiveUnitForTesting(ApartmentUnit.empty.copyWith(id: '1'));
    final fetch = controller.fetchResidentDashboard('1');
    controller.setActiveUnitForTesting(ApartmentUnit.empty.copyWith(id: '2'));
    response.complete(
      http.Response.bytes(utf8.encode(jsonEncode(_dashboard)), 200),
    );
    await fetch;
    expect(controller.activeUnit.id, '2');
    expect(controller.residentDashboardLoad.isAnswered('1'), isFalse);
    expect(controller.primaryDues.totalAmount, Decimal.zero);
    controller.dispose();
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('an explicit other unit does not overwrite active unit details', (
    tester,
  ) async {
    ApiClient.transport = MockClient(
      (request) async => request.url.path.endsWith('/dashboard')
          ? http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  ..._dashboard,
                  'site_title': 'Site • B Blok D:2',
                  'virtual_iban': 'other',
                }),
              ),
              200,
            )
          : http.Response('[]', 200),
    );
    final controller = DashboardController(isTestMode: true);
    controller.setActiveUnitForTesting(
      ApartmentUnit.empty.copyWith(
        id: '1',
        block: 'A',
        unitNo: 1,
        virtualIban: 'original',
      ),
    );
    await controller.fetchResidentDashboard('2');
    expect(controller.activeUnit.displayLabel, 'A Blok D:1');
    expect(controller.activeUnit.virtualIban, 'original');
    expect(controller.primaryDues.totalAmount, Decimal.parse('1423.33'));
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

  testWidgets(
    'switching to a unit without announcements resets the announcement card',
    (tester) async {
      ApiClient.transport = MockClient((request) async {
        if (!request.url.path.endsWith('/dashboard')) {
          return http.Response('[]', 200);
        }
        final withAnnouncement = request.url.path.contains('/residents/1/');
        final body = {
          ..._dashboard,
          if (withAnnouncement) ...{
            'announcement_title': 'Su kesintisi',
            'announcement_content': 'Salı 10:00-14:00',
            'announcement_count': 2,
          },
        };
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
      });
      final controller = DashboardController(isTestMode: true);
      controller.setActiveUnitForTesting(ApartmentUnit.empty.copyWith(id: '1'));

      await controller.fetchResidentDashboard('1');
      expect(controller.announcementTitle, 'Su kesintisi');
      expect(controller.announcementContent, 'Salı 10:00-14:00');

      controller.setActiveUnitForTesting(ApartmentUnit.empty.copyWith(id: '2'));
      await controller.fetchResidentDashboard('2');
      expect(controller.announcementTitle, 'Henüz site duyurusu yok');
      expect(
        controller.announcementContent,
        'Yönetim bir duyuru paylaştığında burada görüntülenecek.',
      );
      expect(controller.announcementCount, 0);

      controller.dispose();
      await tester.pump(const Duration(seconds: 30));
    },
  );

  test(
    'beginHouseholdRefresh notifies when clearing a previous false state',
    () async {
      final controller = DashboardController(isTestMode: true);
      final load = controller.residentDashboardLoad;
      var notified = 0;

      // Unknown state does not need a redundant notify.
      load.beginHouseholdRefresh('u1', () => notified++);
      await Future<void>.delayed(Duration.zero);
      expect(notified, 0);

      // A previously confirmed vacant (false) state clears and notifies.
      final req = load.beginHouseholdRefresh('u1', () => notified++);
      load.recordHousehold('u1', false, req);
      expect(load.householdIsActive('u1'), isFalse);

      load.beginHouseholdRefresh('u1', () => notified++);
      expect(load.householdIsActive('u1'), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(notified, 1);

      controller.dispose();
    },
  );
}
