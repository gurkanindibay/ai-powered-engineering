//! Which (site, role) pairs an account may act as (#1056).
//!
//! The account's stored role is one profile. Accountant and auditor profiles
//! come from the role rows alone (the stored one has a row too), so removing a
//! row removes the access.

use crate::{
    authorization::{same_site, SecurityError},
    db::professional_repository,
    models::{ManagementTermRecord, Profile, Role, SiteStatus, User},
    state::{AppState, AppStateInner},
};

/// Shown when an account holds no usable profile.
pub const NO_ACCESS: &str = "No site has given this account access yet. Ask the site manager to add you or to record the data processing agreement.";

fn is_professional(role: Role) -> bool {
    matches!(role, Role::Accountant | Role::Auditor)
}

/// Whether `user` holds `role` on the site: the stored role there, or a role row
/// (an owner chosen as auditor has only the row). Person cards cannot sign in or hold a role.
pub fn holds_site_role(inner: &AppStateInner, user: &User, site_id: &str, role: Role) -> bool {
    if user.is_person_card() {
        return false;
    }
    (same_site(&user.site_id, site_id) && user.role == role)
        || inner.user_site_roles.iter().any(|row| {
            row.role == role
                && same_site(&row.site_id, site_id)
                && crate::auth::same_id(&row.user_id, &user.id)
        })
}

/// The login accounts holding the auditor role on a site: the audit board (RL-5).
/// The read model also lists person cards (`person-<id>`), which keep the role
/// name of the invited auditor but cannot sign in, so they are never counted.
pub fn auditor_accounts<'a>(inner: &'a AppStateInner, site_id: &str) -> Vec<&'a User> {
    inner
        .users
        .iter()
        .filter(|user| {
            !user.is_person_card() && holds_site_role(inner, user, site_id, Role::Auditor)
        })
        .collect()
}

/// Accountant and auditor profiles on active sites, in the in-memory store.
/// An accountant profile needs a recorded data processing agreement (RL-4).
pub fn professional_profiles_in_memory(inner: &AppStateInner, user: &User) -> Vec<Profile> {
    let stored = (is_professional(user.role) && !user.site_id.is_empty()).then(|| Profile {
        site_id: user.site_id.clone(),
        role: user.role,
    });
    let rows = inner
        .user_site_roles
        .iter()
        .filter(|row| is_professional(row.role) && crate::auth::same_id(&row.user_id, &user.id))
        .map(|row| Profile {
            site_id: row.site_id.clone(),
            role: row.role,
        });
    let mut profiles: Vec<Profile> = Vec::new();
    for profile in stored.into_iter().chain(rows) {
        let active = inner
            .sites
            .iter()
            .any(|s| same_site(&s.id, &profile.site_id) && s.status == SiteStatus::Active);
        let agreed = profile.role != Role::Accountant
            || inner.accountant_data_agreements.iter().any(|a| {
                crate::auth::same_id(&a.user_id, &user.id)
                    && same_site(&a.site_id, &profile.site_id)
            });
        let known = profiles
            .iter()
            .any(|p| p.role == profile.role && same_site(&p.site_id, &profile.site_id));
        if active && agreed && !known {
            profiles.push(profile);
        }
    }
    profiles
}

/// Every profile of the account, the stored one first.
///
/// # Errors
/// [`SecurityError::Unavailable`] when the role rows cannot be read.
pub async fn held_profiles(state: &AppState, user: &User) -> Result<Vec<Profile>, SecurityError> {
    Ok(held_profiles_with_terms(state, user).await?.0)
}

/// [`held_profiles`] and the management terms it read, so a request check needs
/// no second read.
///
/// # Errors
/// [`SecurityError::Unavailable`] when the role rows or terms cannot be read.
pub(crate) async fn held_profiles_with_terms(
    state: &AppState,
    user: &User,
) -> Result<(Vec<Profile>, Vec<ManagementTermRecord>), SecurityError> {
    if user.role == Role::SaasAdmin {
        return Ok((Vec::new(), Vec::new()));
    }
    let professional = match (state.db_pool(), crate::db::parse_id_to_i64(&user.id)) {
        (Some(pool), Some(id)) => professional_repository::professional_profiles(pool, id)
            .await
            .map(|rows| {
                rows.into_iter()
                    .map(|(site_id, role)| Profile { site_id, role })
                    .collect()
            })
            .map_err(|error| {
                tracing::error!(error = %error, "Profiles could not be read");
                SecurityError::Unavailable
            })?,
        _ => professional_profiles_in_memory(&*state.inner.read().await, user),
    };
    let mut profiles = Vec::new();
    if !is_professional(user.role) && !user.site_id.is_empty() {
        profiles.push(Profile {
            site_id: user.site_id.clone(),
            role: user.role,
        });
    }
    profiles.extend::<Vec<Profile>>(professional);
    let terms = crate::services::management_term_service::terms_around(state, user)
        .await
        .map_err(|error| {
            tracing::error!(error = %error, "Management terms could not be read");
            SecurityError::Unavailable
        })?;
    crate::services::management_term_service::apply_terms(state, user, &terms, &mut profiles).await;
    Ok((profiles, terms))
}

/// The profile a new session starts with: the stored one when it is usable.
pub fn default_profile<'a>(user: &User, profiles: &'a [Profile]) -> Option<&'a Profile> {
    profiles
        .iter()
        .find(|p| p.role == user.role && same_site(&p.site_id, &user.site_id))
        .or_else(|| profiles.first())
}

/// The account as it acts in `profile`: same identity, that site and role.
pub fn acting_as(user: &User, profile: &Profile) -> User {
    User {
        site_id: profile.site_id.clone(),
        role: profile.role,
        ..user.clone()
    }
}
