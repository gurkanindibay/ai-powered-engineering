import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/year_close/fiscal_year_page.dart';
import 'package:sitepulse/ui/components/year_close/year_close_labels.dart';
import 'package:sitepulse/ui/components/year_close/year_close_wizard.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/models/management_term_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/repositories/statement_balance_repository.dart';

CloseCheckResult _check(String id, String status) => CloseCheckResult(
  checkId: id,
  severity: status == 'WARNING' ? 'WARNING' : 'BLOCKING',
  status: status,
  message: id,
  reasonRequired: status == 'WARNING',
);

/// A year with one open month that the wizard closes before the year.
class _Site {
  bool hasAccountant = false;
  bool modeUnavailable = false;
  bool monthClosed = false;
  bool yearClosed = false;
  int statementAccounts = 0;
  final Map<String, Decimal> statements = {};
  String? refuseYearCloseWith;
  List<AcceptedCloseWarning>? monthWarnings;
  String? changeNote;
  bool monthReopened = false;
  bool includeWarningDebtor = false;
  bool includeBeforeStart = false;
  Map<String, String>? yearReasons;
  bool yearOpen = false;
  bool yearStarted = false;
  String? endDate;
}

class _Years implements FiscalYearRepository {
  @override
  Future<List<OperatingBudget>> adoptableBudgets(int year) async => const [];

  @override
  Future<List<ElectionCandidate>> electionCandidates() async => const [];
  @override
  Future<List<AccountableManager>> accountableManagers(int year) async =>
      const [];

  @override
  Future<List<FiscalYearOverview>> fiscalYearTimeline() => fiscalYears();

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
  }) => throw UnimplementedError();

  _Years(this.site);
  final _Site site;

  FiscalYearSnapshot get _figures => FiscalYearSnapshot(
    year: 2026,
    version: 1,
    totalIncome: Decimal.parse('1200'),
    totalExpense: Decimal.parse('900'),
    reserveBalance: Decimal.parse('100'),
    debtors: [
      FiscalYearDebtor(
        unitLabel: 'A-1',
        balance: Decimal.parse('60'),
        daysOverdue: 77,
      ),
      if (site.includeWarningDebtor)
        FiscalYearDebtor(
          unitLabel: 'B-2',
          balance: Decimal.parse('40'),
          daysOverdue: 30,
        ),
    ],
  );

  @override
  Future<List<FiscalYearOverview>> fiscalYears() async => [
    FiscalYearOverview(
      year: 2026,
      state: site.yearOpen
          ? 'OPEN'
          : site.yearClosed
          ? 'CLOSED'
          : 'CLOSING',
      endDate: site.endDate,
      closedMonthCount: site.monthClosed ? 2 : 1,
      snapshotVersion: site.yearClosed ? 1 : null,
      months: [
        if (site.includeBeforeStart)
          for (var month = 1; month <= 8; month++)
            FiscalYearMonth(
              periodKey: '2026-${month.toString().padLeft(2, '0')}',
              status: 'CLOSED',
              beforeStart: true,
            ),
        const FiscalYearMonth(
          periodKey: '2026-11',
          periodId: '11',
          status: 'CLOSED',
        ),
        FiscalYearMonth(
          periodKey: '2026-12',
          periodId: '12',
          status: site.monthClosed
              ? 'CLOSED'
              : site.monthReopened
              ? 'REOPENED'
              : 'OPEN',
        ),
      ],
    ),
  ];

  @override
  Future<CloseEvaluation> yearCloseChecks(int year) async => CloseEvaluation(
    periodId: 'fiscal-year-$year',
    periodKey: '$year',
    canClose: site.monthClosed,
    checks: [
      _check('YC1', site.monthClosed ? 'PASSED' : 'BLOCKED'),
      if (site.statementAccounts > 0)
        _check(
          'YC3',
          site.statements.length == site.statementAccounts
              ? 'PASSED'
              : 'BLOCKED',
        ),
      _check('YC6', 'WARNING'),
    ],
  );

  @override
  Future<FiscalYearSnapshot> yearClosePreview(int year) async => _figures;

  @override
  Future<FiscalYearSnapshot?> fiscalYearSnapshot(int year) async =>
      site.yearClosed ? _figures : null;

  @override
  Future<void> startFiscalYearClose(int year) async {
    site.yearStarted = true;
    site.yearOpen = false;
  }

  @override
  Future<void> closeFiscalYear(int year, Map<String, String> reasons) async {
    if (site.refuseYearCloseWith != null) {
      throw Exception(site.refuseYearCloseWith);
    }
    site.yearReasons = reasons;
    site.yearClosed = true;
  }
}

class _Periods extends Fake implements PaymentsPhase3Repository {
  _Periods(this.site);
  final _Site site;

