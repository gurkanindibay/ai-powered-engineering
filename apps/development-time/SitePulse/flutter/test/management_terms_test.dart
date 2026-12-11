import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/management/management_terms_card.dart';
import 'package:sitepulse_domain/domain/models/management_term_models.dart';
import 'package:sitepulse_domain/domain/repositories/management_term_repository.dart';

class _FakeTerms implements ManagementTermRepository {
  bool overdue = true;
  int termYears = 1;
  List<String>? managers;
  int? decisionId;
  int? planMonth;
  String? planArticle;
  List<String> warnings = const [];

  @override
  Future<ManagementOverview> overview() async => ManagementOverview.fromJson({
    'term_years': termYears,
    'assembly_overdue': overdue,
    'assembly_deadline': '2027-01-31',
    'warnings': warnings,
    'provisional_budget_deadline': '2027-03-10',
    'assembly_schedule': {'plan_month': planMonth, 'plan_article': planArticle},
    'names': {'7': 'Ayşe Yılmaz'},
    'terms': [
      {
        'user_id': '7',
        'role': 'SITE_MANAGER',
        'starts_on': '2025-01-10',
        'ends_before': null,
        'decision_ref': 'Karar No 1',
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
  }) async {
    this.decisionId = decisionId;
    managers = managerUserIds;
    overdue = false;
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

    expect(terms.decisionId, 3);
    expect(terms.managers, ['9']);
    expect(find.text('Genel kurul yapılmadı'), findsNothing);

    await tester.tap(find.byKey(const Key('management_term_years_2')));
    await tester.pumpAndSettle();
    expect(terms.termYears, 2);
  });

  testWidgets('the auditor sees the warning and cannot change terms', (
    tester,
  ) async {
    final terms = _FakeTerms();
    await _open(tester, terms, canManage: false);

    expect(find.byKey(const Key('election_save')), findsNothing);
    await tester.tap(find.byKey(const Key('management_term_years_2')));
    await tester.pumpAndSettle();
    expect(terms.termYears, 1);
  });
}
