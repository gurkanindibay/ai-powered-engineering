import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/dues_period_matrix.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/payments/finance_hub_page.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

/// Only the reopen-inbox calls are implemented; anything else is a test bug.
class _ReopenRepository implements PaymentsPhase3Repository {
  _ReopenRepository(this.requests);

  final List<PeriodReopenRequest> requests;
  final List<({String id, bool approve})> reopenDecisions = [];

  @override
  Future<List<PeriodReopenRequest>> periodReopenRequests({
    String? status,
  }) async =>
      requests.where((r) => status == null || r.status == status).toList();

  @override
  Future<void> decideBillingPeriodReopen(
    String requestId,
    bool approve, {
    String? note,
  }) async {
    reopenDecisions.add((id: requestId, approve: approve));
    notes.add(note);
    requests.removeWhere((r) => r.id == requestId);
  }

  final List<String> withdrawn = [];

  @override
  Future<void> withdrawBillingPeriodReopen(String requestId) async {
    withdrawn.add(requestId);
    requests.removeWhere((r) => r.id == requestId);
  }

  @override
  Future<ReopenImpact> reopenImpact(
    String periodId, {
    bool includeLaterMonths = false,
  }) async => ReopenImpact.fromJson({
    'period_id': periodId,
    'period_key': '2026-09',
    'covered_periods': [
      {'period_id': periodId, 'period_key': '2026-09'},
    ],
    'affected_units': [
      {'unit_id': 'u1', 'unit_number': 3},
    ],
    'affected_unit_count': 1,
  });

  final List<String?> notes = [];

  @override
  Future<List<ExpenseItem>> expenses() async => const [];

  @override
  Future<List<VirmanRequestItem>> siteVirmanRequests() async => const [];

  @override
  Future<List<DisputeItem>> siteDisputes() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _PeriodsController extends DashboardController {
  _PeriodsController() : super(startAuthenticated: true);

  @override
  List<DuesPeriodItem> get duesPeriods => [
    DuesPeriodItem(
      id: 'p1',
      siteId: 's1',
      periodName: 'Eylül 2026',
      dueDate: DateTime(2026, 9, 30),
      status: 'CLOSED',
    ),
    DuesPeriodItem(
      id: 'p2',
      siteId: 's1',
      periodName: 'Ekim 2026',
      dueDate: DateTime(2026, 10, 31),
      status: 'CLOSED',
    ),
  ];
}

PeriodReopenRequest _request(
  String id,
  String periodId, {
  String? periodName,
}) => PeriodReopenRequest(
  id: id,
  periodId: periodId,
  periodName: periodName,
  reason: 'Eksik fatura',
  requestedBy: 'user:1 <a@example.com>',
  status: 'PENDING',
);

Future<void> _pumpMatrix(WidgetTester tester, _ReopenRepository repo) async {
  await tester.binding.setSurfaceSize(const Size(1200, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: DuesPeriodMatrix(
          controller: _PeriodsController(),
          repository: repo,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  // covers: SC-07-12-26
  testWidgets('when a period has a pending reopen request then its row shows '
      'the reopen pending badge and cannot be requested again', (tester) async {
    await _pumpMatrix(tester, _ReopenRepository([_request('7', 'p1')]));

    expect(find.byKey(const Key('period_reopen_pending_p1')), findsOneWidget);
    expect(find.byKey(const Key('period_reopen_pending_p2')), findsNothing);
    final blocked = tester.widget<OutlinedButton>(
      find.byKey(const Key('period_action_reopen_p1')),
    );
    expect(blocked.onPressed, isNull);
    final open = tester.widget<OutlinedButton>(
      find.byKey(const Key('period_action_reopen_p2')),
    );
    expect(open.onPressed, isNotNull);
  });

  // covers: SC-07-12-27
  testWidgets('when the reopen dialog opens then it says late payments and '
      'corrections need no reopen', (tester) async {
    await _pumpMatrix(tester, _ReopenRepository([]));
    // Only the newest closed month (Ekim) can be asked to reopen.
    await tester.tap(find.byKey(const Key('period_action_reopen_p2')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('period_reopen_hint_p2')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('period_reopen_hint_p2'))).data,
      contains('gerekmez'),
    );
  });

  // covers: SC-07-12-28
  testWidgets('when the finance inbox lists a pending reopen request then the '
      'manager can approve it', (tester) async {
    final repo = _ReopenRepository([
      _request('7', 'p1', periodName: 'Eylül 2026'),
    ]);
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: FinanceHubView(repository: repo)),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('finance_tab_requests')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Dönem Eylül 2026'), findsOneWidget);
    expect(find.textContaining('Dönem p1'), findsNothing);
    expect(find.textContaining('Eksik fatura'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reopen_approve_7')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reopen_confirm_7')));
    await tester.pumpAndSettle();

    expect(repo.reopenDecisions, [(id: '7', approve: true)]);
    expect(find.textContaining('Dönem Eylül 2026'), findsNothing);
  });

  testWidgets('when the manager filed the request and may not decide it then '
      'only withdrawal is offered', (tester) async {
    final repo = _ReopenRepository([
      const PeriodReopenRequest(
        id: '7',
        periodId: 'p1',
        reason: 'Eksik fatura',
        requestedBy: 'user:1 <a@example.com>',
        status: 'PENDING',
        requestedByCaller: true,
        callerCanDecide: false,
      ),
    ]);
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: FinanceHubView(repository: repo)),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('finance_tab_requests')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('reopen_approve_7')), findsNothing);
    expect(find.byKey(const Key('reopen_reject_7')), findsNothing);
    expect(find.textContaining('user:1'), findsNothing);
    expect(find.text('Onay bekliyor'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reopen_withdraw_7')));
    await tester.pumpAndSettle();

    expect(repo.withdrawn, ['7']);
  });

