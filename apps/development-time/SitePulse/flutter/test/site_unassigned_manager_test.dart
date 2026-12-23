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
}
