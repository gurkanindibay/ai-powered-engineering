// SPEC-009 models (payments phase 3): KVKK, resident requests, autopay,
// expenses and the ledger, collections, payment plans and adjustments,
// assembly decisions, heat-share and analytics. Money is always Decimal.
import 'package:decimal/decimal.dart';

import '../formatting/json_decimal.dart';
import 'collections_labels.dart';
import 'payments_detail_models.dart';

export 'payments_detail_models.dart';

part 'payments_phase3_analytics_models.dart';
part 'payments_phase3_seller_pays_models.dart';

String _s(Map<String, dynamic> j, String k) => j[k]?.toString() ?? '';
String? _so(Map<String, dynamic> j, String k) => j[k]?.toString();
int _i(Map<String, dynamic> j, String k) => (j[k] as num?)?.toInt() ?? 0;
DateTime? _d(Map<String, dynamic> j, String k) => j[k] == null ? null : DateTime.tryParse(j[k].toString());
List<Map<String, dynamic>> _list(Object? v) =>
    (v as List<dynamic>? ?? const []).map((e) => e as Map<String, dynamic>).toList();

class ConsentState {
  final String channel;
  final bool granted;
  const ConsentState(this.channel, this.granted);
  factory ConsentState.fromJson(Map<String, dynamic> j) => ConsentState(_s(j, 'channel'), j['granted'] == true);
}

class PrivacyStatus {
  final String? noticeTitle;
  final String? noticeBody;
  final int? noticeVersion;
  final bool acknowledged;
  final List<ConsentState> consents;

  const PrivacyStatus({this.noticeTitle, this.noticeBody, this.noticeVersion, required this.acknowledged, required this.consents});

  factory PrivacyStatus.fromJson(Map<String, dynamic> j) {
    final n = j['current_notice'] as Map<String, dynamic>?;
    return PrivacyStatus(
      noticeTitle: n == null ? null : _s(n, 'title'),
      noticeBody: n == null ? null : _s(n, 'body'),
      noticeVersion: n == null ? null : _i(n, 'version'),
      acknowledged: j['acknowledged'] == true,
      consents: _list(j['consents']).map(ConsentState.fromJson).toList(),
    );
  }
}

class VirmanRequestItem {
  final int id;
  final String unitId;
  final String sourceDebtor;
  final String targetDebtor;
  final Decimal amount;
  final String status;
  final String? note;
  final String? receiptNumber;
  final String unitLabel;
  final String? requesterName;

  /// Why the management refused (or what it noted on) the request.
  final String? decisionNote;

  const VirmanRequestItem({required this.id, required this.unitId, required this.sourceDebtor, required this.targetDebtor, required this.amount, required this.status, this.note, this.receiptNumber, this.unitLabel = '', this.requesterName, this.decisionNote});

  factory VirmanRequestItem.fromJson(Map<String, dynamic> j) => VirmanRequestItem(
        id: _i(j, 'id'),
        unitId: _s(j, 'unit_id'),
        sourceDebtor: _s(j, 'source_debtor'),
        targetDebtor: _s(j, 'target_debtor'),
        amount: readDecimal(j, 'amount'),
        status: _s(j, 'status'),
        note: _so(j, 'note'),
        receiptNumber: _so(j, 'receipt_number'),
        unitLabel: _s(j, 'unit_label'),
        requesterName: _so(j, 'requester_name'),
        decisionNote: _so(j, 'decision_note'),
      );
}

/// A requested payout or transfer of an exiting debtor's advance balance.
class AdvanceExitSettlement {
  final int id;
  final String siteId;
  final String unitId;
  final String kind;
  final String beneficiaryName;
  final String? beneficiaryPersonId;
  final String sourceDebtor;
  final String? targetDebtor;
  final Decimal amount;
  final String? note;
  final String requestedBy;
  final String status;
  final String? decidedBy;
  final DateTime? decidedAt;
  final String? decisionNote;
  final String? paymentReference;
  final DateTime? createdAt;

