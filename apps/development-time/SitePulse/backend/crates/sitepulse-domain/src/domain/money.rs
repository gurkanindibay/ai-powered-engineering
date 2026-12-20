//! The one currency rounding rule of SitePulse: `HALF_EVEN` (banker's rounding)
//! to whole kuruş, as EPIC-01 / STORY-01-01 mandates.
//!
//! Every service and domain rule that rounds a currency amount calls
//! [`round_money`] instead of spelling out a strategy, so the rule cannot drift
//! again. The Dart twin is `roundMoney` in
//! `flutter/packages/sitepulse_domain/lib/domain/models/money_rounding.dart`; both are
//! held to the same midpoint table in
//! `harness/fixtures/financial_cases.json` (`rounding_midpoint_cases`).

use rust_decimal::{Decimal, RoundingStrategy};

/// Decimal places of a currency amount (kuruş).
pub const MONEY_SCALE: u32 = 2;

/// Rounds a currency amount to two decimals, ties to the even digit
/// (`0.015` -> `0.02`, `0.025` -> `0.02`).
#[must_use]
pub fn round_money(value: Decimal) -> Decimal {
    value.round_dp_with_strategy(MONEY_SCALE, RoundingStrategy::MidpointNearestEven)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde::Deserialize;

    #[derive(Deserialize)]
    struct Fixture {
        rounding_midpoint_cases: Vec<Case>,
    }

    #[derive(Deserialize)]
    struct Case {
        input: Decimal,
        expected: Decimal,
    }

    // covers: SC-01-01-01
    #[test]
    fn the_shared_midpoint_table_rounds_half_even() {
        let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../../harness/fixtures/financial_cases.json");
        let text = std::fs::read_to_string(&path).expect("fixture file");
        let fixture: Fixture = serde_json::from_str(&text).expect("valid fixture");
        assert!(!fixture.rounding_midpoint_cases.is_empty());
        for case in fixture.rounding_midpoint_cases {
            assert_eq!(
                round_money(case.input),
                case.expected,
                "round_money({})",
                case.input
            );
        }
    }

    #[test]
    fn midpoints_go_to_the_even_kurus() {
        let d = |s: &str| s.parse::<Decimal>().unwrap();
        assert_eq!(round_money(d("0.005")), d("0.00"));
        assert_eq!(round_money(d("0.015")), d("0.02"));
        assert_eq!(round_money(d("0.025")), d("0.02"));
        assert_eq!(round_money(d("-0.005")), d("0.00"));
        assert_eq!(round_money(d("-0.015")), d("-0.02"));
    }
}
