import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

/// A new site: no amount, no debt and no accrual in any period (#1741).
///
/// [periodsKnown] must be true once the period list has been received. An
/// empty list that was never loaded (still loading, or the request failed)
/// says nothing about whether the site has billed.
bool hasNothingBilled(
  ComplexCollectionSummary summary,
  List<DuesPeriodItem> periods, {
  required bool periodsKnown,
}) =>
    periodsKnown &&
    summary.totalExpected == Decimal.zero &&
    summary.totalAdvanceBalance == Decimal.zero &&
    summary.totalOpenReceivable == Decimal.zero &&
    periods.every((p) => p.accruedUnitsCount == 0);
