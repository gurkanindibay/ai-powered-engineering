@Tags(['ui'])
library;

import 'dart:ui' show Tristate;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/main.dart';
import 'package:sitepulse/ui/components/saas_admin_view.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/navigation/app_router.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'test_fixtures.dart';

TenantSiteItem _buildSite({
  required String id,
  required String adminName,
  required String adminEmail,
}) {
  return TenantSiteItem(
    id: id,
    name: 'Test Site $id',
    city: 'İstanbul',
    address: 'Merkez Mah. No:1',
    status: 'ACTIVE',
    planType: 'STANDARD',
    totalUnits: 12,
    monthlyCollectionVolume: Decimal.zero,
    adminName: adminName,
    adminEmail: adminEmail,
    adminPhone: '+90 532 000 0000',
  );
}

void main() {
  group('TenantSiteItem.hasAssignedManager', () {
    test('distinguishes assigned managers from blank or Unassigned values', () {
      final cases = <String, bool>{
        'assigned': _buildSite(
          id: 'assigned',
          adminName: 'Mehmet Demir',
          adminEmail: 'mehmet@example.com',
        ).hasAssignedManager,
        'unassigned_name': _buildSite(
          id: 'u1',
          adminName: 'Unassigned',
          adminEmail: 'mehmet@example.com',
        ).hasAssignedManager,
        'unassigned_email': _buildSite(
          id: 'u2',
          adminName: 'Mehmet Demir',
          adminEmail: 'unassigned',
        ).hasAssignedManager,
        'unassigned_both': _buildSite(
          id: 'u3',
          adminName: 'Unassigned',
          adminEmail: '',
        ).hasAssignedManager,
        'empty_name': _buildSite(
          id: 'e1',
          adminName: '',
          adminEmail: 'mehmet@example.com',
        ).hasAssignedManager,
        'blank_email': _buildSite(
          id: 'e2',
          adminName: 'Mehmet Demir',
          adminEmail: '   ',
        ).hasAssignedManager,
      };
      expect(cases, {
        'assigned': true,
        'unassigned_name': false,
        'unassigned_email': false,
        'unassigned_both': false,
        'empty_name': false,
        'blank_email': false,
      });
    });
  });

  group('SaasAdminView reset password guard', () {
    // covers: SC-03-02-05
    testWidgets(
      'disables Şifre Yenile with tooltip and disabled semantics when unassigned, and enables when assigned',
      (WidgetTester tester) async {
        final semantics = tester.ensureSemantics();
        try {

        final unassignedSite = _buildSite(
          id: 'site-unassigned',
          adminName: 'Unassigned',
          adminEmail: '',
        );
        final assignedSite = _buildSite(
          id: 'site-assigned',
          adminName: 'Selin Vural',
          adminEmail: 'selin@example.com',
        );

        final controller = DashboardController(isTestMode: true);
        addTearDown(controller.dispose);
        controller.setSaasSitesForTesting([unassignedSite, assignedSite]);

        final tappedSites = <String>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SaasAdminView(
                  controller: controller,
                  onAddSiteTap: () {},
                  onResetPasswordTap: (site) => tappedSites.add(site.id),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final unassignedBtn = find.byKey(
          const Key('btn_reset_admin_password_site-unassigned'),
        );
        final assignedBtn = find.byKey(
          const Key('btn_reset_admin_password_site-assigned'),
        );

        expect(unassignedBtn, findsOneWidget);
        expect(assignedBtn, findsOneWidget);

        // Verify tooltips on both controls.
        final unassignedTooltip = tester.widget<Tooltip>(
          find.ancestor(of: unassignedBtn, matching: find.byType(Tooltip)),
        );
        expect(
          unassignedTooltip.message,
          'Bu siteye henüz yönetici atanmamış.',
        );

        final assignedTooltip = tester.widget<Tooltip>(
          find.ancestor(of: assignedBtn, matching: find.byType(Tooltip)),
        );
        expect(
          assignedTooltip.message,
          'Yönetici geçici şifresini yenile',
        );

        // Verify disabled semantics for unassigned site.
        final unassignedSemantics = tester.getSemantics(unassignedBtn);
        expect(
          unassignedSemantics.flagsCollection.isEnabled,
          Tristate.isFalse,
        );

        final assignedSemantics = tester.getSemantics(assignedBtn);
        expect(
          assignedSemantics.flagsCollection.isEnabled,
          Tristate.isTrue,
        );

        // Tapping disabled control does not invoke callback.
        await tester.ensureVisible(unassignedBtn);
        await tester.tap(unassignedBtn);
        await tester.pumpAndSettle();
        expect(tappedSites, isEmpty);

        // Tapping enabled control invokes callback for assigned site.
        await tester.ensureVisible(assignedBtn);
        await tester.tap(assignedBtn);
        await tester.pumpAndSettle();
        expect(tappedSites, ['site-assigned']);
        } finally {
          semantics.dispose();
        }
      },
    );
  });

  group('AppRouterDelegate.setNewRoutePath imperative stack unwind', () {
    testWidgets(
      'pops imperatively pushed modal/subpage routes on route-guard redirect',
      (WidgetTester tester) async {
        final controller = DashboardController(
          startAuthenticated: true,
          isTestMode: true,
        );
        addTearDown(controller.dispose);
        controller.loadTestFixtures();
        controller.switchSessionRole(UserRole.saasAdmin);

        await tester.pumpWidget(SitePulseApp(controller: controller));
        await tester.pumpAndSettle();

        final delegate =
            tester.widget<MaterialApp>(find.byType(MaterialApp)).routerDelegate
                as AppRouterDelegate;

        delegate.navigatorKey.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(
              body: Center(child: Text('Olay ayrıntıları')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Olay ayrıntıları'), findsOneWidget);

        await delegate.setNewRoutePath(Uri.parse('/manager/home'));
        await tester.pumpAndSettle();

        expect(find.text('Olay ayrıntıları'), findsNothing);
        expect(delegate.currentConfiguration.path, '/admin/home');
      },
    );
  });
}
