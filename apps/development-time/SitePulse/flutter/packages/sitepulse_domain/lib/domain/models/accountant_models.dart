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
  const AccountantBoardRow({
    required this.siteId,
    required this.siteName,
    required this.checklistStatus,
    this.periodName,
    this.blockedChecks = const [],
    this.warningCount = 0,
    this.autoCloseDate,
    this.daysOverdue = 0,
    this.waitingForAuditor = false,
    this.yearEndDue,
  });

  factory AccountantBoardRow.fromJson(Map<String, dynamic> json) =>
      AccountantBoardRow(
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
        autoCloseDate: DateTime.tryParse(
          json['auto_close_date']?.toString() ?? '',
        ),
        daysOverdue: json['days_overdue'] as int? ?? 0,
        waitingForAuditor: json['waiting_for_auditor'] == true,
        yearEndDue: json['year_end_due'] as int?,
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
  final int? yearEndDue;
}
