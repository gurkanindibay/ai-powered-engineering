import 'package:sitepulse/ui/components/saas_site_directory.dart';
import 'package:flutter/rendering.dart';
import 'package:sitepulse/l10n/handoff_strings.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:decimal/decimal.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/components/saas_admin_view.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dialogs/add_site_dialog.dart';
import 'package:sitepulse/ui/dashboard/dialogs/provisioning_dialogs.dart';
import 'package:sitepulse/ui/dashboard/dialogs/site_admin_dialogs.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';

void main() {
  for (final width in [400.0, 1280.0]) {
    testWidgets('confirmation actions fit the layout at width $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.reset);
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await AppFullscreenPage.pushConfirmation(
                    context: context,
                    title: 'Siteyi Sil',
                    message: 'Emin misiniz?',
                  ),
              child: const Text('open'),
            ),
          ),
        ),
      );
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
    TenantSiteItem site(String id, bool pending, {bool? expired}) =>
        TenantSiteItem(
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
          adminCredential: ManagerCredential(
            mustChangePassword: pending,
            temporaryPasswordExpiresAt: expired == null
                ? null
                : DateTime(2026, 3, 5, 9, 30),
            temporaryPasswordExpired: expired ?? false,
          ),
        );
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    controller.setSaasSitesForTesting([
      site('1', true, expired: false),
      site('2', false),
      site('3', true, expired: true),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SaasAdminView(controller: controller, onAddSiteTap: () {}),
          ),
        ),
      ),
    );

    expect(find.text('İlk giriş bekliyor'), findsOneWidget);
    expect(find.text('Aktif'), findsOneWidget);
    expect(find.text('Süresi doldu'), findsOneWidget);
    expect(
      find.text('Geçici şifre son geçerlilik: 05.03.2026 09:30'),
      findsNWidgets(2),
    );
  });

  testWidgets('new site form reports every invalid field inline', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.reset);
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAddSiteDialog(context, controller),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Yönetici E-posta (isteğe bağlı)'),
      'kotu@',
    );
    await tester.tap(find.byKey(const Key('btn_save_new_site')));
    await tester.pumpAndSettle();

    expect(find.text('Site adı zorunludur.'), findsOneWidget);
    expect(find.text('Yönetici ad soyad zorunludur.'), findsOneWidget);
    expect(
      find.text('Geçerli bir e-posta adresi girin (ör. ad@ornek.com).'),
      findsOneWidget,
    );
  });

  // covers: SC-03-03-04
  testWidgets('blank manager contacts stay blank and the login is announced', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.reset);
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAddSiteDialog(context, controller),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('yonetici@sitepulse.internal'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Site / Proje Adı *'),
      'Deneme Sitesi',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Yönetici Ad Soyad *'),
      'Ayşe Demir',
    );
    await tester.tap(find.byKey(const Key('btn_save_new_site')));
    await tester.pumpAndSettle();

    final site = controller.saasSites.firstWhere(
      (s) => s.name == 'Deneme Sitesi',
    );
    expect(site.adminPhone, isEmpty);
  });

  // covers: SC-03-03-06
  testWidgets('a taken manager e-mail is reported once, on its field', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.reset);
    final previousTransport = ApiClient.transport;
    final transport = MockClient(
      (request) async => request.method == 'POST'
          ? http.Response(
              jsonEncode({
                'error': {
                  'code': 'EMAIL_NOT_AVAILABLE',
                  'message': 'Address unavailable',
                },
              }),
              409,
            )
          : http.Response('[]', 200),
    );
    ApiClient.transport = transport;
    final controller = DashboardController();
    addTearDown(() {
      controller.dispose();
      ApiClient.transport = previousTransport;
      transport.close();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAddSiteDialog(context, controller),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Site / Proje Adı *'),
      'Deneme',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Yönetici Ad Soyad *'),
      'Ayşe Demir',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Yönetici E-posta (isteğe bağlı)'),
      'manager@example.test',
    );
    await tester.tap(find.byKey(const Key('btn_save_new_site')));
    await tester.pumpAndSettle();

    expect(find.text(HandoffStrings.emailTaken), findsOneWidget);
    expect(controller.authMessage, isNull);
    expect(
      controller.authSessionStore.lastSiteRegistrationErrorCode,
      'EMAIL_NOT_AVAILABLE',
    );

    await tester.enterText(
      find.widgetWithText(TextField, 'Yönetici E-posta (isteğe bağlı)'),
      'other@example.test',
    );
    await tester.pumpAndSettle();
    expect(find.text(HandoffStrings.emailTaken), findsNothing);
  });

  // covers: SC-03-03-06
  testWidgets('a taken generated login clears when the site name changes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.reset);
    final previousTransport = ApiClient.transport;
    final transport = MockClient(
      (request) async => request.method == 'POST'
          ? http.Response(
              jsonEncode({
                'error': {
                  'code': 'CONFLICT',
                  'message':
                      'An account with this email address already exists',
                },
              }),
              409,
            )
          : http.Response('[]', 200),
    );
    ApiClient.transport = transport;
    final controller = DashboardController();
    addTearDown(() {
      controller.dispose();
      ApiClient.transport = previousTransport;
      transport.close();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAddSiteDialog(context, controller),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Site / Proje Adı *'),
      'Deneme',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Yönetici Ad Soyad *'),
      'Ayşe Demir',
    );
    await tester.tap(find.byKey(const Key('btn_save_new_site')));
    await tester.pumpAndSettle();

    expect(find.text(HandoffStrings.emailTaken), findsOneWidget);
    expect(controller.authMessage, isNull);

    await tester.enterText(
      find.widgetWithText(TextField, 'Site / Proje Adı *'),
      'Başka',
    );
    await tester.pumpAndSettle();
    expect(find.text(HandoffStrings.emailTaken), findsNothing);
  });

  testWidgets('temporary manager password can be hidden and copied', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      },
    );
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSiteProvisionedDialog(
              context,
              controller,
              const ProvisionedSiteCredentials(
                siteId: '1',
                siteName: 'Site',
                planType: 'STANDARD',
                adminName: 'Yönetici',
                adminEmail: 'm@example.com',
                temporaryPassword: 'SP-123-PASS',
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Bu şifre yalnızca bir kez gösterilir'), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn_toggle_site_password')));
    await tester.pump();
    expect(find.text('SP-123-PASS'), findsNothing);
    await tester.tap(find.text(AppStrings.registrationCopyPassword));
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(copied, 'SP-123-PASS');
  });

  // covers: SC-03-06-03
  testWidgets('deleting a site requires typing its name', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.reset);
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    final site = TenantSiteItem(
      id: '9',
      name: 'Boş Site',
      city: 'İzmir',
      address: 'Bornova, İzmir',
      status: 'ACTIVE',
      planType: 'STANDARD',
      totalUnits: 0,
      monthlyCollectionVolume: Decimal.zero,
      adminName: 'Deniz Arslan',
      adminEmail: 'd@example.com',
      adminPhone: '',
      createdAt: DateTime(2026, 11, 19),
    );
    controller.setSaasSitesForTesting([site]);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => confirmDeleteSite(context, controller, site),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Yönetici hesabı devre dışı bırakılır: Deniz Arslan'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Bu sitede tahakkuk veya tahsilat kaydı yok.'),
      findsOneWidget,
    );
    // covers: SC-03-02-09
    expect(
      find.textContaining(
        'İzmir · Yönetici: Deniz Arslan · Oluşturma: 19.11.2026 · d@example.com',
      ),
      findsOneWidget,
    );

    final confirm = find.byKey(const Key('btn_confirmation_confirm'));
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Onaylamak için site adını yazın.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('delete_site_confirm_field')),
      'Boş',
    );
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Yazdığınız ad site adıyla eşleşmiyor.'), findsOneWidget);
    expect(controller.saasSites, hasLength(1));

    await tester.enterText(
      find.byKey(const Key('delete_site_confirm_field')),
      'Boş Site',
    );
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(controller.saasSites, isEmpty);
  });

  // covers: SC-03-02-08
  testWidgets(
    'phone dashboard puts results above KPI and filters behind Filtreler',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = DashboardController(isTestMode: true);
      addTearDown(controller.dispose);
      controller.setSaasSitesForTesting([
        TenantSiteItem(
          id: '1',
          name: 'Papatya',
          city: 'İstanbul',
          address: '',
          status: 'ACTIVE',
          planType: 'STANDARD',
          totalUnits: 0,
          monthlyCollectionVolume: Decimal.zero,
          adminName: '',
          adminEmail: '',
          adminPhone: '',
        ),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SaasAdminView(controller: controller, onAddSiteTap: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final searchY = tester
          .getTopLeft(find.byKey(const Key('saas_site_search')))
          .dy;
      final kpiY = tester
          .getTopLeft(find.byKey(const Key('saas_overdue_kpi')))
          .dy;
      expect(searchY, lessThan(kpiY));
      expect(find.text('Filtreler'), findsOneWidget);
      expect(find.byKey(const Key('saas_site_attention_filter')), findsNothing);
      await tester.ensureVisible(find.text('Filtreler'));
      await tester.tap(find.text('Filtreler'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('saas_site_attention_filter')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'password reset asks for the step-up password before any request',
    (tester) async {
      final controller = DashboardController(isTestMode: true);
      addTearDown(controller.dispose);
      final site = TenantSiteItem(
        id: '9',
        name: 'Site',
        city: 'İzmir',
        address: '',
        status: 'ACTIVE',
        planType: 'STANDARD',
        totalUnits: 0,
        monthlyCollectionVolume: Decimal.zero,
        adminName: 'Deniz',
        adminEmail: 'd@example.com',
        adminPhone: '',
      );
      controller.setSaasSitesForTesting([site]);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => confirmResetAdminPassword(
                context,
                controller,
                site,
                stepUpRepository: _FakeSecurity(),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Şifreyi Yenile'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('step_up_password')), findsOneWidget);
      expect(controller.provisionedCredentials, isNull);
      await tester.enterText(
        find.byKey(const Key('step_up_password')),
        'correct',
      );
      await tester.tap(find.byKey(const Key('btn_step_up_verify')));
      await tester.pumpAndSettle();
      expect(controller.provisionedCredentials, isNotNull);
    },
  );

  // covers: SC-03-02-05
  testWidgets(
    'dashboard filters sites, flags problems and opens the detail view',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 2400);
      addTearDown(tester.view.reset);
      TenantSiteItem site(String id, String name, {int units = 4}) =>
          TenantSiteItem(
            id: id,
            name: name,
            city: 'İzmir',
            address: '',
            status: 'ACTIVE',
            planType: 'STANDARD',
            totalUnits: units,
            monthlyCollectionVolume: Decimal.zero,
            adminName: 'Deniz',
            adminEmail: 'd@example.com',
            adminPhone: '',
          );
      final controller = DashboardController(isTestMode: true);
      addTearDown(controller.dispose);
      controller.setSaasSitesForTesting([
        site('1', 'Papatya'),
        site('2', 'İris', units: 0),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SaasAdminView(controller: controller, onAddSiteTap: () {}),
            ),
          ),
        ),
      );
      expect(find.text('Dairesi yok'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('saas_site_search')), 'iris');
      await tester.pumpAndSettle();
      expect(find.text('Papatya'), findsNothing);
      await tester.enterText(find.byKey(const Key('saas_site_search')), '');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('saas_site_attention_filter')));
      await tester.pumpAndSettle();
      expect(find.text('Papatya'), findsNothing);
      expect(find.text('İris'), findsOneWidget);

      await tester.tap(find.text('İris'));
      await tester.pumpAndSettle();
      expect(find.text('Site sağlık özeti'), findsOneWidget);
    },
  );

  // covers: SC-03-02-92, SC-03-02-93
  testWidgets(
    'an expired manager password needs attention and can be renewed',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 2400);
      addTearDown(tester.view.reset);
      final controller = DashboardController(isTestMode: true);
      addTearDown(controller.dispose);
      TenantSiteItem site(String id, String name, {required bool expired}) =>
          TenantSiteItem(
            id: id,
            name: name,
            city: 'İzmir',
            address: '',
            status: 'ACTIVE',
            planType: 'STANDARD',
            totalUnits: 4,
            monthlyCollectionVolume: Decimal.parse('200.00'),
            collectedAmount: Decimal.parse('50.00'),
            adminName: 'Deniz',
            adminEmail: 'd@example.com',
            adminPhone: '',
            adminCredential: ManagerCredential(
              mustChangePassword: true,
              temporaryPasswordExpired: expired,
            ),
          );
      controller.setSaasSitesForTesting([
        site('1', 'Papatya', expired: false),
        site('2', 'Lale', expired: true),
      ]);
      final reset = <String>[];
      final edited = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SaasAdminView(
                controller: controller,
                onAddSiteTap: () {},
                onEditSiteTap: (s) => edited.add(s.id),
                onResetPasswordTap: (s) => reset.add(s.id),
              ),
            ),
          ),
        ),
      );
      // covers: SC-03-02-07
      expect(find.text('Dikkat gerektiren site'), findsOneWidget);
      expect(find.textContaining('(Listede)'), findsNothing);
      await tester.tap(find.byKey(const Key('saas_site_attention_filter')));
      await tester.pumpAndSettle();
      expect(find.text('Lale'), findsWidgets);
      expect(find.text('Papatya'), findsNothing);
      await tester.tap(find.byKey(const Key('saas_waiting_expired_2')));
      await tester.pumpAndSettle();
      expect(reset, ['2']);
      reset.clear();

      await tester.tap(find.byKey(const Key('btn_site_detail_2')));
      await tester.pumpAndSettle();
      expect(find.text('%25,0'), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_detail_reset_password')));
      await tester.pumpAndSettle();
      expect(reset, ['2']);
      expect(find.text('Site sağlık özeti'), findsNothing);

      await tester.tap(find.byKey(const Key('btn_site_detail_2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_detail_edit_site')));
      await tester.pumpAndSettle();
      expect(edited, ['2']);
    },
  );

  // covers: SC-03-02-06
  testWidgets('the Sites tab shows the directory without platform totals', (
    tester,
  ) async {
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SaasAdminView(
              controller: controller,
              directoryOnly: true,
              onAddSiteTap: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Siteler'), findsOneWidget);
    expect(find.text('Toplam Tahsilat'), findsNothing);
  });

  // covers: SC-03-02-90
  testWidgets('a phone-width site card shows the whole manager contact', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.reset);
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    controller.setSaasSitesForTesting([
      TenantSiteItem(
        id: '1',
        name: 'Site 1',
        city: 'İstanbul',
        address: '',
        status: 'ACTIVE',
        planType: 'STANDARD',
        totalUnits: 0,
        monthlyCollectionVolume: Decimal.zero,
        adminName: 'Yönetici',
        adminEmail: 'po.manager@example.com',
        adminPhone: '0532 123 45 67',
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SaasAdminView(controller: controller, onAddSiteTap: () {}),
          ),
        ),
      ),
    );
    final contact = find.byKey(const Key('site_card_contact_1'));
    expect(
      tester.widget<SelectableText>(contact).data,
      '0532 123 45 67 • po.manager@example.com',
    );
    expect(
      tester.getTopLeft(contact).dy,
      greaterThan(tester.getBottomLeft(find.text('Yönetici')).dy),
    );
  });

  // covers: SC-03-02-97
  testWidgets('the selected sort label is not truncated', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SaasSiteDirectory(
            sites: const [],
            itemBuilder: (_, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.tap(find.text(SiteSort.registry.label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(SiteSort.overdue.label).last);
    await tester.pumpAndSettle();

    final label = tester.renderObject<RenderParagraph>(
      find.text(SiteSort.overdue.label).hitTestable(),
    );
    expect(
      label.size.width,
      greaterThanOrEqualTo(label.getMaxIntrinsicWidth(double.infinity) - 0.5),
    );
  });

  // covers: SC-03-07-91
  testWidgets('the renewed password explanation is shown in full at 375px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSiteProvisionedDialog(
              context,
              controller,
              const ProvisionedSiteCredentials(
                siteId: '1',
                siteName: 'Begonya Sitesi',
                adminName: 'Yönetici',
                adminEmail: 'm@example.com',
                temporaryPassword: 'x',
                planType: 'STANDARD',
                isRenewal: true,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final explanation = tester.renderObject<RenderParagraph>(
      find.textContaining('şifresini değiştirmek zorundadır'),
    );
    expect(explanation.maxLines, isNull);
    expect(explanation.didExceedMaxLines, isFalse);
  });
}

class _FakeSecurity extends Fake implements AuthSecurityRepository {
  @override
  Future<bool> verifyStepUpPassword(String password) async =>
      password == 'correct';
}
