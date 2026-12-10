//! Accountant multi-site assignments, site switching, and per-case contact grants (RL-1, RL-4, CL-3).

use chrono::{Duration, Utc};
use sitepulse_domain::domain::accountant_access::{
    may_access_case_contacts, may_access_site, ContactGrant,
};

use crate::{
    authorization::{same_site, SecurityError, SiteId},
    db::accountant_repository::{AccountantRepository, ContactGrantActor},
    models::{AccountantContactGrant, Role, User, UserSiteRoleRecord},
    services::finance_common::{conflict, invalid, not_found, Caller, FinanceError, FinanceResult},
    state::AppState,
};

const MIN_GRANT_HOURS: i64 = 1;
const MAX_GRANT_HOURS: i64 = 168;

/// Returns every active site assigned to an accountant (including their primary site if accountant).
pub async fn assigned_sites_for_user(
    state: &AppState,
    user: &User,
) -> Result<Vec<String>, SecurityError> {
    let repo = AccountantRepository::for_pool(state.db_pool());
    if let Some(sites) = repo.assigned_sites_for_user(&user.id).await? {
        return Ok(sites);
    }

    let inner = state.inner.read().await;
    Ok(assigned_sites_in_memory(&inner, user))
}

/// Memory-mode helper for `assigned_sites_for_user`.
pub fn assigned_sites_in_memory(inner: &crate::state::AppStateInner, user: &User) -> Vec<String> {
    let mut sites: Vec<String> = Vec::new();
    let mut push_if_active = |site_id: &str| {
        let active = inner
            .sites
            .iter()
            .any(|s| same_site(&s.id, site_id) && s.status == crate::models::SiteStatus::Active);
        if active && !sites.iter().any(|existing| same_site(existing, site_id)) {
            sites.push(site_id.to_string());
        }
    };
    if user.role == Role::Accountant && !user.site_id.is_empty() {
        push_if_active(&user.site_id);
    }
    for assignment in &inner.user_site_roles {
        if assignment.role == Role::Accountant
            && crate::auth::same_id(&assignment.user_id, &user.id)
        {
            push_if_active(&assignment.site_id);
        }
    }
    sites
}

/// Returns whether `site_id` currently has at least one active assigned accountant (CL-3).
pub async fn site_has_accountant(state: &AppState, site_id: &str) -> Result<bool, SecurityError> {
    let repo = AccountantRepository::for_pool(state.db_pool());
    let sid = SiteId::parse(site_id)?.as_i64();
    if let Some(has_accountant) = repo.site_has_accountant(sid).await? {
        return Ok(has_accountant);
    }

    let inner = state.inner.read().await;
    Ok(site_has_accountant_in_memory(&inner, site_id))
}

/// Memory-mode helper for `site_has_accountant`.
/// Note: in-memory `models::dues::User` has no `is_active` field; DB mode filters `u.is_active`.
pub fn site_has_accountant_in_memory(inner: &crate::state::AppStateInner, site_id: &str) -> bool {
    let site_active = inner
        .sites
        .iter()
        .any(|s| same_site(&s.id, site_id) && s.status == crate::models::SiteStatus::Active);
    if !site_active {
        return false;
    }
    let direct = inner
        .users
        .iter()
        .any(|u| u.role == Role::Accountant && same_site(&u.site_id, site_id));
    if direct {
        return true;
    }
    inner.user_site_roles.iter().any(|r| {
        r.role == Role::Accountant
            && same_site(&r.site_id, site_id)
            && inner
                .users
                .iter()
                .any(|u| crate::auth::same_id(&u.id, &r.user_id))
    })
}

/// Assigns an existing active accountant user to `site_id` (RL-1).
pub async fn assign_accountant_site(
    state: &AppState,
    user_id: &str,
    site_id: &str,
) -> Result<(), SecurityError> {
    let sid = SiteId::parse(site_id)?;
    let repo = AccountantRepository::for_pool(state.db_pool());
    repo.assign_accountant_site(user_id, sid.as_i64()).await?;

    let mut inner = state.inner.write().await;
    if !inner
        .sites
        .iter()
        .any(|s| same_site(&s.id, site_id) && s.status == crate::models::SiteStatus::Active)
    {
        return Err(SecurityError::NotFound);
    }
    let Some(user) = inner
        .users
        .iter()
        .find(|u| crate::auth::same_id(&u.id, user_id))
        .cloned()
    else {
        return Err(SecurityError::NotFound);
    };
    if user.role != Role::Accountant {
        return Err(SecurityError::Conflict);
    }
    if !inner.user_site_roles.iter().any(|r| {
        crate::auth::same_id(&r.user_id, &user.id)
            && same_site(&r.site_id, site_id)
            && r.role == Role::Accountant
    }) {
        inner.user_site_roles.push(UserSiteRoleRecord {
            user_id: user.id,
            site_id: sid.as_i64().to_string(),
            role: Role::Accountant,
        });
    }
    Ok(())
}

