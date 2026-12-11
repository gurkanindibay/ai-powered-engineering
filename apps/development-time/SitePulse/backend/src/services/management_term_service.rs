//! Elected management terms (#1007, TM-1–TM-4, TM-7, TM-10, TM-12).
//!
//! A role on a site is *governed* once an election has been recorded for it.
//! From then on only the term dates decide who holds it, so access starts and
//! ends without a manual step. Sites without a recorded election keep their
//! stored roles.

use crate::{
    authorization::{same_site, SiteId},
    db::management_term_repository as repo,
    models::{
        AccountableTerm, ElectionCandidate, ElectionDecision, ElectionOptionsResponse,
        ManagementTermRecord, ManagementTermsResponse, Profile, RecordElectionRequest, Role, User,
        BEFORE_RECORDED_TERMS,
    },
    services::finance_common::{Caller, FinanceResult},
    state::{AppState, AppStateInner},
};
use chrono::{Datelike, NaiveDate};
use sitepulse_domain::domain::{
    fiscal_year::{FiscalYear, FiscalYearState},
    management_term::{ManagementRole, ManagementTerm},
    FinanceError,
};

/// Warning code of an overdue assembly (TM-10); clients localize it.
const OVERDUE_WARNING: &str = "ASSEMBLY_OVERDUE";

fn unavailable(error: impl std::fmt::Display) -> FinanceError {
    FinanceError::Unavailable(error.to_string())
}

fn management_role(role: Role) -> Option<ManagementRole> {
    match role {
        Role::SiteManager => Some(ManagementRole::Manager),
        Role::Auditor => Some(ManagementRole::Auditor),
        _ => None,
    }
}

fn term(record: &ManagementTermRecord) -> Option<ManagementTerm> {
    ManagementTerm::new(
        management_role(record.role)?,
        record.starts_on,
        record.ends_before,
    )
    .ok()
}

fn in_force(record: &ManagementTermRecord, today: NaiveDate) -> bool {
    term(record).is_some_and(|t| t.active_on(today))
}

pub(crate) fn today_for(state: &AppState, inner: &AppStateInner, site_id: &str) -> NaiveDate {
    let timezone = inner
        .sites
        .iter()
        .find(|s| same_site(&s.id, site_id))
        .map_or_else(crate::models::default_site_timezone, |s| s.timezone.clone());
    state.clock.today_in(&timezone)
}

pub(crate) async fn today(state: &AppState, site_id: &str) -> NaiveDate {
    today_for(state, &*state.inner.read().await, site_id)
}

/// Every recorded term of the site.
pub async fn site_terms(
    state: &AppState,
    site_id: &str,
) -> FinanceResult<Vec<ManagementTermRecord>> {
    if let (Some(pool), Ok(site)) = (state.db_pool(), SiteId::parse(site_id)) {
        return repo::site_terms(pool, site.as_i64())
            .await
            .map_err(unavailable);
    }
    Ok(state
        .inner
        .read()
        .await
        .management_terms
        .iter()
        .filter(|t| same_site(&t.site_id, site_id))
        .cloned()
        .collect())
}

/// The terms of every site the account has a place on, read once per request.
///
/// # Errors
/// Returns [`FinanceError::Unavailable`] when the terms cannot be read.
pub(crate) async fn terms_around(
    state: &AppState,
    user: &User,
) -> FinanceResult<Vec<ManagementTermRecord>> {
    if let (Some(pool), Some(id)) = (state.db_pool(), crate::db::parse_id_to_i64(&user.id)) {
        return repo::terms_around_user(pool, id).await.map_err(unavailable);
    }
    Ok(state.inner.read().await.management_terms.clone())
}

/// Ids in office for `role` on `date`; `None` when the role is not governed.
pub(crate) fn holders_on(
    terms: &[ManagementTermRecord],
    role: Role,
    date: NaiveDate,
) -> Option<Vec<String>> {
    let mut of_role = terms.iter().filter(|t| t.role == role).peekable();
    of_role.peek()?;
    Some(
        of_role
            .filter(|t| in_force(t, date))
            .map(|t| t.user_id.clone())
            .collect(),
    )
}

