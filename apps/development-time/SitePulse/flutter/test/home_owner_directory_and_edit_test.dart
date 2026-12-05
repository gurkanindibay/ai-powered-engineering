@Tags(['residents'])
library;
import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse/ui/dashboard/views/home_owners_management_view.dart';
import 'test_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Home Owner Directory & Edit Screen Tests', () {
    test('HomeOwnerItem model serializes and deserializes correctly', () {
      final now = DateTime.now();
      final item = HomeOwnerItem(
        unitId: 'unit-b65',
        siteId: 'site-1',
        block: 'B',
        unitNo: 65,
        floor: 17,
        ownerFullName: 'Test Murat',
        email: 'murat.test@example.com',
        phone: '0555 999 88 77',
        landShare: '1/24',
        monthlyDues: Decimal.parse('1000.00'),
        houseType: '1+1',
        isResident: true,
        mustChangePassword: false,
        createdAt: now,
      );

      final json = item.toJson();
      expect(json['unit_id'], equals('unit-b65'));
      expect(json['owner_full_name'], equals('Test Murat'));
      expect(json['block'], equals('B'));
      expect(json['unit_no'], equals(65));
      expect(json['monthly_dues'], equals('1000'));

      final parsed = HomeOwnerItem.fromJson(json);
      expect(parsed.unitId, equals('unit-b65'));
      expect(parsed.ownerFullName, equals('Test Murat'));
      expect(parsed.monthlyDues, equals(Decimal.parse('1000.00')));
    });

    test('DashboardController fetchHomeOwners deduplicates duplicate units properly', () async {
      final controller = DashboardController(isTestMode: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);

      await controller.fetchHomeOwners(siteId: 'site-1');
      expect(controller.homeOwners, isNotEmpty);

      // Verify no duplicates by (block, unitNo)
      final seen = <String>{};
      for (final ho in controller.homeOwners) {
        final key = '${ho.block}-${ho.unitNo}';
        expect(seen.contains(key), isFalse, reason: 'Duplicate key found: $key');
        seen.add(key);
      }
    });

    test('DashboardController updateHomeOwner updates resident in-place and updates flats list', () async {
      final controller = DashboardController(isTestMode: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
      await controller.fetchHomeOwners(siteId: 'site-1');

      final target = controller.homeOwners.first;
      final success = await controller.updateHomeOwner(
        unitId: target.unitId,
        fullName: 'Murat Güncellendi',
        email: 'murat.guncel@example.com',
        phone: '0532 999 00 11',
        houseType: '2+1',
        monthlyDues: Decimal.parse('1400.00'),
        isResident: true,
      );

      expect(success, isTrue);
      final updated = controller.homeOwners.firstWhere((h) => h.unitId == target.unitId);
      expect(updated.ownerFullName, equals('Murat Güncellendi'));
      expect(updated.phone, equals('0532 999 00 11'));
      expect(updated.houseType, equals('2+1'));
      expect(updated.monthlyDues, equals(Decimal.parse('1400.00')));

      final matchingFlat = controller.flatsList.firstWhere((f) => f.id == target.unitId);
      expect(matchingFlat.residentName, equals('Murat Güncellendi'));
      expect(matchingFlat.houseType, equals('2+1'));
      expect(matchingFlat.amountDue, equals(Decimal.parse('1400.00')));
    });

    test('DashboardController deleteHomeOwner removes homeowner and matching flats locally', () async {
      final controller = DashboardController(isTestMode: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
      await controller.fetchHomeOwners(siteId: 'site-1');

      final initialCount = controller.homeOwners.length;
      final target = controller.homeOwners.first;

      final success = await controller.deleteHomeOwner(unitId: target.unitId);
      expect(success, isTrue);

      expect(controller.homeOwners.length, equals(initialCount - 1));
      expect(controller.homeOwners.any((h) => h.unitId == target.unitId), isFalse);
      expect(controller.flatsList.any((f) => f.id == target.unitId || f.unitNo == target.unitNo), isFalse);
    });

    test('DashboardController updateHomeOwner updates tenant and homeowner independently', () async {
      final controller = DashboardController(isTestMode: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
      await controller.fetchHomeOwners(siteId: 'site-1');

      // Inject a tenant-occupied unit
      final tenantUnit = HomeOwnerItem(
        unitId: 'unit-tenant-test',
        siteId: 'site-1',
        block: 'A',
        unitNo: 14,
        floor: 4,
        ownerFullName: 'Yeni Ev Sahibi 2',
        email: 'owner@example.com',
        phone: '0531 456 4545',
        tenantFullName: 'Canan Can',
        tenantEmail: 'canan@example.com',
        tenantPhone: '0533 111 22 33',
        occupancyStatus: 'TENANT_OCCUPIED',
        landShare: '1/24',
        monthlyDues: Decimal.parse('1500.00'),
        houseType: '3+1',
        isResident: false,
        mustChangePassword: false,
        createdAt: DateTime.now(),
        householdResidents: const [
          UnitResidentMember(
            id: 'mem-1',
            fullName: 'Sakin Kardeş',
            relationship: 'Kardeşi',
            phone: '0533 999 88 77',
          ),
        ],
      );
      controller.homeOwners.add(tenantUnit);

      final success = await controller.updateHomeOwner(
        unitId: 'unit-tenant-test',
        fullName: 'Yeni Ev Sahibi 2',
        email: 'owner@example.com',
        phone: '0531 456 4545',
        tenantFullName: 'Canan Can Güncellendi',
        tenantEmail: 'canan.guncel@example.com',
        tenantPhone: '0533 222 33 44',
      );

      expect(success, isTrue);
      final updated = controller.homeOwners.firstWhere((h) => h.unitId == 'unit-tenant-test');
      expect(updated.tenantFullName, equals('Canan Can Güncellendi'));
      expect(updated.tenantEmail, equals('canan.guncel@example.com'));
      expect(updated.tenantPhone, equals('0533 222 33 44'));
      expect(updated.ownerFullName, equals('Yeni Ev Sahibi 2'));
    });

    test('DashboardController updateHomeOwner with removeTenant clears tenant', () async {
      final controller = DashboardController(isTestMode: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
      await controller.fetchHomeOwners(siteId: 'site-1');

      final tenantUnit = HomeOwnerItem(
        unitId: 'unit-tenant-clear-test',
        siteId: 'site-1',
        block: 'A',
        unitNo: 15,
        floor: 4,
        ownerFullName: 'Yeni Ev Sahibi 2',
        email: 'owner@example.com',
        phone: '0531 456 4545',
        tenantFullName: 'Canan Can',
        occupancyStatus: 'TENANT_OCCUPIED',
        landShare: '1/24',
        monthlyDues: Decimal.parse('1500.00'),
        houseType: '3+1',
        isResident: false,
        mustChangePassword: false,
        createdAt: DateTime.now(),
      );
      controller.homeOwners.add(tenantUnit);

      final success = await controller.updateHomeOwner(
        unitId: 'unit-tenant-clear-test',
        removeTenant: true,
      );

      expect(success, isTrue);
      final updated = controller.homeOwners.firstWhere((h) => h.unitId == 'unit-tenant-clear-test');
      expect(updated.tenantFullName, isNull);
      expect(updated.occupancyStatus, equals('VACANT'));
    });

    test('DashboardController deleteHouseholdMember removes member from unit', () async {
      final controller = DashboardController(isTestMode: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
      await controller.fetchHomeOwners(siteId: 'site-1');

      final unitWithMember = HomeOwnerItem(
        unitId: 'unit-member-test',
        siteId: 'site-1',
        block: 'B',
        unitNo: 8,
        floor: 2,
        ownerFullName: 'Mehmet Yılmaz',
        email: 'mehmet@example.com',
        phone: '0532 111 22 33',
        occupancyStatus: 'OWNER_OCCUPIED',
        landShare: '1/24',
        monthlyDues: Decimal.parse('1200.00'),
        isResident: true,
        mustChangePassword: false,
        createdAt: DateTime.now(),
        householdResidents: const [
          UnitResidentMember(
            id: 'mem-101',
            fullName: 'Sakin Kardeş',
            relationship: 'Kardeşi',
          ),
        ],
      );
      controller.homeOwners.add(unitWithMember);

      final success = await controller.deleteHouseholdMember(
        unitId: 'unit-member-test',
        residentId: 'mem-101',
      );

      expect(success, isTrue);
      final updated = controller.homeOwners.firstWhere((h) => h.unitId == 'unit-member-test');
      expect(updated.householdResidents.any((m) => m.id == 'mem-101'), isFalse);
    });

    // covers: SC-09-01-09
    testWidgets('same-site directory refresh keeps filtered rows visible with progress', (tester) async {
      final originalTransport = ApiClient.transport;
      addTearDown(() {
        ApiClient.clearSession();
        ApiClient.transport = originalTransport;
      });
      ApiClient.clearSession();
      var refreshStarted = Completer<void>();
      var releaseRefresh = Completer<void>();
      var delayNextDirectory = false;
      var failNextDirectory = false;
      ApiClient.transport = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') return _siteManagerTestLoginResponse();
        if (request.url.path == '/api/v1/site-admin/home-owners') {
          if (failNextDirectory) {
            failNextDirectory = false;
            return http.Response('directory unavailable', 503);
          }
          if (delayNextDirectory) {
            delayNextDirectory = false;
            refreshStarted.complete();
            await releaseRefresh.future;
          }
          return http.Response(
            jsonEncode([
              {'unit_id': 'unit-1', 'site_id': '1', 'block': 'A', 'unit_no': 1, 'owner_full_name': 'Ada Owner'},
              {'unit_id': 'unit-2', 'site_id': '1', 'block': 'A', 'unit_no': 2, 'owner_full_name': 'Bora Owner'},
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('[]', 200, headers: {'content-type': 'application/json'});
      });

      final controller = DashboardController(isTestMode: false);
      addTearDown(controller.dispose);
      await controller.loginWithPassword('manager@sitepulse.test', 'Pass1!');
      await controller.fetchHomeOwners(siteId: '1');
      final filters = ResidentDirectoryFilters();
      addTearDown(filters.dispose);

      await tester.binding.setSurfaceSize(const Size(1200, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnimatedBuilder(
              animation: controller,
              builder: (context, _) => SingleChildScrollView(
                child: HomeOwnersManagementView(
                  controller: controller,
                  filters: filters,
                  onAddResident: () {},
                  onManageHouseTypes: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final searchField = find.byKey(const Key('resident_search_field'));
      await tester.enterText(searchField, 'Ada');
      await tester.pump();
      expect(find.text('Ada Owner'), findsOneWidget);
      expect(find.text('Bora Owner'), findsNothing);

      delayNextDirectory = true;
      final refresh = controller.fetchHomeOwners(siteId: '1');
      await refreshStarted.future;
      await tester.pump();

      expect(find.text('Ada Owner'), findsOneWidget);
      expect(find.text('Bora Owner'), findsNothing);
      expect(find.byKey(const Key('unit_directory_refreshing')), findsOneWidget);
      expect(filters.searchController.text, 'Ada');

      releaseRefresh.complete();
      await refresh;
      await tester.pumpAndSettle();
      expect(find.text('Ada Owner'), findsOneWidget);
      expect(filters.searchController.text, 'Ada');

      failNextDirectory = true;
      await controller.fetchHomeOwners(siteId: '1');
      await tester.pumpAndSettle();
      expect(find.text('Dizin yenilenemedi'), findsOneWidget);

      refreshStarted = Completer<void>();
      releaseRefresh = Completer<void>();
      delayNextDirectory = true;
      final retry = controller.fetchHomeOwners(siteId: '1');
      await refreshStarted.future;
      await tester.pump();
      expect(find.byKey(const Key('unit_directory_refreshing')), findsOneWidget);
      expect(find.text('Dizin yenilenemedi'), findsNothing);
      releaseRefresh.complete();
      await retry;
      await tester.pumpAndSettle();
      expect(find.text('Dizin yenilenemedi'), findsNothing);
    });

    // covers: SC-09-01-10
    testWidgets('a superseded first directory load leaves an empty retry action', (tester) async {
      final originalTransport = ApiClient.transport;
      addTearDown(() {
        ApiClient.clearSession();
        ApiClient.transport = originalTransport;
      });
      ApiClient.clearSession();
      final directoryStarted = Completer<void>();
      final releaseDirectory = Completer<void>();
      final initialDirectoryFinished = Completer<void>();
      var delayDirectory = false;
      var directoryRequestCount = 0;
      ApiClient.transport = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') return _siteManagerTestLoginResponse();
        if (request.url.path == '/api/v1/site-admin/overview') {
          return http.Response(jsonEncode({
            'site_id': '1',
            'site_name': 'Test Site',
            'available_periods': <String>[],
            'selected_period': '',
            'flats': <Object>[],
            'summary': <String, Object>{},
          }), 200, headers: {'content-type': 'application/json'});
        }
        if (request.url.path == '/api/v1/site-admin/home-owners') {
          directoryRequestCount++;
          if (delayDirectory) {
            delayDirectory = false;
            directoryStarted.complete();
            await releaseDirectory.future;
          }
          if (directoryRequestCount == 1) initialDirectoryFinished.complete();
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }
        return http.Response('[]', 200, headers: {'content-type': 'application/json'});
      });

      final controller = DashboardController(isTestMode: false);
      addTearDown(controller.dispose);
      await controller.loginWithPassword('manager@sitepulse.test', 'Pass1!');
      await initialDirectoryFinished.future.timeout(const Duration(seconds: 5));
      delayDirectory = true;
      final firstDirectory = controller.fetchHomeOwners(siteId: '1');
      await directoryStarted.future;
      expect(controller.isLoadingHomeOwners, isTrue);

      await controller.fetchSiteManagerOverview(siteId: '1', includeAncillaryData: false);
      expect(controller.isLoadingHomeOwners, isFalse);
      releaseDirectory.complete();
      await firstDirectory;
      expect(controller.isLoadingHomeOwners, isFalse);
      expect(controller.homeOwners, isEmpty);

      final filters = ResidentDirectoryFilters();
      addTearDown(filters.dispose);
      await tester.binding.setSurfaceSize(const Size(1200, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: AnimatedBuilder(
          animation: controller,
          builder: (context, _) => SingleChildScrollView(child: HomeOwnersManagementView(
            controller: controller,
            filters: filters,
            onAddResident: () {},
            onManageHouseTypes: () {},
          )),
        ),
      )));
      await tester.pumpAndSettle();
      final retryButton = find.byKey(const Key('empty_state_retry_directory_btn'));
      expect(retryButton, findsOneWidget);
      await tester.ensureVisible(retryButton);
      await tester.tap(retryButton);
      await tester.pumpAndSettle();
      expect(controller.homeOwners, isEmpty);
    });

    // REQ-042: the residents tab only lists units; every action runs in the owners & residents
    // module workspace, whose pages reference person cards instead of person text inputs.
    Future<HomeOwnerItem> openResidentsTab(WidgetTester tester, DashboardController controller) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: DashboardScreen(controller: controller)));
      await tester.pumpAndSettle();
      final residentsTab = find.text('Sakinler & Malikler');
      await tester.ensureVisible(residentsTab);
      await tester.pumpAndSettle();
      await tester.tap(residentsTab);
      await tester.pumpAndSettle();
      return controller.homeOwners.first;
    }

    Future<void> tapWorkspaceAction(WidgetTester tester, String action, String unitId) async {
      final row = find.byKey(Key('workspace_action_${action}_$unitId'));
      await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    // covers: SC-12-06-04
    testWidgets('Residents tab lists units and opens their actions in the module workspace', (tester) async {
      final controller = DashboardController(isTestMode: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
      await controller.fetchHomeOwners(siteId: 'site-1');

      final unit = await openResidentsTab(tester, controller);
      expect(find.text('Kat Malikleri & Sakinler Yönetimi'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget); // the search field only
      final actions = find.byKey(Key('module_unit_actions_${unit.unitId}'));
      expect(actions, findsOneWidget);

      await tester.ensureVisible(actions);
      await tester.pumpAndSettle();
      await tester.tap(actions);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('workspace_actions')), findsOneWidget);

      await tapWorkspaceAction(tester, 'edit_owner', unit.unitId);
      expect(find.text('Sakin Bilgilerini Düzenle'), findsOneWidget);
      for (final label in ['Ad Soyad', 'Telefon', 'E-posta']) {
        expect(find.widgetWithText(TextField, label), findsNothing, reason: label);
      }
    });

    testWidgets('Residents tab details open the unit information in the module workspace', (tester) async {
      final controller = DashboardController(isTestMode: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
      await controller.fetchHomeOwners(siteId: 'site-1');

      final unit = await openResidentsTab(tester, controller);
      final details = find.byKey(Key('module_unit_details_${unit.unitId}'));
      await tester.ensureVisible(details);
      await tester.pumpAndSettle();
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('workspace_information')), findsOneWidget);
    });

    testWidgets('Site Manager deletes a unit from the module workspace opened on the residents tab', (tester) async {
      final controller = DashboardController(isTestMode: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
      await controller.fetchHomeOwners(siteId: 'site-1');

      final unit = await openResidentsTab(tester, controller);
      final actions = find.byKey(Key('module_unit_actions_${unit.unitId}'));
      await tester.ensureVisible(actions);
      await tester.pumpAndSettle();
      await tester.tap(actions);
      await tester.pumpAndSettle();

      await tapWorkspaceAction(tester, 'delete', unit.unitId);
      await tester.tap(find.text('Evet, Sil'));
      await tester.pumpAndSettle();
      expect(controller.homeOwners.any((h) => h.unitId == unit.unitId), isFalse);
    });

    testWidgets('Resident search clear button resets field text and filter query', (tester) async {
      final controller = DashboardController(isTestMode: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
      await controller.fetchHomeOwners(siteId: 'site-1');

      await openResidentsTab(tester, controller);

      final searchField = find.byKey(const Key('resident_search_field'));
      expect(searchField, findsOneWidget);

      await tester.enterText(searchField, 'Z-999-ABSENT');
      await tester.pumpAndSettle();

      final clearBtn = find.byKey(const Key('resident_search_clear_btn'));
      expect(clearBtn, findsOneWidget);

      await tester.tap(clearBtn);
      await tester.pumpAndSettle();

      final TextFormField field = tester.widget(searchField);
      expect(field.controller?.text, isEmpty);
      expect(find.byKey(const Key('resident_search_clear_btn')), findsNothing);
    });
  });
}

http.Response _siteManagerTestLoginResponse() => http.Response(
      jsonEncode({
        'access_token': 'access',
        'refresh_token': 'refresh',
        'token_type': 'Bearer',
        'expires_in': 900,
        'user': {
          'id': '7',
          'full_name': 'Site Manager',
          'email': 'manager@sitepulse.test',
          'phone': '',
          'role': 'SITE_MANAGER',
          'site_id': '1',
          'unit_id': '',
          'auth_provider': 'LOCAL',
          'must_change_password': false,
          'permissions': const <String>[],
        },
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
