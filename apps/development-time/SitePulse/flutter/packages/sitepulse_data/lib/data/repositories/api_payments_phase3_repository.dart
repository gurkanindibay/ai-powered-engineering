import 'package:decimal/decimal.dart';

import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/models/payment_reassignment_models.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../datasources/payments_phase3_remote_datasource.dart';
import '../datasources/sitepulse_api_client.dart';

/// Concrete [PaymentsPhase3Repository] backed by [PaymentsPhase3RemoteDatasource].
class ApiPaymentsPhase3Repository
    implements PaymentsPhase3Repository, PaymentReassignmentPreviewRepository {
  final PaymentsPhase3RemoteDatasource _datasource;

  ApiPaymentsPhase3Repository({
    SitePulseApiClient? client,
    PaymentsPhase3RemoteDatasource? datasource,
  }) : _datasource =
           datasource ?? PaymentsPhase3RemoteDatasource(client: client);

  @override
  Future<List<FinanceVendor>> vendors() => _datasource.vendors();

  @override
  Future<void> createVendor(
    String name,
    String taxId, {
    String? iban,
    String? email,
    String? phone,
  }) => _datasource.createVendor(
    name,
    taxId,
    iban: iban,
    email: email,
    phone: phone,
  );

  @override
  Future<void> createExpense(ExpenseDraft draft) =>
      _datasource.createExpense(draft);

  @override
  Future<Decimal> expenseApprovalLimit() => _datasource.expenseApprovalLimit();

  @override
  Future<void> setExpenseApprovalLimit(Decimal limit) =>
      _datasource.setExpenseApprovalLimit(limit);

  @override
  Future<List<FinanceAccount>> financeAccounts() =>
      _datasource.financeAccounts();

  @override
  Future<List<FinanceJournalEntry>> journalEntries({
    DateTime? from,
    DateTime? to,
  }) => _datasource.journalEntries(from: from, to: to);

  @override
  Future<void> createJournalEntry(JournalDraft draft) =>
      _datasource.createJournalEntry(draft);

  @override
  Future<FinanceBudgetReport> financeBudgetReport(int year) =>
      _datasource.financeBudgetReport(year);

  @override
  Future<FinanceReserveReport> financeReserveReport(int year) =>
      _datasource.financeReserveReport(year);

  @override
  Future<FinanceDunningPolicy> dunningPolicy() => _datasource.dunningPolicy();

  @override
  Future<void> setDunningPolicy(FinanceDunningPolicy policy) =>
      _datasource.setDunningPolicy(policy);

  @override
  Future<List<FinanceDunningAction>> dunningActions() =>
      _datasource.dunningActions();

  @override
  Future<List<int>> noticeLetterPdf(String dueId) =>
      _datasource.noticeLetterPdf(dueId);

  @override
  Future<FinanceRetentionReview> retentionReview() =>
      _datasource.retentionReview();

  @override
  Future<void> setRetentionMonths(String category, int months) =>
      _datasource.setRetentionMonths(category, months);

  @override
  Future<FinanceRetentionReview> purgeRetention() =>
      _datasource.purgeRetention();

  @override
  Future<void> requestAdjustment(
    String dueId,
    AdjustmentKind kind,
    String reason, {
    Decimal? amount,
  }) => _datasource.requestAdjustment(dueId, kind, reason, amount: amount);

  @override
  Future<List<PeriodSnapshot>> billingPeriodSnapshots(String periodId) =>
      _datasource.billingPeriodSnapshots(periodId);

  @override
  Future<DuesPeriodCollection> billingPeriodCollection(String periodId) =>
      _datasource.billingPeriodCollection(periodId);

  @override
  Future<List<int>> closingPackPdf(String periodId, int? version) =>
      _datasource.closingPackPdf(periodId, version);

  @override
  Future<void> closeBillingPeriod(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  }) => _datasource.closeBillingPeriod(
    periodId,
    acceptedWarnings: acceptedWarnings,
    changeNote: changeNote,
  );

  @override
  Future<void> closeBillingPeriodsThrough(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  }) => _datasource.closeBillingPeriodsThrough(
    periodId,
    acceptedWarnings: acceptedWarnings,
    changeNote: changeNote,
  );

  @override
  Future<CloseEvaluation> billingPeriodCloseChecks(String periodId) =>
      _datasource.billingPeriodCloseChecks(periodId);

  @override
  Future<CloseEvaluation> billingYearCloseChecks(int fiscalYear) =>
      _datasource.billingYearCloseChecks(fiscalYear);

  @override
  Future<SiteModeStatus> siteMode() => _datasource.siteMode();

  @override
  Future<SiteModeStatus> updateSiteMode({required bool simple}) =>
      _datasource.updateSiteMode(simple: simple);

  @override
  Future<BillingPeriodClosePolicy> billingPeriodClosePolicy() =>
      _datasource.billingPeriodClosePolicy();

  @override
  Future<BillingPeriodClosePolicy> updateBillingPeriodClosePolicy(
    BillingPeriodClosePolicy policy,
  ) => _datasource.updateBillingPeriodClosePolicy(policy);

  @override
  Future<Map<String, dynamic>> requestBillingPeriodReopen(
    String periodId,
    String reason,
  ) => _datasource.requestBillingPeriodReopen(periodId, reason);

  @override
  Future<Map<String, dynamic>> requestBillingPeriodReopenWithLaterMonths(
    String periodId,
    String reason,
  ) => _datasource.requestBillingPeriodReopenWithLaterMonths(periodId, reason);

  @override
  Future<ReopenImpact> reopenImpact(
    String periodId, {
    bool includeLaterMonths = false,
  }) => _datasource.reopenImpact(
    periodId,
    includeLaterMonths: includeLaterMonths,
  );

  @override
  Future<List<PeriodReopenRequest>> periodReopenRequests({String? status}) =>
      _datasource.periodReopenRequests(status: status);

  @override
  Future<void> decideBillingPeriodReopen(
    String requestId,
    bool approve, {
    String? note,
  }) => _datasource.decideBillingPeriodReopen(requestId, approve, note: note);

  @override
  Future<void> withdrawBillingPeriodReopen(String requestId) =>
      _datasource.withdrawBillingPeriodReopen(requestId);

  @override
  Future<PrivacyStatus> privacyStatus() => _datasource.privacyStatus();

  @override
  Future<PrivacyStatus> acknowledgePrivacy() =>
      _datasource.acknowledgePrivacy();

  @override
  Future<PrivacyStatus> setConsent(String channel, bool granted) =>
      _datasource.setConsent(channel, granted);

  @override
  Future<void> publishPrivacyNotice(String title, String body) =>
      _datasource.publishPrivacyNotice(title, body);

  @override
  Future<List<AccessLogItem>> accessLog() => _datasource.accessLog();

  @override
  Future<Map<String, dynamic>> debtorExport() => _datasource.debtorExport();

  @override
  Future<VirmanRequestItem> requestVirman(
    String unitId,
    Decimal amount, {
    String? note,
  }) => _datasource.requestVirman(unitId, amount, note: note);

  @override
  Future<List<VirmanRequestItem>> unitVirmanRequests(String unitId) =>
      _datasource.unitVirmanRequests(unitId);

  @override
  Future<List<VirmanRequestItem>> siteVirmanRequests() =>
      _datasource.siteVirmanRequests();

  @override
  Future<void> decideVirman(int id, bool approve, {String? note}) =>
      _datasource.decideVirman(id, approve, note: note);

  @override
  Future<PaymentReassignmentPreview> previewPaymentReassignment({
    required String siteId,
    required String receipt,
    required String targetUnitId,
    required String targetPayerRole,
    required String targetPayerName,
    required String reason,
  }) => _datasource.previewPaymentReassignment(
    siteId: siteId,
    receipt: receipt,
    targetUnitId: targetUnitId,
    targetPayerRole: targetPayerRole,
    targetPayerName: targetPayerName,
    reason: reason,
  );

  @override
  Future<PaymentReassignment> requestPaymentReassignment({
    required String siteId,
    required String receipt,
    required String targetUnitId,
    required String targetPayerRole,
    required String targetPayerName,
    required String reason,
  }) => _datasource.requestPaymentReassignment(
    siteId: siteId,
    receipt: receipt,
    targetUnitId: targetUnitId,
    targetPayerRole: targetPayerRole,
    targetPayerName: targetPayerName,
    reason: reason,
  );

  @override
  Future<List<PaymentReassignment>> paymentReassignments() =>
      _datasource.paymentReassignments();

  @override
  Future<void> decidePaymentReassignment(
    String id, {
    required String siteId,
    required bool approve,
    String? note,
  }) => _datasource.decidePaymentReassignment(
    id,
    siteId: siteId,
    approve: approve,
    note: note,
  );

  @override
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
  }) => _datasource.createAdvanceExitSettlement(
    unitId,
    kind: kind,
    beneficiaryName: beneficiaryName,
    sourceDebtor: sourceDebtor,
    requestKey: requestKey,
    amount: amount,
    beneficiaryPersonId: beneficiaryPersonId,
    targetDebtor: targetDebtor,
    note: note,
  );

  @override
  Future<List<AdvanceExitSettlement>> advanceExitSettlements() =>
      _datasource.advanceExitSettlements();

  @override
  Future<void> decideAdvanceExitSettlement(
    int id, {
    required bool approve,
    String? paymentReference,
    String? note,
  }) => _datasource.decideAdvanceExitSettlement(
    id,
    approve: approve,
    paymentReference: paymentReference,
    note: note,
  );

  @override
  Future<DisputeItem> dispute(String unitId, String dueId, String reason) =>
      _datasource.dispute(unitId, dueId, reason);

  @override
  Future<SaleClearance> saleClearance(
    String unitId, {
    DateTime? effectiveDate,
  }) => _datasource.saleClearance(unitId, effectiveDate: effectiveDate);

  @override
  Future<List<int>> saleClearanceCsv(
    String unitId, {
    DateTime? effectiveDate,
  }) => _datasource.saleClearanceCsv(unitId, effectiveDate: effectiveDate);

  @override
  Future<List<SellerPaysOverrideItem>> sellerPaysOverrides() =>
      _datasource.sellerPaysOverrides();

  @override
  Future<void> decideSellerPaysOverride(
    int id, {
    required bool approve,
    String? note,
  }) => _datasource.decideSellerPaysOverride(id, approve: approve, note: note);

  @override
  Future<List<DisputeItem>> unitDisputes(String unitId) =>
      _datasource.unitDisputes(unitId);

  @override
  Future<List<DisputeItem>> siteDisputes() => _datasource.siteDisputes();

  @override
  Future<List<WaitingApproval>> waitingApprovals() =>
      _datasource.waitingApprovals();

  @override
  Future<void> resolveDispute(int id, bool accept, String note) =>
      _datasource.resolveDispute(id, accept, note);

  @override
  Future<CardPaymentIntent> payDesignated(
    String unitId,
    Decimal amount,
    List<String> dueIds, {
    bool saveCard = false,
    int installments = 1,
    bool paysTenantLiability = false,
  }) => _datasource.payDesignated(
    unitId,
    amount,
    dueIds,
    saveCard: saveCard,
    installments: installments,
    paysTenantLiability: paysTenantLiability,
  );

  @override
  Future<AutopayOverviewData> autopay(String unitId) =>
      _datasource.autopay(unitId);

  @override
  Future<void> createMandate(String unitId, int cardId, {Decimal? maxAmount}) =>
      _datasource.createMandate(unitId, cardId, maxAmount: maxAmount);

  @override
  Future<void> cancelMandate(String unitId, int mandateId) =>
      _datasource.cancelMandate(unitId, mandateId);

  @override
  Future<List<ExpenseItem>> expenses() => _datasource.expenses();

  @override
  Future<void> approveExpense(int id) => _datasource.approveExpense(id);

  @override
  Future<void> rejectExpense(int id, String reason) =>
      _datasource.rejectExpense(id, reason);

  @override
  Future<void> payExpense(int id, Decimal amount) =>
      _datasource.payExpense(id, amount);

  @override
  Future<TrialBalanceData> trialBalance() => _datasource.trialBalance();

  @override
  Future<List<int>> accountReportPdf(int year) =>
      _datasource.accountReportPdf(year);

  @override
  Future<List<CaseItem>> cases() => _datasource.cases();

  @override
  Future<CollectionsWorkspaceData> collectionsWorkspace({
    String? period,
    String? blockId,
    String? bucket,
  }) => _datasource.collectionsWorkspace(
    period: period,
    blockId: blockId,
    bucket: bucket,
  );

  @override
  Future<String> sendCollectionReminder(
    String unitId, {
    required String debtorType,
  }) => _datasource.sendCollectionReminder(unitId, debtorType: debtorType);

  @override
  Future<PaymentPromiseItem> recordPaymentPromise(
    String unitId,
    Decimal amount,
    DateTime promisedOn, {
    required String debtorType,
    String? note,
  }) => _datasource.recordPaymentPromise(
    unitId,
    amount,
    promisedOn,
    debtorType: debtorType,
    note: note,
  );

  @override
  Future<List<PaymentPlanApprover>> paymentPlanApprovers() =>
      _datasource.paymentPlanApprovers();

  @override
  Future<void> decidePaymentPlan(int id, bool approve, {String? note}) =>
      _datasource.decidePaymentPlan(id, approve, note: note);

  @override
  Future<void> createPaymentPlan(
    String unitId, {
    required String debtorType,
    required int installmentCount,
    required DateTime firstDueDate,
  }) => _datasource.createPaymentPlan(
    unitId,
    debtorType: debtorType,
    installmentCount: installmentCount,
    firstDueDate: firstDueDate,
  );

  @override
  Future<void> openCollectionCase(
    String unitId, {
    required String debtorType,
    String? note,
  }) => _datasource.openCollectionCase(
    unitId,
    debtorType: debtorType,
    note: note,
  );

  @override
  Future<void> advanceCase(int id, String toStatus, {String? lawyerName}) =>
      _datasource.advanceCase(id, toStatus, lawyerName: lawyerName);

  @override
  Future<List<int>> evidencePackPdf(int id) => _datasource.evidencePackPdf(id);

  @override
  Future<String> lawyerLink(int id) => _datasource.lawyerLink(id);

  @override
  Future<List<PlanItem>> plans() => _datasource.plans();

  @override
  Future<List<PlanItem>> unitPlans(String unitId) =>
      _datasource.unitPlans(unitId);

  @override
  Future<List<AdjustmentItem>> adjustments() => _datasource.adjustments();

  @override
  Future<void> decideAdjustment(int id, bool approve, {String? note}) =>
      _datasource.decideAdjustment(id, approve, note: note);

  @override
  Future<Map<String, dynamic>> runDunning({bool preview = false}) =>
      _datasource.runDunning(preview: preview);

  @override
  Future<List<DecisionItem>> decisions() => _datasource.decisions();

  @override
  Future<CollectionAnalyticsData> analytics() => _datasource.analytics();
}
