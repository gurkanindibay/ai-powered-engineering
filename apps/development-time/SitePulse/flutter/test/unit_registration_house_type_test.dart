@Tags(['finance', 'residents'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/residents/owners_residents_module_page.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'support/fake_person_repository.dart';
import 'test_fixtures.dart';

const _unitNo = 72;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DashboardController controller;
  final people = FakePersonRepository({1: 'Selim Evsahibi'});

  HouseTypeTariff tariff(String id, String name, String dues) =>
      HouseTypeTariff(
        id: id,
        siteId: 'site-1',
        typeName: name,
        duesAmount: Decimal.parse(dues),
      );

  setUp(() async {
    controller = DashboardController(isTestMode: true)
      ..loadTestFixtures()
      ..switchSessionRole(UserRole.siteManager);
    controller.setHouseTypesForTesting([
      tariff('1', '2+1', '1250.75'),
      tariff('2', '3+1', '1500.50'),
    ]);
    await controller.fetchHomeOwners(siteId: 'site-1');
    controller.homeOwners.insert(
      0,
      HomeOwnerItem(
        unitId: 'unit-vacant-3plus1',
        siteId: 'site-1',
        block: controller.blocks.isEmpty ? 'A' : controller.blocks.first,
        unitNo: _unitNo,
        floor: 18,
        ownerFullName: '',
        email: '',
        phone: '',
        occupancyStatus: 'VACANT',
        landShare: '1/24',
        monthlyDues: Decimal.parse('1500.50'),
        houseType: '3+1',
        isResident: false,
        mustChangePassword: false,
        createdAt: DateTime(2026),
      ),
    );
  });

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openFormFor(WidgetTester tester, int unitNo) async {
    await tester.binding.setSurfaceSize(const Size(1024, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OwnersResidentsModulePage(
              controller: controller,
              personRepository: people,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapKey(tester, 'add_resident_btn');
    await tester.enterText(
      find.byKey(const Key('module_new_resident_unit')),
      '$unitNo',
    );
    await pickPerson(tester, 'module_new_resident_name', 1);
  }

  Future<void> chooseHouseType(WidgetTester tester, String label) async {
    await tapKey(tester, 'module_new_resident_house_type');
    await tester.tap(find.textContaining(label).last);
    await tester.pumpAndSettle();
  }

  /// Makes the save go to a recording transport that refuses it.
  List<Map<String, dynamic>> recordRegistrations() {
    final sent = <Map<String, dynamic>>[];
    final previous = ApiClient.transport;
    addTearDown(() => ApiClient.transport = previous);
    ApiClient.transport = MockClient((request) async {
      if (request.method == 'POST' &&
          request.url.path.endsWith('/home-owners')) {
        sent.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(jsonEncode({'detail': 'stop'}), 422);
      }
      return http.Response('[]', 200);
    });
    controller.isTestMode = false;
    return sent;
  }

  // covers: SC-12-06-05
  testWidgets('choosing a flat shows its own type and saving sends none', (
    tester,
  ) async {
    await openFormFor(tester, _unitNo);

    expect(find.textContaining('3+1 (₺1.500,50/ay)'), findsOneWidget);
    expect(find.textContaining('2+1 (₺1.250,75/ay)'), findsNothing);

    final sent = recordRegistrations();
    await tapKey(tester, 'module_save_new_resident_btn');

    expect(sent.single.containsKey('house_type'), isFalse);
    expect(sent.single.containsKey('monthly_dues'), isFalse);
  });

  // covers: SC-12-06-06
  testWidgets('changing the type of an existing flat needs a confirmation', (
    tester,
  ) async {
    await openFormFor(tester, _unitNo);
    await chooseHouseType(tester, '2+1 (');
    final sent = recordRegistrations();

    await tapKey(tester, 'module_save_new_resident_btn');
    await tapKey(tester, 'change_house_type_cancel_btn');
    expect(sent, isEmpty);

    await tapKey(tester, 'module_save_new_resident_btn');
    await tapKey(tester, 'change_house_type_confirm_btn');
    expect(sent.single['house_type'], '2+1');
  });

  // covers: SC-12-06-05
  testWidgets('assigning to an existing flat does not report a new flat', (
    tester,
  ) async {
    await openFormFor(tester, _unitNo);
    await tapKey(tester, 'module_save_new_resident_btn');

    expect(find.textContaining('Yeni daire'), findsNothing);
    expect(find.textContaining('için sakin kaydı'), findsOneWidget);
    final saved = controller.homeOwners.firstWhere((h) => h.unitNo == _unitNo);
    expect(saved.houseType, '3+1');
    expect(saved.monthlyDues, Decimal.parse('1500.50'));
  });

  testWidgets('a new flat still sends the shown type and is reported as new', (
    tester,
  ) async {
    await openFormFor(tester, 973);
    await tapKey(tester, 'module_save_new_resident_btn');

    expect(find.textContaining('Yeni daire'), findsOneWidget);
    final saved = controller.homeOwners.firstWhere((h) => h.unitNo == 973);
    expect(saved.houseType, '2+1');
  });
}
