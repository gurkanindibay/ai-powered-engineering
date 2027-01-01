import 'package:decimal/decimal.dart';

import '../formatting/json_decimal.dart';

/// Where the oldest open month of an accountant's site stands (UX-7).
enum AccountantChecklistStatus {
  blocked,
  ready,
  inProgress,
  upToDate;

  static AccountantChecklistStatus fromApi(Object? value) => switch (value) {
    'BLOCKED' => AccountantChecklistStatus.blocked,
    'READY' => AccountantChecklistStatus.ready,
    'IN_PROGRESS' => AccountantChecklistStatus.inProgress,
    'UP_TO_DATE' => AccountantChecklistStatus.upToDate,
    _ => throw const FormatException('Unknown checklist status'),
  };
}

/// One row of the accountant board: one assigned site.
class AccountantBoardRow {
  AccountantBoardRow({
    required this.siteId,
    required this.siteName,
    required this.checklistStatus,
    this.periodName,
    this.blockedChecks = const [],
    this.warningCount = 0,
    this.autoCloseDate,
    this.daysOverdue = 0,
    this.waitingForAuditor = false,
    this.openFindings = const [],
    this.yearEndDue,
    this.periodId,
    Decimal? outstanding,
    this.unitsInDebt = 0,
    this.monthAccrued,
    this.monthCollected,
    this.monthOutstanding,
    Decimal? advanceBalance,
    this.monthsAwaitingClose = 0,
    this.waitingPeriods = const [],
    this.closeDueDate,
    this.closeAvailable = false,
    this.pendingExitSettlements,
    this.pendingCorrections = 0,
    this.pendingPaymentReassignments = 0,
    this.openByMonth = const {},
  }) : outstanding = outstanding ?? Decimal.zero,
       advanceBalance = advanceBalance ?? Decimal.zero;

  factory AccountantBoardRow.fromJson(
    Map<String, dynamic> json,
  ) => AccountantBoardRow(
    siteId: json['site_id'].toString(),
    siteName: json['site_name'].toString(),
    checklistStatus: AccountantChecklistStatus.fromApi(
      json['checklist_status'],
    ),
    periodName: json['period_name'] as String?,
    blockedChecks: [
      for (final check in json['blocked_checks'] as List<dynamic>? ?? [])
        check.toString(),
    ],
    warningCount: json['warning_count'] as int? ?? 0,
    autoCloseDate: DateTime.tryParse(json['auto_close_date']?.toString() ?? ''),
    daysOverdue: json['days_overdue'] as int? ?? 0,
    waitingForAuditor: json['waiting_for_auditor'] == true,
    openFindings: [
      for (final name in json['open_findings'] as List<dynamic>? ?? [])
        name.toString(),
    ],
    yearEndDue: json['year_end_due'] as int?,
    periodId: json['period_id']?.toString(),
    outstanding: readDecimal(json, 'outstanding'),
    unitsInDebt: json['units_in_debt'] as int? ?? 0,
    monthAccrued: readDecimalOrNull(json, 'month_accrued'),
    monthCollected: readDecimalOrNull(json, 'month_collected'),
    monthOutstanding: readDecimalOrNull(json, 'month_outstanding'),
    advanceBalance: readDecimal(json, 'advance_balance'),
    monthsAwaitingClose: json['months_awaiting_close'] as int? ?? 0,
    waitingPeriods: (json['waiting_periods'] as List? ?? const [])
        .cast<String>(),
    closeDueDate: DateTime.tryParse(json['close_due_date']?.toString() ?? ''),
    closeAvailable: json['close_available'] == true,
    pendingExitSettlements: json['pending_exit_settlements'] as int?,
    pendingCorrections: json['pending_corrections'] as int? ?? 0,
    pendingPaymentReassignments:
        json['pending_payment_reassignments'] as int? ?? 0,
    openByMonth: {
      for (final entry
          in (json['open_by_month'] as Map<String, dynamic>? ?? const {})
              .entries)
        entry.key: readDecimal({entry.key: entry.value}, entry.key),
    },
  );

  final String siteId;
  final String siteName;
  final AccountantChecklistStatus checklistStatus;

  /// Oldest open month; null when the site has none.
  final String? periodName;
  final List<String> blockedChecks;
  final int warningCount;
  final DateTime? autoCloseDate;
  final int daysOverdue;
  final bool waitingForAuditor;

  /// Closed months with a finding the auditor raised and has not resolved.
  final List<String> openFindings;
  final int? yearEndDue;
  final String? periodId;

  /// Open debt of the site across all months, late fees included.
  final Decimal outstanding;
  final int unitsInDebt;

  /// Figures of the oldest open month; null when the site has none.
  final Decimal? monthAccrued;
  final Decimal? monthCollected;
  final Decimal? monthOutstanding;

  /// Advance money held across the site's units.
  final Decimal advanceBalance;
  final int monthsAwaitingClose;

  /// The ended, still open months, oldest first.
  final List<String> waitingPeriods;
  final DateTime? closeDueDate;
  final bool closeAvailable;

  /// Null when the server cannot load the approval queue.
  final int? pendingExitSettlements;

  /// Pending accrual corrections another person asked to approve.
  final int pendingCorrections;

  /// Pending payment reassignment requests another person asked to approve.
  final int pendingPaymentReassignments;

  /// Open debt grouped by billing period name; sums to [outstanding].
  final Map<String, Decimal> openByMonth;

  /// Everything waiting for this accountant on this site.
  int get pendingTotal =>
      (pendingExitSettlements ?? 0) +
      pendingCorrections +
      pendingPaymentReassignments;
}
