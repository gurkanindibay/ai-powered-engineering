import 'package:decimal/decimal.dart';

import '../formatting/json_decimal.dart';

class FiscalYearUnitStatement {
  const FiscalYearUnitStatement({
    required this.unitId,
    required this.unitLabel,
    required this.periodStart,
    required this.periodEnd,
    required this.snapshotVersion,
    required this.snapshotStatus,
    required this.openingBalance,
    required this.accrued,
    required this.lateFees,
    required this.adjustments,
    required this.openingCredit,
    required this.paid,
    required this.closingBalance,
    required this.carriedForwardDebts,
    this.advanceBalance,
    this.ownerName,
    this.tenantName,
    this.decisionNumber,
  });

  factory FiscalYearUnitStatement.fromJson(Map<String, dynamic> json) {
    final statement = json['statement'] as Map<String, dynamic>;
    return FiscalYearUnitStatement(
      unitId: statement['unit_id'] as String,
      unitLabel: statement['unit_label'] as String,
      advanceBalance: json['advance_balance'] == null
          ? null
          : readDecimal(json, 'advance_balance'),
      ownerName: json['owner_name'] as String?,
      tenantName: json['tenant_name'] as String?,
      decisionNumber: (json['decision_number'] as num?)?.toInt(),
      periodStart: json['period_start'] as String,
      periodEnd: json['period_end'] as String,
      snapshotVersion: json['snapshot_version'] as int,
      snapshotStatus: json['snapshot_status'] as String,
      openingBalance: readDecimal(statement, 'opening_balance'),
      accrued: readDecimal(statement, 'accrued'),
      lateFees: readDecimal(statement, 'late_fees'),
      adjustments: readDecimal(statement, 'adjustments'),
      // Absent in snapshots captured before opening balances existed.
      openingCredit: statement['opening_credit'] == null
          ? Decimal.zero
          : readDecimal(statement, 'opening_credit'),
      paid: readDecimal(statement, 'paid'),
      closingBalance: readDecimal(statement, 'closing_balance'),
      carriedForwardDebts: [
        for (final debt in statement['carried_forward_debts'] as List? ?? [])
          (
            period: debt['period_key'] as String,
            dueDate: debt['due_date'] as String,
            remaining: readDecimal(debt, 'remaining_amount'),
          ),
      ],
    );
  }

  final String unitId;
  /// The flat's owner and tenant today.
  final String? ownerName;
  final String? tenantName;

  /// The assembly decision that made this statement final, when recorded.
  final int? decisionNumber;
  final String unitLabel;
  final String periodStart;
  final String periodEnd;
  final int snapshotVersion;
  final String snapshotStatus;
  final Decimal openingBalance;
  final Decimal accrued;
  final Decimal lateFees;
  final Decimal adjustments;
  final Decimal openingCredit;
  /// Advance held for the flat on the last day of the year.
  final Decimal? advanceBalance;
  final Decimal paid;
  final Decimal closingBalance;
  final List<({String period, String dueDate, Decimal remaining})>
  carriedForwardDebts;
}

enum FiscalYearAuditVote { approve, dissent }

class FiscalYearAuditReport {
  const FiscalYearAuditReport({
    required this.status,
    required this.snapshotVersion,
    required this.noIndependentReview,
    required this.findings,
    required this.signatures,
    this.summary,
    this.figures,
    this.openFindings = const [],
  });

  factory FiscalYearAuditReport.fromJson(Map<String, dynamic> json) =>
      FiscalYearAuditReport(
        figures: switch (json['figures']) {
          final Map<String, dynamic> figures => (
            totalIncome: readDecimal(figures, 'total_income'),
            totalExpense: readDecimal(figures, 'total_expense'),
            netResult: readDecimal(figures, 'net_result'),
            reserveBalance: readDecimal(figures, 'reserve_balance'),
            receivables: readDecimal(figures, 'receivables'),
            debtorCount: figures['debtor_count'] as int,
          ),
          _ => null,
        },
        openFindings: [
          for (final finding in json['open_findings'] as List? ?? [])
            finding as String,
        ],
        status: json['status'] as String,
        snapshotVersion: json['snapshot_version'] as int,
        noIndependentReview: json['no_independent_review'] as bool,
        summary: json['summary'] as String?,
        findings: [
          for (final finding in json['findings'] as List)
            (
              checkId: finding['check_id'] as String? ?? '',
              message: finding['message'] as String,
              blocking: finding['blocking'] as bool,
              resolved: finding['resolved'] as bool,
            ),
        ],
        signatures: [
          for (final signature in json['signatures'] as List)
            (
              signerName:
                  (json['signer_names'] as Map?)?[signature['user_id']]
                      as String? ??
                  signature['email'] as String,
              vote: FiscalYearAuditVote.values.byName(
                (signature['vote'] as String).toLowerCase(),
              ),
              dissentNote: signature['dissent_note'] as String?,
              signedAt: DateTime.tryParse(
                signature['signed_at']?.toString() ?? '',
              ),
            ),
        ],
      );

  final String status;
  final int snapshotVersion;
  final bool noIndependentReview;
  final String? summary;
  final ({
    Decimal totalIncome,
    Decimal totalExpense,
    Decimal netResult,
    Decimal reserveBalance,
    Decimal receivables,
    int debtorCount,
  })?
  figures;

  /// Year-close warnings and findings not yet resolved, ready to print.
  final List<String> openFindings;
  final List<({String checkId, String message, bool blocking, bool resolved})>
  findings;
  final List<
    ({
      String signerName,
      FiscalYearAuditVote vote,
      String? dissentNote,
      DateTime? signedAt,
    })
  >
  signatures;
}

class FiscalYearSettings {
  const FiscalYearSettings({required this.startMonth, this.effectiveOn});

  factory FiscalYearSettings.fromJson(Map<String, dynamic> json) =>
      FiscalYearSettings(
        startMonth: json['start_month'] as int,
        effectiveOn: json['effective_on'] as String?,
      );

  final int startMonth;
  final String? effectiveOn;
}
