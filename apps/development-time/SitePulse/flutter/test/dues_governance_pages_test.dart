@Tags(['ui', 'finance'])
library;

import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/ui/components/dues/closed_period_page.dart';
import 'package:sitepulse/ui/features/dues_governance/views/accrual_corrections_page.dart';
import 'package:sitepulse/ui/features/dues_governance/views/accrual_settings_page.dart';
import 'package:sitepulse/ui/payments/finance_hub_page.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/repositories/api_person_repository.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/accrual_schedule.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_correction_repository.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_settings_repository.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';
import 'package:sitepulse_domain/domain/models/person_directory_models.dart';
import 'package:sitepulse_domain/domain/models/person_ref.dart';

class _FakeSettingsRepo implements AccrualSettingsRepository {
  bool proration = false;
  AccrualSchedule schedule = const AccrualSchedule.defaults();
  bool failLoad = false;

  @override
  Future<bool> prorationPolicy({String? siteId}) async {
    if (failLoad) throw StateError('offline');
    return proration;
  }

  @override
  Future<bool> setProrationPolicy(bool enabled, {String? siteId}) async {
    proration = enabled;
    return proration;
  }

  @override
  Future<AccrualSchedule> accrualSchedule() async {
    if (failLoad) throw StateError('offline');
    return schedule;
  }

  @override
  Future<AccrualSchedule> updateAccrualSchedule(AccrualSchedule next) async {
    schedule = next;
    return schedule;
  }
}

class _FakeCorrectionRepo implements AccrualCorrectionRepository {
  bool requireStepUpOnce = false;
  final List<RequestAccrualCorrectionInput> requested = [];
  final List<(int, bool, String?)> decided = [];
  final List<(String, BulkTariffCorrectionInput)> bulkRequests = [];

  List<AccrualCorrection> items = [
    AccrualCorrection(
      id: 101,
      siteId: 's1',
      unitId: 'u1',
      dueId: 'due-101',
      period: '2026-10',
      debtorType: 'OWNER',
      kind: 'CREDIT_NOTE',
      amount: Decimal.parse('150.00'),
      reason: 'Hatalı tarife düşümü',
      requestedBy: 'manager-1',
      status: 'PENDING',
    ),
    AccrualCorrection(
      id: 102,
      siteId: 's1',
      unitId: 'u2',
      dueId: 'due-102',
      period: '2026-09',
      debtorType: 'TENANT',
      kind: 'RESPONSIBILITY_TRANSFER',
      amount: Decimal.parse('900.00'),
      reason: 'Taşınma sonrası malik-kiracı paylaşımı',
      requestedBy: 'manager-1',
      status: 'APPROVED',
      decidedBy: 'manager-2',
      replacementShares: [
        CorrectionReplacementShare(
          debtorType: 'TENANT',
          amount: Decimal.parse('600.00'),
        ),
        CorrectionReplacementShare(
          debtorType: 'OWNER',
          amount: Decimal.parse('300.00'),
        ),
      ],
    ),
  ];

  @override
  Future<List<AccrualCorrection>> listCorrections() async => items;

  @override
  Future<AccrualCorrection> requestCorrection(
    RequestAccrualCorrectionInput input,
  ) async {
    requested.add(input);
    final created = AccrualCorrection(
      id: 200 + requested.length,
      siteId: 's1',
      unitId: 'u1',
      dueId: input.dueId,
      period: '2026-11',
      debtorType: 'OWNER',
      kind: input.kind.apiValue,
      amount: input.amount ??
          input.replacementShares.fold(Decimal.zero, (a, s) => a + s.amount),
      reason: input.reason,
      requestedBy: 'manager-1',
      status: 'PENDING',
      replacementShares: input.replacementShares,
    );
    items = [created, ...items];
    return created;
  }

  @override
  Future<AccrualCorrection> decideCorrection(
    int id, {
    required bool approve,
    String? note,
  }) async {
    if (requireStepUpOnce) {
      requireStepUpOnce = false;
      throw const ApiException(
        message: 'Step-up required',
        statusCode: 403,
        code: 'STEP_UP_REQUIRED',
      );
    }
    decided.add((id, approve, note));
    final current = items.firstWhere((c) => c.id == id);
    final updated = AccrualCorrection(
      id: current.id,
      siteId: current.siteId,
      unitId: current.unitId,
      dueId: current.dueId,
      period: current.period,
      debtorType: current.debtorType,
      kind: current.kind,
      amount: current.amount,
      reason: current.reason,
      requestedBy: current.requestedBy,
      status: approve ? 'APPROVED' : 'REJECTED',
      decidedBy: 'manager-2',
      decisionNote: note,
      replacementShares: current.replacementShares,
      selfApproved: approve,
    );
    items = [for (final c in items) c.id == id ? updated : c];
    return updated;
  }

