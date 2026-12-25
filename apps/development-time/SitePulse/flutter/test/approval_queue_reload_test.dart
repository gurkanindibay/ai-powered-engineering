import 'package:sitepulse_domain/domain/models/household_relationship.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/reload_on_return.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse/ui/navigation/app_router.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

class _QueueRepository implements ResidentsRepository {
  final List<String?> requestedSites = [];
  List<RegistrationRequestItem> queue = const [];
  Completer<void>? gate;

  @override
  Future<List<RegistrationRequestItem>> pendingRegistrations(
    String? siteId,
  ) async {
    requestedSites.add(siteId);
    final held = gate;
    final answer = queue;
    if (held != null) await held.future;
    return answer;
  }

  @override
  Future<bool> rejectRegistration(String requestId, {String? reason}) async =>
      true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _site = TenantSiteItem(
  id: 'site-1',
  name: 'Example Site',
  city: 'Istanbul',
  address: 'Example Street 1',
  status: 'ACTIVE',
  planType: 'BASIC',
  totalUnits: 1,
  monthlyCollectionVolume: Decimal.zero,
  adminName: 'Manager',
  adminEmail: 'manager@example.com',
  adminPhone: '555-0100',
);

final _application = RegistrationRequestItem(
  id: 'request-1',
  block: 'A',
  unitNo: 2,
  floor: 1,
  fullName: 'Katherine Johnson',
  email: 'katherine@example.com',
  phone: '555-0100',
  isResident: true,
  duesAmount: Decimal.zero,
  timeAgoStr: 'just now',
);

void main() {
  late _QueueRepository repository;
  late DashboardController controller;

  setUp(() {
    ApiClient.transport = MockClient(
      (request) async => http.Response('{}', 404, request: request),
    );
    repository = _QueueRepository();
    controller =
        DashboardController(
            residentsRepository: repository,
            startAuthenticated: true,
          )
          ..authSessionStore.userSession = UserSession(
            id: 'manager-1',
            fullName: 'Manager',
            email: 'manager@example.com',
            phone: '555-0100',
            role: UserRole.siteManager,
            siteName: 'Example Site',
            unitName: '',
            authProvider: AuthProvider.local,
            permissions: PermissionScope.granted([
              'SITE_MANAGE',
              'LEDGER_MANAGE_ALL',
            ]),
          )
          ..setManagedSitesForTesting(_site, [_site]);
  });

  tearDown(() => controller.dispose());

  void resume(WidgetTester tester) {
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  Future<void> openHome(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [reloadRouteObserver],
        home: DashboardScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
  }

  // covers: SC-04-04-03
  testWidgets('opening and returning to the home tab reloads the queue', (
    tester,
  ) async {
    await openHome(tester);
    expect(repository.requestedSites, ['site-1']);
    expect(find.text('Katherine Johnson'), findsNothing);

    repository.queue = [_application];
    await tester.tap(find.byIcon(Icons.payments_outlined).last);
    await tester.pumpAndSettle();
    expect(repository.requestedSites, hasLength(1));

    await tester.tap(find.byIcon(Icons.home_outlined).last);
    await tester.pumpAndSettle();

    expect(repository.requestedSites, ['site-1', 'site-1']);
    expect(find.text('Katherine Johnson'), findsOneWidget);
  });

  // covers: SC-04-04-04
  testWidgets('closing a page that covered the home reloads the queue', (
    tester,
  ) async {
    await openHome(tester);
    repository.queue = [_application];

    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    expect(repository.requestedSites, hasLength(1));
    navigator.pop();
    await tester.pumpAndSettle();

    expect(repository.requestedSites, hasLength(2));
    expect(find.text('Katherine Johnson'), findsOneWidget);
  });

  testWidgets('closing a popup over the home sends no request', (tester) async {
    await openHome(tester);

    final context = tester.element(find.byType(DashboardScreen));
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => const SizedBox(),
    );
    await tester.pumpAndSettle();
    Navigator.of(context).pop();
    await tester.pumpAndSettle();

    expect(repository.requestedSites, hasLength(1));
  });

  testWidgets('resuming under a page waits for that page to close', (
    tester,
  ) async {
    await openHome(tester);
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();

    resume(tester);
    await tester.pumpAndSettle();
    expect(repository.requestedSites, hasLength(1));

    navigator.pop();
    await tester.pumpAndSettle();
    expect(repository.requestedSites, hasLength(2));
  });

  testWidgets('the app router reports pages closed over the home', (
    tester,
  ) async {
    final router = AppRouterDelegate(controller);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerDelegate: router));
    await tester.pumpAndSettle();
    final navigator = router.navigatorKey.currentState!;

    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();

    expect(repository.requestedSites, hasLength(2));
  });

  // covers: SC-04-04-05
  testWidgets('returning to the app reloads the queue', (tester) async {
    await openHome(tester);
    repository.queue = [_application];

    resume(tester);
    await tester.pumpAndSettle();

    expect(repository.requestedSites, hasLength(2));
    expect(find.text('Katherine Johnson'), findsOneWidget);
  });

  test('a reload never replaces the queue an overview is loading', () async {
    final residents = controller.residentsController;
    final older = repository.gate = Completer<void>();

    // Reload of the old site, then the overview starts loading the new one.
    final stale = residents.reloadPendingRegistrations('site-1');
    repository.gate = null;
    repository.queue = [_application];
    final overview = residents.fetchPendingRegistrations(siteId: 'site-2');
    // While that load is in flight, a further reload is not sent.
    await residents.reloadPendingRegistrations('site-1');
    expect(repository.requestedSites, ['site-1', 'site-2']);
    await overview;

    // The old site's answer arrives last and is dropped.
    older.complete();
    await stale;
    expect(residents.pendingRegistrations, [_application]);
  });

  test('a reload answered after the site changed is dropped', () async {
    final answer = repository.gate = Completer<void>();
    repository.queue = [_application];
    final reload = controller.residentsController.reloadPendingRegistrations(
      'site-1',
    );

    // Sign-out and a site switch both replace the managed site.
    controller.clearAllDataForTesting();
    answer.complete();
    await reload;

    expect(controller.pendingRegistrations, isEmpty);
  });

  test('a reload never brings back a request rejected meanwhile', () async {
    controller.setPendingRegistrationsForTesting([_application]);
    repository.queue = [_application];
    final answer = repository.gate = Completer<void>();
    final residents = controller.residentsController;
    final reload = residents.reloadPendingRegistrations('site-1');

    await residents.rejectRegistration(_application.id);
    answer.complete();
    await reload;

    expect(controller.pendingRegistrations, isEmpty);
  });
}
