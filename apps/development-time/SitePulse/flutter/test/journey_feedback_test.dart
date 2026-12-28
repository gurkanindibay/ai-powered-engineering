import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/auth/login_screen.dart';
import 'package:sitepulse/ui/components/change_password_form.dart';
import 'package:sitepulse/ui/components/step_up_prompt.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse/ui/features/capital_projects/view_models/capital_projects_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/capital_projects_repository.dart';

class _Projects implements CapitalProjectsRepository {
  _Projects(this.items);
  final List<CapitalProjectItem> items;

  @override
  Future<List<CapitalProjectItem>> projects({String? siteId}) async => items;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future<List<Never>>.value(<Never>[]);
}

void main() {
  late http.Client previous;
  setUp(() => previous = ApiClient.transport);
  tearDown(() {
    ApiClient.clearSession();
    ApiClient.transport = previous;
  });

  testWidgets('a refused password change names the reason in the banner', (
    tester,
  ) async {
    ApiClient.transport = MockClient(
      (_) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'error': {
              'code': 'WRONG_CURRENT_PASSWORD',
              'message': 'Mevcut şifre yanlış.',
            },
          }),
        ),
        400,
      ),
    );
    final controller = DashboardController();
    addTearDown(controller.dispose);
    controller.authSessionStore.userSession = controller.userSession.copyWith(
      email: 'resident@example.com',
    );
    // The dashboard shows the message as a toast and clears it at once.
    controller.addListener(() {
      if (controller.authMessage != null) controller.clearAuthMessage();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ChangePasswordForm(controller: controller)),
      ),
    );
    Future<void> type(String field, String value) =>
        tester.enterText(find.byKey(Key('change_password_$field')), value);
    await type('current', 'wrong-password');
    await type('new', 'a-new-password');
    await type('confirm', 'a-new-password');
    await tester.tap(find.byKey(const Key('btn_submit_change_password')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('change_password_error')),
        matching: find.text('Mevcut şifre yanlış.'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('clearing the login form shows no required-field errors', (
    tester,
  ) async {
    final controller = DashboardController(startAuthenticated: false);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(home: LoginScreen(controller: controller)),
    );
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'a@example.com');
    await tester.enterText(fields.at(1), 'secret-password');
    final clear = find.byKey(const Key('btn_clear_login_cache'));
    await tester.ensureVisible(clear);
    await tester.tap(clear);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('a@example.com'), findsNothing);
    expect(find.textContaining('gerekli'), findsNothing);
    expect(find.textContaining('boş bırakılamaz'), findsNothing);
  });

  testWidgets('the step-up prompt drops an earlier error toast', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                SpToast.error(context, 'Gerekçe girin.');
                showStepUpPrompt(context, reason: 'Devir');
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Gerekçe girin.'), findsNothing);
  });

  test('a reload keeps the selected capital project', () async {
    CapitalProjectItem project(String id) => CapitalProjectItem(
      id: id,
      siteId: 's1',
      title: 'Project $id',
      category: 'ELEVATOR',
      totalBudget: Decimal.parse('1000.00'),
      allocationBasis: 'LAND_SHARE',
      targetStartDate: DateTime(2026),
      status: 'ACTIVE',
      collectedAmount: Decimal.zero,
      disbursedAmount: Decimal.zero,
      remainingFundBalance: Decimal.zero,
      totalUnitsCount: 1,
      installmentsCount: 1,
    );
    final controller = CapitalProjectsController(
      repository: _Projects([project('1'), project('2')]),
      isTestMode: false,
    );
    await controller.fetchCapitalProjects();
    await controller.selectCapitalProject(project('2'));
    await controller.fetchCapitalProjects();
    expect(controller.activeCapitalProject?.id, '2');
  });

  testWidgets('signing out leaves no dashboard behind to reload', (tester) async {
    final controller = DashboardController(startAuthenticated: true);
    addTearDown(controller.dispose);
    ApiClient.transport = MockClient((_) async => http.Response('[]', 200));
    await tester.pumpWidget(
      MaterialApp(home: DashboardScreen(controller: controller)),
    );
    await tester.pump(const Duration(seconds: 1));
    final calls = <String>[];
    ApiClient.transport = MockClient((request) async {
      calls.add(request.url.path);
      return http.Response('', 401);
    });
    controller.logout();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(RefreshIndicator), findsNothing);
    expect(calls.where((path) => path != '/api/v1/auth/logout'), isEmpty);
  });

  test('publishing an announcement confirms it', () async {
    final controller = DashboardController();
    addTearDown(controller.dispose);
    controller.setManagedSitesForTesting(
      TenantSiteItem(
        id: 's1',
        name: 'Site',
        city: 'İstanbul',
        address: 'Kadıköy',
        status: 'ACTIVE',
        planType: 'STANDARD',
        totalUnits: 1,
        monthlyCollectionVolume: Decimal.zero,
        adminName: 'Manager',
        adminEmail: 'manager@example.com',
        adminPhone: '',
        actionCount: 0,
      ),
      [],
    );
    ApiClient.transport = MockClient(
      (request) async => request.method == 'POST'
          ? http.Response('{}', 201)
          : http.Response('[]', 200),
    );
    expect(await controller.createAnnouncement('Title', 'Body'), isTrue);
    expect(controller.authMessage, 'Duyuru yayınlandı.');
    expect(inferToastKind(controller.authMessage!), ToastKind.success);
  });
}
