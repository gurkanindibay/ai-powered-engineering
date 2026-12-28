@Tags(['ui'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';

import 'test_fixtures.dart';

/// A page with a button that raises an error and another that opens a page.
Widget _app() => MaterialApp(
  navigatorObservers: [StaleFeedbackObserver()],
  home: Scaffold(
    body: Builder(
      builder: (context) => Column(
        children: [
          TextButton(
            onPressed: () => SpToast.error(context, 'Tutar zorunludur'),
            child: const Text('fail'),
          ),
          TextButton(
            onPressed: () =>
                dismissStaleErrorToast(ScaffoldMessenger.of(context)),
            child: const Text('succeed'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: Text('next page')),
              ),
            ),
            child: const Text('open'),
          ),
        ],
      ),
    ),
  ),
);

void main() {
  for (final action in ['open', 'succeed']) {
    // covers: SC-11-09-90
    testWidgets('an earlier error toast goes away on $action', (tester) async {
      await tester.pumpWidget(_app());
      await tester.tap(find.text('fail'));
      await tester.pumpAndSettle();
      expect(find.text('Tutar zorunludur'), findsOneWidget);

      await tester.tap(find.text(action));
      await tester.pumpAndSettle();

      expect(find.text('Tutar zorunludur'), findsNothing);
    });
  }

  // covers: SC-11-09-91
  testWidgets('the dashboard content keeps its state across widths', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);
    final controller = DashboardController(startAuthenticated: true)
      ..loadTestFixtures()
      ..switchSessionRole(UserRole.siteManager);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: DashboardScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    State scroll() => tester.state(
      find
          .descendant(
            of: find.byKey(const ValueKey('tab_scroll_0')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final before = scroll();

    tester.view.physicalSize = const Size(375, 812);
    await tester.pumpAndSettle();

    expect(scroll(), same(before));
  });

  // covers: SC-11-09-92
  test('an auditor session never asks for the reconciliation queue', () async {
    final asked = <String>[];
    final previous = ApiClient.transport;
    addTearDown(() => ApiClient.transport = previous);
    ApiClient.transport = MockClient((request) async {
      asked.add(request.url.path);
      return http.Response('[]', 200);
    });
    final controller = DashboardController(startAuthenticated: true)
      ..loadTestFixtures()
      ..switchSessionRole(UserRole.auditor);
    addTearDown(controller.dispose);
    controller.isTestMode = false;
    asked.clear();

    await controller.fetchReconciliationQueue('site-1');

    expect(
      asked.where((path) => path.endsWith('reconciliation-queue')),
      isEmpty,
    );
  });
}
