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
  ];

  @override
  List<DuesPeriodItem> get duesPeriods => _periods;

  @override
  Future<DuesPeriodCollection?> fetchDuesPeriodCollection(
    String periodId,
  ) async => DuesPeriodCollection.fromJson({
    'period_id': 'p1',
    'accrued': '16800.00',
    'collected_by_close': '14000.00',
    'collected_after_close': '1400.00',
    'late_fees_after_close': '242.67',
    'corrections_after_close': '0',
    'current_outstanding': '1642.67',
    'units_owing': 1,
    'collected_percent': '91.7',
  });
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
      'corrections_after_close': '12.50',
      'current_outstanding': '1642.67',
      'units_owing': 2,
      'collected_percent': '91.7',
    });

    expect(figures.collectedAfterClose, Decimal.parse('1400.00'));
    expect(figures.lateFeesAfterClose, Decimal.parse('242.67'));
    expect(figures.correctionsAfterClose, Decimal.parse('12.50'));
    expect(figures.currentOutstanding, Decimal.parse('1642.67'));
    expect(figures.unitsOwing, 2);
    expect(figures.collectedPercent, Decimal.parse('91.7'));
  });

  // covers: SC-07-12-13
  testWidgets('when a closed period has live figures then the table shows '
      'what was collected after close and what is open today', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DuesPeriodMatrix(
            controller: _TableController(),
            onOpenCollections: (period) => opened = period,
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('Kapanıştan sonra'), findsOneWidget);
    expect(find.text('Bugün açık'), findsOneWidget);
    expect(find.text('%91.7'), findsOneWidget);
    expect(find.byKey(const Key('period_units_owing_p1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('period_units_owing_p1')));
    expect(opened, '2026-10');
  });
}