  const AdvanceExitSettlement({
    required this.id,
    required this.siteId,
    required this.unitId,
    required this.kind,
    required this.beneficiaryName,
    this.beneficiaryPersonId,
    required this.sourceDebtor,
    this.targetDebtor,
    required this.amount,
    this.note,
    required this.requestedBy,
    required this.status,
    this.decidedBy,
    this.decidedAt,
    this.decisionNote,
    this.paymentReference,
    this.createdAt,
  });

  factory AdvanceExitSettlement.fromJson(Map<String, dynamic> j) =>
      AdvanceExitSettlement(
        id: _i(j, 'id'),
        siteId: _s(j, 'site_id'),
        unitId: _s(j, 'unit_id'),
        kind: _s(j, 'kind'),
        beneficiaryName: _s(j, 'beneficiary_name'),
        beneficiaryPersonId: _so(j, 'beneficiary_person_id'),
        sourceDebtor: _s(j, 'source_debtor'),
        targetDebtor: _so(j, 'target_debtor'),
        amount: readDecimal(j, 'amount'),
        note: _so(j, 'note'),
        requestedBy: _s(j, 'requested_by'),
        status: _s(j, 'status'),
        decidedBy: _so(j, 'decided_by'),
        decidedAt: _d(j, 'decided_at'),
        decisionNote: _so(j, 'decision_note'),
        paymentReference: _so(j, 'payment_reference'),
        createdAt: _d(j, 'created_at'),
      );
}


class DisputeItem {
  final int id;
  final String unitId;
  final String dueId;
  final String reason;
  final String status;
  final String? resolutionNote;

  const DisputeItem({required this.id, required this.unitId, required this.dueId, required this.reason, required this.status, this.resolutionNote});

  factory DisputeItem.fromJson(Map<String, dynamic> j) => DisputeItem(
        id: _i(j, 'id'),
        unitId: _s(j, 'unit_id'),
        dueId: _s(j, 'due_id'),
        reason: _s(j, 'reason'),
        status: _s(j, 'status'),
        resolutionNote: _so(j, 'resolution_note'),
      );
}

class SavedCard {
  final int id;
  final String brand;
  final String last4;
  final int expMonth;
  final int expYear;
  final String status;
  const SavedCard({required this.id, required this.brand, required this.last4, required this.expMonth, required this.expYear, required this.status});
  factory SavedCard.fromJson(Map<String, dynamic> j) => SavedCard(
        id: _i(j, 'id'),
        brand: _s(j, 'brand'),
        last4: _s(j, 'last4'),
        expMonth: _i(j, 'exp_month'),
        expYear: _i(j, 'exp_year'),
        status: _s(j, 'status'),
      );
}

class AutopayMandateItem {
  final int id;
  final int paymentMethodId;
  final String debtorType;
  final String status;
  final Decimal? maxAmount;
  final String? suspendedReason;
  const AutopayMandateItem({required this.id, required this.paymentMethodId, required this.debtorType, required this.status, this.maxAmount, this.suspendedReason});
  factory AutopayMandateItem.fromJson(Map<String, dynamic> j) => AutopayMandateItem(
        id: _i(j, 'id'),
        paymentMethodId: _i(j, 'payment_method_id'),
        debtorType: _s(j, 'debtor_type'),
        status: _s(j, 'status'),
        maxAmount: readDecimalOrNull(j, 'max_amount'),
        suspendedReason: _so(j, 'suspended_reason'),
      );
}

class AutopayOverviewData {
  final List<SavedCard> cards;
  final List<AutopayMandateItem> mandates;
  const AutopayOverviewData(this.cards, this.mandates);
  factory AutopayOverviewData.fromJson(Map<String, dynamic> j) => AutopayOverviewData(
        _list(j['payment_methods']).map(SavedCard.fromJson).toList(),
        _list(j['mandates']).map(AutopayMandateItem.fromJson).toList(),
      );
}

