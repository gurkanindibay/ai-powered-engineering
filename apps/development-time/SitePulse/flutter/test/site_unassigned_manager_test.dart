import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/saas_admin_view.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dialogs/site_admin_dialogs.dart';

void main() {
  testWidgets('a site without a manager shows a badge and blank edit fields', (
    tester,
  ) async {
    ApiClient.transport = MockClient((request) async {
      final sites = request.url.path.endsWith('/sites');
      return http.Response(
        sites
            ? '[{"site_id":"1","site_name":"Kardelen","total_units":0,'
                  '"primary_manager_name":"","primary_manager_email":"",'
                  '"primary_manager_phone":""}]'
            : '{}',
        sites ? 200 : 404,
        request: request,
      );
    });
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = DashboardController();
    addTearDown(controller.dispose);
    await tester.runAsync(controller.fetchSaasSites);
    final site = controller.saasSites.single;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SaasAdminView(
              controller: controller,
              onAddSiteTap: () {},
              onResetPasswordTap: (_) => fail('no manager to reset'),
              onEditSiteTap: (s) => showEditSiteDialog(
                tester.element(find.byType(SaasAdminView)),
                controller,
                s,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Atanmamış'), findsOneWidget);
    expect(find.byTooltip('Bu siteye atanmış yönetici yok.'), findsOneWidget);
    await tester.tap(find.text('Şifre Yenile'));

    await tester.tap(find.byKey(Key('btn_edit_site_${site.id}')));
    await tester.pumpAndSettle();
    for (final field in ['name', 'email', 'phone']) {
      final editable = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(Key('edit_site_admin_${field}_field')),
          matching: find.byType(EditableText),
        ),
      );
      expect(editable.controller.text, isEmpty);
    }
  });

  // covers: SC-01-01-92
  // covers: SC-03-02-11
  testWidgets('a refused manager e-mail keeps the edit form and its input', (
    tester,
  ) async {
    const refusal = 'Bu e-posta adresi zaten kullanımda.';
    ApiClient.transport = MockClient((request) async {
      final list = request.url.path.endsWith('/sites') && request.method == 'GET';
      return http.Response.bytes(
        utf8.encode(
          list
              ? '[{"site_id":"1","site_name":"Kardelen","total_units":0,'
                    '"primary_manager_name":"Ali Veli",'
                    '"primary_manager_email":"ali@ornek.com",'
                    '"primary_manager_phone":"05321112233"}]'
              : '{"message":"$refusal"}',
        ),
        list ? 200 : 409,
        headers: {'content-type': 'application/json; charset=utf-8'},
        request: request,
      );
    });
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = DashboardController();
    addTearDown(controller.dispose);
    await tester.runAsync(controller.fetchSaasSites);
    final site = controller.saasSites.single;
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    showEditSiteDialog(tester.element(find.byType(Scaffold)), controller, site);
    await tester.pumpAndSettle();
    final email = find.byKey(const Key('edit_site_admin_email_field'));
    await tester.ensureVisible(email);
    await tester.enterText(email, 'used@ornek.com');
    await tester.tap(find.byKey(const Key('btn_save_site_edit')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Eski e-posta: ali@ornek.com'), findsOneWidget);
    expect(find.textContaining('Yeni e-posta: used@ornek.com'), findsOneWidget);
    await tester.tap(find.text('E-postayı değiştir'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('edit_site_admin_email_field')), findsOneWidget);
    expect(find.text('used@ornek.com'), findsOneWidget);
    expect(find.textContaining(refusal), findsOneWidget);
    expect(controller.authMessage, isNull);
  });

  testWidgets('a connection failure on site edit shows one error message', (
    tester,
  ) async {
    ApiClient.transport = MockClient((request) async {
      if (request.method == 'GET' && request.url.path.endsWith('/sites')) {
        return http.Response(
          '[{"site_id":"1","site_name":"Kardelen","total_units":0,'
          '"primary_manager_name":"Ali Veli",'
          '"primary_manager_email":"ali@ornek.com",'
          '"primary_manager_phone":"05321112233"}]',
          200,
        );
      }
      throw http.ClientException('offline');
    });
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = DashboardController();
    addTearDown(controller.dispose);
    await tester.runAsync(controller.fetchSaasSites);
    final site = controller.saasSites.single;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showEditSiteDialog(context, controller, site),
        child: const Text('Edit'),
      ),
    ))));
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_save_site_edit')));
    await tester.pumpAndSettle();
    expect(
      find.text('Bağlantı hatası: site bilgileri kaydedilemedi.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('edit_site_admin_email_field')), findsOneWidget);
    expect(controller.authMessage, isNull);
  });
}
