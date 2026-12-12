//! Fiscal year boundaries and Y1–Y6 lifecycle transitions (FY-1, FY-2, FY-5, FY-7).

use chrono::{Datelike, NaiveDate};
use thiserror::Error;

use super::billing_period::BillingPeriod;

#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum FiscalYearState {
    Open,
    Closing,
    Closed,
    Audited,
    Locked,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FiscalYearTransition {
    Y1StartClosing,
    Y2Close,
    Y3Audit,
    Y4Lock,
    Y5Reopen,
    Y6Reject,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Error)]
#[error("The fiscal year transition is not allowed")]
pub struct FiscalYearTransitionError;

impl FiscalYearState {
    /// Applies only the transitions specified by Y1–Y6.
    pub fn transition(
        self,
        command: FiscalYearTransition,
    ) -> Result<Self, FiscalYearTransitionError> {
        match (self, command) {
            (Self::Open, FiscalYearTransition::Y1StartClosing) => Ok(Self::Closing),
            (Self::Closing, FiscalYearTransition::Y2Close) => Ok(Self::Closed),
            (Self::Closed, FiscalYearTransition::Y3Audit) => Ok(Self::Audited),
            (Self::Audited, FiscalYearTransition::Y4Lock) => Ok(Self::Locked),
            (Self::Closed | Self::Audited, FiscalYearTransition::Y5Reopen) => Ok(Self::Open),
            (Self::Audited, FiscalYearTransition::Y6Reject) => Ok(Self::Audited),
            _ => Err(FiscalYearTransitionError),
        }
    }

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Open => "OPEN",
            Self::Closing => "CLOSING",
            Self::Closed => "CLOSED",
            Self::Audited => "AUDITED",
            Self::Locked => "LOCKED",
        }
    }

    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "OPEN" => Some(Self::Open),
            "CLOSING" => Some(Self::Closing),
            "CLOSED" => Some(Self::Closed),
            "AUDITED" => Some(Self::Audited),
            "LOCKED" => Some(Self::Locked),
            _ => None,
        }
    }
}

/// A fiscal year is named by the calendar year in which it ends.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct FiscalYear {
    pub year: i32,
    pub start_month: u8,
    pub start: NaiveDate,
    pub end: NaiveDate,
}

impl FiscalYear {
    pub fn new(year: i32, start_month: u8) -> Option<Self> {
        if !(1900..=2998).contains(&year) || !(1..=12).contains(&start_month) {
            return None;
        }
        let month = u32::from(start_month);
        let start_year = if month == 1 { year } else { year - 1 };
        let start = NaiveDate::from_ymd_opt(start_year, month, 1)?;
        let (end_year, end_month) = if month == 1 {
            (year, 12)
        } else {
            (year, month - 1)
        };
        let next_month = if end_month == 12 { 1 } else { end_month + 1 };
        let next_year = if end_month == 12 {
            end_year + 1
        } else {
            end_year
        };
        let end = NaiveDate::from_ymd_opt(next_year, next_month, 1)?.pred_opt()?;
        Some(Self {
            year,
            start_month,
            start,
            end,
        })
    }

    /// The first year after a setting change may be shorter than twelve months.
    pub fn new_with_effective_start(
        year: i32,
        start_month: u8,
        effective_start: Option<NaiveDate>,
    ) -> Option<Self> {
        let mut fiscal_year = Self::new(year, start_month)?;
        if let Some(start) = effective_start {
            if start <= fiscal_year.start || start > fiscal_year.end {
                return None;
            }
            fiscal_year.start = start;
        }
        Some(fiscal_year)
    }

    pub fn containing(date: NaiveDate, start_month: u8) -> Option<Self> {
        if !(1..=12).contains(&start_month) {
            return None;
        }
        let year = if start_month > 1 && date.month() >= u32::from(start_month) {
            date.year() + 1
        } else {
            date.year()
        };
        Self::new(year, start_month)
    }

    /// Y1 runs the day after the fiscal year ends, independent of scheduler cadence.
    pub fn y1_due_on(self) -> Option<NaiveDate> {
        self.end.succ_opt()
    }
}

