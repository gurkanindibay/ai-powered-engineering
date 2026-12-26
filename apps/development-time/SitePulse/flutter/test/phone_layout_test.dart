@Tags(['ui'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/dues/batch_reminder_dialog.dart';
import 'package:sitepulse/ui/components/dues/correction_guidance_sheet.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/capital_projects/views/capital_projects_view.dart';
import 'package:sitepulse/ui/features/payments/widgets/collections_workspace_panel.dart';
import 'package:sitepulse/ui/features/dues_governance/views/accrual_settings_page.dart';
import 'package:sitepulse/ui/payments/finance_hub_page.dart';
import 'package:sitepulse/ui/residents/owners_residents_module_page.dart';
import 'package:sitepulse/ui/residents/people_directory_page.dart';
import 'package:sitepulse_data/data/repositories/api_payments_phase3_repository.dart';
import 'package:sitepulse_data/data/services/person_directory_api.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/correction_guidance.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/accrual_schedule.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_settings_repository.dart';

import 'support/fake_person_repository.dart';
import 'test_fixtures.dart';

void _phone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(375, 812);
  addTearDown(tester.view.reset);
}

Future<void> _pump(WidgetTester tester, Widget home) async {
  _phone(tester);
  await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: home));
  await tester.pumpAndSettle();
}

Widget _scrolled(Widget child) => Scaffold(body: SingleChildScrollView(child: child));

http.Response _json(Object body) =>
    http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});

/// Height of a text laid out on one line is well under two font lines.
void _singleLine(WidgetTester tester, Finder finder) =>
    expect(tester.getSize(finder).height, lessThan(24));

class _Settings implements AccrualSettingsRepository {
  @override
  Future<bool> prorationPolicy({String? siteId}) async => false;

  @override
  Future<bool> setProrationPolicy(bool enabled, {String? siteId}) async => enabled;

  @override
  Future<AccrualSchedule> accrualSchedule() async => const AccrualSchedule.defaults();

  @override
  Future<AccrualSchedule> updateAccrualSchedule(AccrualSchedule next) async => next;
}

class _People extends PersonDirectoryApi {
  @override
  Future<DirectoryPage> directory({String query = '', String? role, String? login, int page = 1, int pageSize = 25}) async =>
      const DirectoryPage(
        items: [
          PersonSummary(
            personId: 1,
            fullName: 'Deniz Muhasebe',
            email: 'deniz.muhasebe.uzun@example.com',
            phone: '+90 532 000 00 00',
            role: 'ACCOUNTANT',
            ownedUnits: 0,
            occupiedUnits: 0,
            login: PersonLogin.active,
          ),
        ],
        total: 1,
        page: 1,
        pageSize: 25,
      );
}

