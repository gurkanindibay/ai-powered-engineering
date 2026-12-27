import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/formatting/json_decimal.dart';

/// Server-reported financial and notification outcome of confirming bank statement matches.
class ReconciliationConfirmOutcome {
  final Decimal? totalAmountCleared;
  final Decimal? debtApplied;
  final Decimal? remainingDebt;
  final Decimal? advanceCredited;
  final String? notificationSummary;

  const ReconciliationConfirmOutcome({
    this.totalAmountCleared,
    this.debtApplied,
    this.remainingDebt,
    this.advanceCredited,
    this.notificationSummary,
  });

  /// True when the response carried the debt/remaining/advance breakdown fields.
  bool get hasBreakdown =>
      debtApplied != null && remainingDebt != null && advanceCredited != null;

  factory ReconciliationConfirmOutcome.fromJson(Map<String, dynamic> json) {
    final summary = json['notification_summary']?.toString();
    return ReconciliationConfirmOutcome(
      totalAmountCleared: readDecimalOrNull(json, 'total_amount_cleared'),
      debtApplied: readDecimalOrNull(json, 'total_debt_applied'),
      remainingDebt: readDecimalOrNull(json, 'total_remaining_debt'),
      advanceCredited: readDecimalOrNull(json, 'total_advance_credited'),
      notificationSummary: summary == null || summary.isEmpty ? null : summary,
    );
  }
}
