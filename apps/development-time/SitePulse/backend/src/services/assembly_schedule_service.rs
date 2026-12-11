//! Management-plan assembly schedule settings and escalation warnings (TM-13).

use crate::{
    db::management_term_repository as repo,
    models::{AssemblyScheduleSettings, ManagementTermRecord, Role, BUDGET_INTERIM},
    services::finance_common::FinanceResult,
    state::{AppState, AppStateInner},
};
use chrono::{Datelike, Days, NaiveDate};
use sitepulse_domain::domain::{
    fiscal_year::{FiscalYear, FiscalYearState},
    management_term::assembly_deadline,
    FinanceError,
};

/// The assembly month has begun: name the second meeting date (KMK 29, 30).
const ASSEMBLY_DUE: &str = "ASSEMBLY_DUE";
/// The deadline passed: a second meeting is due within 15 days (KMK 30).
const SECOND_MEETING_DUE: &str = "SECOND_MEETING_DUE";
/// No assembly was held in time (TM-10).
const ASSEMBLY_OVERDUE: &str = "ASSEMBLY_OVERDUE";
/// The provisional budget's three months end within 30 days (KMK 37).
const PROVISIONAL_BUDGET_DUE: &str = "PROVISIONAL_BUDGET_DUE";
/// The provisional budget did not reach the assembly in time (KMK 37).
const PROVISIONAL_BUDGET_OVERDUE: &str = "PROVISIONAL_BUDGET_OVERDUE";

const SECOND_MEETING_DAYS: u64 = 15;
const PROVISIONAL_NOTICE_DAYS: i64 = 30;

fn assembly_held(inner: &AppStateInner, site_id: &str, year: i32) -> bool {
    inner
        .fiscal_year_assembly_decisions
        .iter()
        .any(|d| crate::auth::same_id(&d.site_id, site_id) && d.fiscal_year == year)
}

/// The first fiscal year whose assembly is still to be held: the year of the
/// newest manager term in force, or, on a site without recorded terms, the
/// oldest ended year that is not locked.
fn awaited_year(
    inner: &AppStateInner,
    site_id: &str,
    terms: &[ManagementTermRecord],
    today: NaiveDate,
) -> Option<FiscalYear> {
    let start_month = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, site_id))
        .map_or(1, |site| site.fiscal_year_start_month);
    let from_terms = terms
        .iter()
        .filter(|t| {
            t.role == Role::SiteManager
                && t.starts_on <= today
                && t.ends_before.is_none_or(|end| today < end)
        })
        .map(|t| t.starts_on)
        .max()
        .map(|start| {
            start.year() + i32::from(start_month > 1 && start.month() >= u32::from(start_month))
        });
    let mut number = match from_terms {
        Some(number) => number,
        None if terms.is_empty() => inner
            .fiscal_years
            .iter()
            .filter(|y| {
                crate::auth::same_id(&y.site_id, site_id)
                    && y.end_date < today
                    && y.state != FiscalYearState::Locked
            })
            .map(|y| y.year)
            .min()?,
        None => return None,
    };
    while assembly_held(inner, site_id, number) {
        number += 1;
    }
    FiscalYear::new(number, start_month)
}

/// The day the awaited assembly must have met.
fn awaited_deadline(
    inner: &AppStateInner,
    site_id: &str,
    terms: &[ManagementTermRecord],
    term_years: u8,
    plan_month: Option<u8>,
    today: NaiveDate,
) -> Option<NaiveDate> {
    let year = awaited_year(inner, site_id, terms, today)?;
    assembly_deadline(year.end, term_years, plan_month)
}

/// The assembly deadline, the provisional budget deadline and the warnings
/// the two raise today.
pub(crate) fn deadlines(
    inner: &AppStateInner,
    site_id: &str,
    terms: &[ManagementTermRecord],
    schedule: (u8, Option<u8>),
    today: NaiveDate,
) -> (Option<NaiveDate>, Option<NaiveDate>, Vec<String>) {
    let assembly = awaited_deadline(inner, site_id, terms, schedule.0, schedule.1, today);
    let provisional = provisional_deadline(inner, site_id);
    (
        assembly,
        provisional,
        escalations(today, assembly, provisional),
    )
}

