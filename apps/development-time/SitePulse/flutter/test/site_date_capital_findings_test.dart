@Tags(['finance'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/capital_projects/views/record_disbursement_page.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/ui/components/site_today.dart';
import 'package:sitepulse/ui/components/dues/dues_accrual_dialog.dart';
import 'package:sitepulse/ui/components/professionals/professionals_page.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/capital_projects/views/capital_projects_view.dart';
import 'package:sitepulse/ui/features/payments/widgets/payment_plan_page.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/management_term_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/management_term_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import 'test_fixtures.dart';

class _Terms extends Fake implements ManagementTermRepository {
  @override
  Future<ManagementOverview> overview() async =>
      ManagementOverview.fromJson({
        'term_years': 2,
        'assembly_overdue': false,
        'site_today': '2024-03-05',
        'terms': <Map<String, dynamic>>[],
      });
}

class _Payments extends Fake implements PaymentsPhase3Repository {}

Never _unused() => throw UnimplementedError();

void _serveSiteDate() {
  RepositoryRegistry.register(
    person: _unused,
    personDirectory: _unused,
    paymentsPhase2: _unused,
    paymentsPhase3: _unused,
    payments: _unused,
    authSecurity: _unused,
    capitalProjects: _unused,
    managementTerms: _Terms.new,
  );
  addTearDown(resetDataRepositoriesForTest);
}

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: home));
  await tester.pumpAndSettle();
}

DashboardController _controller() => DashboardController(
  startAuthenticated: true,
  isTestMode: true,
)..loadTestFixtures()..switchSessionRole(UserRole.siteManager);

void main() {
  // covers: SC-10-01-13
  testWidgets('new project dates default from the site date', (tester) async {
    _serveSiteDate();
    await _pump(tester, const CapitalProjectWizardPage());

    expect(find.textContaining('05.04.2024'), findsNWidgets(2));
  });

  // covers: SC-09-03-08
  testWidgets('payment plan first installment follows the site date', (
    tester,
  ) async {
    _serveSiteDate();
    await _pump(
      tester,
      PaymentPlanPage(
        row: CollectionsDebtorRow.fromJson(const {}),
        repository: _Payments(),
      ),
    );

    expect(find.text('İlk taksit: 12.03.2024'), findsOneWidget);
  });

  // covers: SC-07-22-11
  testWidgets('agreement date defaults to the site date', (tester) async {
    _serveSiteDate();
    await _pump(tester, const DataAgreementPage(accountant: 'Ada Er'));

    expect(find.text('05.03.2024'), findsOneWidget);
  });

  // covers: SC-10-05-06
  testWidgets('a contractor payment is dated with the site date', (tester) async {
    _serveSiteDate();
    DateTime? sent;
    await _pump(
      tester,
      Scaffold(
        body: RecordDisbursementModal(
          activeProject: null,
          projectId: '1',
          recordCapitalDisbursement:
              (
                projectId, {
                required milestoneName,
                invoiceNumber,
                required amount,
                disbursementDate,
                required recipientName,
                required recipientIban,
                paymentReference,
                disbursementMethod,
                notes,
              }) async {
                sent = disbursementDate;
                return null;
              },
        ),
      ),
    );

    expect(find.text('05.03.2024'), findsOneWidget);
    for (final (field, value) in [
      ('input_disbursement_milestone', 'Hakediş 1'),
      ('input_disbursement_amount', '100'),
      ('input_disbursement_recipient', 'Usta'),
      ('input_disbursement_iban', 'TR33 0006 1005 1978 6457 8413 26'),
    ]) {
      await tester.enterText(find.byKey(Key(field)), value);
    }
    await tester.tap(find.byKey(const Key('btn_submit_disbursement')));
    await tester.pumpAndSettle();

    expect(sent, DateTime(2024, 3, 5));
  });

  test('the site date is read once while it is fresh', () async {
    _serveSiteDate();
    final first = await loadSiteToday();

    expect(first, isNotNull);
    expect(cachedSiteToday(), first);
  });

  // covers: SC-07-07-09
  testWidgets('accrual warning is measured from the site date', (tester) async {
    _serveSiteDate();
    final controller = _controller();
    await _pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showAccrueDuesDialog(context, controller),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('accrual_dialog_past_due')), findsNothing);
  });

  // covers: SC-10-07-07
  testWidgets('a cancelled project is marked and left out of the budget', (
    tester,
  ) async {
    final controller = _controller();
    await controller.fetchCapitalProjects();
    controller.capitalProjects.add(
      CapitalProjectItem(
        id: 'cancelled',
        siteId: 'site-1',
        title: 'İptal edilen proje',
        category: 'OTHER',
        totalBudget: Decimal.parse('1400.00'),
        allocationBasis: 'EQUAL',
        targetStartDate: DateTime(2026, 11),
        status: 'CANCELLED',
        collectedAmount: Decimal.zero,
        disbursedAmount: Decimal.zero,
        remainingFundBalance: Decimal.zero,
        totalUnitsCount: 1,
        installmentsCount: 1,
      ),
    );
    final active = controller.capitalProjects
        .where((p) => p.status != 'CANCELLED')
        .fold(Decimal.zero, (sum, p) => sum + p.totalBudget);
    expect(active, Decimal.parse('120000.00'));
    await _pump(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: CapitalProjectsView(controller: controller),
        ),
      ),
    );

    expect(find.text('İptal'), findsOneWidget);
    expect(find.textContaining('121.400'), findsNothing);
  });
}
