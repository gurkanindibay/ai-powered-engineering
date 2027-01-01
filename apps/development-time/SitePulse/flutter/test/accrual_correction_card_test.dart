import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/dues_governance/widgets/accrual_correction_card.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';

void main() {
  // covers: SC-07-11-22
  test('approval summary names the submitted shares and amounts', () {
    final correction = AccrualCorrection.fromJson({
      'id': 4,
      'unit_id': '12',
      'unit_label': 'A Blok D:12',
      'period': 'Ekim 2026',
      'debtor_type': 'OWNER',
      'debtor_name': 'Ayşe',
      'kind': 'SPLIT_REISSUE',
      'amount': '1000.00',
      'replacement_shares': [
        {'debtor_type': 'OWNER', 'amount': '400.00'},
        {'debtor_type': 'TENANT', 'amount': '600.00'},
      ],
      'share_names': ['Ayşe', 'Ali'],
    });
    final summary = correctionApprovalSummary(correction);
    expect(summary, contains('A Blok D:12'));
    expect(summary, contains('Ekim 2026'));
    expect(summary, contains('Kat maliki Ayşe'));
    expect(summary, contains('Kiracı Ali'));
    expect(summary, contains('₺400,00'));
    expect(summary, contains('₺600,00'));
  });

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

  // covers: SC-07-11-96
  // covers: SC-07-11-23
  testWidgets('a split card states what each owner owes including the late fee', (
    tester,
  ) async {
    final correction = AccrualCorrection.fromJson({
      'id': 5,
      'due_id': '12',
      'kind': 'SPLIT_REISSUE',
      'amount': '1500.00',
      'status': 'PENDING',
      'debtor_type': 'OWNER',
      'debtor_name': 'Eski Malik',
      'principal_before': '1500.00',
      'penalty_before': '22.50',
      'remaining_principal': '1500.00',
      'advance_credit_estimate': '100.00',
      'penalty_reversed_estimate': '22.50',
      'share_names': ['Eski Malik', 'Yeni Malik'],
      'replacement_shares': [
        {'debtor_type': 'OWNER', 'amount': '900.00', 'liable_person_id': 1},
        {'debtor_type': 'OWNER', 'amount': '600.00', 'liable_person_id': 2},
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
      find.textContaining('Kat Maliki Eski Malik: ₺900,00 + ₺13,50 gecikme = ₺913,50'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Kat Maliki Yeni Malik: ₺600,00 (gecikme yok)'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Anapara: ₺1.500,00 → ₺1.500,00'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Kalan anapara: ₺1.500,00'),
      findsWidgets,
    );
    expect(
      find.textContaining('Avansa aktarılacak: ₺100,00'),
      findsWidgets,
    );
    expect(
      find.textContaining('İptal edilecek gecikme: ₺22,50'),
      findsWidgets,
    );
  });
}
