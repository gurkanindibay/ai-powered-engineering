import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/models/payment_reassignment_models.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';

/// Repository contract for SPEC-009 finance desk, resident self-service,
/// sale clearance, advance exit settlements, collections, and KVKK actions.
abstract interface class PaymentsPhase3Repository {
  Future<List<FinanceVendor>> vendors();

  Future<void> createVendor(
    String name,
    String taxId, {
    String? iban,
    String? email,
    String? phone,
  });

  Future<void> createExpense(ExpenseDraft draft);

  Future<Decimal> expenseApprovalLimit();

  Future<void> setExpenseApprovalLimit(Decimal limit);

  Future<List<FinanceAccount>> financeAccounts();

  Future<List<FinanceJournalEntry>> journalEntries({
    DateTime? from,
    DateTime? to,
  });

  Future<void> createJournalEntry(JournalDraft draft);

  Future<FinanceBudgetReport> financeBudgetReport(int year);

  Future<FinanceReserveReport> financeReserveReport(int year);

  Future<FinanceDunningPolicy> dunningPolicy();

  Future<void> setDunningPolicy(FinanceDunningPolicy policy);

  Future<List<FinanceDunningAction>> dunningActions();

  Future<List<int>> noticeLetterPdf(String dueId);

  Future<FinanceRetentionReview> retentionReview();

  Future<void> setRetentionMonths(String category, int months);

  Future<FinanceRetentionReview> purgeRetention();

  Future<void> requestAdjustment(
    String dueId,
    AdjustmentKind kind,
    String reason, {
    Decimal? amount,
  });

  Future<List<PeriodSnapshot>> billingPeriodSnapshots(String periodId);

  Future<DuesPeriodCollection> billingPeriodCollection(String periodId);

  /// The closing pack PDF for one closing record of the month.
  Future<List<int>> closingPackPdf(String periodId, int? version);

