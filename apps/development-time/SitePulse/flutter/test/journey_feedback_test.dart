import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/ui/auth/login_screen.dart';
import 'package:sitepulse/ui/components/change_password_form.dart';
import 'package:sitepulse/ui/components/dues/dues_period_management_page.dart';
import 'package:sitepulse/ui/components/step_up_prompt.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse/ui/dashboard/dialogs/community_dialogs.dart';
import 'package:sitepulse/ui/dashboard/views/unit_household_card.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse/ui/features/capital_projects/view_models/capital_projects_controller.dart';
import 'package:sitepulse/ui/residents/owners_residents_module_page.dart';
import 'package:sitepulse/ui/residents/sp_person_field.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/capital_projects_repository.dart';
import 'support/fake_person_repository.dart';

class _Projects implements CapitalProjectsRepository {
  _Projects(this.items);
  final List<CapitalProjectItem> items;

  @override
  Future<List<CapitalProjectItem>> projects({String? siteId}) async => items;

  @override
  Future<Map<String, dynamic>> accrueInstallment(
    String projectId,
    int installmentNumber,
  ) async => {'success': true, 'message': 'Tahakkuk edildi.'};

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

  // covers: SC-06-06-92
  testWidgets('a refused password change names the reason once on its field', (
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
    expect(find.byKey(const Key('change_password_error')), findsNothing);
    expect(find.text('Mevcut Şifre yanlış.'), findsOneWidget);
    expect(controller.authMessage, isNull);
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

  // covers: SC-08-05-17
  // covers: SC-08-05-18
  testWidgets(
    'title transfer clears validation error before step-up and shows success toast without errors',
    (tester) async {
      ensureDataRepositoriesRegistered();
      var stepUpVerified = false;
      var transferCalls = 0;
      final unit = HomeOwnerItem(
        unitId: 'u2',
        siteId: 's1',
        block: 'A',
        unitNo: 2,
        floor: 1,
        ownerFullName: 'Eski Malik',
        email: 'eski@example.test',
        phone: '05320000001',
        occupancyStatus: 'OWNER_OCCUPIED',
        landShare: '1/10',
        monthlyDues: Decimal.parse('1000.00'),
        isResident: true,
        mustChangePassword: false,
        createdAt: DateTime(2026, 1, 1),
      );
      ApiClient.transport = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/occupancy-state')) {
          return http.Response(
            jsonEncode({
              'today': '2026-11-19',
              'ownership': 'OWNED',
              'occupancy': 'OWNER_OCCUPIED',
              'owners': const [],
              'allowed_commands': const [],
            }),
            200,
          );
        }
        if (path == '/api/v1/units/u2/sale-clearance') {
          return http.Response(
            jsonEncode({
              'unit_id': 'u2',
              'seller_name': 'Eski Malik',
              'open_debt_principal': '0.00',
              'open_debt_fee': '0.00',
              'open_debt_total': '0.00',
              'advance': '0.00',
              'debts': const [],
              'upcoming_installments': const [],
            }),
            200,
          );
        }
        if (path == '/api/v1/auth/step-up') {
          stepUpVerified = true;
          return http.Response(jsonEncode({'verified': true}), 200);
        }
        if (path.endsWith('/transfer-ownership')) {
          transferCalls++;
          if (!stepUpVerified) {
            return http.Response(
              jsonEncode({
                'error': {
                  'code': 'STEP_UP_REQUIRED',
                  'message': 'Step-up required',
                },
              }),
              403,
            );
          }
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'success': true,
                'message': 'Mülk tapu devri başarıyla tamamlandı.',
                'unit_id': 'u2',
                'old_owner_name': 'Eski Malik',
                'old_owner_exit_balance': '0.00',
                'new_owner_name': 'Yeni Alıcı',
                'transferred_at': '2026-11-19T12:00:00Z',
              }),
            ),
            200,
          );
        }
        if (path == '/api/v1/site-admin/home-owners') {
          return http.Response.bytes(
            utf8.encode(jsonEncode([unit.toJson()])),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      final controller = DashboardController(startAuthenticated: true);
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
        const [],
      );
      controller.residentsController.homeOwners = [unit];
      final people = FakePersonRepository({7: 'Yeni Alıcı'});

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OwnersResidentsModulePage(
                controller: controller,
                personRepository: people,
                initialUnitId: 'u2',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final transferAction = find.byKey(
        const Key('module_transfer_ownership_u2'),
      );
      await tester.ensureVisible(transferAction);
      await tester.tap(transferAction);
      await tester.pumpAndSettle();

      final confirmBtn = find.byKey(
        const Key('module_confirm_transfer_ownership_btn'),
      );
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();
      expect(find.text('Yeni kat malikini seçin veya oluşturun.'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      await pickPerson(tester, 'module_transfer_new_owner_name_input', 7);
      expect(find.text('Yeni kat malikini seçin veya oluşturun.'), findsNothing);

      final sellerPays = find.byKey(const Key('module_transfer_seller_pays'));
      await tester.ensureVisible(sellerPays);
      await tester.tap(sellerPays);
      await tester.pumpAndSettle();

      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();
      expect(
        find.text('Satıcı öder talebi için en az 5 karakterlik gerekçe girin.'),
        findsOneWidget,
      );

      final reasonField = find.byKey(
        const Key('module_transfer_seller_pays_reason'),
      );
      await tester.ensureVisible(reasonField);
      await tester.enterText(reasonField, 'Satış sözleşmesi gereği');
      await tester.pumpAndSettle();
      expect(
        find.text('Satıcı öder talebi için en az 5 karakterlik gerekçe girin.'),
        findsNothing,
      );

      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('Bu işlem mülkiyeti değiştirir'), findsOneWidget);
      await tester.tap(find.byKey(const Key('cancel_transfer_ownership')));
      await tester.pumpAndSettle();
      expect(transferCalls, 0);
      expect(find.byType(StepUpPromptPage), findsNothing);
      expect(find.text('Mülk Tapu Devri & Satış İşlemi'), findsOneWidget);

      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_transfer_ownership')));
      await tester.pumpAndSettle();

      // Step-up prompt opened and the old validation toast is gone.
      expect(find.byType(StepUpPromptPage), findsOneWidget);
      expect(
        find.text('Satıcı öder talebi için en az 5 karakterlik gerekçe girin.'),
        findsNothing,
      );

      await tester.enterText(
        find.byKey(const Key('step_up_password')),
        'secret',
      );
      await tester.tap(find.byKey(const Key('btn_step_up_verify')));
      await tester.pumpAndSettle();

      // Back on the directory screen with the success toast still visible at 3s.
      expect(find.byType(StepUpPromptPage), findsNothing);
      expect(find.text('Mülk Tapu Devri & Satış İşlemi'), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Mülk tapu devri başarıyla tamamlandı.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Mülk tapu devri başarıyla tamamlandı.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('title transfer blocks a payout above the owner advance', (
    tester,
  ) async {
    ensureDataRepositoriesRegistered();
    var transferCalls = 0;
    final unit = HomeOwnerItem(
      unitId: 'u2',
      siteId: 's1',
      block: 'A',
      unitNo: 2,
      floor: 1,
      ownerFullName: 'Eski Malik',
      email: 'eski@example.test',
      phone: '05320000001',
      occupancyStatus: 'OWNER_OCCUPIED',
      landShare: '1/10',
      monthlyDues: Decimal.parse('1000.00'),
      advanceBalance: Decimal.parse('100.00'),
      isResident: true,
      mustChangePassword: false,
      createdAt: DateTime(2026, 1, 1),
    );
    ApiClient.transport = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/occupancy-state')) {
        return http.Response(
          jsonEncode({
            'today': '2026-11-19',
            'ownership': 'OWNED',
            'occupancy': 'OWNER_OCCUPIED',
            'owners': const [],
            'allowed_commands': const [],
          }),
          200,
        );
      }
      if (path == '/api/v1/units/u2/sale-clearance') {
        return http.Response(
          jsonEncode({
            'unit_id': 'u2',
            'seller_name': 'Eski Malik',
            'open_debt_principal': '0.00',
            'open_debt_fee': '0.00',
            'open_debt_total': '0.00',
            'advance': '100.00',
            'debts': const [],
            'upcoming_installments': const [],
          }),
          200,
        );
      }
      if (path.endsWith('/transfer-ownership')) transferCalls++;
      return http.Response('[]', 200);
    });
    final controller = DashboardController(startAuthenticated: true);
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
      const [],
    );
    controller.residentsController.homeOwners = [unit];
    final people = FakePersonRepository({7: 'Yeni Alıcı'});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OwnersResidentsModulePage(
              controller: controller,
              personRepository: people,
              initialUnitId: 'u2',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final transferAction = find.byKey(const Key('module_transfer_ownership_u2'));
    await tester.ensureVisible(transferAction);
    await tester.tap(transferAction);
    await tester.pumpAndSettle();
    await pickPerson(tester, 'module_transfer_new_owner_name_input', 7);
    final payout = find.byKey(const Key('exit_advance_payout'));
    await tester.ensureVisible(payout);
    await tester.tap(payout);
    await tester.pumpAndSettle();
    final amount = find.byKey(const Key('exit_advance_amount'));
    await tester.ensureVisible(amount);
    await tester.enterText(amount, '500');
    await tester.pumpAndSettle();
    final confirmBtn = find.byKey(
      const Key('module_confirm_transfer_ownership_btn'),
    );
    await tester.ensureVisible(confirmBtn);
    await tester.tap(confirmBtn);
    await tester.pumpAndSettle();
    expect(
      find.text('Tutar avans bakiyesini aşamaz (₺100,00).'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('confirm_transfer_ownership')), findsNothing);
    expect(find.byType(StepUpPromptPage), findsNothing);
    expect(transferCalls, 0);
  });

  testWidgets('backing out of transfer form dismisses its validation toast', (
    tester,
  ) async {
    ensureDataRepositoriesRegistered();
    ApiClient.transport = MockClient((request) async {
      if (request.url.path.endsWith('/occupancy-state')) {
        return http.Response(
          jsonEncode({
            'today': '2026-11-19',
            'ownership': 'OWNED',
            'occupancy': 'OWNER_OCCUPIED',
            'owners': const [],
            'allowed_commands': const [],
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    });
    final unit = HomeOwnerItem(
      unitId: 'u2',
      siteId: 's1',
      block: 'A',
      unitNo: 2,
      floor: 1,
      ownerFullName: 'Eski Malik',
      email: 'eski@example.test',
      phone: '05320000001',
      occupancyStatus: 'OWNER_OCCUPIED',
      landShare: '1/10',
      monthlyDues: Decimal.parse('1000.00'),
      isResident: true,
      mustChangePassword: false,
      createdAt: DateTime(2026, 1, 1),
    );
    final controller = DashboardController(startAuthenticated: true);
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
      const [],
    );
    controller.residentsController.homeOwners = [unit];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OwnersResidentsModulePage(
              controller: controller,
              personRepository: FakePersonRepository({}),
              initialUnitId: 'u2',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final transferAction = find.byKey(
      const Key('module_transfer_ownership_u2'),
    );
    await tester.ensureVisible(transferAction);
    await tester.tap(transferAction);
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('module_confirm_transfer_ownership_btn')),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Yeni kat malikini seçin veya oluşturun.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(
      find.text('Yeni kat malikini seçin veya oluşturun.'),
      findsNothing,
    );
  });

  testWidgets('backing out of transfer form keeps an unrelated replacement toast', (
    tester,
  ) async {
    ensureDataRepositoriesRegistered();
    ApiClient.transport = MockClient((request) async {
      if (request.url.path.endsWith('/occupancy-state')) {
        return http.Response(
          jsonEncode({
            'today': '2026-11-19',
            'ownership': 'OWNED',
            'occupancy': 'OWNER_OCCUPIED',
            'owners': const [],
            'allowed_commands': const [],
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    });
    final unit = HomeOwnerItem(
      unitId: 'u2',
      siteId: 's1',
      block: 'A',
      unitNo: 2,
      floor: 1,
      ownerFullName: 'Eski Malik',
      email: 'eski@example.test',
      phone: '05320000001',
      occupancyStatus: 'OWNER_OCCUPIED',
      landShare: '1/10',
      monthlyDues: Decimal.parse('1000.00'),
      isResident: true,
      mustChangePassword: false,
      createdAt: DateTime(2026, 1, 1),
    );
    final controller = DashboardController(startAuthenticated: true);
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
      const [],
    );
    controller.residentsController.homeOwners = [unit];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OwnersResidentsModulePage(
              controller: controller,
              personRepository: FakePersonRepository({}),
              initialUnitId: 'u2',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final transferAction = find.byKey(
      const Key('module_transfer_ownership_u2'),
    );
    await tester.ensureVisible(transferAction);
    await tester.tap(transferAction);
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('module_confirm_transfer_ownership_btn')),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Yeni kat malikini seçin veya oluşturun.'),
      findsOneWidget,
    );

    SpToast.info(
      tester.element(find.text('Vazgeç')),
      'Başka bildirim',
    );
    await tester.pumpAndSettle();
    expect(find.text('Başka bildirim'), findsWidgets);

    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(find.text('Başka bildirim'), findsOneWidget);
  });

  testWidgets('SpPersonField ignores a null person lookup without throwing', (
    tester,
  ) async {
    final people = FakePersonRepository({1: 'Ada'});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SpPersonField(
            repository: people,
            onChanged: (_) {},
            id: 'test_person_field',
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('test_person_field')));
    await tester.pumpAndSettle();
    // Drop the record before picking to simulate a missing lookup response.
    people.people.remove(1);
    await tester.tap(find.byKey(const Key('sp_person_result_1')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('accruing an installment keeps the selected second project', () async {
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
    await controller.accrueCapitalInstallment('2', 1);
    expect(controller.activeCapitalProject?.id, '2');
  });

  testWidgets(
    'signing out with dues overview and empty unit fires no collection or tenant requests',
    (tester) async {
      final controller = DashboardController(startAuthenticated: true);
      addTearDown(controller.dispose);
      final calls = <String>[];
      ApiClient.transport = MockClient((request) async {
        calls.add(request.url.path);
        return http.Response('{"tenant":null}', 200);
      });

      final periods = [
        DuesPeriodItem(
          id: '1-3',
          siteId: 's1',
          periodName: '2026-11',
          dueDate: DateTime(2026, 11, 15),
          status: 'OPEN',
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  DuesPeriodOverview(
                    periods: periods,
                    selectedMonth: '2026-11',
                    loadCollection: controller.fetchDuesPeriodCollection,
                    collectionUpdates: controller.paymentsController,
                    onSelectMonth: (_) {},
                    onManage: () {},
                  ),
                  UnitHouseholdCard(controller: controller),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      calls.clear();

      controller.logout();
      await tester.pumpAndSettle();

      expect(calls.where((path) => path != '/api/v1/auth/logout'), isEmpty);
      ensureDataRepositoriesRegistered();
      expect(await RepositoryRegistry.residents().unitTenant(''), isNull);
      expect(await controller.fetchDuesPeriodCollection('1-3'), isNull);
      expect(calls.where((path) => path != '/api/v1/auth/logout'), isEmpty);
    },
  );

  testWidgets('publishing an announcement from the composer shows confirmation toast', (
    tester,
  ) async {
    final controller = DashboardController(startAuthenticated: true);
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
    ApiClient.transport = MockClient((request) async {
      if (request.url.path == '/api/v1/announcements' &&
          request.method == 'POST') {
        return http.Response('{}', 201);
      }
      return http.Response('[]', 200);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            DashboardScreen(controller: controller),
            Builder(
              builder: (context) => TextButton(
                key: const Key('open_composer_btn'),
                onPressed: () => showCreateAnnouncementPage(context, controller),
                child: const Text('Duyuru Yayınla'),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byKey(const Key('open_composer_btn')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(0), 'Bakım Duyurusu');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'Asansör bakımı yapılacaktır.',
    );
    await tester.tap(find.text('Duyuruyu Yayınla').last);
    await tester.pumpAndSettle();

    expect(find.text('Duyuru yayınlandı.'), findsOneWidget);
  });
}
