// SPEC-007 backend calls: statement, receipt PDF, card payment intents,
// receipt reversal and the operating budget lifecycle.
import 'package:decimal/decimal.dart';

import '../../data/datasources/payments_phase2_remote_datasource.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';

export 'package:sitepulse_domain/domain/errors/app_exception.dart' show ApiFailure;

/// Legacy static adapter forwarding to [PaymentsPhase2RemoteDatasource].
class PaymentsPhase2Api {
  PaymentsPhase2Api._();

  static PaymentsPhase2RemoteDatasource get _ds =>
      PaymentsPhase2RemoteDatasource();

  static Future<ResidentStatement> statement(String unitId) =>
      _ds.statement(unitId);

  static Future<List<int>> receiptPdf(String receiptNumber, {String? siteId}) =>
      _ds.receiptPdf(receiptNumber, siteId: siteId);

  static Future<CardPaymentIntent> createCardPayment(
    String unitId,
    Decimal amount, {
    String? debtorType,
    bool paysTenantLiability = false,
  }) => _ds.createCardPayment(
    unitId,
    amount,
    debtorType: debtorType,
    paysTenantLiability: paysTenantLiability,
  );

  static Future<CardPaymentIntent> cardPayment(
    String unitId,
    String intentId,
  ) => _ds.cardPayment(unitId, intentId);

  static Future<String> reverseReceipt(
    String receiptNumber,
    String reason, {
    String? siteId,
  }) => _ds.reverseReceipt(receiptNumber, reason, siteId: siteId);

  static Future<List<OperatingBudget>> budgets({String? siteId}) =>
      _ds.budgets(siteId: siteId);

  static Future<BudgetCompliance> compliance({String? siteId}) =>
      _ds.compliance(siteId: siteId);

  static Future<OperatingBudget> createBudget(
    int fiscalYear,
    List<BudgetLine> lines, {
    String? siteId,
    String? notes,
  }) => _ds.createBudget(fiscalYear, lines, siteId: siteId, notes: notes);

  static Future<OperatingBudget> previewBudget(
    int fiscalYear,
    List<BudgetLine> lines, {
    String? siteId,
  }) => _ds.previewBudget(fiscalYear, lines, siteId: siteId);

  static Future<OperatingBudget> issueInterim(String id, {String? siteId}) =>
      _ds.issueInterim(id, siteId: siteId);

  static Future<OperatingBudget> approve(
    String id,
    String decisionRef,
    DateTime decisionDate, {
    String? siteId,
  }) => _ds.approve(id, decisionRef, decisionDate, siteId: siteId);

  static Future<OperatingBudget> reject(
    String id,
    String reason, {
    String? siteId,
  }) => _ds.reject(id, reason, siteId: siteId);

  static Future<OperatingBudget> finalize(String id, {String? siteId}) =>
      _ds.finalize(id, siteId: siteId);

  static Future<OperatingBudget> recordService(
    String id,
    String unitId,
    String recipient,
    String method,
    DateTime servedOn, {
    String? siteId,
  }) =>
      _ds.recordService(id, unitId, recipient, method, servedOn, siteId: siteId);

  static Future<OperatingBudget> fileObjection(
    String id,
    String unitId,
    String objector,
    String reason, {
    String? siteId,
  }) => _ds.fileObjection(id, unitId, objector, reason, siteId: siteId);

  static Future<OperatingBudget> resolveObjection(
    String id,
    String objectionId,
    String status, {
    String? siteId,
  }) => _ds.resolveObjection(id, objectionId, status, siteId: siteId);

  static Future<void> deleteDraft(String id, {String? siteId}) =>
      _ds.deleteDraft(id, siteId: siteId);

  static Future<BudgetCompliance> setPolicy(bool require, {String? siteId}) =>
      _ds.setPolicy(require, siteId: siteId);

  static Future<bool> prorationPolicy({String? siteId}) =>
      _ds.prorationPolicy(siteId: siteId);

  static Future<bool> setProrationPolicy(bool enabled, {String? siteId}) =>
      _ds.setProrationPolicy(enabled, siteId: siteId);
}
