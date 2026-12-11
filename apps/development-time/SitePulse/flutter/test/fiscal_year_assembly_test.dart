import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/year_close/fiscal_year_page.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _FakeYears implements FiscalYearRepository {
  String yearState = 'AUDITED';
  bool rejectionFlag = false;
  String monthStatus = 'CLOSED';
  FiscalYearAssemblyDecision? decision;
  List<AccountableManager> managers = const [];

  @override
  Future<List<AccountableManager>> accountableManagers(int year) async =>
      managers;

  @override
  Future<List<FiscalYearOverview>> fiscalYears() async => [
    FiscalYearOverview(
      year: 2026,
      state: yearState,
      closedMonthCount: 1,
      snapshotVersion: 1,
      rejectionFlag: rejectionFlag,
      assemblyDecision: decision,
      months: [
        FiscalYearMonth(
          periodKey: '2026-12',
          periodId: 'p-12',
          status: monthStatus,
          reviewStatus: 'REVIEWED',
        ),
      ],
    ),
  ];

  @override
  Future<List<FiscalYearOverview>> fiscalYearTimeline() => fiscalYears();

  @override
  Future<FiscalYearSnapshot?> fiscalYearSnapshot(int year) async =>
      FiscalYearSnapshot(
        year: year,
        version: 1,
        totalIncome: Decimal.parse('1200'),
        totalExpense: Decimal.parse('900'),
        reserveBalance: Decimal.parse('100'),
        debtors: const [],
      );

  @override
  Future<CloseEvaluation> yearCloseChecks(int year) =>
      throw UnimplementedError();

  @override
  Future<FiscalYearSnapshot> yearClosePreview(int year) =>
      throw UnimplementedError();

  @override
  Future<void> closeFiscalYear(int year, Map<String, String> reasons) =>
      throw UnimplementedError();

  @override
  Future<FiscalYearAssemblyDecision> recordAssemblyDecision(
    int year, {
    required String outcome,
    required String decidedOn,
    int callNumber = 1,
    int? decisionId,
    String? notes,
    List<ManagerReleaseDecision> managerReleases = const [],
  }) async {
    final recorded = FiscalYearAssemblyDecision(
      id: 'dec-1',
      fiscalYear: year,
      decisionId: 42,
      decisionNumber: 7,
      outcome: outcome,
      decidedOn: decidedOn,
      callNumber: callNumber,
      notes: notes,
      managerReleases: managerReleases,
    );
    decision = recorded;
    if (outcome == 'APPROVED') {
      yearState = 'LOCKED';
      rejectionFlag = false;
      monthStatus = 'LOCKED';
    } else {
      yearState = 'AUDITED';
      rejectionFlag = true;
    }
    return recorded;
  }
}

class _FakePeriods extends Fake implements PaymentsPhase3Repository {}

void main() {
  testWidgets('requires and submits a release vote for every manager', (
    tester,
  ) async {
    final repo = _FakeYears()
      ..managers = const [
        AccountableManager(userId: '1', name: 'Manager One'),
        AccountableManager(userId: '2', name: 'Manager Two'),
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(repository: repo, periods: _FakePeriods()),
      ),
    );
    await tester.pumpAndSettle();
    final submit = find.byKey(const Key('assembly_decision_submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Her yönetici için ibra sonucunu seçin.'), findsOneWidget);
    final first = find.byKey(const Key('assembly_release_1_no'));
    await tester.ensureVisible(first);
    await tester.tap(first);
    final second = find.byKey(const Key('assembly_release_2_yes'));
    await tester.ensureVisible(second);
    await tester.tap(second);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(repo.decision!.managerReleases.map((e) => e.released), [
      false,
      true,
    ]);
  });

  testWidgets(
    'Y6 rejection flags AUDITED year and Y4 approval locks year and months',
    (tester) async {
      final repo = _FakeYears();
      await tester.pumpWidget(
        MaterialApp(
          home: FiscalYearPage(repository: repo, periods: _FakePeriods()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2026 · Denetlendi'), findsOneWidget);
      expect(find.byKey(const Key('assembly_decision_submit')), findsOneWidget);

      await tester.tap(find.byKey(const Key('assembly_decision_reject')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('assembly_decision_notes')),
        'Belgeler eksik',
      );
      await tester.ensureVisible(
        find.byKey(const Key('assembly_decision_submit')),
      );
      await tester.tap(find.byKey(const Key('assembly_decision_submit')));
      await tester.pumpAndSettle();

      expect(find.text('Genel kurul onaylamadı'), findsOneWidget);
      expect(find.text('2026 · Denetlendi'), findsOneWidget);
      expect(find.textContaining('Karar #7'), findsOneWidget);

      await tester.tap(find.byKey(const Key('assembly_decision_approve')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('assembly_decision_submit')),
      );
      await tester.tap(find.byKey(const Key('assembly_decision_submit')));
      await tester.pumpAndSettle();

      expect(find.text('2026 · Kilitli'), findsOneWidget);
      expect(find.text('2026-12 · Kilitli · incelendi'), findsOneWidget);
      expect(find.text('Genel kurul onaylamadı'), findsNothing);
      expect(find.byKey(const Key('assembly_decision_submit')), findsNothing);
    },
  );

  testWidgets('validates malformed date and hides form when read-only', (
    tester,
  ) async {
    final repo = _FakeYears();
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(repository: repo, periods: _FakePeriods()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('assembly_decision_date')),
      '2026-02-31',
    );
    await tester.ensureVisible(
      find.byKey(const Key('assembly_decision_submit')),
    );
    await tester.tap(find.byKey(const Key('assembly_decision_submit')));
    await tester.pumpAndSettle();

    expect(
      find.text('Geçerli bir karar tarihi girin (YYYY-AA-GG).'),
      findsOneWidget,
    );
    expect(repo.decision, isNull);

    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(
          repository: repo,
          periods: _FakePeriods(),
          canRecordAssemblyDecision: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('assembly_decision_submit')), findsNothing);
  });
}
