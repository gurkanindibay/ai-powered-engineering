// SPEC-007 client models: resident statement, card payment intents, operating
// budget (işletme projesi). Amounts are Decimal, parsed from the API's strings.
import 'package:decimal/decimal.dart';

Decimal _dec(dynamic v) =>
    Decimal.tryParse(v?.toString() ?? '') ?? Decimal.zero;
Decimal? _decOrNull(dynamic v) =>
    v == null ? null : Decimal.tryParse(v.toString());
DateTime? _date(dynamic v) =>
    v == null ? null : DateTime.tryParse(v.toString());
List<Map<String, dynamic>> _list(dynamic v) => (v as List<dynamic>? ?? const [])
    .map((e) => e as Map<String, dynamic>)
    .toList();

class StatementOpenItem {
  final String dueId;
  final String period;

  /// State code of the billing month (UX-8), or null when there is no period.
  final String? periodStatus;
  final String expenseType;
  final DateTime? dueDate;
  final DateTime? effectiveDueDate;
  final bool chargeCreatedLate;
  final int daysOverdue;
  /// The billed principal, or null from a server that does not send it.
  final Decimal? principalAmount;
  final Decimal principalOutstanding;
  final Decimal penaltyOutstanding;
  final Decimal totalOutstanding;
  final String? operatingBudgetId;
  final bool limitationWarning;
  final bool isJointlyLiable;

  /// A debt carried over from before the site's opening date (OB-7).
  final bool openingBalance;

  const StatementOpenItem({
    required this.dueId,
    required this.period,
    this.periodStatus,
    required this.expenseType,
    required this.dueDate,
    this.effectiveDueDate,
    this.chargeCreatedLate = false,
    required this.daysOverdue,
    this.principalAmount,
    required this.principalOutstanding,
    required this.penaltyOutstanding,
    required this.totalOutstanding,
    required this.operatingBudgetId,
    required this.limitationWarning,
    this.isJointlyLiable = false,
    this.openingBalance = false,
    this.paidTotal,
    this.chargedPenalty,
  });

  /// Paid so far and the whole late fee charged; absent from older servers.
  final Decimal? paidTotal;
  final Decimal? chargedPenalty;

  factory StatementOpenItem.fromJson(Map<String, dynamic> j) =>
      StatementOpenItem(
        dueId: j['due_id']?.toString() ?? '',
        period: j['period']?.toString() ?? '',
        periodStatus: j['period_status']?.toString(),
        expenseType: j['expense_type']?.toString() ?? '',
        dueDate: _date(j['due_date']),
        effectiveDueDate: _date(j['effective_due_date']),
        chargeCreatedLate: j['charge_created_late'] == true,
        daysOverdue: (j['days_overdue'] as num?)?.toInt() ?? 0,
        principalAmount: j['principal_amount'] == null
            ? null
            : _dec(j['principal_amount']),
        principalOutstanding: _dec(j['principal_outstanding']),
        penaltyOutstanding: _dec(j['penalty_outstanding']),
        totalOutstanding: _dec(j['total_outstanding']),
        operatingBudgetId: j['operating_budget_id']?.toString(),
        limitationWarning: j['limitation_warning'] == true,
        isJointlyLiable: j['is_jointly_liable'] == true,
        openingBalance: j['opening_balance'] == true,
        paidTotal: j['paid_total'] == null ? null : _dec(j['paid_total']),
        chargedPenalty: j['charged_penalty'] == null
            ? null
            : _dec(j['charged_penalty']),
      );
}

/// A settled tenant liability for which an owner was jointly liable (KMK 22).
/// Contains no tenant name, receipt number or payment channel.
class StatementJointPaidItem {
  final String dueId;
  final String period;
  final String expenseType;
  final Decimal amountPaid;
  final String paidByRole;
  final DateTime? paidAt;

  const StatementJointPaidItem({
    required this.dueId,
    required this.period,
    required this.expenseType,
    required this.amountPaid,
    required this.paidByRole,
    this.paidAt,
  });

