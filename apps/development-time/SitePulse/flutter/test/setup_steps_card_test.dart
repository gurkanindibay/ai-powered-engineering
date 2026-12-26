import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/ui/components/setup_steps_card.dart';

DuesPeriodItem _period(String id, {int accruedUnitsCount = 0}) => DuesPeriodItem(
  id: id,
  siteId: 's1',
  periodName: 'Eylül 2026',
  dueDate: DateTime(2026, 9, 28),
  status: 'ACTIVE',
  accruedUnitsCount: accruedUnitsCount,
);

void main() {
  final empty = ComplexCollectionSummary();

  group('hasNothingBilled', () {
    test('is false while the period list has not been received', () {
      expect(
        hasNothingBilled(empty, const [], periodsKnown: false),
        isFalse,
      );
    });

    test('is true for a loaded site with no amounts and no accrual', () {
      expect(
        hasNothingBilled(empty, [_period('p1')], periodsKnown: true),
        isTrue,
      );
    });

    test('is false once any period has accrued units', () {
      expect(
        hasNothingBilled(empty, [_period('p1', accruedUnitsCount: 3)], periodsKnown: true),
        isFalse,
      );
    });

    test('is false when there is expected money', () {
      final billed = ComplexCollectionSummary(totalExpected: Decimal.fromInt(100));
      expect(
        hasNothingBilled(billed, const [], periodsKnown: true),
        isFalse,
      );
    });
  });

  testWidgets('SetupStepsCard marks steps the site has already completed', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SetupStepsCard(hasFlats: true),
        ),
      ),
    );

    expect(find.textContaining('1) Daireleri ekleyin (tamamlandı)'), findsOneWidget);
    expect(find.textContaining('2) Kişileri ekleyin,'), findsOneWidget);
    expect(find.textContaining('İlk tahakkuku yapın'), findsOneWidget);
  });
}
