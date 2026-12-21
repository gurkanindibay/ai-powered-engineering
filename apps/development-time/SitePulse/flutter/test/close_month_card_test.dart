import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/close_month_card.dart';
import 'package:sitepulse/ui/components/dues/dues_close_wizard.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

final _periods = [
  for (final (id, month, name) in [
    ('p2', 10, 'Ekim 2026'),
    ('p1', 9, 'Eylül 2026'),
  ])
    DuesPeriodItem(
      id: id,
      siteId: 's1',
      periodName: name,
      dueDate: DateTime(2026, month, 28),
      status: 'ACTIVE',
    ),
];

final _host = CloseWizardHost(
  loadSummary: (_) async => null,
  loadPeriods: () async {},
  loadOverview: () async {},
);

class _Repository implements PaymentsPhase3Repository {
  _Repository([
    this.blockedCheck,
    this.failEvaluate = false,
    this.failCloseWith,
  ]);

  final String? blockedCheck;
  bool failEvaluate;
  final String? failCloseWith;
  final List<String> closed = [];
  int evaluateCalls = 0;

  @override
  Future<CloseEvaluation> billingPeriodCloseChecks(String periodId) async {
    evaluateCalls += 1;
    if (failEvaluate) {
      throw Exception('network error');
    }
    return CloseEvaluation(
      periodId: periodId,
      periodKey: '2026-09',
      canClose: blockedCheck == null,
      checks: [
        for (final id in ['C1', 'C6'])
          CloseCheckResult(
            checkId: id,
            severity: 'BLOCKING',
            status: id == blockedCheck ? 'BLOCKED' : 'PASSED',
            message: id,
            reasonRequired: false,
          ),
      ],
    );
  }

  @override
  Future<void> closeBillingPeriod(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  }) async {
    if (failCloseWith != null) {
      throw Exception(failCloseWith);
    }
    closed.add(periodId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pumpCard(WidgetTester tester, _Repository repository) async {
  await tester.binding.setSurfaceSize(const Size(1200, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CloseMonthCard(
          periods: _periods,
          host: _host,
          repository: repository,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('FB-2 a clean month closes in three taps from the dashboard', (
    tester,
  ) async {
    final repository = _Repository();
    await _pumpCard(tester, repository);
    expect(find.text('Eylül 2026 ayı kapatılabilir.'), findsOneWidget);

    for (final key in [
      'cockpit_close_month',
      'period_close_next_p1',
      'period_close_confirm_p1',
    ]) {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    expect(repository.closed, ['p1']);
    // 1 initial load + 1 wizard open load; no extra post-close load on stale periods.
    expect(repository.evaluateCalls, 2);
  });

  testWidgets('evaluateClose error shows retry card and recovers on retry', (
    tester,
  ) async {
    final repository = _Repository(null, true);
    await _pumpCard(tester, repository);

    expect(find.text('Eylül 2026 · Kontroller yüklenemedi.'), findsOneWidget);
    repository.failEvaluate = false;
    await tester.tap(find.byKey(const Key('cockpit_close_month_retry')));
    await tester.pumpAndSettle();

    expect(find.text('Eylül 2026 ayı kapatılabilir.'), findsOneWidget);
  });

  testWidgets('non-RC10 refusal uses generic retry label on result step', (
    tester,
  ) async {
    final repository = _Repository(null, false, 'RC-8: locked');
    await _pumpCard(tester, repository);

    for (final key in [
      'cockpit_close_month',
      'period_close_next_p1',
      'period_close_confirm_p1',
    ]) {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    expect(find.text('Tekrar dene'), findsOneWidget);
  });

  // covers: SC-07-15-02
  testWidgets('FB-2 a month that has not ended is not offered', (tester) async {
    await _pumpCard(tester, _Repository('C1'));

    expect(find.byKey(const Key('cockpit_close_month')), findsNothing);
  });

  testWidgets('UX-4 a blocked month opens on its checklist', (tester) async {
    await _pumpCard(tester, _Repository('C6'));

    expect(find.text('Kontrolleri gör'), findsOneWidget);
    await tester.tap(find.byKey(const Key('cockpit_close_month')));
    await tester.pumpAndSettle();
    expect(find.text('Bu ayın ödemeleri dağıtılmalı.'), findsOneWidget);
  });

  // covers: SC-07-21-07
  testWidgets('CL-3 only the accountant is offered a close they own', (
    tester,
  ) async {
    final periods = [
      DuesPeriodItem(
        id: 'p1',
        siteId: 's1',
        periodName: 'Eylül 2026',
        dueDate: DateTime(2026, 9, 28),
        status: 'ACTIVE',
        accountantCloses: true,
      ),
    ];
    for (final viewerIsAccountant in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CloseMonthCard(
              key: ValueKey(viewerIsAccountant),
              periods: periods,
              host: _host,
              repository: _Repository(),
              viewerIsAccountant: viewerIsAccountant,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('cockpit_close_month')),
        viewerIsAccountant ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const Key('cockpit_close_month_accountant')),
        viewerIsAccountant ? findsNothing : findsOneWidget,
      );
    }
  });
}
