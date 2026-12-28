import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/auto_close_attention_card.dart';
import 'package:sitepulse/ui/components/dues/reopen_status_widgets.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) =>
      tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));

  // covers: SC-07-19-13
  testWidgets('a waiting reopen request replaces the request button', (
    tester,
  ) async {
    var withdrawn = false;
    await pump(
      tester,
      ReopenRequestStatus(
        periodId: '1',
        pending: const [
          PeriodReopenRequest(
            id: '7',
            periodId: '1',
            periodName: 'Eylül 2026',
            reason: 'Eksik fatura sonradan geldi',
            requestedBy: 'Muhasebeci',
            status: 'PENDING',
            requestedByCaller: true,
          ),
        ],
        onRequest: () {},
        onWithdraw: (_) => withdrawn = true,
      ),
    );

    expect(find.text('AÇMA BEKLİYOR'), findsOneWidget);
    expect(find.text('Neden: Eksik fatura sonradan geldi'), findsOneWidget);
    expect(find.text('Yeniden açma iste'), findsNothing);
    await tester.tap(find.text('İsteği geri çek'));
    expect(withdrawn, isTrue);
  });

  // covers: SC-07-19-17
  testWidgets('the latest reopen decision is shown', (tester) async {
    PeriodReopenRequest rejected(String id, int asked, int decided) =>
        PeriodReopenRequest(
          id: id,
          periodId: '1',
          periodName: 'Eylül 2026',
          reason: 'Fatura',
          requestedBy: 'Muhasebeci',
          status: 'REJECTED',
          requestedByCaller: true,
          requestedAt: DateTime(2026, 10, asked),
          decidedAt: DateTime(2026, 10, decided),
          decisionNote: 'not $id',
        );
    await pump(
      tester,
      ReopenRequestStatus(
        periodId: '1',
        pending: const [],
        decided: [rejected('first', 1, 9), rejected('second', 2, 3)],
        onRequest: () {},
        onWithdraw: (_) {},
      ),
    );

    expect(find.textContaining('not first'), findsOneWidget);
    expect(find.textContaining('not second'), findsNothing);
  });

  // covers: SC-07-15-10
  testWidgets('the accountant reads why the automatic close did not run', (
    tester,
  ) async {
    await pump(
      tester,
      AutoCloseAttentionCard(
        attention: AutoCloseAttention.earlierPeriodStillOpen,
        period: DuesPeriodItem(
          id: '2',
          siteId: '1',
          periodName: 'Ekim 2026',
          dueDate: DateTime(2026, 10, 15),
          accountantCloses: true,
        ),
        check: null,
        closeInFlight: false,
        viewerIsAccountant: true,
      ),
    );

    expect(find.text('Otomatik kapanış tamamlanmadı · Ekim 2026'), findsOneWidget);
    expect(find.textContaining('Daha eski bir dönem açık'), findsOneWidget);
    expect(find.textContaining('atanmış muhasebeci'), findsNothing);
    expect(find.text('Kapanış kontrollerini gör'), findsNothing);
  });
}
