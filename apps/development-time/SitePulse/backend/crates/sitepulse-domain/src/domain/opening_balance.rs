//! Opening balances of a site that joins mid-year (SPEC-010, #1739).

use chrono::{Datelike, Months, NaiveDate};
use rust_decimal::Decimal;
use thiserror::Error;

use super::fiscal_year::{first_year_after_change, FiscalYear};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Error)]
pub enum OpeningError {
    #[error("The opening date must be the first day of a month")]
    NotFirstOfMonth,
    #[error("The opening date cannot be later than the first day of next month")]
    TooLate,
    #[error("The opening date is out of range")]
    OutOfRange,
    #[error("Amounts must be zero or more with at most two decimals")]
    InvalidAmount,
    #[error("The reserve fund cannot exceed the cash and bank money")]
    ReserveExceedsMoney,
    #[error("A debt line needs a principal or a late fee, and a credit line an amount")]
    EmptyLine,
    #[error("The original due date must be before the opening date")]
    DueDateNotBeforeOpening,
    #[error("The original month must be before the opening date")]
    MonthNotBeforeOpening,
}

/// OB-1: the first day of a month, not later than the first day of next month.
pub fn check_opening_date(date: NaiveDate, today: NaiveDate) -> Result<(), OpeningError> {
    if date.day() != 1 {
        return Err(OpeningError::NotFirstOfMonth);
    }
    if !(1900..=2998).contains(&date.year()) {
        return Err(OpeningError::OutOfRange);
    }
    let limit = today
        .with_day(1)
        .and_then(|first| first.checked_add_months(Months::new(1)))
        .ok_or(OpeningError::OutOfRange)?;
    if date > limit {
        return Err(OpeningError::TooLate);
    }
    Ok(())
}

/// OB-4.
pub fn check_amount(amount: Decimal) -> Result<(), OpeningError> {
    if amount < Decimal::ZERO || amount.normalize().scale() > 2 {
        return Err(OpeningError::InvalidAmount);
    }
    // NUMERIC(15,2).
    if amount >= Decimal::from(10_000_000_000_000_i64) {
        return Err(OpeningError::InvalidAmount);
    }
    Ok(())
}

/// The money the site holds on the opening date.
#[derive(Debug, Clone, Copy)]
pub struct OpeningMoney {
    pub cash: Decimal,
    pub bank: Decimal,
    pub reserve: Decimal,
    pub vendor_payables: Decimal,
}

pub fn check_money(money: OpeningMoney) -> Result<(), OpeningError> {
    for amount in [money.cash, money.bank, money.reserve, money.vendor_payables] {
        check_amount(amount)?;
    }
    if money.reserve > money.cash + money.bank {
        return Err(OpeningError::ReserveExceedsMoney);
    }
    Ok(())
}

/// OB-6: an earlier debt of one flat.
pub fn check_debt(
    opening_date: NaiveDate,
    month_first_day: NaiveDate,
    due_date: NaiveDate,
    principal: Decimal,
    late_fee: Decimal,
) -> Result<(), OpeningError> {
    check_amount(principal)?;
    check_amount(late_fee)?;
    if principal + late_fee <= Decimal::ZERO {
        return Err(OpeningError::EmptyLine);
    }
    if due_date >= opening_date {
        return Err(OpeningError::DueDateNotBeforeOpening);
    }
    if month_first_day >= opening_date {
        return Err(OpeningError::MonthNotBeforeOpening);
    }
    Ok(())
}

/// OB-2: the first fiscal year runs from the opening date to the day before the
/// next fiscal-year start.
pub fn first_fiscal_year(opening_date: NaiveDate, start_month: u8) -> Option<FiscalYear> {
    first_year_after_change(start_month, opening_date)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn day(y: i32, m: u32, d: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, d).expect("valid date")
    }

    #[test]
    fn opening_date_is_a_month_start_up_to_next_month() {
        let today = day(2026, 12, 26);
        assert_eq!(check_opening_date(day(2027, 1, 1), today), Ok(()));
        assert_eq!(
            check_opening_date(day(2027, 2, 1), today),
            Err(OpeningError::TooLate)
        );
        assert_eq!(
            check_opening_date(day(2026, 5, 2), today),
            Err(OpeningError::NotFirstOfMonth)
        );
    }

    // covers: SC-07-28-01
    #[test]
    fn first_year_is_short_unless_the_date_starts_a_year() {
        let short = first_fiscal_year(day(2026, 5, 1), 1).expect("year");
        assert_eq!(
            (short.year, short.start, short.end),
            (2026, day(2026, 5, 1), day(2026, 12, 31))
        );
        let full = first_fiscal_year(day(2026, 7, 1), 7).expect("year");
        assert_eq!(
            (full.year, full.start, full.end),
            (2027, day(2026, 7, 1), day(2027, 6, 30))
        );
    }

    #[test]
    fn amounts_and_lines_are_validated() {
        assert!(check_amount(Decimal::new(-1, 2)).is_err());
        assert!(check_amount(Decimal::new(1001, 3)).is_err());
        let money = OpeningMoney {
            cash: Decimal::ONE,
            bank: Decimal::ONE,
            reserve: Decimal::from(3),
            vendor_payables: Decimal::ZERO,
        };
        assert_eq!(check_money(money), Err(OpeningError::ReserveExceedsMoney));
        let d = day(2026, 5, 1);
        assert_eq!(
            check_debt(d, day(2026, 2, 1), d, Decimal::ONE, Decimal::ZERO),
            Err(OpeningError::DueDateNotBeforeOpening)
        );
        assert_eq!(
            check_debt(
                d,
                day(2026, 2, 1),
                day(2026, 2, 10),
                Decimal::ZERO,
                Decimal::ZERO
            ),
            Err(OpeningError::EmptyLine)
        );
    }
}
