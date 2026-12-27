import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';

/// Repository contract for SPEC-007 statements, receipts, card intents, and
/// operating budgets (işletme projesi).
abstract interface class PaymentsPhase2Repository {
  Future<ResidentStatement> statement(String unitId);

  /// Open debts of a unit for finance roles (waiver and write-off picker).
  Future<ResidentStatement> openDues(String unitId);

  /// The account statement of one unit as a PDF (#1772).
  Future<List<int>> statementPdf(String unitId);

  Future<List<int>> receiptPdf(String receiptNumber, {String? siteId});

  Future<CardPaymentIntent> createCardPayment(
    String unitId,
    Decimal amount, {
    String? debtorType,
    bool paysTenantLiability = false,
  });

  Future<CardPaymentIntent> cardPayment(String unitId, String intentId);

  Future<String> reverseReceipt(
    String receiptNumber,
    String reason, {
    String? siteId,
  });

  Future<List<OperatingBudget>> budgets({String? siteId});

  Future<BudgetCompliance> compliance({String? siteId});

  Future<OperatingBudget> createBudget(
    int fiscalYear,
    List<BudgetLine> lines, {
    String? siteId,
    String? notes,
  });

  /// The server's split of an unsaved draft; nothing is stored.
  Future<OperatingBudget> previewBudget(
    int fiscalYear,
    List<BudgetLine> lines, {
    String? siteId,
  });

  Future<OperatingBudget> issueInterim(String id, {String? siteId});

  Future<OperatingBudget> approve(
    String id,
    String decisionRef,
    DateTime decisionDate, {
    String? siteId,
  });

  Future<OperatingBudget> reject(
    String id,
    String reason, {
    String? siteId,
  });

  Future<OperatingBudget> finalize(String id, {String? siteId});

  Future<OperatingBudget> recordService(
    String id,
    String unitId,
    String recipient,
    String method,
    DateTime servedOn, {
    String? siteId,
  });

  Future<OperatingBudget> fileObjection(
    String id,
    String unitId,
    String objector,
    String reason, {
    String? siteId,
  });

  Future<OperatingBudget> resolveObjection(
    String id,
    String objectionId,
    String status, {
    String? siteId,
  });

  Future<void> deleteDraft(String id, {String? siteId});

  Future<BudgetCompliance> setPolicy(bool require, {String? siteId});

  Future<bool> prorationPolicy({String? siteId});

  Future<bool> setProrationPolicy(bool enabled, {String? siteId});
}