/// Who is `role` on the site on `today`: the term holders once an election is
/// recorded, else the accounts holding the role. A recorded site with no term in
/// force has no holder: there is no fallback to the stored role (TM-2).
pub(crate) fn role_holders<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
    role: Role,
    today: NaiveDate,
) -> Vec<&'a User> {
    let of_site: Vec<_> = inner
        .management_terms
        .iter()
        .filter(|t| same_site(&t.site_id, site_id))
        .cloned()
        .collect();
    let elected = holders_on(&of_site, role, today);
    inner
        .users
        .iter()
        .filter(|u| match &elected {
            Some(ids) => ids.iter().any(|id| crate::auth::same_id(id, &u.id)),
            None => crate::services::profile_service::holds_site_role(inner, u, site_id, role),
        })
        .collect()
}

/// The site's fiscal year `number`, using its recorded start month, and
/// whether it is locked.
fn year_of(inner: &AppStateInner, site_id: &str, number: i32) -> Option<(FiscalYear, bool)> {
    let recorded = inner
        .fiscal_years
        .iter()
        .find(|y| same_site(&y.site_id, site_id) && y.year == number);
    let start_month = recorded.map_or_else(
        || {
            inner
                .sites
                .iter()
                .find(|s| same_site(&s.id, site_id))
                .map_or(1, |s| s.fiscal_year_start_month)
        },
        |y| y.start_month,
    );
    let year = FiscalYear::new(number, start_month)?;
    let locked = recorded.is_some_and(|y| y.state == FiscalYearState::Locked);
    Some((year, locked))
}

/// The year, when the term overlaps it.
fn served(
    inner: &AppStateInner,
    record: &ManagementTermRecord,
    number: i32,
) -> Option<(FiscalYear, bool)> {
    let (year, locked) = year_of(inner, &record.site_id, number)?;
    term(record)?.served_in(&year).then_some((year, locked))
}

/// The fiscal years an ended term overlaps.
fn ended_years(inner: &AppStateInner, record: &ManagementTermRecord) -> Vec<(FiscalYear, bool)> {
    let Some(end) = record.ends_before else {
        return Vec::new();
    };
    (record.starts_on.year()..=end.year() + 1)
        .filter_map(|number| served(inner, record, number))
        .collect()
}

/// The years an account out of office may still work on: those it served in
/// that are not locked yet (TM-3, TM-4).
fn retained_years(
    inner: &AppStateInner,
    terms: &[ManagementTermRecord],
    user_id: &str,
    site_id: &str,
    role: Role,
    today: NaiveDate,
) -> Vec<i32> {
    let mut years: Vec<i32> = terms
        .iter()
        .filter(|t| {
            t.role == role
                && same_site(&t.site_id, site_id)
                && crate::auth::same_id(&t.user_id, user_id)
        })
        .flat_map(|record| {
            let ended = term(record);
            ended_years(inner, record)
                .into_iter()
                .filter(move |(year, locked)| {
                    let state = if *locked {
                        FiscalYearState::Locked
                    } else {
                        FiscalYearState::Open
                    };
                    ended.is_some_and(|t| t.retains_year_close_access(year, state, today))
                })
                .map(|(year, _)| year.year)
        })
        .collect();
    years.sort_unstable();
    years.dedup();
    years
}

/// Applies the term dates to the profiles an account would otherwise hold.
///
pub(crate) async fn apply_terms(
    state: &AppState,
    user: &User,
    terms: &[ManagementTermRecord],
    profiles: &mut Vec<Profile>,
) {
    if terms.is_empty() {
        return;
    }
    let inner = state.inner.read().await;
    let mut seats: Vec<(String, Role)> = profiles
        .iter()
        .map(|p| (p.site_id.clone(), p.role))
        .collect();
    seats.extend(
        terms
            .iter()
            .filter(|t| crate::auth::same_id(&t.user_id, &user.id))
            .map(|t| (t.site_id.clone(), t.role)),
    );
    for (site_id, role) in seats {
        let of_site: Vec<_> = terms
            .iter()
            .filter(|t| same_site(&t.site_id, &site_id))
            .cloned()
            .collect();
        let today = today_for(state, &inner, &site_id);
        let Some(holders) = holders_on(&of_site, role, today) else {
            continue;
        };
        let holds = holders.iter().any(|id| crate::auth::same_id(id, &user.id))
            || !retained_years(&inner, &of_site, &user.id, &site_id, role, today).is_empty();
        let listed = profiles
            .iter()
            .position(|p| p.role == role && same_site(&p.site_id, &site_id));
        match (holds, listed) {
            (true, None) => profiles.push(Profile { site_id, role }),
            (false, Some(index)) => {
                profiles.remove(index);
                // An owner leaving office is still an owner.
                let owns = inner.units.iter().any(|u| {
                    same_site(&u.site_id, &site_id)
                        && u.owner_user_id
                            .as_deref()
                            .is_some_and(|id| crate::auth::same_id(id, &user.id))
                });
                let resident =
                    |p: &Profile| p.role == Role::HomeOwner && same_site(&p.site_id, &site_id);
                if owns && !profiles.iter().any(resident) {
                    profiles.push(Profile {
                        site_id,
                        role: Role::HomeOwner,
                    });
                }
            }
            _ => {}
        }
    }
}

