import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/capital_projects/views/capital_project_wizard_page.dart';
import 'package:sitepulse/ui/features/capital_projects/widgets/capital_projects_subtab_content.dart';
import 'package:sitepulse_domain/domain/models/capital_project_commands.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

final _project = CapitalProjectItem(
  id: '1',
  siteId: '1',
  title: 'Roof',
  category: 'ELEVATOR',
  totalBudget: Decimal.parse('1200'),
  allocationBasis: 'BY_LAND_SHARE',
  targetStartDate: DateTime(2026, 1, 1),
  status: 'ACTIVE',
  collectedAmount: Decimal.zero,
  disbursedAmount: Decimal.zero,
  remainingFundBalance: Decimal.zero,
  totalUnitsCount: 2,
  installmentsCount: 2,
);

CapitalProjectInstallmentItem _installment(
  int number, {
  bool accrued = false,
}) => CapitalProjectInstallmentItem(
  id: '$number',
  projectId: '1',
  installmentNumber: number,
  totalInstallments: 2,
  dueDate: DateTime(2026, number, 15),
  installmentBudget: Decimal.parse('600'),
  percentage: Decimal.parse('50'),
  isAccrued: accrued,
);

UnitCapitalShareItem _share(int unit, int landShare) => UnitCapitalShareItem(
  unitId: '$unit',
  block: 'A',
  unitNumber: unit,
  ownerName: 'Owner $unit',
  landShare: landShare,
  totalProjectShare: Decimal.parse('600'),
  totalAccrued: Decimal.zero,
  totalPaid: Decimal.zero,
  remainingDebt: Decimal.parse('600'),
  isSettled: false,
);

void main() {
  // covers: SC-10-07-04
  testWidgets('land share is shown over the sum of the site shares', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CapitalProjectsSubTabContent(
              activeSubTab: 1,
              project: _project,
              installments: const [],
              shares: [_share(1, 1), _share(2, 3)],
              disbursements: const [],
              onAccrueInstallment: (_, _, _) async {},
              onRecordDisbursement: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('Arsa Payı: 1/4 •'), findsOneWidget);
    expect(find.textContaining('/1000'), findsNothing);
  });

  // covers: SC-10-07-08
  testWidgets('installment share follows the installment amount', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CapitalProjectsSubTabContent(
              activeSubTab: 0,
              project: _project,
              installments: [
                CapitalProjectInstallmentItem(
                  id: 'i-1',
                  projectId: _project.id,
                  installmentNumber: 1,
                  totalInstallments: 3,
                  dueDate: DateTime(2026, 11, 30),
                  installmentBudget: (_project.totalBudget /
                          Decimal.fromInt(3))
                      .toDecimal(scaleOnInfinitePrecision: 2),
                  percentage: Decimal.parse('33.34'),
                  isAccrued: false,
                ),
              ],
              shares: const [],
              disbursements: const [],
              onAccrueInstallment: (_, _, _) async {},
              onRecordDisbursement: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('1. Taksit (%33,33)'), findsOneWidget);
  });

  // covers: SC-10-07-05
  testWidgets('editing after an accrual keeps the accrued installment', (
    tester,
  ) async {
    CapitalProjectDraft? saved;
    String? decision;
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: CapitalProjectWizardPage(
          existing: _project,
          existingInstallments: [
            _installment(1, accrued: true),
            _installment(2),
          ],
          updateCapitalProject: (draft, reference) async {
            saved = draft;
            decision = reference;
            return 'refused';
          },
        ),
      ),
    );

    expect(find.byKey(const Key('input_installment_due_date_1')), findsNothing);
    await tester.enterText(
      find.byKey(const Key('input_capital_decision_reference')),
      '2026/04',
    );
    final submit = find.byKey(const Key('btn_submit_capital_project'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pump();

    expect(saved!.installments.map((i) => i.number), [2]);
    expect(saved!.totalBudget, Decimal.parse('1200'));
    expect(decision, '2026/04');
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}