class ExpenseItem {
  final int id;
  final String vendorName;
  final String invoiceNumber;
  final DateTime? invoiceDate;
  final String category;
  final Decimal total;
  final Decimal open;
  final String status;
  final bool needsAuditor;
  final bool auditorMayApprove;
  /// Whether the signed-in user may sign it now (the server enforces it).
  final bool mayApprove;
  final bool needsManager;
  final List<ExpenseSignatureItem> signatures;
  final String? rejectionReason;
  final String? rejectedByName;
  final DateTime? rejectedAt;
  const ExpenseItem({this.mayApprove = true, this.needsManager = false, this.signatures = const [], this.rejectionReason, this.rejectedByName, this.rejectedAt, required this.id, required this.vendorName, required this.invoiceNumber, this.invoiceDate, required this.category, required this.total, required this.open, required this.status, required this.needsAuditor, this.auditorMayApprove = false});
  factory ExpenseItem.fromJson(Map<String, dynamic> j) => ExpenseItem(
        id: _i(j, 'id'),
        vendorName: _s(j, 'vendor_name'),
        invoiceNumber: _s(j, 'invoice_number'),
        invoiceDate: _d(j, 'invoice_date'),
        category: _s(j, 'category'),
        total: readDecimal(j, 'total_amount'),
        open: readDecimal(j, 'open_amount'),
        status: _s(j, 'status'),
        needsAuditor: j['needs_auditor'] == true,
        auditorMayApprove: j['auditor_may_approve'] == true,
        mayApprove: j['may_approve'] != false,
        needsManager: j['needs_manager'] == true,
        signatures: [
          for (final s in (j['signatures'] as List<dynamic>? ?? const []))
            ExpenseSignatureItem.fromJson(s as Map<String, dynamic>),
        ],
        rejectionReason: j['rejection_reason']?.toString(),
        rejectedByName: j['rejected_by_name']?.toString(),
        rejectedAt: _d(j, 'rejected_at'),
      );
}

class TrialBalanceRow {
  final String code;
  final String name;
  final Decimal debit;
  final Decimal credit;
  final Decimal balance;
  const TrialBalanceRow(this.code, this.name, this.debit, this.credit, this.balance);
  factory TrialBalanceRow.fromJson(Map<String, dynamic> j) => TrialBalanceRow(
        _s(j, 'account_code'),
        _s(j, 'account_name'),
        readDecimal(j, 'debit'),
        readDecimal(j, 'credit'),
        readDecimal(j, 'balance'),
      );
}

class TrialBalanceData {
  final List<TrialBalanceRow> rows;
  final Decimal totalDebit;
  final Decimal totalCredit;
  final bool balanced;
  const TrialBalanceData(this.rows, this.totalDebit, this.totalCredit, this.balanced);
  factory TrialBalanceData.fromJson(Map<String, dynamic> j) => TrialBalanceData(
        _list(j['rows']).map(TrialBalanceRow.fromJson).toList(),
        readDecimal(j, 'total_debit'),
        readDecimal(j, 'total_credit'),
        j['balanced'] == true,
      );
}

class CaseItem {
  final int id;
  final String unitLabel;
  final String debtorType;
  final String status;
  final Decimal outstanding;
  final bool evidenceReady;
  final bool kmk25;
  final int limitationWarnings;
  final String? lawyerName;
  const CaseItem({required this.id, required this.unitLabel, required this.debtorType, required this.status, required this.outstanding, required this.evidenceReady, required this.kmk25, required this.limitationWarnings, this.lawyerName});
  factory CaseItem.fromJson(Map<String, dynamic> j) => CaseItem(
        id: _i(j, 'id'),
        unitLabel: _s(j, 'unit_label'),
        debtorType: _s(j, 'debtor_type'),
        status: _s(j, 'status'),
        outstanding: readDecimal(j, 'outstanding'),
        evidenceReady: j['evidence_ready'] == true,
        kmk25: j['kmk25_threshold_reached'] == true,
        limitationWarnings: (j['limitation_warnings'] as List<dynamic>? ?? const []).length,
        lawyerName: _so(j, 'lawyer_name'),
      );