  factory StatementJointPaidItem.fromJson(Map<String, dynamic> j) =>
      StatementJointPaidItem(
        dueId: j['due_id']?.toString() ?? '',
        period: j['period']?.toString() ?? '',
        expenseType: j['expense_type']?.toString() ?? '',
        amountPaid: _dec(j['amount_paid']),
        paidByRole: j['paid_by_role']?.toString() ?? 'UNKNOWN',
        paidAt: _date(j['paid_at']),
      );
}

/// One liability of a debtor, open or settled, with the balance running after it.
class StatementPeriodEntry {
  final String dueId;
  final String period;
  final Decimal principalCharged;
  final Decimal penaltyCharged;
  final Decimal paid;
  final Decimal outstanding;
  final Decimal runningBalance;
  final bool cancelled;

  const StatementPeriodEntry({
    required this.dueId,
    required this.period,
    required this.principalCharged,
    required this.penaltyCharged,
    required this.paid,
    required this.outstanding,
    required this.runningBalance,
    this.cancelled = false,
  });

  factory StatementPeriodEntry.fromJson(Map<String, dynamic> j) =>
      StatementPeriodEntry(
        dueId: j['due_id']?.toString() ?? '',
        period: j['period']?.toString() ?? '',
        principalCharged: _dec(j['principal_charged']),
        penaltyCharged: _dec(j['penalty_charged']),
        paid: _dec(j['paid']),
        outstanding: _dec(j['outstanding']),
        runningBalance: _dec(j['running_balance']),
        cancelled: j['cancelled'] == true,
      );
}

class StatementDebtor {
  final String debtorType;
  final String name;
  final int? liablePersonId;
  final bool isFormer;
  final Decimal currentDue;
  final Decimal overdue1To30;
  final Decimal overdue31To60;
  final Decimal overdue61To90;
  final Decimal overdue90Plus;
  final Decimal principalOutstanding;
  final Decimal penaltyOutstanding;
  final Decimal totalOutstanding;
  final Decimal advanceBalance;
  final Decimal heldAdvanceBalance;

  /// The other account owes something and no transfer request is waiting.
  final bool canRequestVirman;
  final List<StatementOpenItem> openItems;
  final Decimal jointlyLiableTotal;
  final List<StatementOpenItem> jointlyLiableOpenItems;
  final List<StatementJointPaidItem> jointlyLiablePaidItems;

  /// Own liabilities in month order, including settled ones.
  final List<StatementPeriodEntry> timeline;

  const StatementDebtor({
    this.canRequestVirman = false,
    required this.debtorType,
    required this.name,
    this.liablePersonId,
    this.isFormer = false,
    required this.currentDue,
    required this.overdue1To30,
    required this.overdue31To60,
    required this.overdue61To90,
    required this.overdue90Plus,
    required this.principalOutstanding,
    required this.penaltyOutstanding,
    required this.totalOutstanding,
    required this.advanceBalance,
    required this.heldAdvanceBalance,
    required this.openItems,
    required this.jointlyLiableTotal,
    required this.jointlyLiableOpenItems,
    this.jointlyLiablePaidItems = const [],
    this.timeline = const [],
  });

