import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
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
    expect(owed.period, 'Ekim–Kasım 2026');
  });

  test('open period range omits repeated AÇIK status tags', () {
    final dues = [
      DuesLiability(
        id: 'd1',
        unitId: 'unit-2',
        period: 'Ekim 2026',
        periodStatus: 'ACTIVE',
        principalAmount: Decimal.parse('1000.00'),
        delayPenalty: Decimal.zero,
        totalAmount: Decimal.parse('1000.00'),
        dueDate: DateTime(2026, 10, 15),
        status: DebtStatus.overdue,
      ),
      DuesLiability(
        id: 'd2',
        unitId: 'unit-2',
        period: 'Kasım 2026',
        periodStatus: 'ACTIVE',
        principalAmount: Decimal.parse('1000.00'),
        delayPenalty: Decimal.zero,
        totalAmount: Decimal.parse('1000.00'),
        dueDate: DateTime(2026, 11, 15),
        status: DebtStatus.overdue,
      ),
    ];
    final controller = DashboardController(isTestMode: true)
      ..setDuesForTesting(dues);
    addTearDown(controller.dispose);

    expect(controller.primaryDues.period, 'Ekim–Kasım 2026');
    expect(controller.primaryDues.period, isNot(contains('AÇIK')));
  });

  test('the card total equals the total_debt the server reports', () async {
    const unit = ApartmentUnit(
      id: 'unit-2', siteId: 'site-a', siteName: 'Site A', block: 'A',
      unitNo: 2, floor: 1, landShare: 1, ownerName: 'Owner', tenantName: 'Tenant',
    );
    Map<String, dynamic> month(String id, String total, String status) => {
      'id': id, 'period': id, 'principal_amount': '1600.00',
      'delay_penalty': '0.00', 'total_amount': total,
      'due_date': '2026-10-15', 'days_overdue': 0, 'status': status,
    };
    // Shaped like the dashboard response: a paid month and a partly paid one.
    final payload = {
      'dues': [
        month('Eylül 2026', '0.00', 'PAID'),
        month('Ekim 2026', '600.00', 'OVERDUE'),
        month('Kasım 2026', '1522.50', 'OVERDUE'),
      ],
      'total_debt': '2122.50',
    };
    final transport = ApiClient.transport;
    addTearDown(() => ApiClient.transport = transport);
    ApiClient.transport = MockClient(
      (request) async => http.Response.bytes(
        utf8.encode(jsonEncode(payload)),
        200,
        request: request,
      ),
    );
    final controller = DashboardController(isTestMode: true)
      ..setActiveUnitForTesting(unit);
    addTearDown(controller.dispose);

    await controller.fetchResidentDashboard('unit-2');

    expect(
      controller.primaryDues.totalAmount,
      Decimal.parse(payload['total_debt']! as String),
    );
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

  // covers: SC-01-04-08
  testWidgets('an unpaid charge without a late fee is never shown as settled', (
    tester,
  ) async {
    for (final entry in {
      DebtStatus.pending: 'Ödeme bekliyor',
      DebtStatus.overdue: 'Vadesi geçti',
    }.entries) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: HeroBalanceCard(
                dues: DuesLiability(
                  id: 'd1',
                  unitId: 'u1',
                  period: '2026-12',
                  principalAmount: Decimal.parse('1500.50'),
                  delayPenalty: Decimal.zero,
                  totalAmount: Decimal.parse('1500.50'),
                  dueDate: DateTime(2026, 12, 15),
                  status: entry.key,
                ),
                siteName: 'Begonya Sitesi',
                unitName: 'A Blok D:4',
                isOffline: false,
                onPayPressed: () {},
                onDetailPressed: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
      expect(find.text('Güncel — Borç Yok'), findsNothing);
      expect(find.text('Kat Maliki Sorumluluğunda'), findsNothing);
    }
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
