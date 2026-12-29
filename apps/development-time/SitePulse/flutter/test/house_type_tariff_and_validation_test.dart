@Tags(['finance', 'residents'])
library;

import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse/ui/components/house_types_modal.dart';
import 'package:sitepulse/ui/residents/owners_residents_module_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('House Type & Tariff Configuration Tests', () {
    test('HouseTypeTariff serialization and deserialization roundtrip', () {
      final tariff = HouseTypeTariff(
        id: 'ht-1',
        siteId: 'site-1',
        typeName: '3+1',
        duesAmount: Decimal.parse('1800.00'),
        description: '3 Oda 1 Salon Standart Daire',
      );

      final json = tariff.toJson();
      expect(json['id'], equals('ht-1'));
      expect(json['type_name'], equals('3+1'));
      expect(json['dues_amount'], equals('1800'));

      final fromJson = HouseTypeTariff.fromJson(json);
      expect(fromJson.id, equals(tariff.id));
      expect(fromJson.siteId, equals(tariff.siteId));
      expect(fromJson.typeName, equals('3+1'));
      expect(fromJson.duesAmount, equals(Decimal.parse('1800.00')));
      expect(fromJson.description, equals('3 Oda 1 Salon Standart Daire'));
    });

    test('DashboardController initializes with default site tariffs', () {
      final controller = DashboardController(isTestMode: true);
      controller.switchSessionRole(UserRole.siteManager);

      expect(controller.houseTypes, isNotEmpty);
      expect(controller.houseTypes.any((h) => h.typeName == '1+1'), isTrue);
      expect(controller.houseTypes.any((h) => h.typeName == '2+1'), isTrue);
      expect(controller.houseTypes.any((h) => h.typeName == '3+1'), isTrue);
    });

    test('DashboardController can add, update, and delete house types in test mode', () async {
      final controller = DashboardController(isTestMode: true);
      controller.switchSessionRole(UserRole.siteManager);

      final initialCount = controller.houseTypes.length;

      // Add Villa tariff
      final addError = await controller.saveHouseType(
        typeName: 'Villa',
        duesAmount: Decimal.parse('3500.00'),
        description: 'Müstakil Bahçeli Villa',
      );
      expect(addError, isNull);
      expect(controller.houseTypes.length, equals(initialCount + 1));
      final villa = controller.houseTypes.firstWhere((h) => h.typeName == 'Villa');
      expect(villa.duesAmount, equals(Decimal.parse('3500.00')));

      // Adding a duplicate name without an id is refused and preserves the existing amount.
      final duplicateError = await controller.saveHouseType(
        typeName: ' villa ',
        duesAmount: Decimal.parse('900.00'),
      );
      expect(duplicateError, isNotNull);
      expect(duplicateError, contains('Villa'));
      expect(
        controller.houseTypes.firstWhere((h) => h.typeName == 'Villa').duesAmount,
        equals(Decimal.parse('3500.00')),
      );

      // Update Villa tariff by id
      final updateError = await controller.saveHouseType(
        id: villa.id,
        typeName: 'Villa',
        duesAmount: Decimal.parse('4000.00'),
        description: 'Müstakil Villa (Güncellendi)',
      );
      expect(updateError, isNull);
      final updatedVilla = controller.houseTypes.firstWhere((h) => h.typeName == 'Villa');
      expect(updatedVilla.duesAmount, equals(Decimal.parse('4000.00')));
      expect(updatedVilla.description, equals('Müstakil Villa (Güncellendi)'));

      // Delete Villa tariff
      final deleted = await controller.deleteHouseType(updatedVilla.id);
      expect(deleted, isTrue);
      expect(controller.houseTypes.any((h) => h.typeName == 'Villa'), isFalse);
    });

    test('saveHouseType refuses 409 conflict without mutating local state and uses PUT for edits', () async {
      final originalTransport = ApiClient.transport;
      addTearDown(() {
        ApiClient.transport = originalTransport;
      });
      final requests = <http.Request>[];
      ApiClient.transport = MockClient((request) async {
        requests.add(request);
        if (request.method == 'POST' && request.url.path == '/api/v1/site-admin/house-types') {
          return http.Response(
            jsonEncode({
              'error': {
                'code': 'CONFLICT',
                'message': "'2+1' konut tipi zaten ₺1750.75 tutarıyla tanımlı.",
              },
            }),
            409,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.method == 'PUT' && request.url.path == '/api/v1/site-admin/house-types/2') {
          return http.Response(
            jsonEncode({
              'id': '2',
              'site_id': 'site-1',
              'type_name': '2+1',
              'dues_amount': '900.00',
              'description': null,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.method == 'GET' && request.url.path == '/api/v1/site-admin/house-types') {
          return http.Response(
            jsonEncode([
              {
                'id': '2',
                'site_id': 'site-1',
                'type_name': '2+1',
                'dues_amount': '900.00',
                'description': null,
              },
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 404);
      });

      final controller = DashboardController();
      addTearDown(controller.dispose);
      controller.setHouseTypesForTesting([
        HouseTypeTariff(
          id: '2',
          siteId: 'site-1',
          typeName: '2+1',
          duesAmount: Decimal.parse('1750.75'),
        ),
      ]);

      final dupError = await controller.saveHouseType(
        typeName: '2+1',
        duesAmount: Decimal.parse('900.00'),
        siteId: 'site-1',
      );
      expect(dupError, contains("'2+1' konut tipi zaten"));
      expect(controller.houseTypes.single.duesAmount, equals(Decimal.parse('1750.75')));

      final editError = await controller.saveHouseType(
        id: '2',
        typeName: '2+1',
        duesAmount: Decimal.parse('900.00'),
        siteId: 'site-1',
      );
      expect(editError, isNull);
      expect(requests.any((r) => r.method == 'PUT' && r.url.path == '/api/v1/site-admin/house-types/2'), isTrue);
      expect(controller.houseTypes.single.duesAmount, equals(Decimal.parse('900.00')));
    });
  });

  group('Add Resident Dialog Validation & House Type Selection UI Tests', () {
    late DashboardController controller;

    setUp(() {
      controller = DashboardController(isTestMode: true);
      controller.switchSessionRole(UserRole.siteManager);
      controller.setHouseTypesForTesting([
        HouseTypeTariff(id: '1', siteId: 'site-1', typeName: '1+1', duesAmount: Decimal.parse('1000.00')),
        HouseTypeTariff(id: '2', siteId: 'site-1', typeName: '2+1', duesAmount: Decimal.parse('1400.00')),
        HouseTypeTariff(id: '3', siteId: 'site-1', typeName: '3+1', duesAmount: Decimal.parse('1800.00')),
        HouseTypeTariff(id: '4', siteId: 'site-1', typeName: 'Dublex', duesAmount: Decimal.parse('2500.00')),
      ]);
    });

    // REQ-042: the manager registers a unit in the owners & residents module, which chooses the
    // owner with the shared person picker; the page has no name, phone or email inputs.
    testWidgets('Manuel Sakin Ekle opens the module registration with a person picker', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(home: Scaffold(body: DashboardScreen(controller: controller))));
      await tester.pumpAndSettle();

      final addResidentBtn = find.text('Manuel Sakin Ekle').first;
      await tester.ensureVisible(addResidentBtn);
      await tester.pumpAndSettle();
      await tester.tap(addResidentBtn);
      await tester.pumpAndSettle();

      expect(find.text('Yeni Daire / Sakin Tanımla'), findsOneWidget);
      expect(find.byKey(const Key('module_new_resident_name')), findsOneWidget);
      for (final label in ['Ad Soyad', 'E-posta (Doğrulama zorunlu)', 'Telefon (Doğrulama zorunlu)']) {
        expect(find.widgetWithText(TextField, label), findsNothing, reason: label);
      }

      // Saving without a chosen owner is refused on the page.
      final saveBtn = find.byKey(const Key('module_save_new_resident_btn'));
      await tester.ensureVisible(saveBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(find.text('Lütfen geçerli bir Daire No giriniz ve Kat Maliki kişisini seçiniz.'), findsOneWidget);
    });

    testWidgets('Opening Konut Tipleri & Tarifeler dialog displays tariffs and allows management', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DashboardScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap 'Konut Tipleri & Tarifeler' button
      final tariffsBtn = find.text('Konut Tipleri & Tarifeler').first;
      expect(tariffsBtn, findsOneWidget);
      await tester.ensureVisible(tariffsBtn);
      await tester.pumpAndSettle();
      await tester.tap(tariffsBtn);
      await tester.pumpAndSettle();

      // Dialog should be displayed
      expect(find.text('Konut Tipleri & Aidat Tarifeleri'), findsOneWidget);
      expect(find.text('1+1'), findsOneWidget);
      expect(find.text('2+1'), findsOneWidget);
      expect(find.text('3+1'), findsOneWidget);
      expect(find.text('Dublex'), findsOneWidget);
      expect(find.text('₺1.800,00'), findsOneWidget);
    });

    testWidgets('house type management waits for tariffs to load before opening', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final loadingController = _DelayedHouseTypesController();
      loadingController.switchSessionRole(UserRole.siteManager);
      loadingController.setHouseTypesForTesting([]);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: DashboardScreen(controller: loadingController))));
      await tester.pumpAndSettle();

      final tariffsButton = find.text('Konut Tipleri & Tarifeler').first;
      await tester.ensureVisible(tariffsButton);
      await tester.tap(tariffsButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Konut Tipleri & Aidat Tarifeleri'), findsOneWidget);
      expect(find.bySemanticsLabel('Yükleniyor'), findsOneWidget);
      expect(loadingController.refreshCalls, 1);

      loadingController.finishLoading();
      await tester.pumpAndSettle();

      expect(find.text('Konut Tipleri & Aidat Tarifeleri'), findsOneWidget);
      expect(find.text('2+1'), findsOneWidget);
    });

    testWidgets('rapid tariff taps share one refresh and one fullscreen page', (tester) async {
      final loadingController = _DelayedHouseTypesController();
      loadingController.switchSessionRole(UserRole.siteManager);
      await tester.pumpWidget(MaterialApp(home: const Scaffold(body: SizedBox())));
      final context = tester.element(find.byType(SizedBox));

      final firstPush = showManageHouseTypesFullscreen(context, loadingController);
      await showManageHouseTypesFullscreen(context, loadingController);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(loadingController.refreshCalls, 1);
      expect(find.text('Konut Tipleri & Aidat Tarifeleri'), findsOneWidget);
      expect(find.bySemanticsLabel('Yükleniyor'), findsOneWidget);

      loadingController.finishLoading();
      await tester.pumpAndSettle();
      expect(find.text('2+1'), findsOneWidget);
      expect(find.text('Konut Tipleri & Aidat Tarifeleri'), findsOneWidget);

      Navigator.of(tester.element(find.text('Konut Tipleri & Aidat Tarifeleri'))).pop();
      await tester.pumpAndSettle();
      await firstPush;
    });

    testWidgets('refresh failure reports the error and keeps cached tariffs visible', (tester) async {
      final failingController = _FailedHouseTypesController();
      failingController.switchSessionRole(UserRole.siteManager);
      failingController.setHouseTypesForTesting([
        HouseTypeTariff(
          id: 'cached',
          siteId: 'site-1',
          typeName: 'Cached 2+1',
          duesAmount: Decimal.parse('1400.00'),
        ),
      ]);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: DashboardScreen(controller: failingController))));
      await tester.pumpAndSettle();

      final tariffsButton = find.text('Konut Tipleri & Tarifeler').first;
      await tester.ensureVisible(tariffsButton);
      await tester.tap(tariffsButton);
      await tester.pumpAndSettle();

      expect(find.text('Konut Tipleri & Aidat Tarifeleri'), findsOneWidget);
      expect(find.text('Cached 2+1'), findsOneWidget);
      expect(find.byTooltip('Tarifeler yenilenemedi. Son kayıtlı tarifeler gösteriliyor.'), findsOneWidget);
      expect(find.text('Tarifeler yenilenemedi. Son kayıtlı tarifeler gösteriliyor.'), findsOneWidget);
    });

    // covers: SC-02-01-07
    testWidgets('dashboard, owners module, and registration refresh tariffs after opening', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = _DelayedHouseTypesController();
      controller.switchSessionRole(UserRole.siteManager);
      controller.setHouseTypesForTesting([]);

      await tester.pumpWidget(MaterialApp(home: Scaffold(body: DashboardScreen(controller: controller))));
      await tester.pumpAndSettle();
      final dashboardTariffsButton = find.text('Konut Tipleri & Tarifeler').first;
      await tester.ensureVisible(dashboardTariffsButton);
      await tester.tap(dashboardTariffsButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      controller.finishLoading();
      await tester.pumpAndSettle();
      expect(find.text('2+1'), findsOneWidget);
      Navigator.of(tester.element(find.text('Konut Tipleri & Aidat Tarifeleri'))).pop();
      await tester.pumpAndSettle();

      controller.setHouseTypesForTesting([]);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller)))));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('residents_more_menu')));
      await tester.pumpAndSettle();
      final ownersModuleTariffsButton = find.text('Konut Tipleri & Tarifeler').first;
      await tester.tap(ownersModuleTariffsButton);
      await tester.pumpAndSettle();
      expect(find.text('2+1'), findsOneWidget);
      Navigator.of(tester.element(find.text('Konut Tipleri & Aidat Tarifeleri'))).pop();
      await tester.pumpAndSettle();

      controller.setHouseTypesForTesting([]);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: DashboardScreen(controller: controller))));
      await tester.pumpAndSettle();
      final addResidentButton = find.text('Manuel Sakin Ekle').first;
      await tester.ensureVisible(addResidentButton);
      await tester.tap(addResidentButton);
      await tester.pumpAndSettle();
      final registrationTariffsButton = find.byKey(const Key('module_add_house_type'));
      expect(registrationTariffsButton, findsOneWidget);
      await tester.ensureVisible(registrationTariffsButton);
      await tester.tap(registrationTariffsButton);
      await tester.pumpAndSettle();
      expect(find.text('2+1'), findsOneWidget);
      expect(controller.refreshCalls, 3);
    });

    testWidgets('house type management validates, creates, and deletes a tariff through the UI', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(home: Scaffold(body: DashboardScreen(controller: controller))));
      await tester.pumpAndSettle();
      final tariffsButton = find.text('Konut Tipleri & Tarifeler').first;
      await tester.ensureVisible(tariffsButton);
      await tester.pumpAndSettle();
      await tester.tap(tariffsButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yeni Konut Tipi Ekle').first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      expect(find.text('Lütfen Konut Tipi adını giriniz (örn: 2+1, 3+1).'), findsOneWidget);

      await tester.enterText(find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.labelText == 'Konut Tipi Adı (örn: 1+1, 2+1, 3+1, Dubleks)'), 'Penthouse');
      await tester.enterText(find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.labelText == 'Aylık Aidat Tutarı (₺)'), '3250.50');
      await tester.enterText(find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.labelText == 'Açıklama (Opsiyonel)'), 'Üst kat daire');
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();

      expect(controller.houseTypes.any((item) => item.typeName == 'Penthouse'), isTrue);
      expect(find.text('Penthouse'), findsOneWidget);
      expect(find.text('Üst kat daire'), findsOneWidget);

      await tester.tap(find.byTooltip('Tarifeyi sil').last);
      await tester.pumpAndSettle();
      expect(find.text('Penthouse tarifesini silmek istediğinize emin misiniz?'), findsOneWidget);
      await tester.tap(find.text('Sil').last);
      await tester.pumpAndSettle();
      expect(controller.houseTypes.any((item) => item.typeName == 'Penthouse'), isFalse);
      expect(find.text('Penthouse'), findsNothing);
    });

    testWidgets('adding a duplicate house type name in the UI refuses overwrite and shows error', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(home: Scaffold(body: DashboardScreen(controller: controller))));
      await tester.pumpAndSettle();
      final tariffsButton = find.text('Konut Tipleri & Tarifeler').first;
      await tester.ensureVisible(tariffsButton);
      await tester.pumpAndSettle();
      await tester.tap(tariffsButton);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Yeni Konut Tipi Ekle').first);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.labelText == 'Konut Tipi Adı (örn: 1+1, 2+1, 3+1, Dubleks)'),
        '2+1',
      );
      await tester.enterText(
        find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.labelText == 'Aylık Aidat Tutarı (₺)'),
        '900',
      );
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();

      expect(find.textContaining("'2+1' konut tipi zaten"), findsOneWidget);
      expect(
        controller.houseTypes.firstWhere((item) => item.typeName == '2+1').duesAmount,
        equals(Decimal.parse('1400.00')),
      );
    });

    testWidgets('Manuel Sakin Ekle registration presents blocks in a dropdown', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      controller.setBlocksForTesting(['A Blok', 'B Blok', 'C Blok']);

      await tester.pumpWidget(MaterialApp(home: Scaffold(body: DashboardScreen(controller: controller))));
      await tester.pumpAndSettle();

      final addResidentBtn = find.text('Manuel Sakin Ekle').first;
      await tester.ensureVisible(addResidentBtn);
      await tester.pumpAndSettle();
      await tester.tap(addResidentBtn);
      await tester.pumpAndSettle();

      final blockDropdown = find.byKey(const Key('module_new_resident_block'));
      expect(blockDropdown, findsOneWidget);
      await tester.ensureVisible(blockDropdown);
      await tester.pumpAndSettle();
      await tester.tap(blockDropdown);
      await tester.pumpAndSettle();

      expect(find.text('B Blok'), findsWidgets);
      expect(find.text('C Blok'), findsWidgets);
      await tester.tap(find.text('B Blok').last);
      await tester.pumpAndSettle();
      expect(find.text('B Blok'), findsWidgets);
    });

    testWidgets('SaaS Add Site Dialog allows defining blocks list for new site', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      controller.switchSessionRole(UserRole.saasAdmin);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DashboardScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Find "Yeni Site Kaydet" button
      final addSiteBtn = find.text('Yeni Site Kaydet');
      expect(addSiteBtn, findsOneWidget);
      await tester.ensureVisible(addSiteBtn);
      await tester.pumpAndSettle();
      await tester.tap(addSiteBtn);
      await tester.pumpAndSettle();

      expect(find.text('Yeni Site / Kompleks Kaydet'), findsOneWidget);

      // Verify blocks field is present with default value
      final blocksField = find.byKey(const Key('add_site_blocks_field'));
      expect(blocksField, findsOneWidget);
      expect(find.text('A Blok, B Blok'), findsOneWidget);

      // Change blocks to 3 custom blocks
      await tester.enterText(blocksField, '1. Blok, 2. Blok, 3. Blok');
      await tester.enterText(find.widgetWithText(TextField, 'Site / Proje Adı *'), 'Çamlıca Konakları');
      await tester.enterText(find.widgetWithText(TextField, 'Yönetici Ad Soyad *'), 'Serkan Çetin');
      await tester.enterText(find.widgetWithText(TextField, 'Yönetici E-posta (isteğe bağlı)'), 'serkan@camlica.com');

      final submitBtn = find.text('Siteyi Kaydet & Yetkilendir');
      await tester.ensureVisible(submitBtn);
      await tester.pumpAndSettle();
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      // Modal closed and new site registered with blocks
      expect(find.text('Yeni Site / Kompleks Kaydet'), findsNothing);
      expect(controller.saasSites.any((s) => s.name == 'Çamlıca Konakları'), isTrue);
      final registered = controller.saasSites.firstWhere((s) => s.name == 'Çamlıca Konakları');
      expect(registered.blocks, equals(['1. Blok', '2. Blok', '3. Blok']));

      // Dismiss credentials dialog if open
      if (find.text('Tamam').evaluate().isNotEmpty) {
        await tester.ensureVisible(find.text('Tamam'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tamam'));
        await tester.pumpAndSettle();
      }
    });

    testWidgets(
      'SaaS Add Site Dialog marks city hint as example and saves empty when untouched',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        controller.switchSessionRole(UserRole.saasAdmin);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: DashboardScreen(controller: controller)),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Yeni Site Kaydet'));
        await tester.pumpAndSettle();

        final cityWrapper = find.byKey(const Key('add_site_city_field'));
        expect(cityWrapper, findsOneWidget);
        final cityField = tester.widget<TextField>(
          find.descendant(of: cityWrapper, matching: find.byType(TextField)),
        );
        expect(cityField.decoration?.labelText, 'Şehir');
        expect(cityField.decoration?.hintText, 'ör. İstanbul');
        expect(
          cityField.decoration?.floatingLabelBehavior,
          isNot(FloatingLabelBehavior.always),
        );

        await tester.enterText(
          find.widgetWithText(TextField, 'Site / Proje Adı *'),
          'Şehirsiz Site',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Yönetici Ad Soyad *'),
          'Deniz Kaya',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Yönetici E-posta (isteğe bağlı)'),
          'deniz@sehirsiz.com',
        );

        final submitBtn = find.text('Siteyi Kaydet & Yetkilendir');
        await tester.ensureVisible(submitBtn);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        final registered = controller.saasSites.firstWhere(
          (s) => s.name == 'Şehirsiz Site',
        );
        expect(registered.city, isEmpty);

        if (find.text('Tamam').evaluate().isNotEmpty) {
          await tester.ensureVisible(find.text('Tamam'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Tamam'));
          await tester.pumpAndSettle();
        }
      },
    );
  });
}

class _DelayedHouseTypesController extends DashboardController {
  final Completer<void> _loadCompleter = Completer<void>();
  int refreshCalls = 0;

  _DelayedHouseTypesController() : super(isTestMode: true);

  @override
  Future<bool> refreshHouseTypes({String? siteId, int? requestGeneration}) async {
    refreshCalls++;
    await _loadCompleter.future;
    setHouseTypesForTesting([
      HouseTypeTariff(id: '2', siteId: 'site-1', typeName: '2+1', duesAmount: Decimal.parse('1400.00')),
    ]);
    return true;
  }

  void finishLoading() => _loadCompleter.complete();
}

class _FailedHouseTypesController extends DashboardController {
  _FailedHouseTypesController() : super(isTestMode: true);

  @override
  Future<bool> refreshHouseTypes({String? siteId, int? requestGeneration}) async => false;
}
