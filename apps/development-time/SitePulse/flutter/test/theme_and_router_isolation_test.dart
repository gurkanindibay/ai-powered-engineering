@Tags(['ui', 'core'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse/main.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/navigation/app_router.dart';
import 'test_fixtures.dart';

DashboardController _authenticatedController() {
  final controller = DashboardController(
    startAuthenticated: true,
    isTestMode: true,
  );
  controller.loadTestFixtures();
  controller.setThemeMode(ThemeMode.system);
  return controller;
}

void main() {
  group('FE-ARCH-02 ThemeMode and AppRouterDelegate rebuild isolation', () {
    testWidgets(
      'non-theme and non-routing controller mutations do not rebuild MaterialApp.router or notify router',
      (WidgetTester tester) async {
        final controller = _authenticatedController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(SitePulseApp(controller: controller));
        await tester.pumpAndSettle();

        final initialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
        final delegate =
            tester.widget<MaterialApp>(find.byType(MaterialApp)).routerDelegate
                as AppRouterDelegate;

        var routerNotifications = 0;
        delegate.addListener(() => routerNotifications++);

        var controllerNotifications = 0;
        controller.addListener(() => controllerNotifications++);

        // Unrelated domain/UI mutations must not rebuild MaterialApp.router
        // or cause AppRouterDelegate to notifyListeners().
        controller.setFlatFilter('PAID');
        controller.toggleOfflineMode(true);
        await tester.pumpAndSettle();

        expect(controllerNotifications, 2);
        expect(routerNotifications, 0);
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)),
          same(initialApp),
        );

        // Theme mutations rebuild MaterialApp.router without notifying
        // DashboardController listeners or AppRouterDelegate.
        controller.toggleTheme();
        await tester.pumpAndSettle();

        expect(controllerNotifications, 2);
        expect(routerNotifications, 0);
        final afterThemeApp =
            tester.widget<MaterialApp>(find.byType(MaterialApp));
        expect(afterThemeApp, isNot(same(initialApp)));
        expect(afterThemeApp.themeMode, ThemeMode.dark);
      },
    );

    test('AppRouterDelegate notifies only when routing-relevant state changes', () {
      final controller = _authenticatedController();
      addTearDown(controller.dispose);

      final delegate = AppRouterDelegate(controller);
      addTearDown(delegate.dispose);

      var notifications = 0;
      delegate.addListener(() => notifications++);

      // Domain and theme changes must not wake the router.
      controller.setFlatFilter('UNPAID');
      controller.toggleTheme();
      expect(notifications, 0);

      // Tab selection notifies the router once and ignores no-op same-tab calls.
      delegate.selectTab(1);
      expect(notifications, 1);
      delegate.selectTab(1);
      expect(notifications, 1);

      // Role switch changes session identity -> resets tab and notifies router.
      controller.switchSessionRole(UserRole.siteManager);
      expect(notifications, 2);
      expect(delegate.tab, 0);
    });
  });
}
