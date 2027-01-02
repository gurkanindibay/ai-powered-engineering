// The household card offers only what the server grants the session (STORY-04-07):
// `UNIT_MANAGE_HOUSEHOLD` or `PERSON_MANAGE` to list, add and remove members,
// `UNIT_INVITE_CO_RESIDENT` for the invite link.
@Tags(['ui'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse/ui/dashboard/views/unit_household_card.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/household_relationship.dart';
import 'package:sitepulse_domain/domain/repositories/capital_projects_repository.dart';
import 'package:sitepulse_domain/domain/repositories/past_unit_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';
import 'package:sitepulse_domain/domain/repositories/reconciliation_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

class _PastUnits extends Fake implements PastUnitRepository {
  _PastUnits(this.units);
  final List<PastUnit> units;

  @override
  Future<List<PastUnit>> pastUnits() async => units;
}

class _Reconciliation extends Fake implements ReconciliationRepository {}

class _Payments extends Fake implements PaymentsRepository {}

class _CapitalProjects extends Fake implements CapitalProjectsRepository {}

Never _unused() => throw UnimplementedError();

const _member = UnitResidentMember(
  id: 'm-1',
  fullName: 'Zeynep Yılmaz',
  relationship: 'SPOUSE',
  phone: '',
  email: '',
  isOwner: false,
);

class _Residents implements ResidentsRepository {
  _Residents(this.tenant);

  final UnitTenant? tenant;
  int householdRequests = 0;

  @override
  Future<List<UnitResidentMember>> householdMembers(String unitId) async {
    householdRequests++;
    return const [];
  }

  @override
  Future<UnitTenant?> unitTenant(String unitId) async => tenant;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<DashboardController> _pumpCard(
  WidgetTester tester,
  UserRole role, {
  List<PermissionScope>? permissions,
  UnitTenant? tenant,
}) async {
  final controller = DashboardController(
    startAuthenticated: false,
    isTestMode: true,
    residentsRepository: _Residents(tenant),
  );
  addTearDown(controller.dispose);
  controller.loginAs(role: role);
  if (role == UserRole.siteManager) {
    controller.setSiteAdminPath(SiteAdminActivePath.myFlatOwner);
  }
  if (permissions != null) {
    controller.authSessionStore.userSession = controller.userSession.copyWith(
      permissions: permissions,
    );
  }
  controller.residentsController.unitResidents = [_member];
  controller.residentsController.managerResidents = [_member];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: UnitHouseholdCard(controller: controller),
        ),
      ),
    ),
  );
  if (role == UserRole.homeOwner && controller.activeUnit.id.isEmpty) {
    controller.setActiveUnitForTesting(
      const ApartmentUnit(
        id: 'd-14',
        siteName: 'Site',
        block: 'A',
        unitNo: 14,
        floor: 1,
        landShare: 1,
        ownerName: 'Owner',
        tenantName: '',
      ),
    );
  }
  final request = controller.residentDashboardLoad.beginHouseholdRequest();
  controller.residentDashboardLoad.recordHousehold(
    controller.activeUnit.id,
    true,
    request,
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: UnitHouseholdCard(controller: controller),
        ),
      ),
    ),
  );
  return controller;
}

final _add = find.byKey(const Key('btn_manual_add_resident'));
final _invite = find.byKey(const Key('btn_invite_resident_link'));
final _remove = find.byKey(const Key('btn_delete_resident_m-1'));
final _note = find.byKey(const Key('household_owner_only_note'));

