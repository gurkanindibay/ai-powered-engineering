import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';
import 'package:sitepulse/ui/features/payments/view_models/payments_controller.dart';

class _FakePaymentsRepository implements PaymentsRepository {
  @override
  Future<ManualPaymentPreviewDto?> previewManualPayment({
    required String siteId,
    required String unitId,
    required Decimal amount,
    required String payerName,
    required String payerRole,
    required String paymentChannel,
    String? description,
    DateTime? paymentDate,
    DateTime? valueDate,
    String? targetPeriod,
    List<String> targetDueIds = const [],
    String? targetExpenseType,
    required bool settlesOwnerCapitalDues,
  }) async => null;

  Map<String, String>? requestedQuery;

  @override
  Future<PaymentStreamResponseDto?> paymentStream({
    required Map<String, String> query,
  }) async {
    requestedQuery = query;
    return PaymentStreamResponseDto(
      entries: const [],
      totalVolume: Decimal.parse('10.25'),
      settledVolume: Decimal.parse('10.25'),
      unmatchedVolume: Decimal.zero,
      totalCount: 1,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('loads test fixtures and clears payment state', () async {
    final controller = PaymentsController(
      repository: _FakePaymentsRepository(),
      isTestModeProvider: () => true,
      siteIdProvider: () => 'site-1',
      unitIdProvider: () => 'unit-1',
      selectedMonthProvider: () => '2026-12',
      refreshSiteManagerOverview: ({
        siteId,
        period,
        includeAncillaryData = true,
      }) async {},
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

  // covers: SC-09-09-03
  test('a ledger change also reloads the dues overview of the month', () async {
    final reloaded = <(String?, String?)>[];
    final controller = PaymentsController(
      repository: _FakePaymentsRepository(),
      isTestModeProvider: () => false,
      siteIdProvider: () => 'site-1',
      unitIdProvider: () => 'unit-1',
      selectedMonthProvider: () => '2026-11',
      refreshSiteManagerOverview: ({
        siteId,
        period,
        includeAncillaryData = true,
      }) async => reloaded.add((siteId, period)),
    );
    addTearDown(controller.dispose);

    await controller.refreshAfterLedgerChange('site-1');

    expect(reloaded, [('site-1', '2026-11')]);
  });

  test('loads payment stream through the injected repository', () async {
    final repository = _FakePaymentsRepository();
    final controller = PaymentsController(
      repository: repository,
      isTestModeProvider: () => false,
      siteIdProvider: () => 'site-1',
      unitIdProvider: () => 'unit-1',
      selectedMonthProvider: () => null,
      refreshSiteManagerOverview: ({
        siteId,
        period,
        includeAncillaryData = true,
      }) async {},
    );
    addTearDown(controller.dispose);

    final stream = await controller.fetchPaymentStream(
      channel: 'BANK',
      unitId: 'unit-7',
    );

    expect(stream.totalVolume, Decimal.parse('10.25'));
    expect(repository.requestedQuery, {
      'site_id': 'site-1',
      'channel': 'BANK',
      'unit_id': 'unit-7',
    });
  });
}
