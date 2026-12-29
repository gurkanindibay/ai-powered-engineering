import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/dues/dues_accrual_dialog.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';

import 'test_fixtures.dart';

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

  // covers: SC-07-07-12
  test('accrualResultToastKind avoids success styling when zero flats accrue', () {
    expect(
      accrualResultToastKind({
        'newly_accrued_units_count': 0,
        'already_accrued': false,
        'message': "'Kasım 2026' dönemi için tahakkuk yapılamadı",
      }),
      ToastKind.warning,
    );
    expect(
      accrualResultToastKind({'already_accrued': true, 'newly_accrued_units_count': 0}),
      ToastKind.info,
    );
    expect(
      accrualResultToastKind({'success': false, 'message': 'Hata'}),
      ToastKind.error,
    );
    expect(
      accrualResultToastKind({'newly_accrued_units_count': 5, 'already_accrued': false}),
      ToastKind.success,
    );
  });

  // covers: SC-07-07-12
  testWidgets('when accrual skips all flats then dialog shows warning snackbar instead of green success', (
    tester,
  ) async {
    const serverMessage =
        "'Kasım 2026' dönemi için tahakkuk yapılamadı: "
        'A Blok D:1: Daireye özel aidat tutarı veya daire tipi tarifesi tanımlı değil';
    ApiClient.transport = MockClient((request) async {
      if (request.url.path == '/api/v1/dues/accrue-period') {
        return http.Response(
          json.encode({
            'site_id': '1',
            'period': 'Kasım 2026',
            'period_key': '2026-11',
            'total_units_accrued': 1,
            'newly_accrued_units_count': 0,
            'auto_settled_units_count': 0,
            'total_amount_accrued': '0',
            'total_amount_offset_from_advance': '0',
            'already_accrued': false,
            'message': serverMessage,
            'skipped_units': [
              'A Blok D:1: Daireye özel aidat tutarı veya daire tipi tarifesi tanımlı değil',
            ],
            'units_without_owner': const [],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/v1/dues/periods') {
        return http.Response('[]', 200);
      }
      return http.Response('{}', 200);
    });

    final controller = DashboardController(startAuthenticated: true)
      ..loadTestFixtures()
      ..switchSessionRole(UserRole.siteManager)
      ..setSelectedDuesMonthForTesting('Kasım 2026');
    controller.isTestMode = false;
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAccrueDuesDialog(context, controller),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tahakkuk Ettir'));
    await tester.pumpAndSettle();

    final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snackBar.backgroundColor, AppColors.warningFill);
    expect(find.byIcon(Icons.warning_rounded), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
    expect(find.text(serverMessage), findsOneWidget);
  });

  test('when accrual bills zero units then controller does not add an unrecorded month', () async {
    ApiClient.transport = MockClient((request) async {
      if (request.url.path == '/api/v1/dues/accrue-period') {
        return http.Response(
          json.encode({
            'site_id': '1',
            'period': 'Kasım 2026',
            'period_key': '2026-11',
            'total_units_accrued': 8,
            'newly_accrued_units_count': 0,
            'auto_settled_units_count': 0,
            'total_amount_accrued': '0',
            'total_amount_offset_from_advance': '0',
            'already_accrued': false,
            'message': "'Kasım 2026' dönemi için tahakkuk yapılamadı",
            'skipped_units': const [],
            'units_without_owner': const ['A Blok D:1'],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/v1/dashboard/site-manager') {
        return http.Response(
          json.encode({
            'site_id': '1',
            'site_name': 'Test',
            'city': 'Istanbul',
            'address': 'Addr',
            'manager_name': 'Mgr',
            'manager_email': 'm@test.com',
            'selected_period': '',
            'available_periods': const <String>[],
            'available_sites': const [],
            'summary': {
              'total_expected': '0',
              'total_collected': '0',
              'total_overdue_with_interest': '0',
              'total_advance_balance': '0',
              'paid_units_count': 0,
              'overdue_units_count': 0,
              'total_units_count': 8,
              'collection_percentage': 100,
            },
            'flats': const [],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('{}', 200);
    });

    final controller = DashboardController(startAuthenticated: true)
      ..loadZeroDataFixtures(role: UserRole.siteManager);
    controller.isTestMode = false;
    addTearDown(controller.dispose);

    final result = await controller.accrueMonthlyDues(
      period: 'Kasım 2026',
      siteId: '1',
    );

    expect(result['already_accrued'], isFalse);
    expect(controller.availableDuesMonths, isEmpty);
    expect(controller.selectedDuesMonth, isEmpty);
    expect(controller.canAccrueSelectedDuesPeriod, isTrue);
  });
}
