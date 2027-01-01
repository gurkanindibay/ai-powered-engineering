@Tags(['finance', 'ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/residents/advance_exit_settlement_fields.dart';

void main() {
  // covers: SC-08-03-07
  testWidgets('exit settlement prefills the balance and permits a smaller amount', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var choice = AdvanceExitSettlementChoice.keep;
    Decimal? amount;
    final form = GlobalKey<FormState>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => Form(
            key: form,
            child: SingleChildScrollView(
              child: AdvanceExitSettlementFields(
                advanceBalance: Decimal.parse('100.00'),
                choice: choice,
                sourceDebtor: 'TENANT',
                amountController: controller,
                onChoiceChanged: (value) => setState(() => choice = value),
                onAmountChanged: (value) => amount = value,
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('exit_advance_payout')));
    await tester.pumpAndSettle();
    expect(controller.text, '100,00');
    expect(amount, Decimal.parse('100'));
    final field = find.byKey(const Key('exit_advance_amount'));
    await tester.enterText(field, '125');
    expect(form.currentState!.validate(), isFalse);
    await tester.enterText(field, '25');
    expect(form.currentState!.validate(), isTrue);
    expect(amount, Decimal.parse('25'));
    await tester.tap(find.byKey(const Key('exit_advance_transfer')));
    await tester.pumpAndSettle();
    expect(controller.text, '25');
  });

  testWidgets('shows the over-advance error inline while typing', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => AdvanceExitSettlementFields(
            advanceBalance: Decimal.parse('100.00'),
            choice: AdvanceExitSettlementChoice.payout,
            sourceDebtor: 'TENANT',
            amountController: controller,
            onChoiceChanged: (value) => setState(() {}),
            onAmountChanged: (_) {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('exit_advance_amount')), '125');
    await tester.pumpAndSettle();
    expect(find.text('Tutar avans bakiyesini aşamaz'), findsOneWidget);
  });
}
