@Tags(['auth'])
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse_data/data/datasources/auth_security_remote_datasource.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';
import 'package:sitepulse_domain/domain/models/audit_event_filter.dart';
import 'package:sitepulse_domain/domain/models/audit_export_file.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/auth/login_screen.dart';
import 'package:sitepulse/ui/components/security_center_page.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';

void main() {
  late http.Client previous;
  setUp(() {
    previous = ApiClient.transport;
    ApiClient.clearSession();
  });
  tearDown(() {
    ApiClient.clearSession();
    ApiClient.transport = previous;
  });

  test('roles are exact and unknown roles never gain owner authority', () {
    expect(UserRole.fromApi('SITE_MANAGER'), UserRole.siteManager);
    expect(() => UserRole.fromApi('SUPER_ADMIN'), throwsFormatException);
    expect(() => UserRole.fromApi(null), throwsFormatException);
  });

  test('concurrent expired requests share one refresh', () async {
    ApiClient.setSession({'access_token': 'old', 'refresh_token': 'refresh'});
    var refreshes = 0;
    ApiClient.transport = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/refresh') {
        refreshes++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return http.Response(
          jsonEncode({'access_token': 'new', 'refresh_token': 'rotated'}),
          200,
        );
      }
      return http.Response(
        '{}',
        request.headers['Authorization'] == 'Bearer new' ? 200 : 401,
      );
    });
    final results = await Future.wait(
      List.generate(
        4,
        (_) => ApiClient.get(ApiClient.uri('/api/v1/audit/events')),
      ),
    );
    expect(refreshes, 1);
    expect(results.every((result) => result.statusCode == 200), isTrue);
  });

  test('protected authentication actions renew expired access', () async {
    ApiClient.setSession({'access_token': 'old', 'refresh_token': 'refresh'});
    var refreshes = 0;
    ApiClient.transport = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/refresh') {
        refreshes++;
        return http.Response(
          jsonEncode({'access_token': 'new', 'refresh_token': 'rotated'}),
          200,
        );
      }
      return http.Response(
        '{}',
        request.headers['Authorization'] == 'Bearer new' ? 200 : 401,
      );
    });
    final result = await ApiClient.post(
      ApiClient.uri('/api/v1/auth/step-up'),
      body: '{}',
    );
    expect(result.statusCode, 200);
    expect(refreshes, 1);
  });

  test('invalid login credentials do not renew an existing session', () async {
    ApiClient.setSession({
      'access_token': 'current',
      'refresh_token': 'refresh',
    });
    var calls = 0;
    ApiClient.transport = MockClient((_) async {
      calls++;
      return http.Response('{}', 401);
    });
    expect(
      (await ApiClient.post(
        ApiClient.uri('/api/v1/auth/login'),
        body: '{}',
      )).statusCode,
      401,
    );
    expect(calls, 1);
    expect(ApiClient.accessToken, 'current');
  });

  test('403 never refreshes or signs out', () async {
    ApiClient.setSession({
      'access_token': 'current',
      'refresh_token': 'refresh',
    });
    var calls = 0;
    ApiClient.transport = MockClient((_) async {
      calls++;
      return http.Response('{}', 403);
    });
    expect(
      (await ApiClient.get(ApiClient.uri('/api/v1/audit/events'))).statusCode,
      403,
    );
    expect(calls, 1);
    expect(ApiClient.accessToken, 'current');
  });

  test('a late renewal cannot resurrect a logged out session', () async {
    ApiClient.setSession({'access_token': 'old', 'refresh_token': 'refresh'});
    final started = Completer<void>();
    final finish = Completer<void>();
    ApiClient.transport = MockClient((request) async {
      if (request.url.path.endsWith('/refresh')) {
        started.complete();
        await finish.future;
        return http.Response(
          jsonEncode({'access_token': 'new', 'refresh_token': 'rotated'}),
          200,
        );
      }
      return http.Response('{}', 401);
    });
    final pending = ApiClient.get(ApiClient.uri('/api/v1/audit/events'));
    await started.future;
    ApiClient.clearSession();
    finish.complete();
    await expectLater(pending, throwsA(isA<AuthException>()));
    expect(ApiClient.accessToken, isNull);
  });

  test(
    'a delayed request cannot retry under another signed-in identity',
    () async {
      ApiClient.setSession({
        'access_token': 'alice',
        'refresh_token': 'alice-refresh',
      });
      final started = Completer<void>();
      final finish = Completer<void>();
      var calls = 0;
      ApiClient.transport = MockClient((request) async {
        calls++;
        started.complete();
        await finish.future;
        return http.Response('{}', 401);
      });
      final request = ApiClient.get(ApiClient.uri('/api/v1/audit/events'));
      await started.future;
      ApiClient.setSession({
        'access_token': 'bob',
        'refresh_token': 'bob-refresh',
      });
      finish.complete();
      await expectLater(request, throwsA(isA<AuthException>()));
      expect(calls, 1);
      expect(ApiClient.accessToken, 'bob');
    },
  );

  test('a successful response from a previous identity is discarded', () async {
    ApiClient.setSession({
      'access_token': 'alice',
      'refresh_token': 'alice-refresh',
    });
    final started = Completer<void>();
    final finish = Completer<void>();
    ApiClient.transport = MockClient((_) async {
      started.complete();
      await finish.future;
      return http.Response('{"private_balance":"4500.00"}', 200);
    });

    final request = ApiClient.get(
      ApiClient.uri('/api/v1/residents/unit-a/statement'),
    );
    await started.future;
    ApiClient.setSession({
      'access_token': 'bob',
      'refresh_token': 'bob-refresh',
    });
    finish.complete();

    await expectLater(request, throwsA(isA<AuthException>()));
    expect(ApiClient.accessToken, 'bob');
  });

  test(
    'unknown server roles never install credentials or enter demo fallback',
    () async {
      final controller = DashboardController();
      ApiClient.transport = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'access_token': 'untrusted',
            'refresh_token': 'untrusted-refresh',
            'user': {'role': 'SUPER_ADMIN', 'permissions': <String>[]},
          }),
          200,
        ),
      );
      expect(
        await controller.loginWithPassword(
          'unknown@example.com',
          'irrelevant-password',
        ),
        isFalse,
      );
      expect(ApiClient.accessToken, isNull);
      expect(controller.isAuthenticated, isFalse);
      controller.dispose();
    },
  );

  // covers: SC-06-05-13
  test('login rate-limit wait follows Retry-After seconds', () async {
    final controller = DashboardController();
    addTearDown(controller.dispose);
    for (final (header, message) in [
      ('60', 'Çok fazla deneme yapıldı. Lütfen 1 dakika sonra tekrar deneyin.'),
      ('90', 'Çok fazla deneme yapıldı. Lütfen 90 saniye sonra tekrar deneyin.'),
      ('bad', 'Çok fazla deneme yapıldı. Lütfen biraz bekleyip tekrar deneyin.'),
      ('Wed, 21 Oct 2026 07:28:00 GMT', 'Çok fazla deneme yapıldı. Lütfen biraz bekleyip tekrar deneyin.'),
    ]) {
      ApiClient.transport = MockClient((_) async => http.Response('', 429, headers: {'retry-after': header}));
      expect(await controller.loginWithPassword('user@example.com', 'pass123'), isFalse);
      expect(controller.authMessage, message);
    }
  });

  // covers: SC-06-05-13
  test(
    'loginWithPassword localizes rate limits for empty and JSON responses',
    () async {
      final controller = DashboardController();
      addTearDown(controller.dispose);
      for (final body in ['', '{"error":{"code":"RATE_LIMITED"}}']) {
        ApiClient.transport = MockClient((_) async => http.Response(body, 429));
        expect(
          await controller.loginWithPassword('user@example.com', 'pass123'),
          isFalse,
        );
        expect(
          controller.authMessage,
          'Çok fazla deneme yapıldı. Lütfen biraz bekleyip tekrar deneyin.',
        );
        expect(controller.isAuthenticated, isFalse);
      }
    },
  );

  test('loginWithPassword localizes error envelopes for suspended sites and invalid credentials', () async {
    final controller = DashboardController();
    ApiClient.transport = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'error': {
            'code': 'PERMISSION_DENIED',
            'message': 'This site is no longer active.',
          },
        }),
        403,
      ),
    );
    expect(
      await controller.loginWithPassword('suspended@example.com', 'pass123'),
      isFalse,
    );
    expect(
      controller.authMessage,
      'Bu site artık aktif değil. Lütfen yöneticinizle iletişime geçin.',
    );
    expect(controller.authMessage, isNot(contains('{')));

    ApiClient.transport = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'error': {
            'code': 'VALIDATION_FAILED',
            'message': 'Server rejected login input.',
          },
        }),
        400,
      ),
    );
    expect(
      await controller.loginWithPassword('suspended@example.com', 'pass123'),
      isFalse,
    );
    expect(controller.authMessage, 'Girilen bilgiler geçersiz veya eksik.');
    expect(controller.authMessage, isNot(contains('{')));
    controller.dispose();
  });

  testWidgets('a failed sign-in is reported once, by the inline banner', (
    tester,
  ) async {
    final controller = DashboardController(startAuthenticated: false);
    addTearDown(controller.dispose);
    ApiClient.transport = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'error': {
            'code': 'UNAUTHENTICATED',
            'message': 'Invalid credentials',
          },
        }),
        401,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: LoginScreen(controller: controller)),
    );
    await tester.enterText(find.byType(TextFormField).at(0), 'a@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'wrong-pass');
    final submit = find.widgetWithText(ElevatedButton, 'Giriş Yap');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login_error_banner')), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('residents see no tenant audit access', (tester) async {
    const session = UserSession(
      id: '1',
      fullName: 'Resident',
      email: 'resident@example.com',
      phone: '',
      role: UserRole.homeResident,
      siteName: 'Site',
      unitName: 'Unit',
      authProvider: AuthProvider.local,
      permissions: [],
    );
    await tester.pumpWidget(
      const MaterialApp(home: SecurityCenterPage(session: session)),
    );
    expect(find.byKey(const Key('security_verify')), findsNothing);
    expect(find.byKey(const Key('security_password')), findsNothing);
    expect(find.text('Denetim olayları'), findsNothing);
    expect(find.byKey(const Key('security_export')), findsNothing);
  });

  // covers: SC-06-08-07
  testWidgets('audit access toggle reloads events from the first page', (
    tester,
  ) async {
    const session = UserSession(
      id: '1',
      fullName: 'Manager',
      email: 'manager@example.com',
      phone: '',
      role: UserRole.siteManager,
      siteName: 'Site',
      unitName: 'Unit',
      authProvider: AuthProvider.local,
      permissions: [PermissionScope(code: 'AUDIT_LOG_READ')],
    );
    final repo = _AuditRepo();
    await tester.pumpWidget(
      MaterialApp(
        home: SecurityCenterPage(session: session, repository: repo),
      ),
    );
    await tester.pumpAndSettle();
    expect(repo.calls, [(false, null)]);
    expect(find.text('Denetim erişim olaylarını göster'), findsOneWidget);

    await tester.tap(find.byKey(const Key('security_show_access_events')));
    await tester.pumpAndSettle();
    expect(repo.calls.last, (true, null));
    expect(find.text('Denetim kaydı görüntülendi'), findsOneWidget);
  });

  // covers: SC-06-08-08
  testWidgets('audit filters round-trip and stay active while paging', (
    tester,
  ) async {
    const session = UserSession(
      id: '1',
      fullName: 'Manager',
      email: 'manager@example.com',
      phone: '',
      role: UserRole.siteManager,
      siteName: 'Site',
      unitName: 'Unit',
      authProvider: AuthProvider.local,
      permissions: [PermissionScope(code: 'AUDIT_LOG_READ')],
    );
    final repo = _AuditRepo(pageRows: 100);
    await tester.pumpWidget(
      MaterialApp(
        home: SecurityCenterPage(session: session, repository: repo),
      ),
    );
    await tester.pumpAndSettle();
    expect(repo.filters.single.isEmpty, isTrue);

    Future<void> choose(String button, String option) async {
      await tester.ensureVisible(find.byKey(Key(button)));
      await tester.tap(find.byKey(Key(button)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('${button}_option_$option')));
      await tester.pumpAndSettle();
    }

    await choose('security_filter_period', 'Last 7 days');
    await choose('security_filter_outcome', 'DENIED');
    await choose('security_filter_category', 'PAYMENT');
    await choose('security_filter_actor', '42');
    await tester.ensureVisible(find.byKey(const Key('security_filter_apply')));
    await tester.tap(find.byKey(const Key('security_filter_apply')));
    await tester.pumpAndSettle();

    final applied = repo.filters.last;
    expect(applied.outcome, 'DENIED');
    expect(applied.actionCategory, 'PAYMENT');
    expect(applied.actor, '42');
    expect(applied.to!.difference(applied.from!), const Duration(days: 7));
    expect(
      repo.calls.last.$2,
      isNull,
      reason: 'applying restarts at the first page',
    );

    await tester.ensureVisible(find.byKey(const Key('security_more')));
    await tester.tap(find.byKey(const Key('security_more')));
    await tester.pumpAndSettle();
    expect(repo.calls.last.$2, isNotNull, reason: 'cursor is sent');
    expect(
      repo.filters.last,
      applied,
      reason: 'paging keeps the active filters',
    );

    await tester.ensureVisible(find.byKey(const Key('security_filter_clear')));
    await tester.tap(find.byKey(const Key('security_filter_clear')));
    await tester.pumpAndSettle();
    expect(repo.filters.last.isEmpty, isTrue);
    expect(repo.calls.last.$2, isNull);
  });

  // covers: SC-03-02-10
  testWidgets('audit filters collapse behind Filtreler on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: SecurityCenterPage(
          session: _auditSession(),
          repository: _AuditRepo(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Filtreler'), findsOneWidget);
    expect(find.byKey(const Key('security_filter_period')), findsNothing);
    await tester.ensureVisible(find.text('Filtreler'));
    await tester.tap(find.text('Filtreler'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('security_filter_period')), findsOneWidget);
  });

  test(
    'audit filter is sent to the server as bounded query parameters',
    () async {
      late Uri requested;
      final datasource = AuthSecurityRemoteDatasource(
        client: SitePulseApiClient(
          baseUrlOverride: 'https://sitepulse.test',
          transport: MockClient((request) async {
            requested = request.url;
            return http.Response('{"events": []}', 200);
          }),
        ),
      );
      await datasource.exportAuditEvents(
        filter: AuditEventFilter(
          from: DateTime.utc(2026, 1, 1),
          to: DateTime.utc(2026, 2, 1),
          actionCategory: 'PAYMENT',
          outcome: 'DENIED',
        ),
      );
      expect(requested.path, '/api/v1/audit/export');
      expect(requested.queryParameters['from'], '2026-01-01T00:00:00.000Z');
      expect(requested.queryParameters['to'], '2026-02-01T00:00:00.000Z');
      expect(requested.queryParameters['action_category'], 'PAYMENT');
      expect(requested.queryParameters['outcome'], 'DENIED');
      expect(requested.queryParameters.containsKey('actor'), isFalse);
      // A half-open range is never sent.
      expect(
        AuditEventFilter(from: DateTime.utc(2026)).toQueryParameters(),
        isEmpty,
      );
    },
  );

  testWidgets(
    'failed audit load shows retryable error, never the empty text or paging',
    (tester) async {
      final repo = _ScriptedRepo()
        ..pages.add(() => Future.error(Exception('boom')));
      await tester.pumpWidget(
        MaterialApp(
          home: SecurityCenterPage(session: _auditSession(), repository: repo),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('security_list_error')), findsOneWidget);
      expect(find.text('Denetim olayları yüklenemedi.'), findsOneWidget);
      expect(find.text('Yetki kapsamınızda olay yok.'), findsNothing);
      expect(find.byKey(const Key('security_more')), findsNothing);

      repo.pages.add(() => Future.value(<AuditEvent>[]));
      await tester.ensureVisible(find.text('Yeniden dene'));
      await tester.tap(find.text('Yeniden dene'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('security_list_error')), findsNothing);
      expect(find.text('Yetki kapsamınızda olay yok.'), findsOneWidget);
      expect(find.byKey(const Key('security_more')), findsNothing);
    },
  );

  testWidgets(
    'loading state hides empty text and older-events button appears only after a full page',
    (tester) async {
      final repo = _ScriptedRepo();
      final first = Completer<List<AuditEvent>>();
      repo.pages.add(() => first.future);
      await tester.pumpWidget(
        MaterialApp(
          home: SecurityCenterPage(session: _auditSession(), repository: repo),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('security_list_loading')), findsOneWidget);
      expect(find.text('Yetki kapsamınızda olay yok.'), findsNothing);
      expect(find.byKey(const Key('security_more')), findsNothing);

      first.complete([for (var i = 100; i > 0; i--) _event(i)]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('security_list_loading')), findsNothing);
      expect(find.byKey(const Key('security_more')), findsOneWidget);
    },
  );

  testWidgets('failed older page keeps loaded events and offers retry', (
    tester,
  ) async {
    final repo = _ScriptedRepo()
      ..pages.add(
        () => Future.value([for (var i = 100; i > 0; i--) _event(i)]),
      );
    await tester.pumpWidget(
      MaterialApp(
        home: SecurityCenterPage(session: _auditSession(), repository: repo),
      ),
    );
    await tester.pumpAndSettle();
    repo.pages.add(() => Future.error(Exception('boom')));
    await tester.ensureVisible(find.byKey(const Key('security_more')));
    await tester.tap(find.byKey(const Key('security_more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('security_list_page_error')), findsOneWidget);
    expect(find.text('Yetki kapsamınızda olay yok.'), findsNothing);
    expect(repo.calls.last.$2, 1);
  });

  testWidgets('list and export busy states are independent', (tester) async {
    final repo = _ScriptedRepo();
    final list = Completer<List<AuditEvent>>();
    repo.pages.add(() => list.future);
    final exportPage = Completer<AuditExportFile?>();
    repo.exports.add(() => exportPage.future);
    await tester.pumpWidget(
      MaterialApp(
        home: SecurityCenterPage(
          session: _auditSession(export: true),
          repository: repo,
        ),
      ),
    );
    await tester.pump();
    final export = find.byKey(const Key('security_export'));
    expect(tester.widget<TextButton>(export).onPressed, isNotNull);
    expect(find.byKey(const Key('security_list_loading')), findsOneWidget);

    await tester.tap(export);
    await tester.pump();
    expect(find.byKey(const Key('security_export_loading')), findsOneWidget);
    expect(find.byKey(const Key('security_list_loading')), findsOneWidget);

    list.complete([_event(1)]);
    await tester.pump();
    expect(find.byKey(const Key('security_list_loading')), findsNothing);
    expect(find.byKey(const Key('security_export_loading')), findsOneWidget);
  });

  testWidgets('failed export shows its own error and leaves the list intact', (
    tester,
  ) async {
    final repo = _ScriptedRepo()
      ..pages.add(() => Future.value([_event(1)]))
      ..exports.add(() => Future.error(Exception('boom')));
    await tester.pumpWidget(
      MaterialApp(
        home: SecurityCenterPage(
          session: _auditSession(export: true),
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('security_export')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('security_export_error')), findsOneWidget);
    expect(find.text('Ödeme oluşturuldu'), findsOneWidget);
    expect(find.byKey(const Key('security_list_error')), findsNothing);
  });

  // covers: SC-06-08-05
  testWidgets(
    'export asks for the password when step-up is required, then saves the file',
    (tester) async {
      const file = AuditExportFile(
        filename: 'audit-export-1.csv',
        mimeType: 'text/csv',
        content: 'event_id\r\n1\r\n',
      );
      final repo = _ScriptedRepo()
        ..pages.add(() => Future.value([_event(1)]))
        ..exports.add(() => Future.value(null))
        ..exports.add(() => Future.value(file))
        ..verify = (Completer<bool>()..complete(true));
      final saved = <AuditExportFile>[];
      await tester.pumpWidget(
        MaterialApp(
          home: SecurityCenterPage(
            session: _auditSession(export: true),
            repository: repo,
            exportSaver: (f) async => saved.add(f),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('security_export')));
      await tester.pumpAndSettle();

      // The first attempt was refused with STEP_UP_REQUIRED: the prompt is shown.
      expect(saved, isEmpty);
      expect(find.byKey(const Key('btn_step_up_verify')), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'pw');
      await tester.tap(find.byKey(const Key('btn_step_up_verify')));
      await tester.pumpAndSettle();

      // After verification the same export runs again and the file is delivered.
      expect(repo.exportCalls, 2);
      expect(saved, [file]);
      expect(find.byKey(const Key('security_export_done')), findsOneWidget);
      expect(find.byKey(const Key('security_export_error')), findsNothing);
    },
  );

  testWidgets('export without a recent step-up saves nothing when declined', (
    tester,
  ) async {
    final repo = _ScriptedRepo()
      ..pages.add(() => Future.value([_event(1)]))
      ..exports.add(() => Future.value(null))
      ..verify = (Completer<bool>()..complete(false));
    final saved = <AuditExportFile>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SecurityCenterPage(
          session: _auditSession(export: true),
          repository: repo,
          exportSaver: (f) async => saved.add(f),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('security_export')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'bad');
    await tester.tap(find.byKey(const Key('btn_step_up_verify')));
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
    expect(repo.exportCalls, 1);
  });

  test(
    'audit export requests CSV with the filter and reads the file name',
    () async {
      late Uri requested;
      final datasource = AuthSecurityRemoteDatasource(
        client: SitePulseApiClient(
          baseUrlOverride: 'https://sitepulse.test',
          transport: MockClient((request) async {
            requested = request.url;
            return http.Response(
              'event_id\r\n1\r\n',
              200,
              headers: {
                'content-disposition':
                    'attachment; filename="audit-export-x.csv"',
              },
            );
          }),
        ),
      );
      final file = await datasource.exportAuditEvents(
        filter: const AuditEventFilter(actionCategory: 'PAYMENT'),
      );
      expect(requested.path, '/api/v1/audit/export');
      expect(requested.queryParameters['format'], 'csv');
      expect(requested.queryParameters['action_category'], 'PAYMENT');
      expect(file?.filename, 'audit-export-x.csv');
      expect(file?.content, startsWith('event_id'));
    },
  );

  test('audit export returns null only for STEP_UP_REQUIRED', () async {
    AuthSecurityRemoteDatasource ds(int status, String body) =>
        AuthSecurityRemoteDatasource(
          client: SitePulseApiClient(
            baseUrlOverride: 'https://sitepulse.test',
            transport: MockClient((_) async => http.Response(body, status)),
          ),
        );
    expect(
      await ds(
        403,
        '{"error":{"code":"STEP_UP_REQUIRED"}}',
      ).exportAuditEvents(),
      isNull,
    );
    await expectLater(
      ds(403, '{"error":{"code":"PERMISSION_DENIED"}}').exportAuditEvents(),
      throwsA(isA<ApiException>()),
    );
  });
}

class _AuditRepo extends Fake implements AuthSecurityRepository {
  _AuditRepo({this.pageRows = 1});
  final int pageRows;
  final calls = <(bool, int?)>[];
  final filters = <AuditEventFilter>[];
  @override
  Future<List<AuditEvent>> fetchAuditEvents({
    int? beforeEventId,
    int limit = 100,
    bool includeAccessEvents = false,
    AuditEventFilter filter = const AuditEventFilter(),
  }) async {
    calls.add((includeAccessEvents, beforeEventId));
    filters.add(filter);
    if (pageRows > 1) {
      final top = beforeEventId ?? 10000;
      return [
        for (var i = 1; i <= pageRows; i++)
          AuditEvent(
            eventId: top - i,
            action: 'PAYMENT_REVERSED',
            actorKind: 'USER',
            actorId: '42',
            actorName: 'Ayşe Demir',
            resourceType: 'x',
            outcome: AuditOutcome.denied,
            rawOutcome: 'DENIED',
          ),
      ];
    }
    return [
      AuditEvent.tryParse({
        'event_id': 2,
        'action': includeAccessEvents ? 'AUDIT_LOG_READ' : 'PAYMENT_CREATED',
        'occurred_at': 't',
        'actor_kind': 'USER',
        'resource_type': 'x',
        'outcome': 'SUCCESS',
      })!,
    ];
  }
}

UserSession _auditSession({bool export = false}) => UserSession(
  id: '1',
  fullName: 'Manager',
  email: 'manager@example.com',
  phone: '',
  role: UserRole.siteManager,
  siteName: 'Site',
  unitName: 'Unit',
  authProvider: AuthProvider.local,
  permissions: [
    const PermissionScope(code: 'AUDIT_LOG_READ'),
    if (export) const PermissionScope(code: 'AUDIT_LOG_EXPORT'),
  ],
);

AuditEvent _event(int id) => AuditEvent.tryParse({
  'event_id': id,
  'action': 'PAYMENT_CREATED',
  'occurred_at': 't',
  'actor_kind': 'USER',
  'resource_type': 'x',
  'outcome': 'SUCCESS',
})!;

class _ScriptedRepo extends Fake implements AuthSecurityRepository {
  final pages = <Future<List<AuditEvent>> Function()>[];
  final calls = <(bool, int?)>[];
  final exports = <Future<AuditExportFile?> Function()>[];
  int exportCalls = 0;
  Completer<bool>? verify;
  @override
  Future<AuditExportFile?> exportAuditEvents({
    AuditEventFilter filter = const AuditEventFilter(),
  }) {
    exportCalls++;
    return exports.removeAt(0)();
  }

  @override
  Future<List<AuditEvent>> fetchAuditEvents({
    int? beforeEventId,
    int limit = 100,
    bool includeAccessEvents = false,
    AuditEventFilter filter = const AuditEventFilter(),
  }) {
    calls.add((includeAccessEvents, beforeEventId));
    return pages.removeAt(0)();
  }

  @override
  Future<bool> verifyStepUpPassword(String password) => verify!.future;
}
