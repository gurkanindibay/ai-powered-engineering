import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/billing_period_close_controller.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse/ui/components/dues/dues_period_matrix.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

class _PeriodsController extends DashboardController {
  _PeriodsController(this._periods, this._summary, this._evaluation)
    : super(startAuthenticated: true);

  final List<DuesPeriodItem> _periods;
  final DuesPeriodSummary? _summary;
  final CloseEvaluation? _evaluation;

  @override
  List<DuesPeriodItem> get duesPeriods => _periods;

  @override
  Future<DuesPeriodSummary?> fetchDuesPeriodSummary(String periodId) async =>
      _summary;
}

class _CloseRepository implements PaymentsPhase3Repository {
  _CloseRepository(this.evaluation, [this.evaluations]);

  final CloseEvaluation? evaluation;
  final Map<String, CloseEvaluation?>? evaluations;
  SiteModeStatus? mode;
  final List<String> closed = [];
  List<AcceptedCloseWarning> receivedWarnings = const [];
  String? receivedChangeNote;
  Object? closeThroughError;
  Object? closeError;
  final List<(String, int?)> downloadedPacks = [];

  @override
  Future<SiteModeStatus> siteMode() async =>
      mode ?? const SiteModeStatus(isSimple: false);

  @override
  Future<List<int>> closingPackPdf(String periodId, int? version) async {
    downloadedPacks.add((periodId, version));
    return const [];
  }

  @override
  Future<BillingPeriodClosePolicy> billingPeriodClosePolicy() async =>
      BillingPeriodClosePolicy(
        autoCloseEnabled: mode?.autoCloseEnabled ?? false,
        autoCloseDay: 10,
        maxOpenPeriods: 2,
      );

  @override
  Future<List<PeriodReopenRequest>> periodReopenRequests({
    String? status,
  }) async => [];

  @override
  Future<CloseEvaluation> billingPeriodCloseChecks(String periodId) async =>
      evaluations?[periodId] ??
      evaluation ??
      CloseEvaluation(
        periodId: periodId,
        periodKey: '2026-10',
        canClose: true,
        checks: List.generate(
          10,
          (index) => CloseCheckResult(
            checkId: 'C${index + 1}',
            severity: 'BLOCKING',
            status: 'PASSED',
            message: 'Passed',
            reasonRequired: false,
          ),
        ),
      );

