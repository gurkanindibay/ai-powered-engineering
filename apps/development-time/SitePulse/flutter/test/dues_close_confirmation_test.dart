import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/dues_close_wizard.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

void main() {
  // covers: SC-07-12-36
  testWidgets('confirmation shows each close summary and reopening rules', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final periods = [
      for (final (id, month, name) in [
        ('p1', 9, 'September 2026'),
        ('p2', 10, 'October 2026'),
        ('p3', 11, 'November 2026'),
      ])
        DuesPeriodItem(
          id: id,
          siteId: 's1',
          periodName: name,
          dueDate: DateTime(2026, month, 28),
          status: 'ACTIVE',
        ),
    ];
    final amounts = [
      (
        Decimal.parse('1000.25'),
        Decimal.parse('400.10'),
        Decimal.parse('600.15'),
      ),
      (
        Decimal.parse('2000.50'),
        Decimal.parse('1100.20'),
        Decimal.parse('900.30'),
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: DuesCloseWizardPage(
          period: periods.last,
          periodsToClose: periods,
          summaries: {
            for (var i = 0; i < amounts.length; i++)
              periods[i].id: DuesPeriodSummary(
                periodId: periods[i].id,
                accrued: amounts[i].$1,
                collected: amounts[i].$2,
                outstanding: amounts[i].$3,
                unitsOwing: 1,
              ),
          },
          evaluations: {
            for (final period in periods)
              period.id: CloseEvaluation(
                periodId: period.id,
                periodKey: period.periodName,
                canClose: true,
                checks: const [],
              ),
          },
          onClose: (_, _) async => const CloseWizardResult.closed('Done'),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('period_close_next_p3')));
    await tester.pumpAndSettle();

    for (var i = 0; i < amounts.length; i++) {
      expect(find.text(periods[i].periodName), findsOneWidget);
      expect(
        find.text('Tahakkuk: ${formatTry(amounts[i].$1)}'),
        findsOneWidget,
      );
      expect(
        find.text('Tahsil edilen: ${formatTry(amounts[i].$2)}'),
        findsOneWidget,
      );
      expect(
        find.text('Kalan borç: ${formatTry(amounts[i].$3)}'),
        findsOneWidget,
      );
    }
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('Dönem özeti şu an yüklenemedi.'), findsOneWidget);
    expect(
      find.textContaining('gerekçeli istek ve onay gerekir'),
      findsOneWidget,
    );
    expect(
      find.textContaining('aynı istekle birlikte yeniden açılır'),
      findsOneWidget,
    );
    expect(find.textContaining('kilitli mali yıllar'), findsOneWidget);
    expect(find.byKey(const Key('period_close_confirm_p3')), findsOneWidget);
  });
}
