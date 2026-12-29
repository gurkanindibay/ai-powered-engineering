import 'package:sitepulse/repository_registry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/management/management_terms_card.dart';
import 'package:sitepulse/ui/components/management/management_terms_page.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/management_term_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse_domain/domain/repositories/management_term_repository.dart';

class _FakeTerms implements ManagementTermRepository {
  bool overdue = true;
  int termYears = 1;
  List<String>? managers;
  int? decisionId;
  int? planMonth;
  String? planArticle;
  int? handoverDays;
  bool completedHandover = false;
  bool hasHandoverOverlap = false;
  bool managerElectionOnDecision = false;
  bool requireHandoverStepUp = false;
  int handoverAttempts = 0;
  String? siteToday;
  List<String> warnings = const [];

  @override
  Future<ManagementOverview> overview() async => ManagementOverview.fromJson({
    'term_years': termYears,
    'assembly_overdue': overdue,
    'assembly_deadline': '2027-01-31',
    'warnings': warnings,
    'provisional_budget_deadline': '2027-03-10',
    if (siteToday != null) 'site_today': siteToday,
    'assembly_schedule': {'plan_month': planMonth, 'plan_article': planArticle},
    'names': {'7': 'Ayşe Yılmaz', '9': 'Mehmet Demir'},
    'terms': [
      {
        'user_id': '7',
        'role': 'SITE_MANAGER',
        'starts_on': managerElectionOnDecision ? '2026-01-12' : '2025-01-10',
        'ends_before': hasHandoverOverlap ? '2099-01-20' : null,
        'decision_ref': 'Karar No 1',
      },
      if (hasHandoverOverlap)
        {
          'user_id': '9',
          'role': 'SITE_MANAGER',
          'starts_on': '2026-01-12',
          'ends_before': null,
          'decision_ref': 'Karar No 2',
        },
    ],
  });

  @override
  Future<ElectionOptions> electionOptions() async => ElectionOptions.fromJson({
    'decisions': [
      {
        'decision_id': 3,
        'decision_number': 2,
        'decided_on': '2026-01-12',
        'title': 'Yönetici seçimi',
      },
    ],
    'candidates': [
      {'user_id': '9', 'full_name': 'Mehmet Demir'},
    ],
  });

  @override
  Future<void> recordElection({
    required int decisionId,
    required List<String> managerUserIds,
    required List<String> auditorUserIds,
    int? handoverDays,
  }) async {
    this.decisionId = decisionId;
    managers = managerUserIds;
    this.handoverDays = handoverDays;
    hasHandoverOverlap = (handoverDays ?? 0) > 0;
    overdue = false;
  }

  @override
  Future<ManagementOverview> completeHandover({String? targetUserId}) async {
    handoverAttempts += 1;
    if (requireHandoverStepUp && handoverAttempts == 1) {
      throw const ApiFailure(
        403,
        'Step-up required',
        code: 'STEP_UP_REQUIRED',
      );
    }
    completedHandover = true;
    hasHandoverOverlap = false;
    return overview();
  }

  @override
  Future<void> setTermYears(int years) async => termYears = years;

  @override
  Future<void> setAssemblySchedule({int? month, String? article}) async {
    planMonth = month;
    planArticle = article;
  }
}