  @override
  Future<void> closeBillingPeriod(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  }) async {
    if (closeError != null) throw closeError!;
    closed.add(periodId);
    receivedWarnings = acceptedWarnings;
    receivedChangeNote = changeNote;
  }

  @override
  Future<void> closeBillingPeriodsThrough(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  }) async {
    if (closeThroughError != null) throw closeThroughError!;
    await closeBillingPeriod(
      periodId,
      acceptedWarnings: acceptedWarnings,
      changeNote: changeNote,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

_PeriodsController _controller({
  DuesPeriodSummary? summary,
  CloseEvaluation? evaluation,
  List<DuesPeriodItem>? periods,
}) => _PeriodsController(
  periods ??
      [
        DuesPeriodItem(
          id: 'p1',
          siteId: 's1',
          periodName: 'Ekim 2026',
          dueDate: DateTime(2026, 10, 31),
          status: 'ACTIVE',
        ),
      ],
  summary,
  evaluation,
);

Future<_CloseRepository> _openCloseDialog(
  WidgetTester tester,
  _PeriodsController controller, {
  Map<String, CloseEvaluation?>? evaluations,
}) async {
  final repository = _CloseRepository(controller._evaluation, evaluations);
  await tester.binding.setSurfaceSize(const Size(1200, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: DuesPeriodMatrix(controller: controller, repository: repository),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('period_action_close_p1')));
  await tester.pumpAndSettle();
  return repository;
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

bool _enabled(WidgetTester tester, String key) =>
    tester.widget<FilledButton>(find.byKey(Key(key))).onPressed != null;

void main() {
  // covers: SC-07-23-18
  testWidgets('the period page explains and opens a blocked automatic close', (
    tester,
  ) async {
    final controller = _controller();
    final repository = _CloseRepository(null)
      ..mode = const SiteModeStatus(
        isSimple: true,
        canSwitch: true,
        autoCloseEnabled: true,
        autoCloseAttention: AutoCloseAttention.reminderPending,
        autoCloseRetryDate: '2026-11-12',
      );
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DuesPeriodMatrix(
            controller: controller,
            repository: repository,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Otomatik kapanış tamamlanmadı · '),
      findsOneWidget,
    );
    expect(
      find.textContaining('3 günlük bekleme süresini tamamlamadı'),
      findsOneWidget,
    );
    expect(
      find.textContaining('12.11.2026 tarihinde yeniden denenecek'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Bu sınır otomatik kapanış ayarını değiştirmez'),
      findsOneWidget,
    );

    await _tapKey(tester, 'billing_period_auto_close_review');
    expect(find.byKey(const Key('period_close_next_p1')), findsOneWidget);
  });
  test('close through distinguishes conflicts from other failures', () async {
    final repository = _CloseRepository(null);
    final controller = BillingPeriodCloseController(repository: repository);
    repository.closeThroughError = ApiException(
      statusCode: 409,
      message: 'Conflict',
    );
    expect(await controller.closeThrough('p1'), CloseThroughResult.conflict);
    repository.closeThroughError = ApiException(
      statusCode: 500,
      message: 'Failure',
    );
    expect(await controller.closeThrough('p1'), CloseThroughResult.failure);
    repository.closeThroughError = null;
    expect(await controller.closeThrough('p1'), CloseThroughResult.success);
    controller.dispose();
  });

  // covers: SC-07-12-10, SC-07-15-08
  testWidgets('when the close dialog opens then it shows the period figures '
      'and the carry-forward notice', (tester) async {
    final controller = _controller(
      summary: DuesPeriodSummary(
        periodId: 'p1',
        accrued: Decimal.parse('1000.00'),
        collected: Decimal.parse('600.00'),
        outstanding: Decimal.parse('400.00'),
        unitsOwing: 3,
      ),
    );
    final repository = await _openCloseDialog(tester, controller);

    expect(find.text('Borcu olan daire sayısı: 3'), findsOneWidget);
    expect(find.textContaining('Tahakkuk:'), findsOneWidget);
    expect(find.textContaining('Tahsil edilen:'), findsOneWidget);
    expect(find.textContaining('Kalan borç:'), findsOneWidget);
    expect(repository.closed, isEmpty);

    await _tapKey(tester, 'period_close_next_p1');
    expect(find.textContaining('devredilir'), findsOneWidget);
    expect(find.textContaining('açık ayda kaydedilir'), findsOneWidget);
    expect(repository.closed, isEmpty);

    await _tapKey(tester, 'period_close_confirm_p1');
    expect(repository.closed, ['p1']);
    expect(find.text('Ekim 2026 dönemi kapatıldı.'), findsOneWidget);
    expect(
      find.text('Sonraki adım: kapanış paketini indirin.'),
      findsOneWidget,
    );
    await _tapKey(tester, 'period_close_pack_p1');
    expect(repository.downloadedPacks, [('p1', null)]);

    await _tapKey(tester, 'period_close_done_p1');
    expect(find.byKey(const Key('period_close_result_p1')), findsNothing);
  });

  // covers: SC-07-12-10, SC-07-15-07
  testWidgets('when the summary cannot load then the checks still show and '
      'cancel closes nothing', (tester) async {
    final controller = _controller();
    final repository = await _openCloseDialog(tester, controller);

    expect(find.text('Dönem özeti şu an yüklenemedi.'), findsOneWidget);
    await _tapKey(tester, 'period_close_passed_p1');
    expect(find.text('Deneme mizanı dengede.'), findsOneWidget);
    expect(find.text('Onay bekleyen gider yok.'), findsOneWidget);
    expect(find.text('Deneme mizanı dengede değil.'), findsNothing);
    expect(find.text('Onay bekleyen gider var.'), findsNothing);
    expect(find.textContaining(RegExp(r'C\d+ ·')), findsNothing);

    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(repository.closed, isEmpty);
  });

  // covers: SC-07-15-04
  testWidgets('when C9 is a warning then the manager must enter a reason', (
    tester,
  ) async {
    final controller = _controller(
      evaluation: CloseEvaluation(
        periodId: 'p1',
        periodKey: '2026-10',
        canClose: true,
        checks: [
          CloseCheckResult(
            checkId: 'C9',
            severity: 'WARNING',
            status: 'WARNING',
            message: 'Open dispute',
            reasonRequired: true,
          ),
        ],
      ),
    );
    final repository = await _openCloseDialog(tester, controller);

    expect(find.byKey(const Key('period_close_reason_p1_C9')), findsNothing);
    await _tapKey(tester, 'period_close_next_p1');
    await _tapKey(tester, 'period_close_next_p1');
    expect(find.text('En az 5 karakter yazın.'), findsOneWidget);
    expect(find.byKey(const Key('period_close_confirm_p1')), findsNothing);

    await tester.enterText(
      find.byKey(const Key('period_close_reason_p1_C9')),
      'Reviewed with resident',
    );
    await _tapKey(tester, 'period_close_next_p1');
    expect(
      find.text('Açık itiraz var. Gerekçe: Reviewed with resident'),
      findsOneWidget,
    );

    // Going back keeps what was written.
    await _tapKey(tester, 'period_close_back_p1');
    expect(find.text('Reviewed with resident'), findsOneWidget);
    await _tapKey(tester, 'period_close_next_p1');
    await _tapKey(tester, 'period_close_confirm_p1');
    expect(repository.closed, ['p1']);
    expect(repository.receivedWarnings.single.checkId, 'C9');
    expect(repository.receivedWarnings.single.periodId, 'p1');
    expect(repository.receivedWarnings.single.reason, 'Reviewed with resident');
  });

  // covers: SC-07-14-13
  testWidgets('when a reopened month closes then a what-changed note is '
      'required and sent', (tester) async {
    final controller = _controller(
      periods: [
        DuesPeriodItem(
          id: 'p1',
          siteId: 's1',
          periodName: 'Ekim 2026',
          dueDate: DateTime(2026, 10, 31),
          status: 'REOPENED',
        ),
      ],
    );
    final repository = await _openCloseDialog(tester, controller);

    await _tapKey(tester, 'period_close_next_p1');
    expect(
      find.byKey(const Key('period_close_change_note_p1')),
      findsOneWidget,
    );
    await _tapKey(tester, 'period_close_next_p1');
    expect(find.text('En az 10 karakter yazın.'), findsOneWidget);
    expect(find.byKey(const Key('period_close_confirm_p1')), findsNothing);

    await tester.enterText(
      find.byKey(const Key('period_close_change_note_p1')),
      'Late supplier invoice added',
    );
    await _tapKey(tester, 'period_close_next_p1');
    expect(
      find.text('Ne değişti · Late supplier invoice added'),
      findsOneWidget,
    );
    await _tapKey(tester, 'period_close_confirm_p1');
    expect(repository.closed, ['p1']);
    expect(repository.receivedChangeNote, 'Late supplier invoice added');
  });

  // covers: SC-07-14-13
  testWidgets('when an open month closes then no change note is asked', (
    tester,
  ) async {
    final repository = await _openCloseDialog(tester, _controller());

    expect(find.byKey(const Key('period_close_change_note_p1')), findsNothing);
    await _tapKey(tester, 'period_close_next_p1');
    await _tapKey(tester, 'period_close_confirm_p1');
    expect(repository.receivedChangeNote, isNull);
  });

  // covers: SC-07-15-05, SC-07-15-09
  testWidgets('close through evaluates each month and scopes warning reasons', (
    tester,
  ) async {
    CloseEvaluation evaluation(
      String id, {
      bool blockedC2 = false,
      bool warning = false,
    }) => CloseEvaluation(
      periodId: id,
      periodKey: id == 'p0' ? '2026-09' : '2026-10',
      canClose: !blockedC2,
      checks: [
        const CloseCheckResult(
          checkId: 'C1',
          severity: 'BLOCKING',
          status: 'PASSED',
          message: 'Passed',
          reasonRequired: false,
        ),
        CloseCheckResult(
          checkId: 'C2',
          severity: 'BLOCKING',
          status: blockedC2 ? 'BLOCKED' : 'PASSED',
          message: 'Earlier periods',
          reasonRequired: false,
        ),
        if (warning)
          CloseCheckResult(
            checkId: 'C9',
            severity: 'WARNING',
            status: 'WARNING',
            message: 'Open dispute',
            reasonRequired: true,
          ),
      ],
    );
    final periods = [
      DuesPeriodItem(
        id: 'p0',
        siteId: 's1',
        periodName: 'Eylül 2026',
        dueDate: DateTime(2026, 9, 30),
        status: 'ACTIVE',
      ),
      DuesPeriodItem(
        id: 'p1',
        siteId: 's1',
        periodName: 'Ekim 2026',
        dueDate: DateTime(2026, 10, 31),
        status: 'ACTIVE',
      ),
    ];
    final controller = _controller(periods: periods);
    final repository = await _openCloseDialog(
      tester,
      controller,
      evaluations: {
        'p0': evaluation('p0'),
        'p1': evaluation('p1', blockedC2: true, warning: true),
      },
    );

    expect(
      find.text('1/3 kontrol geçti · 1 kontrol önceki aya bağlı'),
      findsOneWidget,
    );
    await _tapKey(tester, 'period_close_passed_p1');
    expect(
      find.textContaining('önceki ay kapatılınca yeniden kontrol edilir'),
      findsOneWidget,
    );
    expect(_enabled(tester, 'period_close_next_p1'), isTrue);
    await _tapKey(tester, 'period_close_next_p1');
    await tester.enterText(
      find.byKey(const Key('period_close_reason_p1_C9')),
      'Reviewed with resident',
    );
    await _tapKey(tester, 'period_close_next_p1');
    await _tapKey(tester, 'period_close_confirm_p1');

    expect(repository.closed, ['p1']);
    expect(repository.receivedWarnings, hasLength(1));
    expect(repository.receivedWarnings.single.periodId, 'p1');
    expect(repository.receivedWarnings.single.checkId, 'C9');
  });

  // covers: SC-07-15-03
  testWidgets('when a check blocks the month then the wizard cannot continue', (
    tester,
  ) async {
    final controller = _controller(
      evaluation: CloseEvaluation(
        periodId: 'p1',
        periodKey: '2026-10',
        canClose: false,
        checks: [
          CloseCheckResult(
            checkId: 'C6',
            severity: 'BLOCKING',
            status: 'BLOCKED',
            message: 'Unallocated payment',
            reasonRequired: false,
          ),
        ],
      ),
    );
    await _openCloseDialog(tester, controller);

    expect(find.text('Bu ayın ödemeleri dağıtılmalı.'), findsOneWidget);
    expect(_enabled(tester, 'period_close_next_p1'), isFalse);
  });

  // covers: SC-07-15-06
  testWidgets('when the close fails then the result step says so', (
    tester,
  ) async {
    final repository = await _openCloseDialog(tester, _controller());
    repository.closeError = ApiException(statusCode: 500, message: 'Failure');

    await _tapKey(tester, 'period_close_next_p1');
    await _tapKey(tester, 'period_close_confirm_p1');

    expect(
      find.text('Aidat dönemi kapatılamadı. Lütfen yeniden deneyin.'),
      findsOneWidget,
    );
    expect(repository.closed, isEmpty);
    expect(find.byKey(const Key('period_close_pack_p1')), findsNothing);
  });

  // covers: SC-07-12-78
  testWidgets('when close through stops on new warnings then the manager is '
      'told to reopen the close page', (tester) async {
    final periods = [
      for (final (id, name, month) in [
        ('p0', 'Eylül 2026', 9),
        ('p1', 'Ekim 2026', 10),
      ])
        DuesPeriodItem(
          id: id,
          siteId: 's1',
          periodName: name,
          dueDate: DateTime(2026, month, 28),
          status: 'ACTIVE',
        ),
    ];
    final repository = await _openCloseDialog(
      tester,
      _controller(periods: periods),
    );
    repository.closeThroughError = ApiException(
      statusCode: 409,
      message: 'New warnings need a reason',
    );

    await _tapKey(tester, 'period_close_next_p1');
    await _tapKey(tester, 'period_close_confirm_p1');

    expect(
      find.text(
        'Bazı dönemler kapanmış olabilir. Yeni uyarıları incelemek için '
        'kapatma ekranını yeniden açın.',
      ),
      findsOneWidget,
    );
    expect(repository.closed, isEmpty);
  });
}