/// `Some(years)` when the account acts in a role it no longer holds and may
/// only work on those fiscal years (TM-3, TM-4).
pub(crate) async fn limited_to_years(
    state: &AppState,
    terms: &[ManagementTermRecord],
    site_id: &str,
    user_id: &str,
    role: Role,
) -> Option<Vec<i32>> {
    management_role(role)?;
    let of_site: Vec<_> = terms
        .iter()
        .filter(|t| same_site(&t.site_id, site_id))
        .cloned()
        .collect();
    let inner = state.inner.read().await;
    let today = today_for(state, &inner, site_id);
    let holders = holders_on(&of_site, role, today)?;
    if holders.iter().any(|id| crate::auth::same_id(id, user_id)) {
        return None;
    }
    Some(retained_years(
        &inner, &of_site, user_id, site_id, role, today,
    ))
}

/// The routes open to an account limited to `years`. This is the whole list:
/// its own sign-in and profile routes under `/api/v1/auth/`, and
/// `/api/v1/fiscal-years/{year}/...` of those years. Everything else, including
/// the fiscal-year list, is refused, so a screen for the outgoing management
/// must work from these routes or extend this list.
pub(crate) fn path_open_to(years: &[i32], path: &str) -> bool {
    path.starts_with("/api/v1/auth/")
        || path
            .strip_prefix("/api/v1/fiscal-years/")
            .and_then(|rest| rest.split('/').next())
            .and_then(|year| year.parse::<i32>().ok())
            .is_some_and(|year| years.contains(&year))
}

/// The auditors entitled to sign `year`: those who served in it (TM-4).
/// `None` when the site has recorded no auditor election.
pub(crate) async fn auditors_of_year(
    state: &AppState,
    site_id: &str,
    year: i32,
) -> FinanceResult<Option<Vec<String>>> {
    let terms = site_terms(state, site_id).await?;
    if !terms.iter().any(|t| t.role == Role::Auditor) {
        return Ok(None);
    }
    let inner = state.inner.read().await;
    let mut ids: Vec<String> = terms
        .iter()
        .filter(|t| t.role == Role::Auditor)
        .filter(|t| served(&inner, t, year).is_some())
        .map(|t| t.user_id.clone())
        .collect();
    ids.sort();
    ids.dedup();
    Ok(Some(ids))
}

/// On a site without recorded elections the accounts holding the manager role
/// are the managers in office (TM-1).
fn stored_managers(
    inner: &AppStateInner,
    site_id: &str,
    year: i32,
    today: NaiveDate,
) -> Vec<AccountableTerm> {
    let Some((year, _)) = year_of(inner, site_id, year) else {
        return Vec::new();
    };
    role_holders(inner, site_id, Role::SiteManager, today)
        .into_iter()
        .map(|user| AccountableTerm {
            user_id: user.id.clone(),
            full_name: user.full_name.clone(),
            role: Role::SiteManager,
            from: year.start,
            to: year.end,
        })
        .collect()
}

/// The managers and auditors accountable for a fiscal year (TM-1).
pub async fn accountable(
    state: &AppState,
    site_id: &str,
    year: i32,
) -> FinanceResult<Vec<AccountableTerm>> {
    let terms = site_terms(state, site_id).await?;
    let today = today(state, site_id).await;
    let inner = state.inner.read().await;
    if terms.is_empty() {
        return Ok(stored_managers(&inner, site_id, year, today));
    }
    Ok(terms
        .iter()
        .filter_map(|record| {
            let (served, _) = served(&inner, record, year)?;
            let last_day = record
                .ends_before
                .and_then(|end| end.pred_opt())
                .map_or(served.end, |end| end.min(served.end));
            Some(AccountableTerm {
                user_id: record.user_id.clone(),
                full_name: inner
                    .users
                    .iter()
                    .find(|u| crate::auth::same_id(&u.id, &record.user_id))
                    .map(|u| u.full_name.clone())
                    .unwrap_or_default(),
                role: record.role,
                from: record.starts_on.max(served.start),
                to: last_day,
            })
        })
        .collect())
}