  /// The next forward step of the case workflow, or null when closed.
  String? get nextStatus => const {
        'REMINDED': 'NOTICE_SENT',
        'NOTICE_SENT': 'MEDIATION',
        'MEDIATION': 'LAWYER_ASSIGNED',
        'LAWYER_ASSIGNED': 'ICRA_FILED',
        'ICRA_FILED': 'COLLECTED',
      }[status];

  String get statusLabel => labelForStatus(status);
  String? get nextStatusLabel => nextStatus == null ? null : labelForNextStatus(nextStatus!);
  static String labelForStatus(String status) => CollectionStatusLabels.caseStatus(status);
  static String labelForNextStatus(String nextStatus) => CollectionStatusLabels.caseNextStatus(nextStatus);
}

class PlanInstallmentItem {
  final int seq;
  final DateTime? dueDate;
  final Decimal amount;
  final Decimal covered;
  final String status;
  const PlanInstallmentItem(this.seq, this.dueDate, this.amount, this.covered, this.status);
  factory PlanInstallmentItem.fromJson(Map<String, dynamic> j) =>
      PlanInstallmentItem(_i(j, 'seq'), _d(j, 'due_date'), readDecimal(j, 'amount'), readDecimal(j, 'covered'), _s(j, 'status'));

  String get statusLabel => labelForStatus(status);
  static String labelForStatus(String status) => CollectionStatusLabels.installmentStatus(status);
}

class PlanItem {
  final int id;
  final String unitLabel, debtorType, status;
  final Decimal total, paid;
  final Decimal? requiredToDate;
  final DateTime? openedOn, closedOn;
  final String? createdBy, approvedBy, note;
  final int graceDays;
  final bool waivePenaltyOnCompletion;
  final List<PlanInstallmentItem> installments;

  /// The signed-in person may approve or reject this pending request.
  final bool canDecide;
  final String? decisionNote;
  const PlanItem({this.canDecide = false, this.decisionNote, required this.id, required this.unitLabel, this.debtorType = '', required this.status, required this.total, required this.paid, this.requiredToDate, this.openedOn, this.closedOn, this.createdBy, this.approvedBy, this.graceDays = 0, this.waivePenaltyOnCompletion = false, this.note, required this.installments});
  factory PlanItem.fromJson(Map<String, dynamic> j) => PlanItem(
        id: _i(j, 'id'),
        unitLabel: _s(j, 'unit_label'),
        debtorType: _s(j, 'debtor_type'),
        status: _s(j, 'status'),
        total: readDecimal(j, 'total_amount'),
        paid: readDecimal(j, 'paid'),
        requiredToDate: j['required_to_date'] == null ? null : readDecimal(j, 'required_to_date'),
        openedOn: _d(j, 'opened_on'),
        closedOn: _d(j, 'closed_on'),
        createdBy: _so(j, 'created_by'),
        approvedBy: _so(j, 'approved_by'),
        graceDays: _i(j, 'grace_days'),
        waivePenaltyOnCompletion: j['waive_penalty_on_completion'] == true,
        note: _so(j, 'note'),
        installments: _list(j['installments']).map(PlanInstallmentItem.fromJson).toList(),
        canDecide: j['can_decide'] == true,
        decisionNote: _so(j, 'decision_note'),
      );

  String get statusLabel => labelForStatus(status);
  static String labelForStatus(String status) => CollectionStatusLabels.planStatus(status);
}

class AdjustmentItem {
  final int id;
  final String dueId;
  final String kind;
  final Decimal amount;
  final String reason;
  final String status;
  final String requestedBy;
  final String unitLabel;
  final String debtorName;
  final String period;
  final String expenseType;

  /// Outstanding debt before and after approval; only while pending.
  final Decimal? debtBefore;
  final Decimal? debtAfter;