  factory StatementDebtor.fromJson(Map<String, dynamic> j) => StatementDebtor(
    debtorType: j['debtor_type']?.toString() ?? 'OWNER',
    name: j['name']?.toString() ?? '',
    liablePersonId: int.tryParse('${j['liable_person_id']}'),
    isFormer: j['is_former'] == true,
    currentDue: _dec(j['current_due']),
    overdue1To30: _dec(j['overdue_1_30_days']),
    overdue31To60: _dec(j['overdue_31_60_days']),
    overdue61To90: _dec(j['overdue_61_90_days']),
    overdue90Plus: _dec(j['overdue_90_plus_days']),
    principalOutstanding: _dec(j['principal_outstanding']),
    penaltyOutstanding: _dec(j['penalty_outstanding']),
    totalOutstanding: _dec(j['total_outstanding']),
    advanceBalance: _dec(j['advance_balance']),
    canRequestVirman: j['can_request_virman'] == true,
    heldAdvanceBalance: _dec(j['held_advance_balance']),
    openItems: _list(j['open_items']).map(StatementOpenItem.fromJson).toList(),
    jointlyLiableTotal: _dec(j['jointly_liable_total']),
    jointlyLiableOpenItems: _list(j['jointly_liable_open_items'])
        .map(StatementOpenItem.fromJson)
        .toList(),
    jointlyLiablePaidItems: _list(j['jointly_liable_paid_items'])
        .map(StatementJointPaidItem.fromJson)
        .toList(),
    timeline: _list(j['timeline']).map(StatementPeriodEntry.fromJson).toList(),
  );
}

class StatementReceipt {
  final String receiptNumber;
  final String receiptType;
  final DateTime? issuedAt;
  final String payerRole;
  final String paymentChannel;
  final Decimal totalAmount;
  final bool reversed;

  /// What this document did to the advance balance (signed).
  final Decimal? advanceChange;

  /// The months this document settled, oldest first.
  final List<String> periods;

  const StatementReceipt({
    required this.receiptNumber,
    required this.receiptType,
    required this.issuedAt,
    required this.payerRole,
    required this.paymentChannel,
    required this.totalAmount,
    required this.reversed,
    this.advanceChange,
    this.periods = const [],
  });

  bool get isAdvanceOffset => paymentChannel == 'INTER_LEDGER';

  bool get isReversal => receiptType == 'REVERSAL';

  factory StatementReceipt.fromJson(Map<String, dynamic> j) => StatementReceipt(
    receiptNumber: j['receipt_number']?.toString() ?? '',
    receiptType: j['receipt_type']?.toString() ?? 'COLLECTION',
    issuedAt: _date(j['issued_at']),
    payerRole: j['payer_role']?.toString() ?? '',
    paymentChannel: j['payment_channel']?.toString() ?? '',
    totalAmount: _dec(j['total_amount']),
    reversed: j['reversed'] == true,
    advanceChange: _dec(j['advance_change']),
    periods: (j['periods'] as List? ?? const []).map((p) => '$p').toList(),
  );
}

/// An advance credit created by an approved correction (no receipt document).
class StatementAdvanceCredit {
  final String reference;
  final String period;
  final String debtorType;
  final Decimal amount;
  final DateTime? creditedAt;

  const StatementAdvanceCredit({
    required this.reference,
    required this.period,
    required this.debtorType,
    required this.amount,
    this.creditedAt,
  });

  factory StatementAdvanceCredit.fromJson(Map<String, dynamic> j) =>
      StatementAdvanceCredit(
        reference: j['reference']?.toString() ?? '',
        period: j['period']?.toString() ?? '',
        debtorType: j['debtor_type']?.toString() ?? '',
        amount: _dec(j['amount']),
        creditedAt: _date(j['credited_at']),
      );
}

/// An approved exit refund paid back out of the unit's advance.
class StatementAdvancePayout {
  final String debtorType;
  final Decimal amount;
  final DateTime? paidAt;
  final String? paymentReference;

  const StatementAdvancePayout({
    required this.debtorType,
    required this.amount,
    this.paidAt,
    this.paymentReference,
  });

  factory StatementAdvancePayout.fromJson(Map<String, dynamic> j) =>
      StatementAdvancePayout(
        debtorType: j['debtor_type']?.toString() ?? 'OWNER',
        amount: _dec(j['amount']),
        paidAt: _date(j['paid_at']),
        paymentReference: j['payment_reference']?.toString(),
      );
}

class ResidentStatement {
  final String unitId;
  final String unitLabel;
  final String? block;
  final int? unitNumber;
  final DateTime? asOf;
  final List<StatementDebtor> debtors;
  final List<StatementReceipt> receipts;
  final List<StatementAdvancePayout> advancePayouts;
  final List<StatementAdvanceCredit> advanceCredits;

