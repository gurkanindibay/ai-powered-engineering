@Tags(['residents'])
library;
import 'dart:ui' show Tristate;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/person_ref.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/models/unit_state.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/payments/view_models/payments_controller.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse/ui/residents/owners_residents_module_page.dart';
import 'support/fake_person_repository.dart';
import 'test_fixtures.dart';

Finder _directoryListScrollable() => find.byType(Scrollable).first;

Future<void> _scrollToDirectoryItem(WidgetTester tester, Finder item) async {
  await tester.scrollUntilVisible(item, 180, scrollable: _directoryListScrollable());
  await tester.pumpAndSettle();
}

Future<void> _openUnitActions(WidgetTester tester, String unitId) async {
  final action = find.byKey(Key('module_unit_actions_$unitId'));
  await _scrollToDirectoryItem(tester, action);
  await tester.tap(action);
  await tester.pumpAndSettle();
}

class _ServerDateController extends DashboardController {
  _ServerDateController() : super(isTestMode: true);

  DateTime? submittedDate;
  int attempts = 0;
  bool rejectFirst = true;

  @override
  Future<UnitOccupancyState?> fetchOccupancyState(String unitId) async =>
      UnitOccupancyState(
        today: DateTime(2020, 1, 2),
        ownership: 'OWNED',
        occupancy: OccupancyStatus.tenantOccupied,
        owners: const [],
        allowedCommands: const [OccupancyCommand.moveOut],
      );

  @override
  Future<OccupancyTransitionResult> applyOccupancyTransition(
    String unitId, {
    required OccupancyCommand command,
    int? personId,
    String? fullName,
    String? email,
    String? phone,
    int? ownerPersonId,
    PersonRef? person,
    String? notes,
    DateTime? effectiveDate,
  }) async {
    submittedDate = effectiveDate;
    attempts++;
    if (rejectFirst && attempts == 1) {
      return const OccupancyTransitionResult.failure(
        'The effective date 2020-01-02 is in the future',
      );
    }
    return const OccupancyTransitionResult.success();
  }
}

class _UnusedPaymentsRepository implements PaymentsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RetryPaymentsController extends PaymentsController {
  _RetryPaymentsController()
    : super(
        repository: _UnusedPaymentsRepository(),
        isTestModeProvider: () => true,
        siteIdProvider: () => null,
        unitIdProvider: () => null,
        selectedMonthProvider: () => null,
        refreshSiteManagerOverview: ({
          siteId,
          period,
          includeAncillaryData = true,
        }) async {},
      );
  int attempts = 0;

  @override
  Future<String?> requestAdvanceExitSettlement({
    required String unitId,
    required String kind,
    required String sourceDebtor,
    required String requestKey,
    required Decimal amount,
    required String beneficiaryName,
    int? beneficiaryPersonId,
    String? targetDebtor,
    String? note,
  }) async => ++attempts == 1 ? 'Tekrar deneyin' : null;
}

class _RetryDateController extends _ServerDateController {
  final retryPayments = _RetryPaymentsController();
  @override
  PaymentsController get paymentsController => retryPayments;
}

class _ReplaceTenantController extends DashboardController {
  _ReplaceTenantController() : super(isTestMode: true);
  int attempts = 0;

  @override
  Future<UnitOccupancyState?> fetchOccupancyState(String unitId) async =>
      UnitOccupancyState(
        today: DateTime(2020, 1, 2),
        ownership: 'OWNED',
        occupancy: OccupancyStatus.tenantOccupied,
        owners: const [],
        allowedCommands: const [OccupancyCommand.replaceTenant],
      );

  @override
  Future<OccupancyTransitionResult> applyOccupancyTransition(
    String unitId, {
    required OccupancyCommand command,
    int? personId,
    String? fullName,
    String? email,
    String? phone,
    int? ownerPersonId,
    PersonRef? person,
    String? notes,
    DateTime? effectiveDate,
  }) async {
    attempts++;
    return const OccupancyTransitionResult.success();
  }
}

class _AdvanceStatementRepository implements PaymentsPhase2Repository {
  @override
  Future<ResidentStatement> statement(String unitId) async =>
      ResidentStatement.fromJson(const {
        'unit_id': 'unit-rented-kpi',
        'unit_label': 'B Blok D:24',
        'debtors': [
          {
            'debtor_type': 'TENANT',
            'name': 'Ayşe Kiracı',
            'advance_balance': '377.50',
          },
        ],
        'receipts': [],
      });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Owners & Residents Module Dedicated Tests', () {
    late DashboardController controller;
    final people = FakePersonRepository({1: 'Selim Evsahibi', 2: 'Canan Kiracı', 3: 'Burak Demir', 4: 'Selin Demir'});