  @override
  Future<BulkTariffCorrectionResult> requestBulkTariffCorrection(
    String periodId,
    BulkTariffCorrectionInput input,
  ) async {
    if (input.dryRun) {
      return BulkTariffCorrectionResult(
        periodKey: '2026-10',
        createdCount: 0,
        skippedCount: 0,
        corrections: const [],
        skipped: const [],
        preview: [
          BulkTariffPreviewItem(
            unitLabel: 'A Blok D:4',
            currentAmount: Decimal.parse('1500.00'),
            newAmount: input.newAmount ?? Decimal.parse('1500.00'),
            advanceAmount: Decimal.zero,
          ),
        ],
      );
    }
    bulkRequests.add((periodId, input));
    final created = AccrualCorrection(
      id: 301,
      siteId: 's1',
      unitId: 'u4',
      dueId: 'due-4',
      period: '2026-10',
      debtorType: 'OWNER',
      kind: 'CREDIT_NOTE',
      amount: Decimal.parse('100.00'),
      reason: input.reason,
      requestedBy: 'manager-1',
      status: 'PENDING',
    );
    items = [created, ...items];
    return BulkTariffCorrectionResult(
      periodKey: '2026-10',
      createdCount: 1,
      skippedCount: 1,
      corrections: [created],
      skipped: const [
        BulkTariffSkippedItem(
          dueId: 'due-paid-1',
          unitLabel: 'A Blok D:16',
          reason:
              'Borç tamamen ödendi. Tutarı değiştirmek için önce ödemeyi geri alın, ardından ek borç oluşturun.',
        ),
      ],
    );
  }

  @override
  Future<List<DuesPeriodItem>> billingPeriods({String? siteId}) async => [
    DuesPeriodItem(
      id: 'p-oct',
      siteId: 's1',
      periodName: '2026-10',
      dueDate: DateTime(2026, 10, 15),
      status: 'CLOSED',
    ),
    DuesPeriodItem(
      id: 'p-nov',
      siteId: 's1',
      periodName: '2026-11',
      dueDate: DateTime(2026, 11, 15),
      status: 'OPEN',
    ),
  ];

  @override
  Future<List<HouseTypeTariff>> houseTypes({String? siteId}) async => [
    HouseTypeTariff(
      id: 'ht-1',
      siteId: 's1',
      typeName: '3+1',
      duesAmount: Decimal.parse('1500.00'),
    ),
  ];

  @override
  Future<List<HomeOwnerItem>> units({String? siteId}) async => [
    HomeOwnerItem(
      unitId: 'u1',
      siteId: 's1',
      block: 'A',
      unitNo: 1,
      floor: 1,
      ownerFullName: 'Ayşe Yılmaz',
      email: 'ayse@example.com',
      phone: '5550000001',
      landShare: '10',
      monthlyDues: Decimal.parse('1000.00'),
      isResident: true,
      mustChangePassword: false,
      createdAt: DateTime(2026, 1, 1),
    ),
    HomeOwnerItem(
      unitId: 'u2',
      siteId: 's1',
      block: 'A',
      unitNo: 2,
      floor: 1,
      ownerFullName: 'Fatma Kaya',
      email: 'fatma@example.com',
      phone: '5550000002',
      landShare: '10',
      monthlyDues: Decimal.parse('1000.00'),
      isResident: true,
      mustChangePassword: false,
      createdAt: DateTime(2026, 1, 1),
    ),
  ];

  Decimal statementPrincipalOutstanding = Decimal.parse('1000.00');
  List<StatementPeriodEntry> statementTimeline = const [];

  @override
  Future<ResidentStatement> unitStatement(String unitId) async {
    final isSecond = unitId == 'u2';
    final dueId = isSecond ? 'due-picked-2' : 'due-picked-1';
    final unitLabel = isSecond ? 'A Blok D:2' : 'A Blok D:1';
    final ownerName = isSecond ? 'Fatma Kaya' : 'Ayşe Yılmaz';
    return ResidentStatement(
      unitId: unitId,
      unitLabel: unitLabel,
      asOf: DateTime(2026, 11, 1),
      debtors: [
        StatementDebtor(
          debtorType: 'OWNER',
          name: ownerName,
          currentDue: statementPrincipalOutstanding,
          overdue1To30: Decimal.zero,
          overdue31To60: Decimal.zero,
          overdue61To90: Decimal.zero,
          overdue90Plus: Decimal.zero,
          principalOutstanding: statementPrincipalOutstanding,
          penaltyOutstanding: Decimal.zero,
          totalOutstanding: statementPrincipalOutstanding,
          advanceBalance: Decimal.zero,
          heldAdvanceBalance: Decimal.zero,
          timeline: statementTimeline,
          openItems: [
            StatementOpenItem(
              dueId: dueId,
              period: 'Ekim 2026',
              expenseType: 'OPERATIONAL_DUES',
              dueDate: DateTime(2026, 10, 15),
              daysOverdue: 0,
              principalOutstanding: statementPrincipalOutstanding,
              penaltyOutstanding: Decimal.zero,
              totalOutstanding: statementPrincipalOutstanding,
              operatingBudgetId: null,
              limitationWarning: false,
            ),
          ],
          jointlyLiableTotal: Decimal.zero,
          jointlyLiableOpenItems: const [],
        ),
      ],
      receipts: const [],
    );
  }
}

