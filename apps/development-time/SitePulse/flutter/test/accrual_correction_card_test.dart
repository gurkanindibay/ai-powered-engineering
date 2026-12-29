import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/dues_governance/widgets/accrual_correction_card.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';

void main() {
  // covers: SC-07-11-99
  testWidgets('an approved correction lists debtors and amounts, not debt ids', (
    tester,
  ) async {
    final correction = AccrualCorrection.fromJson({
      'id': 4,
      'due_id': '12',
      'kind': 'SPLIT_REISSUE',
      'amount': '1000.00',
      'status': 'APPROVED',
      'replacement_due_ids': ['26', '27'],
      'new_debts': [
        {'debtor_type': 'OWNER', 'debtor_name': 'Eski Malik', 'amount': '400.00'},
        {'debtor_type': 'TENANT', 'debtor_name': '', 'amount': '600.00'},
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AccrualCorrectionCard(correction: correction, readOnly: true),
        ),
      ),
    );

    expect(
      find.textContaining('Yeni borç: Kat Maliki Eski Malik ₺400,00, Kiracı ₺600,00'),
      findsOneWidget,
    );
    expect(find.textContaining('26, 27'), findsNothing);
    expect(correction.newDebts.last.amount, Decimal.parse('600.00'));
  });
}
