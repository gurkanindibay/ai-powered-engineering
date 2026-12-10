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
  final List<String> closed = [];
  List<AcceptedCloseWarning> receivedWarnings = const [];
  Object? closeThroughError;

  @override
  Future<BillingPeriodClosePolicy> billingPeriodClosePolicy() async =>
      const BillingPeriodClosePolicy(
        autoCloseEnabled: false,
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
  }) async {
    closed.add(periodId);
    receivedWarnings = acceptedWarnings;
  }

  @override
  Future<void> closeBillingPeriodsThrough(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
  }) async {
    if (closeThroughError != null) throw closeThroughError!;
    await closeBillingPeriod(periodId, acceptedWarnings: acceptedWarnings);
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

void main() {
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

  // covers: SC-07-12-10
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
    expect(find.textContaining('devredilir'), findsOneWidget);
    expect(find.textContaining('açık ayda kaydedilir'), findsOneWidget);
    expect(repository.closed, isEmpty);

    await tester.tap(find.byKey(const Key('period_close_confirm_p1')));
    await tester.pumpAndSettle();
    expect(repository.closed, ['p1']);
  });

  // covers: SC-07-12-10
  testWidgets('when the summary cannot load then the notice still shows and '
      'cancel closes nothing', (tester) async {
    final controller = _controller();
    final repository = await _openCloseDialog(tester, controller);

    expect(find.text('Dönem özeti şu an yüklenemedi.'), findsOneWidget);
    expect(find.textContaining('devredilir'), findsOneWidget);

    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(repository.closed, isEmpty);
  });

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

    expect(find.byKey(const Key('period_close_reason_p1_C9')), findsOneWidget);
    expect(
      tester
          .widget<ElevatedButton>(
            find.byKey(const Key('period_close_confirm_p1')),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const Key('period_close_confirm_p1')));
    await tester.pumpAndSettle();
    expect(repository.closed, isEmpty);

    await tester.enterText(
      find.byKey(const Key('period_close_reason_p1_C9')),
      'Reviewed with resident',
    );
    await tester.tap(find.byKey(const Key('period_close_confirm_p1')));
    await tester.pumpAndSettle();
    expect(repository.closed, ['p1']);
    expect(repository.receivedWarnings.single.checkId, 'C9');
    expect(repository.receivedWarnings.single.periodId, 'p1');
    expect(repository.receivedWarnings.single.reason, 'Reviewed with resident');
  });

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

    expect(find.byKey(const Key('period_close_reason_p1_C9')), findsOneWidget);
    expect(
      tester
          .widget<ElevatedButton>(
            find.byKey(const Key('period_close_confirm_p1')),
          )
          .onPressed,
      isNotNull,
    );
    await tester.enterText(
      find.byKey(const Key('period_close_reason_p1_C9')),
      'Reviewed with resident',
    );
    await tester.tap(find.byKey(const Key('period_close_confirm_p1')));
    await tester.pumpAndSettle();

    expect(repository.closed, ['p1']);
    expect(repository.receivedWarnings, hasLength(1));
    expect(repository.receivedWarnings.single.periodId, 'p1');
    expect(repository.receivedWarnings.single.checkId, 'C9');
  });
}
