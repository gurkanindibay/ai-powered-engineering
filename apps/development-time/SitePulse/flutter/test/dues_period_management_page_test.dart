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
}

void main() {
  // covers: SC-07-12-37
  testWidgets('when the dues screen shows periods then a one-line summary '
      'opens the full period management page', (tester) async {
    final controller = _PeriodsController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => DuesPeriodSummaryStrip(
              periods: controller.duesPeriods,
              onManage: () => DuesPeriodManagementPage.open(
                context,
                controller: controller,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('2 açık'), findsOneWidget);
    expect(find.text('1 kapalı'), findsOneWidget);
    expect(find.byKey(const Key('period_action_close_p2')), findsNothing);

    await tester.tap(find.byKey(const Key('btn_open_period_management')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('period_action_close_p2')), findsOneWidget);
    expect(find.byKey(const Key('period_action_reopen_p1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('period_management_back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('period_action_close_p2')), findsNothing);
    expect(find.byKey(const Key('btn_open_period_management')), findsOneWidget);
  });
}
