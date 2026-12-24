import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/dues_period_lifecycle.dart';

/// The months still owed, oldest first.
List<DuesLiability> openDues(Iterable<DuesLiability> dues) =>
    dues
        .where(
          (d) => d.status != DebtStatus.paid && d.totalAmount > Decimal.zero,
        )
        .toList()
      ..sort((a, b) => a.dueDate.compareTo(b.dueDate));

/// Everything the resident owes as one liability: the amounts of every open
/// month added up, named by its oldest and newest month. A single open month is
/// returned as it is; `null` when nothing is owed.
DuesLiability? outstandingDues(Iterable<DuesLiability> dues) {
  final open = openDues(dues);
  if (open.isEmpty) return null;
  if (open.length == 1) return open.single;
  Decimal sum(Decimal Function(DuesLiability) pick) =>
      open.fold(Decimal.zero, (total, d) => total + pick(d));
  String title(DuesLiability d) =>
      DuesPeriodLifecycle.monthTitle(d.period, d.periodStatus);
  return open.first.copyWith(
    id: '',
    period: '${title(open.first)} – ${title(open.last)}',
    principalAmount: sum((d) => d.principalAmount),
    delayPenalty: sum((d) => d.delayPenalty),
    totalAmount: sum((d) => d.totalAmount),
    daysOverdue: open.fold<int>(
      0,
      (most, d) => d.daysOverdue > most ? d.daysOverdue : most,
    ),
    status: open.any((d) => d.status == DebtStatus.overdue)
        ? DebtStatus.overdue
        : DebtStatus.pending,
    periodStatus: () => null,
  );
}

/// The home card's liability when [unitId] owes nothing.
DuesLiability noDues(String unitId) => DuesLiability(
  id: '',
  unitId: unitId,
  period: '',
  principalAmount: Decimal.zero,
  delayPenalty: Decimal.zero,
  totalAmount: Decimal.zero,
  dueDate: DateTime.now(),
  daysOverdue: 0,
  status: DebtStatus.paid,
);
