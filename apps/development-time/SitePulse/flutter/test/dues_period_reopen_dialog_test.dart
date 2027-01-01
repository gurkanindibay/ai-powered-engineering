import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/dues_period_matrix.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _PeriodsController extends DashboardController {
  _PeriodsController(this._periods) : super(startAuthenticated: true);

  final List<DuesPeriodItem> _periods;
  final List<({String periodId, String reason})> reopenRequests = [];
  PeriodRefusalCode? refuseWith;

  @override
  List<DuesPeriodItem> get duesPeriods => _periods;

  /// The tests never reach the network: a real refresh would finish at a
  /// machine-dependent moment, possibly after the test body has ended.
  @override
  Future<void> fetchDuesPeriods() async {}

  @override
  Future<RefusableResult> requestDuesPeriodReopen(
    String periodId,
    String reason,
  ) async {
    reopenRequests.add((periodId: periodId, reason: reason));
    return (ok: refuseWith == null, refusal: refuseWith);
  }
}

/// Only the reopen calls are implemented; anything else is a test bug.
class _ReopenRepository implements PaymentsPhase3Repository {
  ReopenImpact? impact;
  String? refuseTogetherWith;
  final List<({String periodId, String reason})> togetherRequests = [];

  @override
  Future<ReopenImpact> reopenImpact(
    String periodId, {
    bool includeLaterMonths = false,
  }) async => impact ?? (throw StateError('no preview'));

  @override
  Future<Map<String, dynamic>> requestBillingPeriodReopenWithLaterMonths(
    String periodId,
    String reason,
  ) async {
    togetherRequests.add((periodId: periodId, reason: reason));
    if (refuseTogetherWith != null) throw Exception(refuseTogetherWith);
    return {};
  }