  @override
  Future<SiteModeStatus> siteMode() async {
    if (site.modeUnavailable) throw StateError('Offline');
    return SiteModeStatus(isSimple: false, hasAccountant: site.hasAccountant);
  }

  @override
  Future<CloseEvaluation> billingPeriodCloseChecks(String periodId) async =>
      CloseEvaluation(
        periodId: periodId,
        periodKey: '2026-12',
        canClose: true,
        checks: [_check('C9', 'WARNING')],
      );

  @override
  Future<void> closeBillingPeriodsThrough(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  }) async {
    site.monthWarnings = acceptedWarnings;
    this.site.changeNote = changeNote;
    site.monthClosed = true;
  }
}

class _Statements implements StatementBalanceRepository {
  _Statements(this.site);
  final _Site site;

  @override
  Future<YearEndStatementBalances> yearEndStatements(int year) async =>
      YearEndStatementBalances(
        businessDate: '2026-12-31',
        accounts: [
          for (var i = 1; i <= site.statementAccounts; i++)
            StatementBalanceAccount(
              id: '$i',
              bankName: 'Bank $i',
              iban: 'TR$i',
            ),
        ],
      );

  @override
  Future<void> recordStatementBalance({
    required String accountId,
    required String businessDate,
    required Decimal closingBalance,
  }) async => site.statements[accountId] = closingBalance;
}

