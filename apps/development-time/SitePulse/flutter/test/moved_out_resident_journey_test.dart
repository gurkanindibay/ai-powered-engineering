// Journey bug class: a moved-out resident must see consistent debt and never a
// `D:0` flat label (#2173). The dashboard answers 404 for a flat they have left;
// here the statement cannot be read either.
@Tags(['finance'])
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dialogs/receipt_dialogs.dart';
import 'package:sitepulse/ui/dashboard/views/past_units_card.dart';
import 'package:sitepulse/ui/dashboard/views/resident_home_view.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

void main() {
  late http.Client previous;
  setUp(() {
    previous = ApiClient.transport;
    ApiClient.clearSession();
    ApiClient.transport = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/dashboard') || path.endsWith('/statement')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({'message': "Unit '2' not found in database"})),
          404,
        );
      }
      return http.Response('[]', 200);
    });
  });
  tearDown(() {
    ApiClient.clearSession();
    ApiClient.transport = previous;
  });

  /// The controller of a resident whose only flat no longer answers.
  Future<DashboardController> movedOut() async {
    final controller = DashboardController(startAuthenticated: false);
    controller.setActiveUnitForTesting(
      ApartmentUnit.empty.copyWith(id: '2', siteName: 'Sitemiz'),
    );
    await controller.fetchResidentDashboard('2');
    return controller;
  }

  testWidgets('home does not tell a flat it cannot read that nothing is owed', (
    tester,
  ) async {
    final controller = await movedOut();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ResidentHomeView(controller: controller, isOwner: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The home really rendered: it explains that no flat is active.
    expect(find.byType(NoActiveUnitGuidanceCard), findsOneWidget);
    expect(find.textContaining('Aktif Aidat Borcu Bulunmuyor'), findsNothing);
    expect(find.textContaining('aktif aidat borcu yok'), findsNothing);
    expect(find.textContaining('D:0'), findsNothing);
    controller.dispose();
  });

  testWidgets('the receipts header names no flat 0', (tester) async {
    final controller = await movedOut();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showReceiptsDialog(context, controller),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Ödeme Makbuzları & Dekontlar'), findsOneWidget);
    expect(find.textContaining('D:0'), findsNothing);
    controller.dispose();
  });
}
