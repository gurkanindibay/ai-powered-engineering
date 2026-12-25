@Tags(['ui'])
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse/ui/components/issue_report_list.dart';

void main() {
  late http.Client previous;
  setUp(() {
    registerDataRepositories();
    previous = ApiClient.transport;
  });
  tearDown(() => ApiClient.transport = previous);

  // covers: SC-01-04-10
  testWidgets('manager answers a report and the list shows the answer', (
    tester,
  ) async {
    Object? sent;
    var report = <String, Object?>{
      'id': 4,
      'category': 'Asansör',
      'description': 'Takılıyor',
      'status': 'OPEN',
      'site_id': '7',
    };
    ApiClient.transport = MockClient((request) async {
      if (request.method == 'POST') {
        expect(
          request.url.path,
          '/api/v1/resident-requests/issue-reports/4/status',
        );
        sent = jsonDecode(request.body);
        report = {...report, 'status': 'IN_PROGRESS', 'status_note': 'Yarın'};
        return http.Response('{}', 200);
      }
      return http.Response(
        jsonEncode([report]),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: IssueReportList())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Açık'), findsOneWidget);

    await tester.tap(find.byKey(const Key('issue_report_respond_4')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('issue_report_status_IN_PROGRESS')));
    await tester.enterText(
      find.byKey(const Key('issue_report_status_note')),
      'Yarın',
    );
    await tester.tap(find.byKey(const Key('issue_report_status_save')));
    await tester.pumpAndSettle();

    expect(sent, {'site_id': '7', 'status': 'IN_PROGRESS', 'note': 'Yarın'});
    expect(find.text('İşlemde'), findsOneWidget);
    expect(find.textContaining('Yönetim notu: Yarın'), findsOneWidget);
  });
}