/// The deadline of the provisional budget currently in force, if any.
fn provisional_deadline(inner: &AppStateInner, site_id: &str) -> Option<NaiveDate> {
    inner
        .operating_budgets
        .iter()
        .filter(|b| crate::auth::same_id(&b.site_id, site_id) && b.status == BUDGET_INTERIM)
        .filter_map(|b| b.interim_deadline)
        .min()
}

/// The escalation codes that apply on `today`.
pub(crate) fn escalations(
    today: NaiveDate,
    assembly: Option<NaiveDate>,
    provisional: Option<NaiveDate>,
) -> Vec<String> {
    let mut codes = Vec::new();
    if let Some(deadline) = assembly {
        if today > deadline {
            codes.push(ASSEMBLY_OVERDUE);
            if deadline
                .checked_add_days(Days::new(SECOND_MEETING_DAYS))
                .is_some_and(|last| today <= last)
            {
                codes.push(SECOND_MEETING_DUE);
            }
        } else if (today.year(), today.month()) == (deadline.year(), deadline.month()) {
            codes.push(ASSEMBLY_DUE);
        }
    }
    if let Some(deadline) = provisional {
        if today > deadline {
            codes.push(PROVISIONAL_BUDGET_OVERDUE);
        } else if (deadline - today).num_days() <= PROVISIONAL_NOTICE_DAYS {
            codes.push(PROVISIONAL_BUDGET_DUE);
        }
    }
    codes.into_iter().map(str::to_string).collect()
}

fn unavailable(error: impl std::fmt::Display) -> FinanceError {
    FinanceError::Unavailable(error.to_string())
}

pub async fn assembly_schedule(
    state: &AppState,
    site_id: &str,
) -> FinanceResult<AssemblyScheduleSettings> {
    let stored = repo::AssemblyScheduleRepository::for_pool(state.db_pool())
        .load(site_id)
        .await
        .map_err(unavailable)?;
    if let Some(settings) = stored {
        return Ok(settings);
    }
    Ok(state
        .inner
        .read()
        .await
        .assembly_schedule_settings
        .get(site_id)
        .cloned()
        .unwrap_or_default())
}

pub async fn set_assembly_schedule(
    state: &AppState,
    site_id: &str,
    input: AssemblyScheduleSettings,
) -> FinanceResult<()> {
    let article = input.plan_article.map(|value| value.trim().to_string());
    let valid = match (input.plan_month, article.as_deref()) {
        (None, None) => true,
        (Some(month), Some(value)) => (1..=12).contains(&month) && !value.is_empty(),
        _ => false,
    };
    if !valid {
        return Err(FinanceError::Invalid(
            "A plan month from 1 to 12 and its plan article are required together".into(),
        ));
    }
    let settings = AssemblyScheduleSettings {
        plan_month: input.plan_month,
        plan_article: article,
    };
    repo::AssemblyScheduleRepository::for_pool(state.db_pool())
        .save(site_id, &settings)
        .await
        .map_err(unavailable)?;
    state
        .inner
        .write()
        .await
        .assembly_schedule_settings
        .insert(site_id.to_string(), settings);
    tracing::info!(site_id = %site_id, "ASSEMBLY_SCHEDULE_CHANGED");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn day(y: i32, m: u32, d: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, d).unwrap()
    }

    #[test]
    fn warnings_escalate_from_the_applicable_assembly_date() {
        let deadline = Some(day(2027, 3, 31));
        assert!(escalations(day(2027, 2, 28), deadline, None).is_empty());
        assert_eq!(escalations(day(2027, 3, 1), deadline, None), [ASSEMBLY_DUE]);
        assert_eq!(
            escalations(day(2027, 4, 15), deadline, None),
            [ASSEMBLY_OVERDUE, SECOND_MEETING_DUE]
        );
        assert_eq!(
            escalations(day(2027, 4, 16), deadline, None),
            [ASSEMBLY_OVERDUE]
        );
    }

    #[test]
    fn provisional_budget_warns_before_and_after_its_deadline() {
        let deadline = Some(day(2027, 4, 1));
        assert!(escalations(day(2027, 3, 1), None, deadline).is_empty());
        assert_eq!(
            escalations(day(2027, 3, 2), None, deadline),
            [PROVISIONAL_BUDGET_DUE]
        );
        assert_eq!(
            escalations(day(2027, 4, 1), None, deadline),
            [PROVISIONAL_BUDGET_DUE]
        );
        assert_eq!(
            escalations(day(2027, 4, 2), None, deadline),
            [PROVISIONAL_BUDGET_OVERDUE]
        );
    }
}
