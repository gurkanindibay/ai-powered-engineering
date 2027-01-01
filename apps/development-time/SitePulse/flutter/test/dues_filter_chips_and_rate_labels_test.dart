@Tags(['finance'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues_management_view.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_session_helpers.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'test_fixtures.dart';

FlatPaymentStatus _flat(
  int unitNo, {
  String billed = '1000.00',
  bool isPaid = false,
  int daysOverdue = 0,
  String olderDebt = '0',
  String? capitalDebt,
  bool capitalOverdue = false,
}) => FlatPaymentStatus(
  id: 'u$unitNo',
  block: 'A Blok',
  unitNo: unitNo,
  residentName: 'Resident $unitNo',
  billedAmount: Decimal.parse(billed),
  collectedAmount: Decimal.parse(isPaid ? billed : '0'),
  amountDue: Decimal.parse(isPaid ? '0' : billed),
  olderDebt: Decimal.parse(olderDebt),
  isPaid: isPaid,
  daysOverdue: daysOverdue,
  openDebtsByRole: capitalDebt == null
      ? const {}
      : {'OWNER': Decimal.parse(capitalDebt)},
  overdueDebtorTypes: capitalOverdue ? const ['OWNER'] : const [],
);

/// A site that already has a period, so the list shows the filter's own result.
class _AccruedController extends DashboardController {
  _AccruedController() : super(startAuthenticated: true);

  @override
  List<String> get availableDuesMonths => ['Eylül 2026'];
}

void main() {
  late DashboardController controller;

  setUp(() {
    controller = _AccruedController();
    controller.loadTestFixtures();
    controller.switchSessionRole(UserRole.siteManager);
    controller.setFlatsForTesting([
      _flat(1, isPaid: true),
      _flat(2, isPaid: true),
      _flat(3, isPaid: true, olderDebt: '500.00'),
      _flat(4, daysOverdue: 12),
      _flat(5),
      // Nothing billed: the server reports it as paid.
      _flat(6, billed: '0', isPaid: true),
    ]);
  });

  Future<void> pumpView(
    WidgetTester tester, {
    Size size = const Size(1200, 2000),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ListenableBuilder(
              listenable: controller,
              builder: (_, _) => DuesManagementView(controller: controller),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // covers: SC-02-02-18
  testWidgets('dues filter chips stay in one scrollable row on a phone', (
    tester,
  ) async {
    await pumpView(tester, size: const Size(375, 2000));
    final first = tester.getTopLeft(find.byKey(const Key('dues_filter_ALL'))).dy;
    for (final id in ['dues_filter_PAID', 'dues_filter_OVERDUE']) {
      expect(
        tester.getTopLeft(find.byKey(Key(id))).dy,
        closeTo(first, 0.5),
        reason: id,
      );
    }
    final scroller = find.ancestor(
      of: find.byKey(const Key('dues_filter_ALL')),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal,
      ),
    );
    expect(scroller, findsWidgets);
  });

  // covers: SC-02-02-08
  test('when nothing has been billed then every debt-free flat counts in Borcu Kalmayan', () {
    final flats = [
      _flat(1, billed: '0', isPaid: true),
      _flat(2, billed: '0', isPaid: true),
      _flat(3, billed: '0', isPaid: true),
    ];

    expect(filterFlats(flats, 'PAID'), hasLength(3));
  });

  testWidgets(
    'before the first accrual Borcu Kalmayan chip count equals BORÇ YOK rows',
    (tester) async {
      final preAccrualController = DashboardController(startAuthenticated: true)
        ..loadZeroDataFixtures(role: UserRole.siteManager)
        ..setFlatsForTesting([
          _flat(1, billed: '0', isPaid: true),
          _flat(2, billed: '0', isPaid: true),
          _flat(3, billed: '0', isPaid: true),
        ]);
      addTearDown(preAccrualController.dispose);

      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ListenableBuilder(
                listenable: preAccrualController,
                builder: (_, _) =>
                    DuesManagementView(controller: preAccrualController),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tümü (3)'), findsOneWidget);
      expect(find.text('Borcu Kalmayan (3)'), findsOneWidget);
      expect(find.text('Geciken (0)'), findsOneWidget);
      expect(find.text('BORÇ YOK'), findsNWidgets(3));

      preAccrualController.setFlatFilter('PAID');
      await tester.pumpAndSettle();
      expect(find.text('BORÇ YOK'), findsNWidgets(3));
    },
  );

  testWidgets('when the status filter changes then every chip keeps the count '
      'of the rows it lists', (tester) async {
    await pumpView(tester);
    final rows = find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is Key &&
          key.toString().contains('dues_flat_resident_module_');
    });

    for (final (filter, count) in [('PAID', 3), ('OVERDUE', 2), ('ALL', 6)]) {
      controller.setFlatFilter(filter);
      await tester.pumpAndSettle();

      expect(rows, findsNWidgets(count), reason: filter);
      expect(find.text('Tümü (6)'), findsOneWidget, reason: filter);
      expect(find.text('Borcu Kalmayan (3)'), findsOneWidget, reason: filter);
      expect(find.text('Geciken (2)'), findsOneWidget, reason: filter);
    }
  });

  testWidgets('when a filter lists no flat then the screen does not claim that '
      'no flat is registered', (tester) async {
    controller.setFlatsForTesting([_flat(1)]);
    controller.setFlatFilter('PAID');

    await pumpView(tester);

    expect(find.text('Filtreye Uygun Daire Bulunamadı'), findsOneWidget);
  });

  // covers: SC-02-02-16
  testWidgets('when a paid flat has open debt outside the selected period then '
      'the list shows it as owing and offers collection', (tester) async {
    controller.setFlatsForTesting([
      _flat(1, isPaid: true),
      _flat(2, isPaid: true, capitalDebt: '6000.00'),
      _flat(3, isPaid: true, capitalDebt: '5000.00', capitalOverdue: true),
    ]);

    await pumpView(tester);

    // Only the debt-free unit 1.
    expect(find.text('BORÇ YOK'), findsOneWidget);
    expect(find.text('Açık Borç'), findsOneWidget);
    expect(find.text('GECİKMİŞ BORÇ VAR'), findsOneWidget);
    expect(find.text('Borcu Kalmayan (1)'), findsOneWidget);
    expect(find.text('Geciken (1)'), findsOneWidget);
    expect(find.byKey(const Key('dues_collect_u1')), findsNothing);
    for (final unit in ['u2', 'u3']) {
      expect(
        find.byKey(Key('dues_collect_$unit')),
        findsOneWidget,
        reason: unit,
      );
    }
    final total = find.byWidgetPredicate(
      (widget) =>
          widget is SpMetricValue &&
          widget.label == 'Toplam Açık Alacak (Tüm Dönemler)' &&
          widget.value == '₺11.000,00',
    );
    expect(total, findsOneWidget);
  });

  // covers: SC-02-02-09
  testWidgets('when the dues card shows a collection rate then it is labelled '
      'as principal only', (tester) async {
    await pumpView(tester);

    expect(find.text('%60 Anapara Tahsil Edildi'), findsOneWidget);
    expect(
      find.text('/ ₺5.000,00 Toplam anapara (kayıtlı zam hariç)'),
      findsOneWidget,
    );
  });

  // covers: SC-02-02-10
  testWidgets(
    'when the card counts differ from the chips then the card says it '
    'counts this period only',
    (tester) async {
      await pumpView(tester);

      // Unit 3 paid this period but owes older debt: paid on the card, not a
      // "Ödeyen" chip row.
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is SpMetricValue &&
              widget.label == 'Bu Dönemi Ödeyen' &&
              widget.value == '3 Daire',
        ),
        findsOneWidget,
      );
      expect(find.text('Borcu Kalmayan (3)'), findsOneWidget);
      expect(find.text('Bu Dönemi Ödemeyen'), findsOneWidget);
    },
  );

  // covers: SC-02-02-11
  testWidgets('when the active filter lists no flat then bulk accrual stays '
      'available', (tester) async {
    controller.setFlatsForTesting([_flat(1)]);
    controller.setFlatFilter('PAID');

    await pumpView(tester);

    await tester.tap(find.text('Toplu Aidat Tahakkuku'));
    await tester.pumpAndSettle();

    // A disabled button would leave the dialog closed.
    expect(find.text('Tahakkuk Dönemi:'), findsOneWidget);
  });
}