  /// Waivers and corrections still waiting for approval.
  final List<StatementPendingChange> pendingChanges;

  /// The statement total if every pending change is approved.
  final Decimal? pendingTotalAfter;

  const ResidentStatement({
    required this.unitId,
    required this.unitLabel,
    this.block,
    this.unitNumber,
    required this.asOf,
    required this.debtors,
    required this.receipts,
    this.advancePayouts = const [],
    this.advanceCredits = const [],
    this.pendingChanges = const [],
    this.pendingTotalAfter,
  });

  factory ResidentStatement.fromJson(Map<String, dynamic> j) =>
      ResidentStatement(
        unitId: j['unit_id']?.toString() ?? '',
        unitLabel: j['unit_label']?.toString() ?? '',
        block: j['block']?.toString(),
        unitNumber: j['unit_number'] is int
            ? j['unit_number'] as int
            : int.tryParse(j['unit_number']?.toString() ?? ''),
        asOf: _date(j['as_of']),
        debtors: _list(j['debtors']).map(StatementDebtor.fromJson).toList(),
        receipts: _list(j['receipts']).map(StatementReceipt.fromJson).toList(),
        advancePayouts: _list(j['advance_payouts'])
            .map(StatementAdvancePayout.fromJson)
            .toList(),
        advanceCredits: _list(j['advance_credits'])
            .map(StatementAdvanceCredit.fromJson)
            .toList(),
        pendingChanges: _list(j['pending_changes'])
            .map(StatementPendingChange.fromJson)
            .toList(),
        pendingTotalAfter: j['pending_total_after'] == null
            ? null
            : _dec(j['pending_total_after']),
      );
}

/// A waiver or correction still waiting for approval on the statement.
class StatementPendingChange {
  final int id;
  final String kind;
  final String period;
  final String debtorType;
  final Decimal amount;
  final String reason;
  final Decimal estimatedReduction;

  StatementPendingChange({
    required this.id,
    required this.kind,
    required this.period,
    required this.debtorType,
    required this.amount,
    required this.reason,
    Decimal? estimatedReduction,
  }) : estimatedReduction = estimatedReduction ?? Decimal.zero;

  factory StatementPendingChange.fromJson(Map<String, dynamic> j) =>
      StatementPendingChange(
        id: int.tryParse('${j['id']}') ?? 0,
        kind: j['kind']?.toString() ?? '',
        period: j['period']?.toString() ?? '',
        debtorType: j['debtor_type']?.toString() ?? 'OWNER',
        amount: _dec(j['amount']),
        reason: j['reason']?.toString() ?? '',
        estimatedReduction: _dec(j['estimated_reduction']),
      );
}

class CardPaymentIntent {
  final String id;
  final Decimal amount;
  final String status;
  final String provider;
  final String? checkoutUrl;
  final String? receiptNumber;
  final String? failureReason;

  const CardPaymentIntent({
    required this.id,
    required this.amount,
    required this.status,
    required this.provider,
    required this.checkoutUrl,
    required this.receiptNumber,
    required this.failureReason,
  });

  bool get isCaptured => status == 'CAPTURED';
  bool get isFailed => status == 'FAILED';
  bool get isFinished => isCaptured || isFailed || status == 'REFUNDED';

  factory CardPaymentIntent.fromJson(Map<String, dynamic> j) =>
      CardPaymentIntent(
        id: j['id']?.toString() ?? '',
        amount: _dec(j['amount']),
        status: j['status']?.toString() ?? 'CREATED',
        provider: j['provider']?.toString() ?? '',
        checkoutUrl: j['checkout_url']?.toString(),
        receiptNumber: j['receipt_number']?.toString(),
        failureReason: j['failure_reason']?.toString(),
      );
}