  /// False on the caller's own request unless the sole-manager exception applies.
  final bool callerCanApprove;
  final String? decidedBy;
  final DateTime? decidedAt;
  final String? decisionNote;
  const AdjustmentItem({required this.id, required this.dueId, required this.kind, required this.amount, required this.reason, required this.status, required this.requestedBy, this.unitLabel = '', this.debtorName = '', this.period = '', this.expenseType = '', this.debtBefore, this.debtAfter, this.callerCanApprove = true, this.decidedBy, this.decidedAt, this.decisionNote});
  factory AdjustmentItem.fromJson(Map<String, dynamic> j) => AdjustmentItem(
        id: _i(j, 'id'),
        dueId: _s(j, 'due_id'),
        kind: _s(j, 'kind'),
        amount: readDecimal(j, 'amount'),
        reason: _s(j, 'reason'),
        status: _s(j, 'status'),
        requestedBy: _s(j, 'requested_by'),
        unitLabel: _s(j, 'unit_label'),
        debtorName: _s(j, 'debtor_name'),
        period: _s(j, 'period'),
        expenseType: _s(j, 'expense_type'),
        debtBefore: readDecimalOrNull(j, 'debt_before'),
        debtAfter: readDecimalOrNull(j, 'debt_after'),
        callerCanApprove: j['caller_can_approve'] != false,
        decidedBy: j['decided_by']?.toString(),
        decidedAt: _d(j, 'decided_at'),
        decisionNote: j['decision_note']?.toString(),
      );
}

class DecisionItem {
  final int number;
  final DateTime? decidedOn;
  final String title;
  final String outcome;
  final int yes;
  final int no;
  final String text;
  final String rule;
  final String? attachmentRef;
  final int? fiscalYear;
  final DecisionMeeting? meeting;
  const DecisionItem({required this.number, this.decidedOn, required this.title, required this.outcome, required this.yes, required this.no, this.text = '', this.rule = '', this.attachmentRef, this.fiscalYear, this.meeting});

  /// Recorded from the paper book: no vote was held in the app.
  bool get recordedWithoutVoting => rule == 'RECORDED';
  factory DecisionItem.fromJson(Map<String, dynamic> j) => DecisionItem(
        number: _i(j, 'decision_number'),
        decidedOn: _d(j, 'decided_on'),
        title: _s(j, 'title'),
        outcome: _s(j, 'outcome'),
        yes: _i(j, 'yes_count'),
        no: _i(j, 'no_count'),
        text: _s(j, 'text'),
        rule: _s(j, 'rule'),
        attachmentRef: j['attachment_ref']?.toString(),
        fiscalYear: j['fiscal_year'] as int?,
        meeting: j['meeting'] == null
            ? null
            : DecisionMeeting.fromJson(j['meeting'] as Map<String, dynamic>),
      );
}

class AccessLogItem {
  final DateTime? at;
  final String actor;
  final String action;
  final String resource;
  const AccessLogItem(this.at, this.actor, this.action, this.resource);
  factory AccessLogItem.fromJson(Map<String, dynamic> j) =>
      AccessLogItem(_d(j, 'occurred_at'), _s(j, 'actor'), _s(j, 'action'), _s(j, 'resource'));
}

// ---- STORY-08-05: sale clearance and seller-pays override --------------------

/// One open liability of the seller: principal and late fee apart.
class ClearanceDebtItem {
  final String dueId;
  final String period;
  final String? periodStatus;
  final String expenseType;
  final DateTime? dueDate;
  final Decimal principal;
  final Decimal fee;
  final Decimal total;

  const ClearanceDebtItem({
    required this.dueId,
    required this.period,
    this.periodStatus,
    required this.expenseType,
    this.dueDate,
    required this.principal,
    required this.fee,
    required this.total,
  });

  factory ClearanceDebtItem.fromJson(Map<String, dynamic> j) => ClearanceDebtItem(
        dueId: _s(j, 'due_id'),
        period: _s(j, 'period'),
        periodStatus: j['period_status']?.toString(),
        expenseType: _s(j, 'expense_type'),
        dueDate: _d(j, 'due_date'),
        principal: readDecimal(j, 'principal'),
        fee: readDecimal(j, 'fee'),
        total: readDecimal(j, 'total'),
      );
}

