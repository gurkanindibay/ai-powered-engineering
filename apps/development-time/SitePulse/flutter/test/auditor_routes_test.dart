@Tags(['ui', 'core'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/navigation/app_router.dart';
import 'package:sitepulse/ui/navigation/app_routes.dart';
import 'package:sitepulse/ui/navigation/sub_view.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';

void main() {
  test('auditor sub-views are read from the URL', () {
    String? view(String path) => AppRoutes.auditorView(Uri(path: path));
    expect(view('/auditor/ledger'), 'ledger');
    expect(view('/auditor/periods/39'), 'periods/39');
    expect(view('/auditor/finding/39'), 'finding/39');
    expect(view('/auditor/home'), isNull);
    expect(view('/auditor/unknown'), isNull);
    expect(view('/manager/ledger'), isNull);
  });

  test('the router keeps the auditor sub-view in the URL', () async {
    final controller = DashboardController(
      startAuthenticated: false,
      isTestMode: true,
    );
    addTearDown(controller.dispose);
    final delegate = AppRouterDelegate(controller);
    addTearDown(delegate.dispose);
    // Opened while signed out: applied right after sign-in.
    await delegate.setNewRoutePath(Uri(path: '/auditor/ledger'));
    await controller.loginWithPassword(
      'denetci@sitepulse.test',
      'password',
      targetRole: UserRole.auditor,
    );
    expect(delegate.currentConfiguration.path, '/auditor/ledger');
    // Browser Back to the home page.
    await delegate.setNewRoutePath(Uri(path: '/auditor/home'));
    expect(delegate.currentConfiguration.path, '/auditor/home');
  });

  // covers: SC-06-02-11
  testWidgets('an expired session discards the previous role URL', (tester) async {
    final controller = DashboardController(startAuthenticated: false, isTestMode: true);
    final delegate = AppRouterDelegate(controller);
    addTearDown(controller.dispose);
    addTearDown(delegate.dispose);
    controller.authSessionStore.sessionNotice = AppStrings.sessionEndedNotice;
    await tester.pumpWidget(MaterialApp.router(
      routerDelegate: delegate,
      routeInformationParser: const AppRouteParser(),
    ));
    await delegate.setNewRoutePath(Uri(path: '/manager/dues'));
    await controller.loginWithPassword('denetci@sitepulse.test', 'password',
        targetRole: UserRole.auditor);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(delegate.currentConfiguration.path, '/auditor/home');
    expect(find.text(AppStrings.auditorRestrictedPage), findsNothing);
  });

  testWidgets('a manager URL tells the auditor why they are back', (
    tester,
  ) async {
    final controller = DashboardController(
      startAuthenticated: false,
      isTestMode: true,
    );
    addTearDown(controller.dispose);
    final delegate = AppRouterDelegate(controller);
    addTearDown(delegate.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerDelegate: delegate,
        routeInformationParser: const AppRouteParser(),
      ),
    );
    await tester.pumpAndSettle();
    await delegate.setNewRoutePath(Uri(path: '/manager/dues'));
    await controller.loginWithPassword(
      'denetci@sitepulse.test',
      'password',
      targetRole: UserRole.auditor,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // covers: SC-07-25-31
    expect(
      AppStrings.auditorRestrictedPage,
      'Bu sayfa denetçi rolüne açık değil. Salt okunur görünüme döndünüz.',
    );
    expect(find.text(AppStrings.auditorRestrictedPage), findsOneWidget);
    expect(delegate.currentConfiguration.path, '/auditor/home');
  });

  testWidgets('a redirect from another role URL closes pushed pages', (
    tester,
  ) async {
    final controller = DashboardController(
      startAuthenticated: false,
      isTestMode: true,
    );
    addTearDown(controller.dispose);
    final delegate = AppRouterDelegate(controller);
    addTearDown(delegate.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerDelegate: delegate,
        routeInformationParser: const AppRouteParser(),
      ),
    );
    await controller.loginWithPassword(
      'admin@sitepulse.test',
      'password',
      targetRole: UserRole.saasAdmin,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    delegate.navigatorKey.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Text('Olay ayrıntıları')),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Olay ayrıntıları'), findsOneWidget);

    await delegate.setNewRoutePath(Uri(path: '/manager/home'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Olay ayrıntıları'), findsNothing);
    expect(delegate.currentConfiguration.path, '/admin/home');
  });

  testWidgets('a sub-view page follows the URL value', (tester) async {
    final view = ValueNotifier<String?>('vendors');
    addTearDown(view.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SubViewScope(
          view: view,
          child: Builder(
            builder: (context) => SubViewPage(
              path: 'vendors',
              open: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => const Scaffold(body: Text('vendor page')),
                ),
              ),
              builder: (_, trigger) =>
                  TextButton(onPressed: trigger, child: const Text('open')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Deep link: opened without a tap; closing it returns to the home URL.
    expect(find.text('vendor page'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(view.value, isNull);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(view.value, 'vendors');
    expect(find.text('vendor page'), findsOneWidget);
  });
}
