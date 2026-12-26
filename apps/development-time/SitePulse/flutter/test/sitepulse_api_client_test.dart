import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse_data/data/datasources/finance_operations_remote_datasource.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/services/platform_env.dart' show readPreference, writePreference;
import 'package:sitepulse/main.dart' show restoreWebSessionIfPresent;
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse_data/data/repositories/api_auth_security_repository.dart';
import 'package:sitepulse_data/data/repositories/api_payments_phase2_repository.dart';
import 'package:sitepulse_data/data/repositories/api_person_repository.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/ui/auth/account_link_screen.dart';
import 'package:sitepulse/ui/auth/login_screen.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/payments/card_payment_panel.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse_domain/domain/repositories/professional_repository.dart';

void main() {
  _companyMemberRemovalTest();
  testWidgets('recovery form submits a new password to the reset endpoint', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final client = SitePulseApiClient(
      transport: MockClient((request) async {
        requests.add(request);
        return http.Response('', 204);
      }),
    );
    final repo = ApiAuthSecurityRepository(client: client);
    await repo.requestPasswordReset(email: 'person@example.com');
    expect(requests.single.url.path, '/api/v1/auth/forgot-password');
    expect(jsonDecode(requests.single.body), {'email': 'person@example.com'});
    await tester.pumpWidget(
      MaterialApp(
        home: AccountLinkScreen(
          kind: AccountLinkKind.resetPassword,
          token: 'reset-token',
          onDone: () {},
          repository: repo,
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const Key('account_link_password')),
      'a-strong-password',
    );
    await tester.enterText(
      find.byKey(const Key('account_link_password_repeat')),
      'a-strong-password',
    );
    await tester.ensureVisible(find.byKey(const Key('account_link_submit')));
    await tester.tap(find.byKey(const Key('account_link_submit')));
    await tester.pumpAndSettle();
    expect(requests.last.url.path, '/api/v1/auth/reset-password');
    expect(jsonDecode(requests.last.body), {
      'token': 'reset-token',
      'new_password': 'a-strong-password',
    });
    expect(
      find.text(
        'Şifreniz kaydedildi. E-posta adresiniz ve yeni şifrenizle giriş yapabilirsiniz.',
      ),
      findsOneWidget,
    );
  });

  test('independent SitePulseApiClient instances isolate tokens, transports, and expiry streams', () async {
    final storeA = SessionStore()
      ..setSession({'access_token': 'token-a', 'refresh_token': 'refresh-a'});
    final storeB = SessionStore()
      ..setSession({'access_token': 'token-b', 'refresh_token': 'refresh-b'});

    final authHeadersA = <String?>[];
    final authHeadersB = <String?>[];

    final clientA = SitePulseApiClient(
      sessionStore: storeA,
      transport: MockClient((request) async {
        authHeadersA.add(request.headers['Authorization']);
        if (request.url.path == '/api/v1/auth/refresh') {
          return http.Response('{}', 401);
        }
        return http.Response('{}', 401);
      }),
    );

    final clientB = SitePulseApiClient(
      sessionStore: storeB,
      transport: MockClient((request) async {
        authHeadersB.add(request.headers['Authorization']);
        return http.Response('{"ok":true}', 200);
      }),
    );

    var expiredA = 0;
    var expiredB = 0;
    final subA = storeA.sessionExpired.listen((_) => expiredA++);
    final subB = storeB.sessionExpired.listen((_) => expiredB++);
    addTearDown(subA.cancel);
    addTearDown(subB.cancel);

    final resA = await clientA.get(clientA.uri('/api/v1/test-a'));
    final resB = await clientB.get(clientB.uri('/api/v1/test-b'));

    expect(resA.statusCode, 401);
    expect(resB.statusCode, 200);
    expect(authHeadersA, ['Bearer token-a', null]);
    expect(authHeadersB, ['Bearer token-b']);
    expect(expiredA, 1);
    expect(expiredB, 0);
    expect(storeA.accessToken, isNull);
    expect(storeB.accessToken, 'token-b');
  });

  test('concrete repositories use injected SitePulseApiClient without static transport', () async {
    final client = SitePulseApiClient(
      sessionStore: SessionStore()..setAccessToken('scoped-token'),
      transport: MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer scoped-token');
        if (request.url.path == '/api/v1/site-admin/persons/7/card') {
          return http.Response(
            jsonEncode({
              'card': {
                'person_id': 7,
                'full_name': 'Deniz Kaya',
                'email': 'deniz@example.com',
                'phone': '05320000007',
                'roles': ['OWNER'],
                'login': 'ACTIVE',
                'version': 2,
              },
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'proration_enabled': true}), 200);
      }),
    );

    final personRepo = ApiPersonRepository(client: client);
    final phase2Repo = ApiPaymentsPhase2Repository(client: client);

    final person = await personRepo.getById(7);
    final proration = await phase2Repo.prorationPolicy();

    expect(person, isNotNull);
    expect(person!.fullName, 'Deniz Kaya');
    expect(person.role, 'OWNER');
    expect(proration, isTrue);
  });

  testWidgets(
    'UI widgets accept injected repository instances and RepositoryRegistry resolves defaults',
    (tester) async {
      final client = SitePulseApiClient(
        transport: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/confirm-email') {
            return http.Response('', 204);
          }
          return http.Response(
            jsonEncode({
              'id': 'intent-99',
              'status': 'CAPTURED',
              'amount': '100.00',
              'receipt_number': 'MKB-99',
            }),
            201,
          );
        }),
      );

      addTearDown(resetDataRepositoriesForTest);
      registerDataRepositories(client: client);
      expect(
        RepositoryRegistry.paymentsPhase2(),
        isA<ApiPaymentsPhase2Repository>(),
      );

      final authRepo = ApiAuthSecurityRepository(client: client);
      final payRepo = ApiPaymentsPhase2Repository(client: client);

      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              Expanded(
                child: AccountLinkScreen(
                  kind: AccountLinkKind.confirmEmail,
                  token: 'tok-99',
                  onDone: () {},
                  repository: authRepo,
                ),
              ),
              CardPaymentPanel(
                unitId: 'u-1',
                amount: Decimal.parse('100.00'),
                settlesDebt: true,
                repository: payRepo,
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AccountLinkScreen), findsOneWidget);
      expect(find.byType(CardPaymentPanel), findsOneWidget);

      resetDataRepositoriesForTest();
      expect(RepositoryRegistry.paymentsPhase2, throwsStateError);
      ensureDataRepositoriesRegistered();
      expect(
        RepositoryRegistry.paymentsPhase2(),
        isA<ApiPaymentsPhase2Repository>(),
      );
    },
  );

  test('restoreSessionFromCookie skips the probe when no session was ever stored', () async {
    writePreference(sessionHintPreferenceKey, null);
    writePreference(sessionHintMigratedKey, '1');
    var calls = 0;
    final client = SitePulseApiClient(
      sessionStore: SessionStore(allowCookieRefresh: true),
      transport: MockClient((_) async {
        calls++;
        return http.Response('{"access_token":"x"}', 200);
      }),
    );
    expect(await client.restoreSessionFromCookie(), isFalse);
    expect(calls, 0);
  });

  test('a browser signed in before the hint existed gets one probe, then the hint is rebuilt', () async {
    writePreference(sessionHintPreferenceKey, null);
    writePreference(sessionHintMigratedKey, null);
    var calls = 0;
    final client = SitePulseApiClient(
      sessionStore: SessionStore(allowCookieRefresh: true),
      transport: MockClient((_) async {
        calls++;
        return http.Response('{"access_token":"legacy-jwt"}', 200);
      }),
    );

    expect(await client.restoreSessionFromCookie(), isTrue);
    expect(calls, 1);
    expect(client.accessToken, 'legacy-jwt');
    expect(readPreference(sessionHintPreferenceKey), '1');
    expect(readPreference(sessionHintMigratedKey), isNotNull);
  });

  test('a refused migration probe is not repeated on the next start', () async {
    writePreference(sessionHintPreferenceKey, null);
    writePreference(sessionHintMigratedKey, null);
    var calls = 0;
    final client = SitePulseApiClient(
      sessionStore: SessionStore(allowCookieRefresh: true),
      transport: MockClient((_) async {
        calls++;
        return http.Response('{}', 401);
      }),
    );

    expect(await client.restoreSessionFromCookie(), isFalse);
    expect(await client.restoreSessionFromCookie(), isFalse);
    expect(calls, 1);
  });

  test('a 204 probe answer is not repeated on the next start', () async {
    writePreference(sessionHintPreferenceKey, null);
    writePreference(sessionHintMigratedKey, null);
    var calls = 0;
    final client = SitePulseApiClient(
      sessionStore: SessionStore(allowCookieRefresh: true),
      transport: MockClient((_) async {
        calls++;
        return http.Response('', 204);
      }),
    );

    expect(await client.restoreSessionFromCookie(), isFalse);
    expect(await client.restoreSessionFromCookie(), isFalse);
    expect(calls, 1);
  });

  test('renewing tokens does not rewrite an existing session hint', () async {
    writePreference(sessionHintPreferenceKey, 'kept');
    final store = SessionStore(allowCookieRefresh: true);
    store.setRestoredSession('a');
    store.setSession({'access_token': 'b'});
    expect(readPreference(sessionHintPreferenceKey), 'kept');
  });

  test('restoreSessionFromCookie keeps the hint on a transient 503 and recovers on retry', () async {
    writePreference(sessionHintPreferenceKey, '1');
    final statuses = [503, 200];
    var calls = 0;
    final store = SessionStore(allowCookieRefresh: true);
    final client = SitePulseApiClient(
      sessionStore: store,
      transport: MockClient((_) async {
        final status = statuses[calls++];
        return status == 200
            ? http.Response('{"access_token":"restored-jwt"}', 200)
            : http.Response('{}', status);
      }),
    );

    expect(await client.restoreSessionFromCookie(), isFalse);
    expect(readPreference(sessionHintPreferenceKey), '1');
    expect(client.accessToken, isNull);

    expect(await client.restoreSessionFromCookie(), isTrue);
    expect(calls, 2);
    expect(client.accessToken, 'restored-jwt');
  });

  test('restoreSessionFromCookie populates in-memory access token on 200 and clears on 401', () async {
    writePreference(sessionHintPreferenceKey, '1');
    final store = SessionStore(allowCookieRefresh: true);
    var status = 200;
    final client = SitePulseApiClient(
      sessionStore: store,
      transport: MockClient((request) async {
        expect(request.url.path, '/api/v1/auth/refresh');
        expect(request.body, '{}');
        if (status == 200) {
          return http.Response('{"access_token":"restored-jwt"}', 200);
        }
        return http.Response('{}', 401);
      }),
    );

    expect(await client.restoreSessionFromCookie(), isTrue);
    expect(client.accessToken, 'restored-jwt');
    expect(store.refreshToken, isNull);

    status = 401;
    final clientUnauthorized = SitePulseApiClient(
      sessionStore: SessionStore(allowCookieRefresh: true),
      transport: MockClient((_) async => http.Response('{}', 401)),
    );
    expect(await clientUnauthorized.restoreSessionFromCookie(), isFalse);
    expect(clientUnauthorized.accessToken, isNull);
    // A refused probe drops the hint so the next start does not probe again.
    expect(readPreference(sessionHintPreferenceKey), isNull);
  });

  test('cookie-backed session renews in-memory access token on 401 without stored refresh token', () async {
    final store = SessionStore(allowCookieRefresh: true)
      ..setRestoredSession('expired-jwt');
    var dataCalls = 0;
    final client = SitePulseApiClient(
      sessionStore: store,
      transport: MockClient((request) async {
        if (request.url.path == '/api/v1/auth/refresh') {
          expect(request.body, '{}');
          return http.Response('{"access_token":"fresh-jwt"}', 200);
        }
        dataCalls++;
        if (request.headers['Authorization'] == 'Bearer expired-jwt') {
          return http.Response('{}', 401);
        }
        expect(request.headers['Authorization'], 'Bearer fresh-jwt');
        return http.Response('{"ok":true}', 200);
      }),
    );

    final response = await client.get(client.uri('/api/v1/auth/me'));
    expect(response.statusCode, 200);
    expect(dataCalls, 2);
    expect(client.accessToken, 'fresh-jwt');
  });

  test('cookie-backed SessionStore ignores refresh_token in responses and always sends {}', () async {
    final store = SessionStore(allowCookieRefresh: true)
      ..setSession({'access_token': 'stale-jwt', 'refresh_token': 'r1-stale'});
    expect(store.refreshToken, isNull);

    final refreshBodies = <String>[];
    final client = SitePulseApiClient(
      sessionStore: store,
      transport: MockClient((request) async {
        if (request.url.path == '/api/v1/auth/refresh') {
          refreshBodies.add(request.body);
          return http.Response(
            '{"access_token":"fresh-jwt","refresh_token":"r2-ignored"}',
            200,
          );
        }
        if (request.headers['Authorization'] == 'Bearer stale-jwt') {
          return http.Response('{}', 401);
        }
        return http.Response('{"ok":true}', 200);
      }),
    );

    final response = await client.get(client.uri('/api/v1/auth/me'));
    expect(response.statusCode, 200);
    expect(refreshBodies, ['{}']);
    expect(store.refreshToken, isNull);
    expect(client.accessToken, 'fresh-jwt');
  });

  test('restoreWebSessionIfPresent restores authenticated session and skips on 401', () async {
    final controller = DashboardController(startAuthenticated: false);
    addTearDown(controller.dispose);

    final restored = await restoreWebSessionIfPresent(
      controller,
      isWebOverride: true,
      authSecurityRepository: _FakeWebAuthSecurityRepository(true),
      professionalRepository: _FakeWebProfessionalRepository(),
    );
    expect(restored, isTrue);
    expect(controller.isAuthenticated, isTrue);
    expect(controller.userSession.email, 'owner@begonya.com');
    expect(controller.userSession.role, UserRole.saasAdmin);

    final failedController = DashboardController(startAuthenticated: false);
    addTearDown(failedController.dispose);
    final notRestored = await restoreWebSessionIfPresent(
      failedController,
      isWebOverride: true,
      authSecurityRepository: _FakeWebAuthSecurityRepository(false),
      professionalRepository: _FakeWebProfessionalRepository(),
    );
    expect(notRestored, isFalse);
    expect(failedController.isAuthenticated, isFalse);
  });

  // covers: SC-06-05-11
  testWidgets('a session that cannot be restored is explained on sign-in', (
    tester,
  ) async {
    writePreference(sessionHintPreferenceKey, '1');
    addTearDown(() => writePreference(sessionHintPreferenceKey, null));
    final controller = DashboardController(startAuthenticated: false);
    addTearDown(controller.dispose);
    await restoreWebSessionIfPresent(
      controller,
      isWebOverride: true,
      authSecurityRepository: _FakeWebAuthSecurityRepository(false),
      professionalRepository: _FakeWebProfessionalRepository(),
    );
    await tester.pumpWidget(
      MaterialApp(home: LoginScreen(controller: controller)),
    );
    expect(find.text('Oturumunuz sonlandı'), findsOneWidget);
    expect(
      find.text(
        'Güvenlik nedeniyle sayfa yenilendiğinde veya oturum süresi dolduğunda yeniden giriş yapmanız gerekir.',
      ),
      findsOneWidget,
    );

    controller.authSessionStore.isAuthenticated = true;
    expect(controller.authSessionStore.sessionNotice, isNull);
  });

  // covers: SC-06-05-12
  test('a browser that never signed in gets no session notice', () async {
    writePreference(sessionHintPreferenceKey, null);
    final controller = DashboardController(startAuthenticated: false);
    addTearDown(controller.dispose);
    await restoreWebSessionIfPresent(
      controller,
      isWebOverride: true,
      authSecurityRepository: _FakeWebAuthSecurityRepository(false),
      professionalRepository: _FakeWebProfessionalRepository(),
    );
    expect(controller.authSessionStore.sessionNotice, isNull);
  });
}