/// A capital installment of the unit that is not accrued yet.
class ClearanceInstallment {
  final String projectTitle;
  final int installmentNumber;
  final int totalInstallments;
  final DateTime? dueDate;
  final Decimal amount;

  const ClearanceInstallment({
    required this.projectTitle,
    required this.installmentNumber,
    required this.totalInstallments,
    this.dueDate,
    required this.amount,
  });

  factory ClearanceInstallment.fromJson(Map<String, dynamic> j) => ClearanceInstallment(
        projectTitle: _s(j, 'project_title'),
        installmentNumber: _i(j, 'installment_number'),
        totalInstallments: _i(j, 'total_installments'),
        dueDate: _d(j, 'due_date'),
        amount: readDecimal(j, 'amount'),
      );
}

/// What stays with the seller and what goes to the buyer when the unit is sold.
class SaleClearance {
  final String unitLabel;
  final String? sellerName;
  final Decimal openDebtPrincipal;
  final Decimal openDebtFee;
  final Decimal openDebtTotal;
  final List<ClearanceDebtItem> debts;
  final Decimal advance;
  final List<ClearanceInstallment> upcomingInstallments;
  final Decimal upcomingInstallmentsTotal;
  final SellerPaysOverrideItem? overrideRequest;
  final String notice;

  const SaleClearance({
    required this.unitLabel,
    this.sellerName,
    required this.openDebtPrincipal,
    required this.openDebtFee,
    required this.openDebtTotal,
    required this.debts,
    required this.advance,
    required this.upcomingInstallments,
    required this.upcomingInstallmentsTotal,
    this.overrideRequest,
    required this.notice,
  });

  factory SaleClearance.fromJson(Map<String, dynamic> j) => SaleClearance(
        unitLabel: _s(j, 'unit_label'),
        sellerName: _so(j, 'seller_name'),
        openDebtPrincipal: readDecimal(j, 'open_debt_principal'),
        openDebtFee: readDecimal(j, 'open_debt_fee'),
        openDebtTotal: readDecimal(j, 'open_debt_total'),
        debts: _list(j['debts']).map(ClearanceDebtItem.fromJson).toList(),
        advance: readDecimal(j, 'advance'),
        upcomingInstallments: _list(j['upcoming_installments']).map(ClearanceInstallment.fromJson).toList(),
        upcomingInstallmentsTotal: readDecimal(j, 'upcoming_installments_total'),
        overrideRequest: j['override_request'] == null
            ? null
            : SellerPaysOverrideItem.fromJson(j['override_request'] as Map<String, dynamic>),
        notice: _s(j, 'notice'),
      );
}


/// A promise to pay recorded for a unit (`POST /api/v1/collections/promises`).
class PaymentPromiseItem {
  final int id;
  final String debtorType;
  final Decimal amount;
  final String promisedOn;
  final String? note;
  const PaymentPromiseItem({required this.id, required this.debtorType, required this.amount, required this.promisedOn, this.note});
  factory PaymentPromiseItem.fromJson(Map<String, dynamic> j) => PaymentPromiseItem(
        id: _i(j, 'id'),
        debtorType: _s(j, 'debtor_type'),
        amount: readDecimal(j, 'promised_amount'),
        promisedOn: _s(j, 'promised_on'),
        note: _so(j, 'note'),
      );
}

/// One period's open amount on a debtor row.
class WorkspacePeriodAmount {
  final String period;
  final String? periodStatus;
  final Decimal outstanding;
  const WorkspacePeriodAmount({required this.period, this.periodStatus, required this.outstanding});
  factory WorkspacePeriodAmount.fromJson(Map<String, dynamic> j) =>
      WorkspacePeriodAmount(period: _s(j, 'period'), periodStatus: j['period_status']?.toString(), outstanding: readDecimal(j, 'outstanding'));
}

/// One unit that owes money in the collections workspace.
class CollectionsDebtorRow {
  final String unitId;
  final String debtorType;
  final String unitLabel;
  final String blockId;
  final String blockLabel;
  final String residentName;
  final List<WorkspacePeriodAmount> periods;

