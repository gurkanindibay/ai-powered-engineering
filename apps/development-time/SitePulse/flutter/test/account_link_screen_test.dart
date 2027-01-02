@Tags(['auth', 'residents'])
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/auth/account_link_screen.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/navigation/app_router.dart';

/// The page behind the single-use links (person module S2/S3/S5).
void main() {
  late http.Client previous;
  setUp(() => previous = ApiClient.transport);
  tearDown(() => ApiClient.transport = previous);

  Widget app(AccountLinkKind kind, String token, {VoidCallback? onDone}) => MaterialApp(
        home: AccountLinkScreen(kind: kind, token: token, onDone: onDone ?? () {}),
      );

  http.Response invalidToken() => http.Response(
        jsonEncode({
          'error': {
            'code': 'VALIDATION_ERROR',
            'message': 'This link is invalid or has expired. Ask your site manager for a new one.',
            'trace_id': 'req-9',
            'timestamp': '2026-11-10T00:00:00Z'
          }
        }),
        400,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  testWidgets('the person sets their own password and the token goes to the server once', (tester) async {
    final bodies = <Map<String, dynamic>>[];
    ApiClient.transport = MockClient((request) async {
      expect(request.url.path, '/api/v1/auth/activate');
      bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
      return http.Response('', 204);
    });
    await tester.pumpWidget(app(AccountLinkKind.activate, 'tok-123'));
    await tester.enterText(find.byKey(const Key('account_link_password')), 'Chosen-Pass-2026');
    await tester.enterText(find.byKey(const Key('account_link_password_repeat')), 'Chosen-Pass-2026');
    await tester.tap(find.byKey(const Key('account_link_submit')));
    await tester.pumpAndSettle();
    expect(bodies, [
      {'token': 'tok-123', 'new_password': 'Chosen-Pass-2026'}
    ]);
    expect(find.text('Hesabınız hazır'), findsOneWidget);
  });

  // covers: SC-06-07-03
  testWidgets('opening a second activation link resets the previous success', (tester) async {
    final controller = DashboardController(startAuthenticated: false, isTestMode: true);
    final router = AppRouterDelegate(controller);
    addTearDown(controller.dispose);
    addTearDown(router.dispose);
    ApiClient.transport = MockClient((_) async => http.Response('', 204));
    await tester.pumpWidget(MaterialApp.router(
      routerDelegate: router,
      routeInformationParser: const AppRouteParser(),
    ));
    await router.setNewRoutePath(Uri.parse('/activate?token=first'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('account_link_password')), 'Chosen-Pass-2026');
    await tester.enterText(find.byKey(const Key('account_link_password_repeat')), 'Chosen-Pass-2026');
    await tester.tap(find.byKey(const Key('account_link_submit')));
    await tester.pumpAndSettle();
    expect(find.text('Hesabınız hazır'), findsOneWidget);
    await router.setNewRoutePath(Uri.parse('/activate?token=second'));
    await tester.pumpAndSettle();
    expect(find.text('Hesabınız hazır'), findsNothing);
    expect(find.byKey(const Key('account_link_password')), findsOneWidget);
  });

  testWidgets('a short or mismatched password is caught before anything is sent', (tester) async {
    var calls = 0;
    ApiClient.transport = MockClient((_) async {
      calls++;
      return http.Response('', 204);
    });
    await tester.pumpWidget(app(AccountLinkKind.activate, 'tok-123'));
    await tester.enterText(find.byKey(const Key('account_link_password')), 'short');
    await tester.enterText(find.byKey(const Key('account_link_password_repeat')), 'different');
    await tester.tap(find.byKey(const Key('account_link_submit')));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.text('Şifre en az 10 karakter olmalı.'), findsOneWidget);
    expect(find.text('Şifreler aynı değil.'), findsOneWidget);
  });

  testWidgets('an expired link says what to do next instead of showing the form again', (tester) async {
    ApiClient.transport = MockClient((_) async => invalidToken());
    await tester.pumpWidget(app(AccountLinkKind.activate, 'old'));
    await tester.enterText(find.byKey(const Key('account_link_password')), 'Chosen-Pass-2026');
    await tester.enterText(find.byKey(const Key('account_link_password_repeat')), 'Chosen-Pass-2026');
    await tester.tap(find.byKey(const Key('account_link_submit')));
    await tester.pumpAndSettle();
    expect(find.text('Bağlantı kullanılamıyor'), findsOneWidget);
    expect(find.textContaining('Site yöneticinizden yeni bir etkinleştirme bağlantısı isteyin'), findsOneWidget);
    expect(find.byKey(const Key('account_link_submit')), findsNothing);
  });

  testWidgets('an expired reset link directs the user to password recovery', (tester) async {
    ApiClient.transport = MockClient((_) async => invalidToken());
    await tester.pumpWidget(app(AccountLinkKind.resetPassword, 'old'));
    await tester.enterText(find.byKey(const Key('account_link_password')), 'Chosen-Pass-2026');
    await tester.enterText(find.byKey(const Key('account_link_password_repeat')), 'Chosen-Pass-2026');
    await tester.tap(find.byKey(const Key('account_link_submit')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Giriş ekranından yeni bir şifre sıfırlama bağlantısı isteyin'), findsOneWidget);
  });

  testWidgets('an expired email confirmation link directs the user to the manager', (tester) async {
    ApiClient.transport = MockClient((_) async => invalidToken());
    await tester.pumpWidget(app(AccountLinkKind.confirmEmail, 'old'));
    await tester.pumpAndSettle();
    expect(find.textContaining('E-posta değişikliği için site yöneticinizden yeni bir bağlantı isteyin'), findsOneWidget);
  });

  testWidgets('an email confirmation link is applied on open', (tester) async {
    ApiClient.transport = MockClient((request) async {
      expect(request.url.path, '/api/v1/auth/confirm-email');
      expect(jsonDecode(request.body), {'token': 'mail-1'});
      return http.Response('', 204);
    });
    await tester.pumpWidget(app(AccountLinkKind.confirmEmail, 'mail-1'));
    await tester.pumpAndSettle();
    expect(find.text('E-posta adresiniz güncellendi'), findsOneWidget);
  });

  testWidgets('a link without a token is refused without a request', (tester) async {
    var calls = 0;
    ApiClient.transport = MockClient((_) async {
      calls++;
      return http.Response('', 204);
    });
    await tester.pumpWidget(app(AccountLinkKind.activate, ''));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.text('Bağlantı kullanılamıyor'), findsOneWidget);
  });
}
