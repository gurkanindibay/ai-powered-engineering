import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/close_month_card.dart';
import 'package:sitepulse/ui/components/dues/dues_close_wizard.dart';
import 'package:sitepulse/ui/components/dues/site_mode_switch.dart';
import 'package:sitepulse/ui/components/dues/billing_period_close_controller.dart';
import 'package:sitepulse/ui/components/year_close/simple_mode_year_card.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _Repository extends Fake implements PaymentsPhase3Repository {
  _Repository({this.simple = true, this.taskDue = false});

  bool simple;
  final bool taskDue;
  int evaluations = 0;

  SiteModeStatus get _status => SiteModeStatus(
    isSimple: simple,
    periodTaskDue: taskDue || !simple,
    autoCloseEnabled: simple,
    canSwitch: true,
  );

  @override
  Future<SiteModeStatus> siteMode() async => _status;

  @override
  Future<SiteModeStatus> updateSiteMode({required bool simple}) async {
    this.simple = simple;
    return _status;
  }

  @override
  Future<CloseEvaluation> billingPeriodCloseChecks(String periodId) async {
    evaluations += 1;
    return CloseEvaluation(
      periodId: periodId,
      periodKey: '2026-10',
      canClose: true,
      checks: [
        for (final (id, severity, status) in [
          ('C1', 'BLOCKING', 'PASSED'),
          ('C6', 'BLOCKING', 'PASSED'),
          ('C9', 'WARNING', 'WARNING'),
        ])
          CloseCheckResult(
            checkId: id,
            severity: severity,
            status: status,
            message: id,
            reasonRequired: status == 'WARNING',
          ),
      ],
    );
  }
}

class _NoMode extends _Repository {
  @override
  Future<SiteModeStatus> siteMode() async => throw Exception('unavailable');
}

class _Years extends Fake implements FiscalYearRepository {
  int reads = 0;

  @override
  Future<List<FiscalYearOverview>> fiscalYearTimeline() async => [
    if (++reads > 0)
      FiscalYearOverview(
        year: 2026,
        state: 'OPEN',
        closedMonthCount: 9,
        months: [
          for (var month = 1; month <= 12; month++)
            FiscalYearMonth(
              periodKey: '2026-${month.toString().padLeft(2, '0')}',
              periodId: 'm$month',
              status: month <= 9 ? 'CLOSED' : 'ACTIVE',
            ),
        ],
      ),
  ];
}

final _period = DuesPeriodItem(
  id: 'p1',
  siteId: 's1',
  periodName: 'Ekim 2026',
  dueDate: DateTime(2026, 10, 28),
  status: 'ACTIVE',
);

final _host = CloseWizardHost(
  loadSummary: (_) async => null,
  loadPeriods: () async {},
  loadOverview: () async {},
);

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.binding.setSurfaceSize(const Size(1200, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openWizard(WidgetTester tester, _Repository repository) async {
  await _pump(
    tester,
    CloseMonthCard(periods: [_period], host: _host, repository: repository),
  );
  await tester.tap(find.byKey(const Key('cockpit_close_month')));
  await tester.pumpAndSettle();
}

void main() {
  // covers: SC-07-23-12
  testWidgets(
    'SM-4 a simple-mode wizard lists only failing and warning checks',
    (tester) async {
      await _openWizard(tester, _Repository(taskDue: true));

      expect(find.text('Açık itiraz var.'), findsOneWidget);
      expect(find.text('Bu ayın ödemeleri dağıtıldı.'), findsNothing);
      expect(find.text('2 kontrol geçti.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('period_close_passed_p1')));
      await tester.pumpAndSettle();
      expect(find.text('Bu ayın ödemeleri dağıtıldı.'), findsNothing);
    },
  );

  // covers: SC-07-23-13
  testWidgets('SM-4 a standard-mode wizard opens its passed checks', (
    tester,
  ) async {
    await _openWizard(tester, _Repository(simple: false));

    expect(find.text('Açık itiraz var.'), findsOneWidget);
    expect(find.text('Bu ayın ödemeleri dağıtıldı.'), findsNothing);
    await tester.tap(find.byKey(const Key('period_close_passed_p1')));
    await tester.pumpAndSettle();
    expect(find.text('Bu ayın ödemeleri dağıtıldı.'), findsOneWidget);
  });

  // covers: SC-07-23-14
  testWidgets('FB-1 a waiting simple-mode site shows the year, not a task', (
    tester,
  ) async {
    final repository = _Repository();
    await _pump(
      tester,
      Column(
        children: [
          SimpleModeYearCard(repository: repository, fiscalYears: _Years()),
          CloseMonthCard(
            periods: [_period],
            host: _host,
            repository: repository,
          ),
        ],
      ),
    );

    expect(find.byKey(const Key('cockpit_year_card')), findsOneWidget);
    expect(find.textContaining('Oca 2026'), findsOneWidget);
    expect(find.textContaining('Ara 2026'), findsOneWidget);
    expect(find.byKey(const Key('cockpit_close_month')), findsNothing);
    expect(repository.evaluations, 0);
  });

  testWidgets('a standard-mode strip follows months closed on the screen', (
    tester,
  ) async {
    final repository = _Repository(simple: false);
    final years = _Years();
    var managed = 0;
    Widget card(String status) => SimpleModeYearCard(
      repository: repository,
      fiscalYears: years,
      onManagePeriods: () => managed++,
      periods: [
        DuesPeriodItem(
          id: 'p1',
          siteId: 's1',
          periodName: 'Ekim 2026',
          dueDate: DateTime(2026, 10, 28),
          status: status,
        ),
      ],
    );
    await _pump(tester, card('ACTIVE'));
    expect(find.byKey(const Key('cockpit_year_strip')), findsOneWidget);
    expect(years.reads, 1);

    await _pump(tester, card('CLOSED'));
    expect(find.byKey(const Key('cockpit_year_strip')), findsOneWidget);
    expect(years.reads, 2);

    await tester.tap(find.byKey(const Key('cockpit_manage_periods')));
    expect(managed, 1);
  });

  testWidgets('the year strip stays when the site mode cannot be read', (
    tester,
  ) async {
    await _pump(
      tester,
      SimpleModeYearCard(repository: _NoMode(), fiscalYears: _Years()),
    );

    expect(find.byKey(const Key('cockpit_year_strip')), findsOneWidget);
  });

  // covers: SC-07-23-15
  testWidgets('PM-1 switching the mode changes what the dashboard shows', (
    tester,
  ) async {
    final repository = _Repository();
    final controller = BillingPeriodCloseController(repository: repository);
    addTearDown(controller.dispose);
    var changes = 0;
    await _pump(
      tester,
      Column(
        children: [
          SiteModeSwitch(controller: controller, onChanged: () => changes++),
          SimpleModeYearCard(repository: repository, fiscalYears: _Years()),
        ],
      ),
    );
    expect(find.byKey(const Key('cockpit_year_card')), findsOneWidget);

    await tester.tap(find.text('Standart mod'));
    await tester.pumpAndSettle();

    expect(changes, 1);
    expect(
      find.textContaining('"Önceki ayı otomatik kapat" kapatıldı'),
      findsOneWidget,
    );
    expect(repository.simple, isFalse);
    expect(find.byKey(const Key('cockpit_year_card')), findsNothing);
    expect(find.byKey(const Key('cockpit_year_strip')), findsOneWidget);
  });
}
