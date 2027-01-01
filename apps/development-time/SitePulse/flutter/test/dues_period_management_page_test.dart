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

class _StateController extends _PeriodsController {
  @override
  List<DuesPeriodItem> get duesPeriods => [
    for (final entry in ['REOPENED', 'LOCKED', 'FUTURE'].indexed)
      DuesPeriodItem(
        id: 'state${entry.$1}',
        siteId: 's1',
        periodName: '2026-0${entry.$1 + 1}',
        dueDate: DateTime(2026, entry.$1 + 1, 15),
        status: entry.$2,
      ),
  ];

  @override
  Future<DuesPeriodCollection?> fetchDuesPeriodCollection(String id) async =>
      _PeriodsController.figures(id, '300.00');
}

void main() {
  // covers: SC-07-12-99
  testWidgets('lifecycle states appear in the overview and matrix', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = _StateController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                DuesPeriodOverview(
                  periods: controller.duesPeriods,
                  selectedMonth: '2026-01',
                  loadCollection: controller.fetchDuesPeriodCollection,
                  onSelectMonth: (_) {},
                  onManage: () {},
                ),
                DuesPeriodMatrix(controller: controller),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('0 açık'), findsOneWidget);
    expect(find.text('0 kapalı'), findsOneWidget);
    expect(find.text('1 düzeltiliyor'), findsOneWidget);
    expect(find.text('1 kilitli'), findsOneWidget);
    expect(find.text('1 bilinmiyor'), findsOneWidget);
    for (final label in ['DÜZELTİLİYOR', 'KİLİTLİ', 'BİLİNMİYOR']) {
      expect(find.text(label), findsWidgets);
    }
    for (final id in ['state1', 'state2']) {
      for (final action in ['accrue', 'close', 'reopen']) {
        final button = tester.widget<OutlinedButton>(
          find.byKey(Key('period_action_${action}_$id')),
        );
        expect(button.onPressed, isNull);
      }
    }
    expect(find.text('Kapanıştan sonra tahsil edilen'), findsNWidgets(2));
    for (final id in ['state0', 'state1']) {
      expect(find.byKey(Key('period_details_$id')), findsOneWidget);
    }
  });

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
    expect(find.text('Ay kapalı'), findsOneWidget);
    expect(find.text('₺300,00'), findsOneWidget);
    // Every period stays summarised: 300 + 200 + 200 open today.
    Finder total(String text) => find.descendant(
      of: find.byKey(const Key('all_periods_figures')),
      matching: find.text(text),
    );
    expect(total('₺700,00'), findsOneWidget);
    expect(
      total('Aidat dönemlerinde bugün açık (kayıtlı zam dahil)'),
      findsOneWidget,
    );
    expect(total('Toplam tahakkuk (kayıtlı zam dahil)'), findsOneWidget);
    // covers: SC-02-02-92
    // #2147: the card says why its total is below the all-debts total.
    expect(find.textContaining('Devir (açılış) borcu'), findsOneWidget);
    expect(find.text('2 açık'), findsOneWidget);
    expect(find.text('1 kapalı'), findsOneWidget);

    await tester.tap(find.byKey(const Key('period_chip_p3')));
    await tester.pumpAndSettle();
    expect(find.text('2026-12 dönemi'), findsOneWidget);
    expect(find.text('Ay açık'), findsOneWidget);
    expect(total('₺700,00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('btn_open_period_management')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('period_action_close_p2')), findsOneWidget);
    await tester.tap(find.byKey(const Key('period_management_back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('period_action_close_p2')), findsNothing);
  });

  // covers: SC-02-02-09
  testWidgets(
    'selected period figures label late-fee scope including paid late fees',
    (tester) async {
      final controller = _PeriodsController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DuesPeriodOverview(
                periods: controller.duesPeriods,
                selectedMonth: '2026-10',
                loadCollection: (id) async => DuesPeriodCollection.fromJson({
                  'period_id': id,
                  'accrued': '1050.00',
                  'collected_by_close': '600.00',
                  'collected_after_close': '150.00',
                  'late_fees_after_close': '50.00',
                  'corrections_after_close': '0',
                  'current_outstanding': '300.00',
                  'units_owing': 2,
                  'collected_percent': '71.4',
                }),
                onSelectMonth: (_) {},
                onManage: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tahakkuk (kayıtlı zam dahil)'), findsOneWidget);
      expect(find.text('₺1.050,00'), findsOneWidget);
      expect(find.text('Tahsil edilen (kayıtlı zam dahil)'), findsOneWidget);
      expect(find.text('₺750,00'), findsOneWidget);
      expect(find.text('Bugün açık (kayıtlı zam dahil)'), findsOneWidget);
      expect(find.text('₺300,00'), findsOneWidget);
      expect(find.text('% tahsil (kayıtlı zam dahil)'), findsOneWidget);
      expect(find.text('Genel % tahsil (kayıtlı zam dahil)'), findsOneWidget);
    },
  );

  // covers: SC-02-02-91
  testWidgets('both collection percentages round the same way', (tester) async {
    final controller = _PeriodsController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DuesPeriodOverview(
              periods: [controller.duesPeriods.first],
              selectedMonth: '2026-10',
              loadCollection: (id) async => DuesPeriodCollection.fromJson({
                'period_id': id,
                'accrued': '6308.78',
                'collected_by_close': '3770.26',
                'collected_after_close': '0',
                'late_fees_after_close': '0',
                'corrections_after_close': '0',
                'current_outstanding': '2538.52',
                'units_owing': 2,
                'collected_percent': '59.8',
              }),
              onSelectMonth: (_) {},
              onManage: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('%59,8'), findsNWidgets(2));
    expect(find.text('%59,7'), findsNothing);
  });
}