  @override
  Future<List<PeriodReopenRequest>> periodReopenRequests({
    String? status,
  }) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

ReopenImpact _impact({
  int units = 3,
  int threshold = 10,
  List<ReopenImpactPeriod> later = const [],
}) => ReopenImpact(
  periodKey: '2026-09',
  laterClosedPeriods: later,
  affectedUnitCount: units,
  affectedUnits: [
    for (var i = 1; i <= units; i++)
      ReopenImpactUnit(unitId: 'u$i', unitNumber: i),
  ],
  threshold: threshold,
  exceedsThreshold: units > threshold,
  suggestAdjustment: units > threshold,
);

_PeriodsController _controller() => _PeriodsController([
  DuesPeriodItem(
    id: 'p1',
    siteId: 's1',
    periodName: 'Eylül 2026',
    dueDate: DateTime(2026, 9, 30),
    status: 'CLOSED',
  ),
]);

Future<void> _openReopenPage(
  WidgetTester tester,
  _PeriodsController controller, [
  _ReopenRepository? repository,
]) async {
  await tester.binding.setSurfaceSize(const Size(1200, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: DuesPeriodMatrix(
          controller: controller,
          repository: repository ?? _ReopenRepository(),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('period_action_reopen_p1')));
  await tester.pumpAndSettle();
}

void main() {
  // covers: SC-07-12-08
  testWidgets(
    'when the reopen reason is submitted then the dialog closes without a '
    'disposed-controller assertion',
    (tester) async {
      final controller = _controller();
      await _openReopenPage(tester, controller);
      await tester.enterText(
        find.byKey(const Key('period_reopen_reason_p1')),
        '  Hatalı tahakkuk düzeltilecek  ',
      );
      await tester.tap(find.text('İstek gönder'));
      // Step through the page exit transition; the bug asserted here.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('period_reopen_reason_p1')), findsNothing);
      expect(controller.reopenRequests, [
        (periodId: 'p1', reason: 'Hatalı tahakkuk düzeltilecek'),
      ]);
    },
  );

  // covers: SC-07-12-08
  testWidgets('when the reopen page is cancelled then it closes without a '
      'disposed-controller assertion and no request is sent', (tester) async {
    final controller = _controller();
    await _openReopenPage(tester, controller);
    await tester.enterText(
      find.byKey(const Key('period_reopen_reason_p1')),
      'Vazgeçilecek',
    );
    await tester.tap(find.text('Vazgeç'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('period_reopen_reason_p1')), findsNothing);
    expect(controller.reopenRequests, isEmpty);
  });

  // covers: SC-07-19-07, SC-07-19-18
  testWidgets('when a reopen would change sent statements then the affected '
      'units are listed and nothing warns below the threshold', (tester) async {
    final controller = _controller();
    await _openReopenPage(
      tester,
      controller,
      _ReopenRepository()..impact = _impact(units: 3),
    );

    expect(find.byKey(const Key('period_reopen_impact_p1')), findsOneWidget);
    expect(find.textContaining('daire sayısı: 3'), findsOneWidget);
    expect(
      find.byKey(const Key('period_reopen_impact_warning_p1')),
      findsNothing,
    );
  });

  // covers: SC-07-19-07
  testWidgets('when affected units exceed the threshold then it warns, asks '
      'for a longer reason and still lets the request go', (tester) async {
    final controller = _controller();
    await _openReopenPage(
      tester,
      controller,
      _ReopenRepository()..impact = _impact(units: 11),
    );

    expect(
      find.byKey(const Key('period_reopen_impact_warning_p1')),
      findsOneWidget,
    );
    expect(find.textContaining('önceki dönem düzeltmesi'), findsOneWidget);
    expect(find.text('En az 20 karakter'), findsOneWidget);
    expect(find.text('0 karakter'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('period_reopen_reason_p1')),
      'Kısa neden',
    );
    await tester.pumpAndSettle();
    expect(find.text('10 karakter'), findsOneWidget);
    expect(find.textContaining('en az 20 karakterlik'), findsOneWidget);
    expect(controller.reopenRequests, isEmpty);
    await tester.tap(find.text('İstek gönder'));
    await tester.pumpAndSettle();
    expect(controller.reopenRequests, isEmpty);

    await tester.enterText(
      find.byKey(const Key('period_reopen_reason_p1')),
      '  1234567890123456789  ',
    );
    await tester.pumpAndSettle();
    expect(find.text('19 karakter'), findsOneWidget);
    expect(find.textContaining('en az 20 karakterlik'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('period_reopen_reason_p1')),
      '  12345678901234567890  ',
    );
    await tester.pumpAndSettle();
    expect(find.text('20 karakter'), findsOneWidget);
    expect(find.textContaining('en az 20 karakterlik'), findsNothing);

    await tester.enterText(
      find.byKey(const Key('period_reopen_reason_p1')),
      '  On bir dairenin özeti düzeltilecek  ',
    );
    await tester.pumpAndSettle();
    expect(find.text('34 karakter'), findsOneWidget);
    expect(find.textContaining('en az 20 karakterlik'), findsNothing);
    await tester.tap(find.text('İstek gönder'));
    await tester.pumpAndSettle();
    expect(controller.reopenRequests, [
      (periodId: 'p1', reason: 'On bir dairenin özeti düzeltilecek'),
    ]);
  });

  // covers: SC-07-19-08
  testWidgets('when later months are closed then one request covers them '
      'together', (tester) async {
    final controller = _controller();
    final repository = _ReopenRepository()
      ..impact = _impact(
        later: const [ReopenImpactPeriod(periodId: 'p2', periodKey: '2026-10')],
      );
    await _openReopenPage(tester, controller, repository);

    expect(
      find.byKey(const Key('period_reopen_later_months_p1')),
      findsOneWidget,
    );
    expect(find.textContaining('İkisini tek talepte'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('period_reopen_reason_p1')),
      'İki ay birlikte düzeltilecek',
    );
    await tester.tap(find.text('İstek gönder'));
    await tester.pumpAndSettle();

    expect(controller.reopenRequests, isEmpty);
    expect(repository.togetherRequests, [
      (periodId: 'p1', reason: 'İki ay birlikte düzeltilecek'),
    ]);
  });

  // covers: SC-07-19-08
  testWidgets('when a single-month reopen is refused with RC-7 then the '
      'catalogue text and the together-action keep the entered reason', (
    tester,
  ) async {
    final controller = _controller()..refuseWith = PeriodRefusalCode.rc7;
    final repository = _ReopenRepository();
    await _openReopenPage(tester, controller, repository);
    await tester.enterText(
      find.byKey(const Key('period_reopen_reason_p1')),
      'Hatalı tahakkuk yeniden düzeltilecek',
    );
    await tester.tap(find.text('İstek gönder'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('önce sonraki kapalı dönem açılmalı'),
      findsOneWidget,
    );
    expect(repository.togetherRequests, isEmpty);
    await tester.tap(find.text('İkisini birlikte iste'));
    await tester.pumpAndSettle();

    expect(repository.togetherRequests, [
      (periodId: 'p1', reason: 'Hatalı tahakkuk yeniden düzeltilecek'),
    ]);
  });

  // covers: SC-07-19-08
  testWidgets('when the combined request is refused too then its text is '
      'shown without the action', (tester) async {
    final controller = _controller()..refuseWith = PeriodRefusalCode.rc7;
    final repository = _ReopenRepository()
      ..refuseTogetherWith = 'RC-7: Reopen later billing periods first';
    await _openReopenPage(tester, controller, repository);
    await tester.enterText(
      find.byKey(const Key('period_reopen_reason_p1')),
      'Hatalı tahakkuk yeniden düzeltilecek',
    );
    await tester.tap(find.text('İstek gönder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('İkisini birlikte iste'));
    await tester.pumpAndSettle();

    expect(repository.togetherRequests, hasLength(1));
    expect(
      find.textContaining('önce sonraki kapalı dönem açılmalı'),
      findsOneWidget,
    );
    expect(find.text('İkisini birlikte iste'), findsNothing);
  });

  testWidgets('when a reopen is refused with RC-8 then the catalogue text is '
      'shown without an action', (tester) async {
    final controller = _controller()..refuseWith = PeriodRefusalCode.rc8;
    await _openReopenPage(tester, controller);
    await tester.enterText(
      find.byKey(const Key('period_reopen_reason_p1')),
      'Hatalı tahakkuk yeniden düzeltilecek',
    );
    await tester.tap(find.text('İstek gönder'));
    await tester.pumpAndSettle();

    expect(find.textContaining('kilitli; genel kurul onayladı'), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing);
  });
}
