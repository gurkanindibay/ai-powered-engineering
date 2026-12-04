import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/payments/view_models/payments_controller.dart';

void main() {
  test('loads test fixtures and clears payment state', () async {
    final controller = PaymentsController(
      isTestModeProvider: () => true,
      siteIdProvider: () => 'site-1',
      unitIdProvider: () => 'unit-1',
      selectedMonthProvider: () => '2026-12',
      refreshSiteManagerOverview: ({siteId, period, includeAncillaryData = true}) async {},
    );
    addTearDown(controller.dispose);

    var notifications = 0;
    controller.addListener(() => notifications++);

    final stream = await controller.fetchPaymentStream();
    final aging = await controller.fetchDebtAgingReport();

    expect(stream.entries, hasLength(3));
    expect(controller.paymentStream, same(stream));
    expect(aging.brackets, hasLength(1));
    expect(controller.debtAgingReport, same(aging));
    expect(notifications, greaterThan(0));

    controller.clear();

    expect(controller.paymentStream, isNull);
    expect(controller.paymentStreamError, isNull);
    expect(controller.debtAgingReport, isNull);
    expect(controller.debtAgingError, isNull);
    expect(controller.isDebtAgingLoading, isFalse);
    expect(controller.isPaymentStreamLoading, isFalse);
  });
}
