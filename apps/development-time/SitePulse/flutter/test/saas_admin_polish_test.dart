import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:decimal/decimal.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/components/saas_admin_view.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dialogs/add_site_dialog.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

void main() {
  for (final width in [400.0, 1280.0]) {
    testWidgets('confirmation actions fit the layout at width $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.reset);
      bool? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await AppFullscreenPage.pushConfirmation(
              context: context,
              title: 'Siteyi Sil',
              message: 'Emin misiniz?',
            ),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final confirm = find.byKey(const Key('btn_confirmation_confirm'));
      if (width >= 600) {
        expect(tester.getSize(confirm).width, lessThan(260));
        expect(tester.getCenter(confirm).dy, lessThan(500));
      } else {
        expect(tester.getCenter(confirm).dy, greaterThan(700));
      }
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });
  }

  test('concurrent initial loads of the site list share one request', () async {
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    final first = controller.loadSaasSites();
    expect(identical(first, controller.loadSaasSites()), isTrue);
    await first;
    expect(identical(first, controller.loadSaasSites()), isFalse);
  });

  testWidgets('site cards show the manager credential status', (tester) async {
    TenantSiteItem site(String id, bool pending) => TenantSiteItem(
          id: id,
          name: 'Site $id',
          city: 'İstanbul',
          address: '',
          status: 'ACTIVE',
          planType: 'STANDARD',
          totalUnits: 0,
          monthlyCollectionVolume: Decimal.zero,
          adminName: 'Yönetici',
          adminEmail: 'm$id@example.com',
          adminPhone: '',
          adminMustChangePassword: pending,
        );
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    controller.setSaasSitesForTesting([site('1', true), site('2', false)]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SaasAdminView(controller: controller, onAddSiteTap: () {}),
        ),
      ),
    ));

    expect(find.text('İlk giriş bekliyor'), findsOneWidget);
    expect(find.text('Aktif'), findsOneWidget);
  });

  testWidgets('new site form reports every invalid field inline', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.reset);
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showAddSiteDialog(context, controller),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Yönetici E-posta'), 'x');
    await tester.tap(find.byKey(const Key('btn_save_new_site')));
    await tester.pumpAndSettle();

    expect(find.text('Site adı zorunludur.'), findsOneWidget);
    expect(find.text('Yönetici ad soyad zorunludur.'), findsOneWidget);
    expect(find.text('Geçerli bir e-posta adresi giriniz.'), findsOneWidget);
  });
}
