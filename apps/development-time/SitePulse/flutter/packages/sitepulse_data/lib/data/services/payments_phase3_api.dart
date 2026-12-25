// SPEC-009 backend calls. The backend pins the site to the caller's token.
import 'package:decimal/decimal.dart';

import 'package:sitepulse_data/logging/app_logger.dart';

import '../../data/datasources/payments_phase3_remote_datasource.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

export 'package:sitepulse_domain/domain/errors/app_exception.dart'
    show ApiFailure;

/// Legacy static adapter forwarding to [PaymentsPhase3RemoteDatasource].
class PaymentsPhase3Api {
  PaymentsPhase3Api._();

  static PaymentsPhase3RemoteDatasource get _ds =>
      PaymentsPhase3RemoteDatasource();

  static Future<void> closeBillingPeriod(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  }) => _ds.closeBillingPeriod(
    periodId,
    acceptedWarnings: acceptedWarnings,
    changeNote: changeNote,
  );

  static Future<void> closeBillingPeriodsThrough(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  }) => _ds.closeBillingPeriodsThrough(
    periodId,
    acceptedWarnings: acceptedWarnings,
    changeNote: changeNote,
  );

  static Future<CloseEvaluation> billingPeriodCloseChecks(String periodId) =>
      _ds.billingPeriodCloseChecks(periodId);

  static Future<CloseEvaluation> billingYearCloseChecks(int fiscalYear) =>
      _ds.billingYearCloseChecks(fiscalYear);

  static Future<SiteModeStatus> siteMode() => _ds.siteMode();

  static Future<SiteModeStatus> updateSiteMode({required bool simple}) =>
      _ds.updateSiteMode(simple: simple);

  static Future<BillingPeriodClosePolicy> billingPeriodClosePolicy() =>
      _ds.billingPeriodClosePolicy();

  static Future<BillingPeriodClosePolicy> updateBillingPeriodClosePolicy(
    BillingPeriodClosePolicy policy,
  ) => _ds.updateBillingPeriodClosePolicy(policy);

  static Future<DuesPeriodSummary> billingPeriodSummary(String periodId) =>
      _ds.billingPeriodSummary(periodId);

  /// Like [billingPeriodSummary] but logs the failure and returns `null`.
  static Future<DuesPeriodSummary?> billingPeriodSummaryOrNull(
    String periodId,
  ) async {
    try {
      return await billingPeriodSummary(periodId);
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Billing period summary request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Live collection figures of a period, or `null` when they cannot be loaded.
  ///
  /// Screens asking for the same period while a request is running share it, so
  /// switching tabs does not repeat a fetch that is already on the way (#1563).
  static Future<DuesPeriodCollection?> billingPeriodCollectionOrNull(
    String periodId,
  ) {
    final running = _collectionRequests[periodId];
    if (running != null) return running;
    late final Future<DuesPeriodCollection?> request;
    request = _loadCollection(periodId).whenComplete(() {
      // Not ours once the figures were forgotten and asked for again.
      if (identical(_collectionRequests[periodId], request)) {
        _collectionRequests.remove(periodId)?.ignore();
      }
    });
    return _collectionRequests[periodId] = request;
  }

  static final Map<String, Future<DuesPeriodCollection?>> _collectionRequests =
      {};

  /// Call when a payment changed the figures: the next read asks the server
  /// again instead of joining a request that started before the change.
  static void forgetCollectionRequests() => _collectionRequests.clear();

  static Future<DuesPeriodCollection?> _loadCollection(String periodId) async {
    try {
      return await _ds.billingPeriodCollection(periodId);
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Billing period collection request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  static Future<Map<String, dynamic>> requestBillingPeriodReopen(
    String periodId,
    String reason,
  ) => _ds.requestBillingPeriodReopen(periodId, reason);

  static Future<PrivacyStatus> privacyStatus() => _ds.privacyStatus();

  static Future<PrivacyStatus> acknowledgePrivacy() => _ds.acknowledgePrivacy();

  static Future<PrivacyStatus> setConsent(String channel, bool granted) =>
      _ds.setConsent(channel, granted);

  static Future<void> publishPrivacyNotice(String title, String body) =>
      _ds.publishPrivacyNotice(title, body);

  static Future<List<AccessLogItem>> accessLog() => _ds.accessLog();

  static Future<Map<String, dynamic>> debtorExport() => _ds.debtorExport();

  static Future<VirmanRequestItem> requestVirman(
    String unitId,
    Decimal amount, {
    String? note,
  }) => _ds.requestVirman(unitId, amount, note: note);

  static Future<List<VirmanRequestItem>> unitVirmanRequests(String unitId) =>
      _ds.unitVirmanRequests(unitId);

  static Future<List<VirmanRequestItem>> siteVirmanRequests() =>
      _ds.siteVirmanRequests();

  static Future<void> decideVirman(int id, bool approve, {String? note}) =>
      _ds.decideVirman(id, approve, note: note);

  static Future<AdvanceExitSettlement> createAdvanceExitSettlement(
    String unitId, {
    required String kind,
    required String beneficiaryName,
    required String sourceDebtor,
    required String requestKey,
    required Decimal amount,
    String? beneficiaryPersonId,
    String? targetDebtor,
    String? note,
  }) => _ds.createAdvanceExitSettlement(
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

  static Future<List<AdvanceExitSettlement>> advanceExitSettlements() =>
      _ds.advanceExitSettlements();

  static Future<void> decideAdvanceExitSettlement(
    int id, {
    required bool approve,
    String? paymentReference,
    String? note,
  }) => _ds.decideAdvanceExitSettlement(
    id,
    approve: approve,
    paymentReference: paymentReference,
    note: note,
  );

  static Future<DisputeItem> dispute(
    String unitId,
    String dueId,
    String reason,
  ) => _ds.dispute(unitId, dueId, reason);

  static Future<SaleClearance> saleClearance(
    String unitId, {
    DateTime? effectiveDate,
  }) => _ds.saleClearance(unitId, effectiveDate: effectiveDate);

  static Future<List<int>> saleClearanceCsv(
    String unitId, {
    DateTime? effectiveDate,
  }) => _ds.saleClearanceCsv(unitId, effectiveDate: effectiveDate);

  static Future<List<SellerPaysOverrideItem>> sellerPaysOverrides() =>
      _ds.sellerPaysOverrides();

  static Future<void> decideSellerPaysOverride(
    int id, {
    required bool approve,
    String? note,
  }) => _ds.decideSellerPaysOverride(id, approve: approve, note: note);

  static Future<List<DisputeItem>> unitDisputes(String unitId) =>
      _ds.unitDisputes(unitId);

  static Future<List<DisputeItem>> siteDisputes() => _ds.siteDisputes();

  static Future<void> resolveDispute(int id, bool accept, String note) =>
      _ds.resolveDispute(id, accept, note);

  static Future<CardPaymentIntent> payDesignated(
    String unitId,
    Decimal amount,
    List<String> dueIds, {
    bool saveCard = false,
    int installments = 1,
    bool paysTenantLiability = false,
  }) => _ds.payDesignated(
    unitId,
    amount,
    dueIds,
    saveCard: saveCard,
    installments: installments,
    paysTenantLiability: paysTenantLiability,
  );

  static Future<AutopayOverviewData> autopay(String unitId) =>
      _ds.autopay(unitId);

  static Future<void> createMandate(
    String unitId,
    int cardId, {
    Decimal? maxAmount,
  }) => _ds.createMandate(unitId, cardId, maxAmount: maxAmount);

  static Future<void> cancelMandate(String unitId, int mandateId) =>
      _ds.cancelMandate(unitId, mandateId);

  static Future<List<ExpenseItem>> expenses() => _ds.expenses();

  static Future<void> approveExpense(int id) => _ds.approveExpense(id);

  static Future<void> rejectExpense(int id, String reason) =>
      _ds.rejectExpense(id, reason);

  static Future<void> payExpense(int id, Decimal amount) =>
      _ds.payExpense(id, amount);

  static Future<TrialBalanceData> trialBalance() => _ds.trialBalance();

  static Future<List<int>> accountReportPdf(int year) =>
      _ds.accountReportPdf(year);

  static Future<List<CaseItem>> cases() => _ds.cases();

  static Future<void> advanceCase(
    int id,
    String toStatus, {
    String? lawyerName,
  }) => _ds.advanceCase(id, toStatus, lawyerName: lawyerName);

  static Future<List<int>> evidencePackPdf(int id) => _ds.evidencePackPdf(id);

  static Future<String> lawyerLink(int id) => _ds.lawyerLink(id);

  static Future<List<PlanItem>> plans() => _ds.plans();

  static Future<List<PlanItem>> unitPlans(String unitId) =>
      _ds.unitPlans(unitId);

  static Future<List<AdjustmentItem>> adjustments() => _ds.adjustments();

  static Future<void> decideAdjustment(int id, bool approve, {String? note}) =>
      _ds.decideAdjustment(id, approve, note: note);

  static Future<Map<String, dynamic>> runDunning({bool preview = false}) =>
      _ds.runDunning(preview: preview);

  static Future<List<DecisionItem>> decisions() => _ds.decisions();

  static Future<CollectionAnalyticsData> analytics() => _ds.analytics();
}
