import 'package:decimal/decimal.dart';

import 'dart:ui' show SemanticsFlag;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/navigation/sub_view.dart';
import 'package:sitepulse/ui/components/accountant/accountant_board_view.dart';
import 'package:sitepulse/ui/components/accountant/accountant_board_widgets.dart';
import 'package:sitepulse/ui/components/accountant/accountant_site_page.dart';
import 'package:sitepulse/ui/components/dues/dues_close_wizard.dart';
import 'package:sitepulse/ui/components/dues/month_check_labels.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/design_system/sp_filter_chip.dart';
import 'package:sitepulse/ui/navigation/app_routes.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse/ui/components/saas_admin_view.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/accountant_models.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import 'test_fixtures.dart';

class _FakeAccountantRepository implements AccountantRepository {
  final opened = <String>[];
  List<DuesPeriodItem> sitePeriods = [];

  List<AccountantBoardRow>? rows;

  @override
  Future<List<AccountantBoardRow>> board() async => rows ?? _defaultRows;

  final List<AccountantBoardRow> _defaultRows = [
    AccountantBoardRow.fromJson({
      'site_id': '1',
      'site_name': 'Akasya',
      'checklist_status': 'BLOCKED',
      'period_name': '2026-10',
      'blocked_checks': ['C6'],
      'days_overdue': 10,
      'close_due_date': '2026-11-10',
      'outstanding': '1610.20',
      'units_in_debt': 2,
      'month_accrued': '3000.30',
      'month_collected': '1400.10',
      'month_outstanding': '1600.20',
      'advance_balance': '1250.00',
      'months_awaiting_close': 1,
      'waiting_for_auditor': false,
    }),
    AccountantBoardRow.fromJson({
      'site_id': '2',
      'site_name': 'Begonya',
      'checklist_status': 'READY',
      'period_name': '2026-10',
      'period_id': 'p-2',
      'close_available': true,
      'outstanding': '389.80',
      'units_in_debt': 1,
      'months_awaiting_close': 2,
      'waiting_for_auditor': true,
      'year_end_due': 2025,
      'open_findings': ['2026-09'],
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

class _FakePeriodRepository implements PaymentsPhase3Repository {
  @override
  Future<SiteModeStatus> siteMode() async => throw Exception('unused');

  @override
  Future<CloseEvaluation> billingPeriodCloseChecks(String periodId) async =>
      CloseEvaluation(
        periodId: periodId,
        periodKey: '2026-11',
        canClose: false,
        checks: const [
          CloseCheckResult(
            checkId: 'C1',
            severity: 'BLOCKING',
            status: 'BLOCKED',
            message: 'C1',
            reasonRequired: false,
          ),
        ],
      );

  @override
  Future<List<PeriodSnapshot>> billingPeriodSnapshots(String periodId) async =>
      [
        PeriodSnapshot.fromJson({
          'snapshot_version': 1,
          'closed_by': 'accountant',
          'closed_at': '2026-11-02T10:00:00Z',
        }),
      ];

  @override
  Future<DuesPeriodCollection> billingPeriodCollection(String periodId) async =>
      DuesPeriodCollection.fromJson({'period_id': periodId});

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ExitQueueRepository extends _FakePeriodRepository {
  int loads = 0;

  @override
  Future<List<AdvanceExitSettlement>> advanceExitSettlements() async {
    loads++;
    return [];
  }
}

class _BankBlockedRepository extends _FakePeriodRepository {
  @override
  Future<CloseEvaluation> billingPeriodCloseChecks(String periodId) async =>
      CloseEvaluation(
        periodId: periodId,
        periodKey: '2026-11',
        canClose: false,
        checks: const [
          CloseCheckResult(
            checkId: 'C5',
            severity: 'BLOCKING',
            status: 'BLOCKED',
            message: 'C5',
            reasonRequired: false,
          ),
        ],
      );
}

class _BankLines implements PaymentsRepository {
  @override
  Future<List<ReconciliationQueueItem>> openBankLines() async => [
    ReconciliationQueueItem.fromJson({
      'match_id': '1',
      'transaction': {
        'transaction_id': 't1',
        'date': '2026-11-27',
        'amount': '500.00',
        'sender_name': 'Ali Veli',
      },
    }),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PushCounter extends NavigatorObserver {
  _PushCounter(this.onPush);

  final VoidCallback onPush;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => onPush();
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

  // covers: SC-07-21-92
  testWidgets('a width change does not open the year page a second time', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);
    final repository = _FakeAccountantRepository();
    final site = (await repository.board()).first;
    final view = ValueNotifier<String?>(null);
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [_PushCounter(() => opened++)],
        builder: (context, child) => SubViewScope(view: view, child: child!),
        home: AccountantSitePage(site: site, repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fiscal_year_open')));
    await tester.pumpAndSettle();
    opened = 0;

    tester.view.physicalSize = const Size(375, 812);
    await tester.pumpAndSettle();

    expect(opened, 0);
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
        .widgetList<SpFilterChip>(find.byType(SpFilterChip))
        .map((chip) => chip.label.split(' · ').first)
        .toList();
    expect(labels, [
      'Ocak 2027',
      'Aralık 2026',
      'Kasım 2026',
      'Ekim 2026',
      'Eylül 2026',
    ]);
  });

  testWidgets('shows the selected month below the pills', (tester) async {
    final repository = _FakeAccountantRepository()
      ..sitePeriods = [
        DuesPeriodItem(
          id: 'nov',
          siteId: '1',
          periodName: 'Kasım 2026',
          dueDate: DateTime(2026, 11, 28),
          status: 'ACTIVE',
        ),
        DuesPeriodItem(
          id: 'oct',
          siteId: '1',
          periodName: 'Ekim 2026',
          dueDate: DateTime(2026, 10, 28),
          status: 'CLOSED',
          reviewStatus: 'FINDING_RAISED',
        ),
      ];
    final site = (await repository.board()).first;
    await tester.pumpWidget(
      MaterialApp(
        home: AccountantSitePage(
          site: site,
          repository: repository,
          periodRepository: _FakePeriodRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(monthCheckWording('C1').$2), findsOneWidget);

    await tester.tap(find.byKey(const Key('accountant_period_oct')));
    await tester.pumpAndSettle();
    expect(find.text('Kapanış kaydı · v1'), findsOneWidget);
    expect(find.text('Bulgu bildirildi'), findsOneWidget);
    expect(find.text('Kapanış paketi v1 (PDF)'), findsOneWidget);
    expect(find.text(monthCheckWording('C1').$2), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a bank line blocker names the line and who acts', (
    tester,
  ) async {
    final repository = _FakeAccountantRepository()
      ..sitePeriods = [
        DuesPeriodItem(
          id: 'nov',
          siteId: '1',
          periodName: 'Kasım 2026',
          dueDate: DateTime(2026, 11, 28),
          status: 'ACTIVE',
        ),
      ];
    final site = (await repository.board()).first;
    await tester.pumpWidget(
      MaterialApp(
        home: AccountantSitePage(
          site: site,
          repository: repository,
          periodRepository: _BankBlockedRepository(),
          paymentsRepository: _BankLines(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('27.11.2026 · Ali Veli · ₺500,00'),
      findsOneWidget,
    );
    expect(find.textContaining('Site yöneticisi eşleştirir'), findsOneWidget);
  });

  test('the server role ACCOUNTANT signs in as an accountant', () {
    expect(UserRole.fromApi('ACCOUNTANT'), UserRole.accountant);
  });

  // covers: SC-07-18-06
  test('accountant sub-views are read from the URL', () {
    String? view(String path) => AppRoutes.accountantView(Uri(path: path));
    expect(view('/accountant/profile'), 'profile');
    expect(view('/accountant/sites/1'), 'sites/1');
    expect(view('/accountant/sites/1/finance'), 'sites/1/finance');
    expect(view('/accountant/sites/1/year'), 'sites/1/year');
    expect(view('/accountant/sites/x'), isNull);
    expect(view('/accountant/sites/1/other'), isNull);
    expect(view('/accountant/home'), isNull);
  });

  testWidgets('a site URL opens the site and closing it restores the board', (
    tester,
  ) async {
    final repository = _FakeAccountantRepository();
    final view = ValueNotifier<String?>('sites/2');
    addTearDown(view.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SubViewScope(
            view: view,
            child: SingleChildScrollView(
              child: AccountantBoardView(repository: repository),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(repository.opened, ['2']);
    expect(find.byType(AccountantSitePage), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(view.value, isNull);
  });

  // covers: SC-07-18-27
  testWidgets('waiting exit requests open the assigned site queue', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _FakeAccountantRepository()
      ..rows = [
        AccountantBoardRow.fromJson({
          'site_id': '2',
          'site_name': 'Begonya',
          'checklist_status': 'UP_TO_DATE',
          'pending_exit_settlements': 2,
        }),
        AccountantBoardRow.fromJson({
          'site_id': '3',
          'site_name': 'Akasya',
          'checklist_status': 'UP_TO_DATE',
          'pending_exit_settlements': 0,
        }),
      ];
    final payments = _ExitQueueRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccountantBoardView(
              repository: repository,
              periodRepository: payments,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Begonya · 2 talep'), findsOneWidget);
    expect(find.byKey(const Key('accountant_pending_exit_3')), findsNothing);
    await tester.tap(find.byKey(const Key('accountant_pending_exit_2')));
    await tester.pumpAndSettle();
    expect(repository.opened, ['2']);
    expect(payments.loads, 1);
    expect(find.text('Çıkış avans talepleri'), findsOneWidget);
  });

  // covers: SC-07-18-28
  testWidgets('the board counts pending corrections and reassignments', (
    tester,
  ) async {
    final repository = _FakeAccountantRepository()
      ..rows = [
        AccountantBoardRow.fromJson({
          'site_id': '2',
          'site_name': 'Begonya',
          'checklist_status': 'UP_TO_DATE',
          'pending_corrections': 1,
          'pending_payment_reassignments': 2,
        }),
        AccountantBoardRow.fromJson({
          'site_id': '3',
          'site_name': 'Akasya',
          'checklist_status': 'UP_TO_DATE',
        }),
      ];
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
    expect(find.text('Onayınızı bekleyenler (3)'), findsOneWidget);
    expect(find.text('Begonya · 1 düzeltme'), findsOneWidget);
    expect(find.text('Begonya · 2 aktarım'), findsOneWidget);
    expect(
      find.byKey(const Key('accountant_pending_corrections_3')),
      findsNothing,
    );
  });

  // covers: SC-07-18-32
  testWidgets(
    'board filter chips expose a checked radio group to assistive tech',
    (tester) async {
      final handle = tester.ensureSemantics();
      final repository = _FakeAccountantRepository();
      repository.rows = [(await repository.board()).first];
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
      final allFinder = find.bySemanticsLabel(RegExp(r'^Tümü \('));
      final all = tester.getSemantics(allFinder.first);
      expect(allFinder, findsOneWidget);
      expect(all.label, contains('Tümü'));
      expect(all.hasFlag(SemanticsFlag.isInMutuallyExclusiveGroup), isTrue);
      expect(all.hasFlag(SemanticsFlag.isChecked), isTrue);
      handle.dispose();
    },
  );

  // covers: SC-07-18-29
  testWidgets('disables board filters without matching sites', (tester) async {
    final repository = _FakeAccountantRepository();
    repository.rows = [(await repository.board()).first];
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

    final ready = find.byKey(const Key('accountant_filter_ready'));
    final blocked = find.byKey(const Key('accountant_filter_blocked'));
    expect(tester.widget<ChoiceChip>(ready).onSelected, isNull);
    expect(tester.widget<ChoiceChip>(blocked).onSelected, isNotNull);
    await tester.tap(ready, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Akasya'), findsOneWidget);
    await tester.tap(blocked);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(blocked).selected, isTrue);
  });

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

    // covers: SC-07-18-31
    expect(find.textContaining('Denetim bulgusu'), findsOneWidget);
    expect(find.text('2026-10 · 1 kontrol engelliyor'), findsOneWidget);
    expect(
      find.text('2026-10 kapanışı 10 gün gecikti (son gün 10.11.2026)'),
      findsOneWidget,
    );

    for (final (filter, shown, hidden) in [
      ('blocked', 'Akasya', 'Begonya'),
      ('ready', 'Begonya', 'Akasya'),
      ('waitingForAuditor', 'Begonya', 'Akasya'),
      ('yearEndDue', 'Begonya', 'Akasya'),
      ('finding', 'Bulgu bildirildi: 2026-09', 'Akasya'),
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

  Future<void> pumpBoard(
    WidgetTester tester,
    _FakeAccountantRepository repository,
    Size size,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
  }

  // covers: SC-07-18-15
  testWidgets('a missed automatic close names the unmet check', (tester) async {
    final repository = _FakeAccountantRepository()
      ..rows = [
        AccountantBoardRow.fromJson({
          'site_id': '1',
          'site_name': 'Akasya',
          'checklist_status': 'BLOCKED',
          'period_name': '2026-10',
          'blocked_checks': ['C6'],
          'days_overdue': 3,
          'close_due_date': '2026-11-10',
          'auto_close_date': '2026-11-10',
        }),
      ];
    await pumpBoard(tester, repository, const Size(375, 800));

    expect(
      find.text(
        'Otomatik kapanış tamamlanmadı: Bu ayın ödemeleri dağıtılmalı.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Otomatik kapanış 10.11.2026'), findsNothing);
  });

  // covers: SC-07-18-17, SC-07-18-18
  testWidgets('narrow site screen', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    DuesPeriodItem month(String id, String name, int number) => DuesPeriodItem(
      id: id,
      siteId: '1',
      periodName: name,
      dueDate: DateTime(2026, number, 28),
      status: 'ACTIVE',
    );
    final repository = _FakeAccountantRepository()
      ..sitePeriods = [
        month('nov', 'Kasım 2026', 11),
        month('sep', 'Eylül 2026', 9),
      ];
    final site = (await repository.board()).first;
    await tester.pumpWidget(
      MaterialApp(
        home: AccountantSitePage(
          site: site,
          repository: repository,
          periodRepository: _FakePeriodRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<SpFilterChip>(
            find.ancestor(
              of: find.textContaining('Eylül 2026 ·'),
              matching: find.byType(SpFilterChip),
            ),
          )
          .selected,
      isTrue,
    );
    expect(find.text('Engel'), findsOneWidget);
    final appBar = find.byType(AppBar);
    for (final id in ['fiscal_year_open', 'accountant_finance_hub']) {
      expect(find.byKey(Key(id)), findsOneWidget);
      expect(
        find.descendant(of: appBar, matching: find.byKey(Key(id))),
        findsNothing,
      );
    }
    expect(tester.takeException(), isNull);
  });

  // covers: SC-07-18-17
  testWidgets('waiting months', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccountantBoardSites(
              rows: [
                AccountantBoardRow.fromJson({
                  'site_id': '1',
                  'site_name': 'Akasya',
                  'checklist_status': 'READY',
                  'period_name': 'Eylül 2026',
                  'months_awaiting_close': 2,
                  'waiting_periods': ['Eylül 2026', 'Ekim 2026'],
                }),
              ],
              compare: false,
              onOpen: null,
              onClose: null,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Bekleyen aylar: Eylül 2026, Ekim 2026'), findsOneWidget);
  });

  // covers: SC-07-18-11
  testWidgets('shows totals and each site amounts on a phone', (tester) async {
    await pumpBoard(tester, _FakeAccountantRepository(), const Size(375, 800));

    expect(find.text(formatTry(Decimal.parse('2000.00'))), findsOneWidget);
    expect(find.text('3'), findsOneWidget, reason: 'months waiting');
    expect(find.text('Tüm siteler'), findsOneWidget);
    expect(find.text(formatTry(Decimal.parse('1610.20'))), findsOneWidget);
    expect(find.text('2 daire borçlu'), findsOneWidget);
    expect(
      find.text('2026-10 açığı: ${formatTry(Decimal.parse('1600.20'))}'),
      findsOneWidget,
    );
    expect(
      find.text('Avans bakiyesi: ${formatTry(Decimal.parse('1250.00'))}'),
      findsOneWidget,
    );
    expect(
      find.text(
        '2026-10 tahsilatı: ${formatTry(Decimal.parse('1400.10'))} / '
        '${formatTry(Decimal.parse('3000.30'))}',
      ),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byKey(const Key('accountant_close_1')), findsNothing);
    expect(find.byKey(const Key('accountant_close_2')), findsOneWidget);
    // The server's urgency order is kept.
    expect(
      tester.getTopLeft(find.text('Akasya')).dy,
      lessThan(tester.getTopLeft(find.text('Begonya')).dy),
    );
    expect(find.byKey(const Key('accountant_board_table')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compares many sites in a table on a wide screen', (
    tester,
  ) async {
    final repository = _FakeAccountantRepository()
      ..rows = [
        for (var i = 1; i <= 5; i++)
          AccountantBoardRow.fromJson({
            'site_id': '$i',
            'site_name': 'Site $i',
            'checklist_status': i == 1 ? 'BLOCKED' : 'READY',
            'period_name': '2026-10',
            'blocked_checks': i == 1 ? ['C6'] : <String>[],
            'days_overdue': i == 2 ? 9 : 0,
            'close_due_date': '2026-11-10',
            'close_available': i != 1,
            'outstanding': '${i * 100}.00',
            'month_accrued': '1000.00',
            'month_collected': '250.00',
          }),
      ];
    for (final size in [const Size(960, 800), const Size(1280, 800)]) {
      await pumpBoard(tester, repository, size);
      expect(find.byKey(const Key('accountant_board_table')), findsOneWidget);
      expect(find.text('Açık borç'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(5));
      expect(tester.takeException(), isNull);
    }
    await pumpBoard(tester, repository, const Size(375, 800));
    expect(find.byKey(const Key('accountant_board_table')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // covers: SC-07-18-12
  testWidgets('closes a month from the board with the wizard', (tester) async {
    final repository = _FakeAccountantRepository()
      ..sitePeriods = [
        DuesPeriodItem(
          id: 'p-2',
          siteId: '2',
          periodName: '2026-10',
          dueDate: DateTime(2026, 10, 28),
          status: 'ACTIVE',
        ),
      ];
    await pumpBoard(tester, repository, const Size(1200, 800));

    await tester.tap(find.byKey(const Key('accountant_close_2')));
    await tester.pumpAndSettle();

    expect(repository.opened, ['2']);
    expect(find.byType(DuesCloseWizardPage), findsOneWidget);
  });
}
