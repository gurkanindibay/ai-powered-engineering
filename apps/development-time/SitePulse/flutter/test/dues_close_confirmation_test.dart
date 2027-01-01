import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/dues_close_wizard.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';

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
                unitsOwing: i + 1,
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
      expect(find.text('Borcu olan daire sayısı: ${i + 1}'), findsOneWidget);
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
    expect(find.textContaining('Kilitli mali yıllar'), findsOneWidget);
    // covers: SC-07-15-14
    expect(
      find.textContaining('• Ödenmemiş aidatlar sonraki döneme devredilir.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('period_close_confirm_p3')), findsOneWidget);
  });

  testWidgets('single-period confirmation does not repeat the period heading', (
    tester,
  ) async {
    final period = DuesPeriodItem(
      id: 'p1',
      siteId: 's1',
      periodName: 'September 2026',
      dueDate: DateTime(2026, 9, 28),
      status: 'ACTIVE',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: DuesCloseWizardPage(
          period: period,
          periodsToClose: [period],
          summaries: {
            period.id: DuesPeriodSummary(
              periodId: period.id,
              accrued: Decimal.parse('1000'),
              collected: Decimal.parse('400'),
              outstanding: Decimal.parse('600'),
              unitsOwing: 3,
            ),
          },
          evaluations: {
            period.id: CloseEvaluation(
              periodId: period.id,
              periodKey: '2026-09',
              canClose: true,
              checks: const [],
            ),
          },
          onClose: (_, _) async => const CloseWizardResult.closed('Done'),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('period_close_next_p1')));
    await tester.pumpAndSettle();

    expect(find.text('Kapatılacak: September 2026'), findsOneWidget);
    expect(find.text('September 2026'), findsNothing);
    expect(find.text('Borcu olan daire sayısı: 3'), findsOneWidget);
    expect(find.byKey(const Key('period_close_confirm_p1')), findsOneWidget);
  });

  // covers: SC-07-15-12
  testWidgets(
    're-closing shows the previous version difference before closing',
    (tester) async {
      final period = DuesPeriodItem(
        id: 'p1',
        siteId: 's1',
        periodName: 'Ekim 2026',
        dueDate: DateTime(2026, 10, 28),
        status: 'REOPENED',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: DuesCloseWizardPage(
            period: period,
            periodsToClose: [period],
            summaries: {
              period.id: DuesPeriodSummary(
                periodId: period.id,
                accrued: Decimal.parse('1250'),
                collected: Decimal.parse('500'),
                outstanding: Decimal.parse('750'),
                unitsOwing: 2,
              ),
            },
            evaluations: {
              period.id: CloseEvaluation(
                periodId: period.id,
                periodKey: '2026-10',
                canClose: true,
                checks: const [],
              ),
            },
            previousSnapshots: {
              period.id: PeriodSnapshot(
                version: 1,
                closedBy: 'A',
                closedAt: DateTime.utc(2026, 11),
                accrued: Decimal.parse('1000'),
                collected: Decimal.parse('400'),
                outstanding: Decimal.parse('600'),
                corrections: Decimal.zero,
              ),
            },
            onClose: (_, _) async => const CloseWizardResult.closed('Done'),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('period_close_next_p1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('period_close_change_note_p1')),
        'Late supplier invoice added',
      );
      await tester.tap(find.byKey(const Key('period_close_next_p1')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          'v1 → v2: Tahakkuk ₺1.000,00 → ₺1.250,00 (fark ₺250,00)',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Tahsil ₺400,00 → ₺500,00'), findsOneWidget);
      expect(find.byKey(const Key('period_close_confirm_p1')), findsOneWidget);
    },
  );
}