Future<void> _open(
  WidgetTester tester,
  _FakeTerms terms, {
  required bool canManage,
}) async {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ManagementTermsCard(canManage: canManage, repository: terms),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.text('Genel kurul yapılmadı'), findsOneWidget);
  await tester.tap(find.byKey(const Key('management_terms_open')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the deadline escalations', (tester) async {
    final terms = _FakeTerms()
      ..warnings = [
        'ASSEMBLY_OVERDUE',
        'SECOND_MEETING_DUE',
        'PROVISIONAL_BUDGET_DUE',
      ];
    await _open(tester, terms, canManage: false);
    expect(
      find.text('Süre geçti: ikinci toplantı 15 gün içinde yapılmalı'),
      findsOneWidget,
    );
    expect(
      find.text('Geçici işletme projesi için son gün: 2027-03-10'),
      findsOneWidget,
    );
    expect(find.text('Genel kurul yapılmadı'), findsOneWidget);
  });

  testWidgets('plan month needs an article and can be saved', (tester) async {
    final terms = _FakeTerms();
    await _open(tester, terms, canManage: true);
    await tester.ensureVisible(find.byKey(const Key('assembly_plan_month')));
    await tester.tap(find.byKey(const Key('assembly_plan_month')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('assembly_plan_month_3')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('assembly_schedule_save')));
    await tester.tap(find.byKey(const Key('assembly_schedule_save')));
    await tester.pumpAndSettle();
    expect(find.text('Yönetim planı maddesini girin.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('assembly_plan_article')),
      'Madde 12',
    );
    await tester.tap(find.byKey(const Key('assembly_schedule_save')));
    await tester.pumpAndSettle();
    expect(terms.planMonth, 3);
    expect(terms.planArticle, 'Madde 12');
  });
  testWidgets('role selection clears a decision superseded for that role', (
    tester,
  ) async {
    final terms = _FakeTerms()..managerElectionOnDecision = true;
    await _open(tester, terms, canManage: true);
    await tester.tap(find.byKey(const Key('election_decision')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('election_decision_3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('election_add_manager')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('election_candidate_9')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.managementElectionNoDecision), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('election_save')))
          .onPressed,
      isNull,
    );
  });
  testWidgets('the manager records an election from a decision', (
    tester,
  ) async {
    final terms = _FakeTerms();
    await _open(tester, terms, canManage: true);
    expect(find.text('Ayşe Yılmaz · Yönetici'), findsOneWidget);

    await tester.tap(find.byKey(const Key('election_decision')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('election_decision_3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('election_add_manager')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('election_candidate_9')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('election_save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm_self_revocation')));
    await tester.pumpAndSettle();

    expect(terms.decisionId, 3);
    expect(terms.managers, ['9']);
    expect(find.text('Genel kurul yapılmadı'), findsNothing);

    await tester.tap(find.byKey(const Key('management_term_years_2')));
    await tester.pumpAndSettle();
    expect(terms.termYears, 2);
  });

  // covers: SC-07-26-19
  testWidgets('the auditor sees the warning and cannot change terms', (
    tester,
  ) async {
    final terms = _FakeTerms();
    await _open(tester, terms, canManage: false);

    expect(find.byKey(const Key('election_save')), findsNothing);
    // A reader sees the value as text, not as unusable choice chips (#1737).
    expect(find.byKey(const Key('management_term_years_2')), findsNothing);
    expect(find.text(AppStrings.managementTermOneYear), findsOneWidget);
    expect(find.text('Son tarih: 31.01.2027'), findsOneWidget);
  });

  testWidgets(
    'records election with 7-day handover overlap and completes takeover',
    (tester) async {
      final terms = _FakeTerms();
      await _open(tester, terms, canManage: true);

      await tester.tap(find.byKey(const Key('election_decision')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('election_decision_3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('election_add_manager')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('election_candidate_9')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('election_handover_days_7')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('election_save')));
      await tester.pumpAndSettle();

      // Overlap selected: no self-revocation dialog, handoverDays=7 sent.
      expect(terms.handoverDays, 7);
      expect(find.text('Geçici devir süreci'), findsOneWidget);
      expect(find.textContaining('20.01.2099 tarihinde sona erer'), findsOneWidget);
      expect(find.byKey(const Key('complete_handover_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('complete_handover_button')));
      await tester.pumpAndSettle();
      expect(terms.completedHandover, isTrue);
      expect(find.byKey(const Key('complete_handover_button')), findsNothing);
    },
  );

  testWidgets('completing handover retries after password verification', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final terms = _FakeTerms()
      ..hasHandoverOverlap = true
      ..requireHandoverStepUp = true
      ..siteToday = '2026-01-15';
    await tester.pumpWidget(
      MaterialApp(
        home: ManagementTermsPage(
          repository: terms,
          canManage: true,
          security: _FakeSecurity(),
          currentUserId: '9',
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('complete_handover_button')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.managementHandoverStepUp), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('step_up_password')),
      'correct',
    );
    await tester.tap(find.byKey(const Key('btn_step_up_verify')));
    await tester.pumpAndSettle();

    expect(terms.handoverAttempts, 2);
    expect(terms.completedHandover, isTrue);
    expect(find.byKey(const Key('complete_handover_button')), findsNothing);
  });

  // covers: SC-07-26-91
  testWidgets('re-electing the signed-in manager warns of no authority loss', (
    tester,
  ) async {
    RepositoryRegistry.registerCurrentUserId(() => '9');
    addTearDown(() => RepositoryRegistry.registerCurrentUserId(null));
    final terms = _FakeTerms();
    await _open(tester, terms, canManage: true);
    await tester.tap(find.byKey(const Key('election_decision')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('election_decision_3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('election_add_manager')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('election_candidate_9')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('election_save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('confirm_self_revocation')), findsNothing);
    expect(terms.managers, ['9']);
  });

}

class _FakeSecurity extends Fake implements AuthSecurityRepository {
  @override
  Future<bool> verifyStepUpPassword(String password) async =>
      password == 'correct';
}
