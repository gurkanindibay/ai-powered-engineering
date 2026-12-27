import 'package:decimal/decimal.dart';

import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/models/resident_year_statement.dart';
import 'package:sitepulse_domain/domain/repositories/resident_year_statement_repository.dart';
import '../datasources/payments_phase2_remote_datasource.dart';
import '../datasources/sitepulse_api_client.dart';

/// Concrete [PaymentsPhase2Repository] backed by [PaymentsPhase2RemoteDatasource].
class ApiPaymentsPhase2Repository
    implements PaymentsPhase2Repository, ResidentYearStatementRepository {
  final PaymentsPhase2RemoteDatasource _datasource;

  ApiPaymentsPhase2Repository({
    SitePulseApiClient? client,
    PaymentsPhase2RemoteDatasource? datasource,
  }) : _datasource =
           datasource ?? PaymentsPhase2RemoteDatasource(client: client);

  @override
  Future<ResidentStatement> statement(String unitId) =>
      _datasource.statement(unitId);

  @override
  Future<ResidentStatement> openDues(String unitId) =>
      _datasource.openDues(unitId);

  @override
  Future<List<int>> statementPdf(String unitId) =>
      _datasource.statementPdf(unitId);

  @override
  Future<List<ResidentYearStatement>> yearStatements(String unitId) =>
      _datasource.yearStatements(unitId);

  @override
  Future<List<int>> yearStatementPdf(String unitId, int fiscalYear) =>
      _datasource.yearStatementPdf(unitId, fiscalYear);

  @override
  Future<List<int>> receiptPdf(String receiptNumber, {String? siteId}) =>
      _datasource.receiptPdf(receiptNumber, siteId: siteId);

  @override
  Future<CardPaymentIntent> createCardPayment(
    String unitId,
    Decimal amount, {
    String? debtorType,
    bool paysTenantLiability = false,
  }) => _datasource.createCardPayment(
    unitId,
    amount,
    debtorType: debtorType,
    paysTenantLiability: paysTenantLiability,
  );

  @override
  Future<CardPaymentIntent> cardPayment(String unitId, String intentId) =>
      _datasource.cardPayment(unitId, intentId);

  @override
  Future<String> reverseReceipt(
    String receiptNumber,
    String reason, {
    String? siteId,
  }) => _datasource.reverseReceipt(receiptNumber, reason, siteId: siteId);

  @override
  Future<List<OperatingBudget>> budgets({String? siteId}) =>
      _datasource.budgets(siteId: siteId);

  @override
  Future<BudgetCompliance> compliance({String? siteId}) =>
      _datasource.compliance(siteId: siteId);

  @override
  Future<OperatingBudget> createBudget(
    int fiscalYear,
    List<BudgetLine> lines, {
    String? siteId,
    String? notes,
  }) => _datasource.createBudget(
    fiscalYear,
    lines,
    siteId: siteId,
    notes: notes,
  );

  @override
  Future<OperatingBudget> previewBudget(
    int fiscalYear,
    List<BudgetLine> lines, {
    String? siteId,
  }) => _datasource.previewBudget(fiscalYear, lines, siteId: siteId);

  @override
  Future<OperatingBudget> issueInterim(String id, {String? siteId}) =>
      _datasource.issueInterim(id, siteId: siteId);

  @override
  Future<OperatingBudget> approve(
    String id,
    String decisionRef,
    DateTime decisionDate, {
    String? siteId,
  }) => _datasource.approve(id, decisionRef, decisionDate, siteId: siteId);

  @override
  Future<OperatingBudget> reject(
    String id,
    String reason, {
    String? siteId,
  }) => _datasource.reject(id, reason, siteId: siteId);

  @override
  Future<OperatingBudget> finalize(String id, {String? siteId}) =>
      _datasource.finalize(id, siteId: siteId);

  @override
  Future<OperatingBudget> recordService(
    String id,
    String unitId,
    String recipient,
    String method,
    DateTime servedOn, {
    String? siteId,
  }) => _datasource.recordService(
    id,
    unitId,
    recipient,
    method,
    servedOn,
    siteId: siteId,
  );

  @override
  Future<OperatingBudget> fileObjection(
    String id,
    String unitId,
    String objector,
    String reason, {
    String? siteId,
  }) => _datasource.fileObjection(
    id,
    unitId,
    objector,
    reason,
    siteId: siteId,
  );

  @override
  Future<OperatingBudget> resolveObjection(
    String id,
    String objectionId,
    String status, {
    String? siteId,
  }) => _datasource.resolveObjection(id, objectionId, status, siteId: siteId);

  @override
  Future<void> deleteDraft(String id, {String? siteId}) =>
      _datasource.deleteDraft(id, siteId: siteId);

  @override
  Future<BudgetCompliance> setPolicy(bool require, {String? siteId}) =>
      _datasource.setPolicy(require, siteId: siteId);

  @override
  Future<bool> prorationPolicy({String? siteId}) =>
      _datasource.prorationPolicy(siteId: siteId);

  @override
  Future<bool> setProrationPolicy(bool enabled, {String? siteId}) =>
      _datasource.setProrationPolicy(enabled, siteId: siteId);
}
