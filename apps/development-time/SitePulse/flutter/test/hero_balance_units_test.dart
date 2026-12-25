import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/hero_balance_card.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

void main() {
  // covers: SC-13-10-12
  testWidgets('an owner of two flats sees the other debt and can switch', (
    tester,
  ) async {
    MyUnit? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HeroBalanceCard(
              dues: DuesLiability(
                id: '',
                unitId: 'u-2',
                period: '',
                principalAmount: Decimal.zero,
                delayPenalty: Decimal.zero,
                totalAmount: Decimal.zero,
                dueDate: DateTime(2026, 11, 30),
                status: DebtStatus.paid,
              ),
              siteName: 'Site',
              unitName: 'A Blok D:2',
              unitId: 'u-2',
              isOffline: false,
              myUnits: [
                MyUnit(
                  unitId: 'u-2',
                  block: 'A Blok',
                  unitNo: 2,
                  outstanding: Decimal.zero,
                ),
                MyUnit(
                  unitId: 'u-4',
                  block: 'A Blok',
                  unitNo: 4,
                  outstanding: Decimal.parse('1522.50'),
                ),
              ],
              onSwitchUnit: (unit) => chosen = unit,
              onPayPressed: () {},
              onDetailPressed: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('1.522,50'), findsWidgets);
    expect(find.text('Bu dairede aktif aidat borcu yok'), findsOneWidget);
    expect(find.textContaining('Toplam Hesap Bakiyesi'), findsNothing);

    final other = find.textContaining('D:4');
    await tester.ensureVisible(other);
    await tester.tap(other);
    expect(chosen?.unitId, 'u-4');
  });
}
