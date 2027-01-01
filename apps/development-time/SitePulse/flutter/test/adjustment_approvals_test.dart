import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/payments/finance/adjustment_approvals.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse/ui/features/dues_governance/widgets/accrual_correction_card.dart';

AdjustmentItem _item(int id, String status, {String? note}) => AdjustmentItem(
  id: id,
  dueId: '29',
  kind: 'PRINCIPAL_WRITE_OFF',
  amount: Decimal.parse('500'),
  reason: 'Kurul kararı',
  status: status,
  requestedBy: 'user:1 <a@example.com>',
  unitLabel: 'A Blok D:1',
  debtorName: 'Deniz Yılmaz',
  period: 'Kasım 2026',
  debtBefore: status == 'PENDING' ? Decimal.parse('750') : null,
  debtAfter: status == 'PENDING' ? Decimal.parse('250') : null,
  decisionNote: note,
);

void main() {
  testWidgets('the card names the debt and both decisions are confirmed', (
    tester,
  ) async {
    // covers: SC-11-07-93
    final decisions = <(int, bool, String?)>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdjustmentApprovals(
              items: [
                _item(1, 'PENDING'),
                _item(2, 'REJECTED', note: 'Eksik'),
              ],
              canDecide: true,
              onDecide: (item, approve, note) async =>
                  decisions.add((item.id, approve, note)),
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('A Blok D:1'), findsNWidgets(2));
    expect(find.textContaining('Deniz Yılmaz · Kasım 2026'), findsNWidgets(2));
    expect(find.textContaining('Borç: ₺750,00 → ₺250,00'), findsOneWidget);
    expect(find.text('Karar geçmişi'), findsOneWidget);
    expect(find.byKey(const Key('adjustment_approve_2')), findsNothing);

    await tester.tap(find.byKey(const Key('adjustment_approve_1')));
    await tester.pumpAndSettle();
    expect(decisions, isEmpty);
    await tester.tap(find.byKey(const Key('adjustment_confirm_approve')));
    await tester.pumpAndSettle();
    expect(decisions, [(1, true, null)]);
  });

  testWidgets('no approve button on the own waiver request', (tester) async {
    // covers: SC-11-07-94
    // covers: SC-11-10-09
    final waiver = AdjustmentItem.fromJson({
      'id': 4,
      'due_id': '29',
      'kind': 'PENALTY_WAIVER',
      'amount': '50.00',
      'status': 'PENDING',
      'caller_can_approve': false,
      'is_own_request': true,
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AdjustmentApprovals(
            items: [waiver],
            canDecide: true,
            onDecide: (item, approve, note) async {},
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('adjustment_approve_4')), findsNothing);
    expect(find.byKey(const Key('adjustment_reject_4')), findsOneWidget);
    expect(
      find.textContaining('Talepten sonra işleyen gecikme tazminatı'),
      findsOneWidget,
    );
    expect(find.text('Geri çek'), findsOneWidget);
    expect(
      find.textContaining('Onay: site yöneticisi veya bağımsız denetçi'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('adjustment_reject_4')));
    await tester.pumpAndSettle();
    expect(find.text('Talebi geri çek'), findsOneWidget);
  });

  testWidgets('no approve button on the own correction request', (
    tester,
  ) async {
    // covers: SC-07-11-92
    final correction = AccrualCorrection.fromJson({
      'id': 3,
      'unit_id': '25',
      'due_id': '127',
      'period': 'Kasım 2026',
      'kind': 'CREDIT_NOTE',
      'amount': '200.00',
      'status': 'PENDING',
      'unit_label': 'A Blok D:4',
      'debtor_name': 'Ahmet Yılmaz',
      'caller_can_approve': false,
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: AccrualCorrectionCard(correction: correction)),
      ),
    );

    expect(find.textContaining('Daire: A Blok D:4'), findsOneWidget);
    expect(find.textContaining('Ahmet Yılmaz'), findsOneWidget);
    expect(find.textContaining('#127'), findsNothing);
    expect(find.byKey(const Key('correction_approve_3')), findsNothing);
    expect(find.byKey(const Key('correction_reject_3')), findsOneWidget);
  });

  testWidgets('a transfer share names the person, not an internal id (#2001)', (
    tester,
  ) async {
    final correction = AccrualCorrection.fromJson({
      'id': 4,
      'kind': 'RESPONSIBILITY_TRANSFER',
      'amount': '200.00',
      'status': 'PENDING',
      'replacement_shares': [
        {'debtor_type': 'OWNER', 'amount': '200.00', 'liable_person_id': 11},
      ],
      'share_names': ['Ayşe Demir'],
    });
    for (final width in [375.0, 1280.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: AccrualCorrectionCard(correction: correction),
            ),
          ),
        ),
      );

      expect(find.textContaining('Kat Maliki · Ayşe Demir'), findsOneWidget);
      expect(find.textContaining('Kişi #'), findsNothing);
    }
  });
}
