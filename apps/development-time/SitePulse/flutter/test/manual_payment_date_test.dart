@Tags(['finance'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/sp_effective_date_field.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/payments/views/payment_tracking_page.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'test_fixtures.dart';

void main() {
  // covers: SC-07-27-05
  testWidgets('closed payment date offers a prefilled value-date retry', (
    tester,
  ) async {
    final previous = ApiClient.transport;
    final requests = <Map<String, dynamic>>[];
    ApiClient.transport = MockClient((request) async {
      if (request.url.path.endsWith('/occupancy-state')) {
        return http.Response(
          jsonEncode({'today': DateTime.now().toIso8601String()}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path == '/api/v1/payments/record-manual') {
        requests.add(jsonDecode(request.body) as Map<String, dynamic>);
        if (requests.length == 1)
          return http.Response('RC-1 (CL-1): closed', 409);
        return http.Response(
          jsonEncode({
            'id': 2,
            'site_id': '1',
            'unit_id': '2',
            'receipt_number': 'TAH-2',
            'sequence_number': 2,
            'payer_name': 'Resident',
            'payer_role': 'OWNER',
            'total_amount': '100.00',
            'payment_channel': 'MANUAL_CASH',
            'allocated_principal': '100.00',
            'allocated_penalty': '0.00',
            'allocated_advance': '0.00',
            'verification_hash': 'abc',
            'issued_at': DateTime.now().toUtc().toIso8601String(),
          }),
          201,
        );
      }
      return http.Response('{}', 200);
    });
    final controller = DashboardController(isTestMode: false);
    addTearDown(() {
      controller.dispose();
      ApiClient.transport = previous;
    });
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    final flat = FlatPaymentStatus(
      id: '2',
      block: 'A',
      unitNo: 2,
      residentName: 'Resident',
      amountDue: Decimal.parse('100'),
      daysOverdue: 0,
      isPaid: false,
      collectableDueIds: const {
        'OWNER': ['due-1'],
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => PaymentTrackingActions.openRecordManualPayment(
                context,
                controller: controller,
                initialUnitId: '2',
                targetPeriod: '2026-09',
                periodFlats: [flat],
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final date = DateTime.now().subtract(const Duration(days: 20));
    tester
        .widget<SpEffectiveDateField>(find.byType(SpEffectiveDateField))
        .onChanged(date);
    await tester.pump();
    await tester.tap(find.text('Tahsilatı Kaydet & Makbuz Üret'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('kapalı. Ödeme bugünün tarihiyle'),
      findsOneWidget,
    );
    expect(find.textContaining('RC-1'), findsNothing);
    expect(requests, hasLength(1));
    expect(
      DateTime.parse(requests.first['payment_date'] as String).toLocal().day,
      date.day,
    );
    expect(requests.first.containsKey('value_date'), isFalse);
    await tester.tap(find.text('Bugünün tarihiyle kaydet'));
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    expect(requests.last.containsKey('payment_date'), isFalse);
    expect(requests.last['value_date'], formatEffectiveDate(date));
    expect(find.text('Dijital Tahsilat Makbuzu'), findsOneWidget);
  });

  // covers: SC-09-04-09
  testWidgets('manual collection shows where the amount will go', (
    tester,
  ) async {
    final previous = ApiClient.transport;
    var recorded = false;
    ApiClient.transport = MockClient((request) async {
      if (request.url.path.endsWith('/occupancy-state')) {
        return http.Response(
          jsonEncode({'today': DateTime.now().toIso8601String()}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path == '/api/v1/payments/record-manual') recorded = true;
      if (request.url.path == '/api/v1/payments/record-manual/preview') {
        return http.Response(
          jsonEncode({
            'items': [
              {
                'due_id': 'due-1',
                'period': '2026-09',
                'expense_type': 'OPERATIONAL_DUES',
                'debtor_type': 'OWNER',
                'applied_principal': '0.00',
                'applied_penalty': '0.00',
                'remaining': '100.00',
              },
              {
                'due_id': 'due-2',
                'period': '2026-11',
                'expense_type': 'OPERATIONAL_DUES',
                'debtor_type': 'OWNER',
                'applied_principal': '100.00',
                'applied_penalty': '0.00',
                'remaining': '0.00',
              },
            ],
            'advance': '0.00',
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    });
    final controller = DashboardController(isTestMode: false);
    addTearDown(() {
      controller.dispose();
      ApiClient.transport = previous;
    });
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => PaymentTrackingActions.openRecordManualPayment(
                context,
                controller: controller,
                initialUnitId: '2',
                targetPeriod: '2026-11',
                periodFlats: [
                  FlatPaymentStatus(
                    id: '2',
                    block: 'A',
                    unitNo: 2,
                    residentName: 'Resident',
                    amountDue: Decimal.parse('100'),
                    daysOverdue: 0,
                    isPaid: false,
                    collectableDueIds: const {
                      'OWNER': ['due-2'],
                    },
                  ),
                ],
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.text('2026-09 · Kat Maliki'), findsOneWidget);
    expect(find.text('Pay yok'), findsOneWidget);
    expect(find.textContaining('Ödenecek:'), findsOneWidget);
    expect(recorded, isFalse);
  });

  // covers: SC-09-04-08
  testWidgets('receipt names the flat, the payer, the debtor and dates', (
    tester,
  ) async {
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    tester.view.physicalSize = const Size(1280, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    final receipt = PaymentReceiptDto.fromJson(const {
      'id': 1,
      'unit_id': '19',
      'unit_label': 'A Blok D:14',
      'receipt_number': 'TAH-2026-000001',
      'payer_name': 'Can Öztürk',
      'payer_role': 'TENANT',
      'on_behalf_of_name': 'Deniz Arslan',
      'on_behalf_of_role': 'TENANT',
      'total_amount': '100.00',
      'allocated_principal': '100.00',
      'allocated_penalty': '0.00',
      'allocated_advance': '0.00',
      'issued_at': '2026-12-22T00:00:00Z',
      'value_date': '2026-09-25',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => PaymentTrackingReceiptActions.openReceiptViewer(
              context,
              controller: controller,
              identifier: receipt.receiptNumber,
              confirmedReceipt: receipt,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('A Blok D:14'), findsOneWidget);
    expect(find.text('19'), findsNothing);
    expect(find.text('Can Öztürk (Kat Maliki)'), findsOneWidget);
    expect(find.text('Deniz Arslan (Kiracı)'), findsOneWidget);
    expect(
      find.text(formatEffectiveDate(DateTime(2026, 9, 25))),
      findsOneWidget,
    );
    expect(find.textContaining(':00:00'), findsNothing);
  });

  testWidgets('a cancelled receipt says so and cannot be cancelled again', (
    tester,
  ) async {
    final controller = DashboardController(isTestMode: true)
      ..loadZeroDataFixtures(role: UserRole.siteManager);
    addTearDown(controller.dispose);
    tester.view.physicalSize = const Size(1280, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    final receipt = PaymentReceiptDto.fromJson(const {
      'id': 1,
      'unit_id': '19',
      'receipt_number': 'TAH-2026-000010',
      'payer_name': 'Can Öztürk',
      'total_amount': '1522.50',
      'issued_at': '2026-12-22T00:00:00Z',
      'cancelled': true,
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => PaymentTrackingReceiptActions.openReceiptViewer(
              context,
              controller: controller,
              identifier: receipt.receiptNumber,
              confirmedReceipt: receipt,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('receipt_cancelled_banner')), findsOneWidget);
    expect(find.byKey(const Key('btn_reverse_receipt')), findsNothing);
  });

  // covers: SC-09-04-90
  testWidgets('general collection picks the payer role from occupancy', (
    tester,
  ) async {
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    controller.residentsController.homeOwners = [
      for (final json in const [
        {'unit_id': '1', 'block': 'A', 'unit_no': 4},
        {
          'unit_id': '2',
          'block': 'A',
          'unit_no': 5,
          'occupancy_status': 'TENANT_OCCUPIED',
          'tenant_full_name': 'Deniz Arslan',
        },
      ])
        HomeOwnerItem.fromJson(json),
    ];
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => PaymentTrackingActions.openRecordManualPayment(
                context,
                controller: controller,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Kat Maliki'), findsOneWidget);
    expect(find.text('Kiracı'), findsNothing);

    await tester.tap(find.byKey(const Key('payment_manual_unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('D:5').last);
    await tester.pumpAndSettle();
    expect(find.text('Kiracı'), findsOneWidget);
  });

  // covers: SC-09-04-18
  testWidgets('a backdated collection follows the date and keeps a refusal', (
    tester,
  ) async {
    final previous = ApiClient.transport;
    final today = DateTime.now();
    ApiClient.transport = MockClient((request) async {
      if (request.url.path.endsWith('/occupancy-state')) {
        return http.Response(
          jsonEncode({'today': DateTime.now().toIso8601String()}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path == '/api/v1/payments/record-manual/preview') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final backdated = body['payment_date'] != null;
        final amount = Decimal.parse(body['amount'].toString());
        final owed = Decimal.parse(backdated ? '1500.00' : '1522.50');
        return http.Response(
          jsonEncode({
            'items': <Object>[],
            'advance': '0.00',
            'excess': amount > owed ? '${amount - owed}' : '0',
          }),
          200,
        );
      }
      if (request.url.path == '/api/v1/payments/record-manual') {
        return http.Response(
          jsonEncode({
            'message': 'The payment exceeds the selected outstanding balance',
          }),
          400,
        );
      }
      return http.Response('{}', 200);
    });
    final controller = DashboardController(isTestMode: false);
    addTearDown(() {
      controller.dispose();
      ApiClient.transport = previous;
    });
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => PaymentTrackingActions.openRecordManualPayment(
                context,
                controller: controller,
                initialUnitId: '2',
                targetPeriod: '2026-11',
                periodFlats: [
                  FlatPaymentStatus(
                    id: '2',
                    block: 'A',
                    unitNo: 2,
                    residentName: 'Resident',
                    amountDue: Decimal.parse('1522.50'),
                    daysOverdue: 0,
                    isPaid: false,
                    collectableDueIds: const {
                      'OWNER': ['due-2'],
                    },
                  ),
                ],
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    Future<void> settlePreview() async {
      for (var i = 0; i < 2; i++) {
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
      }
    }

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await settlePreview();
    tester
        .widget<SpEffectiveDateField>(find.byType(SpEffectiveDateField))
        .onChanged(today.subtract(const Duration(days: 20)));
    await tester.pump();
    await settlePreview();
    expect(find.text('1500,00'), findsOneWidget);

    await tester.tap(find.text('Tahsilatı Kaydet & Makbuz Üret'));
    await tester.pumpAndSettle();
    expect(find.text('1500,00'), findsOneWidget);
    expect(find.textContaining('seçili borcun tahsilat'), findsOneWidget);
  });
}