  /// [changeNote] is the "what changed" note a reopened month must carry.
  Future<void> closeBillingPeriod(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  });

  Future<void> closeBillingPeriodsThrough(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  });

  Future<CloseEvaluation> billingPeriodCloseChecks(String periodId);

  Future<CloseEvaluation> billingYearCloseChecks(int fiscalYear);

  Future<SiteModeStatus> siteMode();

  Future<SiteModeStatus> updateSiteMode({required bool simple});

  Future<BillingPeriodClosePolicy> billingPeriodClosePolicy();

  Future<BillingPeriodClosePolicy> updateBillingPeriodClosePolicy(
    BillingPeriodClosePolicy policy,
  );

  Future<Map<String, dynamic>> requestBillingPeriodReopen(
    String periodId,
    String reason,
  );

  /// One request for the month and every later closed month (RO-1, RC-7).
  Future<Map<String, dynamic>> requestBillingPeriodReopenWithLaterMonths(
    String periodId,
    String reason,
  );

  /// Units whose sent statements a reopen could change (RO-7).
  Future<ReopenImpact> reopenImpact(
    String periodId, {
    bool includeLaterMonths = false,
  });

  /// Reopen requests of the site, optionally filtered by [status].
  Future<List<PeriodReopenRequest>> periodReopenRequests({String? status});

  Future<void> decideBillingPeriodReopen(
    String requestId,
    bool approve, {
    String? note,
  });
  Future<void> withdrawBillingPeriodReopen(String requestId);

  Future<PrivacyStatus> privacyStatus();

  Future<PrivacyStatus> acknowledgePrivacy();

  Future<PrivacyStatus> setConsent(String channel, bool granted);

  Future<void> publishPrivacyNotice(String title, String body);

  Future<List<AccessLogItem>> accessLog();

  Future<Map<String, dynamic>> debtorExport();

  Future<VirmanRequestItem> requestVirman(
    String unitId,
    Decimal amount, {
    String? note,
  });

  Future<List<VirmanRequestItem>> unitVirmanRequests(String unitId);

  Future<List<VirmanRequestItem>> siteVirmanRequests();

  Future<void> decideVirman(int id, bool approve, {String? note});

  Future<PaymentReassignment> requestPaymentReassignment({
    required String siteId,
    required String receipt,
    required String targetUnitId,
    required String targetPayerRole,
    required String targetPayerName,
    required String reason,
  });

  Future<List<PaymentReassignment>> paymentReassignments();

  Future<void> decidePaymentReassignment(
    String id, {
    required String siteId,
    required bool approve,
    String? note,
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

  Future<List<AdvanceExitSettlement>> advanceExitSettlements();

  Future<void> decideAdvanceExitSettlement(
    int id, {
    required bool approve,
    String? paymentReference,
    String? note,
  });

  Future<DisputeItem> dispute(String unitId, String dueId, String reason);

  Future<SaleClearance> saleClearance(String unitId, {DateTime? effectiveDate});

  Future<List<int>> saleClearanceCsv(String unitId, {DateTime? effectiveDate});

  Future<List<SellerPaysOverrideItem>> sellerPaysOverrides();

  Future<void> decideSellerPaysOverride(
    int id, {
    required bool approve,
    String? note,
  });

  Future<List<DisputeItem>> unitDisputes(String unitId);

  Future<List<DisputeItem>> siteDisputes();

  /// Requests the signed-in user can decide, counted per queue.
  Future<List<WaitingApproval>> waitingApprovals();

  Future<void> resolveDispute(int id, bool accept, String note);

  Future<CardPaymentIntent> payDesignated(
    String unitId,
    Decimal amount,
    List<String> dueIds, {
    bool saveCard = false,
    int installments = 1,
    bool paysTenantLiability = false,
  });

  Future<AutopayOverviewData> autopay(String unitId);

  Future<void> createMandate(String unitId, int cardId, {Decimal? maxAmount});

  Future<void> cancelMandate(String unitId, int mandateId);

  Future<List<ExpenseItem>> expenses();

  Future<void> approveExpense(int id);

  Future<void> rejectExpense(int id, String reason);

  Future<void> payExpense(int id, Decimal amount);

  Future<TrialBalanceData> trialBalance();

  Future<List<int>> accountReportPdf(int year);

  Future<List<CaseItem>> cases();

  /// Debtors by debt age; every filter is optional.
  Future<CollectionsWorkspaceData> collectionsWorkspace({
    String? period,
    String? blockId,
    String? bucket,
  });

  /// Sends a debt reminder now and returns the delivery status (`SENT`, `BLOCKED`, ...).
  /// `ALREADY_SENT` means one went out earlier today and nothing new was sent.
  Future<String> sendCollectionReminder(
    String unitId, {
    required String debtorType,
  });

  Future<PaymentPromiseItem> recordPaymentPromise(
    String unitId,
    Decimal amount,
    DateTime promisedOn, {
    required String debtorType,
    String? note,
  });

  Future<List<PaymentPlanApprover>> paymentPlanApprovers();

  /// Approves or rejects a pending payment plan as the second person.
  Future<void> decidePaymentPlan(int id, bool approve, {String? note});

  Future<void> createPaymentPlan(
    String unitId, {
    required String debtorType,
    required int installmentCount,
    required DateTime firstDueDate,
  });

  Future<void> openCollectionCase(
    String unitId, {
    required String debtorType,
    String? note,
  });

  Future<void> advanceCase(int id, String toStatus, {String? lawyerName});

  Future<List<int>> evidencePackPdf(int id);

  Future<String> lawyerLink(int id);

  Future<List<PlanItem>> plans();

  Future<List<PlanItem>> unitPlans(String unitId);

  Future<List<AdjustmentItem>> adjustments();

  Future<void> decideAdjustment(int id, bool approve, {String? note});

  Future<Map<String, dynamic>> runDunning({bool preview = false});

  Future<List<DecisionItem>> decisions();

  Future<CollectionAnalyticsData> analytics();
}

/// Read-only allocation preview for a proposed reassignment.
abstract interface class PaymentReassignmentPreviewRepository {
  Future<PaymentReassignmentPreview> previewPaymentReassignment({
    required String siteId,
    required String receipt,
    required String targetUnitId,
    required String targetPayerRole,
    required String targetPayerName,
    required String reason,
  });
}