pub async fn term_years(state: &AppState, site_id: &str) -> FinanceResult<u8> {
    if let (Some(pool), Ok(site)) = (state.db_pool(), SiteId::parse(site_id)) {
        return repo::term_years(pool, site.as_i64())
            .await
            .map_err(unavailable);
    }
    Ok(state
        .inner
        .read()
        .await
        .management_term_years
        .get(site_id)
        .copied()
        .unwrap_or(1))
}

pub async fn set_term_years(state: &AppState, site_id: &str, years: u8) -> FinanceResult<()> {
    if !(1..=2).contains(&years) {
        return Err(FinanceError::Invalid(
            "A management term is one year, or two where the management plan says so".to_string(),
        ));
    }
    if let (Some(pool), Ok(site)) = (state.db_pool(), SiteId::parse(site_id)) {
        repo::save_term_years(pool, site.as_i64(), years)
            .await
            .map_err(unavailable)?;
    }
    state
        .inner
        .write()
        .await
        .management_term_years
        .insert(site_id.to_string(), years);
    tracing::info!(site_id = %site_id, term_years = years, "MANAGEMENT_TERM_YEARS_CHANGED");
    Ok(())
}

use super::assembly_schedule_service::deadlines;
pub use super::assembly_schedule_service::{assembly_schedule, set_assembly_schedule};

/// The terms, the term length and the overdue-assembly warning (TM-10).
pub async fn describe(state: &AppState, site_id: &str) -> FinanceResult<ManagementTermsResponse> {
    let terms = site_terms(state, site_id).await?;
    let term_years = term_years(state, site_id).await?;
    let assembly_schedule = assembly_schedule(state, site_id).await?;
    let today = today(state, site_id).await;
    let inner = state.inner.read().await;
    let (assembly_deadline, provisional_budget_deadline, warnings) = deadlines(
        &inner,
        site_id,
        &terms,
        (term_years, assembly_schedule.plan_month),
        today,
    );
    let assembly_overdue = assembly_deadline.is_some_and(|deadline| today > deadline);
    let names = terms
        .iter()
        .filter_map(|t| {
            let user = inner
                .users
                .iter()
                .find(|u| crate::auth::same_id(&u.id, &t.user_id))?;
            Some((t.user_id.clone(), user.full_name.clone()))
        })
        .collect();
    Ok(ManagementTermsResponse {
        names,
        term_years,
        terms,
        assembly_overdue,
        assembly_deadline,
        assembly_schedule,
        warning: assembly_overdue.then(|| OVERDUE_WARNING.to_string()),
        warnings,
        provisional_budget_deadline,
    })
}

/// A person of the site: an account there, a role there or a unit owner.
fn belongs(inner: &AppStateInner, user: &User, site_id: &str) -> bool {
    same_site(&user.site_id, site_id)
        || inner
            .user_site_roles
            .iter()
            .any(|r| same_site(&r.site_id, site_id) && crate::auth::same_id(&r.user_id, &user.id))
        || inner.units.iter().any(|u| {
            same_site(&u.site_id, site_id)
                && u.owner_user_id
                    .as_deref()
                    .is_some_and(|id| crate::auth::same_id(id, &user.id))
        })
}

fn permits_election(
    inner: &AppStateInner,
    site_id: &str,
    decision: &crate::models::AssemblyDecision,
) -> bool {
    decision.outcome == "ACCEPTED"
        || (decision.outcome == "REJECTED"
            && inner.fiscal_year_assembly_decisions.iter().any(|record| {
                same_site(&record.site_id, site_id)
                    && record.decision_id == decision.id
                    && record.outcome == crate::models::AssemblyDecisionOutcome::Rejected
            }))
}

/// What an election form offers: decisions that can elect and the site's accounts.
/// Residents and owners included: the assembly decides who is elected, so the
/// form does not narrow the choice by role.
pub async fn election_options(state: &AppState, site_id: &str) -> ElectionOptionsResponse {
    let inner = state.inner.read().await;
    let mut decisions: Vec<ElectionDecision> = inner
        .finance
        .decisions
        .iter()
        .filter(|d| same_site(&d.site_id, site_id) && permits_election(&inner, site_id, d))
        .map(|d| ElectionDecision {
            decision_id: d.id,
            decision_number: d.decision_number,
            decided_on: d.decided_on,
            title: d.title.clone(),
        })
        .collect();
    decisions.sort_by_key(|d| std::cmp::Reverse((d.decided_on, d.decision_number)));
    let mut candidates: Vec<ElectionCandidate> = inner
        .users
        .iter()
        .filter(|u| u.role != Role::SaasAdmin && belongs(&inner, u, site_id))
        .map(|u| ElectionCandidate {
            user_id: u.id.clone(),
            full_name: u.full_name.clone(),
        })
        .collect();
    candidates.sort_by(|a, b| a.full_name.cmp(&b.full_name));
    ElectionOptionsResponse {
        decisions,
        candidates,
    }
}

