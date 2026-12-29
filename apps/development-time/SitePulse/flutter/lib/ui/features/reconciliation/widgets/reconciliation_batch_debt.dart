import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

/// A line of the same batch that posts before another one and meets the same
/// flat (#2081). [movedTo] is the debtor role the manager chose for it.
typedef EarlierLine = ({String matchId, Decimal amount, String? movedTo});

/// The lines of [batch], in posting order, ahead of [item] on its flat.
List<EarlierLine> earlierLines(
  Iterable<ReconciliationQueueItem> batch,
  ReconciliationQueueItem item,
  Map<String, String> movedTo, {
  bool Function(ReconciliationQueueItem)? include,
}) {
  final targetUnitId = item.assignedUnitId ?? item.matchedUnitId;
  if (targetUnitId == null || targetUnitId.isEmpty) return const [];
  return [
    for (final line in batch.takeWhile((line) => line.matchId != item.matchId))
      if ((include == null || include(line)) &&
          (line.assignedUnitId ?? line.matchedUnitId) == targetUnitId)
        (
          matchId: line.matchId,
          amount: line.transaction.amount,
          movedTo: movedTo[line.matchId],
        ),
  ];
}

/// What [debtors] still owe once [earlier] lines are posted. A line settles only
/// its payer's role, late fee before principal (TBK 100).
List<UnitDebtQuote> debtorsAfter(
  List<UnitDebtQuote> debtors,
  List<EarlierLine> earlier,
  Map<String, ReconciliationPayer> payerRoles,
) {
  var left = debtors;
  for (final line in earlier) {
    final role =
        line.movedTo ??
        payerRoles[line.matchId]?.role ??
        (left.length == 1 ? left.single.debtorType : null);
    left = [
      for (final debtor in left)
        if (debtor.debtorType != role)
          debtor
        else if (debtor.total > line.amount)
          _paid(debtor, line.amount),
    ];
  }
  return left;
}

UnitDebtQuote _paid(UnitDebtQuote debtor, Decimal amount) {
  final fee = amount < debtor.delayFee ? amount : debtor.delayFee;
  return UnitDebtQuote(
    unitId: debtor.unitId,
    debtorType: debtor.debtorType,
    principal: debtor.principal - (amount - fee),
    delayFee: debtor.delayFee - fee,
    total: debtor.total - amount,
  );
}