const budgetCategories = <String, String>{
  'PERSONNEL': 'Personel',
  'CLEANING': 'Temizlik',
  'ENERGY': 'Enerji (ortak alan)',
  'HEATING': 'Isınma/Yakıt',
  'WATER': 'Su',
  'MAINTENANCE': 'Bakım-onarım',
  'INSURANCE': 'Sigorta',
  'MANAGEMENT_FEE': 'Yönetim ücreti',
  'SECURITY': 'Güvenlik',
  'GARDENING': 'Bahçe',
  'RESERVE': 'Yedek akçe',
  'OTHER': 'Diğer',
};

/// Allocation keys the server accepts for a budget line.
const budgetAllocationKeys = <String, String>{
  'LAND_SHARE': 'Arsa payı',
  'EQUAL': 'Eşit',
  'HOUSE_TYPE': 'Daire tipi',
  'METER': 'Isı pay ölçer',
  'CUSTOM': 'Özel ağırlık',
  'AREA_M2': 'm²',
};

/// The keys that are split by weights typed per unit.
const weightedAllocationKeys = <String>{'METER', 'CUSTOM'};

const budgetStatusLabels = <String, String>{
  'DRAFT': 'Taslak',
  'INTERIM': 'Geçici proje (yürürlükte)',
  'APPROVED': 'Genel kurul onaylı',
  'FINAL': 'Kesinleşti',
  'REJECTED': 'Reddedildi',
  'SUPERSEDED': 'Yerine yenisi geçti',
};

class BudgetLine {
  final String category;
  final String? description;
  final Decimal annualAmount;
  final String allocationKey;

  /// Weight per unit id; a `METER` or `CUSTOM` line needs one for every unit.
  final Map<String, int> unitWeights;

  const BudgetLine({
    required this.category,
    this.description,
    required this.annualAmount,
    required this.allocationKey,
    this.unitWeights = const {},
  });

  factory BudgetLine.fromJson(Map<String, dynamic> j) => BudgetLine(
    category: j['category']?.toString() ?? 'OTHER',
    description: j['description']?.toString(),
    annualAmount: _dec(j['annual_amount']),
    allocationKey: j['allocation_key']?.toString() ?? 'LAND_SHARE',
  );

  Map<String, dynamic> toJson() => {
    'category': category,
    if (description != null && description!.trim().isNotEmpty)
      'description': description,
    'annual_amount': annualAmount.toStringAsFixed(2),
    'allocation_key': allocationKey,
    if (unitWeights.isNotEmpty)
      'unit_weights': [
        for (final entry in unitWeights.entries)
          {'unit_id': entry.key, 'weight': entry.value},
      ],
  };
}

class BudgetUnitShare {
  final String unitId;
  final String unitLabel;
  final int landShare;
  final Decimal annualAmount;
  final Decimal monthlyAmount;

  const BudgetUnitShare({
    required this.unitId,
    required this.unitLabel,
    required this.landShare,
    required this.annualAmount,
    required this.monthlyAmount,
  });

  factory BudgetUnitShare.fromJson(Map<String, dynamic> j) => BudgetUnitShare(
    unitId: j['unit_id']?.toString() ?? '',
    unitLabel: j['unit_label']?.toString() ?? '',
    landShare: (j['land_share'] as num?)?.toInt() ?? 1,
    annualAmount: _dec(j['annual_amount']),
    monthlyAmount: _dec(j['monthly_amount']),
  );
}

class BudgetObjection {
  final String id;
  final String unitId;
  final String objectorName;
  final DateTime? filedOn;
  final String reason;
  final String status;

  const BudgetObjection({
    required this.id,
    required this.unitId,
    required this.objectorName,
    required this.filedOn,
    required this.reason,
    required this.status,
  });

  factory BudgetObjection.fromJson(Map<String, dynamic> j) => BudgetObjection(
    id: j['id']?.toString() ?? '',
    unitId: j['unit_id']?.toString() ?? '',
    objectorName: j['objector_name']?.toString() ?? '',
    filedOn: _date(j['filed_on']),
    reason: j['reason']?.toString() ?? '',
    status: j['status']?.toString() ?? 'OPEN',
  );
}

