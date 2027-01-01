@Tags(['ui'])
library;

import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse_data/data/repositories/api_payments_phase3_repository.dart';
import 'package:sitepulse_data/data/services/payments_phase3_api.dart';
import 'package:sitepulse/ui/features/payments/widgets/collections_workspace_panel.dart';
import 'package:sitepulse/ui/components/dues_management_view.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/ui/payments/finance_hub_page.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse/ui/payments/resident_self_service.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'test_fixtures.dart';

class _TrackingPaymentsRepository extends ApiPaymentsPhase3Repository {
  bool sawStepUpFailure = false;

  @override
  Future<void> decideAdjustment(int id, bool approve, {String? note}) async {
    try {
      await super.decideAdjustment(id, approve, note: note);
    } on ApiFailure catch (error) {
      sawStepUpFailure = error.code == 'STEP_UP_REQUIRED';
      rethrow;
    }
  }
}

Decimal d(String s) => Decimal.parse(s);

class _OneDebtorAgingController extends DashboardController {
  _OneDebtorAgingController() : super(startAuthenticated: true) {
    loadTestFixtures();
    switchSessionRole(UserRole.siteManager);
  }

  @override
  bool get isDebtAgingLoading => false;

  @override
  String? get debtAgingError => null;

  @override
  DebtAgingReportDto? get debtAgingReport => DebtAgingReportDto(
    asOfDate: DateTime(2026, 12, 6),
    totalCurrent: Decimal.zero,
    total1to30Days: d('100.00'),
    total31to60Days: Decimal.zero,
    total60PlusDays: Decimal.zero,
    totalPenalty: Decimal.zero,
    grandTotal: d('100.00'),
    brackets: [
      DebtAgingBracketDto(
        unitId: '15',
        unitLabel: 'A Blok D:15',
        residentName: 'Zeynep Kaya',
        debtorType: 'TENANT',
        currentDue: Decimal.zero,
        overdue1to30Days: d('100.00'),
        overdue31to60Days: Decimal.zero,
        overdue60PlusDays: Decimal.zero,
        accruedDelayPenalty: Decimal.zero,
        totalOutstanding: d('100.00'),
      ),
    ],
  );
}

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(json.encode(body)), status, headers: {'content-type': 'application/json'});

Widget _app(Widget child) => MaterialApp(theme: AppTheme.light(), home: Scaffold(body: SingleChildScrollView(child: child)));


Map<String, dynamic> _statementSectionsFixture() {
  final formerItem = {
    'due_id': '11',
    'period': 'Eylül 2026',
    'expense_type': 'OPERATIONAL_DUES',
    'due_date': '2026-09-15',
    'days_overdue': 54,
    'principal_outstanding': '75.20',
    'penalty_outstanding': '4.80',
    'total_outstanding': '80.00',
    'limitation_warning': false,
  };
  final sharedItem = {
    'due_id': '9',
    'period': 'Ekim 2026',
    'expense_type': 'OPERATIONAL_DUES',
    'due_date': '2026-10-15',
    'days_overdue': 24,
    'principal_outstanding': '150.00',
    'penalty_outstanding': '0.00',
    'total_outstanding': '150.00',
    'limitation_warning': false,
  };
  final emptyBuckets = {
    'current_due': '0.00',
    'overdue_1_30_days': '0.00',
    'overdue_31_60_days': '0.00',
    'overdue_61_90_days': '0.00',
    'overdue_90_plus_days': '0.00',
  };
  final formerHolder = {
    'debtor_type': 'TENANT',
    'name': 'Meral Kaya',
    'liable_person_id': 21,
    'is_former': true,
    ...emptyBuckets,
    'overdue_31_60_days': '80.00',
    'principal_outstanding': '75.20',
    'penalty_outstanding': '4.80',
    'total_outstanding': '80.00',
    'advance_balance': '0.00',
    'held_advance_balance': '425.75',
    'open_items': [formerItem],
    'jointly_liable_total': '0.00',
    'jointly_liable_open_items': <Object?>[],
  };
  final currentTenant = {
    'debtor_type': 'TENANT',
    'name': 'Ahmet Yılmaz',
    'liable_person_id': 22,
    ...emptyBuckets,
    'overdue_1_30_days': '150.00',
    'principal_outstanding': '150.00',
    'penalty_outstanding': '0.00',
    'total_outstanding': '150.00',
    'advance_balance': '0.00',
    'open_items': [sharedItem],
    'jointly_liable_total': '0.00',
    'jointly_liable_open_items': <Object?>[],
  };
  final samePersonOwner = {
    'debtor_type': 'OWNER',
    'name': 'Ahmet Yılmaz',
    'liable_person_id': 22,
    ...emptyBuckets,
    'principal_outstanding': '0.00',
    'penalty_outstanding': '0.00',
    'total_outstanding': '0.00',
    'advance_balance': '0.00',
    'open_items': <Object?>[],
    'jointly_liable_total': '150.00',
    'jointly_liable_open_items': [sharedItem],
  };
  return {
    'unit_id': '14',
    'unit_label': 'A Blok D:14',
    'as_of': '2026-11-08',
    'debtors': [formerHolder, currentTenant, samePersonOwner],
    'receipts': <Object?>[],
  };
}

