import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/features/finance_operations/heat_readings_page.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

void main() {
  // covers: SC-11-11-13
  testWidgets('heating reading fields keep 12 px between them on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: HeatReadingsPage(
          units: const {'u1': 'A Blok D:1'},
          save: (_) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final previous = tester.getRect(find.byKey(const Key('heat_previous_u1')));
    final current = tester.getRect(find.byKey(const Key('heat_current_u1')));
    final weight = tester.getRect(find.byKey(const Key('heat_weight_u1')));
    expect(current.top - previous.bottom, greaterThanOrEqualTo(11.5));
    expect(weight.top - current.bottom, greaterThanOrEqualTo(11.5));
  });

  // covers: SC-09-03-14
  testWidgets('statement header puts the flat first and wraps the site name', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final previous = ApiClient.transport;
    addTearDown(() => ApiClient.transport = previous);
    ApiClient.transport = MockClient(
      (request) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'unit_id': '14',
            'unit_label': 'A Blok D:14',
            'as_of': '2026-12-25',
            'debtors': <Object?>[],
            'receipts': <Object?>[],
          }),
        ),
        200,
      ),
    );
    const subtitle = 'A Blok D:14 • Begonya Sitesi';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const ResidentStatementPage(
          unitId: '14',
          subtitle: subtitle,
          staffView: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final header = tester.widget<Text>(find.text(subtitle));
    expect(header.maxLines, 2);
  });
}
