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
import 'package:sitepulse_domain/domain/models/dues_models.dart';

void main() {
  // covers: SC-07-27-05
  testWidgets('closed payment date offers a prefilled value-date retry', (
    tester,
  ) async {
    final previous = ApiClient.transport;
    final requests = <Map<String, dynamic>>[];
    ApiClient.transport = MockClient((request) async {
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
    expect(find.textContaining('RC-1:'), findsOneWidget);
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
}