void _companyMemberRemovalTest() {
  // covers: SC-11-13-97
  test('a slash-containing member is removed by membership id', () async {
    final members = [
      {'membership_id': 7, 'user_ref': 'legacy/42'},
      {'membership_id': 8, 'user_ref': '42'},
    ];
    final deleted = <String>[];
    final datasource = FinanceOperationsRemoteDatasource(
      SitePulseApiClient(
        transport: MockClient((request) async {
          if (request.method == 'DELETE') {
            deleted.add(request.url.path);
            final id = int.parse(request.url.pathSegments.last);
            members.removeWhere((m) => m['membership_id'] == id);
            return http.Response('', 204);
          }
          return http.Response(jsonEncode(members), 200);
        }),
      ),
    );
    final listed = await datasource.companyMembers(3);
    await datasource.removeCompanyMember(
      3,
      listed.first['membership_id'] as int,
    );
    expect(deleted, ['/api/v1/saas/companies/3/members/7']);
    expect(await datasource.companyMembers(3), [
      {'membership_id': 8, 'user_ref': '42'},
    ]);
  });
}

class _FakeWebAuthSecurityRepository extends Fake
    implements AuthSecurityRepository {
  final bool shouldRestore;
  _FakeWebAuthSecurityRepository(this.shouldRestore);

  @override
  Future<bool> restoreSession() async => shouldRestore;
}

class _FakeWebProfessionalRepository extends Fake
    implements ProfessionalRepository {
  @override
  Future<Map<String, dynamic>> currentUser() async => {
    'id': 'usr-1',
    'full_name': 'Site Admin',
    'email': 'owner@begonya.com',
    'phone': '',
    'role': 'SAAS_ADMIN',
    'site_id': '',
    'unit_id': '',
    'auth_provider': 'LOCAL',
    'must_change_password': false,
    'permissions': ['TENANT_MANAGE'],
  };
}