/// Removes an accountant's assignment from `site_id`.
pub async fn unassign_accountant_site(
    state: &AppState,
    user_id: &str,
    site_id: &str,
) -> Result<(), SecurityError> {
    let sid = SiteId::parse(site_id)?;
    let repo = AccountantRepository::for_pool(state.db_pool());
    repo.unassign_accountant_site(user_id, sid.as_i64()).await?;

    let mut inner = state.inner.write().await;
    inner.user_site_roles.retain(|r| {
        !(crate::auth::same_id(&r.user_id, user_id)
            && same_site(&r.site_id, site_id)
            && r.role == Role::Accountant)
    });
    Ok(())
}

/// Grants time-limited, per-case contact access to an assigned accountant (RL-4).
pub async fn grant_case_contact_access(
    state: &AppState,
    caller: &Caller,
    case_id: i64,
    accountant_id: &str,
    duration_hours: i64,
    reason: &str,
) -> FinanceResult<AccountantContactGrant> {
    if !caller.is_staff() {
        return Err(FinanceError::Forbidden(
            "Only a site manager can grant accountant contact access".to_string(),
        ));
    }
    if !(MIN_GRANT_HOURS..=MAX_GRANT_HOURS).contains(&duration_hours) {
        return Err(invalid(format!(
            "duration_hours must be between {MIN_GRANT_HOURS} and {MAX_GRANT_HOURS}"
        )));
    }
    let clean_reason = reason.trim();
    if clean_reason.len() < 5 {
        return Err(invalid("A reason of at least 5 characters is required"));
    }

    let repo = AccountantRepository::for_pool(state.db_pool());
    let has_pool = repo.has_pool();
    let accountant = {
        let inner = state.inner.read().await;
        let has_case = inner
            .finance
            .cases
            .iter()
            .any(|c| c.id == case_id && same_site(&c.site_id, &caller.site_id));
        if !has_case && !has_pool {
            return Err(not_found("Collection case was not found"));
        }
        inner
            .users
            .iter()
            .find(|u| crate::auth::same_id(&u.id, accountant_id))
            .cloned()
    };

    if let Some(ref user) = accountant {
        if user.role != Role::Accountant {
            return Err(conflict("Target user is not an accountant"));
        }
        let assigned = assigned_sites_for_user(state, user)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let refs: Vec<&str> = assigned.iter().map(String::as_str).collect();
        if !may_access_site(&refs, &caller.site_id) {
            return Err(conflict("Accountant is not assigned to this site"));
        }
    } else if !has_pool {
        return Err(not_found("Accountant user was not found"));
    }

    let now = Utc::now();
    let expires_at = now + Duration::hours(duration_hours);
    let mut grant = AccountantContactGrant {
        id: uuid::Uuid::new_v4().to_string(),
        site_id: caller.site_id.clone(),
        accountant_id: accountant_id.to_string(),
        case_id,
        granted_by: caller.actor(),
        reason: clean_reason.to_string(),
        valid_from: now,
        expires_at,
        revoked_at: None,
        revoked_by: None,
    };

    let actor = ContactGrantActor {
        site_id: &caller.site_id,
        user_id: &caller.user_id,
        role: caller.role.as_str(),
        actor: &caller.actor(),
    };
    if let Some(db_id) = repo
        .insert_contact_grant(
            &actor,
            case_id,
            accountant_id,
            &grant.reason,
            grant.valid_from,
            grant.expires_at,
        )
        .await?
    {
        grant.id = db_id;
    } else {
        let mut inner = state.inner.write().await;
        inner.accountant_contact_grants.push(grant.clone());
    }
    tracing::info!(
        grant_id = %grant.id,
        accountant_id = %grant.accountant_id,
        case_id,
        "ACCOUNTANT_CONTACT_ACCESS_GRANTED"
    );
    Ok(grant)
}

