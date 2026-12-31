import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';

/// One due of a unit that an accrual correction can be requested for.
class DueOption {
  const DueOption({
    required this.unitLabel,
    required this.debtorType,
    required this.debtorName,
    required this.dueId,
    required this.period,
    this.outstanding,
    this.principal,
    this.periodStatus,
    this.lateFee,
    this.paid,
    this.paidPenalty,
  });

  /// The part of [paid] that went to the late fee.
  final Decimal? paidPenalty;

  /// What was paid on an open due, late fee included.
  final Decimal? paid;

  /// Whole late fee charged on an open due.
  final Decimal? lateFee;

  final String unitLabel;
  final String debtorType;
  final String debtorName;
  final String dueId;
  final String period;

  /// Unpaid principal, or null for a settled due.
  final Decimal? outstanding;

  /// Billed principal of an open due: a credit note must stay below it.
  final Decimal? principal;
  final String? periodStatus;
}

/// The open dues of every debtor of the unit, followed by their settled ones.
List<DueOption> dueOptionsOf(ResidentStatement statement) => [
  for (final debtor in statement.debtors) ...[
    for (final item in debtor.openItems)
      DueOption(
        unitLabel: statement.unitLabel,
        debtorType: debtor.debtorType,
        debtorName: debtor.name,
        dueId: item.dueId,
        period: item.period,
        outstanding: item.principalOutstanding,
        principal: item.principalAmount,
        periodStatus: item.periodStatus,
        lateFee: item.chargedPenalty,
        paid: item.paidTotal,
        paidPenalty: item.chargedPenalty == null
            ? null
            : item.chargedPenalty! - item.penaltyOutstanding,
      ),
    for (final entry in debtor.timeline)
      if (entry.outstanding == Decimal.zero)
        DueOption(
          unitLabel: statement.unitLabel,
          debtorType: debtor.debtorType,
          debtorName: debtor.name,
          dueId: entry.dueId,
          period: entry.period,
        ),
  ],
];
