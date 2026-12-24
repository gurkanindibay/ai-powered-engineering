import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/hero_balance_card.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dialogs/resident_dues_dialogs.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

DuesLiability _month(
  String period,
  String amount, {
  required DebtStatus status,
  required DateTime dueDate,
  int daysOverdue = 0,
}) => DuesLiability(
  id: period,
  unitId: 'unit-2',
  period: period,
  principalAmount: Decimal.parse(amount),
  delayPenalty: Decimal.zero,
  totalAmount: status == DebtStatus.paid ? Decimal.zero : Decimal.parse(amount),
  dueDate: dueDate,
  daysOverdue: daysOverdue,
  status: status,
);

// The order the server returns: the paid month first (#1668).
final _dues = [
  _month('Eylül 2026', '1675.00', status: DebtStatus.paid, dueDate: DateTime(2026, 9, 15)),
  _month('Kasım 2026', '1522.50', status: DebtStatus.overdue, dueDate: DateTime(2026, 11, 15), daysOverdue: 39),
  _month('Ekim 2026', '1600.00', status: DebtStatus.overdue, dueDate: DateTime(2026, 10, 15), daysOverdue: 70),
];

void main() {
  // covers: SC-01-04-07
  test('the home card amount is every unpaid month, not the first record', () {
    final controller = DashboardController(isTestMode: true)
      ..setDuesForTesting(_dues);
    addTearDown(controller.dispose);

    final owed = controller.primaryDues;

    expect(owed.totalAmount, Decimal.parse('3122.50'));
    expect(owed.daysOverdue, 70);
    expect(owed.status, DebtStatus.overdue);
    expect(owed.period, 'Ekim 2026 – Kasım 2026');
  });

  test('nothing is owed once every month is paid', () {
    final controller = DashboardController(isTestMode: true)
      ..setDuesForTesting([_dues.first]);
    addTearDown(controller.dispose);

    expect(controller.primaryDues.totalAmount, Decimal.zero);
  });

  testWidgets('a tenant with overdue months is asked to pay them all', (tester) async {
    final controller = DashboardController(isTestMode: true)
      ..setDuesForTesting(_dues);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HeroBalanceCard(
              dues: controller.primaryDues,
              showOwnerBadge: false,
              siteName: 'Begonya Sitesi',
              unitName: 'A Blok D:2',
              isOffline: false,
              onPayPressed: () {},
              onDetailPressed: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('3.122,50'), findsWidgets);
    expect(find.text('Hemen Öde'), findsOneWidget);
    expect(find.text('Aktif Aidat Borcu Bulunmuyor'), findsNothing);
    expect(find.text('Kat Maliki Sorumluluğunda'), findsNothing);
  });

  testWidgets('the debt detail lists each unpaid month and their total', (tester) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = DashboardController(isTestMode: true)
      ..setDuesForTesting(_dues);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDuesDetailDialog(context, controller, controller.primaryDues),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('• Dönem: Ekim 2026'), findsOneWidget);
    expect(find.text('• Dönem: Kasım 2026'), findsOneWidget);
    expect(find.textContaining('2 dönemin toplamı'), findsOneWidget);
    expect(find.textContaining('3.122,50'), findsOneWidget);
  });
}