/// Ends the role's open terms on `date` and starts the elected ones. The first
/// election also records whoever held the role until then.
fn elect(
    inner: &AppStateInner,
    terms: &mut Vec<ManagementTermRecord>,
    site_id: &str,
    role: Role,
    elected: &[String],
    date: NaiveDate,
    decision_ref: &str,
) -> FinanceResult<()> {
    if terms.iter().any(|t| t.role == role && t.starts_on >= date) {
        return Err(FinanceError::Conflict(
            "An election on or after this decision's date is already recorded".to_string(),
        ));
    }
    if !terms.iter().any(|t| t.role == role) {
        let day_before = date.pred_opt().unwrap_or(date);
        let timezone = inner
            .sites
            .iter()
            .find(|s| same_site(&s.id, site_id))
            .map_or_else(crate::models::default_site_timezone, |s| s.timezone.clone());
        for user in inner
            .users
            .iter()
            .filter(|u| crate::services::profile_service::holds_site_role(inner, u, site_id, role))
        {
            terms.push(ManagementTermRecord {
                site_id: site_id.to_string(),
                user_id: user.id.clone(),
                role,
                starts_on: crate::domain::clock::local_date(&timezone, user.created_at)
                    .min(day_before),
                ends_before: Some(date),
                decision_ref: BEFORE_RECORDED_TERMS.to_string(),
            });
        }
    }
    for open in terms
        .iter_mut()
        .filter(|t| t.role == role && t.ends_before.is_none_or(|end| end > date))
    {
        open.ends_before = Some(date);
    }
    terms.extend(elected.iter().map(|user_id| ManagementTermRecord {
        site_id: site_id.to_string(),
        user_id: user_id.clone(),
        role,
        starts_on: date,
        ends_before: None,
        decision_ref: decision_ref.to_string(),
    }));
    Ok(())
}

/// Refreshes the read model that notifications and contacts are built from.
pub(crate) fn replace_site_terms(
    inner: &mut AppStateInner,
    site_id: &str,
    terms: Vec<ManagementTermRecord>,
) {
    inner
        .management_terms
        .retain(|t| !same_site(&t.site_id, site_id));
    inner.management_terms.extend(terms);
}

fn concurrent_election() -> FinanceError {
    FinanceError::Conflict("Another election was just recorded; please retry".to_string())
}

/// Computes a site's terms without writing them, so callers can persist the
/// election together with the assembly decision that authorized it.
pub(crate) fn prepare_election(
    inner: &AppStateInner,
    site_id: &str,
    seen: &[ManagementTermRecord],
    managers: &[String],
    auditors: &[String],
    date: NaiveDate,
    decision_number: i32,
) -> FinanceResult<Vec<ManagementTermRecord>> {
    if managers.is_empty() && auditors.is_empty() {
        return Err(FinanceError::Invalid(
            "Name the elected manager or auditor".to_string(),
        ));
    }
    for id in managers.iter().chain(auditors) {
        if !inner
            .users
            .iter()
            .any(|u| crate::auth::same_id(&u.id, id) && belongs(inner, u, site_id))
        {
            return Err(FinanceError::NotFound(
                "The elected person has no account on this site".to_string(),
            ));
        }
    }
    let mut terms = seen.to_vec();
    let reference = format!("Karar No {decision_number}");
    for (role, elected) in [(Role::SiteManager, managers), (Role::Auditor, auditors)] {
        if !elected.is_empty() {
            elect(inner, &mut terms, site_id, role, elected, date, &reference)?;
        }
    }
    let in_office = |role: Role| {
        holders_on(&terms, role, date).unwrap_or_else(|| {
            inner
                .users
                .iter()
                .filter(|u| {
                    crate::services::profile_service::holds_site_role(inner, u, site_id, role)
                })
                .map(|u| u.id.clone())
                .collect()
        })
    };
    let auditing = in_office(Role::Auditor);
    if in_office(Role::SiteManager)
        .iter()
        .any(|id| auditing.iter().any(|a| crate::auth::same_id(a, id)))
    {
        return Err(FinanceError::Conflict(
            "A site manager cannot also be the auditor of the same site".to_string(),
        ));
    }
    Ok(terms)
}