void main() {
  // covers: SC-04-07-04
  test(
    'Google and password residents never request the household list',
    () async {
      final repository = _Residents(null);
      final controller = DashboardController(residentsRepository: repository);
      addTearDown(controller.dispose);
      for (final provider in [AuthProvider.google, AuthProvider.local]) {
        controller.authSessionStore.userSession = controller.userSession
            .copyWith(
              role: UserRole.homeResident,
              authProvider: provider,
              permissions: PermissionScope.granted(['UNIT_MANAGE_HOUSEHOLD']),
            );
        await controller.fetchHouseholdMembers('unit-1');
      }
      expect(repository.householdRequests, 0);
      controller.authSessionStore.userSession = controller.userSession.copyWith(
        role: UserRole.homeOwner,
        permissions: PermissionScope.granted(['UNIT_MANAGE_HOUSEHOLD']),
      );
      await controller.fetchHouseholdMembers('unit-1');
      expect(repository.householdRequests, 1);
    },
  );
  // covers: SC-08-04-06
  testWidgets('the owner sees the tenant name and move-in date', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      UserRole.homeOwner,
      tenant: UnitTenant(
        fullName: 'Selin Demir',
        moveInDate: DateTime(2026, 3, 5),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Kiracı: Selin Demir'), findsOneWidget);
    expect(find.text('Taşınma tarihi: 05.03.2026'), findsOneWidget);
  });

  testWidgets('the owner lists, adds, removes and invites', (tester) async {
    final controller = await _pumpCard(tester, UserRole.homeOwner);
    expect(controller.canInviteToActiveHousehold, isTrue);
    expect(find.text('Zeynep Yılmaz'), findsOneWidget);
    expect(_add, findsOneWidget);
    expect(_remove, findsOneWidget);
    expect(_invite, findsOneWidget);
    expect(_note, findsNothing);
  });

  testWidgets('an unconfirmed or vacant household offers no invite', (
    tester,
  ) async {
    final controller = await _pumpCard(tester, UserRole.homeOwner);
    final load = controller.residentDashboardLoad;
    load.beginHouseholdRequest();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: UnitHouseholdCard(controller: controller)),
      ),
    );
    expect(_invite, findsNothing);
    expect(find.text('Hane durumu doğrulanamadığı için davet şu anda kullanılamıyor.'), findsOneWidget);

    final request = load.beginHouseholdRequest();
    load.recordHousehold(controller.activeUnit.id, false, request);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: UnitHouseholdCard(controller: controller)),
      ),
    );
    expect(_invite, findsNothing);
    expect(_add, findsOneWidget);
    expect(find.text('Bu dairede aktif hane bulunmadığı için davet oluşturulamaz.'), findsOneWidget);
  });

  test('household responses cannot authorize a different unit or supersede a newer request', () {
    final controller = DashboardController(
      startAuthenticated: false,
      isTestMode: true,
    );
    addTearDown(controller.dispose);
    final load = controller.residentDashboardLoad;
    final oldRequest = load.beginHouseholdRequest();
    final newRequest = load.beginHouseholdRequest();
    load.recordHousehold('d-14', false, newRequest);
    load.recordHousehold('d-14', true, oldRequest);
    expect(load.hasActiveHousehold('d-14'), isFalse);
    load.recordHousehold('d-15', true, newRequest);
    expect(load.hasActiveHousehold('d-14'), isFalse);
    expect(load.hasActiveHousehold('d-15'), isTrue);
  });

  testWidgets('a tenant gets the owner-only note and no action', (
    tester,
  ) async {
    await _pumpCard(tester, UserRole.homeResident);
    expect(_note, findsOneWidget);
    expect(_add, findsNothing);
    expect(_remove, findsNothing);
    expect(_invite, findsNothing);
    expect(find.text('Henüz kayıtlı hane sakini bulunmuyor.'), findsNothing);
  });

  testWidgets(
    'a site manager in their own flat manages members through PERSON_MANAGE',
    (tester) async {
      await _pumpCard(tester, UserRole.siteManager);
      expect(find.text('Zeynep Yılmaz'), findsOneWidget);
      expect(_add, findsOneWidget);
      expect(_remove, findsOneWidget);
      // The unit invite link needs UNIT_INVITE_CO_RESIDENT, which only owners hold.
      expect(_invite, findsNothing);
      expect(_note, findsNothing);
    },
  );

  testWidgets('the card and the fetch follow the permissions, not the role', (
    tester,
  ) async {
    final controller = await _pumpCard(
      tester,
      UserRole.homeOwner,
      permissions: PermissionScope.granted(const ['UNIT_READ']),
    );
    expect(controller.canManageHousehold, isFalse);
    expect(_note, findsOneWidget);
    expect(_add, findsNothing);
    expect(_remove, findsNothing);
  });

  // covers: SC-08-04-09
  testWidgets(
    'Dairem tab shows guidance and past units without Blok D:0 for a moved-out tenant',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      RepositoryRegistry.register(
        person: _unused,
        personDirectory: _unused,
        paymentsPhase2: _unused,
        paymentsPhase3: _unused,
        payments: _Payments.new,
        authSecurity: _unused,
        capitalProjects: _CapitalProjects.new,
        reconciliation: _Reconciliation.new,
        residents: () => _Residents(null),
        pastUnits: () =>
            _PastUnits(const [PastUnit(unitId: '4', unitLabel: 'A Blok D:4')]),
      );
      addTearDown(resetDataRepositoriesForTest);

      final controller = DashboardController(
        startAuthenticated: false,
        isTestMode: true,
        residentsRepository: _Residents(null),
      );
      addTearDown(controller.dispose);
      controller.loginAs(role: UserRole.homeResident);
      controller.setActiveUnitForTesting(ApartmentUnit.empty);

      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(controller: controller, selectedTab: 1),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('D:0'), findsNothing);
      expect(find.textContaining('Hane Sakinleri'), findsNothing);
      expect(find.text('Tanımlı Daireniz Bulunmuyor'), findsOneWidget);
      expect(find.text('Geçmiş dairelerim'), findsOneWidget);
      expect(find.text('A Blok D:4'), findsOneWidget);
    },
  );

  testWidgets(
    'UnitHouseholdCard omits Blok D:0 when activeUnit has no block or unit number',
    (tester) async {
      await _pumpCard(tester, UserRole.homeResident);
      expect(find.text('Hane Sakinleri'), findsOneWidget);
      expect(find.textContaining('D:0'), findsNothing);
    },
  );
}
