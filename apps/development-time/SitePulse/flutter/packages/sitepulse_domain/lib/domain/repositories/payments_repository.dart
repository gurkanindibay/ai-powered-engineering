import 'package:decimal/decimal.dart';

import '../models/dues_models.dart';
import '../models/payments_phase3_models.dart';

/// Repository boundary for the payment stream and matching workflows.
abstract interface class PaymentsRepository {
  Future<UnitMatchingCriteria?> matchingCriteria(String unitId);

  Future<UnitMatchingCriteria?> addSenderIban({
    required String unitId,
    required String iban,
    String? label,
    String? bankName,
  });

  Future<UnitMatchingCriteria?> deleteSenderIban({
    required String unitId,
    required String iban,
  });

  Future<UnitMatchingCriteria?> updatePayerNames({
    required String unitId,
    required List<String> names,
  });

  Future<PaymentStreamResponseDto?> paymentStream({
    required Map<String, String> query,
  });

  Future<DebtAgingReportDto?> debtAgingReport(String siteId);

  Future<PaymentReceiptDto?> recordManualPayment({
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
  });

  /// Allocation of the same request, without recording anything.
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
  });

  Future<Map<String, dynamic>?> executeInterLedgerTransfer({
    required String siteId,
    required String unitId,
    required Decimal amount,
    String? note,
  });

  /// Statement lines of the session's site that still wait for a decision.
  Future<List<ReconciliationQueueItem>> openBankLines();

  /// Every uploaded bank line, settled ones included; needs the permission to
  /// reconcile.
  Future<List<ReconciliationQueueItem>> bankLines();

  /// Any receipt of the session's site, for the roles that read the books.
  Future<PaymentReceiptDto?> financeReceipt(String identifier);

  Future<PaymentReceiptDto?> receipt({
    required String identifier,
    required String siteId,
  });

  Future<AdvanceExitSettlement> createAdvanceExitSettlement(
    String unitId, {
    required String kind,
    required String beneficiaryName,
    required String sourceDebtor,
    required String requestKey,
    required Decimal amount,
    String? beneficiaryPersonId,
    String? targetDebtor,
    String? note,
  });
}
