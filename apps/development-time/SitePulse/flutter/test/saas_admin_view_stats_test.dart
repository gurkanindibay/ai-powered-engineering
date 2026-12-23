import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/saas_admin_view.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

Widget _host(DashboardController c) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SaasAdminView(controller: c, onAddSiteTap: () {}),
        ),
      ),
    );

void main() {
  testWidgets('renders live stats instead of hardcoded constants', (tester) async {
    final controller = DashboardController(isTestMode: true);
    controller.setSaasSitesForTesting(const []);
    controller.setSaasStatsForTesting(SaasGlobalStats(
      totalSites: 3,
      activeSites: 2,
      totalUnits: 57,
      monthlyCollectionVolume: Decimal.parse('123456.78'),
      collectedAmount: Decimal.parse('61728.39'),
      overdueAmount: Decimal.parse('1000.50'),
    ));
    await tester.pumpWidget(_host(controller));

    expect(find.text('57 Daire'), findsOneWidget);
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text('Toplam Tahakkuk Hacmi'), findsOneWidget);
    expect(find.text('Platform Hacmi'), findsNothing);
    expect(find.textContaining('123.456,78'), findsOneWidget);
    expect(find.textContaining('61.728,39'), findsOneWidget);
    expect(find.textContaining('1.000,50'), findsOneWidget);
    expect(find.text('%50,0'), findsOneWidget);
    expect(find.textContaining('/ay'), findsNothing);
    expect(find.textContaining('240.000'), findsNothing);
    expect(find.textContaining('99.98'), findsNothing);
    expect(find.text('Uptime'), findsNothing);
  });

  testWidgets('zero-site state shows zeros', (tester) async {
    // covers: SC-03-02-03
    final controller = DashboardController(isTestMode: true);
    controller.setSaasSitesForTesting(const []);
    controller.setSaasStatsForTesting(SaasGlobalStats(
      totalSites: 0,
      activeSites: 0,
      totalUnits: 0,
      monthlyCollectionVolume: Decimal.zero,
    ));
    await tester.pumpWidget(_host(controller));

    expect(find.text('0 Daire'), findsOneWidget);
    expect(find.text('0 / 0'), findsOneWidget);
    expect(find.textContaining('0,00'), findsWidgets);
    expect(find.text('Kayıtlı Site Bulunamadı'), findsOneWidget);
  });

  test('SaasGlobalStats.fromJson parses decimals exactly', () {
    final s = SaasGlobalStats.fromJson({
      'total_sites': 1,
      'active_sites': 1,
      'total_units': 4,
      'monthly_collection_volume': '1000.10',
    });
    expect(s.monthlyCollectionVolume, Decimal.parse('1000.10'));
    expect(s.totalUnits, 4);
  });
}
