import 'package:sitepulse/repository_registry.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/year_close/fiscal_year_page.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/models/management_term_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';

class _FakeYears implements FiscalYearRepository {
  String yearState = 'AUDITED';
  bool rejectionFlag = false;
  String monthStatus = 'CLOSED';
  FiscalYearAssemblyDecision? decision;
  List<AccountableManager> managers = const [];
  Map<String, String> releaseNames = const {};
  List<ElectionCandidate> candidates = const [];
  AssemblyElection? election;
  List<OperatingBudget> budgets = const [];
  AssemblyBudgetAdoption? adoption;
  bool requireStepUp = false;
  int attempts = 0;

  @override
  Future<List<AccountableManager>> accountableManagers(int year) async =>
      managers;

  @override
  Future<List<OperatingBudget>> adoptableBudgets(int year) async => budgets;

  @override
  Future<List<ElectionCandidate>> electionCandidates() async => candidates;

  @override
  Future<List<FiscalYearOverview>> fiscalYears() async => [
    FiscalYearOverview(
      year: 2026,
      state: yearState,
      closedMonthCount: 1,
      snapshotVersion: 1,
      rejectionFlag: rejectionFlag,
      assemblyDecision: decision,
      releaseNames: releaseNames,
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
  Future<void> startFiscalYearClose(int year) => throw UnimplementedError();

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
    AssemblyElection? election,
    AssemblyBudgetAdoption? budget,
  }) async {
    attempts++;
    if (requireStepUp && attempts == 1) {
      throw const ApiFailure(
        403,
        'Recent verification required',
        code: 'STEP_UP_REQUIRED',
      );
    }
    this.election = election;
    adoption = budget;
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
      adoptedBudget: budget == null
          ? null
          : AdoptedBudget(
              budgetId: budget.budgetId,
              totalAnnualAmount: Decimal.parse('24000'),
              effectiveMonth: budget.effectiveMonth,
              correctEarlierMonths: budget.correctEarlierMonths,
              adjustmentCount: 4,
              chargedTotal: Decimal.parse('400'),
              creditedTotal: Decimal.zero,
            ),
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

class _FakeSecurity extends Fake implements AuthSecurityRepository {
  @override
  Future<bool> verifyStepUpPassword(String password) async =>
      password == 'correct';
}

class _NoYears extends _FakeYears {
  @override
  Future<List<FiscalYearOverview>> fiscalYears() async => const [];
}

Future<void> _approveAndConfirmLock(
  WidgetTester tester, {
  bool selfRevocation = false,
}) async {
  final approve = find.byKey(const Key('assembly_decision_approve'));
  await tester.ensureVisible(approve);
  await tester.tap(approve);
  await tester.pumpAndSettle();
  final submit = find.byKey(const Key('assembly_decision_submit'));
  await tester.ensureVisible(submit);
  await tester.tap(submit);
  await tester.pumpAndSettle();
  if (selfRevocation) {
    await tester.tap(find.byKey(const Key('confirm_self_revocation')));
    await tester.pumpAndSettle();
  }
  final confirm = find.byKey(const Key('confirm_assembly_lock'));
  await tester.tap(confirm);
  await tester.pumpAndSettle();
}

void main() {
  // covers: SC-07-24-10
  testWidgets('auditor sees when audit sign-off unlocks before year end', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(
          repository: _NoYears(),
          periods: _FakePeriods(),
          role: UserRole.auditor,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Denetim raporu imzası henüz açılmadı'), findsOneWidget);
  });

  testWidgets('an open year lists its year-close prerequisites', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(
          repository: _FakeYears()..yearState = 'OPEN',
          periods: _FakePeriods(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fiscal_year_prerequisites')), findsOneWidget);
    expect(find.textContaining('31 Aralık 2026'), findsOneWidget);
  });

  testWidgets('adopts the next budget with its effective month', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FakeYears()
      ..budgets = [
        OperatingBudget.fromJson({
          'id': 'budget-2027',
          'fiscal_year': 2027,
          'status': 'DRAFT',
          'total_annual_amount': '24000.00',
          'period_start': '2027-01-01',
          'period_end': '2027-12-31',
        }),
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(repository: repo, periods: _FakePeriods()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('assembly_budget_pick')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('assembly_budget_option_budget-2027')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Geçerlilik ayı: 2027-01'), findsOneWidget);
    await tester.tap(find.byKey(const Key('assembly_budget_month')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('assembly_budget_month_2027-03')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('assembly_budget_correct_earlier')));
    await tester.pumpAndSettle();
    await _approveAndConfirmLock(tester);

    expect(repo.adoption!.toJson(), {
      'budget_id': 'budget-2027',
      'effective_month': '2027-03',
      'correct_earlier_months': true,
    });
    expect(find.byKey(const Key('fiscal_year_adopted_budget')), findsOneWidget);
    expect(find.textContaining('2027-03 ayından geçerli'), findsOneWidget);
  });

  testWidgets('election submission retries after password verification', (
    tester,
  ) async {
    final repo = _FakeYears()
      ..requireStepUp = true
      ..candidates = const [
        ElectionCandidate(userId: '3', fullName: 'New Manager'),
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(
          repository: repo,
          periods: _FakePeriods(),
          security: _FakeSecurity(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final add = find.byKey(const Key('assembly_add_manager'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('assembly_election_candidate_3')));
    await tester.pumpAndSettle();
    await _approveAndConfirmLock(tester, selfRevocation: true);
    await tester.enterText(
      find.byKey(const Key('step_up_password')),
      'correct',
    );
    await tester.tap(find.byKey(const Key('btn_step_up_verify')));
    await tester.pumpAndSettle();
    expect(repo.attempts, 2);
    expect(repo.election!.managerUserIds, ['3']);
  });
  // covers: SC-07-26-21
  testWidgets('decision date is typed as dd.MM.yyyy and sent as ISO', (
    tester,
  ) async {
    final repo = _FakeYears()
      ..candidates = const [
        ElectionCandidate(userId: '3', fullName: 'New Manager'),
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(repository: repo, periods: _FakePeriods()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Karar tarihi (GG.AA.YYYY)'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('assembly_decision_date')),
      '17.12.2026',
    );
    final add = find.byKey(const Key('assembly_add_manager'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('assembly_election_candidate_3')));
    await tester.pumpAndSettle();
    await _approveAndConfirmLock(tester, selfRevocation: true);

    expect(repo.decision!.decidedOn, '2026-12-17');
  });

  // covers: SC-07-26-16, SC-07-26-90
  testWidgets(
    'shows recorded release names and falls back for missing people',
    (tester) async {
      final repo = _FakeYears()
        ..yearState = 'LOCKED'
        ..releaseNames = {'14': 'Former Manager', 'person-16': 'Former Auditor'}
        ..decision = const FiscalYearAssemblyDecision(
          id: '1',
          fiscalYear: 2026,
          decisionId: 2,
          decisionNumber: 2,
          outcome: 'APPROVED',
          decidedOn: '2026-12-17',
          callNumber: 1,
          managerReleases: [
            ManagerReleaseDecision(userId: '14', released: true),
            ManagerReleaseDecision(userId: 'person-16', released: true),
            ManagerReleaseDecision(userId: 'missing', released: false),
          ],
        );
      await tester.pumpWidget(
        MaterialApp(
          home: FiscalYearPage(repository: repo, periods: _FakePeriods()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Karar #2 · 17.12.2026 · Onaylandı'), findsOneWidget);
      expect(find.text('Former Manager · İbra edildi'), findsOneWidget);
      expect(find.text('Former Auditor · İbra edildi'), findsOneWidget);
      expect(find.text('missing · İbra edilmedi'), findsOneWidget);
    },
  );

  testWidgets('requires and submits a release vote for every manager', (
    tester,
  ) async {
    final repo = _FakeYears()
      ..managers = const [
        AccountableManager(userId: '1', name: 'Manager One'),
        AccountableManager(userId: '2', name: 'Manager Two'),
      ]
      ..candidates = const [
        ElectionCandidate(userId: '3', fullName: 'New Manager'),
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(repository: repo, periods: _FakePeriods()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('assembly_decision_reject')));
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
    final addManager = find.byKey(const Key('assembly_add_manager'));
    await tester.ensureVisible(addManager);
    await tester.tap(addManager);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('assembly_election_candidate_3')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm_self_revocation')));
    await tester.pumpAndSettle();
    expect(repo.decision!.managerReleases.map((e) => e.released), [
      false,
      true,
    ]);
    expect(repo.election!.managerUserIds, ['3']);
  });

  // covers: SC-07-26-04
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

      await _approveAndConfirmLock(tester);

      expect(find.text('2026 · Kilitli'), findsOneWidget);
      expect(find.text('Aralık 2026 · Kilitli · incelendi'), findsOneWidget);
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
    await tester.tap(find.byKey(const Key('assembly_decision_approve')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('assembly_decision_submit')),
    );
    await tester.tap(find.byKey(const Key('assembly_decision_submit')));
    await tester.pumpAndSettle();

    expect(
      find.text('Geçerli bir karar tarihi girin (GG.AA.YYYY).'),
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

  testWidgets('distinguishes 403 PERMISSION_DENIED on FiscalYearPage', (
    tester,
  ) async {
    final repo = _FakeYears();
    var refreshed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(
          repository: _ForbiddenYears(repo),
          periods: _FakePeriods(),
          onSessionRefresh: () async {
            refreshed = true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Mali yıl bilgilerini görüntüleme yetkiniz bulunmuyor.'),
      findsOneWidget,
    );
    expect(find.text('Mali yıl bilgileri yüklenemedi.'), findsNothing);
    await tester.tap(find.byKey(const Key('fiscal_year_refresh_session')));
    await tester.pumpAndSettle();
    expect(refreshed, isTrue);
  });

  testWidgets(
    'records Y4 election with 14-day handover overlap without self-revocation',
    (tester) async {
      final repo = _FakeYears()
        ..candidates = const [
          ElectionCandidate(userId: '3', fullName: 'New Manager'),
        ];
      var refreshed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: FiscalYearPage(
            repository: repo,
            periods: _FakePeriods(),
            onSessionRefresh: () async {
              refreshed = true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final addManager = find.byKey(const Key('assembly_add_manager'));
      await tester.ensureVisible(addManager);
      await tester.tap(addManager);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('assembly_election_candidate_3')));
      await tester.pumpAndSettle();

      final overlap14 = find.byKey(const Key('assembly_handover_days_14'));
      await tester.ensureVisible(overlap14);
      await tester.tap(overlap14);
      await tester.pumpAndSettle();

      await _approveAndConfirmLock(tester);

      expect(repo.election!.handoverDays, 14);
      expect(refreshed, isFalse);
    },
  );

  // covers: SC-07-26-92
  testWidgets('a re-elected current manager records the decision directly', (
    tester,
  ) async {
    RepositoryRegistry.registerCurrentUserId(() => '3');
    addTearDown(() => RepositoryRegistry.registerCurrentUserId(null));
    final repo = _FakeYears()
      ..candidates = const [
        ElectionCandidate(userId: '3', fullName: 'Current Manager'),
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(repository: repo, periods: _FakePeriods()),
      ),
    );
    await tester.pumpAndSettle();
    final add = find.byKey(const Key('assembly_add_manager'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('assembly_election_candidate_3')));
    await tester.pumpAndSettle();
    await _approveAndConfirmLock(tester);

    expect(find.byKey(const Key('confirm_self_revocation')), findsNothing);
    expect(repo.election!.managerUserIds, ['3']);
  });

  // covers: SC-07-26-04
  testWidgets('locking the year needs an outcome and a confirmation', (
    tester,
  ) async {
    final repo = _FakeYears();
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
    expect(find.text('Genel kurul kararını seçin.'), findsOneWidget);
    expect(repo.decision, isNull);

    await tester.tap(find.byKey(const Key('assembly_decision_approve')));
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.textContaining('kalıcı olarak kilitlenecek'), findsOneWidget);
    expect(find.textContaining('geri alınamaz'), findsOneWidget);
    await tester.tap(find.byKey(const Key('cancel_assembly_lock')));
    await tester.pumpAndSettle();
    expect(repo.decision, isNull);
    expect(find.text('2026 · Denetlendi'), findsOneWidget);
  });

  // covers: SC-07-26-93
  testWidgets('assembly decision labels use plain Turkish without state codes', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(
          repository: _FakeYears(),
          periods: _FakePeriods(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Onayla ve kilitle'), findsOneWidget);
    expect(find.text('Reddet'), findsOneWidget);
    expect(find.textContaining('(Y4)'), findsNothing);
    expect(find.textContaining('(Y6)'), findsNothing);
  });
}

class _ForbiddenYears extends _FakeYears {
  _ForbiddenYears(this._inner);
  final _FakeYears _inner;

  @override
  Future<List<FiscalYearOverview>> fiscalYears() async =>
      throw const ApiFailure(403, 'Forbidden', code: 'PERMISSION_DENIED');

  @override
  Future<CloseEvaluation> yearCloseChecks(int year) =>
      _inner.yearCloseChecks(year);
}
