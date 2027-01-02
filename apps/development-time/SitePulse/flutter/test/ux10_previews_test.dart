@Tags(['finance'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/payments/widgets/payment_plan_page.dart';
import 'package:sitepulse/ui/payments/finance/adjustment_workflows.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _FakePayments extends Fake implements PaymentsPhase3Repository {
  @override
  Future<List<PaymentPlanApprover>> paymentPlanApprovers() async => const [];
}

void main() {
  test('previewInstallmentSchedule splits kurus remainder to earlier rows and clamps month end', () {
    final schedule = previewInstallmentSchedule(
      Decimal.parse('3122.50'),
      3,
      DateTime(2027, 1, 31),
    );

    expect(schedule.length, 3);
    expect(schedule[0].seq, 1);
    expect(schedule[0].dueDate, DateTime(2027, 1, 31));
    expect(schedule[0].amount, Decimal.parse('1040.84'));

    expect(schedule[1].seq, 2);
    expect(schedule[1].dueDate, DateTime(2027, 2, 28));
    expect(schedule[1].amount, Decimal.parse('1040.83'));

    expect(schedule[2].seq, 3);
    expect(schedule[2].dueDate, DateTime(2027, 3, 31));
    expect(schedule[2].amount, Decimal.parse('1040.83'));
  });

  // covers: SC-11-10-32
  testWidgets('PaymentPlanPage previews each installment amount and date', (
    tester,
  ) async {
    final row = CollectionsDebtorRow.fromJson(const {
      'unit_id': 'u1',
      'unit_label': 'A Blok D:2',
      'resident_name': 'Ada Test',
      'debtor_type': 'OWNER',
      'total_outstanding': '3122.50',
      'plan_outstanding': '3122.50',
    });

    await tester.pumpWidget(
      MaterialApp(
        home: PaymentPlanPage(row: row, repository: _FakePayments()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('plan_schedule_preview')), findsOneWidget);
    expect(find.text('Taksit önizlemesi'), findsOneWidget);
    expect(find.textContaining('1. taksit'), findsOneWidget);
    expect(find.textContaining('2. taksit'), findsOneWidget);
    expect(find.textContaining('3. taksit'), findsOneWidget);
    expect(find.text('₺1.040,84'), findsOneWidget);
    expect(find.text('₺1.040,83'), findsNWidgets(2));
  });

  // covers: SC-11-10-33
  testWidgets('adjustment form shows live debt preview and hides it on over-limit input', (
    tester,
  ) async {
    final due = StatementOpenItem(
      dueId: 'd1',
      period: '2026-11',
      expenseType: 'DUES',
      dueDate: DateTime(2026, 11, 30),
      daysOverdue: 10,
      principalOutstanding: Decimal.parse('1500.00'),
      penaltyOutstanding: Decimal.parse('175.00'),
      totalOutstanding: Decimal.parse('1675.00'),
      operatingBudgetId: 'b1',
      limitationWarning: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openAdjustmentForm(
                context,
                _FakePayments(),
                AdjustmentKind.penaltyWaiver,
                due,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // Blank input defaults to the full open penalty amount (175.00).
    expect(find.text('Borç: ₺1.675,00 → ₺1.500,00'), findsOneWidget);

    // Partial valid input updates the preview live.
    await tester.enterText(find.byType(TextFormField).first, '100');
    await tester.pumpAndSettle();
    expect(find.text('Borç: ₺1.675,00 → ₺1.575,00'), findsOneWidget);

    // Over-limit input shows the inline error and hides the misleading preview.
    await tester.enterText(find.byType(TextFormField).first, '200');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('adjustment_debt_preview')), findsNothing);
    expect(find.text('Tutar açık tutarı aşamaz.'), findsOneWidget);
  });
}
