@Tags(['finance'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/ui/components/manager_cockpit_view.dart';
import 'package:sitepulse/ui/components/year_close/fiscal_year_page.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import 'test_fixtures.dart';

class _TimelineYears extends Fake implements FiscalYearRepository {
  int fiscalYearsCalls = 0;
  int timelineCalls = 0;

  @override
  Future<List<FiscalYearOverview>> fiscalYears() async {
    fiscalYearsCalls += 1;
    return const [];
  }

  @override
  Future<List<FiscalYearOverview>> fiscalYearTimeline() async {
    timelineCalls += 1;
    return [
      FiscalYearOverview(
        year: 2026,
        state: 'OPEN',
        closedMonthCount: 4,
        months: [
          for (var month = 1; month <= 12; month++)
            FiscalYearMonth(
              periodKey: '2026-${month.toString().padLeft(2, '0')}',
              periodId: 'p-$month',
              status: month <= 4 ? 'CLOSED' : 'ACTIVE',
            ),
        ],
      ),
    ];
  }
}

class _MixedYears extends Fake implements FiscalYearRepository {
  @override
  Future<List<FiscalYearOverview>> fiscalYearTimeline() async => [
    FiscalYearOverview(
      year: 2026,
      state: 'OPEN',
      closedMonthCount: 1,
      months: [
        for (var month = 1; month <= 12; month++)
          FiscalYearMonth(
            periodKey: '2026-${month.toString().padLeft(2, '0')}',
            periodId: 'p26-$month',
            status: month == 9 ? 'CLOSED' : 'ACTIVE',
          ),
      ],
    ),
    FiscalYearOverview(
      year: 2025,
      state: 'CLOSING',
      closedMonthCount: 12,
      months: [
        for (var month = 1; month <= 12; month++)
          FiscalYearMonth(
            periodKey: '2025-${month.toString().padLeft(2, '0')}',
            periodId: 'p25-$month',
            status: 'CLOSED',
          ),
      ],
    ),
  ];

  @override
  Future<CloseEvaluation> yearCloseChecks(int year) async => CloseEvaluation(
    periodId: '$year',
    periodKey: '$year',
    canClose: true,
    checks: const [],
  );
}

class _FakePhase3 extends Fake implements PaymentsPhase3Repository {
  _FakePhase3({this.isSimple = true});

  final bool isSimple;

  @override
  Future<SiteModeStatus> siteMode() async => SiteModeStatus(
    isSimple: isSimple,
    periodTaskDue: false,
    canSwitch: true,
  );
}

class _FakePeriods extends Fake implements PaymentsPhase3Repository {}

void main() {
  // covers: SC-07-17-22
  testWidgets(
    'FiscalYearPage loads via fiscalYearTimeline and shows OPEN 2026 prerequisites',
    (tester) async {
      final repo = _TimelineYears();

      await tester.pumpWidget(
        MaterialApp(
          home: FiscalYearPage(repository: repo, periods: _FakePeriods()),
        ),
      );
      await tester.pumpAndSettle();

      expect(repo.timelineCalls, 1);
      expect(repo.fiscalYearsCalls, 0);
      expect(
        find.text('İlk mali yıl sona erdiğinde burada görünecek.'),
        findsNothing,
      );

      expect(find.text('2026 · Açık'), findsOneWidget);
      expect(find.text('4/12 ay kapalı'), findsOneWidget);
      expect(find.text('2026-01 · Kapalı'), findsOneWidget);
      expect(find.text('2026-12 · Açık'), findsOneWidget);

      final prerequisites = find.byKey(
        const Key('fiscal_year_open_prerequisites'),
      );
      expect(prerequisites, findsOneWidget);
      expect(find.text('2026 yılı yıl sonu kapanış koşulları'), findsOneWidget);
      expect(find.textContaining('4/12 ay kapalı'), findsWidgets);
      expect(find.textContaining('31 Aralık 2026'), findsOneWidget);
      expect(
        find.textContaining('denetçi raporunun imzalanması'),
        findsOneWidget,
      );
      expect(find.textContaining('genel kurul onayının'), findsOneWidget);
    },
  );

  testWidgets(
    'ManagerCockpitView header exposes Mali yıl entry without duplicate keys alongside SimpleModeYearCard',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = DashboardController(startAuthenticated: true);
      controller.loadZeroDataFixtures(role: UserRole.siteManager);
      addTearDown(controller.dispose);

      final yearsRepo = _TimelineYears();
      final phase3Repo = _FakePhase3(isSimple: true);
      RepositoryRegistry.register(
        person: () => throw UnimplementedError(),
        personDirectory: () => throw UnimplementedError(),
        paymentsPhase2: () => throw UnimplementedError(),
        paymentsPhase3: () => phase3Repo,
        payments: () => throw UnimplementedError(),
        authSecurity: () => throw UnimplementedError(),
        capitalProjects: () => throw UnimplementedError(),
        fiscalYears: () => yearsRepo,
      );
      addTearDown(RepositoryRegistry.resetForTest);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ManagerCockpitView(
                controller: controller,
                onAddResidentTap: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final headerEntry = find.byKey(
        const Key('manager_cockpit_fiscal_year_open'),
      );
      expect(headerEntry, findsOneWidget);
      expect(find.byKey(const Key('fiscal_year_open')), findsOneWidget);
      expect(find.text('Mali yıl'), findsNWidgets(2));

      await tester.tap(headerEntry);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('fiscal_year_open_prerequisites')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'FiscalYearPage defaults to CLOSING year ahead of OPEN year and switches on chip tap',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: FiscalYearPage(
            repository: _MixedYears(),
            periods: _FakePeriods(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2025 · Yıl sonu kapanışı'), findsOneWidget);
      expect(find.byKey(const Key('year_close_start')), findsOneWidget);
      expect(
        find.byKey(const Key('fiscal_year_open_prerequisites')),
        findsNothing,
      );

      await tester.tap(find.widgetWithText(ChoiceChip, '2026'));
      await tester.pumpAndSettle();

      expect(find.text('2026 · Açık'), findsOneWidget);
      expect(
        find.byKey(const Key('fiscal_year_open_prerequisites')),
        findsOneWidget,
      );
    },
  );
}
