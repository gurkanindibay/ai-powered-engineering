@Tags(['ui'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/dashboard/views/resident_home_view.dart';
import 'package:sitepulse/ui/components/manager_cockpit_view.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';

import 'test_fixtures.dart';

void main() {
  testWidgets(
    'DashboardScreen hides manager tabs and cockpit when siteManager has no permissions',
    (tester) async {
      final controller = DashboardController(startAuthenticated: true);
      controller.loadZeroDataFixtures(role: UserRole.siteManager);
      controller.authSessionStore.userSession = controller.userSession.copyWith(
        permissions: const [],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DashboardScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Aidat Yönetimi'), findsNothing);
      expect(find.text('Sakinler & Malikler'), findsNothing);
      expect(find.text('Finans Masası'), findsNothing);
      expect(find.byType(ManagerCockpitView), findsNothing);
      expect(find.byType(ResidentHomeView), findsOneWidget);
      expect(find.text('Site Yöneticisi'), findsNothing);
      expect(find.text('Kendi Dairem (Kat Maliki)'), findsNothing);
    },
  );
}