Future<void> _tap(WidgetTester tester, String key) async {
  final target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _write(WidgetTester tester, String key, String text) async {
  final target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.enterText(target, text);
  await tester.pumpAndSettle();
}

bool _enabled(WidgetTester tester, String key) =>
    tester.widget<FilledButton>(find.byKey(Key(key))).onPressed != null;

void main() {
  // covers: SC-07-17-23
  testWidgets('the manager hands year close to an assigned accountant', (
    tester,
  ) async {
    final site = _Site()..hasAccountant = true;
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(repository: _Years(site), periods: _Periods(site)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('year_close_start')), findsNothing);
    expect(find.byKey(const Key('year_close_accountant_note')), findsOneWidget);
    expect(
      find.text('Yıl sonu kapanışını atanan muhasebeci yapar.'),
      findsOneWidget,
    );
  });

  // covers: SC-07-17-26
  testWidgets(
    'months before the site start collapse into one Sistem öncesi chip',
    (tester) async {
      final site = _Site()..includeBeforeStart = true;
      await tester.pumpWidget(
        MaterialApp(
          home: FiscalYearPage(
            repository: _Years(site),
            periods: _Periods(site),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sistem öncesi (8 ay)'), findsOneWidget);
      expect(find.textContaining('Sistem öncesi ·'), findsNothing);
    },
  );

  // covers: SC-07-17-24
  testWidgets('the manager can retry when close authority is unavailable', (
    tester,
  ) async {
    final site = _Site()..modeUnavailable = true;
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(repository: _Years(site), periods: _Periods(site)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('year_close_start')), findsNothing);
    final retry = find.byKey(const Key('year_close_mode_retry'));
    expect(retry, findsOneWidget);
    site.modeUnavailable = false;
    await _tap(tester, 'year_close_mode_retry');
    expect(find.byKey(const Key('year_close_start')), findsOneWidget);
  });

  testWidgets('the assigned accountant can start year close', (tester) async {
    final site = _Site()..hasAccountant = true;
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(
          repository: _Years(site),
          periods: _Periods(site),
          role: UserRole.accountant,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('year_close_start')), findsOneWidget);
  });

  // covers: SC-07-17-28
  testWidgets('the accountant starts an ended open year from the year page', (
    tester,
  ) async {
    final site = _Site()
      ..hasAccountant = true
      ..monthClosed = true
      ..yearOpen = true
      ..endDate = '2020-12-31';
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(
          repository: _Years(site),
          periods: _Periods(site),
          role: UserRole.accountant,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('year_close_start')), findsOneWidget);

    await _tap(tester, 'year_close_start');

    expect(site.yearStarted, isTrue);
    expect(site.yearOpen, isFalse);
    expect(find.byType(YearCloseWizard), findsOneWidget);
  });

  // covers: SC-07-17-28
  testWidgets('an open year that has not ended shows no start action', (
    tester,
  ) async {
    final site = _Site()
      ..hasAccountant = true
      ..yearOpen = true
      ..endDate = '2099-12-31';
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(
          repository: _Years(site),
          periods: _Periods(site),
          role: UserRole.accountant,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('year_close_start')), findsNothing);
  });
  // covers: SC-07-12-75
  test('a failed YC4 lists the ledger differences the server named', () {
    final check = CloseCheckResult.fromJson(const {
      'check_id': 'YC4',
      'status': 'BLOCKED',
      'accounts': ['Yedek akçe: defter 50,00', 'Mizan dengede değil'],
    });

    expect(
      yearCheckText(check),
      endsWith('Farklar:\nYedek akçe: defter 50,00\nMizan dengede değil'),
    );
  });

  // covers: SC-07-14-13
  testWidgets('a reopened month needs a what-changed note to close', (
    tester,
  ) async {
    final site = _Site()..monthReopened = true;
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(repository: _Years(site), periods: _Periods(site)),
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, 'year_close_start');
    await _write(tester, 'year_close_reason_2026-12_C9', 'İtiraz inceleniyor');
    expect(_enabled(tester, 'year_close_close_months'), isFalse);

    await _write(tester, 'year_close_change_note', 'short');
    expect(_enabled(tester, 'year_close_close_months'), isFalse);
    await _write(tester, 'year_close_change_note', 'Late supplier invoice');
    await _tap(tester, 'year_close_close_months');
    expect(site.changeNote, 'Late supplier invoice');
  });

  test('a failed YC3 lists the accounts the server named', () {
    final check = CloseCheckResult.fromJson(const {
      'check_id': 'YC3',
      'status': 'BLOCKED',
      'accounts': ['Bank Two (TR00)'],
    });

    expect(
      yearCheckText(check),
      'Yıl sonu banka bakiyeleri ekstre ile tutmalı.\nHesaplar: Bank Two (TR00)',
    );
  });

  // covers: SC-07-17-13
  testWidgets('saving one account keeps what was typed for the other and '
      'reads the year checks again', (tester) async {
    final site = _Site()..statementAccounts = 2;
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(
          repository: _Years(site),
          periods: _Periods(site),
          statements: _Statements(site),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _write(tester, 'statement_balance_1', '10,00');
    await _write(tester, 'statement_balance_2', '20,00');

    await _tap(tester, 'statement_balance_save_1');
    expect(find.text('20,00'), findsOneWidget);
    await _tap(tester, 'statement_balance_save_2');

    expect(site.statements, {
      '1': Decimal.parse('10'),
      '2': Decimal.parse('20'),
    });
    // YC3 passes once both are recorded, so the card is gone.
    expect(find.byKey(const Key('statement_balance_1')), findsNothing);
  });

  // covers: SC-07-17-09
  testWidgets('closes the open month and the year in one wizard session', (
    tester,
  ) async {
    final site = _Site();
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(repository: _Years(site), periods: _Periods(site)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 ayın 1 tanesi kapalı'), findsOneWidget);

    await _tap(tester, 'year_close_start');
    expect(_enabled(tester, 'year_close_to_preview'), isFalse);
    expect(_enabled(tester, 'year_close_close_months'), isFalse);

    await _write(tester, 'year_close_reason_2026-12_C9', 'İtiraz inceleniyor');
    await _tap(tester, 'year_close_close_months');
    expect(site.monthWarnings!.single.periodId, '12');
    expect(site.monthWarnings!.single.reason, 'İtiraz inceleniyor');

    await _tap(tester, 'year_close_to_preview');
    expect(
      find.textContaining('Genel kurul kararına kadar taslak'),
      findsOneWidget,
    );
    await _tap(tester, 'year_close_to_warnings');
    expect(_enabled(tester, 'year_close_to_confirm'), isFalse);
    await _write(tester, 'year_close_reason_YC6', 'Taslak ocakta hazırlanacak');
    await _tap(tester, 'year_close_to_confirm');
    expect(
      find.text('2026 kapanacak ve denetime gönderilecek.'),
      findsOneWidget,
    );
    expect(
      find.text('Aralık 2026 · Açık itiraz var. Gerekçe: İtiraz inceleniyor'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Gelecek yılın işletme projesi hazır olmalı. '
        'Gerekçe: Taslak ocakta hazırlanacak',
      ),
      findsOneWidget,
    );

    await _tap(tester, 'year_close_confirm');
    expect(site.yearReasons, {'YC6': 'Taslak ocakta hazırlanacak'});
    expect(find.text('2026 hesapları denetime hazır.'), findsOneWidget);

    await _tap(tester, 'year_close_done');
    expect(find.textContaining('Yıl kapandı'), findsOneWidget);
    expect(find.text('Yıl sonu özeti · v1'), findsOneWidget);
    expect(find.byKey(const Key('year_close_start')), findsNothing);
  });

  testWidgets(
    'when the year close is refused then the catalogue text is shown, '
    'not the bare code',
    (tester) async {
      final site = _Site()
        ..monthClosed = true
        ..refuseYearCloseWith = 'RC-10: 1 check is blocking';
      await tester.pumpWidget(
        MaterialApp(
          home: FiscalYearPage(
            repository: _Years(site),
            periods: _Periods(site),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _tap(tester, 'year_close_start');
      await _tap(tester, 'year_close_to_preview');
      await _tap(tester, 'year_close_to_warnings');
      await _write(
        tester,
        'year_close_reason_YC6',
        'Taslak ocakta hazırlanacak',
      );
      await _tap(tester, 'year_close_to_confirm');
      await _tap(tester, 'year_close_confirm');

      expect(
        find.textContaining('Kapanış engelleri var. Engelleri inceleyin.'),
        findsWidgets,
      );
      expect(find.textContaining('(RC-10)'), findsNothing);
    },
  );

  testWidgets('blocked year-close checks are styled with error color', (
    tester,
  ) async {
    final site = _Site();
    await tester.pumpWidget(
      MaterialApp(
        home: FiscalYearPage(repository: _Years(site), periods: _Periods(site)),
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, 'year_close_start');

    final context = tester.element(find.byType(YearCloseWizard));
    final errorColor = Theme.of(context).colorScheme.error;
    final blockedIcon = tester.widget<Icon>(find.byIcon(Icons.block));
    expect(blockedIcon.color, errorColor);

    final blockedText = tester.widget<Text>(
      find.textContaining('ayları kapalı olmalı'),
    );
    expect(find.textContaining(RegExp(r'Y?C\d+ ·')), findsNothing);
    expect(blockedText.style?.color, errorColor);
    expect(blockedText.style?.fontWeight, FontWeight.w600);

    final blockedContainer = tester.widget<Container>(
      find
          .ancestor(
            of: find.byIcon(Icons.block),
            matching: find.byType(Container),
          )
          .first,
    );
    final decoration = blockedContainer.decoration! as BoxDecoration;
    expect(decoration.color, errorColor.withValues(alpha: 0.12));
    expect(
      decoration.border,
      Border.all(color: errorColor.withValues(alpha: 0.45)),
    );

    final warningColor = SpTone.warning.foreground(context);
    final warningIcon = tester.widget<Icon>(
      find.byIcon(Icons.warning_amber_rounded).first,
    );
    expect(warningIcon.color, warningColor);
    final warningText = tester.widget<Text>(
      find.textContaining('projesi hazır olmalı'),
    );
    expect(warningText.style?.color, warningColor);
  });

  testWidgets('preview renders structured financial and debtor summary cards', (
    tester,
  ) async {
    final site = _Site()
      ..monthClosed = true
      ..includeWarningDebtor = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: FiscalYearPage(repository: _Years(site), periods: _Periods(site)),
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, 'year_close_start');
    await _tap(tester, 'year_close_to_preview');

    final financialCard = find.byKey(const Key('year_close_financial_card'));
    final debtorsCard = find.byKey(const Key('year_close_debtors_card'));
    expect(financialCard, findsOneWidget);
    expect(debtorsCard, findsOneWidget);

    expect(
      find.descendant(of: financialCard, matching: find.text('Mali özet')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: financialCard, matching: find.text('Gelir')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: financialCard, matching: find.text('Gider')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: financialCard, matching: find.text('Yedek akçe')),
      findsOneWidget,
    );

    final context = tester.element(financialCard);
    final incomeText = tester.widget<Text>(
      find.descendant(
        of: financialCard,
        matching: find.textContaining('1.200,00'),
      ),
    );
    expect(incomeText.textAlign, TextAlign.end);
    expect(incomeText.style?.fontWeight, FontWeight.bold);
    expect(incomeText.style?.color, SpTone.success.foreground(context));

    final expenseText = tester.widget<Text>(
      find.descendant(
        of: financialCard,
        matching: find.textContaining('900,00'),
      ),
    );
    expect(expenseText.textAlign, TextAlign.end);
    expect(expenseText.style?.color, SpTone.danger.foreground(context));

    expect(
      find.descendant(of: debtorsCard, matching: find.text('Borçlu daire')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: debtorsCard, matching: find.text('Toplam borç')),
      findsOneWidget,
    );
    final debtorARow = find.ancestor(
      of: find.text('A-1'),
      matching: find.byType(Row),
    );
    expect(debtorARow, findsOneWidget);
    final dangerBadge = tester.widget<SpStatusBadge>(
      find.descendant(of: debtorARow, matching: find.byType(SpStatusBadge)),
    );
    expect(dangerBadge.label, '77 gün');
    expect(dangerBadge.tone, SpTone.danger);

    final debtAmount = tester.widget<Text>(
      find.descendant(of: debtorARow, matching: find.textContaining('60,00')),
    );
    expect(debtAmount.textAlign, TextAlign.end);

    final debtorBRow = find.ancestor(
      of: find.text('B-2'),
      matching: find.byType(Row),
    );
    expect(debtorBRow, findsOneWidget);
    final warningBadge = tester.widget<SpStatusBadge>(
      find.descendant(of: debtorBRow, matching: find.byType(SpStatusBadge)),
    );
    expect(warningBadge.label, '30 gün');
    expect(warningBadge.tone, SpTone.warning);
  });
}
