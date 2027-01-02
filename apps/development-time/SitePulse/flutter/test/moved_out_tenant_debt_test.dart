@Tags(['ui'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse/ui/features/residents/view_models/resident_dashboard_load.dart';
import 'package:sitepulse/ui/payments/resident_self_service.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/past_unit_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _FakePastUnits extends Fake implements PastUnitRepository {
  @override
  Future<List<PastUnit>> pastUnits() async => const [
    PastUnit(unitId: '2', unitLabel: 'A Blok D:2'),
  ];
}

class _FakePhase2 extends Fake implements PaymentsPhase2Repository {
  _FakePhase2(this._statement);
  final ResidentStatement _statement;

  @override
  Future<ResidentStatement> statement(String unitId) async => _statement;
}

class _FakePhase3 extends Fake implements PaymentsPhase3Repository {
  String? paidUnitId;
  Decimal? paidAmount;
  List<String> paidDueIds = const [];

  @override
  Future<List<VirmanRequestItem>> unitVirmanRequests(String unitId) async =>
      const [];

  @override
  Future<List<DisputeItem>> unitDisputes(String unitId) async => const [];

  @override
  Future<CardPaymentIntent> payDesignated(
    String unitId,
    Decimal amount,
    List<String> dueIds, {
    int? installments,
    bool saveCard = false,
    bool paysTenantLiability = false,
  }) async {
    paidUnitId = unitId;
    paidAmount = amount;
    paidDueIds = dueIds;
    return CardPaymentIntent(
      id: 'intent-1',
      amount: amount,
      status: 'CREATED',
      provider: 'SANDBOX',
      checkoutUrl: null,
      receiptNumber: null,
      failureReason: null,
    );
  }
}

ResidentStatement _formerDebtStatement() => ResidentStatement.fromJson({
  'unit_id': '2',
  'unit_label': 'A Blok D:2',
  'as_of': '2026-12-29',
  'debtors': [
    {
      'debtor_type': 'TENANT',
      'name': 'Selin Demir',
      'liable_person_id': 201,
      'is_former': true,
      'current_due': '0.00',
      'overdue_1_30_days': '1522.50',
      'overdue_31_60_days': '1600.00',
      'overdue_61_90_days': '0.00',
      'overdue_90_plus_days': '0.00',
      'principal_outstanding': '3000.00',
      'penalty_outstanding': '122.50',
      'total_outstanding': '3122.50',
      'advance_balance': '0.00',
      'held_advance_balance': '0.00',
      'can_request_virman': false,
      'open_items': [
        {
          'due_id': 'due-oct',
          'period': 'Ekim 2026',
          'expense_type': 'OPERATIONAL_DUES',
          'due_date': '2026-10-10',
          'days_overdue': 49,
          'principal_amount': '1500.00',
          'principal_outstanding': '1500.00',
          'penalty_outstanding': '100.00',
          'total_outstanding': '1600.00',
          'limitation_warning': false,
        },
        {
          'due_id': 'due-nov',
          'period': 'Kasım 2026',
          'expense_type': 'OPERATIONAL_DUES',
          'due_date': '2026-11-10',
          'days_overdue': 18,
          'principal_amount': '1500.00',
          'principal_outstanding': '1500.00',
          'penalty_outstanding': '22.50',
          'total_outstanding': '1522.50',
          'limitation_warning': false,
        },
      ],
      'jointly_liable_total': '0.00',
      'jointly_liable_open_items': <dynamic>[],
    },
  ],
  'receipts': <dynamic>[],
});

void main() {
  test('a former occupant without a unit does not request a dashboard', () async {
    final previousTransport = ApiClient.transport;
    addTearDown(() {
      ApiClient.transport = previousTransport;
      ApiClient.clearSession();
      resetDataRepositoriesForTest();
    });
    final unitRequests = <String>[];
    ApiClient.transport = MockClient((request) async {
      final path = request.url.path;
      if (path.startsWith('/api/v1/residents/')) unitRequests.add(path);
      if (path == '/api/v1/auth/login') {
        return http.Response(jsonEncode({
          'access_token': 'token', 'refresh_token': 'refresh',
          'user': {
            'id': '12', 'email': 'former@example.com', 'full_name': 'Former Tenant',
            'role': 'HOME_RESIDENT', 'site_id': '1', 'unit_id': '',
            'permissions': ['UNIT_READ', 'UNIT_PAY'],
          },
        }), 200, headers: {'content-type': 'application/json'});
      }
      return http.Response('[]', 200, headers: {'content-type': 'application/json'});
    });
    registerDataRepositories();
    final controller = DashboardController(startAuthenticated: false);
    addTearDown(controller.dispose);
    expect(await controller.loginWithPassword('former@example.com', 'SecretPass123!'), isTrue);
    expect(controller.activeUnit.id, isEmpty);
    expect(unitRequests, isEmpty);
  });

  // covers: SC-08-04-10
  testWidgets(
    'moved-out tenant sees open debt on home without Blok D:0 and no zero-debt banner at 375px',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final previousTransport = ApiClient.transport;
      addTearDown(() {
        ApiClient.transport = previousTransport;
        ApiClient.clearSession();
        resetDataRepositoriesForTest();
      });

      final statementJson = {
        'unit_id': '2',
        'unit_label': 'A Blok D:2',
        'as_of': '2026-12-29',
        'debtors': [
          {
            'debtor_type': 'TENANT',
            'name': 'Selin Demir',
            'liable_person_id': 201,
            'is_former': true,
            'current_due': '0.00',
            'overdue_1_30_days': '1522.50',
            'overdue_31_60_days': '1600.00',
            'overdue_61_90_days': '0.00',
            'overdue_90_plus_days': '0.00',
            'principal_outstanding': '3000.00',
            'penalty_outstanding': '122.50',
            'total_outstanding': '3122.50',
            'advance_balance': '0.00',
            'held_advance_balance': '0.00',
            'can_request_virman': false,
            'open_items': [
              {
                'due_id': 'due-oct',
                'period': 'Ekim 2026',
                'expense_type': 'OPERATIONAL_DUES',
                'due_date': '2026-10-10',
                'days_overdue': 49,
                'principal_amount': '1500.00',
                'principal_outstanding': '1500.00',
                'penalty_outstanding': '100.00',
                'total_outstanding': '1600.00',
                'limitation_warning': false,
              },
              {
                'due_id': 'due-nov',
                'period': 'Kasım 2026',
                'expense_type': 'OPERATIONAL_DUES',
                'due_date': '2026-11-10',
                'days_overdue': 18,
                'principal_amount': '1500.00',
                'principal_outstanding': '1500.00',
                'penalty_outstanding': '22.50',
                'total_outstanding': '1522.50',
                'limitation_warning': false,
              },
            ],
            'jointly_liable_total': '0.00',
            'jointly_liable_open_items': <dynamic>[],
          },
        ],
        'receipts': [
          {
            'receipt_number': 'TAH-2026-000010',
            'receipt_type': 'COLLECTION',
            'issued_at': '2026-09-12T10:00:00Z',
            'payer_role': 'TENANT',
            'payment_channel': 'CREDIT_CARD',
            'total_amount': '1500.00',
            'reversed': false,
            'periods': ['Eylül 2026'],
          },
        ],
      };

      var dashboardRequests = 0;
      var statementStatus = 200;
      ApiClient.transport = MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'access_token': 'tok-selin',
              'refresh_token': 'ref-selin',
              'user': {
                'id': '12',
                'email': 'selin@example.com',
                'full_name': 'Selin Demir',
                'phone': '0532 000 00 00',
                'role': 'HOME_RESIDENT',
                'site_id': '1',
                'site_name': 'Güneş Sitesi',
                'unit_id': '2',
                'unit_is_historical': true,
                'permissions': ['UNIT_READ', 'UNIT_PAY'],
                'must_change_password': false,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path == '/api/v1/residents/2/dashboard') {
          dashboardRequests++;
          return http.Response(
            jsonEncode({'error': {'code': 'NOT_FOUND', 'message': 'Resource not found'}}),
            404,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path == '/api/v1/residents/2/statement') {
          return http.Response(
            jsonEncode(statementJson),
            statementStatus,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path == '/api/v1/auth/past-units') {
          return http.Response(
            jsonEncode([{'unit_id': '2', 'unit_label': 'A Blok D:2'}]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path == '/api/v1/residents/2/virman-requests' ||
            path == '/api/v1/residents/2/disputes' ||
            path == '/api/v1/residents/2/year-statements') {
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 200);
      });

      final controller = DashboardController(startAuthenticated: false);
      addTearDown(controller.dispose);
      registerDataRepositories();

      final loggedIn = await controller.loginWithPassword(
        'selin@example.com',
        'SecretPass123!',
      );
      expect(loggedIn, isTrue);
      expect(dashboardRequests, 0);
      await controller.fetchResidentDashboard();
      expect(dashboardRequests, 0);
      expect(controller.activeUnitIsHistorical, isTrue);
      expect(controller.activeUnit.displayLabel, 'A Blok D:2');
      expect(controller.primaryDues.totalAmount, Decimal.parse('3122.50'));

      statementStatus = 503;
      await controller.fetchResidentHistoricalDashboard();
      expect(controller.activeUnit.id, '2');
      expect(controller.primaryDues.totalAmount, Decimal.parse('3122.50'));
      statementStatus = 200;
      await controller.fetchResidentDashboard(null, true);
      expect(dashboardRequests, 1);
      expect(controller.activeUnit.id, '2');
      expect(controller.primaryDues.totalAmount, Decimal.parse('3122.50'));

      await tester.pumpWidget(
        MaterialApp(home: DashboardScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      // B1-1: Real debt is shown; never zero balance or "no active debt".
      expect(find.text('₺3.122,50'), findsWidgets);
      expect(find.text('Aktif Aidat Borcu Bulunmuyor'), findsNothing);
      expect(find.text('Avans Yükle'), findsNothing);
      expect(find.text('₺0,00'), findsNothing);

      // B1-3: No Blok D:0 anywhere on home, receipts, or statement headers.
      expect(find.textContaining('D:0'), findsNothing);
      expect(find.text('A Blok D:2'), findsWidgets);

      // Open Makbuzlar via Tümü -> no D:0 in header.
      await tester.ensureVisible(find.text('Tümü'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tümü'));
      await tester.pumpAndSettle();
      expect(find.text('Makbuzlar'), findsOneWidget);
      expect(find.textContaining('D:0'), findsNothing);
      await tester.tap(find.text('Kapat'));
      await tester.pumpAndSettle();

      // Open Hesap Ekstresi -> no D:0 in header.
      await tester.ensureVisible(find.text('Hesap Ekstresi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hesap Ekstresi'));
      await tester.pumpAndSettle();
      expect(find.textContaining('D:0'), findsNothing);
      expect(find.text('Virman talepleri yüklenemedi.'), findsNothing);
      expect(find.textContaining('₺3.122,50'), findsWidgets);
    },
  );

  testWidgets(
    'moved-out tenant can pay own open debt from Hesap Ekstresi without autopay or Blok D:0',
    (tester) async {
      final phase3 = _FakePhase3();
      final statement = _formerDebtStatement();
      RepositoryRegistry.register(
        person: () => throw UnimplementedError(),
        personDirectory: () => throw UnimplementedError(),
        paymentsPhase2: () => _FakePhase2(statement),
        paymentsPhase3: () => phase3,
        payments: () => throw UnimplementedError(),
        authSecurity: () => throw UnimplementedError(),
        capitalProjects: () => throw UnimplementedError(),
        reconciliation: () => throw UnimplementedError(),
        residents: () => throw UnimplementedError(),
        pastUnits: _FakePastUnits.new,
      );
      addTearDown(resetDataRepositoriesForTest);

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentStatementPage(
            unitId: '2',
            subtitle: 'Sitemiz • Blok D:0',
            historyOnly: true,
            repository: _FakePhase2(statement),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('D:0'), findsNothing);
      expect(find.text('A Blok D:2'), findsWidgets);
      expect(find.byType(StatementSelfService), findsOneWidget);
      expect(find.byKey(const Key('designate_save_card')), findsNothing);
      expect(find.byKey(const Key('open_autopay')), findsNothing);
      expect(find.text('Virman talepleri yüklenemedi.'), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('designate_due-oct')));
      await tester.tap(find.byKey(const Key('designate_due-oct')));
      await tester.pumpAndSettle();

      expect(find.text('Seçilenleri öde · ₺1.600,00'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('designate_pay')));
      await tester.tap(find.byKey(const Key('designate_pay')));
      await tester.pumpAndSettle();

      expect(phase3.paidUnitId, '2');
      expect(phase3.paidAmount, Decimal.parse('1600.00'));
      expect(phase3.paidDueIds, ['due-oct']);
    },
  );

  testWidgets(
    'live 404 without statement history clears placeholder Blok D:0 unit',
    (tester) async {
      final previousTransport = ApiClient.transport;
      addTearDown(() {
        ApiClient.transport = previousTransport;
        ApiClient.clearSession();
      });
      ApiClient.transport = MockClient((request) async {
        return http.Response(
          jsonEncode({'error': {'code': 'NOT_FOUND', 'message': 'Resource not found'}}),
          404,
          headers: {'content-type': 'application/json'},
        );
      });

      final controller = DashboardController(startAuthenticated: false);
      addTearDown(controller.dispose);
      controller.setActiveUnitForTesting(
        ApartmentUnit.empty.copyWith(id: '2', siteName: 'Güneş Sitesi'),
      );

      await controller.fetchResidentDashboard('2');

      expect(controller.activeUnit.id, isEmpty);
      expect(controller.duesList, isEmpty);
      expect(controller.activeUnitIsHistorical, isFalse);
      expect(controller.residentDashboardLoad.isAnswered('2'), isTrue);
    },
  );

  testWidgets(
    'test mode 400 on dashboard preserves loaded active unit and dues',
    (tester) async {
      final previousTransport = ApiClient.transport;
      addTearDown(() {
        ApiClient.transport = previousTransport;
        ApiClient.clearSession();
      });
      ApiClient.transport = MockClient(
        (_) async => http.Response('{"error":"bad request"}', 400),
      );

      final controller = DashboardController(
        startAuthenticated: true,
        isTestMode: true,
      );
      addTearDown(controller.dispose);
      controller.setActiveUnitForTesting(
        const ApartmentUnit(
          id: 'd-14',
          siteId: 'site-1',
          siteName: 'Begonya Sitesi',
          block: 'A',
          unitNo: 14,
          floor: 4,
          landShare: 24,
          ownerName: 'Ahmet Yılmaz',
          tenantName: '',
        ),
      );
      controller.setDuesForTesting([
        DuesLiability(
          id: 'due-1',
          unitId: 'd-14',
          period: 'Eylül 2026',
          principalAmount: Decimal.parse('1400.00'),
          delayPenalty: Decimal.zero,
          totalAmount: Decimal.parse('1400.00'),
          dueDate: DateTime(2026, 9, 15),
          status: DebtStatus.pending,
        ),
      ]);

      await controller.fetchResidentDashboard('d-14');

      expect(controller.activeUnit.id, 'd-14');
      expect(controller.activeUnit.displayLabel, 'A Blok D:14');
      expect(controller.duesList, hasLength(1));
      expect(controller.primaryDues.totalAmount, Decimal.parse('1400.00'));
    },
  );

  // covers: SC-01-05-06
  test('a capital installment keeps its project title in the ledger', () {
    final load = ResidentDashboardLoad();
    final statement = ResidentStatement.fromJson({
      'unit_id': '7',
      'unit_label': 'A Blok D:7',
      'as_of': '2026-12-29',
      'debtors': [
        {
          'debtor_type': 'OWNER',
          'name': 'Ayşe Yılmaz',
          'total_outstanding': '1000.00',
          'advance_balance': '0.00',
          'open_items': [
            {
              'due_id': 'cap-1',
              'period': 'Exterior Facade Insulation: Taksit 1/3',
              'expense_type': 'CAPITAL_DUES',
              'due_date': '2026-12-01',
              'days_overdue': 0,
              'principal_outstanding': '1000.00',
              'penalty_outstanding': '0.00',
              'total_outstanding': '1000.00',
              'operating_budget_id': null,
              'limitation_warning': false,
            },
          ],
        },
      ],
      'receipts': <dynamic>[],
    });
    final fallback = load.buildHistoricalFallback(
      ApartmentUnit.empty,
      statement,
    );
    expect(fallback, isNotNull);
    expect(
      fallback!.transactions.single.title,
      'Exterior Facade Insulation: Taksit 1/3',
    );
  });

  test(
    'buildHistoricalFallback prefers structured block and unit_number over unit_label',
    () {
      final load = ResidentDashboardLoad();
      final structured = ResidentStatement.fromJson({
        'unit_id': '7',
        'unit_label': 'Custom Display Label',
        'block': 'B Blok',
        'unit_number': 7,
        'as_of': '2026-12-29',
        'debtors': [
          {
            'debtor_type': 'TENANT',
            'name': 'Selin Demir',
            'current_due': '0.00',
            'overdue_1_30_days': '0.00',
            'overdue_31_60_days': '0.00',
            'overdue_61_90_days': '0.00',
            'overdue_90_plus_days': '0.00',
            'principal_outstanding': '100.00',
            'penalty_outstanding': '0.00',
            'total_outstanding': '100.00',
            'advance_balance': '0.00',
            'open_items': <dynamic>[],
          },
        ],
        'receipts': <dynamic>[],
      });

      final fb = load.buildHistoricalFallback(ApartmentUnit.empty, structured);

      expect(fb, isNotNull);
      expect(fb!.unit.block, 'B Blok');
      expect(fb.unit.unitNo, 7);
      expect(fb.unit.displayLabel, 'B Blok D:7');
    },
  );

  test(
    'fetchHistoricalFallback logs a warning without PII on parse failure',
    () async {
      AppLogger.reset();
      AppLogger.minLevel = LogLevel.warning;
      final load = ResidentDashboardLoad();
      const currentUnit = ApartmentUnit(
        id: '2',
        siteId: '1',
        siteName: 'Güneş Sitesi',
        block: '',
        unitNo: 0,
        floor: 0,
        landShare: 1,
        ownerName: 'Selin Demir',
        tenantName: '',
      );

      final result = await load.fetchHistoricalFallback(
        currentUnit,
        (_) async => {'debtors': 'not-a-list', 'email': 'selin@example.com'},
      );

      expect(result, isNull);
      final warnings = AppLogger.inMemory.history
          .where((r) => r.level == LogLevel.warning)
          .toList();
      expect(warnings, hasLength(1));
      expect(warnings.single.tag, 'ResidentDashboard');
      expect(warnings.single.message, isNot(contains('selin@example.com')));
      expect(warnings.single.context?['unit_id'], '2');
      expect(warnings.single.context?['error_type'], isNotNull);
    },
  );

  testWidgets(
    '4xx dashboard response for non-active unit marks that unit answered without clearing active unit',
    (tester) async {
      final previousTransport = ApiClient.transport;
      addTearDown(() {
        ApiClient.transport = previousTransport;
        ApiClient.clearSession();
      });
      ApiClient.transport = MockClient(
        (_) async => http.Response('{"error":"not found"}', 404),
      );

      final controller = DashboardController(startAuthenticated: false);
      addTearDown(controller.dispose);
      controller.setActiveUnitForTesting(
        const ApartmentUnit(
          id: 'active-1',
          siteId: 'site-1',
          siteName: 'Güneş Sitesi',
          block: 'A',
          unitNo: 1,
          floor: 1,
          landShare: 10,
          ownerName: 'Active Owner',
          tenantName: '',
        ),
      );
      controller.setDuesForTesting([
        DuesLiability(
          id: 'due-active',
          unitId: 'active-1',
          period: 'Ekim 2026',
          principalAmount: Decimal.parse('500.00'),
          delayPenalty: Decimal.zero,
          totalAmount: Decimal.parse('500.00'),
          dueDate: DateTime(2026, 10, 15),
          status: DebtStatus.pending,
        ),
      ]);

      await controller.fetchResidentDashboard('other-2');

      expect(controller.residentDashboardLoad.isAnswered('other-2'), isTrue);
      expect(controller.activeUnit.id, 'active-1');
      expect(controller.duesList, hasLength(1));
    },
  );
}