void main() {
  // covers: SC-12-04-05
  testWidgets('people rows put badges under the contact lines', (tester) async {
    await _pump(tester, _scrolled(PeopleDirectoryPage(api: _People(), embedded: true)));
    expect(tester.takeException(), isNull);
    expect(find.text('Muhasebeci'), findsOneWidget);
    expect(find.text('ACCOUNTANT'), findsNothing);
    final email = find.text('deniz.muhasebe.uzun@example.com');
    _singleLine(tester, email);
    expect(tester.getTopLeft(find.text('Muhasebeci')).dy, greaterThan(tester.getBottomLeft(email).dy));
  });

  testWidgets('standalone people directory keeps its actions on screen', (tester) async {
    await _pump(tester, PeopleDirectoryPage(api: _People()));
    expect(tester.takeException(), isNull);
    for (final id in ['add_person_btn', 'people_import_btn', 'people_export_btn']) {
      expect(tester.getRect(find.byKey(Key(id))).right, lessThanOrEqualTo(375));
    }
  });

  // covers: SC-11-07-92
  testWidgets('trial balance money is never broken on a phone', (tester) async {
    ApiClient.transport = MockClient((request) async {
      if (request.url.path == '/api/v1/accounting/trial-balance') {
        return _json({
          'rows': [
            {'account_code': '100', 'account_name': 'Kasa ve banka hesapları', 'debit': '29867.50', 'credit': '20000.00', 'balance': '9867.50'},
          ],
          'total_debit': '29867.50',
          'total_credit': '20000.00',
          'balanced': false,
        });
      }
      return _json([]);
    });
    await _pump(tester, _scrolled(const FinanceHubView(initialSection: FinanceSection.ledger)));
    expect(tester.takeException(), isNull);
    final row = find.byKey(const Key('trial_balance_100'));
    final debit = find.descendant(of: row, matching: find.textContaining('29.867,50'));
    _singleLine(tester, debit);
    expect(find.descendant(of: row, matching: find.text('Bakiye')), findsOneWidget);
  });

  // covers: SC-11-15-14
  testWidgets('payment promise and plan forms keep margins and Turkish money', (tester) async {
    ApiClient.transport = MockClient((request) async => _json({
          'as_of_date': '2026-12-06',
          'total_outstanding': '4797.50',
          'rows': [
            {
              'unit_id': '7', 'debtor_type': 'OWNER', 'unit_label': 'A Blok D:5',
              'block_id': 'A', 'block_label': 'A Blok', 'resident_name': 'Ahmet Kaya',
              'periods': [{'period': 'Kasım 2026', 'outstanding': '4797.50'}],
              'bucket': '1_30', 'oldest_days_overdue': 12,
              'principal_outstanding': '4797.50', 'accrued_penalty': '0.00', 'total_outstanding': '4797.50',
              'overdue_outstanding': '4797.50', 'plan_outstanding': '4797.50', 'last_reminder_on': null,
              'promise': null, 'plan_id': null, 'case_id': null, 'case_status': null,
            },
          ],
        }));
    await _pump(tester, _scrolled(CollectionsWorkspacePanel(repository: ApiPaymentsPhase3Repository())));
    for (final (action, field) in [('Ödeme sözü', find.byType(SpMoneyFormField)), ('Taksit planı', find.byKey(const Key('field_plan_count')))]) {
      await tester.ensureVisible(find.text(action).last);
      await tester.tap(find.text(action).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final input = field;
      expect(tester.getTopLeft(input).dx, greaterThanOrEqualTo(AppSpacing.screenGutter));
      expect(tester.getTopRight(input).dx, lessThanOrEqualTo(375 - AppSpacing.screenGutter));
      if (action == 'Ödeme sözü') expect(find.text('₺4.797,50'), findsWidgets);
      await tester.tap(find.byKey(const Key('btn_page_back')));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('correction path text uses the card width', (tester) async {
    await _pump(
      tester,
      Scaffold(
        body: CorrectionGuidanceSheet(
          periodName: '2026-11',
          debtContext: ClosedDebtContext(
            periodClosed: true,
            fiscalYearLocked: false,
            hasOpenMonth: true,
            debtStatus: ClosedDebtStatus.pending,
            paidTotal: Decimal.zero,
            unpaidLateFee: Decimal.zero,
            isOperationalDues: true,
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final title = tester.getRect(find.byType(ListTile).first);
    final tag = tester.getRect(find.byType(SpStatusBadge).first);
    expect(tag.left, lessThan(title.width / 2));
  });

  testWidgets('batch reminder actions are padded with a filled primary button', (tester) async {
    await _pump(
      tester,
      BatchReminderConfirmDialog(
        brackets: [
          DebtAgingBracketDto(
            unitId: '15',
            unitLabel: 'A Blok D:15',
            residentName: 'Zeynep Kaya',
            debtorType: 'TENANT',
            overdue1to30Days: Decimal.parse('100'),
            overdue31to60Days: Decimal.zero,
            overdue60PlusDays: Decimal.zero,
            currentDue: Decimal.zero,
            accruedDelayPenalty: Decimal.zero,
            totalOutstanding: Decimal.parse('100'),
          ),
        ],
      ),
    );
    final send = find.byKey(const Key('btn_confirm_remind_batch'));
    expect(tester.widget(send), isA<FilledButton>());
    expect(tester.getRect(send).right, lessThanOrEqualTo(375 - 16));
    expect(tester.getRect(send).bottom, lessThanOrEqualTo(812 - 8));
  });

  testWidgets('new capital project button stays on screen', (tester) async {
    final controller = DashboardController(startAuthenticated: true, isTestMode: true)
      ..loadTestFixtures()
      ..switchSessionRole(UserRole.siteManager);
    await controller.capitalProjectsController.fetchCapitalProjects();
    await _pump(tester, _scrolled(CapitalProjectsView(controller: controller)));
    expect(tester.takeException(), isNull);
    final button = tester.getRect(find.byKey(const Key('btn_open_capital_project_wizard')));
    expect(button.right, lessThanOrEqualTo(375));
  });

  testWidgets('accrual go-live row and page title stay readable', (tester) async {
    await _pump(tester, AccrualSettingsPage(siteId: 's1', siteName: 'Güneş Sitesi', repository: _Settings()));
    expect(tester.takeException(), isNull);
    final row = find.byKey(const Key('accrual_schedule_go_live_date'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    final label = find.text('Başlangıç (go-live) tarihi');
    expect(tester.getSize(label).width, greaterThan(150));
    final value = find.descendant(of: row, matching: find.textContaining('Tanımlı değil'));
    expect(tester.getTopLeft(value).dy, greaterThan(tester.getBottomLeft(label).dy));
  });

  testWidgets('occupancy choices are stacked on a phone', (tester) async {
    final controller = DashboardController(isTestMode: true)
      ..loadTestFixtures()
      ..switchSessionRole(UserRole.siteManager);
    await tester.binding.setSurfaceSize(const Size(1024, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: _scrolled(OwnersResidentsModulePage(controller: controller, personRepository: FakePersonRepository({}))),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('add_resident_btn')));
    await tester.tap(find.byKey(const Key('add_resident_btn')));
    await tester.pumpAndSettle();
    await tester.binding.setSurfaceSize(null);
    _phone(tester);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester.getTopLeft(find.text('Daire Kirada')).dy,
      greaterThan(tester.getBottomLeft(find.text('Malik Oturuyor')).dy),
    );
    expect(tester.widget(find.byKey(const Key('module_save_new_resident_btn'))), isA<FilledButton>());
  });
}
