import 'package:decimal/decimal.dart';

import '../formatting/json_decimal.dart';

/// One billing month of a fiscal year as the year page shows it.
class FiscalYearMonth {
  const FiscalYearMonth({
    required this.periodKey,
    this.periodId,
    this.status,
    this.reviewStatus,
    this.beforeStart = false,
  });

  final String periodKey;

  /// Earlier than the site's first billing period, so the year does not ask for it.
  final bool beforeStart;

  /// Null when no billing period exists for the month.
  final String? periodId;
  final String? status;
  final String? reviewStatus;

  bool get isClosed => status == 'CLOSED' || status == 'LOCKED';

  /// A month the wizard can still close.
  bool get isClosable => periodId != null && !isClosed;

  factory FiscalYearMonth.fromJson(Map<String, dynamic> json) =>
      FiscalYearMonth(
        periodKey: json['period_key'] as String,
        periodId: json['period_id'] as String?,
        status: json['status'] as String?,
        reviewStatus: json['review_status'] as String?,
        beforeStart: json['before_start'] as bool? ?? false,
      );
}

class AccountableManager {
  const AccountableManager({required this.userId, required this.name});
  final String userId;
  final String name;

  factory AccountableManager.fromJson(Map<String, dynamic> json) =>
      AccountableManager(
        userId: json['user_id'] as String,
        name: json['full_name'] as String,
      );
}

class ManagerReleaseDecision {
  const ManagerReleaseDecision({required this.userId, required this.released});
  final String userId;
  final bool released;

  Map<String, dynamic> toJson() => {
    'manager_user_id': userId,
    'released': released,
  };
  factory ManagerReleaseDecision.fromJson(Map<String, dynamic> json) =>
      ManagerReleaseDecision(
        userId: json['manager_user_id'] as String,
        released: json['released'] as bool,
      );
}

class AssemblyElection {
  const AssemblyElection({
    this.managerUserIds = const [],
    this.auditorUserIds = const [],
    this.handoverDays,
  });
  final List<String> managerUserIds;
  final List<String> auditorUserIds;
  final int? handoverDays;
  Map<String, dynamic> toJson() => {
    'manager_user_ids': managerUserIds,
    'auditor_user_ids': auditorUserIds,
    if (handoverDays != null) 'handover_days': handoverDays,
  };
}

/// The next budget the assembly adopts with its decision (TM-11).
class AssemblyBudgetAdoption {
  const AssemblyBudgetAdoption({
    required this.budgetId,
    required this.effectiveMonth,
    this.correctEarlierMonths = false,
  });
  final String budgetId;

  /// `YYYY-MM`, the month the new dues apply from.
  final String effectiveMonth;

  /// True only when the decision also orders the earlier months corrected.
  final bool correctEarlierMonths;

  Map<String, dynamic> toJson() => {
    'budget_id': budgetId,
    'effective_month': effectiveMonth,
    'correct_earlier_months': correctEarlierMonths,
  };
}

/// What the recorded adoption did to the dues.
class AdoptedBudget {
  const AdoptedBudget({
    required this.budgetId,
    required this.totalAnnualAmount,
    required this.effectiveMonth,
    required this.correctEarlierMonths,
    required this.adjustmentCount,
    required this.chargedTotal,
    required this.creditedTotal,
  });
  final String budgetId;
  final Decimal totalAnnualAmount;
  final String effectiveMonth;
  final bool correctEarlierMonths;
  final int adjustmentCount;
  final Decimal chargedTotal;
  final Decimal creditedTotal;

  factory AdoptedBudget.fromJson(Map<String, dynamic> json) => AdoptedBudget(
    budgetId: json['budget_id'] as String,
    totalAnnualAmount: readDecimal(json, 'total_annual_amount'),
    effectiveMonth: json['effective_month'] as String,
    correctEarlierMonths: json['correct_earlier_months'] as bool? ?? false,
    adjustmentCount: (json['adjustment_count'] as num?)?.toInt() ?? 0,
    chargedTotal: readDecimal(json, 'charged_total'),
    creditedTotal: readDecimal(json, 'credited_total'),
  );
}

class FiscalYearAssemblyDecision {
  const FiscalYearAssemblyDecision({
    required this.id,
    required this.fiscalYear,
    required this.decisionId,
    required this.decisionNumber,
    required this.outcome,
    required this.decidedOn,
    required this.callNumber,
    this.notes,
    this.managerReleases = const [],
    this.adoptedBudget,
  });

  final String id;
  final int fiscalYear;
  final int decisionId;
  final int decisionNumber;

  /// APPROVED or REJECTED.
  final String outcome;
  final String decidedOn;
  final int callNumber;
  final String? notes;
  final List<ManagerReleaseDecision> managerReleases;
  final AdoptedBudget? adoptedBudget;

