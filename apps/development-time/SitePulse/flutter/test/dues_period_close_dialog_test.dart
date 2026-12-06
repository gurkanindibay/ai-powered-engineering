import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/dues_period_matrix.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

class _PeriodsController extends DashboardController {
  _PeriodsController(this._periods, this._summary)
    : super(startAuthenticated: true);

  final List<DuesPeriodItem> _periods;
  final DuesPeriodSummary? _summary;
  final List<String> closed = [];

  @override
  List<DuesPeriodItem> get duesPeriods => _periods;

  @override
  Future<DuesPeriodSummary?> fetchDuesPeriodSummary(String periodId) async =>
      _summary;

  @override
  Future<bool> closeDuesPeriod(String periodId) async {
    closed.add(periodId);
    return true;
  }
}

_PeriodsController _controller({DuesPeriodSummary? summary}) =>
    _PeriodsController([
      DuesPeriodItem(
        id: 'p1',
        siteId: 's1',
        periodName: 'Ekim 2026',
        dueDate: DateTime(2026, 10, 31),
        status: 'ACTIVE',
      ),
    ], summary);

Future<void> _openCloseDialog(
  WidgetTester tester,
  _PeriodsController controller,
) async {
  await tester.binding.setSurfaceSize(const Size(1200, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: DuesPeriodMatrix(controller: controller)),
    ),
  );
  await tester.tap(find.byKey(const Key('period_action_close_p1')));
  await tester.pumpAndSettle();
}

void main() {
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
    await _openCloseDialog(tester, controller);

    expect(find.text('Borcu olan daire sayısı: 3'), findsOneWidget);
    expect(find.textContaining('Tahakkuk:'), findsOneWidget);
    expect(find.textContaining('Tahsil edilen:'), findsOneWidget);
    expect(find.textContaining('Kalan borç:'), findsOneWidget);
    expect(find.textContaining('devredilir'), findsOneWidget);
    expect(find.textContaining('açık ayda kaydedilir'), findsOneWidget);
    expect(controller.closed, isEmpty);

    await tester.tap(find.byKey(const Key('period_close_confirm_p1')));
    await tester.pumpAndSettle();
    expect(controller.closed, ['p1']);
  });

  // covers: SC-07-12-10
  testWidgets('when the summary cannot load then the notice still shows and '
      'cancel closes nothing', (tester) async {
    final controller = _controller();
    await _openCloseDialog(tester, controller);

    expect(find.text('Dönem özeti şu an yüklenemedi.'), findsOneWidget);
    expect(find.textContaining('devredilir'), findsOneWidget);

    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(controller.closed, isEmpty);
  });
}
