@Tags(['auth'])
library;
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/security_center_page.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';

void main() {
  late http.Client previous;
  setUp(() {previous = ApiClient.transport; ApiClient.clearSession();});
  tearDown(() {ApiClient.clearSession(); ApiClient.transport = previous;});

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
        return http.Response(jsonEncode({'access_token': 'new', 'refresh_token': 'rotated'}), 200);
      }
      return http.Response('{}', request.headers['Authorization'] == 'Bearer new' ? 200 : 401);
    });
    final results = await Future.wait(List.generate(4, (_) => ApiClient.get(ApiClient.uri('/api/v1/audit/events'))));
    expect(refreshes, 1);
    expect(results.every((result) => result.statusCode == 200), isTrue);
  });

  test('protected authentication actions renew expired access', () async {
    ApiClient.setSession({'access_token': 'old', 'refresh_token': 'refresh'});
    var refreshes = 0;
    ApiClient.transport = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/refresh') {
        refreshes++;
        return http.Response(jsonEncode({'access_token': 'new', 'refresh_token': 'rotated'}), 200);
      }
      return http.Response('{}', request.headers['Authorization'] == 'Bearer new' ? 200 : 401);
    });
    final result = await ApiClient.post(ApiClient.uri('/api/v1/auth/step-up'), body: '{}');
    expect(result.statusCode, 200);
    expect(refreshes, 1);
  });

  test('invalid login credentials do not renew an existing session', () async {
    ApiClient.setSession({'access_token': 'current', 'refresh_token': 'refresh'});
    var calls = 0;
    ApiClient.transport = MockClient((_) async {calls++; return http.Response('{}', 401);});
    expect((await ApiClient.post(ApiClient.uri('/api/v1/auth/login'), body: '{}')).statusCode, 401);
    expect(calls, 1);
    expect(ApiClient.accessToken, 'current');
  });

  test('403 never refreshes or signs out', () async {
    ApiClient.setSession({'access_token': 'current', 'refresh_token': 'refresh'});
    var calls = 0;
    ApiClient.transport = MockClient((_) async {calls++; return http.Response('{}', 403);});
    expect((await ApiClient.get(ApiClient.uri('/api/v1/audit/events'))).statusCode, 403);
    expect(calls, 1);
    expect(ApiClient.accessToken, 'current');
  });

  test('a late renewal cannot resurrect a logged out session', () async {
    ApiClient.setSession({'access_token': 'old', 'refresh_token': 'refresh'});
    final started = Completer<void>();
    final finish = Completer<void>();
    ApiClient.transport = MockClient((request) async {
      if (request.url.path.endsWith('/refresh')) {
        started.complete(); await finish.future;
        return http.Response(jsonEncode({'access_token': 'new', 'refresh_token': 'rotated'}), 200);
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

  test('a delayed request cannot retry under another signed-in identity', () async {
    ApiClient.setSession({'access_token': 'alice', 'refresh_token': 'alice-refresh'});
    final started = Completer<void>();
    final finish = Completer<void>();
    var calls = 0;
    ApiClient.transport = MockClient((request) async {
      calls++; started.complete(); await finish.future;
      return http.Response('{}', 401);
    });
    final request = ApiClient.get(ApiClient.uri('/api/v1/audit/events'));
    await started.future;
    ApiClient.setSession({'access_token': 'bob', 'refresh_token': 'bob-refresh'});
    finish.complete();
    await expectLater(request, throwsA(isA<AuthException>()));
    expect(calls, 1);
    expect(ApiClient.accessToken, 'bob');
  });

  test('a successful response from a previous identity is discarded', () async {
    ApiClient.setSession({'access_token': 'alice', 'refresh_token': 'alice-refresh'});
    final started = Completer<void>();
    final finish = Completer<void>();
    ApiClient.transport = MockClient((_) async {
      started.complete();
      await finish.future;
      return http.Response('{"private_balance":"4500.00"}', 200);
    });

    final request = ApiClient.get(ApiClient.uri('/api/v1/residents/unit-a/statement'));
    await started.future;
    ApiClient.setSession({'access_token': 'bob', 'refresh_token': 'bob-refresh'});
    finish.complete();

    await expectLater(request, throwsA(isA<AuthException>()));
    expect(ApiClient.accessToken, 'bob');
  });

  test('unknown server roles never install credentials or enter demo fallback', () async {
    final controller = DashboardController();
    ApiClient.transport = MockClient((_) async => http.Response(jsonEncode({
      'access_token': 'untrusted', 'refresh_token': 'untrusted-refresh',
      'user': {'role': 'SUPER_ADMIN', 'permissions': <String>[]},
    }), 200));
    expect(await controller.loginWithPassword('unknown@example.com', 'irrelevant-password'), isFalse);
    expect(ApiClient.accessToken, isNull);
    expect(controller.isAuthenticated, isFalse);
    controller.dispose();
  });

  test('loginWithPassword localizes error envelopes for suspended sites and invalid credentials', () async {
    final controller = DashboardController();
    ApiClient.transport = MockClient((_) async => http.Response(
      jsonEncode({
        'error': {
          'code': 'PERMISSION_DENIED',
          'message': 'This site is no longer active.',
        },
      }),
      403,
    ));
    expect(await controller.loginWithPassword('suspended@example.com', 'pass123'), isFalse);
    expect(controller.authMessage, 'Bu site artık aktif değil. Lütfen yöneticinizle iletişime geçin.');
    expect(controller.authMessage, isNot(contains('{')));

    ApiClient.transport = MockClient((_) async => http.Response(
      jsonEncode({
        'error': {
          'code': 'VALIDATION_FAILED',
          'message': 'Server rejected login input.',
        },
      }),
      400,
    ));
    expect(await controller.loginWithPassword('suspended@example.com', 'pass123'), isFalse);
    expect(controller.authMessage, 'Girilen bilgiler geçersiz veya eksik.');
    expect(controller.authMessage, isNot(contains('{')));
    controller.dispose();
  });

  testWidgets('residents see verification but no tenant audit access', (tester) async {
    const session = UserSession(id: '1', fullName: 'Resident', email: 'resident@example.com', phone: '',
      role: UserRole.homeResident, siteName: 'Site', unitName: 'Unit', authProvider: AuthProvider.local,
      permissions: []);
    await tester.pumpWidget(const MaterialApp(home: SecurityCenterPage(session: session)));
    expect(find.byKey(const Key('security_verify')), findsOneWidget);
    expect(find.text('Audit events'), findsNothing);
    expect(find.byKey(const Key('security_export')), findsNothing);
  });

  testWidgets('audit access toggle reloads events from the first page', (tester) async {
    const session = UserSession(id: '1', fullName: 'Manager', email: 'manager@example.com', phone: '',
      role: UserRole.siteManager, siteName: 'Site', unitName: 'Unit', authProvider: AuthProvider.local,
      permissions: [PermissionScope(code: 'AUDIT_LOG_READ', title: 'Audit', isGranted: true, isolationNote: '')]);
    final repo = _AuditRepo();
    await tester.pumpWidget(MaterialApp(home: SecurityCenterPage(session: session, repository: repo)));
    await tester.pumpAndSettle();
    expect(repo.calls, [(false, null)]);
    expect(find.text('Show audit access events'), findsOneWidget);

    await tester.tap(find.byKey(const Key('security_show_access_events')));
    await tester.pumpAndSettle();
    expect(repo.calls.last, (true, null));
    expect(find.text('AUDIT_LOG_READ'), findsOneWidget);
  });
}

class _AuditRepo extends Fake implements AuthSecurityRepository {
  final calls = <(bool, int?)>[];
  @override
  Future<List<AuditEvent>> fetchAuditEvents({
    bool export = false, int? beforeEventId, int limit = 100, bool includeAccessEvents = false,
  }) async {
    calls.add((includeAccessEvents, beforeEventId));
    return [
      AuditEvent.tryParse({'event_id': 2, 'action': includeAccessEvents ? 'AUDIT_LOG_READ' : 'PAYMENT_CREATED',
       'occurred_at': 't', 'actor_kind': 'USER', 'resource_type': 'x', 'outcome': 'SUCCESS'})!,
    ];
  }
}
