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
  _Repository([this.blockedCheck]);

  final String? blockedCheck;
  final List<String> closed = [];

  @override
  Future<CloseEvaluation> billingPeriodCloseChecks(String periodId) async =>
      CloseEvaluation(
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

  @override
  Future<void> closeBillingPeriod(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
  }) async => closed.add(periodId);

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
    expect(find.textContaining('C6 ·'), findsOneWidget);
  });
}
