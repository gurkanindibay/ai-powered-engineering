import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/accountant/accountant_board_view.dart';
import 'package:sitepulse/ui/components/accountant/accountant_site_page.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse/ui/components/saas_admin_view.dart';
import 'package:sitepulse_domain/domain/models/accountant_models.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';

import 'test_fixtures.dart';

class _FakeAccountantRepository implements AccountantRepository {
  final opened = <String>[];
  List<DuesPeriodItem> sitePeriods = [];

  @override
  Future<List<AccountantBoardRow>> board() async => [
    AccountantBoardRow.fromJson({
      'site_id': '1',
      'site_name': 'Akasya',
      'checklist_status': 'BLOCKED',
      'period_name': '2026-10',
      'blocked_checks': ['C6'],
      'days_overdue': 10,
      'waiting_for_auditor': false,
    }),
    AccountantBoardRow.fromJson({
      'site_id': '2',
      'site_name': 'Begonya',
      'checklist_status': 'READY',
      'period_name': '2026-10',
      'waiting_for_auditor': true,
      'year_end_due': 2025,
    }),
  ];

  @override
  Future<void> openSite(String siteId) async => opened.add(siteId);

  @override
  Future<List<DuesPeriodItem>> periods(String? siteId) async => sitePeriods;

  @override
  Future<DuesPeriodSummary?> periodSummary(String periodId) async => null;

  @override
  Future<void> reviewPeriod(
    String periodId,
    String status, {
    String? comment,
  }) async {}
}

void main() {
  // covers: SC-07-18-08
  testWidgets('accountant opens the board without unrelated navigation', (
    tester,
  ) async {
    final controller = DashboardController(startAuthenticated: false);
    controller.loadTestFixtures();
    controller.loginAs(role: UserRole.accountant);
    addTearDown(controller.dispose);
    addTearDown(tester.view.reset);
    for (final size in [const Size(1200, 800), const Size(400, 800)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(controller: controller, selectedTab: 1),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AccountantBoardView), findsOneWidget);
      expect(find.text('Sakinler & Malikler'), findsNothing);
      expect(find.text('Platform Yönetimi'), findsNothing);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(BottomNavigationBar), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('auditor opens finance home for an outdated tab', (tester) async {
    final controller = DashboardController(startAuthenticated: false);
    controller.loadTestFixtures();
    controller.loginAs(role: UserRole.auditor);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: DashboardScreen(controller: controller, selectedTab: 1),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Finans Masası'), findsOneWidget);
    expect(find.byType(SaasAdminView), findsNothing);
    expect(find.text('Sakinler & Malikler'), findsNothing);
  });

  testWidgets('site periods appear newest first across years', (tester) async {
    final repository = _FakeAccountantRepository();
    repository.sitePeriods = [
      for (final (name, year, month) in [
        ('Eylül 2026', 2026, 9),
        ('Aralık 2026', 2026, 12),
        ('Ocak 2027', 2027, 1),
        ('Ekim 2026', 2026, 10),
        ('Kasım 2026', 2026, 11),
      ])
        DuesPeriodItem(
          id: name,
          siteId: '1',
          periodName: name,
          dueDate: DateTime(year, month, 28),
          status: 'CLOSED',
        ),
    ];
    final site = (await repository.board()).first;
    await tester.pumpWidget(
      MaterialApp(
        home: AccountantSitePage(site: site, repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    final labels = tester
        .widgetList<SpStatusBadge>(find.byType(SpStatusBadge))
        .map((badge) => badge.label.split(' · ').first)
        .toList();
    expect(labels, [
      'Ocak 2027',
      'Aralık 2026',
      'Kasım 2026',
      'Ekim 2026',
      'Eylül 2026',
    ]);
  });

  test('the server role ACCOUNTANT signs in as an accountant', () {
    expect(UserRole.fromApi('ACCOUNTANT'), UserRole.accountant);
  });

  // covers: SC-07-18-06
  testWidgets('filters the board and opens a site', (tester) async {
    final repository = _FakeAccountantRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccountantBoardView(repository: repository),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2026-10 · 1 kontrol engelliyor'), findsOneWidget);
    expect(find.text('10 gün gecikti'), findsOneWidget);

    for (final (filter, shown, hidden) in [
      ('blocked', 'Akasya', 'Begonya'),
      ('ready', 'Begonya', 'Akasya'),
      ('waitingForAuditor', 'Begonya', 'Akasya'),
      ('yearEndDue', 'Begonya', 'Akasya'),
    ]) {
      await tester.tap(find.byKey(Key('accountant_filter_$filter')));
      await tester.pumpAndSettle();
      expect(find.text(shown), findsOneWidget, reason: filter);
      expect(find.text(hidden), findsNothing, reason: filter);
    }

    await tester.tap(find.byKey(const Key('accountant_open_2')));
    await tester.pumpAndSettle();
    expect(repository.opened, ['2']);
    expect(find.text('Bu sitede henüz dönem yok.'), findsOneWidget);
  });
}
