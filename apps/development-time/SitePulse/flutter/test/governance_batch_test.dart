import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/auditor_finding_page.dart';
import 'package:sitepulse/ui/payments/decision_detail_page.dart';
import 'package:sitepulse/ui/payments/expense_audit_lines.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

void main() {
  // covers: SC-07-25-27
  testWidgets('resolving a finding needs a note', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AuditorFindingPage(periodName: 'Eylül 2026', resolving: true),
      ),
    );
    FilledButton submit() => tester.widget(find.byType(FilledButton));
    expect(submit().onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Fatura eklendi');
    await tester.pump();
    expect(submit().onPressed, isNotNull);
  });

  // covers: SC-11-12-31
  testWidgets('a recorded decision shows its text without vote counts', (
    tester,
  ) async {
    final decision = DecisionItem.fromJson(const {
      'decision_number': 1,
      'title': 'Yıl sonu',
      'outcome': 'ACCEPTED',
      'rule': 'RECORDED',
      'text': 'Gelir ve gider tabloları onaylandı.',
      'yes_count': 0,
      'no_count': 0,
      'fiscal_year': 2026,
    });
    await tester.pumpWidget(
      MaterialApp(home: DecisionDetailPage(decision: decision)),
    );
    expect(find.text('Gelir ve gider tabloları onaylandı.'), findsOneWidget);
    expect(find.text('Mali yıl: 2026'), findsOneWidget);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => decisionBookRow(context, decision),
          ),
        ),
      ),
    );
    expect(find.textContaining('2026 mali yılı onayı'), findsOneWidget);
    expect(find.textContaining('Oylar:'), findsNothing);
  });

  // covers: SC-10-05-05
  test('an expense lists its signatures, the missing one and the reason', () {
    final base = {
      'id': 1,
      'total_amount': '6000.00',
      'open_amount': '6000.00',
      'status': 'PENDING_APPROVAL',
      'may_approve': false,
      'needs_auditor': true,
      'signatures': [
        {'name': 'Ayşe Demir', 'role': 'SITE_MANAGER'},
      ],
    };
    final pending = ExpenseItem.fromJson(base);
    expect(pending.mayApprove, isFalse);
    expect(pending.total, Decimal.parse('6000'));
    expect(expenseAuditLines(pending), [
      'Onaylayan: Ayşe Demir (Yönetici)',
      'Bekleniyor: denetçi onayı',
    ]);
    final rejected = ExpenseItem.fromJson({
      ...base,
      'status': 'REJECTED',
      'signatures': <Object>[],
      'needs_auditor': false,
      'rejection_reason': 'Tutar hatalı',
      'rejected_by_name': 'Ali Kaya',
    });
    expect(expenseAuditLines(rejected), [
      'Reddeden: Ali Kaya · Gerekçe: Tutar hatalı',
    ]);

    // covers: SC-11-07-12
    final selfApproved = ExpenseItem.fromJson({
      ...base,
      'status': 'APPROVED',
      'needs_auditor': false,
      'signatures': [
        {
          'name': 'Ayşe Demir',
          'role': 'SITE_MANAGER',
          'self_approved': true,
        },
      ],
    });
    expect(selfApproved.signatures.single.selfApproved, isTrue);
    expect(expenseAuditLines(selfApproved), [
      'Onaylayan: Ayşe Demir (Yönetici, tek yönetici onayı)',
    ]);
  });
}
