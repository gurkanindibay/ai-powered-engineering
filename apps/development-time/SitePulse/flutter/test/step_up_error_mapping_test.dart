@Tags(['auth'])
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/ui/components/security_center_page.dart';
import 'package:sitepulse/ui/components/step_up_prompt.dart';
import 'package:sitepulse_data/data/datasources/auth_security_remote_datasource.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';

const _expired = 'Oturumunuzun süresi doldu. Lütfen yeniden giriş yapın.';
const _tooMany = 'Çok fazla deneme yaptınız. Bir dakika bekleyip tekrar deneyin.';
const _wrongEn = 'Verification failed. Check your password and try again.';
const _expiredEn = 'Your session has expired. Please sign in again.';
const _tooManyEn = 'Too many attempts. Wait a minute and try again.';
const _unreachableEn = 'Unable to reach the server. Try again shortly.';
const _unreachable = 'Sunucuya ulaşılamadı. Biraz sonra tekrar deneyin.';

class _FakeRepo extends Fake implements AuthSecurityRepository {
  _FakeRepo(this._outcome);
  final Future<bool> Function() _outcome;
  int calls = 0;

  @override
  Future<bool> verifyStepUpPassword(String password) {
    calls++;
    return _outcome();
  }
}

AuthSecurityRemoteDatasource _datasource(http.Client transport) =>
    AuthSecurityRemoteDatasource(
      client: SitePulseApiClient(
        baseUrlOverride: 'https://sitepulse.test',
        transport: transport,
      ),
    );

ApiException _status(int code) =>
    ApiException(message: 'x', statusCode: code);

const _session = UserSession(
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

void main() {
  group('AuthSecurityRemoteDatasource', () {
    test('verifyStepUpPassword is true on 200 and false only on 403', () async {
      expect(
        await _datasource(MockClient((_) async => http.Response('{}', 200)))
            .verifyStepUpPassword('p'),
        isTrue,
      );
      expect(
        await _datasource(MockClient((_) async => http.Response('{}', 403)))
            .verifyStepUpPassword('p'),
        isFalse,
      );
    });

    for (final code in [401, 429, 500, 503]) {
      test('verifyStepUpPassword throws ApiException($code)', () async {
        final datasource =
            _datasource(MockClient((_) async => http.Response('{}', code)));
        await expectLater(
          datasource.verifyStepUpPassword('p'),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'statusCode', code),
          ),
        );
      });
    }

    testWidgets('verifyStepUpPassword times out after 15 s', (tester) async {
      final datasource =
          _datasource(MockClient((_) => Completer<http.Response>().future));
      var settled = false;
      final result = datasource.verifyStepUpPassword('p');
      final expectation = expectLater(result, throwsA(isA<TimeoutException>()));
      unawaited(result.then((_) {}, onError: (_) => settled = true));
      await tester.pump(const Duration(seconds: 14));
      expect(settled, isFalse, reason: 'still pending before the deadline');
      await tester.pump(const Duration(seconds: 2));
      await expectation;
      expect(settled, isTrue);
    });

    testWidgets('fetchAuditEvents times out after 15 s', (tester) async {
      final datasource =
          _datasource(MockClient((_) => Completer<http.Response>().future));
      var settled = false;
      final result = datasource.fetchAuditEvents();
      final expectation = expectLater(result, throwsA(isA<TimeoutException>()));
      unawaited(result.then((_) {}, onError: (_) => settled = true));
      await tester.pump(const Duration(seconds: 14));
      expect(settled, isFalse, reason: 'still pending before the deadline');
      await tester.pump(const Duration(seconds: 2));
      await expectation;
      expect(settled, isTrue);
    });
  });

  // (outcome, Turkish StepUpPromptPage text, English SecurityCenterPage text)
  final outcomes = <String, (Future<bool> Function(), String, String)>{
    'wrong password (false)': (
      () async => false,
      stepUpWrongPasswordMessage,
      _wrongEn,
    ),
    '401': (() async => throw _status(401), _expired, _expiredEn),
    '429': (() async => throw _status(429), _tooMany, _tooManyEn),
    '500': (() async => throw _status(500), _unreachable, _unreachableEn),
    'timeout': (
      () async => throw TimeoutException('slow'),
      _unreachable,
      _unreachableEn,
    ),
  };

  group('SecurityCenterPage step-up errors', () {
    Future<_FakeRepo> pumpPage(
      WidgetTester tester,
      Future<bool> Function() outcome,
    ) async {
      final repo = _FakeRepo(outcome);
      await tester.pumpWidget(
        MaterialApp(
          home: SecurityCenterPage(session: _session, repository: repo),
        ),
      );
      return repo;
    }

    for (final entry in outcomes.entries) {
      testWidgets('${entry.key} shows its own message', (tester) async {
        final repo = await pumpPage(tester, entry.value.$1);
        await tester.enterText(find.byKey(const Key('security_password')), 'pw');
        await tester.tap(find.byKey(const Key('security_verify')));
        await tester.pumpAndSettle();
        expect(repo.calls, 1);
        expect(find.text(entry.value.$3), findsOneWidget);
      });
    }

    testWidgets('success confirms verification', (tester) async {
      await pumpPage(tester, () async => true);
      await tester.enterText(find.byKey(const Key('security_password')), 'pw');
      await tester.tap(find.byKey(const Key('security_verify')));
      await tester.pumpAndSettle();
      expect(
        find.text('Sensitive actions are verified for five minutes.'),
        findsOneWidget,
      );
    });

    testWidgets('empty password shows an inline error without a request',
        (tester) async {
      final repo = await pumpPage(tester, () async => true);
      await tester.tap(find.byKey(const Key('security_verify')));
      await tester.pumpAndSettle();
      expect(repo.calls, 0);
      expect(find.text('Enter your password.'), findsOneWidget);
    });
  });

  group('StepUpPromptPage step-up errors', () {
    for (final entry in outcomes.entries) {
      testWidgets('${entry.key} shows its own message', (tester) async {
        final repo = _FakeRepo(entry.value.$1);
        await tester.pumpWidget(
          MaterialApp(home: StepUpPromptPage(reason: 'r', repository: repo)),
        );
        await tester.enterText(find.byKey(const Key('step_up_password')), 'pw');
        await tester.tap(find.byKey(const Key('btn_step_up_verify')));
        await tester.pumpAndSettle();
        expect(repo.calls, 1);
        expect(find.text(entry.value.$2), findsOneWidget);
      });
    }

    testWidgets('empty password shows an inline error without a request',
        (tester) async {
      final repo = _FakeRepo(() async => true);
      await tester.pumpWidget(
        MaterialApp(home: StepUpPromptPage(reason: 'r', repository: repo)),
      );
      await tester.tap(find.byKey(const Key('btn_step_up_verify')));
      await tester.pumpAndSettle();
      expect(repo.calls, 0);
      expect(find.text(stepUpEmptyPasswordMessage), findsOneWidget);
    });
  });
}
