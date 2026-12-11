import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/hero_balance_card.dart';
import 'package:sitepulse/ui/components/payment_checkout_dialog.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/dues_period_lifecycle.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

DuesLiability _debt(String? periodStatus) => DuesLiability(
  id: 'due-1',
  unitId: 'unit-1',
  period: '2026-11',
  periodStatus: periodStatus,
  principalAmount: Decimal.fromInt(1000),
  delayPenalty: Decimal.zero,
  totalAmount: Decimal.fromInt(1000),
  dueDate: DateTime(2026, 11, 20),
  status: DebtStatus.pending,
);

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(900, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  await tester.pump();
}

void main() {
  // covers: SC-07-21-11
  testWidgets('the balance card writes the debt month with its state', (
    tester,
  ) async {
    await _pump(
      tester,
      SingleChildScrollView(
        child: HeroBalanceCard(
          dues: _debt('CLOSED'),
          siteName: 'Begonya',
          unitName: 'A Blok D:14',
          isOffline: false,
          onPayPressed: () {},
          onDetailPressed: () {},
        ),
      ),
    );

    expect(find.text('2026-11 · KAPALI'), findsOneWidget);
  });

  // covers: SC-07-21-11
  testWidgets('the payment dialog writes the debt month with its state', (
    tester,
  ) async {
    await _pump(
      tester,
      PaymentCheckoutDialog(
        dues: _debt('CLOSED'),
        siteName: 'Begonya',
        unitDesc: 'A Blok D:14',
        isTest: true,
      ),
    );

    expect(find.text('2026-11 · KAPALI Aidat Ana Parası'), findsOneWidget);
  });

  // covers: SC-07-21-11
  test('a draft month or one with no record shows no label', () {
    expect(DuesPeriodLifecycle.monthTitle('2026-11', null), '2026-11');
    expect(DuesPeriodLifecycle.monthTitle('2026-11', 'DRAFT'), '2026-11');
    expect(
      DuesPeriodLifecycle.monthTitle('2026-11', 'REOPENED'),
      '2026-11 · DÜZELTİLİYOR',
    );
  });

  test(
    'clearance debts and workspace months read the state from the server',
    () {
      final debt = ClearanceDebtItem.fromJson(const {
        'due_id': 'due-1',
        'period': '2026-11',
        'period_status': 'LOCKED',
        'expense_type': 'OPERATIONAL_DUES',
        'principal': '10.00',
        'fee': '0.00',
        'total': '10.00',
      });
      final month = WorkspacePeriodAmount.fromJson(const {
        'period': '2026-11',
        'period_status': 'OPEN',
        'outstanding': '10.00',
      });

      expect(debt.periodStatus, 'LOCKED');
      expect(month.periodStatus, 'OPEN');
    },
  );
}
