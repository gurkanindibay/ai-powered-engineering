part of 'dashboard_controller.dart';

/// Compatibility forwarding API while payment views migrate to PaymentsController.
extension DashboardControllerPayments on DashboardController {
  Future<String?> requestAdvanceExitSettlement({
    required String unitId,
    required String kind,
    required String sourceDebtor,
    required String requestKey,
    required Decimal amount,
    required String beneficiaryName,
    int? beneficiaryPersonId,
    String? targetDebtor,
    String? note,
  }) => paymentsController.requestAdvanceExitSettlement(
    unitId: unitId,
    kind: kind,
    sourceDebtor: sourceDebtor,
    requestKey: requestKey,
    amount: amount,
    beneficiaryName: beneficiaryName,
    beneficiaryPersonId: beneficiaryPersonId,
    targetDebtor: targetDebtor,
    note: note,
  );

  Future<void> fetchUnitMatchingCriteria([String? unitId]) =>
      paymentsController.fetchUnitMatchingCriteria(unitId);

  Future<void> addSenderIbanToUnit({
    required String iban,
    String? label,
    String? bankName,
    String? unitId,
  }) => paymentsController.addSenderIbanToUnit(
    iban: iban,
    label: label,
    bankName: bankName,
    unitId: unitId,
  );

  Future<void> deleteSenderIbanFromUnit({required String iban, String? unitId}) =>
      paymentsController.deleteSenderIbanFromUnit(iban: iban, unitId: unitId);

  Future<void> updateUnitPayerNames({required List<String> names, String? unitId}) =>
      paymentsController.updateUnitPayerNames(names: names, unitId: unitId);

  Future<PaymentStreamResponseDto> fetchPaymentStream({
    String? channel,
    String? payerRole,
    String? settlementStatus,
    String? unitId,
    String? search,
    String? siteId,
  }) => paymentsController.fetchPaymentStream(
    channel: channel,
    payerRole: payerRole,
    settlementStatus: settlementStatus,
    unitId: unitId,
    search: search,
    siteId: siteId,
  );

  Future<DebtAgingReportDto> fetchDebtAgingReport({String? siteId}) =>
      paymentsController.fetchDebtAgingReport(siteId: siteId);

  Future<PaymentReceiptDto?> recordManualPayment({
    required String unitId,
    required Decimal amount,
    required String payerName,
    required String payerRole,
    required String paymentChannel,
    String? description,
    bool settlesOwnerCapitalDues = false,
    String? siteId,
  }) => paymentsController.recordManualPayment(
    unitId: unitId,
    amount: amount,
    payerName: payerName,
    payerRole: payerRole,
    paymentChannel: paymentChannel,
    description: description,
    settlesOwnerCapitalDues: settlesOwnerCapitalDues,
    siteId: siteId,
  );

  String? get interLedgerError => paymentsController.interLedgerError;

  Future<Map<String, dynamic>?> executeInterLedgerTransfer({
    required String unitId,
    required Decimal amount,
    String? note,
    String? siteId,
  }) => paymentsController.executeInterLedgerTransfer(
    unitId: unitId,
    amount: amount,
    note: note,
    siteId: siteId,
  );

  Future<PaymentReceiptDto?> fetchReceipt(String identifier, {String? siteId}) =>
      paymentsController.fetchReceipt(identifier, siteId: siteId);
}