  /// `current`, `1_30`, `31_60` or `60_plus`.
  final String bucket;
  final int oldestDaysOverdue;
  final Decimal principalOutstanding;
  final Decimal accruedPenalty;
  final Decimal totalOutstanding;
  final Decimal overdueOutstanding;
  final Decimal planOutstanding;
  final String? lastReminderOn;
  final PaymentPromiseItem? promise;
  final int? planId;
  final int? caseId;
  final String? caseStatus;
  const CollectionsDebtorRow({
    required this.unitId,
    required this.debtorType,
    required this.unitLabel,
    required this.blockId,
    required this.blockLabel,
    required this.residentName,
    required this.periods,
    required this.bucket,
    required this.oldestDaysOverdue,
    required this.principalOutstanding,
    required this.accruedPenalty,
    required this.totalOutstanding,
    required this.overdueOutstanding,
    required this.planOutstanding,
    this.lastReminderOn,
    this.promise,
    this.planId,
    this.caseId,
    this.caseStatus,
  });
  factory CollectionsDebtorRow.fromJson(Map<String, dynamic> j) => CollectionsDebtorRow(
        unitId: _s(j, 'unit_id'),
        debtorType: _s(j, 'debtor_type'),
        unitLabel: _s(j, 'unit_label'),
        blockId: _s(j, 'block_id'),
        blockLabel: _s(j, 'block_label'),
        residentName: _s(j, 'resident_name'),
        periods: _list(j['periods']).map(WorkspacePeriodAmount.fromJson).toList(),
        bucket: _s(j, 'bucket'),
        oldestDaysOverdue: _i(j, 'oldest_days_overdue'),
        principalOutstanding: readDecimal(j, 'principal_outstanding'),
        accruedPenalty: readDecimal(j, 'accrued_penalty'),
        totalOutstanding: readDecimal(j, 'total_outstanding'),
        overdueOutstanding: readDecimal(j, 'overdue_outstanding'),
        planOutstanding: readDecimal(j, 'plan_outstanding'),
        lastReminderOn: _so(j, 'last_reminder_on'),
        promise: j['promise'] is Map<String, dynamic>
            ? PaymentPromiseItem.fromJson(j['promise'] as Map<String, dynamic>)
            : null,
        planId: (j['plan_id'] as num?)?.toInt(),
        caseId: (j['case_id'] as num?)?.toInt(),
        caseStatus: _so(j, 'case_status'),
      );
}

/// `GET /api/v1/collections/workspace`: the debtor list as of today.
class CollectionsWorkspaceData {
  final String asOfDate;
  final List<CollectionsDebtorRow> rows;
  final Decimal totalOutstanding;
  const CollectionsWorkspaceData({required this.asOfDate, required this.rows, required this.totalOutstanding});
  factory CollectionsWorkspaceData.fromJson(Map<String, dynamic> j) => CollectionsWorkspaceData(
        asOfDate: _s(j, 'as_of_date'),
        rows: _list(j['rows']).map(CollectionsDebtorRow.fromJson).toList(),
        totalOutstanding: readDecimal(j, 'total_outstanding'),
      );
}

/// A unit whose already-sent statement a reopen could change (RO-7).
class ReopenImpactUnit {
  final String unitId;
  final int unitNumber;

  const ReopenImpactUnit({required this.unitId, required this.unitNumber});

  factory ReopenImpactUnit.fromJson(Map<String, dynamic> json) =>
      ReopenImpactUnit(
        unitId: (json['unit_id'] ?? '').toString(),
        unitNumber: (json['unit_number'] as num?)?.toInt() ?? 0,
      );
}

/// A month a reopen request covers.
class ReopenImpactPeriod {
  final String periodId;
  final String periodKey;

  const ReopenImpactPeriod({required this.periodId, required this.periodKey});

  factory ReopenImpactPeriod.fromJson(Map<String, dynamic> json) =>
      ReopenImpactPeriod(
        periodId: (json['period_id'] ?? '').toString(),
        periodKey: (json['period_key'] ?? '').toString(),
      );
}

