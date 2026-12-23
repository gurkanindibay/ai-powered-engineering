// The household card offers only what the server grants the session (STORY-04-07):
// `UNIT_MANAGE_HOUSEHOLD` or `PERSON_MANAGE` to list, add and remove members,
// `UNIT_INVITE_CO_RESIDENT` for the invite link.
@Tags(['ui'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/views/unit_household_card.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

const _member = UnitResidentMember(
  id: 'm-1',
  fullName: 'Zeynep Yılmaz',
  relationship: 'SPOUSE',
  phone: '',
  email: '',
  isOwner: false,
);

Future<DashboardController> _pumpCard(
  WidgetTester tester,
  UserRole role, {
  List<PermissionScope>? permissions,
}) async {
  final controller = DashboardController(
    startAuthenticated: false,
    isTestMode: true,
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
  return controller;
}

final _add = find.byKey(const Key('btn_manual_add_resident'));
final _invite = find.byKey(const Key('btn_invite_resident_link'));
final _remove = find.byKey(const Key('btn_delete_resident_m-1'));
final _note = find.byKey(const Key('household_owner_only_note'));

void main() {
  testWidgets('the owner lists, adds, removes and invites', (tester) async {
    await _pumpCard(tester, UserRole.homeOwner);
    expect(find.text('Zeynep Yılmaz'), findsOneWidget);
    expect(_add, findsOneWidget);
    expect(_remove, findsOneWidget);
    expect(_invite, findsOneWidget);
    expect(_note, findsNothing);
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
}
