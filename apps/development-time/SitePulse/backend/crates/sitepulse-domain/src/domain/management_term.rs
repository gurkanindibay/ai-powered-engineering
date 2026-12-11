//! Date boundaries for elected management and fiscal-year accountability (TM-1–TM-4).
//!
//! Terms are half-open: the election date is included and the next election
//! date is excluded. An absent end means the person remains in office.

use chrono::NaiveDate;
use thiserror::Error;

use super::fiscal_year::{FiscalYear, FiscalYearState};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ManagementRole {
    Manager,
    Auditor,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Error)]
pub enum ManagementTermError {
    #[error("The next election must be after the start of the term")]
    InvalidEndDate,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ManagementTerm {
    pub role: ManagementRole,
    pub starts_on: NaiveDate,
    ends_before: Option<NaiveDate>,
}

impl ManagementTerm {
    /// Creates an elected term; an open term remains active until another election.
    ///
    /// # Errors
    /// Returns an error if the next election is not after this election.
    pub fn new(
        role: ManagementRole,
        starts_on: NaiveDate,
        ends_before: Option<NaiveDate>,
    ) -> Result<Self, ManagementTermError> {
        if ends_before.is_some_and(|end| end <= starts_on) {
            return Err(ManagementTermError::InvalidEndDate);
        }
        Ok(Self {
            role,
            starts_on,
            ends_before,
        })
    }

    pub fn active_on(&self, date: NaiveDate) -> bool {
        date >= self.starts_on && self.ends_before.is_none_or(|end| date < end)
    }

    /// Whether this person held the role for at least one day of the year.
    pub fn served_in(&self, year: &FiscalYear) -> bool {
        self.starts_on <= year.end && self.ends_before.is_none_or(|end| end > year.start)
    }

    /// Outgoing managers (TM-3) and auditors, who must still sign their year
    /// (TM-4), retain year-specific access until the year is locked.
    pub fn retains_year_close_access(
        &self,
        year: &FiscalYear,
        state: FiscalYearState,
        today: NaiveDate,
    ) -> bool {
        self.ends_before.is_some_and(|end| today >= end)
            && self.served_in(year)
            && state != FiscalYearState::Locked
    }

    pub fn may_sign_audit(&self, year: &FiscalYear) -> bool {
        self.role == ManagementRole::Auditor && self.served_in(year)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn date(year: i32, month: u32, day: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(year, month, day).expect("valid fixture date")
    }

    #[test]
    fn election_date_transfers_access_and_open_term_does_not_expire() {
        let old = ManagementTerm::new(
            ManagementRole::Manager,
            date(2024, 1, 10),
            Some(date(2025, 1, 10)),
        )
        .expect("valid term");
        let new = ManagementTerm::new(ManagementRole::Manager, date(2025, 1, 10), None)
            .expect("valid term");
        assert!(old.active_on(date(2025, 1, 9)));
        assert!(!old.active_on(date(2025, 1, 10)));
        assert!(new.active_on(date(2025, 1, 10)));
        assert!(new.active_on(date(2030, 1, 10)));
        assert_eq!(
            ManagementTerm::new(
                ManagementRole::Manager,
                date(2025, 1, 10),
                Some(date(2025, 1, 10))
            ),
            Err(ManagementTermError::InvalidEndDate)
        );
    }

    #[test]
    fn year_accountability_respects_both_boundaries() {
        let year = FiscalYear::new(2024, 1).expect("valid year");
        let before = ManagementTerm::new(
            ManagementRole::Auditor,
            date(2023, 1, 1),
            Some(date(2024, 1, 1)),
        )
        .expect("valid term");
        let during = ManagementTerm::new(
            ManagementRole::Auditor,
            date(2024, 12, 31),
            Some(date(2025, 1, 1)),
        )
        .expect("valid term");
        let after = ManagementTerm::new(ManagementRole::Auditor, date(2025, 1, 1), None)
            .expect("valid term");
        assert!(!before.served_in(&year));
        assert!(during.may_sign_audit(&year));
        assert!(!after.may_sign_audit(&year));
    }

    #[test]
    fn outgoing_manager_access_is_limited_to_served_unlocked_year() {
        let year = FiscalYear::new(2024, 1).expect("valid year");
        let other = FiscalYear::new(2026, 1).expect("valid year");
        let manager = ManagementTerm::new(
            ManagementRole::Manager,
            date(2024, 1, 1),
            Some(date(2025, 1, 10)),
        )
        .expect("valid term");
        assert!(!manager.retains_year_close_access(
            &year,
            FiscalYearState::Closing,
            date(2025, 1, 9)
        ));
        assert!(manager.retains_year_close_access(
            &year,
            FiscalYearState::Audited,
            date(2025, 1, 10)
        ));
        assert!(!manager.retains_year_close_access(
            &year,
            FiscalYearState::Locked,
            date(2025, 1, 10)
        ));
        assert!(!manager.retains_year_close_access(
            &other,
            FiscalYearState::Closing,
            date(2026, 1, 10)
        ));
        assert!(!manager.may_sign_audit(&year));
    }
}