impl FiscalYear {
    /// The billing months of this fiscal year, oldest first (FY-7). A short first
    /// year starts with the month that holds its start date.
    pub fn months_between(start: NaiveDate, end: NaiveDate) -> Vec<BillingPeriod> {
        let last = BillingPeriod::of_date(end);
        let mut months = Vec::with_capacity(12);
        let mut month = BillingPeriod::of_date(start);
        while month <= last {
            months.push(month);
            let Some(next) = month.last_day().succ_opt() else {
                break;
            };
            month = BillingPeriod::of_date(next);
        }
        months
    }
}

/// A stored start month that is not a calendar month.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Error)]
#[error("Stored fiscal year start month {0} is not a calendar month")]
pub struct InvalidStartMonth(pub i16);

/// Reads a stored start month. Bad data is an error, never a silent January.
pub fn parse_start_month(raw: i16) -> Result<u8, InvalidStartMonth> {
    u8::try_from(raw)
        .ok()
        .filter(|month| (1..=12).contains(month))
        .ok_or(InvalidStartMonth(raw))
}

/// A stored fiscal year, as the start-month change rule sees it.
#[derive(Debug, Clone, Copy)]
pub struct ExistingFiscalYear {
    pub year: i32,
    pub start_month: u8,
    pub start: NaiveDate,
    pub end: NaiveDate,
    /// `None` for an unrecognised stored state.
    pub state: Option<FiscalYearState>,
}

/// What a permitted change of the fiscal year start month involves.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StartMonthChange {
    /// No fiscal year or billing period exists yet: any day will do.
    Unrestricted,
    /// Today is the boundary on which `year` ends; `stored` indexes its record.
    EndsYear {
        year: FiscalYear,
        stored: Option<usize>,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Error)]
pub enum StartMonthChangeError {
    #[error("Fiscal year start month can change only at a fiscal year boundary")]
    NotAtBoundary,
    #[error("The fiscal year ending today cannot be transitioned")]
    NoYearEndingToday,
    #[error("Fiscal year start month cannot change while another year is OPEN or CLOSING")]
    AnotherYearActive,
    #[error("Fiscal year start month {0} is not a calendar month")]
    NewStartMonthOutOfRange(u8),
    #[error("The first fiscal year under the new start month would end in {0}, a year that already has a fiscal year")]
    FirstYearReusesEndingYear(i32),
}

/// The first fiscal year under `start_month` when the setting takes effect on
/// `effective_start` (FY-7): it starts on the change date and ends with the
/// natural year that contains that date.
pub fn first_year_after_change(start_month: u8, effective_start: NaiveDate) -> Option<FiscalYear> {
    let natural = FiscalYear::containing(effective_start, start_month)?;
    if natural.start == effective_start {
        return Some(natural);
    }
    FiscalYear::new_with_effective_start(natural.year, start_month, Some(effective_start))
}