  testWidgets('when the auditor opens requests then a pending reopen can be '
      'approved without resident requests', (tester) async {
    final repo = _ReopenRepository([_request('7', 'p1')]);
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FinanceHubView(repository: repo, readOnly: true),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('finance_tab_requests')));
    await tester.pumpAndSettle();

    expect(find.text('Virman talepleri'), findsNothing);
    await tester.tap(find.byKey(const Key('reopen_approve_7')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reopen_confirm_7')));
    await tester.pumpAndSettle();

    expect(repo.reopenDecisions, [(id: '7', approve: true)]);
  });

  // covers: SC-07-19-15
  testWidgets('when the approver rejects a request then the card shows who '
      'asked and what reopens, a reason is required and past decisions stay '
      'listed', (tester) async {
    final repo = _ReopenRepository([
      const PeriodReopenRequest(
        id: '7',
        periodId: 'p1',
        periodName: 'Eylül 2026',
        reason: 'Eksik fatura',
        requestedBy: 'user:1 <a@example.com>',
        requestedByName: 'Ayşe Yılmaz',
        requestedByRole: 'ACCOUNTANT',
        status: 'PENDING',
      ),
      const PeriodReopenRequest(
        id: '6',
        periodId: 'p0',
        periodName: 'Ağustos 2026',
        reason: 'Yanlış tutar',
        requestedBy: 'user:1 <a@example.com>',
        status: 'REJECTED',
        decisionNote: 'Fatura zaten kayıtlı',
      ),
    ]);
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: FinanceHubView(repository: repo)),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('finance_tab_requests')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Ayşe Yılmaz (Muhasebeci)'), findsOneWidget);
    expect(find.textContaining('Etki: 2026-09 yeniden açılır'), findsOneWidget);
    expect(find.textContaining('Fatura zaten kayıtlı'), findsOneWidget);

    await tester.tap(find.byKey(const Key('reopen_reject_7')));
    await tester.pumpAndSettle();
    expect(repo.reopenDecisions, isEmpty);
    await tester.enterText(find.byKey(const Key(spPromptFieldKey)), 'Gerek yok');
    await tester.pump();
    await tester.tap(find.byKey(const Key(spPromptSubmitKey)));
    await tester.pumpAndSettle();

    expect(repo.reopenDecisions, [(id: '7', approve: false)]);
    expect(repo.notes, ['Gerek yok']);
  });

}