/// Records the election in a decisions-book entry (TM-2). Re-electing someone
/// starts a new term and leaves their access unchanged (TM-7).
pub async fn record_election(
    state: &AppState,
    caller: &Caller,
    request: RecordElectionRequest,
) -> FinanceResult<ManagementTermsResponse> {
    let site_id = caller.site_id.as_str();
    let mut managers = request.manager_user_ids;
    let mut auditors = request.auditor_user_ids;
    for ids in [&mut managers, &mut auditors] {
        ids.sort();
        ids.dedup();
    }
    if managers.is_empty() && auditors.is_empty() {
        return Err(FinanceError::Invalid(
            "Name the elected manager or auditor".to_string(),
        ));
    }

    let seen = site_terms(state, site_id).await?;
    let terms = {
        let inner = state.inner.read().await;
        // The synced read model, also with PostgreSQL: a decision another
        // instance just recorded is not found until this one has reloaded.
        let decision = inner
            .finance
            .decisions
            .iter()
            .find(|d| d.id == request.decision_id && same_site(&d.site_id, site_id))
            .ok_or_else(|| FinanceError::NotFound("Decision was not found".to_string()))?;
        // A Y6 rejection concerns the accounts, not the separate election.
        // Ordinary rejected decisions must still be refused.
        if !permits_election(&inner, site_id, decision) {
            return Err(FinanceError::Conflict(
                "A rejected decision elects nobody".to_string(),
            ));
        }
        prepare_election(
            &inner,
            site_id,
            &seen,
            &managers,
            &auditors,
            decision.decided_on,
            decision.decision_number,
        )?
    };
    if let (Some(pool), Ok(site)) = (state.db_pool(), SiteId::parse(site_id)) {
        let saved = repo::save_election(pool, site.as_i64(), &seen, &terms, &caller.actor())
            .await
            .map_err(unavailable)?;
        if !saved {
            return Err(concurrent_election());
        }
        replace_site_terms(&mut *state.inner.write().await, site_id, terms);
    } else {
        let mut inner = state.inner.write().await;
        let current = inner
            .management_terms
            .iter()
            .filter(|t| same_site(&t.site_id, site_id));
        if !current.eq(seen.iter()) {
            return Err(concurrent_election());
        }
        replace_site_terms(&mut inner, site_id, terms);
    }
    tracing::info!(
        site_id = %site_id,
        decision_id = request.decision_id,
        managers = managers.len(),
        auditors = auditors.len(),
        "MANAGEMENT_ELECTION_RECORDED"
    );
    describe(state, site_id).await
}

#[cfg(test)]
mod tests {
    use super::{holders_on, path_open_to};
    use crate::models::{ManagementTermRecord, Role};
    use chrono::NaiveDate;

    #[test]
    fn a_recorded_role_with_no_term_in_force_has_no_holder() {
        let day = |month| NaiveDate::from_ymd_opt(2026, month, 1).expect("valid date");
        let ended = [ManagementTermRecord {
            site_id: "1".to_string(),
            user_id: "7".to_string(),
            role: Role::SiteManager,
            starts_on: day(1),
            ends_before: Some(day(3)),
            decision_ref: "Karar No 1".to_string(),
        }];
        assert_eq!(
            holders_on(&ended, Role::SiteManager, day(4)),
            Some(Vec::new())
        );
        assert_eq!(holders_on(&ended, Role::Auditor, day(4)), None);
    }

    #[test]
    fn an_outgoing_account_reaches_only_sign_in_and_its_own_years() {
        for open in [
            "/api/v1/auth/me",
            "/api/v1/auth/logout",
            "/api/v1/fiscal-years/2026/management",
            "/api/v1/fiscal-years/2026/audit",
        ] {
            assert!(path_open_to(&[2026], open), "{open} should be open");
        }
        for closed in [
            "/api/v1/fiscal-years",
            "/api/v1/fiscal-years/2027/management",
            "/api/v1/management-terms",
            "/api/v1/notifications",
            "/api/v1/profile",
        ] {
            assert!(!path_open_to(&[2026], closed), "{closed} should be refused");
        }
    }
}