  bool get isApproved => outcome == 'APPROVED';

  factory FiscalYearAssemblyDecision.fromJson(
    Map<String, dynamic> json,
  ) => FiscalYearAssemblyDecision(
    id: json['id'] as String,
    fiscalYear: (json['fiscal_year'] as num).toInt(),
    decisionId: (json['decision_id'] as num).toInt(),
    decisionNumber: (json['decision_number'] as num).toInt(),
    outcome: json['outcome'] as String,
    decidedOn: json['decided_on'] as String,
    callNumber: (json['call_number'] as num).toInt(),
    notes: json['notes'] as String?,
    managerReleases: (json['manager_releases'] as List<dynamic>? ?? const [])
        .map(
          (value) =>
              ManagerReleaseDecision.fromJson(value as Map<String, dynamic>),
        )
        .toList(),
    adoptedBudget: json['adopted_budget'] is Map<String, dynamic>
        ? AdoptedBudget.fromJson(json['adopted_budget'] as Map<String, dynamic>)
        : null,
  );
}

class FiscalYearOverview {
  const FiscalYearOverview({
    required this.year,
    required this.state,
    required this.closedMonthCount,
    required this.months,
    this.snapshotVersion,
    this.rejectionFlag = false,
    this.assemblyDecision,
    this.releaseNames = const {},
    this.endDate,
  });

  /// Last day of the fiscal year, `yyyy-MM-dd`.
  final String? endDate;

  final Map<String, String> releaseNames;
  final int year;

  /// OPEN, CLOSING, CLOSED, AUDITED or LOCKED.
  final String state;
  final int closedMonthCount;
  final List<FiscalYearMonth> months;

  /// Null before the year close and after a reopen voided it.
  final int? snapshotVersion;
  final bool rejectionFlag;
  final FiscalYearAssemblyDecision? assemblyDecision;

  bool get isClosing => state == 'CLOSING';
  bool get isAudited => state == 'AUDITED';
  bool get isLocked => state == 'LOCKED';

  factory FiscalYearOverview.fromJson(Map<String, dynamic> json) =>
      FiscalYearOverview(
        endDate: json['end_date'] as String?,
        year: (json['fiscal_year'] as num).toInt(),
        state: json['state'] as String,
        closedMonthCount: (json['closed_month_count'] as num).toInt(),
        months: (json['months'] as List<dynamic>)
            .map((e) => FiscalYearMonth.fromJson(e as Map<String, dynamic>))
            .toList(),
        snapshotVersion: (json['snapshot_version'] as num?)?.toInt(),
        rejectionFlag: json['rejection_flag'] as bool? ?? false,
        releaseNames:
            (json['release_names'] as Map<String, dynamic>? ?? const {}).map(
              (key, value) => MapEntry(key, value as String),
            ),
        assemblyDecision: json['assembly_decision'] is Map<String, dynamic>
            ? FiscalYearAssemblyDecision.fromJson(
                json['assembly_decision'] as Map<String, dynamic>,
              )
            : null,
      );
}

class FiscalYearDebtor {
  const FiscalYearDebtor({
    required this.unitLabel,
    required this.balance,
    required this.daysOverdue,
  });

  final String unitLabel;
  final Decimal balance;
  final int daysOverdue;

  factory FiscalYearDebtor.fromJson(Map<String, dynamic> json) =>
      FiscalYearDebtor(
        unitLabel: json['unit_label'] as String,
        balance: readDecimal(json, 'balance'),
        daysOverdue: (json['days_overdue'] as num).toInt(),
      );
}

/// The figures a year close freezes, or would freeze (preview).
class FiscalYearSnapshot {
  const FiscalYearSnapshot({
    required this.year,
    required this.version,
    required this.totalIncome,
    required this.totalExpense,
    required this.reserveBalance,
    required this.debtors,
  });

  final int year;
  final int version;
  final Decimal totalIncome;
  final Decimal totalExpense;
  final Decimal reserveBalance;
  final List<FiscalYearDebtor> debtors;

  Decimal get totalDebt =>
      debtors.fold(Decimal.zero, (sum, debtor) => sum + debtor.balance);

  factory FiscalYearSnapshot.fromJson(Map<String, dynamic> json) =>
      FiscalYearSnapshot(
        year: (json['fiscal_year'] as num).toInt(),
        version: (json['snapshot_version'] as num).toInt(),
        totalIncome: readDecimal(json, 'total_income'),
        totalExpense: readDecimal(json, 'total_expense'),
        reserveBalance: readDecimal(json, 'reserve_balance'),
        debtors: (json['debtors'] as List<dynamic>)
            .map((e) => FiscalYearDebtor.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