class _FakeAuthSecurityRepo implements AuthSecurityRepository {
  @override
  Future<bool> verifyStepUpPassword(String password) async =>
      password == 'secret';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePhase3Repo implements PaymentsPhase3Repository {
  @override
  Future<List<ExpenseItem>> expenses() async => const [];

  @override
  Future<List<PeriodSnapshot>> billingPeriodSnapshots(String periodId) async => [
    PeriodSnapshot(
      version: 1,
      closedBy: 'Yönetici',
      closedAt: DateTime.utc(2026, 11, 1),
      accrued: Decimal.parse('1400.00'),
      collected: Decimal.parse('600.00'),
      outstanding: Decimal.parse('800.00'),
      corrections: Decimal.zero,
    ),
  ];

  @override
  Future<DuesPeriodCollection> billingPeriodCollection(String periodId) async =>
      DuesPeriodCollection(
        periodId: periodId,
        accrued: Decimal.parse('1400.00'),
        collectedByClose: Decimal.parse('600.00'),
        collectedAfterClose: Decimal.zero,
        lateFeesAfterClose: Decimal.zero,
        correctionsAfterClose: Decimal.zero,
        currentOutstanding: Decimal.parse('800.00'),
        unitsOwing: 1,
        collectedPercent: Decimal.parse('42.9'),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePersonRepo implements PersonRepository {
  @override
  Future<PersonSearchPage> search({
    String query = '',
    String? context,
    String? unitId,
    int page = 1,
    int pageSize = 50,
  }) async => PersonSearchPage(
    items: [
      PersonSearchResult(
        person: PersonSummary(
          personId: 77,
          fullName: 'Mehmet Demir',
          email: 'mehmet@example.com',
          phone: '5550000077',
          role: 'OWNER',
          ownedUnits: 1,
          occupiedUnits: 1,
          login: PersonLogin.fromCode(null),
        ),
      ),
      PersonSearchResult(
        person: PersonSummary(
          personId: 88,
          fullName: 'Zeynep Kaya',
          email: 'zeynep@example.com',
          phone: '5550000088',
          role: 'OWNER',
          ownedUnits: 1,
          occupiedUnits: 1,
          login: PersonLogin.fromCode(null),
        ),
      ),
    ],
    total: 2,
    page: 1,
    pageSize: 50,
  );

  @override
  Future<PersonSummary?> getById(int personId) async => PersonSummary(
    personId: personId,
    fullName: personId == 88 ? 'Zeynep Kaya' : 'Mehmet Demir',
    email: personId == 88 ? 'zeynep@example.com' : 'mehmet@example.com',
    phone: personId == 88 ? '5550000088' : '5550000077',
    role: 'OWNER',
    ownedUnits: 1,
    occupiedUnits: 1,
    login: PersonLogin.fromCode(null),
  );

  @override
  PersonRef referenceFor(PersonSearchResult result) =>
      PersonRef.existing(result.person.personId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DeferredPersonRepo extends _FakePersonRepo {
  final Completer<PersonSummary?> lookupCompleter = Completer<PersonSummary?>();

  @override
  Future<PersonSummary?> getById(int personId) => lookupCompleter.future;
}

Future<void> _pickDue(WidgetTester tester, {String unit = 'u1'}) async {
  final button = find.byKey(const Key('btn_pick_correction_due'));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('correction_unit_$unit')));
  await tester.pumpAndSettle();
  final due = unit == 'u1' ? 'due-picked-1' : 'due-picked-2';
  await tester.tap(find.byKey(Key('correction_due_option_$due')));
  await tester.pumpAndSettle();
}

void main() {
  // covers: SC-07-11-95
  testWidgets('accountants can request corrections without the bulk tariff action', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AccrualCorrectionsPage(
        siteName: 'Test site',
        repository: _FakeCorrectionRepo(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('btn_new_accrual_correction')), findsOneWidget);
    expect(find.byKey(const Key('btn_bulk_tariff_correction')), findsNothing);
  });

  tearDown(resetDataRepositoriesForTest);

  group('AccrualSettingsPage', () {
    // covers: SC-07-09-11, SC-07-10-08
    testWidgets('toggles proration policy and updates accrual schedule', (
      tester,
    ) async {
      final repo = _FakeSettingsRepo();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AccrualSettingsPage(
            siteId: 's1',
            siteName: 'Güneş Sitesi',
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Kapalı'), findsOneWidget);
      await tester.tap(find.byKey(const Key('proration_policy_switch')));
      await tester.pumpAndSettle();
      expect(repo.proration, isTrue);
      expect(find.text('Açık'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('accrual_schedule_accrual_day')),
      );
      await tester.tap(find.byKey(const Key('accrual_schedule_accrual_day')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('accrual_day_option_5')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('accrual_schedule_due_day')),
      );
      await tester.tap(find.byKey(const Key('accrual_schedule_due_day')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('due_day_option_20')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.byKey(const Key('due_day_option_20')));
      await tester.pumpAndSettle();

      final saveBtn = find.byKey(const Key('accrual_schedule_save'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(repo.schedule.accrualDay, 5);
      expect(repo.schedule.dueDay, 20);
      expect(
        tester.widget<FilledButton>(saveBtn).onPressed,
        isNull,
      );
    });

    testWidgets('renders error state and retries when load fails (dark theme)', (
      tester,
    ) async {
      final repo = _FakeSettingsRepo()..failLoad = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: AccrualSettingsPage(
            siteId: 's1',
            siteName: 'Güneş Sitesi',
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tekrar Dene'), findsOneWidget);
      repo.failLoad = false;
      await tester.ensureVisible(find.text('Tekrar Dene'));
      await tester.tap(find.text('Tekrar Dene'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('proration_policy_card')), findsOneWidget);
    });
  });

  group('AccrualCorrectionsPage & workflows', () {
    // covers: SC-07-11-13
    testWidgets('filters, approves with step-up, and rejects corrections', (
      tester,
    ) async {
      final repo = _FakeCorrectionRepo()..requireStepUpOnce = true;
      RepositoryRegistry.register(
        person: () => _FakePersonRepo(),
        personDirectory: () => throw UnimplementedError(),
        paymentsPhase2: () => throw UnimplementedError(),
        paymentsPhase3: _FakePhase3Repo.new,
        payments: () => throw UnimplementedError(),
        authSecurity: _FakeAuthSecurityRepo.new,
        capitalProjects: () => throw UnimplementedError(),
        accrualCorrections: () => repo,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AccrualCorrectionsPage(
            siteId: 's1',
            siteName: 'Güneş Sitesi',
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('accrual_correction_101')), findsOneWidget);
      expect(find.byKey(const Key('accrual_correction_102')), findsOneWidget);

      await tester.tap(find.byKey(const Key('corrections_filter_pending')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('accrual_correction_101')), findsOneWidget);
      expect(find.byKey(const Key('accrual_correction_102')), findsNothing);

      await tester.tap(find.byKey(const Key('correction_approve_101')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_ok')));
      await tester.pumpAndSettle();

      // Step-up prompt opened because requireStepUpOnce was true.
      expect(find.byKey(const Key('step_up_password')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('step_up_password')),
        'secret',
      );
      await tester.tap(find.byKey(const Key('btn_step_up_verify')));
      await tester.pumpAndSettle();

      expect(repo.decided, [(101, true, null)]);

      // Request a new credit note and reject it.
      await tester.tap(find.byKey(const Key('corrections_filter_all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_new_accrual_correction')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn_pick_correction_due')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('correction_unit_u1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('correction_due_option_due-picked-1')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('correction_amount_field')),
        '125,50',
      );
      await tester.enterText(
        find.byKey(const Key('correction_reason_field')),
        'Fazla tahakkuk alacak dekontu',
      );
      await tester.tap(find.byKey(const Key('btn_submit_correction')));
      await tester.pumpAndSettle();

      expect(repo.requested.single.dueId, 'due-picked-1');
      expect(repo.requested.single.amount, Decimal.parse('125.50'));
      expect(find.byKey(const Key('accrual_correction_201')), findsOneWidget);

      await tester.tap(find.byKey(const Key('correction_reject_201')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('field_sp_prompt')),
        'Belgeler eksik',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_sp_prompt_submit')));
      await tester.pumpAndSettle();

      expect(repo.decided.last, (201, false, 'Belgeler eksik'));
    });

    // covers: SC-07-11-14, SC-07-11-15
    testWidgets('clears accrual correction errors once the values are fixed', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AccrualCorrectionsPage(
            siteId: 's1',
            siteName: 'Güneş Sitesi',
            repository: _FakeCorrectionRepo(),
            personRepository: _FakePersonRepo(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_new_accrual_correction')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_submit_correction')));
      await tester.pumpAndSettle();
      expect(find.text('Daire ve borç seçin.'), findsOneWidget);
      expect(find.text('Tutar zorunludur'), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn_pick_correction_due')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('correction_unit_u1')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('correction_due_option_due-picked-1')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('correction_amount_field')),
        '120',
      );
      await tester.pumpAndSettle();

      expect(find.text('Daire ve borç seçin.'), findsNothing);
      expect(find.text('Tutar zorunludur'), findsNothing);
      // covers: SC-07-11-97
      expect(find.textContaining('Malik: Ayşe Yılmaz'), findsOneWidget);
      expect(find.textContaining('due-picked'), findsNothing);
      expect(find.text('Borç No'), findsNothing);
    });

    // covers: SC-07-11-14, SC-07-11-25
    testWidgets('requests RESPONSIBILITY_TRANSFER with replacement shares and runs bulk tariff correction', (
      tester,
    ) async {
      final repo = _FakeCorrectionRepo();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AccrualCorrectionsPage(
            siteId: 's1',
            siteName: 'Güneş Sitesi',
            canBulkTariff: true,
            repository: repo,
            personRepository: _FakePersonRepo(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('btn_new_accrual_correction')));
      await tester.pumpAndSettle();

      await _pickDue(tester);
      await tester.tap(find.byKey(const Key('correction_kind_picker')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('correction_kind_option_RESPONSIBILITY_TRANSFER')),
      );
      await tester.pumpAndSettle();

      final addShareBtn = find.byKey(const Key('btn_add_replacement_share'));
      await tester.ensureVisible(addShareBtn);
      await tester.tap(addShareBtn);
      await tester.pumpAndSettle();
      final shareDebtor1 = find.byKey(const Key('correction_share_debtor_1'));
      await tester.ensureVisible(shareDebtor1);
      await tester.tap(shareDebtor1);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('share_debtor_option_TENANT')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('correction_share_amount_0')),
      );
      await tester.enterText(
        find.byKey(const Key('correction_share_amount_0')),
        '400,00',
      );
      await tester.ensureVisible(
        find.byKey(const Key('correction_share_amount_1')),
      );
      await tester.enterText(
        find.byKey(const Key('correction_share_amount_1')),
        '600,00',
      );
      await tester.ensureVisible(
        find.byKey(const Key('correction_reason_field')),
      );
      await tester.enterText(
        find.byKey(const Key('correction_reason_field')),
        'Ay ortası kiracı değişikliği',
      );
      await tester.tap(find.byKey(const Key('btn_submit_correction')));
      await tester.pumpAndSettle();

      expect(
        repo.requested.single.kind,
        AccrualCorrectionKind.responsibilityTransfer,
      );
      expect(repo.requested.single.replacementShares.length, 2);
      expect(
        repo.requested.single.replacementShares[0].amount,
        Decimal.parse('400.00'),
      );
      expect(
        repo.requested.single.replacementShares[1].debtorType,
        'TENANT',
      );

      // Now trigger EC-6 bulk tariff correction.
      await tester.tap(find.byKey(const Key('btn_bulk_tariff_correction')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('bulk_tariff_house_type_picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bulk_tariff_type_3+1')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('bulk_tariff_amount_field')),
        '1350,00',
      );
      await tester.enterText(
        find.byKey(const Key('bulk_tariff_reason_field')),
        'Genel kurul sonrası 3+1 tarife düzeltmesi',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('bulk_tariff_preview')), findsOneWidget);
      expect(find.textContaining('A Blok D:4'), findsOneWidget);
      expect(find.byKey(const Key('btn_cancel_bulk_tariff')), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_submit_bulk_tariff')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_ok')));
      await tester.pumpAndSettle();

      expect(repo.bulkRequests.length, 1);
      expect(repo.bulkRequests.single.$1, 'p-oct');
      expect(repo.bulkRequests.single.$2.houseType, '3+1');
      expect(
        repo.bulkRequests.single.$2.newAmount,
        Decimal.parse('1350.00'),
      );
      expect(find.byKey(const Key('bulk_tariff_result_card')), findsOneWidget);
      expect(find.textContaining('A Blok D:16'), findsOneWidget);
      expect(find.textContaining('Borç tamamen ödendi'), findsOneWidget);
      expect(find.textContaining('due-paid-1'), findsNothing);
      expect(find.textContaining('PAID'), findsNothing);
      expect(find.textContaining('CR-5'), findsNothing);
    });

    // covers: SC-07-11-14
    testWidgets(
      'allows replacement shares up to original principal on partially paid dues',
      (tester) async {
        final repo = _FakeCorrectionRepo()
          ..statementPrincipalOutstanding = Decimal.parse('800.00');
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: AccrualCorrectionsPage(
              siteId: 's1',
              siteName: 'Güneş Sitesi',
              repository: repo,
              personRepository: _FakePersonRepo(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('btn_new_accrual_correction')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('btn_pick_correction_due')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('correction_unit_u1')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('correction_due_option_due-picked-1')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('correction_kind_picker')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            const Key('correction_kind_option_RESPONSIBILITY_TRANSFER'),
          ),
        );
        await tester.pumpAndSettle();

        final addShareBtn = find.byKey(const Key('btn_add_replacement_share'));
        await tester.ensureVisible(addShareBtn);
        await tester.tap(addShareBtn);
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('correction_share_debtor_1')),
        );
        await tester.tap(find.byKey(const Key('correction_share_debtor_1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('share_debtor_option_TENANT')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('correction_share_amount_0')),
        );
        await tester.enterText(
          find.byKey(const Key('correction_share_amount_0')),
          '800,00',
        );
        await tester.ensureVisible(
          find.byKey(const Key('correction_share_amount_1')),
        );
        await tester.enterText(
          find.byKey(const Key('correction_share_amount_1')),
          '600,00',
        );
        await tester.ensureVisible(
          find.byKey(const Key('correction_reason_field')),
        );
        await tester.enterText(
          find.byKey(const Key('correction_reason_field')),
          'Kısmi ödenmiş borç için 1400 TL sorumluluk devri',
        );
        await tester.tap(find.byKey(const Key('btn_submit_correction')));
        await tester.pumpAndSettle();

        expect(repo.requested.length, 1);
        expect(
          repo.requested.single.replacementShares[0].amount,
          Decimal.parse('800.00'),
        );
        expect(
          repo.requested.single.replacementShares[1].amount,
          Decimal.parse('600.00'),
        );
      },
    );

    // covers: SC-07-11-14
    testWidgets(
      'enables person selection when opening CR-3 responsibility transfer from ClosedPeriodPage',
      (tester) async {
        final repo = _FakeCorrectionRepo();
        final personRepo = _FakePersonRepo();
        final period = DuesPeriodItem(
          id: 'p-oct',
          siteId: 's1',
          periodName: '2026-10',
          dueDate: DateTime(2026, 10, 15),
          status: 'CLOSED',
          reviewStatus: 'REVIEWED',
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ClosedPeriodPage(
              period: period,
              repository: _FakePhase3Repo(),
              accrualCorrectionRepository: repo,
              personRepository: personRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.text('Düzeltme yollarını gör'),
        );
        await tester.tap(find.text('Düzeltme yollarını gör'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Sorumluluk devri'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('correction_share_person_0')),
          findsOneWidget,
        );

        await _pickDue(tester);

        await tester.ensureVisible(
          find.byKey(const Key('btn_add_replacement_share')),
        );
        await tester.tap(find.byKey(const Key('btn_add_replacement_share')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('correction_share_person_0')),
        );
        await tester.tap(find.byKey(const Key('correction_share_person_0')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mehmet Demir'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('correction_share_person_1')),
        );
        await tester.tap(find.byKey(const Key('correction_share_person_1')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Zeynep Kaya'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('correction_share_amount_0')),
        );
        await tester.enterText(
          find.byKey(const Key('correction_share_amount_0')),
          '700,00',
        );
        await tester.ensureVisible(
          find.byKey(const Key('correction_share_amount_1')),
        );
        await tester.enterText(
          find.byKey(const Key('correction_share_amount_1')),
          '700,00',
        );
        await tester.ensureVisible(
          find.byKey(const Key('correction_reason_field')),
        );
        await tester.enterText(
          find.byKey(const Key('correction_reason_field')),
          'Satıcı ve alıcı malik arası pay devri',
        );
        await tester.tap(find.byKey(const Key('btn_submit_correction')));
        await tester.pumpAndSettle();

        expect(repo.requested.length, 1);
        expect(
          repo.requested.single.replacementShares[0].liablePersonId,
          77,
        );
        expect(
          repo.requested.single.replacementShares[1].liablePersonId,
          88,
        );
      },
    );

    // covers: SC-07-11-14
    testWidgets(
      'queries person directory without role-assignment context and selects existing owner',
      (tester) async {
        final repo = _FakeCorrectionRepo();
        final searchQueries = <Map<String, String>>[];
        final apiClient = SitePulseApiClient(
          baseUrlOverride: 'https://api.example.com',
          transport: MockClient((request) async {
            if (request.url.path == '/api/v1/site-admin/persons/search') {
              searchQueries.add(request.url.queryParameters);
              return http.Response.bytes(
                utf8.encode(
                  jsonEncode({
                    'items': [
                      {
                        'card': {
                          'person_id': 77,
                          'full_name': 'Mehmet Demir',
                          'email': 'mehmet@example.com',
                          'phone': '5550000077',
                          'roles': ['OWNER'],
                          'unit_labels': ['A Blok D:1'],
                          'owned_units': 1,
                          'occupied_units': 1,
                          'login': 'ACTIVE',
                          'version': 1,
                          'allowed_actions': <String>[],
                        },
                        'eligibility': null,
                      },
                    ],
                    'total': 1,
                    'page': 1,
                    'limit': 50,
                  }),
                ),
                200,
                headers: const {
                  'content-type': 'application/json; charset=utf-8',
                },
              );
            }
            if (request.url.path == '/api/v1/site-admin/persons/77/card') {
              return http.Response.bytes(
                utf8.encode(
                  jsonEncode({
                    'card': {
                      'person_id': 77,
                      'full_name': 'Mehmet Demir',
                      'email': 'mehmet@example.com',
                      'phone': '5550000077',
                      'roles': ['OWNER'],
                      'owned_units': 1,
                      'occupied_units': 1,
                      'login': 'ACTIVE',
                      'version': 1,
                    },
                  }),
                ),
                200,
                headers: const {
                  'content-type': 'application/json; charset=utf-8',
                },
              );
            }
            return http.Response('{}', 404);
          }),
        );
        final personRepo = ApiPersonRepository(client: apiClient);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: AccrualCorrectionsPage(
              siteId: 's1',
              siteName: 'Güneş Sitesi',
              repository: repo,
              personRepository: personRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('btn_new_accrual_correction')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('btn_pick_correction_due')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('correction_unit_u1')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('correction_due_option_due-picked-1')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('correction_kind_picker')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            const Key('correction_kind_option_RESPONSIBILITY_TRANSFER'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('correction_share_person_0')),
        );
        await tester.tap(find.byKey(const Key('correction_share_person_0')));
        await tester.pumpAndSettle();

        expect(searchQueries, isNotEmpty);
        expect(searchQueries.first.containsKey('context'), isFalse);
        expect(searchQueries.first.containsKey('unit_id'), isFalse);

        await tester.tap(find.text('Mehmet Demir'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('correction_share_amount_0')),
        );
        await tester.enterText(
          find.byKey(const Key('correction_share_amount_0')),
          '1000,00',
        );
        await tester.ensureVisible(
          find.byKey(const Key('correction_reason_field')),
        );
        await tester.enterText(
          find.byKey(const Key('correction_reason_field')),
          'Mevcut malike sorumluluk devri',
        );
        await tester.tap(find.byKey(const Key('btn_submit_correction')));
        await tester.pumpAndSettle();

        expect(repo.requested.single.replacementShares.single.liablePersonId, 77);
      },
    );

    // covers: SC-07-11-14
    testWidgets('a settled due can be picked from the unit statement', (
      tester,
    ) async {
      final repo = _FakeCorrectionRepo()
        ..statementTimeline = [
          StatementPeriodEntry(
            dueId: 'due-paid',
            period: 'Eylül 2026',
            principalCharged: Decimal.parse('1000.00'),
            penaltyCharged: Decimal.zero,
            paid: Decimal.parse('1000.00'),
            outstanding: Decimal.zero,
            runningBalance: Decimal.zero,
          ),
        ];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AccrualCorrectionsPage(
            siteId: 's1',
            siteName: 'Güneş Sitesi',
            repository: repo,
            personRepository: _FakePersonRepo(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_new_accrual_correction')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_pick_correction_due')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('correction_unit_u1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('correction_due_option_due-paid')));
      await tester.pumpAndSettle();

      expect(find.textContaining(RegExp('Eylül 2026 · .* · Ödendi')), findsOneWidget);
    });

    testWidgets(
      'clears selected people and liability summary when switching the picked debt',
      (tester) async {
        final repo = _FakeCorrectionRepo();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: AccrualCorrectionsPage(
              siteId: 's1',
              siteName: 'Güneş Sitesi',
              repository: repo,
              personRepository: _FakePersonRepo(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('btn_new_accrual_correction')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('btn_pick_correction_due')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('correction_unit_u1')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('correction_due_option_due-picked-1')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('A Blok D:1'), findsOneWidget);

        await tester.tap(find.byKey(const Key('correction_kind_picker')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            const Key('correction_kind_option_RESPONSIBILITY_TRANSFER'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('correction_share_person_0')),
        );
        await tester.tap(find.byKey(const Key('correction_share_person_0')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mehmet Demir'));
        await tester.pumpAndSettle();
        expect(find.text('Mehmet Demir'), findsOneWidget);

        // Switching to another unit's liability clears the previously chosen person.
        await tester.ensureVisible(
          find.byKey(const Key('btn_pick_correction_due')),
        );
        await tester.tap(find.byKey(const Key('btn_pick_correction_due')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('correction_unit_u2')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('correction_due_option_due-picked-2')),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('A Blok D:2'), findsOneWidget);
        expect(find.text('Mehmet Demir'), findsNothing);
        expect(find.text('Kişi seç (isteğe bağlı)'), findsOneWidget);

        // Select a person again, then pick the first debt again: the person resets.
        await tester.ensureVisible(
          find.byKey(const Key('correction_share_person_0')),
        );
        await tester.tap(find.byKey(const Key('correction_share_person_0')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Zeynep Kaya'));
        await tester.pumpAndSettle();
        expect(find.text('Zeynep Kaya'), findsOneWidget);

        await _pickDue(tester, unit: 'u1');

        expect(find.textContaining('A Blok D:2'), findsNothing);
        expect(find.text('Zeynep Kaya'), findsNothing);
        expect(find.textContaining('due-picked'), findsNothing);

        await tester.ensureVisible(
          find.byKey(const Key('correction_share_amount_0')),
        );
        await tester.enterText(
          find.byKey(const Key('correction_share_amount_0')),
          '500,00',
        );
        await tester.ensureVisible(
          find.byKey(const Key('correction_reason_field')),
        );
        await tester.enterText(
          find.byKey(const Key('correction_reason_field')),
          'Manuel borç no ile düzeltme',
        );
        await tester.tap(find.byKey(const Key('btn_submit_correction')));
        await tester.pumpAndSettle();

        expect(repo.requested.single.dueId, 'due-picked-1');
        expect(
          repo.requested.single.replacementShares.single.liablePersonId,
          isNull,
        );
      },
    );

    // covers: SC-07-11-14
    testWidgets(
      'ignores deferred person lookup that resolves after the debt changes',
      (tester) async {
        final repo = _FakeCorrectionRepo();
        final personRepo = _DeferredPersonRepo();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: AccrualCorrectionsPage(
              siteId: 's1',
              siteName: 'Güneş Sitesi',
              repository: repo,
              personRepository: personRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('btn_new_accrual_correction')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('btn_pick_correction_due')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('correction_unit_u1')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('correction_due_option_due-picked-1')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('correction_kind_picker')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            const Key('correction_kind_option_RESPONSIBILITY_TRANSFER'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('correction_share_person_0')),
        );
        await tester.tap(find.byKey(const Key('correction_share_person_0')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mehmet Demir'));
        await tester.pumpAndSettle();

        // A neutral label is shown while getById is pending, never an id (#2001).
        expect(find.text('Seçilen kişi'), findsOneWidget);
        expect(find.text('Kişi #77'), findsNothing);

        // User picks another debt before the slow getById call finishes.
        await _pickDue(tester, unit: 'u2');
        expect(find.text('Kişi #77'), findsNothing);
        expect(find.text('Kişi seç (isteğe bağlı)'), findsOneWidget);

        // Resolving the stale lookup must not restore the cleared person.
        personRepo.lookupCompleter.complete(
          PersonSummary(
            personId: 77,
            fullName: 'Mehmet Demir',
            email: 'mehmet@example.com',
            phone: '5550000077',
            role: 'OWNER',
            ownedUnits: 1,
            occupiedUnits: 1,
            login: PersonLogin.fromCode(null),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Mehmet Demir'), findsNothing);
        expect(find.text('Kişi #77'), findsNothing);
        expect(find.text('Kişi seç (isteğe bağlı)'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('correction_share_amount_0')),
        );
        await tester.enterText(
          find.byKey(const Key('correction_share_amount_0')),
          '500,00',
        );
        await tester.ensureVisible(
          find.byKey(const Key('correction_reason_field')),
        );
        await tester.enterText(
          find.byKey(const Key('correction_reason_field')),
          'Geciken kişi sorgusu sonrası yeni borç',
        );
        await tester.tap(find.byKey(const Key('btn_submit_correction')));
        await tester.pumpAndSettle();

        expect(repo.requested.single.dueId, 'due-picked-2');
        expect(
          repo.requested.single.replacementShares.single.liablePersonId,
          isNull,
        );
      },
    );

    testWidgets('FinanceHubView exposes Düzeltmeler tab wired to AccrualCorrectionsView', (
      tester,
    ) async {
      final repo = _FakeCorrectionRepo();
      RepositoryRegistry.register(
        person: () => _FakePersonRepo(),
        personDirectory: () => throw UnimplementedError(),
        paymentsPhase2: () => throw UnimplementedError(),
        paymentsPhase3: _FakePhase3Repo.new,
        payments: () => throw UnimplementedError(),
        authSecurity: _FakeAuthSecurityRepo.new,
        capitalProjects: () => throw UnimplementedError(),
        accrualCorrections: () => repo,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: FinanceHubView(repository: _FakePhase3Repo()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('finance_tab_corrections')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('accrual_correction_101')), findsOneWidget);
    });
  });
}
