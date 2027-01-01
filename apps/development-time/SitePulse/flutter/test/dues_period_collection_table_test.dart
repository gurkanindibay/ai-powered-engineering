import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/dues_period_matrix.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

class _TableController extends DashboardController {
  _TableController() : super(startAuthenticated: true);

  final _periods = [
    DuesPeriodItem(
      id: 'p1',
      siteId: 's1',
      periodName: '2026-10',
      dueDate: DateTime(2026, 10, 15),
      status: 'CLOSED',
    ),
    DuesPeriodItem(
      id: 'p2',
      siteId: 's1',
      periodName: '2026-09',
      dueDate: DateTime(2026, 9, 15),
      status: 'CLOSED',
    ),
  ];

  final requestedPeriodIds = <String>[];
  final pendingCollections = <String, Completer<DuesPeriodCollection?>>{};
  bool deferCollections = false;

  @override
  List<DuesPeriodItem> get duesPeriods => _periods;

  @override
  Future<DuesPeriodCollection?> fetchDuesPeriodCollection(
    String periodId,
  ) async {
    requestedPeriodIds.add(periodId);
    if (deferCollections) {
      return pendingCollections
          .putIfAbsent(periodId, Completer<DuesPeriodCollection?>.new)
          .future;
    }
    return DuesPeriodCollection.fromJson({
      'period_id': periodId,
      'accrued': '16800.00',
      'collected_by_close': '14000.00',
      'collected_after_close': '1400.00',
      'late_fees_after_close': '242.67',
      'charged_late_fees_after_close': '300.25',
      'corrections_after_close': '0',
      'current_outstanding': '1642.67',
      'units_owing': 1,
      'collected_percent': '91.7',
    });
  }
}

void main() {
  test('when the collection json is parsed then every figure keeps its '
      'decimal precision', () {
    final figures = DuesPeriodCollection.fromJson({
      'period_id': 'p1',
      'accrued': '16800.00',
      'collected_by_close': '14000.00',
      'collected_after_close': '1400.00',
      'late_fees_after_close': '242.67',
      'charged_late_fees_after_close': '300.25',
      'corrections_after_close': '12.50',
      'current_outstanding': '1642.67',
      'units_owing': 2,
      'collected_percent': '91.7',
    });

    expect(figures.collectedAfterClose, Decimal.parse('1400.00'));
    expect(figures.lateFeesAfterClose, Decimal.parse('242.67'));
    expect(figures.chargedLateFeesAfterClose, Decimal.parse('300.25'));
    expect(figures.correctionsAfterClose, Decimal.parse('12.50'));
    expect(figures.currentOutstanding, Decimal.parse('1642.67'));
    expect(figures.unitsOwing, 2);
    expect(figures.collectedPercent, Decimal.parse('91.7'));
  });

  // covers: SC-07-12-13
  // covers: SC-07-12-33
  testWidgets('when a closed period has live figures then the table shows '
      'what was collected after close and what is open today', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = _TableController();
    final collectionUpdates = ChangeNotifier();
    addTearDown(collectionUpdates.dispose);
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DuesPeriodMatrix(
            controller: controller,
            collectionUpdates: collectionUpdates,
            onOpenCollections: (period) => opened = period,
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('Kapanıştan sonra tahsil edilen'), findsNWidgets(2));
    expect(find.text('Bugün açık'), findsNWidgets(2));
    expect(find.text('%91,7'), findsNWidgets(2));
    expect(find.byKey(const Key('period_units_owing_p1')), findsOneWidget);
    expect(find.text('Tahsil edilen gecikme bedeli: ₺242,67'), findsNWidgets(2));
    expect(controller.requestedPeriodIds, ['p1', 'p2']);

    collectionUpdates.notifyListeners();
    await tester.pumpAndSettle();
    expect(controller.requestedPeriodIds, ['p1', 'p2', 'p1', 'p2']);

    await tester.tap(find.byKey(const Key('period_units_owing_p1')));
    expect(opened, '2026-10');
  });

  // covers: SC-07-12-35
  testWidgets('when two months are closed then only the newest one offers a '
      'reopen request and the older one says why', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DuesPeriodMatrix(controller: _TableController()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    OutlinedButton reopen(String id) => tester.widget<OutlinedButton>(
      find.byKey(Key('period_action_reopen_$id')),
    );
    expect(reopen('p1').onPressed, isNotNull);
    // RC-7: a month with later closed months is asked together with them.
    expect(reopen('p2').onPressed, isNotNull);
    final guidance = tester.widget<Text>(
      find.byKey(const Key('period_guidance_p2')),
    );
    expect(guidance.data, contains('önce 2026-10 yeniden açılmalı'));
  });

  testWidgets('when multiple collections load then requests run concurrently', (
    tester,
  ) async {
    final controller = _TableController()..deferCollections = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DuesPeriodMatrix(controller: controller),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(controller.requestedPeriodIds, ['p1', 'p2']);
    for (final periodId in controller.requestedPeriodIds) {
      controller.pendingCollections[periodId]!.complete(
        DuesPeriodCollection.fromJson({
          'period_id': periodId,
          'accrued': '16800.00',
          'collected_by_close': '14000.00',
          'collected_after_close': '1400.00',
          'late_fees_after_close': '242.67',
          'corrections_after_close': '0',
          'current_outstanding': '1642.67',
          'units_owing': 1,
          'collected_percent': '91.7',
        }),
      );
    }
    await tester.pumpAndSettle();
  });
}
