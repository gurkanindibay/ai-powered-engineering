part of 'dashboard_controller.dart';

ComplexCollectionSummary _summarizeFlats(List<FlatPaymentStatus> list) {
  var billed = Decimal.zero;
  var collected = Decimal.zero;
  var remaining = Decimal.zero;
  var advance = Decimal.zero;
  var paid = 0;
  var overdue = 0;
  for (final flat in list) {
    billed += flat.billedAmount;
    collected += flat.collectedAmount;
    advance += flat.advanceBalance;
    if (flat.isPaid && flat.billedAmount > Decimal.zero) paid++;
    if (!flat.isPaid && flat.billedAmount > Decimal.zero) {
      overdue++;
      remaining += flat.amountDue;
    }
  }
  return ComplexCollectionSummary(
    totalExpected: billed,
    totalCollected: collected,
    totalOverdueWithInterest: remaining,
    totalAdvanceBalance: advance,
    paidUnitsCount: paid,
    overdueUnitsCount: overdue,
    totalUnitsCount: list.length,
  );
}
