@Tags(['ui'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/dues/dues_accrual_dialog.dart';
import 'package:sitepulse/ui/components/manager_cockpit_view.dart';
import 'package:sitepulse/ui/components/saas_admin_view.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/residents/block_units_create_page.dart';
import 'package:sitepulse/ui/residents/person_import_page.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'test_fixtures.dart';

void main() {
  late http.Client previousTransport;

  setUp(() {
    previousTransport = ApiClient.transport;
  });

  tearDown(() {
    ApiClient.clearSession();
    ApiClient.transport = previousTransport;
  });

  http.Response jsonResponse(
    Object body,
    int statusCode,
    http.Request request,
  ) =>
      http.Response.bytes(
        utf8.encode(json.encode(body)),
        statusCode,
        request: request,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  group('Issue #1996: New-site setup and onboarding fixes', () {
    testWidgets(
      'T6-01: registerNewSite preserves city without address, shows on card, and matches city search at 1280x800 and 375x812',
      (tester) async {
        Map<String, dynamic>? postedBody;
        final storedSites = <Map<String, dynamic>>[];
        ApiClient.transport = MockClient((request) async {
          if (request.method == 'POST' && request.url.path == '/api/v1/saas/sites') {
            postedBody = json.decode(request.body) as Map<String, dynamic>;
            storedSites.add({
              'site_id': '6',
              'site_name': postedBody!['site_name'],
              'slug': 'ankara-sitesi',
              'city': postedBody!['city'],
              'address': postedBody!['address'],
              'status': 'ACTIVE',
              'plan_type': 'STANDARD',
              'license_end_date': '2027-12-31',
              'total_units': 0,
              'monthly_dues_volume': '0.00',
              'collected_amount': '0.00',
              'overdue_amount': '0.00',
              'primary_manager_name': postedBody!['site_admin_full_name'],
              'primary_manager_email': postedBody!['site_admin_email'],
              'primary_manager_phone': postedBody!['site_admin_phone'],
              'blocks': postedBody!['blocks'] ?? <String>[],
            });
            return jsonResponse(
              {
                'site_id': '6',
                'site_name': postedBody!['site_name'],
                'city': postedBody!['city'],
                'temporary_password': 'TempPass#123',
              },
              201,
              request,
            );
          }
          if (request.method == 'GET' && request.url.path == '/api/v1/saas/sites') {
            return jsonResponse(storedSites, 200, request);
          }
          if (request.method == 'GET' && request.url.path == '/api/v1/saas/stats') {
            return jsonResponse(
              {
                'total_sites': storedSites.length,
                'active_sites': storedSites.length,
                'total_units': 0,
                'monthly_collection_volume': '0.00',
                'collected_amount': '0.00',
                'overdue_amount': '0.00',
              },
              200,
              request,
            );
          }
          return jsonResponse(<String, dynamic>{}, 200, request);
        });

        final controller = DashboardController();
        addTearDown(controller.dispose);
        final ok = await controller.registerNewSite(
          name: 'Ankara Konutları',
          city: 'Ankara',
          address: '',
          adminName: 'Ali Veli',
          adminEmail: 'ali@ankara.test',
          adminPhone: '',
          blocks: const [],
        );
        expect(ok, isTrue);
        expect(postedBody?['city'], 'Ankara');
        expect(postedBody?['address'], '');

        await controller.fetchSaasSites();
        expect(controller.saasSites.single.city, 'Ankara');

        for (final size in const [Size(1280, 800), Size(375, 812)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: SaasAdminView(
                    controller: controller,
                    onAddSiteTap: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Ankara • 0 Daire'), findsOneWidget);
          await tester.enterText(
            find.byKey(const Key('saas_site_search')),
            'Ankara',
          );
          await tester.pumpAndSettle();

          expect(find.text('Ankara Konutları'), findsOneWidget);
          expect(find.text('Filtreye uyan site yok.'), findsNothing);
        }
      },
    );

    testWidgets(
      'T1-02: after PersonImportPage commits on cockpit checklist, overview, flats, and home unit count refresh',
      (tester) async {
        var imported = false;
        ApiClient.transport = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return jsonResponse(
              {
                'access_token': 'test-access-token',
                'refresh_token': 'test-refresh-token',
                'user': {
                  'id': '10',
                  'email': 'mgr@x.test',
                  'full_name': 'Yönetici',
                  'role': 'SITE_MANAGER',
                  'site_id': '1',
                  'unit_id': '',
                  'permissions': ['SITE_MANAGE', 'PERSON_READ', 'PERSON_MANAGE'],
                },
              },
              200,
              request,
            );
          }
          if (request.url.path == '/api/v1/site-admin/blocks') {
            return jsonResponse(
              [
                {'id': '1', 'site_id': '1', 'block_name': 'A Blok', 'total_floors': 3},
                {'id': '2', 'site_id': '1', 'block_name': 'B Blok', 'total_floors': 2},
              ],
              200,
              request,
            );
          }
          if (request.url.path == '/api/v1/site-admin/dues-periods') {
            return jsonResponse(<dynamic>[], 200, request);
          }
          if (request.url.path == '/api/v1/site-admin/home-owners') {
            final count = imported ? 11 : 10;
            final list = [
              for (var i = 1; i <= count; i++)
                {
                  'unit_id': 'u$i',
                  'site_id': '1',
                  'block': i <= 6 ? 'A Blok' : 'B Blok',
                  'unit_no': i <= 6 ? i : i - 6,
                  'floor': 1,
                  'owner_full_name': (imported && i <= 6) ? 'Malik $i' : '',
                  'email': (imported && i <= 6) ? 'm$i@x.test' : '',
                  'phone': '',
                  'land_share': '1',
                  'monthly_dues': '1000.00',
                  'house_type': '1+1',
                  'is_resident': imported && i <= 6,
                  'occupancy_status':
                      (imported && i <= 6) ? 'OWNER_OCCUPIED' : 'VACANT',
                },
            ];
            return jsonResponse(list, 200, request);
          }
          if (request.url.path == '/api/v1/site-admin/overview') {
            final count = imported ? 11 : 10;
            final flats = [
              for (var i = 1; i <= count; i++)
                {
                  'id': 'u$i',
                  'block': i <= 6 ? 'A' : 'B',
                  'unit_no': i <= 6 ? i : i - 6,
                  'resident_name': (imported && i <= 6) ? 'Malik $i' : '',
                  'has_owner': imported && i <= 6,
                  'owner_name': (imported && i <= 6) ? 'Malik $i' : '',
                  'amount_due': '0.00',
                  'billed_amount': '0.00',
                  'collected_amount': '0.00',
                  'days_overdue': 0,
                  'is_paid': true,
                  'advance_balance': '0.00',
                  'older_debt': '0.00',
                  'house_type': '1+1',
                },
            ];
            return jsonResponse(
              {
                'site_id': '1',
                'site_name': 'Yeni Site',
                'city': 'Ankara',
                'address': '',
                'manager_name': 'Yönetici',
                'manager_email': 'mgr@x.test',
                'selected_period': 'Aralık 2026',
                'available_periods': ['Aralık 2026'],
                'available_sites': const <dynamic>[],
                'summary': {
                  'total_expected': '0.00',
                  'total_collected': '0.00',
                  'total_overdue_with_interest': '0.00',
                  'total_advance_balance': '0.00',
                  'paid_units_count': 0,
                  'overdue_units_count': 0,
                  'total_units_count': count,
                  'collection_percentage': 100,
                },
                'flats': flats,
              },
              200,
              request,
            );
          }
          return jsonResponse(<dynamic>[], 200, request);
        });

        final controller = DashboardController();
        addTearDown(controller.dispose);
        final loggedIn = await controller.loginWithPassword('mgr@x.test', 'Pass#123');
        expect(loggedIn, isTrue);
        await controller.fetchSiteManagerOverview(siteId: '1', period: 'Aralık 2026');
        expect(controller.currentManagedSite?.totalUnits, 10);
        expect(accrualOwnerlessWarning(controller.monthFlats), startsWith('10 dairede'));

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ManagerCockpitView(
                  controller: controller,
                  onAddResidentTap: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('10 Daire'), findsOneWidget);

        await tester.tap(find.byKey(const Key('setup_step_residents')));
        await tester.pumpAndSettle();
        expect(find.byType(PersonImportPage), findsOneWidget);

        imported = true;
        Navigator.of(tester.element(find.byType(PersonImportPage))).pop(true);
        await tester.pumpAndSettle();

        expect(controller.currentManagedSite?.totalUnits, 11);
        expect(controller.collectionSummary.totalUnitsCount, 11);
        expect(controller.homeOwners.length, 11);
        expect(accrualOwnerlessWarning(controller.monthFlats), startsWith('5 dairede'));
      },
    );

    test('T1-03: accrualTariffSummary excludes ownerless flats that will not be charged', () {
      HomeOwnerItem unit(
        int no, {
        required String type,
        required String dues,
        String owner = '',
        String? tenant,
        String occupancy = 'VACANT',
      }) {
        return HomeOwnerItem(
          unitId: 'u$no',
          siteId: 's1',
          block: 'A',
          unitNo: no,
          floor: 1,
          ownerFullName: owner,
          email: '',
          phone: '',
          landShare: '10',
          monthlyDues: Decimal.parse(dues),
          houseType: type,
          isResident: owner.isNotEmpty,
          mustChangePassword: false,
          createdAt: DateTime(2026),
          occupancyStatus: occupancy,
          tenantFullName: tenant,
        );
      }

      final tariffs = [
        HouseTypeTariff(
          id: 't1',
          siteId: 's1',
          typeName: '1+1',
          duesAmount: Decimal.parse('1000.00'),
        ),
        HouseTypeTariff(
          id: 't2',
          siteId: 's1',
          typeName: '2+1',
          duesAmount: Decimal.parse('1050.50'),
        ),
      ];

      final units = [
        // 4 owned 1+1 flats (4000.00) + 2 owned 2+1 flats (2101.00) = 6101.00
        for (var i = 1; i <= 4; i++)
          unit(i, type: '1+1', dues: '1000.00', owner: 'Malik $i', occupancy: 'OWNER_OCCUPIED'),
        for (var i = 5; i <= 6; i++)
          unit(i, type: '2+1', dues: '1050.50', owner: 'Malik $i', occupancy: 'OWNER_OCCUPIED'),
        // 5 ownerless vacant flats totaling 5551.50 that will NOT be billed
        for (var i = 7; i <= 9; i++)
          unit(i, type: '1+1', dues: '1000.00'),
        unit(10, type: '2+1', dues: '1050.50'),
        unit(11, type: '2+1', dues: '1501.00'),
      ];

      final summary = accrualTariffSummary(units, tariffs, null);
      expect(summary, contains('1+1: ₺1.000,00 × 4 daire'));
      expect(summary, contains('2+1: ₺1.050,50 × 2 daire'));
      expect(summary, contains('Tahmini toplam: ₺6.101,00'));
      expect(summary, isNot(contains('11.652,50')));
      expect(summary, isNot(contains('× 7 daire')));

      // When proration is enabled, tenant-only units without an owner are also excluded.
      final withTenantOnly = [
        ...units.take(6),
        unit(12, type: '1+1', dues: '1000.00', tenant: 'Kiracı', occupancy: 'TENANT_OCCUPIED'),
      ];
      expect(
        accrualTariffSummary(withTenantOnly, tariffs, null, prorationEnabled: false),
        contains('Tahmini toplam: ₺7.101,00'),
      );
      expect(
        accrualTariffSummary(withTenantOnly, tariffs, null, prorationEnabled: true),
        contains('Tahmini toplam: ₺6.101,00'),
      );
    });

    testWidgets(
      'T1-05: checklist step 2 opens BlockUnitsCreatePage directly instead of residents list',
      (tester) async {
        final controller = DashboardController(isTestMode: true)
          ..loadZeroDataFixtures(role: UserRole.siteManager);
        addTearDown(controller.dispose);

        var residentsTabOpened = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ManagerCockpitView(
                  controller: controller,
                  onAddResidentTap: () {},
                  onManageHomeOwnersTap: () => residentsTabOpened = true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('setup_step_units')));
        await tester.pumpAndSettle();

        expect(residentsTabOpened, isFalse);
        expect(find.byType(BlockUnitsCreatePage), findsOneWidget);
        expect(find.text('Blok ve Daireleri Ekle'), findsOneWidget);
      },
    );

    test('T1-04: assignBatchUnitFloor and local bulk block creation distribute units across totalFloors', () async {
      expect(
        [for (var i = 0; i < 6; i++) assignBatchUnitFloor(i, 6, 3)],
        [1, 1, 2, 2, 3, 3],
      );
      expect(
        [for (var i = 0; i < 4; i++) assignBatchUnitFloor(i, 4, 2)],
        [1, 1, 2, 2],
      );
      expect(
        [for (var i = 0; i < 7; i++) assignBatchUnitFloor(i, 7, 3)],
        [1, 1, 1, 2, 2, 3, 3],
      );
      expect(
        [for (var i = 0; i < 5; i++) assignBatchUnitFloor(i, 5, 4)],
        [1, 1, 2, 3, 4],
      );
      expect(
        [for (var i = 0; i < 2; i++) assignBatchUnitFloor(i, 2, 5)],
        [1, 2],
      );
      expect(
        [for (var i = 0; i < 3; i++) assignBatchUnitFloor(i, 3, 0)],
        [1, 1, 1],
      );

      final controller = DashboardController(isTestMode: true)
        ..loadZeroDataFixtures(role: UserRole.siteManager);
      addTearDown(controller.dispose);

      final err = await controller.createBlockWithUnits(
        blockName: 'A Blok',
        startUnit: 1,
        unitCount: 6,
        totalFloors: 3,
      );
      expect(err, isNull);
      expect(
        controller.homeOwners.map((u) => u.floor).toList(),
        [1, 1, 2, 2, 3, 3],
      );
    });
  });
}