/// FY-7: whether a site may change its start month today. `years` are the
/// site's stored fiscal years; both persistence paths decide through here.
///
/// A change is refused when the first year under the new month would end in the
/// same calendar year as the year ending today. Fiscal years are named for the
/// calendar year in which they end, so that first year would reuse a number the
/// site has already stored and could never be created.
pub fn plan_start_month_change(
    current_month: u8,
    new_month: u8,
    effective_start: Option<NaiveDate>,
    today: NaiveDate,
    years: &[ExistingFiscalYear],
    has_billing_activity: bool,
) -> Result<StartMonthChange, StartMonthChangeError> {
    if !(1..=12).contains(&new_month) {
        return Err(StartMonthChangeError::NewStartMonthOutOfRange(new_month));
    }
    if years.is_empty() && !has_billing_activity {
        return Ok(StartMonthChange::Unrestricted);
    }
    if today.day() != 1 || today.month() != u32::from(current_month) {
        return Err(StartMonthChangeError::NotAtBoundary);
    }
    let year = today
        .pred_opt()
        .and_then(|previous_day| FiscalYear::containing(previous_day, current_month))
        .and_then(|year| {
            FiscalYear::new_with_effective_start(year.year, current_month, effective_start)
        })
        .filter(|year| year.y1_due_on() == Some(today))
        .ok_or(StartMonthChangeError::NoYearEndingToday)?;
    let stored = years.iter().position(|existing| {
        existing.year == year.year
            && existing.start_month == current_month
            && existing.start == year.start
            && existing.end == year.end
    });
    let another_is_active = years.iter().enumerate().any(|(index, existing)| {
        Some(index) != stored
            && matches!(
                existing.state,
                Some(FiscalYearState::Open | FiscalYearState::Closing)
            )
    });
    if another_is_active {
        return Err(StartMonthChangeError::AnotherYearActive);
    }
    let first = first_year_after_change(new_month, today)
        .ok_or(StartMonthChangeError::NewStartMonthOutOfRange(new_month))?;
    if first.year == year.year || years.iter().any(|existing| existing.year == first.year) {
        return Err(StartMonthChangeError::FirstYearReusesEndingYear(first.year));
    }
    Ok(StartMonthChange::EndsYear { year, stored })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn day(year: i32, month: u32, day: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(year, month, day).expect("valid date")
    }

    #[test]
    fn a_stored_start_month_outside_the_calendar_is_an_error() {
        assert_eq!(parse_start_month(1), Ok(1));
        assert_eq!(parse_start_month(12), Ok(12));
        for raw in [0, 13, -1, 300] {
            assert_eq!(parse_start_month(raw), Err(InvalidStartMonth(raw)));
        }
    }

    #[test]
    fn a_start_month_change_names_the_year_ending_today_and_blocks_other_active_years() {
        let year_2026 = ExistingFiscalYear {
            year: 2026,
            start_month: 1,
            start: day(2026, 1, 1),
            end: day(2026, 12, 31),
            state: Some(FiscalYearState::Open),
        };
        let other = ExistingFiscalYear {
            year: 2028,
            start: day(2028, 1, 1),
            end: day(2028, 12, 31),
            ..year_2026
        };
        let boundary = day(2027, 1, 1);

        assert_eq!(
            plan_start_month_change(1, 4, None, boundary, &[year_2026], false),
            Ok(StartMonthChange::EndsYear {
                year: FiscalYear::new(2026, 1).expect("valid year"),
                stored: Some(0),
            })
        );
        assert_eq!(
            plan_start_month_change(1, 4, None, boundary, &[year_2026, other], false),
            Err(StartMonthChangeError::AnotherYearActive)
        );
        assert_eq!(
            plan_start_month_change(1, 4, None, day(2026, 10, 15), &[], true),
            Err(StartMonthChangeError::NotAtBoundary)
        );
        assert_eq!(
            plan_start_month_change(1, 4, None, day(2026, 10, 15), &[], false),
            Ok(StartMonthChange::Unrestricted)
        );
    }

    #[test]
    // covers: SC-07-12-48
    fn a_change_that_would_reuse_the_ending_year_is_refused() {
        let april_2027 = ExistingFiscalYear {
            year: 2027,
            start_month: 4,
            start: day(2026, 4, 1),
            end: day(2027, 3, 31),
            state: Some(FiscalYearState::Open),
        };
        assert_eq!(
            plan_start_month_change(4, 1, None, day(2027, 4, 1), &[april_2027], false),
            Err(StartMonthChangeError::FirstYearReusesEndingYear(2027))
        );
        assert_eq!(
            plan_start_month_change(4, 5, None, day(2027, 4, 1), &[april_2027], false),
            Err(StartMonthChangeError::FirstYearReusesEndingYear(2027))
        );
        assert_eq!(
            plan_start_month_change(4, 13, None, day(2027, 4, 1), &[april_2027], false),
            Err(StartMonthChangeError::NewStartMonthOutOfRange(13))
        );
    }

    #[test]
    // covers: SC-07-12-48
    fn a_change_to_an_earlier_month_with_a_distinct_first_year_is_allowed() {
        let april_2027 = ExistingFiscalYear {
            year: 2027,
            start_month: 4,
            start: day(2026, 4, 1),
            end: day(2027, 3, 31),
            state: Some(FiscalYearState::Open),
        };
        assert_eq!(
            plan_start_month_change(4, 3, None, day(2027, 4, 1), &[april_2027], false),
            Ok(StartMonthChange::EndsYear {
                year: FiscalYear::new(2027, 4).expect("valid year"),
                stored: Some(0),
            })
        );
        let first = first_year_after_change(1, day(2027, 4, 1)).expect("first year");
        assert_eq!(first.year, 2027);
        assert_eq!(first.start, day(2027, 4, 1));
        assert_eq!(first.end, day(2027, 12, 31));
        let distinct = first_year_after_change(3, day(2027, 4, 1)).expect("first year");
        assert_eq!(distinct.year, 2028);
        assert_eq!(distinct.start, day(2027, 4, 1));
        assert_eq!(distinct.end, day(2028, 2, 29));
    }

    #[test]
    // covers: SC-07-12-45
    fn only_y1_through_y6_transitions_are_allowed() {
        let valid = [
            (
                FiscalYearState::Open,
                FiscalYearTransition::Y1StartClosing,
                FiscalYearState::Closing,
            ),
            (
                FiscalYearState::Closing,
                FiscalYearTransition::Y2Close,
                FiscalYearState::Closed,
            ),
            (
                FiscalYearState::Closed,
                FiscalYearTransition::Y3Audit,
                FiscalYearState::Audited,
            ),
            (
                FiscalYearState::Audited,
                FiscalYearTransition::Y4Lock,
                FiscalYearState::Locked,
            ),
            (
                FiscalYearState::Closed,
                FiscalYearTransition::Y5Reopen,
                FiscalYearState::Open,
            ),
            (
                FiscalYearState::Audited,
                FiscalYearTransition::Y5Reopen,
                FiscalYearState::Open,
            ),
            (
                FiscalYearState::Audited,
                FiscalYearTransition::Y6Reject,
                FiscalYearState::Audited,
            ),
        ];
        for (state, transition, expected) in valid {
            assert_eq!(state.transition(transition), Ok(expected));
        }
        for state in [
            FiscalYearState::Open,
            FiscalYearState::Closing,
            FiscalYearState::Closed,
            FiscalYearState::Audited,
            FiscalYearState::Locked,
        ] {
            for transition in [
                FiscalYearTransition::Y1StartClosing,
                FiscalYearTransition::Y2Close,
                FiscalYearTransition::Y3Audit,
                FiscalYearTransition::Y4Lock,
                FiscalYearTransition::Y5Reopen,
                FiscalYearTransition::Y6Reject,
            ] {
                if let Some((_, _, expected)) =
                    valid.iter().find(|(valid_state, valid_transition, _)| {
                        *valid_state == state && *valid_transition == transition
                    })
                {
                    assert_eq!(state.transition(transition), Ok(*expected));
                } else {
                    assert_eq!(state.transition(transition), Err(FiscalYearTransitionError));
                }
            }
        }
    }

    #[test]
    // covers: SC-07-12-46
    fn fiscal_year_defaults_to_calendar_and_supports_configured_boundaries() {
        let calendar =
            FiscalYear::containing(NaiveDate::from_ymd_opt(2026, 12, 31).unwrap(), 1).unwrap();
        assert_eq!(calendar.start, NaiveDate::from_ymd_opt(2026, 1, 1).unwrap());
        assert_eq!(calendar.end, NaiveDate::from_ymd_opt(2026, 12, 31).unwrap());
        assert_eq!(calendar.y1_due_on(), NaiveDate::from_ymd_opt(2027, 1, 1));

        let april =
            FiscalYear::containing(NaiveDate::from_ymd_opt(2027, 3, 31).unwrap(), 4).unwrap();
        assert_eq!(april.year, 2027);
        assert_eq!(april.start, NaiveDate::from_ymd_opt(2026, 4, 1).unwrap());
        assert_eq!(april.end, NaiveDate::from_ymd_opt(2027, 3, 31).unwrap());
        assert_eq!(april.y1_due_on(), NaiveDate::from_ymd_opt(2027, 4, 1));
        let short = FiscalYear::new_with_effective_start(
            2027,
            4,
            Some(NaiveDate::from_ymd_opt(2027, 1, 1).unwrap()),
        )
        .unwrap();
        assert_eq!(short.start, NaiveDate::from_ymd_opt(2027, 1, 1).unwrap());
        assert_eq!(short.end, NaiveDate::from_ymd_opt(2027, 3, 31).unwrap());
        assert!(FiscalYear::new(2026, 13).is_none());
    }

    #[test]
    fn months_between_follows_the_fiscal_window() {
        let year = FiscalYear::new(2027, 7).expect("fiscal year");
        let keys: Vec<String> = FiscalYear::months_between(year.start, year.end)
            .iter()
            .map(BillingPeriod::key)
            .collect();
        assert_eq!(keys.len(), 12);
        assert_eq!(keys.first().map(String::as_str), Some("2026-07"));
        assert_eq!(keys.last().map(String::as_str), Some("2027-06"));
        let short = NaiveDate::from_ymd_opt(2027, 3, 15).expect("date");
        assert_eq!(FiscalYear::months_between(short, year.end).len(), 4);
    }
}
