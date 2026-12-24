import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/dues_period_matrix.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/payments/finance_hub_page.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/models/period_reopen_request_presentation.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

/// Only the reopen-inbox calls are implemented; anything else is a test bug.
class _ReopenRepository implements PaymentsPhase3Repository {
  _ReopenRepository(this.requests);

  final List<PeriodReopenRequest> requests;
  final List<({String id, bool approve})> reopenDecisions = [];
  final List<String> withdrawnIds = [];
  int virmanCalls = 0;
  int disputeCalls = 0;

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
    requests.removeWhere((r) => r.id == requestId);
  }

  @override
  Future<void> withdrawBillingPeriodReopen(String requestId) async {
    withdrawnIds.add(requestId);
    requests.removeWhere((r) => r.id == requestId);
  }

  @override
  Future<List<ExpenseItem>> expenses() async => const [];

  @override
  Future<List<VirmanRequestItem>> siteVirmanRequests() async {
    virmanCalls++;
    return const [];
  }

  @override
  Future<List<DisputeItem>> siteDisputes() async {
    disputeCalls++;
    return const [];
  }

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
  String requestedBy = 'user:1 <a@example.com>',
  String status = 'PENDING',
}) => PeriodReopenRequest(
  id: id,
  periodId: periodId,
  periodName: periodName,
  reason: 'Eksik fatura',
  requestedBy: requestedBy,
  status: status,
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
    expect(find.text('Eksik fatura'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reopen_approve_7')));
    await tester.pumpAndSettle();

    expect(repo.reopenDecisions, [(id: '7', approve: true)]);
    expect(find.textContaining('Dönem Eylül 2026'), findsNothing);
  });

  test('PeriodReopenRequest cleans requester display label and matches requester identity', () {
    final plainEmail = _request(
      '1',
      'p1',
      requestedBy: 'user:87 pm.manager@sitepulse.test',
    );
    expect(plainEmail.displayRequestedBy, 'pm.manager@sitepulse.test');
    expect(plainEmail.isRequestedBy(userId: '87'), isTrue);
    expect(plainEmail.isRequestedBy(userId: '8'), isFalse);
    expect(plainEmail.isRequestedBy(email: 'PM.MANAGER@sitepulse.test'), isTrue);
    expect(plainEmail.isRequestedBy(userId: '99', email: 'other@sitepulse.test'), isFalse);

    final angleEmail = _request(
      '2',
      'p1',
      requestedBy: 'user:1 <a@example.com>',
    );
    expect(angleEmail.displayRequestedBy, 'a@example.com');
    expect(angleEmail.isRequestedBy(email: 'a@example.com'), isTrue);

    final namedAngle = _request(
      '3',
      'p1',
      requestedBy: 'user:5 Ayse Yilmaz <ayse@sitepulse.test>',
    );
    expect(namedAngle.isRequestedBy(email: 'ayse@sitepulse.test'), isTrue);

    expect(_request('4', 'p1', requestedBy: 'user:87').displayRequestedBy, 'Site yöneticisi');
    expect(_request('5', 'p1', requestedBy: 'user:87 <>').displayRequestedBy, 'Site yöneticisi');
    expect(_request('6', 'p1', requestedBy: '   ').displayRequestedBy, 'Site yöneticisi');
  });

  // covers: SC-07-19-11
  testWidgets('auditor sees requests tab, skips virman/disputes, and can approve a reopen request', (
    tester,
  ) async {
    final repo = _ReopenRepository([
      _request(
        '8',
        'p1',
        periodName: 'Eylül 2026',
        requestedBy: 'user:87 pm.manager@sitepulse.test',
      ),
    ]);
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FinanceHubView(
              readOnly: true,
              repository: repo,
              currentUserId: '101',
              currentUserEmail: 'auditor@sitepulse.test',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('finance_tab_requests')), findsOneWidget);
    await tester.tap(find.byKey(const Key('finance_tab_requests')));
    await tester.pumpAndSettle();

    expect(repo.virmanCalls, 0);
    expect(repo.disputeCalls, 0);
    expect(find.text('Dönem yeniden açma talepleri'), findsOneWidget);
    expect(find.text('Virman talepleri'), findsNothing);
    expect(find.text('İtirazlar'), findsNothing);
    expect(find.text('Dönem Eylül 2026 · pm.manager@sitepulse.test'), findsOneWidget);
    expect(find.text('Onay bekliyor'), findsOneWidget);
    expect(find.byKey(const Key('reopen_approve_8')), findsOneWidget);
    expect(find.byKey(const Key('reopen_reject_8')), findsOneWidget);

    await tester.tap(find.byKey(const Key('reopen_approve_8')));
    await tester.pumpAndSettle();

    expect(repo.reopenDecisions, [(id: '8', approve: true)]);
  });

  // covers: SC-07-19-12
  testWidgets('requester sees clean label, localized pending status, no self-approval, and can withdraw own request', (
    tester,
  ) async {
    final repo = _ReopenRepository([
      _request(
        '9',
        'p1',
        periodName: 'Eylül 2026',
        requestedBy: 'user:87 pm.manager@sitepulse.test',
      ),
    ]);
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FinanceHubView(
              repository: repo,
              currentUserId: '87',
              currentUserEmail: 'pm.manager@sitepulse.test',
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('finance_tab_requests')));
    await tester.pumpAndSettle();

    expect(find.text('Dönem Eylül 2026 · pm.manager@sitepulse.test'), findsOneWidget);
    expect(find.textContaining('user:87'), findsNothing);
    expect(find.text('Onay bekliyor'), findsOneWidget);
    expect(
      find.text('Eksik fatura · Onay bekleniyor (Denetçi veya ikinci yönetici)'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('reopen_approve_9')), findsNothing);
    expect(find.byKey(const Key('reopen_reject_9')), findsNothing);
    expect(find.byKey(const Key('reopen_withdraw_9')), findsOneWidget);

    await tester.tap(find.byKey(const Key('reopen_withdraw_9')));
    await tester.pumpAndSettle();

    expect(repo.withdrawnIds, ['9']);
    expect(find.textContaining('Dönem Eylül 2026'), findsNothing);
  });

  testWidgets('non-requester manager still sees approve and reject buttons', (
    tester,
  ) async {
    final repo = _ReopenRepository([
      _request(
        '10',
        'p1',
        periodName: 'Eylül 2026',
        requestedBy: 'user:87 pm.manager@sitepulse.test',
      ),
    ]);
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FinanceHubView(
              repository: repo,
              currentUserId: '99',
              currentUserEmail: 'second.manager@sitepulse.test',
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('finance_tab_requests')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('reopen_approve_10')), findsOneWidget);
    expect(find.byKey(const Key('reopen_reject_10')), findsOneWidget);
    expect(find.byKey(const Key('reopen_withdraw_10')), findsNothing);
  });
}
