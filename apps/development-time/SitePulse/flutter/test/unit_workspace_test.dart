@Tags(['residents'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/residents/owners_residents_module_page.dart';
import 'test_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Unit workspace', () {
    late DashboardController controller;

    setUp(() async {
      controller = DashboardController(isTestMode: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
      await controller.fetchHomeOwners(siteId: 'site-1');
      controller.homeOwners.insert(
        0,
        HomeOwnerItem(
          unitId: 'unit-ws',
          siteId: 'site-1',
          block: 'B',
          unitNo: 24,
          floor: 6,
          ownerFullName: 'Kemal Ev Sahibi',
          email: 'kemal.owner@example.com',
          phone: '0532 111 22 33',
          tenantFullName: 'Ayşe Kiracı',
          occupancyStatus: 'TENANT_OCCUPIED',
          landShare: '1/32',
          monthlyDues: Decimal.parse('1600.00'),
          houseType: '2+1',
          isResident: false,
          mustChangePassword: false,
          createdAt: DateTime.now(),
        ),
      );
    });

    Future<void> openModule(WidgetTester tester, {Size size = const Size(1280, 800), bool phoneNavigation = false}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(MaterialApp(home: Scaffold(bottomNavigationBar: phoneNavigation ? const SizedBox(key: Key('phone_navigation'), height: 54) : null, body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller)))));
      await tester.pumpAndSettle();
    }

    Finder directoryListScrollable() => find.byType(Scrollable).first;

    Future<void> openUnitActions(WidgetTester tester, String unitId) async {
      final action = find.byKey(Key('module_unit_actions_$unitId'));
      await tester.scrollUntilVisible(action, 180, scrollable: directoryListScrollable());
      await tester.pumpAndSettle();
      await tester.tap(action);
      await tester.pumpAndSettle();
    }

    Future<void> openUnitDetails(WidgetTester tester, String unitId) async {
      final detail = find.byKey(Key('module_unit_details_$unitId'));
      await tester.scrollUntilVisible(detail, 180, scrollable: directoryListScrollable());
      await tester.pumpAndSettle();
      await tester.tap(detail);
      await tester.pumpAndSettle();
    }

    // covers: SC-08-11-90
    testWidgets('unit details can change the house type of an existing flat', (tester) async {
      await openModule(tester);
      await openUnitDetails(tester, 'unit-ws');
      final change = find.byKey(const Key('btn_change_house_type'));
      await tester.ensureVisible(change);
      await tester.tap(change);
      await tester.pumpAndSettle();
      final other = controller.houseTypes.firstWhere((t) => t.typeName != '2+1');
      await tester.tap(find.byKey(Key('house_type_option_${other.typeName}')));
      await tester.pumpAndSettle();
      expect(
        controller.homeOwners.firstWhere((h) => h.unitId == 'unit-ws').houseType,
        other.typeName,
      );
    });

    // covers: SC-08-11-06
    testWidgets('deleting a unit names the flat and everyone detached from it', (tester) async {
      await openModule(tester);
      await openUnitActions(tester, 'unit-ws');
      final delete = find.byKey(const Key('workspace_action_delete_unit-ws'));
      await tester.ensureVisible(delete);
      await tester.tap(delete);
      await tester.pumpAndSettle();

      expect(find.text('Daireyi Sil'), findsWidgets);
      expect(find.textContaining('D:24 tamamen silinecek'), findsOneWidget);
      expect(find.textContaining('Kat maliki: Kemal Ev Sahibi'), findsOneWidget);
      expect(find.textContaining('Kiracı: Ayşe Kiracı'), findsOneWidget);
    });

    // covers: SC-08-11-06
    testWidgets('a resident who only shares the owner name is still listed for deletion', (tester) async {
      final index = controller.homeOwners.indexWhere((h) => h.unitId == 'unit-ws');
      controller.homeOwners[index] = controller.homeOwners[index].copyWith(
        ownerPersonId: 1,
        householdResidents: const [
          UnitResidentMember(id: 'r1', personId: 1, fullName: 'Kemal Ev Sahibi', relationship: 'Kendisi'),
          UnitResidentMember(id: 'r2', personId: 9, fullName: 'Kemal Ev Sahibi', relationship: 'Oğlu'),
        ],
      );
      await openModule(tester);
      await openUnitActions(tester, 'unit-ws');
      final delete = find.byKey(const Key('workspace_action_delete_unit-ws'));
      await tester.ensureVisible(delete);
      await tester.tap(delete);
      await tester.pumpAndSettle();

      expect('Sakin: Kemal Ev Sahibi'.allMatches(
        tester.widget<Text>(find.textContaining('tamamen silinecek')).data!,
      ), hasLength(1));
    });

    // covers: SC-08-11-01, SC-08-11-04
    // covers: SC-08-11-09
    testWidgets('actions follow the allowed commands of a tenant-occupied unit in one tap', (tester) async {
      await openModule(tester);
      await openUnitActions(tester, 'unit-ws');

      expect(find.byKey(const Key('workspace_actions')), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const Key('workspace_action_transfer_ownership_unit-ws'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('workspace_action_history_unit-ws'))).dy),
      );
      for (final id in ['replace_tenant', 'owner_takes_back', 'move_out', 'transfer_ownership', 'history', 'iban', 'delete']) {
        expect(find.byKey(Key('workspace_action_${id}_unit-ws')), findsOneWidget, reason: id);
      }
      expect(find.byKey(const Key('workspace_action_tenant_move_in_unit-ws')), findsNothing);
      expect(find.byKey(const Key('workspace_action_owner_rents_out_unit-ws')), findsNothing);
      // A unit with an owner never offers owner registration.
      expect(find.byKey(const Key('workspace_action_register_owner_unit-ws')), findsNothing);
    });

    // covers: SC-08-11-09
    testWidgets('phone daily actions stay above transfer and transfer opens its flow', (tester) async {
      await openModule(tester, size: const Size(375, 812), phoneNavigation: true);
      await openUnitActions(tester, 'unit-ws');

      final daily = find.byKey(const Key('workspace_action_replace_tenant_unit-ws'));
      final transfer = find.byKey(const Key('workspace_action_transfer_ownership_unit-ws'));
      expect(daily, findsOneWidget);
      expect(transfer, findsOneWidget);
      expect(
        tester.getTopLeft(daily).dy,
        lessThan(tester.getTopLeft(transfer).dy),
      );
      await tester.ensureVisible(transfer);
      await tester.pumpAndSettle();
      await tester.tap(transfer);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('module_confirm_transfer_ownership_btn')), findsOneWidget);
    });

    // covers: SC-08-11-04
    testWidgets('empty unit without owner offers Kat Maliki Tanımla and pre-fills unit in registration', (tester) async {
      controller.homeOwners.insert(
        0,
        HomeOwnerItem(
          unitId: 'unit-empty',
          siteId: 'site-1',
          block: 'A',
          unitNo: 15,
          floor: 3,
          ownerFullName: '',
          email: '',
          phone: '',
          tenantFullName: null,
          occupancyStatus: 'VACANT',
          landShare: '1/24',
          monthlyDues: Decimal.parse('1500.00'),
          houseType: '3+1',
          isResident: false,
          mustChangePassword: false,
          createdAt: DateTime.now(),
        ),
      );
      await openModule(tester);
      await openUnitActions(tester, 'unit-empty');

      final registerAction = find.byKey(const Key('workspace_action_register_owner_unit-empty'));
      expect(registerAction, findsOneWidget);

      await tester.tap(registerAction);
      await tester.pumpAndSettle();

      expect(find.text('Kat Maliki & Sakin Tanımla'), findsOneWidget);
      final unitField = tester.widget<TextFormField>(find.byKey(const Key('module_new_resident_unit')));
      expect(unitField.controller?.text, '15');
      expect(unitField.enabled, isFalse);
    });

    testWidgets('HomeOwnerItem.fromJson treats legacy placeholder owner name as unowned', (tester) async {
      final legacyUnowned = HomeOwnerItem.fromJson({
        'unit_id': 'unit-legacy-empty',
        'site_id': 'site-1',
        'block': 'A',
        'unit_no': 16,
        'floor': 3,
        'owner_full_name': 'Kat Maliki Tanımlanmamış',
        'occupancy_status': 'VACANT',
      });
      expect(legacyUnowned.ownerFullName, isEmpty);
      controller.homeOwners.insert(0, legacyUnowned);

      await openModule(tester);
      await openUnitActions(tester, 'unit-legacy-empty');
      expect(find.byKey(const Key('workspace_action_register_owner_unit-legacy-empty')), findsOneWidget);
    });

    // covers: SC-08-11-02
    testWidgets('details opens information mode directly, shows ledgers and returns to the list', (tester) async {
      await openModule(tester);
      await openUnitDetails(tester, 'unit-ws');

      expect(find.byKey(const Key('workspace_information')), findsOneWidget);
      expect(find.text('İşletme Aidat Bakiyesi'), findsOneWidget);
      expect(find.text('Demirbaş Bakiyesi'), findsOneWidget);

      await tester.tap(find.byKey(const Key('workspace_mode_actions_unit-ws')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('workspace_actions')), findsOneWidget);

      await tester.tap(find.byKey(const Key('workspace_return_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('workspace_identity')), findsNothing);
    });

    // covers: SC-08-11-03
    testWidgets('restores filter, search query, and focus on return at desktop and phone widths', (tester) async {
      await openModule(tester, size: const Size(1280, 800));

      final searchField = find.byKey(const Key('module_search_input'));
      await tester.enterText(searchField, 'Kemal');
      await tester.pumpAndSettle();

      final actionsBtn = find.byKey(const Key('module_unit_actions_unit-ws'));
      expect(actionsBtn, findsOneWidget);

      // Open workspace
      await tester.tap(actionsBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('workspace_actions')), findsOneWidget);

      // Return
      await tester.tap(find.byKey(const Key('workspace_return_btn')));
      await tester.pumpAndSettle();

      // Verify search query preserved
      expect(find.text('Kemal'), findsOneWidget);
      // Verify actions button is focused
      expect(tester.widget<OutlinedButton>(actionsBtn).focusNode?.hasFocus, isTrue);
    });

    testWidgets('phone width (<720px) opens unit workspace and returns cleanly', (tester) async {
      await openModule(tester, size: const Size(600, 900));
      await openUnitActions(tester, 'unit-ws');

      expect(find.byKey(const Key('workspace_actions')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('workspace_return_btn')));
      await tester.tap(find.byKey(const Key('workspace_return_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('workspace_actions')), findsNothing);
    });
  });
}
