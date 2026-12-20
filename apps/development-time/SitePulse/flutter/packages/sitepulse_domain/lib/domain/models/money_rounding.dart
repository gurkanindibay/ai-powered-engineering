import 'package:decimal/decimal.dart';
import 'package:rational/rational.dart';

final Decimal _hundred = Decimal.fromInt(100);
final Rational _half = Rational(BigInt.one, BigInt.two);

/// The one currency rounding rule of SitePulse: `HALF_EVEN` (banker's rounding)
/// to whole kuruş, as EPIC-01 / STORY-01-01 mandates.
///
/// Exact [Decimal] arithmetic only, no `double`. Ties go to the even kuruş
/// (`0.015` -> `0.02`, `0.025` -> `0.02`). The Rust twin is `round_money` in
/// `backend/crates/sitepulse-domain/src/domain/money.rs`; both are held to the
/// same `rounding_midpoint_cases` table in `harness/fixtures/financial_cases.json`.
Decimal roundMoney(Decimal value) => roundMoneyRational(value.toRational());

/// [roundMoney] for an exact [Rational] (a quotient that has no finite decimal
/// expansion), so a near-tie can never be mistaken for a tie by truncation.
Decimal roundMoneyRational(Rational value) {
  final scaled = value * _hundred.toRational();
  var kurus = scaled.floor();
  final comparison = (scaled - Rational(kurus)).compareTo(_half);
  if (comparison > 0 || (comparison == 0 && kurus.isOdd)) {
    kurus += BigInt.one;
  }
  return (Decimal.fromBigInt(kurus) / _hundred).toDecimal();
}
