@Tags(['finance'])
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/payments/views/payment_tracking_page.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'test_fixtures.dart';

Future<DashboardController> _open(WidgetTester tester) async {
  final controller = DashboardController(startAuthenticated: true, isTestMode: true);
  controller.loadTestFixtures();
  controller.residentsController.homeOwners = [
    HomeOwnerItem.fromJson({
      'unit_id': '1',
      'block': 'A',
      'unit_no': 6,
      'advance_balance': '1250.00',
    }),
  ];
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () => PaymentTrackingActions.openInterLedgerTransfer(
          context,
          controller: controller,
        ),
        child: const Text('open'),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return controller;
}

String _text(WidgetTester tester, Finder field) => tester
    .widget<EditableText>(find.descendant(of: field, matching: find.byType(EditableText)))
    .controller
    .text;

final _amount = find.byKey(const Key('virman_amount_input'));
final _confirm = find.byKey(const Key('btn_confirm_virman'));

void main() {
  // covers: SC-10-04-04
  testWidgets('the virman form starts empty (#1823)', (tester) async {
    await _open(tester);
    expect(_text(tester, _amount), isEmpty);
    expect(_text(tester, find.byKey(const Key('virman_note_input'))), isEmpty);
  });

  // covers: SC-10-04-05
  testWidgets('an amount above the advance is refused in the form (#1823)', (tester) async {
    await _open(tester);
    await tester.enterText(_amount, '999999');
    await tester.tap(_confirm);
    await tester.pumpAndSettle();
    expect(find.textContaining('avans bakiyesini aşamaz'), findsOneWidget);
    expect(_confirm, findsOneWidget);
  });

  // covers: SC-10-04-06
  testWidgets('a refused transfer keeps the form open and shows the server reason (#1823)', (tester) async {
    final controller = await _open(tester);
    final previous = ApiClient.transport;
    addTearDown(() => ApiClient.transport = previous);
    var posts = 0;
    ApiClient.transport = MockClient((request) async {
      if (request.url.path.endsWith('/inter-ledger-transfer')) {
        posts++;
        return http.Response.bytes(utf8.encode('Yetersiz avans bakiyesi.'), 409);
      }
      return http.Response('', 404);
    });
    controller.isTestMode = false;

    await tester.enterText(_amount, '1');
    await tester.tap(_confirm);
    await tester.pumpAndSettle();
    expect(posts, 0, reason: 'nothing is sent before the confirmation');
    await tester.tap(find.text('Aktar'));
    await tester.pumpAndSettle();

    expect(posts, 1);
    expect(find.textContaining('Yetersiz avans bakiyesi.'), findsOneWidget);
    expect(_confirm, findsOneWidget);
  });
}
