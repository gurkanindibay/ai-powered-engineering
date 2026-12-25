@Tags(['ui'])
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse/ui/components/announcement_manage_page.dart';

void main() {
  late http.Client previous;
  setUp(() {
    registerDataRepositories();
    previous = ApiClient.transport;
  });
  tearDown(() => ApiClient.transport = previous);

  // covers: SC-02-05-03, SC-02-05-04
  testWidgets('manager edits a published announcement and withdraws it', (
    tester,
  ) async {
    final writes = <String>[];
    var body = 'Salı';
    var published = true;
    ApiClient.transport = MockClient((request) async {
      if (request.method == 'PUT') {
        writes.add('PUT ${request.url.path}');
        body = (jsonDecode(request.body) as Map)['body'] as String;
        return http.Response('null', 200);
      }
      if (request.method == 'DELETE') {
        writes.add('DELETE ${request.url.path}?${request.url.query}');
        published = false;
        return http.Response('null', 200);
      }
      return http.Response(
        jsonEncode({
          'items': [
            if (published) {'id': 7, 'title': 'Su kesintisi', 'body': body},
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    await tester.pumpWidget(
      const MaterialApp(home: AnnouncementManagePage(siteId: 'site-1')),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('announcement_edit_7')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'Cuma');
    await tester.tap(find.text('Değişikliği Kaydet'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cuma'), findsOneWidget);

    await tester.tap(find.byKey(const Key('announcement_withdraw_7')));
    await tester.pumpAndSettle();
    expect(find.textContaining('geri alınamaz'), findsOneWidget);
    await tester.tap(find.byKey(const Key('announcement_withdraw_confirm')));
    await tester.pumpAndSettle();

    expect(writes, [
      'PUT /api/v1/announcements/7',
      'DELETE /api/v1/announcements/7?site_id=site-1',
    ]);
    expect(find.text('Yayında duyuru yok.'), findsOneWidget);
  });
}
