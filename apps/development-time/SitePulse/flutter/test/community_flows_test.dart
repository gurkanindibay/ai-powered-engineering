// Resident issue reporting and the announcements feed run on real backend
// data (issue #1319): no hardcoded "#TLP-842" reference and no fabricated
// "3 Yeni" badge or announcement.
@Tags(['ui'])
library;

import 'dart:convert';
import 'dart:ui' show SemanticsFlag;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dialogs/community_dialogs.dart';
import 'package:sitepulse/ui/features/residents/widgets/resident_actions_row.dart';

import 'test_fixtures.dart';

DashboardController _controller() {
  final controller = DashboardController(
    startAuthenticated: true,
    isTestMode: true,
  );
  controller.loadTestFixtures();
  return controller;
}

Widget _host(Widget Function(BuildContext) opener) => MaterialApp(
  home: Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => opener(context),
        child: const Text('open'),
      ),
    ),
  ),
);

Widget _row(int count) => MaterialApp(
  home: Scaffold(
    body: ResidentActionsRow(
      isOwner: true,
      canInvite: true,
      onReceiptsTap: () {},
      onInviteTap: () {},
      onRequestsTap: () {},
      onAnnouncementsTap: () {},
      announcementCount: count,
    ),
  ),
);

void main() {
  late http.Client previous;
  setUp(() => previous = ApiClient.transport);
  tearDown(() => ApiClient.transport = previous);

  testWidgets('announcement badge shows the real count and hides at zero', (
    tester,
  ) async {
    await tester.pumpWidget(_row(0));
    expect(find.text('3 Yeni'), findsNothing);
    expect(find.text('Duyurular'), findsOneWidget);

    // covers: SC-01-04-16
    await tester.pumpWidget(_row(7));
    expect(find.text('7'), findsOneWidget);
    expect(find.text('3 Yeni'), findsNothing);
    expect(find.byType(Positioned), findsNothing);
  });

  testWidgets(
    'announcements dialog renders the server list and no fabricated item',
    (tester) async {
      final controller = _controller();
      final paths = <String>[];
      ApiClient.transport = MockClient((request) async {
        paths.add(request.url.path);
        if (!request.url.path.endsWith('/announcements'))
          return http.Response('{}', 200);
        return http.Response(
          jsonEncode({
            'count': 2,
            'items': [
              {
                'id': 2,
                'title': 'Asansör bakımı',
                'body': 'Cuma 09:00',
                'created_at': '2026-05-02T10:00:00Z',
              },
              {
                'id': 1,
                'title': 'Genel kurul',
                'body': 'Pazar 14:00',
                'created_at': '2026-05-01T10:00:00Z',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      await tester.pumpWidget(
        _host((c) {
          showAnnouncementsDialog(c, controller);
          return const SizedBox();
        }),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(paths.where((p) => p.endsWith('/announcements')), hasLength(1));
      expect(find.text('Asansör bakımı'), findsOneWidget);
      expect(find.text('Genel kurul'), findsOneWidget);
      expect(find.text('Planlı Su Kesintisi Hakkında'), findsNothing);
      expect(controller.announcementCount, 2);
    },
  );

  // covers: SC-02-05-08
  testWidgets('an edited date is shown in full on a phone', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = _controller();
    ApiClient.transport = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'count': 1,
          'items': [
            {
              'id': 1,
              'title': 'Genel kurul',
              'body': 'Pazar 14:00',
              'created_at': '2026-12-29T10:00:00',
              'edited_at': '2026-12-29T11:05:00',
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );
    await tester.pumpWidget(
      _host((c) {
        showAnnouncementsDialog(c, controller);
        return const SizedBox();
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final date = tester.widget<Text>(
      find.textContaining('Düzenlendi 29.12.2026 11:05'),
    );
    expect(date.overflow, isNull);
    expect(date.maxLines, isNull);
  });

  testWidgets(
    'announcements dialog shows an empty state when the server returns none',
    (tester) async {
      final controller = _controller();
      ApiClient.transport = MockClient(
        (_) async =>
            http.Response(jsonEncode({'count': 0, 'items': <Object>[]}), 200),
      );
      await tester.pumpWidget(
        _host((c) {
          showAnnouncementsDialog(c, controller);
          return const SizedBox();
        }),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Henüz site duyurusu yok'), findsOneWidget);
      expect(controller.announcements, isEmpty);
    },
  );

  testWidgets(
    'issue report posts to the backend and shows the server reference',
    (tester) async {
      final controller = _controller();
      final unitId = controller.activeUnit.id;
      http.Request? posted;
      ApiClient.transport = MockClient((request) async {
        posted = request;
        return http.Response(
          jsonEncode({'reference': 'TLP-31', 'id': 31}),
          201,
        );
      });
      await tester.pumpWidget(
        _host((c) {
          showIssueReportDialog(c, controller);
          return const SizedBox();
        }),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // covers: SC-01-04-14
      expect(find.text('En az 5 karakter girin.'), findsOneWidget);
      final category = tester.getSemantics(find.bySemanticsLabel('Asansör'));
      expect(
        category.hasFlag(SemanticsFlag.isInMutuallyExclusiveGroup),
        isTrue,
      );
      expect(category.hasFlag(SemanticsFlag.isChecked), isTrue);

      await tester.enterText(
        find.byKey(const Key('issue_report_description')),
        'Asansör 3. katta takılıyor',
      );
      await tester.tap(find.text('Talebi Gönder'));
      await tester.pumpAndSettle();

      expect(posted, isNotNull);
      expect(posted!.method, 'POST');
      expect(posted!.url.path, '/api/v1/residents/$unitId/issue-reports');
      final body = jsonDecode(posted!.body) as Map<String, dynamic>;
      expect(body['category'], 'Asansör');
      expect(body['description'], 'Asansör 3. katta takılıyor');
      expect(find.textContaining('#TLP-31'), findsOneWidget);
      expect(find.textContaining('TLP-842'), findsNothing);
    },
  );

  // covers: SC-01-04-09
  testWidgets('the report form lists what the resident already filed', (
    tester,
  ) async {
    final controller = _controller();
    final unitId = controller.activeUnit.id;
    registerDataRepositories();
    ApiClient.transport = MockClient((request) async {
      expect(request.url.path, '/api/v1/residents/$unitId/issue-reports');
      return http.Response.bytes(
        utf8.encode(
          jsonEncode([
            {
              'id': 31,
              'category': 'Aydınlatma',
              'description': 'Merdiven lambasi yanmiyor',
              'created_at': '2026-12-20T09:00:00Z',
            },
          ]),
        ),
        200,
      );
    });
    await tester.pumpWidget(
      _host((c) {
        showIssueReportDialog(c, controller);
        return const SizedBox();
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Merdiven lambasi yanmiyor'), findsOneWidget);
    expect(find.textContaining('TLP-31'), findsOneWidget);
  });

  testWidgets(
    'issue report keeps the form open and shows the error when the server refuses',
    (tester) async {
      final controller = _controller();
      ApiClient.transport = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {
              'code': 'INVALID',
              'message': 'description needs at least 5 characters',
            },
          }),
          400,
        ),
      );
      await tester.pumpWidget(
        _host((c) {
          showIssueReportDialog(c, controller);
          return const SizedBox();
        }),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('issue_report_description')),
        'kısa metin',
      );
      await tester.tap(find.text('Talebi Gönder'));
      await tester.pumpAndSettle();

      expect(find.text('Talebi Gönder'), findsOneWidget);
      expect(find.textContaining('numarasıyla'), findsNothing);
    },
  );

  test('submitIssueReport rejects a too-short description without calling the server', () async {
    final controller = _controller();
    var calls = 0;
    ApiClient.transport = MockClient((_) async {
      calls++;
      return http.Response('{}', 201);
    });
    final result = await controller.submitIssueReport(
      category: 'Diğer',
      description: 'abc',
    );
    expect(result.reference, isNull);
    expect(result.error, isNotNull);
    expect(calls, 0);
  });
}
