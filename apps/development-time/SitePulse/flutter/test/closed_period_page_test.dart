import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/ui/components/dues/closed_period_page.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _Repository implements PaymentsPhase3Repository {
  @override
  Future<List<PeriodSnapshot>> billingPeriodSnapshots(String periodId) async =>
      [
        PeriodSnapshot(
          version: 1,
          closedBy: 'A',
          closedAt: DateTime.utc(2026),
          accrued: Decimal.parse('100'),
          collected: Decimal.parse('20'),
          outstanding: Decimal.parse('80'),
          corrections: Decimal.zero,
        ),
        PeriodSnapshot(
          version: 2,
          closedBy: 'B',
          closedAt: DateTime.utc(2026, 2),
          accrued: Decimal.parse('125'),
          collected: Decimal.parse('30'),
          outstanding: Decimal.parse('95'),
          corrections: Decimal.zero,
        ),
      ];

  @override
  Future<DuesPeriodCollection> billingPeriodCollection(String periodId) async =>
      DuesPeriodCollection(
        periodId: periodId,
        accrued: Decimal.parse('125'),
        collectedByClose: Decimal.parse('30'),
        collectedAfterClose: Decimal.parse('7'),
        lateFeesAfterClose: Decimal.zero,
        correctionsAfterClose: Decimal.zero,
        currentOutstanding: Decimal.parse('88'),
        unitsOwing: 1,
        collectedPercent: Decimal.zero,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // covers: SC-07-12-80, SC-07-12-81
  testWidgets(
    'separates frozen and live amounts and displays version differences',
    (tester) async {
      final period = DuesPeriodItem(
        id: 'p1',
        siteId: 's1',
        periodName: '2026-01',
        dueDate: DateTime(2026),
        status: 'CLOSED',
        reviewStatus: 'REVIEWED',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ClosedPeriodPage(period: period, repository: _Repository()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kapanışta (sabit)'), findsOneWidget);
      expect(find.text('Kapanıştan sonra (güncel)'), findsOneWidget);
      expect(find.text('İncelendi'), findsOneWidget);
      final closedAt = DateFormat('dd.MM.yyyy HH:mm').format(DateTime.utc(2026, 2).toLocal());
      expect(find.textContaining('Kapatan: B · $closedAt'), findsOneWidget);
      expect(find.textContaining('v1 farkı:'), findsOneWidget);
      expect(find.textContaining('v1 farkı: Tahakkuk ₺25,00'), findsOneWidget);
      expect(find.textContaining('Tahakkuk: ₺100,00'), findsOneWidget);
      expect(find.textContaining('Tahakkuk: ₺125,00'), findsWidgets);
      expect(find.textContaining('Tahsil: ₺7,00'), findsOneWidget);
    },
  );
}