class OperatingBudget {
  final String id;
  final int fiscalYear;
  final String status;
  final Decimal baselineAnnualAmount;
  final Decimal totalAnnualAmount;
  final Decimal? increaseRate;
  final Decimal? capRate;
  final String? assemblyDecisionRef;
  final DateTime? interimDeadline;
  final DateTime? objectionDeadline;
  final List<BudgetLine> lines;
  final List<BudgetUnitShare> unitShares;
  final Set<String> servedUnitIds;
  final List<BudgetObjection> objections;
  final DateTime? periodStart;
  final DateTime? periodEnd;

  const OperatingBudget({
    required this.id,
    required this.fiscalYear,
    required this.status,
    required this.baselineAnnualAmount,
    required this.totalAnnualAmount,
    required this.increaseRate,
    required this.capRate,
    required this.assemblyDecisionRef,
    required this.interimDeadline,
    required this.objectionDeadline,
    required this.lines,
    required this.unitShares,
    required this.servedUnitIds,
    required this.objections,
    this.periodStart,
    this.periodEnd,
  });

  /// The assembly can still adopt it with its decision on [decidedYear].
  bool isAdoptableAfter(int decidedYear) =>
      (status == 'DRAFT' || status == 'INTERIM') && fiscalYear > decidedYear;

  /// The months (`YYYY-MM`) the budget covers.
  List<String> get months {
    final start = periodStart;
    final end = periodEnd;
    if (start == null || end == null) return const [];
    return [
      for (
        var month = DateTime(start.year, start.month);
        !month.isAfter(end);
        month = DateTime(month.year, month.month + 1)
      )
        '${month.year}-${month.month.toString().padLeft(2, '0')}',
    ];
  }

  String get statusLabel => budgetStatusLabels[status] ?? status;
  bool get isInForce =>
      status == 'INTERIM' || status == 'APPROVED' || status == 'FINAL';

  factory OperatingBudget.fromJson(Map<String, dynamic> j) => OperatingBudget(
    id: j['id']?.toString() ?? '',
    fiscalYear: (j['fiscal_year'] as num?)?.toInt() ?? 0,
    status: j['status']?.toString() ?? 'DRAFT',
    baselineAnnualAmount: _dec(j['baseline_annual_amount']),
    totalAnnualAmount: _dec(j['total_annual_amount']),
    increaseRate: _decOrNull(j['increase_rate']),
    capRate: _decOrNull(j['cap_rate']),
    assemblyDecisionRef: j['assembly_decision_ref']?.toString(),
    interimDeadline: _date(j['interim_deadline']),
    objectionDeadline: _date(j['objection_deadline']),
    lines: _list(j['lines']).map(BudgetLine.fromJson).toList(),
    unitShares: _list(j['unit_shares']).map(BudgetUnitShare.fromJson).toList(),
    servedUnitIds: _list(j['service_records'])
        .map((r) => r['unit_id']?.toString() ?? '')
        .toSet(),
    objections: _list(j['objections']).map(BudgetObjection.fromJson).toList(),
    periodStart: _date(j['period_start']),
    periodEnd: _date(j['period_end']),
  );
}

class BudgetCompliance {
  final bool requireOperatingBudget;
  final OperatingBudget? budgetInForce;
  final List<String> warnings;

  const BudgetCompliance({
    required this.requireOperatingBudget,
    required this.budgetInForce,
    required this.warnings,
  });

  factory BudgetCompliance.fromJson(Map<String, dynamic> j) => BudgetCompliance(
    requireOperatingBudget: j['require_operating_budget'] == true,
    budgetInForce: j['budget_in_force'] == null
        ? null
        : OperatingBudget.fromJson(
            j['budget_in_force'] as Map<String, dynamic>,
          ),
    warnings: (j['warnings'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList(),
  );
}
