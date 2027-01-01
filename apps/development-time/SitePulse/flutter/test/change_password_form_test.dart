@Tags(['auth'])
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/change_password_form.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';

void main() {
  late http.Client previous;
  late DashboardController controller;
  late List<String> changes;

  setUp(() async {
    previous = ApiClient.transport;
    ApiClient.clearSession();
    changes = [];
    ApiClient.transport = MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'access_token': 'access',
              'refresh_token': 'refresh',
              'token_type': 'Bearer',
              'expires_in': 900,
              'user': {
                'id': '7',
                'full_name': 'Ece Yıldız',
                'email': 'ece.yildiz@sitepulse.test',
                'role': 'HOME_RESIDENT',
                'site_id': '1',
                'unit_id': '14',
                'auth_provider': 'LOCAL',
                'must_change_password': true,
                'permissions': [],
              },
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/v1/auth/change-password') {
        changes.add(request.url.path);
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'message':
                  'Şifre çok yaygın. Tahmin edilmesi daha zor bir şifre seçin.',
            }),
          ),
          422,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('[]', 200);
    });
    controller = DashboardController();
    await controller.loginWithPassword(
      'ece.yildiz@sitepulse.test',
      'temporary',
    );
  });

  tearDown(() {
    controller.dispose();
    ApiClient.clearSession();
    ApiClient.transport = previous;
  });

  Future<void> pumpForm(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ChangePasswordForm(controller: controller),
          ),
        ),
      ),
    );
  }

  // covers: SC-06-06-08
  testWidgets('refuses folded identity and predictable patterns inline', (
    tester,
  ) async {
    await pumpForm(tester);
    expect(
      find.text('Adınız veya e-posta adresinizle aynı, tekrarlanan ya da sıralı bir şifre kullanmayın.'),
      findsOneWidget,
    );
    final next = find.byKey(const Key('change_password_new'));
    const identityError = 'Şifre e-posta adresiniz veya adınızla aynı olamaz.';
    for (final value in [
      'Ece Yıldız',
      'Ece Yildiz',
      'ece yildiz',
      'ECE YILDIZ',
      'ECE YİLDİZ',
      'Ece Yı\u0308ldız',
      'ece.yildiz',
    ]) {
      await tester.enterText(next, value);
      await tester.pump();
      expect(find.text(identityError), findsOneWidget, reason: value);
    }
    for (final value in ['123456123456', 'aaaaaaaaaaaa', '1234567890']) {
      await tester.enterText(next, value);
      await tester.pump();
      expect(
        find.textContaining('Şifre çok kolay tahmin edilebilir.'),
        findsOneWidget,
      );
    }
    await tester.enterText(
      find.byKey(const Key('change_password_current')),
      'temporary',
    );
    await tester.enterText(
      find.byKey(const Key('change_password_confirm')),
      '1234567890',
    );
    await tester.tap(find.byKey(const Key('btn_submit_change_password')));
    await tester.pump();
    expect(changes, isEmpty);
  });

  testWidgets(
    'server policy refusal appears under the new password field and clears on edit',
    (tester) async {
      await pumpForm(tester);
      await tester.enterText(
        find.byKey(const Key('change_password_current')),
        'temporary',
      );
      final next = find.byKey(const Key('change_password_new'));
      await tester.enterText(next, 'Password123');
      await tester.enterText(
        find.byKey(const Key('change_password_confirm')),
        'Password123',
      );
      await tester.tap(find.byKey(const Key('btn_submit_change_password')));
      await tester.pumpAndSettle();
      expect(changes, hasLength(1));
      expect(
        find.text(
          'Şifre çok yaygın. Tahmin edilmesi daha zor bir şifre seçin.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('change_password_error')), findsNothing);
      await tester.enterText(next, 'Better-passphrase-2026!');
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Şifre çok yaygın. Tahmin edilmesi daha zor bir şifre seçin.',
        ),
        findsNothing,
      );
    },
  );

  testWidgets('server failure stays in the banner and can be retried', (tester) async {
    ApiClient.transport = MockClient((request) async {
      changes.add(request.url.path);
      return http.Response('', 500);
    });
    await pumpForm(tester);
    await tester.enterText(find.byKey(const Key('change_password_current')), 'temporary');
    await tester.enterText(find.byKey(const Key('change_password_new')), 'Better-passphrase-2026!');
    await tester.enterText(find.byKey(const Key('change_password_confirm')), 'Better-passphrase-2026!');
    await tester.tap(find.byKey(const Key('btn_submit_change_password')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('change_password_error')), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn_submit_change_password')));
    await tester.pumpAndSettle();
    expect(changes, hasLength(2));
  });

  testWidgets('password length counts Unicode characters in both messages', (tester) async {
    await pumpForm(tester);
    await tester.enterText(find.byKey(const Key('change_password_current')), 'temporary');
    await tester.enterText(find.byKey(const Key('change_password_new')), '😀😀😀😀😀');
    await tester.enterText(find.byKey(const Key('change_password_confirm')), '😀😀😀😀😀');
    await tester.tap(find.byKey(const Key('btn_submit_change_password')));
    await tester.pumpAndSettle();
    expect(find.text('Yeni şifre en az 10 karakter olmalıdır.'), findsOneWidget);
    expect(find.text('En az 10 karakter girin.'), findsOneWidget);
    expect(changes, isEmpty);
  });
}