/// Revokes an accountant's contact-data grant for a collection case (RL-4).
pub async fn revoke_case_contact_access(
    state: &AppState,
    caller: &Caller,
    case_id: i64,
    grant_id: &str,
) -> FinanceResult<()> {
    if !caller.is_staff() {
        return Err(FinanceError::Forbidden(
            "Only a site manager can revoke accountant contact access".to_string(),
        ));
    }
    let now = Utc::now();
    let repo = AccountantRepository::for_pool(state.db_pool());
    let actor = ContactGrantActor {
        site_id: &caller.site_id,
        user_id: &caller.user_id,
        role: caller.role.as_str(),
        actor: &caller.actor(),
    };
    let revoked_in_db = repo
        .revoke_contact_grant(&actor, case_id, grant_id, now)
        .await?;

    let mut inner = state.inner.write().await;
    if let Some(grant) = inner.accountant_contact_grants.iter_mut().find(|g| {
        g.id == grant_id && g.case_id == case_id && same_site(&g.site_id, &caller.site_id)
    }) {
        grant.revoked_at = Some(now);
        grant.revoked_by = Some(caller.actor());
    } else if !revoked_in_db {
        return Err(not_found("Contact access grant was not found"));
    }
    drop(inner);
    tracing::info!(grant_id = %grant_id, case_id, "ACCOUNTANT_CONTACT_ACCESS_REVOKED");
    Ok(())
}

/// Returns whether `accountant_id` has an active, matching contact grant for `case_id` on `site_id`.
pub async fn has_active_case_contact_grant(
    state: &AppState,
    accountant_id: &str,
    site_id: &str,
    case_id: i64,
) -> FinanceResult<bool> {
    let repo = AccountantRepository::for_pool(state.db_pool());
    let user = {
        let inner = state.inner.read().await;
        inner
            .users
            .iter()
            .find(|u| crate::auth::same_id(&u.id, accountant_id))
            .cloned()
    };
    let assigned = if let Some(ref u) = user {
        assigned_sites_for_user(state, u)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?
    } else if let Some(sites) = repo
        .assigned_sites_for_user(accountant_id)
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?
    {
        sites
    } else {
        Vec::new()
    };
    let assigned_refs: Vec<&str> = assigned.iter().map(String::as_str).collect();
    let case_str = case_id.to_string();
    let now = Utc::now();

    if let Some(rows) = repo
        .list_case_contact_grants(accountant_id, site_id, case_id)
        .await?
    {
        return Ok(rows.into_iter().any(|(valid_from, expires_at, revoked)| {
            let grant = ContactGrant {
                accountant_id,
                site_id,
                case_id: &case_str,
                valid_from,
                expires_at,
                revoked,
            };
            may_access_case_contacts(
                &assigned_refs,
                accountant_id,
                site_id,
                &case_str,
                &grant,
                now,
            )
        }));
    }

    let inner = state.inner.read().await;
    Ok(inner.accountant_contact_grants.iter().any(|g| {
        let grant = ContactGrant {
            accountant_id: &g.accountant_id,
            site_id: &g.site_id,
            case_id: &g.case_id.to_string(),
            valid_from: g.valid_from,
            expires_at: g.expires_at,
            revoked: g.revoked_at.is_some(),
        };
        may_access_case_contacts(
            &assigned_refs,
            accountant_id,
            site_id,
            &case_str,
            &grant,
            now,
        )
    }))
}

/// Returns whether `accountant_id` has an active contact grant for `case_id` targeting `unit_id`.
pub async fn has_active_unit_contact_grant(
    state: &AppState,
    accountant_id: &str,
    site_id: &str,
    unit_id: &str,
    case_id: Option<i64>,
) -> FinanceResult<bool> {
    let Some(cid) = case_id else {
        return Ok(false);
    };
    let repo = AccountantRepository::for_pool(state.db_pool());
    let unit_matches = {
        let inner = state.inner.read().await;
        inner.finance.cases.iter().any(|c| {
            c.id == cid
                && same_site(&c.site_id, site_id)
                && crate::auth::same_id(&c.unit_id, unit_id)
        })
    };
    if !unit_matches && !repo.has_pool() {
        return Ok(false);
    }
    if let Some(targets) = repo.case_targets_unit(site_id, unit_id, cid).await? {
        if !targets {
            return Ok(false);
        }
    }
    has_active_case_contact_grant(state, accountant_id, site_id, cid).await
}