    setUp(() async {
      controller = DashboardController(isTestMode: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
      await controller.fetchHomeOwners(siteId: 'site-1');

      // Inject a rented unit with co-residents
      final rentedUnit = HomeOwnerItem(
        unitId: 'unit-rented-kpi',
        siteId: 'site-1',
        block: 'B',
        unitNo: 24,
        floor: 6,
        ownerFullName: 'Kemal Ev Sahibi',
        email: 'kemal.owner@example.com',
        phone: '0532 111 22 33',
        tenantFullName: 'Ayşe Kiracı',
        tenantEmail: 'ayse.tenant@example.com',
        tenantPhone: '0533 444 55 66',
        occupancyStatus: 'TENANT_OCCUPIED',
        landShare: '1/32',
        monthlyDues: Decimal.parse('1600.00'),
        houseType: '2+1',
        isResident: false,
        mustChangePassword: false,
        createdAt: DateTime.now(),
        householdResidents: const [
          UnitResidentMember(
            id: 'mem-kpi-1',
            fullName: 'Mehmet Kiracıoğlu',
            relationship: 'Eşi',
            phone: '0535 777 88 99',
          ),
        ],
      );
      controller.homeOwners.insert(0, rentedUnit);
    });

    testWidgets('OwnersResidentsModulePage renders KPIs, filter chips, and unit cards', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller, personRepository: people))),
      ));
      await tester.pumpAndSettle();

      // Verify Header & Module Title
      expect(find.text('Sakinler & Malikler'), findsOneWidget);
      expect(find.textContaining('${controller.userSession.siteName} • Toplam'), findsOneWidget);

      // Verify KPI Metric Cards
      expect(find.text('Toplam Daire'), findsOneWidget);
      expect(find.text('Kiracılı'), findsWidgets);
      expect(find.text('Malik Mukim'), findsOneWidget);
      expect(find.text('Boş Daire'), findsOneWidget);
      expect(find.text('Hane Sakini'), findsOneWidget);

      // Verify Filter Chips
      expect(find.textContaining('Tümü'), findsWidgets);
      expect(find.text('Tüm Bloklar'), findsOneWidget);
      expect(find.textContaining('Kiracılı'), findsWidgets);
      expect(find.textContaining('Malik Mukim'), findsWidgets);
      expect(find.textContaining('Boş Daire'), findsWidgets);

      // Verify injected unit is present on Sakinler tab
      await _scrollToDirectoryItem(tester, find.text('Ayşe Kiracı'));
      expect(find.text('Ayşe Kiracı'), findsWidgets);
    });

    // covers: SC-12-02-06
    testWidgets('unit directory row exposes separate actions and details targets', (tester) async {
      final unit = controller.homeOwners.first;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller, personRepository: people))),
      ));
      await tester.pumpAndSettle();

      final actions = find.byKey(Key('module_unit_actions_${unit.unitId}'));
      final details = find.byKey(Key('module_unit_details_${unit.unitId}'));
      await _scrollToDirectoryItem(tester, actions);

      expect(actions, findsOneWidget);
      expect(details, findsOneWidget);
      expect(find.text('İşlemler'), findsWidgets);
      expect(find.text('Detay'), findsWidgets);
    });

    // covers: SC-12-02-09
    testWidgets('OwnersResidentsModulePage restores the unit directory search query', (tester) async {
      await tester.pumpWidget(MaterialApp(
        restorationScopeId: 'owners_residents_module_test',
        home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller, personRepository: people))),
      ));
      await tester.pumpAndSettle();

      final search = find.byKey(const Key('module_search_input'));
      await tester.enterText(search, '14');
      await tester.pumpAndSettle();

      await tester.restartAndRestore();
      await tester.pumpAndSettle();

      expect(tester.widget<TextFormField>(search).controller?.text, '14');
    });

    testWidgets('Site Manager can navigate to Sakinler & Malikler tab via Cockpit button', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: DashboardScreen(controller: controller),
      ));
      await tester.pumpAndSettle();

      // Find 'Sakin & Malik Listesi' action button in cockpit
      final residentsButton = find.byKey(const Key('btn_cockpit_manage_residents'));
      await tester.ensureVisible(residentsButton);
      await tester.pumpAndSettle();
      expect(residentsButton, findsOneWidget);

      // Tap button to navigate to Sakinler & Malikler tab
      await tester.ensureVisible(residentsButton);
      await tester.pumpAndSettle();
      await tester.tap(residentsButton);
      await tester.pumpAndSettle();

      // Verify navigated to Sakinler & Malikler tab directly (no fullscreen module button)
      expect(find.byKey(const Key('open_owners_residents_module')), findsNothing);
      expect(find.byKey(const Key('module_units_directory_btn')), findsOneWidget);
      expect(find.byKey(const Key('module_people_directory_btn')), findsOneWidget);
    });

    testWidgets('Site Manager Sakinler & Malikler tab embeds unified workspace with Daireler and Kişiler sub-tabs', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: DashboardScreen(controller: controller),
      ));
      await tester.pumpAndSettle();

      // Tap Sakinler & Malikler tab
      await tester.ensureVisible(find.text('Sakinler & Malikler'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sakinler & Malikler'));
      await tester.pumpAndSettle();

      expect(find.byType(OwnersResidentsModulePage), findsOneWidget);
      expect(find.byKey(const Key('open_owners_residents_module')), findsNothing);
      expect(find.text('Daireler'), findsOneWidget);
      expect(find.text('Kişiler'), findsOneWidget);
    });

    testWidgets('OwnersResidentsModulePage supports designating primary responsible resident', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller, personRepository: people))),
      ));
      await tester.pumpAndSettle();

      await _openUnitActions(tester, 'unit-rented-kpi');

      final responsibleBtn = find.byKey(const Key('module_set_responsible_unit-rented-kpi'));
      await tester.ensureVisible(responsibleBtn);
      await tester.pumpAndSettle();
      expect(responsibleBtn, findsOneWidget);

      // Tap button to open primary responsible selection modal
      await tester.ensureVisible(responsibleBtn);
      await tester.pumpAndSettle();
      await tester.tap(responsibleBtn);
      await tester.pumpAndSettle();

      // Verify modal content
      expect(find.text('Aktif Sorumlu Sakini Belirle'), findsOneWidget);
      expect(find.textContaining('Kemal Ev Sahibi'), findsWidgets);

      // Choose Kat Maliki as active responsible
      await tester.ensureVisible(find.textContaining('Kemal Ev Sahibi').first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Kemal Ev Sahibi').first);
      await tester.pumpAndSettle();

      // Verify controller was updated
      final updated = controller.homeOwners.firstWhere((h) => h.unitId == 'unit-rented-kpi');
      expect(updated.primaryResponsibleRole, equals('OWNER'));
      expect(updated.primaryResponsibleName, equals('Kemal Ev Sahibi'));
    });

    testWidgets('OwnersResidentsModulePage tab switching toggles Sakinler and Kat Maliki views', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller, personRepository: people))),
      ));
      await tester.pumpAndSettle();

      await _openUnitActions(tester, 'unit-rented-kpi');

      // Verify tabs on rented unit
      final residentsTabFinder = find.byKey(const Key('module_tab_residents_unit-rented-kpi'));
      final ownerTab = find.byKey(const Key('module_tab_owner_unit-rented-kpi'));
      await tester.ensureVisible(residentsTabFinder);
      await tester.pumpAndSettle();

      expect(residentsTabFinder, findsOneWidget);
      expect(ownerTab, findsOneWidget);

      // Switch to Kat Maliki tab
      await tester.ensureVisible(ownerTab);
      await tester.pumpAndSettle();
      await tester.tap(ownerTab);
      await tester.pumpAndSettle();

      expect(find.text('Kat Maliki (Mülk Sahibi)'), findsWidgets);
      expect(find.byKey(const Key('module_edit_owner_unit-rented-kpi')), findsOneWidget);

      // U11: screen readers hear which tab is selected.
      final semantics = tester.ensureSemantics();
      final selected = tester.getSemantics(ownerTab);
      expect(selected.flagsCollection.isButton, isTrue);
      expect(selected.flagsCollection.isSelected, Tristate.isTrue);
      expect(selected.label, startsWith('Kat Maliki'));
      expect(tester.getSemantics(residentsTabFinder).flagsCollection.isSelected, Tristate.isFalse);
      semantics.dispose();

      // Switch back to Sakinler tab
      await tester.ensureVisible(residentsTabFinder);
      await tester.pumpAndSettle();
      await tester.tap(residentsTabFinder);
      await tester.pumpAndSettle();

      expect(find.text('Birincil Kiracı'), findsWidgets);
      expect(find.byKey(const Key('module_edit_residents_unit-rented-kpi')), findsOneWidget);
    });

    testWidgets('OwnersResidentsModulePage allows adding co-resident and shows occupancy history', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller, personRepository: people))),
      ));
      await tester.pumpAndSettle();

      await _openUnitActions(tester, 'unit-rented-kpi');

      expect(find.byKey(const Key('module_add_resident_to_unit-rented-kpi')), findsOneWidget);
      expect(find.byKey(const Key('module_quick_add_resident_unit-rented-kpi')), findsNothing);

      // Find + Hane Sakini button
      final addMemberBtn = find.byKey(const Key('module_add_resident_to_unit-rented-kpi'));
      await tester.ensureVisible(addMemberBtn);
      await tester.pumpAndSettle();
      expect(addMemberBtn, findsOneWidget);

      // Tap + Hane Sakini
      await tester.ensureVisible(addMemberBtn);
      await tester.pumpAndSettle();
      await tester.tap(addMemberBtn);
      await tester.pumpAndSettle();

      expect(find.text('Hane Sakini Ekle'), findsOneWidget);
      // Close modal
      await tester.ensureVisible(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();

      // Find History button
      final historyBtn = find.byKey(const Key('module_history_ho_unit-rented-kpi'));
      await tester.ensureVisible(historyBtn);
      await tester.pumpAndSettle();
      expect(historyBtn, findsOneWidget);

      // Tap history
      await tester.ensureVisible(historyBtn);
      await tester.pumpAndSettle();
      await tester.tap(historyBtn);
      await tester.pumpAndSettle();

      expect(find.text('Daire Sakin & İkamet Tarihçesi'), findsOneWidget);
    });

    testWidgets('OwnersResidentsModulePage keeps move-in action with the occupancy that needs it', (tester) async {
      final ownerOccupiedUnit = HomeOwnerItem(
        unitId: 'unit-owner-context',
        siteId: 'site-1',
        block: 'A',
        unitNo: 51,
        floor: 4,
        ownerFullName: 'Seda Malik',
        email: 'seda@example.com',
        phone: '0532 222 33 44',
        occupancyStatus: 'OWNER_OCCUPIED',
        landShare: '1/24',
        monthlyDues: Decimal.parse('1400.00'),
        houseType: '2+1',
        isResident: true,
        mustChangePassword: false,
        createdAt: DateTime.now(),
      );
      controller.homeOwners.insert(0, ownerOccupiedUnit);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller, personRepository: people))),
      ));
      await tester.pumpAndSettle();

      await _openUnitActions(tester, 'unit-owner-context');

      expect(find.byKey(const Key('module_add_tenant_unit-owner-context')), findsOneWidget);
      expect(find.byKey(const Key('module_quick_move_in_unit-owner-context')), findsNothing);
      expect(find.byKey(const Key('module_add_resident_to_unit-owner-context')), findsOneWidget);
      expect(find.byKey(const Key('module_quick_add_resident_unit-owner-context')), findsNothing);
    });

    testWidgets('OwnersResidentsModulePage allows defining Kat Maliki (Owner) vs Kiracı (Renter) when adding new resident', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller, personRepository: people))),
      ));
      await tester.pumpAndSettle();

      // Tap Top Bar "Yeni Sakin Ekle" button
      final addResidentBtn = find.byKey(const Key('add_resident_btn'));
      expect(addResidentBtn, findsOneWidget);
      await tester.ensureVisible(addResidentBtn);
      await tester.pumpAndSettle();
      await tester.tap(addResidentBtn);
      await tester.pumpAndSettle();

      // Verify Fullscreen Page Title and Occupancy Status Selector
      expect(find.text('Yeni Daire / Sakin Tanımla'), findsOneWidget);
      final occupancySelector = find.byKey(const Key('module_occupancy_status_selector'));
      expect(occupancySelector, findsOneWidget);
      expect(find.descendant(of: occupancySelector, matching: find.text('Malik Oturuyor')), findsOneWidget);
      expect(find.descendant(of: occupancySelector, matching: find.text('Daire Kirada')), findsOneWidget);
      expect(find.descendant(of: occupancySelector, matching: find.text('Boş Daire')), findsOneWidget);

      // Verify default is OWNER_OCCUPIED: no tenant fields are rendered
      expect(find.byKey(const Key('module_new_tenant_name')), findsNothing);

      // Fill Kat Maliki and Unit details: Blok B Daire 99
      await tester.enterText(find.byKey(const Key('module_new_resident_unit')), '99');
      await pickPerson(tester, 'module_new_resident_name', 1);
      await tester.pumpAndSettle();

      // Now switch occupancy status to 'Daire Kirada' (Tenant Occupied)
      final tenantSegment = find.descendant(of: occupancySelector, matching: find.text('Daire Kirada'));
      await tester.ensureVisible(tenantSegment);
      await tester.tap(tenantSegment);
      await tester.pumpAndSettle();

      // Verify Kiracı fields appear
      expect(find.byKey(const Key('module_new_tenant_name')), findsOneWidget);
      await pickPerson(tester, 'module_new_tenant_name', 2);
      await tester.pumpAndSettle();

      // Save new resident
      final saveBtn = find.byKey(const Key('module_save_new_resident_btn'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      // Verify unit was registered as TENANT_OCCUPIED with both names
      final registered = controller.homeOwners.firstWhere((h) => h.unitNo == 99);
      expect(registered.tenantFullName, equals('Canan Kiracı'));
      expect(registered.ownerFullName, equals('Selim Evsahibi'));
      expect(registered.occupancyStatus, equals('TENANT_OCCUPIED'));
      expect(registered.isTenantOccupied, isTrue);
    });

    // covers: SC-12-06-02, SC-08-07-09
    testWidgets('Resident details show occupancy without allowing a transition', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller, personRepository: people))),
      ));
      await tester.pumpAndSettle();
      await _openUnitActions(tester, 'unit-rented-kpi');
      final before = controller.homeOwners.firstWhere((h) => h.unitId == 'unit-rented-kpi');
      final editBtn = find.byKey(const Key('module_edit_residents_unit-rented-kpi'));
      await tester.ensureVisible(editBtn);
      await tester.tap(editBtn);
      await tester.pumpAndSettle();
      expect(find.text('Sakin Bilgilerini Düzenle'), findsOneWidget);
      expect(find.byKey(const Key('module_edit_occupancy_status')), findsOneWidget);
      expect(find.byKey(const Key('module_edit_occupancy_role_selector')), findsNothing);
      expect(find.byKey(const Key('module_save_edit_resident_btn')), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(const Key('module_edit_owner_person_card')), findsOneWidget);
      expect(find.byKey(const Key('module_edit_tenant_person_card')), findsOneWidget);
      await tester.tap(find.byKey(const Key('module_close_edit_resident_btn')));
      await tester.pumpAndSettle();
      final after = controller.homeOwners.firstWhere((h) => h.unitId == before.unitId);
      expect(after.occupancyStatus, before.occupancyStatus);
      expect(after.tenantFullName, before.tenantFullName);
      expect(after.ownerFullName, before.ownerFullName);
      expect(after.householdResidents.length, before.householdResidents.length);
      expect(find.byKey(const Key('module_quick_move_in_unit-rented-kpi')), findsOneWidget);
      expect(find.byKey(const Key('module_owner_takes_back_unit-rented-kpi')), findsOneWidget);
    });

    for (final status in ['OWNER_OCCUPIED', 'VACANT']) {
      // covers: SC-08-07-10
      testWidgets('Owner details cannot change occupancy for $status', (tester) async {
        final index = controller.homeOwners.indexWhere((h) => h.unitId == 'unit-rented-kpi');
        controller.homeOwners[index] = controller.homeOwners[index].copyWith(
          occupancyStatus: status,
          isResident: status == 'OWNER_OCCUPIED',
          clearTenant: true,
          householdResidents: const [],
        );
        final before = controller.homeOwners[index];
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller, personRepository: people))),
        ));
        await tester.pumpAndSettle();
        await _openUnitActions(tester, before.unitId);
        final ownerDetails = find.byKey(Key('workspace_action_edit_owner_${before.unitId}'));
        await tester.ensureVisible(ownerDetails);
        await tester.tap(ownerDetails);
        await tester.pumpAndSettle();
        final statusCard = find.byKey(const Key('module_edit_occupancy_status'));
        expect(statusCard, findsOneWidget);
        expect(find.descendant(of: statusCard, matching: find.text('İkamet Durumu: ${before.occupancy.label}')), findsOneWidget);
        expect(find.byKey(const Key('module_edit_occupancy_role_selector')), findsNothing);
        expect(find.byKey(const Key('module_save_edit_resident_btn')), findsNothing);
        expect(find.byKey(const Key('module_edit_tenant_person_card')), findsNothing);
        expect(find.byKey(const Key('module_edit_owner_person_card')), findsOneWidget);
        await tester.tap(find.byKey(const Key('module_close_edit_resident_btn')));
        await tester.pumpAndSettle();
        final after = controller.homeOwners.firstWhere((h) => h.unitId == before.unitId);
        expect(after.occupancyStatus, status);
        expect(after.ownerFullName, before.ownerFullName);
        expect(after.tenantFullName, isNull);
      });
    }

    // covers: SC-08-11-04
    testWidgets('unit card offers Kat Maliki Tanımla only for a unit with no owner and no occupant', (tester) async {
      HomeOwnerItem unit(String id, int no, String owner, String status, {String? tenant}) => HomeOwnerItem(
            unitId: id,
            siteId: 'site-1',
            block: 'A',
            unitNo: no,
            floor: 3,
            ownerFullName: owner,
            email: '',
            phone: '',
            tenantFullName: tenant,
            occupancyStatus: status,
            landShare: '1/24',
            monthlyDues: Decimal.parse('1500.00'),
            houseType: '2+1',
            isResident: false,
            mustChangePassword: false,
            createdAt: DateTime.now(),
          );
      controller.homeOwners.insertAll(0, [
        unit('unit-no-owner', 61, '', 'VACANT'),
        unit('unit-with-owner', 62, 'Hasan Malik', 'VACANT'),
        unit('unit-tenant-only', 63, '', 'TENANT_OCCUPIED', tenant: 'Ayşe Kiracı'),
      ]);

      Future<void> pumpModule() async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller, personRepository: people))),
        ));
        await tester.pumpAndSettle();
      }

      await pumpModule();

      for (final id in ['unit-tenant-only', 'unit-with-owner']) {
        await _openUnitActions(tester, id);
        expect(find.byKey(Key('module_register_owner_$id')), findsNothing, reason: id);
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpModule();
      }

      await _openUnitActions(tester, 'unit-no-owner');
      final registerBtn = find.byKey(const Key('module_register_owner_unit-no-owner'));
      expect(registerBtn, findsOneWidget);
      await tester.ensureVisible(registerBtn);
      await tester.pumpAndSettle();
      await tester.tap(registerBtn);
      await tester.pumpAndSettle();

      final unitField = tester.widget<TextFormField>(find.byKey(const Key('module_new_resident_unit')));
      expect(unitField.controller?.text, '61');
      expect(unitField.enabled, isFalse);
    });

    // covers: SC-08-04-03
    testWidgets('move-out uses the server date and explains a refusal inline', (
      tester,
    ) async {
      final datedController = _ServerDateController();
      datedController.loadTestFixtures();
      datedController.switchSessionRole(UserRole.siteManager);
      await datedController.fetchHomeOwners(siteId: 'site-1');
      datedController.homeOwners.insert(0, controller.homeOwners.first);
      final previousTransport = ApiClient.transport;
      addTearDown(() => ApiClient.transport = previousTransport);
      addTearDown(datedController.dispose);
      ApiClient.transport = MockClient(
        (request) async => http.Response(
          '{"unit_id":"1","unit_label":"A Blok 1","debtors":[],"receipts":[]}',
          200,
          headers: {'content-type': 'application/json'},
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OwnersResidentsModulePage(
                controller: datedController,
                personRepository: people,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _openUnitActions(tester, 'unit-rented-kpi');
      final row = find.byKey(
        const Key('workspace_action_move_out_unit-rented-kpi'),
      );
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('02.01.2020'), findsOneWidget);
      await tester.tap(find.byKey(const Key('module_confirm_move_out_btn')));
      await tester.pumpAndSettle();
      expect(datedController.submittedDate, DateTime(2020, 1, 2));
      expect(
        find.textContaining('Geçerlilik tarihi (02.01.2020)'),
        findsWidgets,
      );
      await tester.tap(find.byKey(const Key('module_confirm_move_out_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Tahliye tamamlandı'), findsOneWidget);
      expect(
        find.textContaining('Avans iade veya aktarım talebi oluşturulmadı'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('module_occupancy_complete_close_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Tahliye tamamlandı'), findsNothing);
    });

    testWidgets(
      'settlement retry keeps the saved move-out date and sends one transition',
      (tester) async {
        final datedController = _RetryDateController()..rejectFirst = false;
        datedController.loadTestFixtures();
        datedController.switchSessionRole(UserRole.siteManager);
        await datedController.fetchHomeOwners(siteId: 'site-1');
        datedController.homeOwners.insert(0, controller.homeOwners.first);
        addTearDown(datedController.dispose);
        final previousTransport = ApiClient.transport;
        addTearDown(() => ApiClient.transport = previousTransport);
        ApiClient.transport = MockClient(
          (request) async => http.Response(
            '{"unit_id":"1","unit_label":"A Blok 1","debtors":[{"debtor_type":"TENANT","name":"Ayşe","advance_balance":"100.00"}],"receipts":[]}',
            200,
            headers: {'content-type': 'application/json'},
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: OwnersResidentsModulePage(
                  controller: datedController,
                  personRepository: people,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _openUnitActions(tester, 'unit-rented-kpi');
        final row = find.byKey(
          const Key('workspace_action_move_out_unit-rented-kpi'),
        );
        await tester.scrollUntilVisible(
          row,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(row);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('exit_advance_payout')));
        await tester.pumpAndSettle();
        final amountField = find.byKey(const Key('exit_advance_amount'));
        expect(
          tester.widget<TextFormField>(
            find.descendant(of: amountField, matching: find.byType(TextFormField)),
          ).controller!.text,
          '100,00',
        );
        await tester.enterText(amountField, '150');
        await tester.pumpAndSettle();
        expect(find.text('Tutar avans bakiyesini aşamaz'), findsOneWidget);
        await tester.tap(find.byKey(const Key('module_confirm_move_out_btn')));
        await tester.pumpAndSettle();
        expect(datedController.attempts, 0);
        await tester.enterText(amountField, '25');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('module_confirm_move_out_btn')));
        await tester.pumpAndSettle();
        expect(datedController.attempts, 1);
        expect(
          find.textContaining('Tahliye kaydedildi. Avans talebini yeniden'),
          findsOneWidget,
        );
        final date = find.byKey(const Key('module_move_out_effective_date'));
        expect(
          tester
              .widget<AbsorbPointer>(
                find
                    .ancestor(of: date, matching: find.byType(AbsorbPointer))
                    .first,
              )
              .absorbing,
          isTrue,
        );
        await tester.tap(find.byKey(const Key('module_confirm_move_out_btn')));
        await tester.pumpAndSettle();
        expect(datedController.attempts, 1);
        expect(datedController.retryPayments.attempts, 2);
        expect(
          find.textContaining('Geçerlilik tarihi: 02.01.2020'),
          findsOneWidget,
        );
      },
    );

    // covers: SC-08-04-04
    testWidgets(
      'tenant move-in offers a site registration invitation to the manager',
      (tester) async {
        final datedController = _ServerDateController()..rejectFirst = false;
        datedController.loadTestFixtures();
        datedController.switchSessionRole(UserRole.siteManager);
        await datedController.fetchHomeOwners(siteId: 'site-1');
        addTearDown(datedController.dispose);
        final vacant = HomeOwnerItem(
          unitId: 'unit-invite-test',
          siteId: 'site-1',
          block: 'A',
          unitNo: 50,
          floor: 12,
          ownerFullName: 'Hasan Malik',
          email: 'hasan@example.com',
          phone: '0544 111 22 33',
          occupancyStatus: 'VACANT',
          landShare: '1/24',
          monthlyDues: Decimal.parse('1400.00'),
          houseType: '2+1',
          isResident: false,
          mustChangePassword: false,
          createdAt: DateTime.now(),
        );
        datedController.homeOwners.insert(0, vacant);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: OwnersResidentsModulePage(
                  controller: datedController,
                  personRepository: people,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _openUnitActions(tester, vacant.unitId);
        final row = find.byKey(
          const Key('workspace_action_tenant_move_in_unit-invite-test'),
        );
        await tester.scrollUntilVisible(
          row,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(find.text('02.01.2020'), findsOneWidget);
        // covers: SC-08-04-05
        await tester.tap(find.text('02.01.2020'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('1'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await pickPerson(tester, 'module_move_in_pick_existing_btn', 4);
        await tester.tap(find.byKey(const Key('module_confirm_move_in_btn')));
        await tester.pumpAndSettle();
        expect(datedController.submittedDate, DateTime(2020, 1, 1));
        expect(find.text('Kiracı girişi tamamlandı'), findsOneWidget);
        final invite = find.byKey(const Key('module_invite_tenant_btn'));
        await tester.ensureVisible(invite);
        await tester.tap(invite);
        await tester.pumpAndSettle();
        expect(find.text('Site Sakinlerini Davet Et'), findsOneWidget);
        expect(
          find.textContaining('Bu bağlantı siteye kayıt başvurusu oluşturur'),
          findsOneWidget,
        );
        expect(datedController.unitInviteInfo, isNull);
      },
    );

    testWidgets('OwnersResidentsModulePage vacant unit offers tenant move-in and owner move-in separately', (tester) async {
      // Inject a vacant unit
      final vacantUnit = HomeOwnerItem(
        unitId: 'unit-vacant-test',
        siteId: 'site-1',
        block: 'A',
        unitNo: 50,
        floor: 12,
        ownerFullName: 'Hasan Malik',
        email: 'hasan@example.com',
        phone: '0544 111 22 33',
        occupancyStatus: 'VACANT',
        landShare: '1/24',
        monthlyDues: Decimal.parse('1400.00'),
        houseType: '2+1',
        isResident: false,
        mustChangePassword: false,
        createdAt: DateTime.now(),
      );
      controller.homeOwners.insert(0, vacantUnit);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller, personRepository: people))),
      ));
      await tester.pumpAndSettle();

      await _openUnitActions(tester, 'unit-vacant-test');

      // Find move-in button on vacant unit card
      final moveInBtn = find.byKey(const Key('module_move_in_unit-vacant-test'));
      expect(find.byKey(const Key('module_quick_move_in_unit-vacant-test')), findsNothing);
      await tester.ensureVisible(moveInBtn);
      await tester.pumpAndSettle();
      await tester.tap(moveInBtn);
      await tester.pumpAndSettle();

      // STORY-08-06: the tenant form has no role switch and no owner fields.
      expect(find.text('Kiracı Girişi'), findsOneWidget);
      expect(find.byKey(const Key('module_move_in_role_selector')), findsNothing);
      expect(find.byKey(const Key('module_move_in_pick_existing_btn')), findsOneWidget);
      // covers: SC-08-04-05
      expect(find.text('Taşınma Tarihi'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text(AppStrings.cancel));
      await tester.pumpAndSettle();

      // Owner move-in is a confirmation naming the owner on record, without inputs.
      final ownerMoveIn = find.byKey(const Key('module_owner_move_in_unit-vacant-test'));
      await tester.ensureVisible(ownerMoveIn);
      await tester.pumpAndSettle();
      await tester.tap(ownerMoveIn);
      await tester.pumpAndSettle();
      expect(find.text('Kat Maliki Taşınsın'), findsWidgets);
      expect(find.textContaining('Hasan Malik daireye taşınacak'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.byKey(const Key('module_confirm_owner_move_in_btn')));
      await tester.pumpAndSettle();

      final moved = controller.homeOwners.firstWhere((h) => h.unitId == 'unit-vacant-test');
      expect(moved.occupancyStatus, 'OWNER_OCCUPIED');
      expect(moved.ownerFullName, 'Hasan Malik', reason: 'an owner move-in never changes the owner');
    });

    testWidgets('OwnersResidentsModulePage enforces resident owner exclusivity and saves dynamic co-residents on add form', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: OwnersResidentsModulePage(controller: controller, personRepository: people))),
      ));
      await tester.pumpAndSettle();

      // Tap Top Bar "Yeni Sakin Ekle" button
      final addResidentBtn = find.byKey(const Key('add_resident_btn'));
      await tester.ensureVisible(addResidentBtn);
      await tester.pumpAndSettle();
      await tester.tap(addResidentBtn);
      await tester.pumpAndSettle();

      // Verify Fullscreen Page Title and Default Malik Oturuyor state
      expect(find.text('Yeni Daire / Sakin Tanımla'), findsOneWidget);

      // Verify Malik Oturuyor banner is shown and no Kiracı fields are rendered
      expect(find.textContaining('Malik Oturuyor: Kat maliki bu dairede bizzat ikamet etmektedir'), findsOneWidget);
      expect(find.text('2. Kat Maliki (Mülk Sahibi) Bilgileri'), findsOneWidget);
      expect(find.byKey(const Key('module_new_tenant_name')), findsNothing);

      // Verify Hane Sakinleri section is present
      expect(find.textContaining('4. Hane Sakinleri (Birlikte İkamet Eden Bireyler)'), findsOneWidget);
      final addCoResidentBtn = find.byKey(const Key('module_add_co_resident_btn'));
      expect(addCoResidentBtn, findsOneWidget);

      // Fill Kat Maliki fields: Blok A Daire 105
      await tester.enterText(find.byKey(const Key('module_new_resident_unit')), '105');
      await pickPerson(tester, 'module_new_resident_name', 3);
      await tester.pumpAndSettle();

      // Tap "+ Hane Sakini Ekle" to add a co-resident
      await tester.ensureVisible(addCoResidentBtn);
      await tester.tap(addCoResidentBtn);
      await tester.pumpAndSettle();

      // Verify co-resident row appeared
      expect(find.text('Hane Sakini #1'), findsOneWidget);
      expect(find.byKey(const Key('module_new_member_person_0')), findsOneWidget);

      // Choose the co-resident (Spouse) from the shared person picker
      await pickPerson(tester, 'module_new_member_person_0', 4);

      // Save new resident and household co-resident
      final saveBtn = find.byKey(const Key('module_save_new_resident_btn'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      // Verify unit was registered as OWNER_OCCUPIED with Burak Demir
      final registered = controller.homeOwners.firstWhere((h) => h.unitNo == 105);
      expect(registered.ownerFullName, equals('Burak Demir'));
      expect(registered.occupancyStatus, equals('OWNER_OCCUPIED'));
      expect(registered.isResident, isTrue);

      // Verify co-resident Selin Demir was added to unit's householdResidents
      expect(registered.householdResidents.any((m) => m.fullName == 'Selin Demir' && m.relationship == 'SPOUSE'), isTrue);
    });

    testWidgets('sub-tabs switch between Daireler and Kişiler in one tap and survive restoration', (tester) async {
      await tester.pumpWidget(MaterialApp(
        restorationScopeId: 'owners_residents_subtab_scope',
        home: Scaffold(
          body: SingleChildScrollView(
            child: OwnersResidentsModulePage(controller: controller, personRepository: people),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('add_resident_btn')), findsOneWidget);
      expect(find.byKey(const Key('add_person_btn')), findsNothing);

      await tester.tap(find.byKey(const Key('module_people_directory_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('add_person_btn')), findsOneWidget);
      expect(find.byKey(const Key('people_search_input')), findsOneWidget);

      await tester.restartAndRestore();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('add_person_btn')), findsOneWidget);
      expect(find.byKey(const Key('people_search_input')), findsOneWidget);
    });

    testWidgets('unsaved changes guard protects registration form on cancel', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OwnersResidentsModulePage(controller: controller, personRepository: people),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add_resident_btn')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('module_new_resident_unit')), '999');
      await tester.pumpAndSettle();

      await tester.tap(find.text(AppStrings.cancel));
      await tester.pumpAndSettle();

      expect(find.text('Kaydedilmemiş değişiklikler'), findsOneWidget);
      await tester.tap(find.byKey(const Key('discard_changes_confirm_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('module_new_resident_unit')), findsNothing);
    });

    testWidgets('title transfer discloses mid-month split request when buyer moves into owner-occupied unit', (tester) async {
      final datedController = _ServerDateController();
      datedController.loadTestFixtures();
      datedController.switchSessionRole(UserRole.siteManager);
      await datedController.fetchHomeOwners(siteId: 'site-1');
      addTearDown(datedController.dispose);

      final ownerOccupied = HomeOwnerItem(
        unitId: 'unit-owner-occ-transfer',
        siteId: 'site-1',
        block: 'A',
        unitNo: 102,
        floor: 2,
        ownerFullName: 'Ayşe Malik',
        email: 'ayse.malik@example.com',
        phone: '0532 000 00 02',
        occupancyStatus: 'OWNER_OCCUPIED',
        landShare: '1/16',
        monthlyDues: Decimal.parse('1500.00'),
        houseType: '3+1',
        isResident: true,
        mustChangePassword: false,
        createdAt: DateTime(2020, 1, 2),
      );
      datedController.homeOwners.insert(0, ownerOccupied);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OwnersResidentsModulePage(controller: datedController, personRepository: people),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await _openUnitActions(tester, ownerOccupied.unitId);
      final transferBtn = find.byKey(Key('module_transfer_ownership_${ownerOccupied.unitId}'));
      await tester.ensureVisible(transferBtn);
      await tester.pumpAndSettle();
      await tester.tap(transferBtn);
      await tester.pumpAndSettle();

      final checkbox = find.byKey(const Key('module_transfer_new_owner_moves_in'));
      await tester.ensureVisible(checkbox);
      expect(checkbox, findsOneWidget);
      expect(find.textContaining('ikinci yetkili onayına gönderilir'), findsOneWidget);
      expect(find.byKey(const Key('module_transfer_split_notice')), findsNothing);

      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('module_transfer_split_notice')), findsOneWidget);
      expect(find.textContaining('02.01.2020 tarihi için'), findsOneWidget);
      expect(find.textContaining('Tahakkuk etmiş demirbaş taksitleri satıcıda kalır.'), findsOneWidget);
    });
    // covers: SC-08-03-07, SC-08-03-09
    testWidgets(
      'tenant replacement blocks refund above advance before saving',
      (tester) async {
        final replaceController = _ReplaceTenantController();
        replaceController.loadTestFixtures();
        replaceController.switchSessionRole(UserRole.siteManager);
        await replaceController.fetchHomeOwners(siteId: 'site-1');
        replaceController.homeOwners.insert(0, controller.homeOwners.first);
        addTearDown(replaceController.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: OwnersResidentsModulePage(
                  controller: replaceController,
                  personRepository: people,
                  paymentsRepository: _AdvanceStatementRepository(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _openUnitActions(tester, 'unit-rented-kpi');
        final row = find.byKey(
          const Key('workspace_action_replace_tenant_unit-rented-kpi'),
        );
        await tester.scrollUntilVisible(
          row,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(row);
        await tester.pumpAndSettle();
        await pickPerson(tester, 'module_move_in_pick_existing_btn', 2);
        await tester.tap(find.byKey(const Key('exit_advance_payout')));
        await tester.pumpAndSettle();
        final amountField = find.byKey(const Key('exit_advance_amount'));
        await tester.enterText(amountField, '500');
        await tester.pumpAndSettle();
        expect(find.text('Tutar avans bakiyesini aşamaz'), findsOneWidget);
        await tester.tap(find.byKey(const Key('module_confirm_move_in_btn')));
        await tester.pumpAndSettle();
        expect(replaceController.attempts, 0);
        expect(find.text('Kiracı girişi tamamlandı'), findsNothing);
      },
    );
  });
}