Future<void> _pumpStatementSections(WidgetTester tester) async {
  ApiClient.transport = MockClient((request) async {
    if (request.url.path.endsWith('/disputes')) return _json(<Object>[]);
    expect(request.url.path, '/api/v1/residents/14/statement');
    return _json(_statementSectionsFixture());
  });
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: const ResidentStatementPage(unitId: '14', subtitle: 'A Blok D:14'),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  late http.Client previous;
  setUp(() => previous = ApiClient.transport);
  tearDown(() => ApiClient.transport = previous);

  group('SPEC-009 models', () {
    test('the auditor role is recognised; unknown roles still fail', () {
      expect(UserRole.fromApi('AUDITOR'), UserRole.auditor);
      expect(() => UserRole.fromApi('ROOT'), throwsFormatException);
    });

    test('expense, case and plan views read the flattened backend JSON with Decimal money', () {
      final e = ExpenseItem.fromJson({
        'id': 7, 'vendor_name': 'Temiz A.Ş.', 'invoice_number': 'F-1', 'invoice_date': '2026-11-01',
        'category': 'CLEANING', 'total_amount': '1200.50', 'open_amount': '200.50', 'status': 'PENDING_APPROVAL', 'needs_auditor': true,
      });
      expect(e.total, d('1200.50'));
      expect(e.needsAuditor, isTrue);
      final c = CaseItem.fromJson({
        'id': 3, 'unit_label': 'A Blok D:14', 'debtor_type': 'OWNER', 'status': 'NOTICE_SENT', 'outstanding': '1800.00',
        'evidence_ready': false, 'kmk25_threshold_reached': false, 'limitation_warnings': [{'due_id': '1'}],
      });
      expect(c.nextStatus, 'MEDIATION');
      expect(c.limitationWarnings, 1);
      final p = PlanItem.fromJson({
        'id': 2, 'unit_label': 'A Blok D:14', 'status': 'ACTIVE', 'total_amount': '900.00', 'paid': '300.00',
        'installments': [
          {'seq': 1, 'due_date': '2026-12-01', 'amount': '300.00', 'covered': '300.00', 'status': 'PAID'},
        ],
      });
      expect(p.installments.single.covered, d('300.00'));
    });

    test('the privacy status lists consents per channel', () {
      // covers: SC-11-02-04
      final s = PrivacyStatus.fromJson({
        'current_notice': {'title': 'Aydınlatma', 'body': 'Metin', 'version': 2},
        'acknowledged': false,
        'consents': [
          {'channel': 'SMS', 'granted': false},
          {'channel': 'EMAIL', 'granted': true},
        ],
      });
      expect(s.noticeVersion, 2);
      expect(s.consents.firstWhere((c) => c.channel == 'SMS').granted, isFalse);
    });

    test('exit settlement response keeps beneficiary and decimal amount', () {
      final settlement = AdvanceExitSettlement.fromJson({
        'id': 8,
        'site_id': 'site-1',
        'unit_id': 'd-14',
        'kind': 'PAYOUT',
        'source_debtor': 'TENANT',
        'amount': '250.75',
        'beneficiary_name': 'Zeynep Kaya',
        'beneficiary_person_id': '42',
        'requested_by': 'user:manager-1',
        'status': 'PENDING',
        'created_at': '2026-11-18T10:00:00Z',
      });
      expect(settlement.amount, d('250.75'));
      expect(settlement.beneficiaryName, 'Zeynep Kaya');
      expect(settlement.beneficiaryPersonId, '42');
      expect(settlement.selfApproved, isFalse);
      expect(settlement.callerCanApprove, isTrue);

      final selfApproved = AdvanceExitSettlement.fromJson({
        'id': 9,
        'site_id': 'site-1',
        'unit_id': 'd-14',
        'kind': 'PAYOUT',
        'source_debtor': 'TENANT',
        'amount': '377.50',
        'beneficiary_name': 'Zeynep Kaya',
        'requested_by': 'user:1 <solo@site.test>',
        'status': 'APPROVED',
        'self_approved': true,
        'caller_can_approve': false,
      });
      expect(selfApproved.selfApproved, isTrue);
      expect(selfApproved.callerCanApprove, isFalse);
    });

    test('the designated amount is the sum of the selected items only', () {
      // covers: SC-11-05-04
      StatementOpenItem item(String id, String amount) => StatementOpenItem.fromJson({
            'due_id': id, 'period': id, 'expense_type': 'OPERATIONAL_DUES', 'due_date': '2026-10-15', 'days_overdue': 5,
            'principal_outstanding': amount, 'penalty_outstanding': '0', 'total_outstanding': amount, 'limitation_warning': false,
          });
      final items = [item('a', '100.10'), item('b', '50.05'), item('c', '7.00')];
      expect(designatedTotal(items, {'a', 'c'}), d('107.10'));
      expect(designatedTotal(items, {}), Decimal.zero);
    });
  });

  test('collection reads of one period share the running request', () async {
    var requests = 0;
    final release = Completer<void>();
    ApiClient.transport = MockClient((request) async {
      requests++;
      await release.future;
      return http.Response('{}', 500);
    });

    final first = PaymentsPhase3Api.billingPeriodCollectionOrNull('p1');
    final second = PaymentsPhase3Api.billingPeriodCollectionOrNull('p1');
    expect(identical(first, second), isTrue);

    PaymentsPhase3Api.forgetCollectionRequests();
    final afterChange = PaymentsPhase3Api.billingPeriodCollectionOrNull('p1');
    expect(identical(first, afterChange), isFalse);

    release.complete();
    await Future.wait([first, second, afterChange]);
    expect(requests, 2);

    await PaymentsPhase3Api.billingPeriodCollectionOrNull('p1');
    expect(requests, 3);
  });

  test('advance exit settlement request sends the named beneficiary and debtor disposition', () async {
    Map<String, dynamic>? sent;
    String? path;
    ApiClient.transport = MockClient((request) async {
      path = request.url.path;
      sent = json.decode(request.body) as Map<String, dynamic>;
      return _json({
        'id': 8,
        'site_id': 'site-1',
        'unit_id': 'd-14',
        'kind': 'TRANSFER',
        'source_debtor': 'TENANT',
        'target_debtor': 'OWNER',
        'amount': '250.75',
        'beneficiary_name': 'Zeynep Kaya',
        'beneficiary_person_id': '42',
        'requested_by': 'user:manager-1',
        'status': 'PENDING',
        'created_at': '2026-11-18T10:00:00Z',
      }, 201);
    });

    final created = await PaymentsPhase3Api.createAdvanceExitSettlement(
      'd-14',
      kind: 'TRANSFER',
      sourceDebtor: 'TENANT',
      requestKey: 'exit-try-1',
      targetDebtor: 'OWNER',
      amount: d('250.75'),
      beneficiaryName: 'Zeynep Kaya',
      beneficiaryPersonId: '42',
    );

    expect(path, '/api/v1/site-admin/units/d-14/advance-exit-settlements');
    expect(sent, containsPair('beneficiary_name', 'Zeynep Kaya'));
    expect(sent, containsPair('beneficiary_person_id', '42'));
    expect(sent, containsPair('source_debtor', 'TENANT'));
    expect(sent, containsPair('request_key', 'exit-try-1'));
    expect(sent, containsPair('target_debtor', 'OWNER'));
    expect(sent, containsPair('amount', '250.75'));
    expect(created.amount, d('250.75'));
  });

  testWidgets('the text prompt returns the trimmed text and needs the minimum length', (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Builder(builder: (context) => TextButton(
            onPressed: () async => result = await showSpTextPrompt(context: context, title: 'Gerekçe', label: 'Neden', minLength: 5),
            child: const Text('open'),
          )),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final submit = find.byKey(const Key(spPromptSubmitKey));
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.enterText(find.byKey(const Key(spPromptFieldKey)), '  yanlış tutar  ');
    await tester.pump();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(result, 'yanlış tutar');
  });

  testWidgets('the finance hub lists expenses and hides changes in the auditor view', (tester) async {
    ApiClient.transport = MockClient((request) async {
      if (request.url.path == '/api/v1/accounting/expenses') {
        return _json([
          {
            'id': 1, 'vendor_name': 'Temiz A.Ş.', 'invoice_number': 'F-1', 'invoice_date': '2026-11-01', 'category': 'CLEANING',
            'total_amount': '1000.00', 'open_amount': '1000.00', 'status': 'APPROVED', 'needs_auditor': false,
          },
        ]);
      }
      return _json([]);
    });
    await tester.pumpWidget(_app(const FinanceHubView()));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expense_pay_1')), findsOneWidget);
    expect(find.byKey(const Key('finance_tab_requests')), findsOneWidget);
    expect(find.byKey(const Key('finance_tab_operations')), findsOneWidget);

    await tester.pumpWidget(_app(const FinanceHubView(readOnly: true)));
    await tester.pumpAndSettle();
    expect(find.text('Temiz A.Ş. · F-1'), findsOneWidget);
    expect(find.byKey(const Key('expense_pay_1')), findsNothing);
    expect(find.byKey(const Key('finance_tab_requests')), findsOneWidget);
    expect(find.byKey(const Key('finance_tab_operations')), findsNothing);
  });

  testWidgets('the auditor view offers approval only where the server accepts it', (tester) async {
    // covers: SC-11-07-09
    Map<String, Object> invoice(int id, bool auditorMayApprove) => {
          'id': id, 'vendor_name': 'Temiz A.Ş.', 'invoice_number': 'F-$id', 'invoice_date': '2026-11-01', 'category': 'CLEANING',
          'total_amount': '400.00', 'open_amount': '400.00', 'status': 'PENDING_APPROVAL', 'needs_auditor': false,
          'auditor_may_approve': auditorMayApprove,
        };
    ApiClient.transport = MockClient((request) async {
      if (request.url.path == '/api/v1/accounting/expenses') {
        return _json([invoice(1, false), invoice(2, true), invoice(3, true)..remove('auditor_may_approve')]);
      }
      return _json([]);
    });
    await tester.pumpWidget(_app(const FinanceHubView(readOnly: true)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expense_approve_1')), findsNothing);
    expect(find.byKey(const Key('expense_approve_2')), findsOneWidget);
    expect(find.byKey(const Key('expense_approve_3')), findsNothing);
  });

  testWidgets('when a reopen approval is refused with RC-7 then the hub says '
      'where to request the months together', (tester) async {
    ApiClient.transport = MockClient((request) async {
      final path = request.url.path;
      if (request.method != 'GET') {
        return http.Response(
          jsonEncode({
            'error': {'code': 'CONFLICT', 'message': 'RC-7: Reopen later billing periods first'},
          }),
          409,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path.contains('reopen')) {
        return _json([
          {
            'id': 'r1', 'period_id': 'p1', 'period_name': 'Eylül 2026', 'requested_by': 'Ayşe',
            'reason': 'Hatalı tahakkuk yeniden düzeltilecek', 'status': 'PENDING',
          },
        ]);
      }
      return _json([]);
    });
    await tester.pumpWidget(_app(const FinanceHubView()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('finance_tab_requests')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reopen_approve_r1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reopen_confirm_r1')));
    await tester.pumpAndSettle();

    expect(find.textContaining('aidat dönemleri tablosundan birlikte isteyin'), findsOneWidget);
  });

  test('only a sent reminder is reported as already sent', () async {
    // covers: SC-11-15-11
    Future<String> remind(String status) {
      ApiClient.transport = MockClient(
        (_) async => _json({'status': status, 'already_sent': true}),
      );
      return ApiPaymentsPhase3Repository().sendCollectionReminder('15', debtorType: 'TENANT');
    }

    expect(await remind('SENT'), 'ALREADY_SENT');
    expect(await remind('BLOCKED'), 'BLOCKED');

    ApiClient.transport = MockClient(
      (_) async => _json({'status': 'SENT', 'already_sent': false, 'failed_recipients': 1}),
    );
    expect(
      await ApiPaymentsPhase3Repository().sendCollectionReminder('15', debtorType: 'TENANT'),
      'PARTIAL',
    );
  });

  testWidgets('a reminder from the aging list updates the debtor card, a repeat says nothing went out', (tester) async {
    // covers: SC-11-15-11, SC-11-15-12, SC-11-15-13
    await tester.binding.setSurfaceSize(const Size(1280, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var reminders = 0;
    ApiClient.transport = MockClient((request) async {
      if (request.url.path == '/api/v1/collections/reminders') {
        reminders++;
        return _json({'status': 'SENT', 'already_sent': reminders > 1});
      }
      if (request.url.path != '/api/v1/collections/workspace') return _json([]);
      return _json({
        'as_of_date': '2026-12-06',
        'total_outstanding': '100.00',
        'rows': [
          {
            'unit_id': '15', 'debtor_type': 'TENANT', 'unit_label': 'A Blok D:15',
            'block_id': 'A', 'block_label': 'A Blok', 'resident_name': 'Zeynep Kaya',
            'periods': [{'period': 'Kasım 2026', 'outstanding': '100.00'}],
            'bucket': '1_30', 'oldest_days_overdue': 12,
            'principal_outstanding': '100.00', 'accrued_penalty': '0.00', 'total_outstanding': '100.00',
            'overdue_outstanding': '100.00', 'plan_outstanding': '100.00',
            'last_reminder_on': reminders > 0 ? '2026-12-06' : null,
            'promise': null, 'plan_id': null, 'case_id': null, 'case_status': null,
          },
        ],
      });
    });
    await tester.pumpWidget(_app(DuesManagementView(controller: _OneDebtorAgingController())));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('segment_tab_2')));
    await tester.tap(find.byKey(const Key('segment_tab_2')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Son hatırlatma: yok'), findsOneWidget);

    Future<void> remind() async {
      await tester.ensureVisible(find.byKey(const Key('btn_remind_15')));
      await tester.tap(find.byKey(const Key('btn_remind_15')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_remind')));
      await tester.pumpAndSettle();
    }

    await remind();
    expect(find.textContaining('Son hatırlatma: 06.12.2026'), findsOneWidget);

    await remind();
    expect(find.textContaining('Bugün zaten hatırlatma gönderildi'), findsOneWidget);
  });

  testWidgets('the collections workspace lists debtors and offers the four actions', (tester) async {
    // covers: SC-11-15-05, SC-11-15-13
    // covers: SC-09-03-09
    final requests = <Uri>[];
    ApiClient.transport = MockClient((request) async {
      requests.add(request.url);
      expect(request.url.path, '/api/v1/collections/workspace');
      return _json({
        'as_of_date': '2026-12-06',
        'total_outstanding': '4200.00',
        'rows': [
          {
            'unit_id': '7', 'unit_label': 'A Blok D:7', 'block_id': 'A', 'block_label': 'A Blok',
            'debtor_type': 'OWNER', 'resident_name': 'Ayşe Kaya',
            'periods': [
              {'period': 'Ekim 2026', 'outstanding': '1500.00'},
              {'period': 'Kasım 2026', 'outstanding': '1500.00'},
            ],
            'bucket': '31_60', 'oldest_days_overdue': 45,
            'principal_outstanding': '3000.00', 'accrued_penalty': '120.00', 'total_outstanding': '3120.00',
            'overdue_outstanding': '3120.00', 'plan_outstanding': '3000.00',
            'last_reminder_on': '2026-12-01',
            'promise': {'id': 1, 'debtor_type': 'TENANT', 'promised_amount': '50.00', 'promised_on': '2026-12-15'}, 'plan_id': null, 'case_id': null, 'case_status': null,
          },
          {
            'unit_id': '9', 'unit_label': 'B Blok D:9', 'block_id': 'B', 'block_label': 'B Blok',
            'debtor_type': 'TENANT', 'resident_name': 'Mehmet Demir',
            'periods': [
              {'period': 'Kasım 2026', 'period_status': 'CLOSED', 'outstanding': '1080.00'},
            ],
            'bucket': '60_plus', 'oldest_days_overdue': 70,
            'principal_outstanding': '1000.00', 'accrued_penalty': '80.00', 'total_outstanding': '1080.00',
            'overdue_outstanding': '1080.00', 'plan_outstanding': '1000.00',
            'last_reminder_on': null, 'promise': null, 'plan_id': 3, 'plan_status': 'PENDING', 'case_id': 5, 'case_status': 'NOTICE_SENT',
          },
        ],
      });
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CollectionsWorkspacePanel(repository: ApiPaymentsPhase3Repository()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Son hatırlatma: 01.12.2026'), findsOneWidget);
    expect(find.textContaining('Ödeme sözü: ₺50,00 · 15.12.2026'), findsOneWidget);
    expect(
      find.text('Kasım 2026 · Ay kapalı — kalan borç ₺1.080,00'),
      findsOneWidget,
    );
    expect(find.text('Plan onay bekliyor'), findsOneWidget);

    expect(find.byKey(const Key('collections_row_7_owner')), findsOneWidget);
    expect(find.byKey(const Key('collections_row_9_tenant')), findsOneWidget);
    expect(find.textContaining('2 borçlu'), findsOneWidget);
    for (final action in ['remind', 'promise', 'plan', 'legal']) {
      expect(find.byKey(Key('btn_collections_${action}_7_owner')), findsOneWidget);
    }
    // A unit that already has a plan or a case cannot get a second one.
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('btn_collections_plan_9_tenant'))).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('btn_collections_legal_9_tenant'))).onPressed, isNotNull);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('btn_collections_plan_7_owner'))).onPressed, isNotNull);

    // A bucket filter reloads the list with that bucket.
    await tester.tap(find.byKey(const Key('collections_bucket_60_plus')));
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['bucket'], '60_plus');
  });

  testWidgets('tenant collection actions keep the debtor, amount and legal route', (tester) async {
    // covers: SC-11-15-06, SC-11-15-08
    final actions = <String, Map<String, dynamic>>{};
    final workspaceResponse = {
      'as_of_date': '2026-12-06', 'total_outstanding': '1050.00',
      'rows': [
        {
          'unit_id': '15', 'debtor_type': 'TENANT', 'unit_label': 'A Blok D:15',
          'block_id': 'A', 'block_label': 'A Blok', 'resident_name': 'Zeynep Kaya',
          'periods': [{'period': 'Kasım 2026', 'outstanding': '1000.00'}],
          'bucket': '1_30', 'oldest_days_overdue': 12,
          'principal_outstanding': '1000.00', 'accrued_penalty': '50.00', 'total_outstanding': '1050.00',
          'overdue_outstanding': '100.00', 'plan_outstanding': '1000.00',
          'last_reminder_on': null, 'promise': null, 'plan_id': null, 'case_id': null, 'case_status': null,
        },
      ],
    };
    ApiClient.transport = MockClient((request) async {
      if (request.method == 'GET') {
        if (request.url.path == '/api/v1/collections/workspace') {
          return _json(workspaceResponse);
        }
        if (request.url.path == '/api/v1/payment-plans/approvers') {
          return _json([
            {
              'id': 'usr-site-manager-2',
              'full_name': 'Ayşe Yılmaz',
              'role': 'SITE_MANAGER',
            },
          ]);
        }
        return _json([]);
      }
      actions[request.url.path] = jsonDecode(request.body) as Map<String, dynamic>;
      return _json({}, 201);
    });
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Builder(builder: (context) => Scaffold(body: SingleChildScrollView(
        child: CollectionsWorkspacePanel(
          repository: ApiPaymentsPhase3Repository(),
          onLegalCaseSelected: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => FinanceHubPage(
              siteName: 'A Blok',
              repository: ApiPaymentsPhase3Repository(),
              initialSection: FinanceSection.collections,
            ),
          )),
        ),
      ))),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn_collections_plan_15_tenant')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Zeynep Kaya (Kiracı)'), findsOneWidget);
    expect(find.textContaining(formatTry(d('1000.00'))), findsOneWidget);
    // #1853: no typed approver; the plan waits for a second person.
    expect(find.byKey(const Key('field_plan_approver')), findsNothing);
    expect(tester.widget<FilledButton>(find.byKey(const Key('btn_plan_submit'))).onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('btn_plan_submit')));
    await tester.pumpAndSettle();
    expect(actions['/api/v1/payment-plans']?['debtor_type'], 'TENANT');
    expect(actions['/api/v1/payment-plans']?.containsKey('approved_by'), isFalse);

    await tester.tap(find.byKey(const Key('btn_collections_remind_15_tenant')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Zeynep Kaya (Kiracı)'), findsOneWidget);
    expect(find.textContaining(formatTry(d('100.00'))), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn_confirm_ok')));
    await tester.pumpAndSettle();
    expect(actions['/api/v1/collections/reminders']?['debtor_type'], 'TENANT');

    await tester.tap(find.byKey(const Key('btn_collections_legal_15_tenant')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Zeynep Kaya (Kiracı)'), findsOneWidget);
    expect(find.textContaining(formatTry(d('100.00'))), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn_confirm_ok')));
    await tester.pumpAndSettle();
    expect(actions['/api/v1/collections/cases']?['debtor_type'], 'TENANT');
    expect(find.text('Takip dosyaları'), findsOneWidget);
  });

  testWidgets('payment plan explains missing approver on single-manager site', (tester) async {
    final workspaceResponse = {
      'as_of_date': '2026-12-06',
      'total_outstanding': '1000.00',
      'rows': [
        {
          'unit_id': '2',
          'debtor_type': 'OWNER',
          'unit_label': 'A Blok D:2',
          'block_id': 'A',
          'block_label': 'A Blok',
          'resident_name': 'Mehmet Demir',
          'periods': [
            {'period': 'Kasım 2026', 'outstanding': '1000.00'},
          ],
          'bucket': '1_30',
          'oldest_days_overdue': 12,
          'principal_outstanding': '1000.00',
          'accrued_penalty': '0.00',
          'total_outstanding': '1000.00',
          'overdue_outstanding': '1000.00',
          'plan_outstanding': '1000.00',
          'last_reminder_on': null,
          'promise': null,
          'plan_id': null,
          'case_id': null,
          'case_status': null,
        },
      ],
    };
    ApiClient.transport = MockClient((request) async {
      if (request.url.path == '/api/v1/collections/workspace') {
        return _json(workspaceResponse);
      }
      if (request.url.path == '/api/v1/payment-plans/approvers') {
        return _json([]);
      }
      return _json([]);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CollectionsWorkspacePanel(
              repository: ApiPaymentsPhase3Repository(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn_collections_plan_2_owner')));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Bu sitede sizden farklı bir site yöneticisi veya denetçi'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('field_plan_approver')), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('btn_plan_submit')))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('payment plan keeps form open and shows inline error on submit failure', (tester) async {
    final workspaceResponse = {
      'as_of_date': '2026-12-06',
      'total_outstanding': '1000.00',
      'rows': [
        {
          'unit_id': '2',
          'debtor_type': 'OWNER',
          'unit_label': 'A Blok D:2',
          'block_id': 'A',
          'block_label': 'A Blok',
          'resident_name': 'Mehmet Demir',
          'periods': [
            {'period': 'Kasım 2026', 'outstanding': '1000.00'},
          ],
          'bucket': '1_30',
          'oldest_days_overdue': 12,
          'principal_outstanding': '1000.00',
          'accrued_penalty': '0.00',
          'total_outstanding': '1000.00',
          'overdue_outstanding': '1000.00',
          'plan_outstanding': '1000.00',
          'last_reminder_on': null,
          'promise': null,
          'plan_id': null,
          'case_id': null,
          'case_status': null,
        },
      ],
    };
    ApiClient.transport = MockClient((request) async {
      if (request.method == 'GET') {
        if (request.url.path == '/api/v1/collections/workspace') {
          return _json(workspaceResponse);
        }
        if (request.url.path == '/api/v1/payment-plans/approvers') {
          return _json([
            {
              'id': 'usr-auditor-1',
              'full_name': 'Ali Denetçi',
              'role': 'AUDITOR',
            },
          ]);
        }
        return _json([]);
      }
      return _json({
        'error': 'A plan is approved by a second person (four-eyes)',
      }, 403);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CollectionsWorkspacePanel(
              repository: ApiPaymentsPhase3Repository(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn_collections_plan_2_owner')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn_plan_submit')));
    await tester.pumpAndSettle();

    // Form stays open with the inline error preserved.
    expect(find.byKey(const Key('btn_plan_submit')), findsOneWidget);
    expect(
      find.text('Plan için farklı bir yöneticinin onayı gerekir.'),
      findsOneWidget,
    );
  });

  testWidgets('promise submitted from a debtor row includes that debtor type', (tester) async {
    // covers: SC-11-15-03
    Map<String, dynamic> row(String debtor, String name) => {
      'unit_id': '7', 'debtor_type': debtor, 'unit_label': 'A Blok D:7',
      'block_id': 'A', 'block_label': 'A Blok', 'resident_name': name,
      'periods': [{'period': 'Kasım 2026', 'outstanding': '100.00'}],
      'bucket': '1_30', 'oldest_days_overdue': 12,
      'principal_outstanding': '100.00', 'accrued_penalty': '20.00', 'total_outstanding': '120.00',
      'overdue_outstanding': '120.00', 'plan_outstanding': '100.00', 'last_reminder_on': null, 'promise': null,
      'plan_id': null, 'case_id': null, 'case_status': null,
    };
    Map<String, dynamic>? savedPromise;
    ApiClient.transport = MockClient((request) async {
      if (request.method == 'GET') {
        return _json({
          'as_of_date': '2026-12-06', 'total_outstanding': '240.00',
          'rows': [row('OWNER', 'Ahmet Kaya'), row('TENANT', 'Zeynep Kaya')],
        });
      }
      savedPromise = jsonDecode(request.body) as Map<String, dynamic>;
      return _json({
        'id': 20,
        'debtor_type': savedPromise!['debtor_type'],
        'promised_amount': savedPromise!['promised_amount'],
        'promised_on': savedPromise!['promised_on'],
        'note': null,
      }, 201);
    });
    await tester.pumpWidget(_app(CollectionsWorkspacePanel(repository: ApiPaymentsPhase3Repository())));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('btn_collections_promise_7_tenant')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_collections_promise_7_tenant')));
    await tester.pumpAndSettle();
    expect(find.textContaining('A Blok D:7 · Kiracı'), findsOneWidget);
    expect(
      tester.widget<SpMoneyFormField>(find.byType(SpMoneyFormField)).controller!.text,
      '₺120,00',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Kaydet'));
    await tester.pumpAndSettle();

    expect(savedPromise?['unit_id'], '7');
    expect(savedPromise?['debtor_type'], 'TENANT');
    expect(savedPromise?['promised_amount'], '120.00');
  });

  testWidgets('filter picker dismissal preserves active period and block filters', (tester) async {
    // covers: SC-11-15-09
    final queries = <Map<String, String>>[];
    ApiClient.transport = MockClient((request) async {
      queries.add(Map<String, String>.from(request.url.queryParameters));
      return _json({
        'as_of_date': '2026-12-06',
        'total_outstanding': '100.00',
        'rows': [
          {
            'unit_id': '7', 'debtor_type': 'OWNER', 'unit_label': 'A Blok D:7',
            'block_id': 'A', 'block_label': 'A Blok', 'resident_name': 'Ayşe Kaya',
            'periods': [{'period': 'Ekim 2026', 'outstanding': '100.00'}],
            'bucket': '31_60', 'oldest_days_overdue': 45,
            'principal_outstanding': '100.00', 'accrued_penalty': '0.00', 'total_outstanding': '100.00',
            'overdue_outstanding': '100.00', 'plan_outstanding': '100.00',
            'last_reminder_on': null, 'promise': null, 'plan_id': null, 'case_id': null, 'case_status': null,
          },
        ],
      });
    });
    await tester.pumpWidget(_app(CollectionsWorkspacePanel(
      initialPeriod: 'Ekim 2026',
      repository: ApiPaymentsPhase3Repository(),
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('collections_filter_period')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_page_back')));
    await tester.pumpAndSettle();
    expect(queries, hasLength(1));
    expect(
      find.descendant(
        of: find.byKey(const Key('collections_filter_period')),
        matching: find.text('Ekim 2026'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('collections_filter_period')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tüm dönemler'));
    await tester.pumpAndSettle();
    expect(queries.last, isNot(contains('period')));

    await tester.tap(find.byKey(const Key('collections_filter_block')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A Blok'));
    await tester.pumpAndSettle();
    expect(queries.last['block_id'], 'A');

    final queryCount = queries.length;
    await tester.tap(find.byKey(const Key('collections_filter_block')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_page_back')));
    await tester.pumpAndSettle();
    expect(queries, hasLength(queryCount));
    expect(
      find.descendant(
        of: find.byKey(const Key('collections_filter_block')),
        matching: find.text('A Blok'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('collections_filter_block')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tüm bloklar'));
    await tester.pumpAndSettle();
    expect(queries.last, isNot(contains('block_id')));
  });

  testWidgets('failed filter reload hides stale debtor actions and shows retry', (tester) async {
    // covers: SC-11-15-07
    var calls = 0;
    ApiClient.transport = MockClient((request) async {
      calls++;
      if (calls > 1) throw StateError('filter request failed');
      return _json({
        'as_of_date': '2026-12-06', 'total_outstanding': '100.00',
        'rows': [
          {
            'unit_id': '7', 'debtor_type': 'OWNER', 'unit_label': 'A Blok D:7',
            'block_id': 'A', 'block_label': 'A Blok', 'resident_name': 'Ayşe Kaya',
            'periods': [{'period': 'Ekim 2026', 'outstanding': '100.00'}],
            'bucket': '31_60', 'oldest_days_overdue': 45,
            'principal_outstanding': '100.00', 'accrued_penalty': '0.00', 'total_outstanding': '100.00',
            'overdue_outstanding': '100.00', 'plan_outstanding': '100.00',
            'last_reminder_on': null, 'promise': null, 'plan_id': null, 'case_id': null, 'case_status': null,
          },
        ],
      });
    });
    await tester.pumpWidget(_app(CollectionsWorkspacePanel(repository: ApiPaymentsPhase3Repository())));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('btn_collections_remind_7_owner')), findsOneWidget);

    await tester.tap(find.byKey(const Key('collections_bucket_60_plus')));
    await tester.pumpAndSettle();
    expect(find.text('Tahsilat listesi yüklenemedi'), findsOneWidget);
    expect(find.byKey(const Key('btn_collections_remind_7_owner')), findsNothing);
    expect(find.text('Tekrar Dene'), findsOneWidget);
  });

  // covers: SC-11-15-18
  testWidgets('current-only rows disable overdue actions but keep case management', (tester) async {
    // covers: SC-11-15-10
    ApiClient.transport = MockClient((request) async => _json({
      'as_of_date': '2026-12-06',
      'total_outstanding': '200.00',
      'rows': [
        {
          'unit_id': '21', 'debtor_type': 'TENANT', 'unit_label': 'A Blok D:21',
          'block_id': 'A', 'block_label': 'A Blok', 'resident_name': 'Tenant One',
          'periods': [{'period': 'Kasım 2026', 'outstanding': '100.00'}],
          'bucket': 'current', 'oldest_days_overdue': 0,
          'principal_outstanding': '100.00', 'accrued_penalty': '0.00', 'total_outstanding': '100.00',
          'overdue_outstanding': '0.00', 'plan_outstanding': '100.00',
          'last_reminder_on': null, 'promise': null, 'plan_id': null, 'case_id': null, 'case_status': null,
        },
        {
          'unit_id': '22', 'debtor_type': 'TENANT', 'unit_label': 'A Blok D:22',
          'block_id': 'A', 'block_label': 'A Blok', 'resident_name': 'Tenant Two',
          'periods': [{'period': 'Kasım 2026', 'outstanding': '100.00'}],
          'bucket': 'current', 'oldest_days_overdue': 0,
          'principal_outstanding': '100.00', 'accrued_penalty': '0.00', 'total_outstanding': '100.00',
          'overdue_outstanding': '0.00', 'plan_outstanding': '100.00',
          'last_reminder_on': null, 'promise': null, 'plan_id': null, 'case_id': 5, 'case_status': 'REMINDED',
        },
      ],
    }));
    int? selectedCase;
    await tester.pumpWidget(_app(CollectionsWorkspacePanel(
      repository: ApiPaymentsPhase3Repository(),
      onLegalCaseFocused: (id) => selectedCase = id,
    )));
    await tester.pumpAndSettle();

    expect(tester.widget<OutlinedButton>(find.byKey(const Key('btn_collections_remind_21_tenant'))).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('btn_collections_legal_21_tenant'))).onPressed, isNull);
    expect(find.text('İcra sürecini yönet'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('btn_collections_legal_22_tenant'))).onPressed, isNotNull);
    await tester.ensureVisible(find.byKey(const Key('btn_collections_legal_22_tenant')));
    await tester.tap(find.byKey(const Key('btn_collections_legal_22_tenant')));
    await tester.pumpAndSettle();
    expect(selectedCase, 5);
  });

  testWidgets('staff statement offers no resident self-service actions', (
    tester,
  ) async {
    ApiClient.transport = MockClient(
      (request) async => _json({
        'unit_id': '14',
        'unit_label': 'A Blok D:14',
        'as_of': '2026-11-19',
        'debtors': [
          {
            'debtor_type': 'OWNER',
            'name': 'Kat Maliki',
            'timeline': [
              {
                'due_id': '7',
                'period': 'Eylül 2026',
                'principal_charged': '1500.00',
                'paid': '1500.00',
              },
            ],
          },
        ],
        'receipts': <dynamic>[],
      }),
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: ResidentStatementPage(
          unitId: '14',
          subtitle: 'A Blok D:14',
          staffView: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Yönetim görünümü'), findsOneWidget);
    expect(find.text('Eylül 2026'), findsOneWidget);
    expect(find.text('Ödeme ve talepler'), findsNothing);
  });

  testWidgets('the statement reloads when the resident returns from checkout', (
    tester,
  ) async {
    // covers: SC-11-05-03
    var statementReads = 0;
    ApiClient.transport = MockClient((request) async {
      if (request.url.path.contains('/payment-intents')) {
        return _json({
          'id': 'i1',
          'amount': '80.00',
          'status': 'CREATED',
          'checkout_url': 'https://payments.example.test/checkout/i1',
        });
      }
      if (request.url.path.endsWith('/disputes')) return _json(<Object>[]);
      if (request.url.path.endsWith('/virman-requests')) {
        return _json(<Object?>[]);
      }
      if (request.url.path.endsWith('/year-statements')) {
        return _json(<Object?>[]);
      }
      statementReads++;
      return _json(_statementSectionsFixture());
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const ResidentStatementPage(
          unitId: '14',
          subtitle: 'A Blok D:14',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final select = find.byWidgetPredicate((w) {
      final key = w.key;
      return key is Key && key.toString().contains("'designate_") &&
          !key.toString().contains('designate_pay');
    }).first;
    await tester.ensureVisible(select);
    await tester.tap(select);
    await tester.pump();
    final pay = find.byKey(const Key('designate_pay'));
    await tester.ensureVisible(pay);
    await tester.tap(pay);
    await tester.pumpAndSettle();
    expect(tester.widget<ButtonStyleButton>(pay).onPressed, isNull);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(statementReads, 2);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('selecting open items enables a designated card payment', (tester) async {
    // covers: SC-11-05-03
    final statement = ResidentStatement.fromJson({
      'unit_id': '14',
      'unit_label': 'A Blok D:14',
      'as_of': '2026-11-08',
      'debtors': [
        {
          'debtor_type': 'OWNER', 'name': 'Ahmet', 'current_due': '0', 'overdue_1_30_days': '150.00', 'overdue_31_60_days': '0',
          'overdue_61_90_days': '0', 'overdue_90_plus_days': '0', 'principal_outstanding': '150.00', 'penalty_outstanding': '0',
          'total_outstanding': '150.00', 'advance_balance': '25.00', 'can_request_virman': true,
          'open_items': [
            {
              'due_id': '9', 'period': 'Ekim 2026', 'expense_type': 'OPERATIONAL_DUES', 'due_date': '2026-10-15', 'days_overdue': 24,
              'principal_outstanding': '150.00', 'penalty_outstanding': '0', 'total_outstanding': '150.00', 'limitation_warning': false,
            },
          ],
        },
      ],
      'receipts': <Object?>[],
    });
    await tester.pumpWidget(_app(StatementSelfService(unitId: '14', statement: statement, onChanged: () {})));
    final pay = find.byKey(const Key('designate_pay'));
    expect(tester.widget<ButtonStyleButton>(pay).onPressed, isNull);
    await tester.tap(find.byKey(const Key('designate_9')));
    await tester.pump();
    expect(find.textContaining('Seçilenleri öde'), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(pay).onPressed, isNotNull);
    // UX11-8: no tenant exists, so the owner-to-tenant advance transfer is hidden.
    expect(find.byKey(const Key('virman_request_owner')), findsNothing);
    expect(find.byKey(const Key('dispute_9')), findsOneWidget);
  });

  testWidgets('a former tenant alone does not offer the owner-to-tenant transfer', (
    tester,
  ) async {
    final statement = ResidentStatement.fromJson({
      'unit_id': '14',
      'unit_label': 'A Blok D:14',
      'as_of': '2026-11-08',
      'debtors': [
        {
          'debtor_type': 'OWNER', 'name': 'Ahmet', 'current_due': '0',
          'overdue_1_30_days': '150.00', 'overdue_31_60_days': '0',
          'overdue_61_90_days': '0', 'overdue_90_plus_days': '0',
          'principal_outstanding': '150.00', 'penalty_outstanding': '0',
          'total_outstanding': '150.00', 'advance_balance': '25.00',
          'can_request_virman': true,
          'open_items': [
            {
              'due_id': '9', 'period': 'Ekim 2026',
              'expense_type': 'OPERATIONAL_DUES', 'due_date': '2026-10-15',
              'days_overdue': 24, 'principal_outstanding': '150.00',
              'penalty_outstanding': '0', 'total_outstanding': '150.00',
              'limitation_warning': false,
            },
          ],
        },
        {
          'debtor_type': 'TENANT', 'name': 'Eski Kiracı', 'is_former': true,
          'current_due': '0', 'overdue_1_30_days': '0',
          'overdue_31_60_days': '0', 'overdue_61_90_days': '0',
          'overdue_90_plus_days': '0', 'principal_outstanding': '0',
          'penalty_outstanding': '0', 'total_outstanding': '0',
          'advance_balance': '0', 'open_items': <Object?>[],
        },
      ],
      'receipts': <Object?>[],
    });
    await tester.pumpWidget(
      _app(StatementSelfService(unitId: '14', statement: statement, onChanged: () {})),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('virman_request_owner')), findsNothing);
  });

  testWidgets('a due that several debtor sections share is counted once', (tester) async {
    // covers: SC-11-05-03
    // The manager workspace receives every section: the tenant's own charge and
    // the former joint owner's copy of it. The payment selector must list and
    // total that due once.
    final item = {
      'due_id': '9', 'period': 'Ekim 2026', 'expense_type': 'OPERATIONAL_DUES',
      'due_date': '2026-10-15', 'days_overdue': 24,
      'principal_outstanding': '150.00', 'penalty_outstanding': '0',
      'total_outstanding': '150.00', 'limitation_warning': false,
    };
    final statement = ResidentStatement.fromJson({
      'unit_id': '14',
      'unit_label': 'A Blok D:14',
      'as_of': '2026-11-08',
      'debtors': [
        {
          'debtor_type': 'TENANT', 'name': 'Ahmet', 'current_due': '0',
          'overdue_1_30_days': '150.00', 'overdue_31_60_days': '0',
          'overdue_61_90_days': '0', 'overdue_90_plus_days': '0',
          'principal_outstanding': '150.00', 'penalty_outstanding': '0',
          'total_outstanding': '150.00', 'advance_balance': '0',
          'open_items': [item],
        },
        {
          'debtor_type': 'OWNER', 'name': 'Mehmet', 'is_former': true,
          'current_due': '0', 'overdue_1_30_days': '0', 'overdue_31_60_days': '0',
          'overdue_61_90_days': '0', 'overdue_90_plus_days': '0',
          'principal_outstanding': '0', 'penalty_outstanding': '0',
          'total_outstanding': '0', 'advance_balance': '0',
          'open_items': <Object?>[],
          'jointly_liable_total': '150.00',
          'jointly_liable_open_items': [item],
        },
      ],
      'receipts': <Object?>[],
    });
    await tester.pumpWidget(_app(StatementSelfService(unitId: '14', statement: statement, onChanged: () {})));
    expect(find.byKey(const Key('designate_9')), findsOneWidget);
    await tester.tap(find.byKey(const Key('designate_9')));
    await tester.pump();
    expect(
      find.text('Seçilenleri öde · ${formatTry(d('150.00'))}'),
      findsOneWidget,
    );
  });
  testWidgets('statement keeps a former holder section and its exact balance', (
    tester,
  ) async {
    // covers: SC-11-05-05
    await _pumpStatementSections(tester);
    expect(find.text('Meral Kaya · Önceki kiracı'), findsOneWidget);
    expect(find.text('Eylül 2026'), findsOneWidget);
    expect(find.text(formatTry(d('80.00'))), findsNWidgets(3));
  });

  testWidgets('statement labels a former owner held advance with its source unit', (
    tester,
  ) async {
    // covers: SC-13-03-22
    await _pumpStatementSections(tester);
    expect(find.textContaining('Bu bölümde tutulan avans · A Blok D:14'), findsOneWidget);
    expect(find.text(formatTry(d('425.75'))), findsOneWidget);
  });

  testWidgets(
    'statement does not repeat a joint item across the same person roles',
    (tester) async {
      // covers: SC-11-05-05
      await _pumpStatementSections(tester);
      expect(find.text('Ahmet Yılmaz · Kiracı'), findsOneWidget);
      expect(find.text('Ahmet Yılmaz · Kat maliki'), findsOneWidget);
      expect(find.text('Ekim 2026'), findsOneWidget);
      expect(find.byKey(const Key('designate_9')), findsOneWidget);
      expect(find.text(formatTry(d('150.00'))), findsNWidgets(4));
    },
  );

  testWidgets(
    'finance hub prompts step-up on STEP_UP_REQUIRED and retries adjustment approval once',
    (tester) async {
      final repository = _TrackingPaymentsRepository();
      var decideCalls = 0;
      var stepUpCalls = 0;
      ApiClient.transport = MockClient((request) async {
        if (request.method == 'GET') {
          if (request.url.path == '/api/v1/adjustments') {
            return _json([
              {
                'id': 77,
                'site_id': 'site-1',
                'unit_id': 'd-14',
                'due_id': 'due-1',
                'kind': 'PENALTY_WAIVER',
                'amount': '150.00',
                'reason': 'Board approved waiver',
                'source': 'MANUAL',
                'requested_by': 'solo@example.com',
                'requested_at': '2026-10-01T10:00:00Z',
                'status': 'PENDING',
              },
            ]);
          }
          return _json([]);
        }
        if (request.url.path == '/api/v1/adjustments/77/decide') {
          decideCalls++;
          if (decideCalls == 1) {
            return _json({
              'error': {'code': 'STEP_UP_REQUIRED', 'message': 'Step-up required'},
            }, 403);
          }
          return _json({'id': 77, 'status': 'APPROVED'}, 200);
        }
        if (request.url.path == '/api/v1/auth/step-up') {
          stepUpCalls++;
          return _json({'verified': true}, 200);
        }
        return _json({}, 200);
      });

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: FinanceHubPage(
          siteName: 'A Blok',
          repository: repository,
          initialSection: FinanceSection.collections,
        ),
      ));
      await tester.pumpAndSettle();

      final approval = find.byKey(const Key('adjustment_approve_77'));
      await tester.ensureVisible(approval);
      await tester.tap(approval);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('adjustment_confirm_approve')));
      await tester.pumpAndSettle();

      expect(repository.sawStepUpFailure, isTrue);
      expect(find.byKey(const Key('step_up_password')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('step_up_password')), 'secret123');
      await tester.tap(find.byKey(const Key('btn_step_up_verify')));
      await tester.pumpAndSettle();

      expect(stepUpCalls, 1);
      expect(decideCalls, 2);

      // Cancelling the step-up prompt stops without retrying decide.
      decideCalls = 0;
      ApiClient.transport = MockClient((request) async {
        if (request.method == 'GET') {
          if (request.url.path == '/api/v1/adjustments') {
            return _json([
              {
                'id': 77,
                'site_id': 'site-1',
                'unit_id': 'd-14',
                'due_id': 'due-1',
                'kind': 'PENALTY_WAIVER',
                'amount': '150.00',
                'reason': 'Board approved waiver',
                'source': 'MANUAL',
                'requested_by': 'solo@example.com',
                'requested_at': '2026-10-01T10:00:00Z',
                'status': 'PENDING',
              },
            ]);
          }
          return _json([]);
        }
        if (request.url.path == '/api/v1/adjustments/77/decide') {
          decideCalls++;
          return _json({
            'error': {'code': 'STEP_UP_REQUIRED', 'message': 'Step-up required'},
          }, 403);
        }
        return _json({}, 200);
      });

      await tester.ensureVisible(approval);
      await tester.tap(approval);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('adjustment_confirm_approve')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('step_up_password')), findsOneWidget);
      Navigator.of(tester.element(find.byKey(const Key('step_up_password')))).pop(false);
      await tester.pumpAndSettle();
      expect(decideCalls, 1);
    },
  );

  test('collection case, payment plan, and installment Turkish status labels', () {
    expect(CaseItem.labelForStatus('REMINDED'), 'Hatırlatma gönderildi');
    expect(CaseItem.labelForStatus('NOTICE_SENT'), 'İhtar gönderildi');
    expect(CaseItem.labelForStatus('MEDIATION'), 'Arabuluculukta');
    expect(CaseItem.labelForStatus('LAWYER_ASSIGNED'), 'Avukat atandı');
    expect(CaseItem.labelForStatus('ICRA_FILED'), 'İcra başlatıldı');
    expect(CaseItem.labelForStatus('COLLECTED'), 'Tahsil edildi');
    expect(CaseItem.labelForStatus('WRITTEN_OFF'), 'Terkin edildi');

    expect(CaseItem.labelForNextStatus('NOTICE_SENT'), 'İhtar gönderildi olarak işaretle');
    expect(CaseItem.labelForNextStatus('MEDIATION'), 'Arabuluculuğa geçir');
    expect(CaseItem.labelForNextStatus('LAWYER_ASSIGNED'), 'Avukat ata');
    expect(CaseItem.labelForNextStatus('ICRA_FILED'), 'İcra takibi başlat');
    expect(CaseItem.labelForNextStatus('COLLECTED'), 'Tahsil edildi olarak kapat');

    expect(PlanItem.labelForStatus('ACTIVE'), 'Aktif');
    expect(PlanItem.labelForStatus('PENDING'), 'Onay bekliyor');
    expect(PlanItem.labelForStatus('COMPLETED'), 'Tamamlandı');
    expect(PlanItem.labelForStatus('BROKEN'), 'Bozuldu');
    expect(PlanItem.labelForStatus('CANCELLED'), 'İptal edildi');

    expect(PlanInstallmentItem.labelForStatus('PAID'), 'Ödendi');
    expect(PlanInstallmentItem.labelForStatus('PARTIAL'), 'Kısmi ödendi');
    expect(PlanInstallmentItem.labelForStatus('DUE'), 'Vadesi gelmedi');
    expect(PlanInstallmentItem.labelForStatus('OVERDUE'), 'Gecikmiş');
  });

  testWidgets('finance hub collections localizes statuses, clarifies missing evidence, and expands plan details', (tester) async {
    // covers: SC-11-08-03
    // covers: SC-11-10-03
    ApiClient.transport = MockClient((request) async {
      if (request.url.path == '/api/v1/collections/cases') {
        return _json([
          {
            'id': 11,
            'unit_label': 'A Blok D:2',
            'debtor_type': 'OWNER',
            'debtor_name': 'Selim Malik',
            'status': 'REMINDED',
            'outstanding': '2400.00',
            'evidence_ready': false,
            'kmk25_threshold_reached': false,
            'limitation_warnings': <dynamic>[],
          },
          {
            'id': 12,
            'unit_label': 'A Blok D:5',
            'debtor_type': 'TENANT',
            'status': 'NOTICE_SENT',
            'outstanding': '1800.00',
            'evidence_ready': true,
            'kmk25_threshold_reached': false,
            'limitation_warnings': <dynamic>[],
          },
        ]);
      }
      if (request.url.path == '/api/v1/payment-plans') {
        return _json([
          {
            'id': 4,
            'unit_label': 'A Blok D:4',
            'debtor_type': 'OWNER',
            'debtor_name': 'Canan Borçlu',
            'status': 'ACTIVE',
            'total_amount': '1500.00',
            'paid': '500.00',
            'required_to_date': '500.00',
            'opened_on': '2026-12-01',
            'created_by': 'Yönetici Bir',
            'approved_by': 'Denetçi İki',
            'grace_days': 5,
            'waive_penalty_on_completion': true,
            'installments': [
              {'seq': 1, 'due_date': '2026-12-15', 'amount': '500.00', 'covered': '500.00', 'status': 'PAID'},
              {'seq': 2, 'due_date': '2027-01-15', 'amount': '500.00', 'covered': '0.00', 'status': 'DUE'},
              {'seq': 3, 'due_date': '2027-02-15', 'amount': '500.00', 'covered': '0.00', 'status': 'DUE'},
            ],
          },
          {
            'id': 5,
            'unit_label': 'B Blok D:1',
            'status': 'PENDING',
            'total_amount': '900.00',
            'paid': '0.00',
            'installments': <dynamic>[],
          },
        ]);
      }
      if (request.url.path == '/api/v1/adjustments') {
        return _json([
          {
            'id': 88,
            'due_id': 'due-88',
            'kind': 'PENALTY_WAIVER',
            'amount': '100.00',
            'reason': 'Kurul kararı',
            'requested_by': 'yonetici1@site.test',
            'status': 'PENDING',
          },
        ]);
      }
      return _json([]);
    });

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: FinanceHubPage(
        siteName: 'Begonya Sitesi',
        repository: ApiPaymentsPhase3Repository(),
        initialSection: FinanceSection.collections,
      ),
    ));
    await tester.pumpAndSettle();

    // Raw English enum strings must not appear.
    expect(find.text('REMINDED'), findsNothing);
    expect(find.text('NOTICE_SENT'), findsNothing);
    expect(find.text('ACTIVE'), findsNothing);
    expect(find.text('PENDING'), findsNothing);
    expect(find.textContaining('İlerlet:'), findsNothing);

    // Localized Turkish labels are shown.
    expect(find.text('A Blok D:2 · Kat maliki: Selim Malik'), findsOneWidget);
    expect(find.text('A Blok D:4 · Kat maliki: Canan Borçlu'), findsOneWidget);
    expect(find.text('Hatırlatma gönderildi'), findsOneWidget);
    expect(find.text('İhtar gönderildi'), findsOneWidget);
    expect(find.text('İhtar gönderildi olarak işaretle'), findsOneWidget);
    expect(find.text('Arabuluculuğa geçir'), findsOneWidget);
    expect(find.text('Aktif'), findsOneWidget);
    expect(find.text('Onay bekliyor'), findsNWidgets(2));

    // Payment plan starts collapsed, then expands to show installments and four-eyes approval.
    expect(find.byKey(const Key('plan_details_4')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('plan_toggle_4')));
    await tester.tap(find.byKey(const Key('plan_toggle_4')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('plan_details_4')), findsOneWidget);
    expect(find.text('İkinci kişi onayı tamamlandı (dört göz)'), findsOneWidget);
    expect(find.textContaining('Oluşturan: Yönetici Bir · Onaylayan: Denetçi İki'), findsOneWidget);
    expect(find.text('Taksit takvimi'), findsOneWidget);
    expect(find.textContaining('1. Taksit · 15.12.2026'), findsOneWidget);
    expect(find.textContaining('2. Taksit · 15.01.2027'), findsOneWidget);
    expect(find.textContaining('3. Taksit · 15.02.2027'), findsOneWidget);
    expect(find.text('Ödendi'), findsOneWidget);
    expect(find.text('Vadesi gelmedi'), findsNWidgets(2));

    // Collapse payment plan again.
    await tester.tap(find.byKey(const Key('plan_toggle_4')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('plan_details_4')), findsNothing);

    // Missing evidence guidance explains what is missing and closes cleanly.
    expect(
      find.textContaining('Hukuki dayanak eksik: İcra takibi ve delil dosyası için onaylı işletme projesi, demirbaş/yatırım projesi veya ısınma paylaşım kaydı gerekli'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const Key('case_evidence_guide_11')));
    await tester.tap(find.byKey(const Key('case_evidence_guide_11')));
    await tester.pumpAndSettle();

    expect(find.text('Hukuki Dayanak Rehberi'), findsOneWidget);
    expect(find.text('1. Aidat ve işletme giderleri'), findsOneWidget);
    expect(find.text('2. Demirbaş ve yatırım giderleri'), findsOneWidget);
    expect(find.textContaining('Aidat Yönetimi → Demirbaş & Yatırım'), findsOneWidget);
    expect(find.text('3. Isınma gideri paylaşımları'), findsOneWidget);

    await tester.tap(find.byKey(const Key('evidence_guide_close')));
    await tester.pumpAndSettle();
    expect(find.text('Hukuki Dayanak Rehberi'), findsNothing);
    expect(find.text('Takip dosyaları'), findsOneWidget);
  });
}