/// What a reopen would touch, from
/// `GET /api/v1/dues/periods/{id}/reopen-impact` (RO-7, RO-1). It only
/// informs: above [threshold] it warns and asks for a reason, never blocks.
class ReopenImpact {
  final String periodKey;
  final List<ReopenImpactPeriod> laterClosedPeriods;
  final List<ReopenImpactPeriod> coveredPeriods;
  final List<ReopenImpactUnit> affectedUnits;
  final int affectedUnitCount;
  final int threshold;
  final bool exceedsThreshold;
  final bool suggestAdjustment;

  const ReopenImpact({
    required this.periodKey,
    this.laterClosedPeriods = const [],
    this.coveredPeriods = const [],
    this.affectedUnits = const [],
    this.affectedUnitCount = 0,
    this.threshold = 10,
    this.exceedsThreshold = false,
    this.suggestAdjustment = false,
  });

  bool get hasLaterClosedPeriods => laterClosedPeriods.isNotEmpty;

  factory ReopenImpact.fromJson(Map<String, dynamic> json) {
    List<T> rows<T>(Object? raw, T Function(Map<String, dynamic>) parse) => [
      if (raw is List)
        for (final row in raw)
          if (row is Map<String, dynamic>) parse(row),
    ];
    return ReopenImpact(
      periodKey: (json['period_key'] ?? '').toString(),
      laterClosedPeriods: rows(
        json['later_closed_periods'],
        ReopenImpactPeriod.fromJson,
      ),
      coveredPeriods: rows(
        json['covered_periods'],
        ReopenImpactPeriod.fromJson,
      ),
      affectedUnits: rows(json['affected_units'], ReopenImpactUnit.fromJson),
      affectedUnitCount: (json['affected_unit_count'] as num?)?.toInt() ?? 0,
      threshold: (json['threshold'] as num?)?.toInt() ?? 10,
      exceedsThreshold: json['exceeds_threshold'] == true,
      suggestAdjustment: json['suggest_adjustment'] == true,
    );
  }
}

/// A request to reopen a closed billing period, as returned by
/// `GET /api/v1/dues/period-reopen-requests`.
class PeriodReopenRequest {
  final String id;
  final String periodId;
  final String? periodName;

  /// Later closed months the same request reopens (RO-1, RC-7).
  final List<String> additionalPeriodIds;
  final String reason;
  final String requestedBy;
  final DateTime? requestedAt;
  final String status;
  final String? decidedBy;
  final String? decisionNote;

  /// The signed-in user filed this request.
  final bool requestedByCaller;

  /// The server would accept an approval or rejection from the signed-in user.
  final bool callerCanDecide;

  const PeriodReopenRequest({
    required this.id,
    required this.periodId,
    this.periodName,
    this.additionalPeriodIds = const [],
    required this.reason,
    required this.requestedBy,
    required this.status,
    this.requestedAt,
    this.decidedBy,
    this.decisionNote,
    this.requestedByCaller = false,
    this.callerCanDecide = true,
  });

  bool get isPending => status == 'PENDING';

  factory PeriodReopenRequest.fromJson(Map<String, dynamic> json) =>
      PeriodReopenRequest(
        id: (json['id'] ?? '').toString(),
        periodId: (json['period_id'] ?? '').toString(),
        periodName: json['period_name']?.toString(),
        additionalPeriodIds: [
          if (json['additional_period_ids'] is List)
            for (final id in json['additional_period_ids'] as List)
              id.toString(),
        ],
        reason: (json['reason'] ?? '').toString(),
        requestedBy: (json['requested_by'] ?? '').toString(),
        requestedAt: DateTime.tryParse((json['requested_at'] ?? '').toString()),
        status: (json['status'] ?? '').toString(),
        decidedBy: json['decided_by']?.toString(),
        decisionNote: json['decision_note']?.toString(),
        requestedByCaller: json['requested_by_caller'] == true,
        callerCanDecide: json['caller_can_decide'] != false,
      );
}
