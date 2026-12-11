//! Access of managers and auditors that follows their elected terms
//! (#1007, TM-2–TM-4; #1010, TM-6): who holds a seat today, what an account
//! out of office may still reach, and which routes stay open to it.

use crate::{
    authorization::same_site,
    models::{ManagementTermRecord, Profile, Role, User},
    services::{
        management_handover_service as handover,
        management_term_service::{ended_years, holders_on, management_role, term, today_for},
    },
    state::{AppState, AppStateInner},
};
use chrono::NaiveDate;
use sitepulse_domain::domain::fiscal_year::FiscalYearState;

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
    // An outgoing manager keeps the seat until they acknowledge the handover.
    let owing = handover::pending_sites(state, user).await;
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
            || !retained_years(&inner, &of_site, &user.id, &site_id, role, today).is_empty()
            || (role == Role::SiteManager && owing.iter().any(|s| same_site(s, &site_id)));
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
/// its own sign-in and profile routes under `/api/v1/auth/`, the handover
/// routes under `/api/v1/management-handovers` (which answer only with what
/// names the caller), and `/api/v1/fiscal-years/{year}/...` of those years.
/// Everything else, including the fiscal-year list, is refused, so a screen
/// for the outgoing management must work from these routes or extend this
/// list.
pub(crate) fn path_open_to(years: &[i32], path: &str) -> bool {
    path.starts_with("/api/v1/auth/")
        || path == "/api/v1/management-handovers"
        || path.starts_with("/api/v1/management-handovers/")
        || path
            .strip_prefix("/api/v1/fiscal-years/")
            .and_then(|rest| rest.split('/').next())
            .and_then(|year| year.parse::<i32>().ok())
            .is_some_and(|year| years.contains(&year))
}
