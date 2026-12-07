import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/dues_period_management_page.dart';
import 'package:sitepulse/ui/components/dues/dues_period_matrix.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

class _PeriodsController extends DashboardController {
  _PeriodsController() : super(startAuthenticated: true);

  @override
  List<DuesPeriodItem> get duesPeriods => [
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
      periodName: '2026-11',
      dueDate: DateTime(2026, 11, 15),
      status: 'OPEN',
    ),
    DuesPeriodItem(
      id: 'p3',
      siteId: 's1',
      periodName: '2026-12',
      dueDate: DateTime(2026, 12, 15),
      status: 'OPEN',
    ),
  ];

  @override
  Future<DuesPeriodCollection?> fetchDuesPeriodCollection(
    String periodId,
  ) async => null;

  static DuesPeriodCollection figures(String periodId, String outstanding) =>
      DuesPeriodCollection.fromJson({
        'period_id': periodId,
        'accrued': '1000.00',
        'collected_by_close': '600.00',
        'collected_after_close': '100.00',
        'late_fees_after_close': '0',
        'corrections_after_close': '0',
        'current_outstanding': outstanding,
        'units_owing': 2,
        'collected_percent': '70.0',
      });
}

void main() {
  // covers: SC-07-12-37
  testWidgets('when the month changes then the overview follows it and still '
      'shows every period', (tester) async {
    final controller = _PeriodsController();
    var selectedMonth = '2026-10';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => DuesPeriodOverview(
                periods: controller.duesPeriods,
                selectedMonth: selectedMonth,
                loadCollection: (id) async => _PeriodsController.figures(
                  id,
                  id == 'p1' ? '300.00' : '200.00',
                ),
                onSelectMonth: (month) => setState(() => selectedMonth = month),
                onManage: () => DuesPeriodManagementPage.open(
                  context,
                  controller: controller,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2026-10 dönemi'), findsOneWidget);
    expect(find.text('KAPALI'), findsOneWidget);
    expect(find.text('₺300,00'), findsOneWidget);
    // Every period stays summarised: 300 + 200 + 200 open today.
    Finder total(String text) => find.descendant(
      of: find.byKey(const Key('all_periods_figures')),
      matching: find.text(text),
    );
    expect(total('₺700,00'), findsOneWidget);
    expect(find.text('2 açık'), findsOneWidget);
    expect(find.text('1 kapalı'), findsOneWidget);

    await tester.tap(find.byKey(const Key('period_chip_p3')));
    await tester.pumpAndSettle();
    expect(find.text('2026-12 dönemi'), findsOneWidget);
    expect(find.text('AÇIK'), findsOneWidget);
    expect(total('₺700,00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('btn_open_period_management')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('period_action_close_p2')), findsOneWidget);
    await tester.tap(find.byKey(const Key('period_management_back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('period_action_close_p2')), findsNothing);
  });
}
