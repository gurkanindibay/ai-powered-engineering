//! Active site and profile switching for authenticated sessions.

use crate::{
    auth::Claims, authorization::SecurityError, models::Role, security::user, state::AppState,
};
use axum::{extract::State, Extension, Json};
use chrono::Utc;
use serde::{Deserialize, Serialize};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SwitchSiteRequest {
    pub site_id: String,
}

#[derive(Serialize)]
pub struct SwitchSiteResponse {
    pub site_id: String,
}

#[derive(Serialize)]
pub struct AssignedSiteSummary {
    pub site_id: String,
    pub site_name: String,
    pub active: bool,
}

/// Lists active sites assigned to the authenticated user (RL-1).
pub async fn list_assigned_sites(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
) -> Result<Json<Vec<AssignedSiteSummary>>, SecurityError> {
    let user = user(&state, &claims.sub).await?;
    let site_ids = if claims.role == Role::Accountant {
        crate::services::accountant_service::assigned_sites_for_user(&state, &user).await?
    } else if claims.site_id.is_empty() {
        Vec::new()
    } else {
        vec![claims.site_id.clone()]
    };
    let inner = state.inner.read().await;
    let sites = site_ids
        .into_iter()
        .map(|sid| {
            let site_name = inner
                .sites
                .iter()
                .find(|s| crate::authorization::same_site(&s.id, &sid))
                .map(|s| s.name.clone())
                .unwrap_or_else(|| sid.clone());
            let active = crate::authorization::same_site(&claims.site_id, &sid);
            AssignedSiteSummary {
                site_id: sid,
                site_name,
                active,
            }
        })
        .collect();
    Ok(Json(sites))
}

/// Switches the active site for an authenticated accountant's session (RL-1).
///
/// # Errors
/// Rejects non-accountants or sites not assigned to the accountant.
pub async fn switch_site(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
    Json(input): Json<SwitchSiteRequest>,
) -> Result<Json<SwitchSiteResponse>, SecurityError> {
    if claims.role != Role::Accountant {
        return Err(SecurityError::Forbidden);
    }
    let target_sid = crate::authorization::SiteId::parse(&input.site_id)?;
    let target_site_id = target_sid.as_i64().to_string();
    let user = user(&state, &claims.sub).await?;
    let assigned =
        crate::services::accountant_service::assigned_sites_for_user(&state, &user).await?;
    let refs: Vec<&str> = assigned.iter().map(String::as_str).collect();
    if !sitepulse_domain::domain::accountant_access::may_access_site(&refs, &target_site_id) {
        return Err(SecurityError::Forbidden);
    }
    if let Some(mut client) = crate::db::security_connection(state.db_pool()).await? {
        let uid =
            crate::db::require_id("user", &user.id).map_err(|_| SecurityError::Unauthenticated)?;
        let tx = client
            .transaction()
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        // tenant-guard: platform — updates the session's active site_id for a multi-site accountant.
        crate::db::tx_bind_platform(&tx)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        let updated = tx
            .execute(
                "UPDATE auth_sessions SET site_id = $1 WHERE id = $2 AND user_id = $3 AND revoked_at IS NULL AND expires_at > now()",
                &[&target_sid.as_i64(), &claims.sid, &uid],
            )
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        if updated != 1 {
            return Err(SecurityError::Unauthenticated);
        }
        tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
    } else {
        let mut store = state.security.lock().await;
        let session = store
            .sessions
            .get_mut(&claims.sid)
            .filter(|s| s.user_id == user.id && !s.revoked && s.expires_at > Utc::now())
            .ok_or(SecurityError::Unauthenticated)?;
        session.site_id = target_site_id.clone();
    }
    tracing::info!(
        user_id = %user.id,
        site_id = %target_site_id,
        "ACCOUNTANT_SITE_SWITCHED"
    );
    Ok(Json(SwitchSiteResponse {
        site_id: target_site_id,
    }))
}

/// Units of the active site where a resident account keeps a paid history but
/// may no longer live; empty for every other role.
pub async fn list_past_units(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
) -> Result<Json<Vec<crate::models::PastUnitDto>>, SecurityError> {
    if !matches!(
        claims.role,
        crate::models::Role::HomeOwner | crate::models::Role::HomeResident
    ) {
        return Ok(Json(Vec::new()));
    }
    let person_id = user(&state, &claims.sub).await?.person_id;
    let inner = state.inner.read().await;
    Ok(Json(person_id.map_or_else(Vec::new, |person_id| {
        crate::services::resident_units::past_units(&inner, &claims.site_id, person_id)
    })))
}

/// Every (site, role) the signed-in account can act as.
pub async fn list_profiles(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
) -> Result<Json<Vec<crate::models::ProfileSummary>>, SecurityError> {
    let user = user(&state, &claims.sub).await?;
    let profiles = crate::services::profile_service::held_profiles(&state, &user).await?;
    let inner = state.inner.read().await;
    Ok(Json(
        profiles
            .into_iter()
            .map(|profile| crate::models::ProfileSummary {
                site_name: inner
                    .sites
                    .iter()
                    .find(|s| crate::authorization::same_site(&s.id, &profile.site_id))
                    .map(|s| s.name.clone())
                    .unwrap_or_else(|| profile.site_id.clone()),
                active: profile.role == claims.role
                    && crate::authorization::same_site(&claims.site_id, &profile.site_id),
                site_id: profile.site_id,
                role: profile.role,
            })
            .collect(),
    ))
}

/// Move the session to another profile the account holds.
pub async fn switch_profile(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
    Json(input): Json<crate::models::SwitchProfileRequest>,
) -> Result<Json<crate::models::SwitchProfileResponse>, SecurityError> {
    let user = user(&state, &claims.sub).await?;
    let profiles = crate::services::profile_service::held_profiles(&state, &user).await?;
    let profile = profiles
        .iter()
        .find(|p| {
            p.role == input.role && crate::authorization::same_site(&p.site_id, &input.site_id)
        })
        .ok_or(SecurityError::Forbidden)?
        .clone();
    let active_role = (profile.role != user.role).then_some(profile.role);
    if let Some(mut client) = crate::db::security_connection(state.db_pool()).await? {
        let uid =
            crate::db::require_id("user", &user.id).map_err(|_| SecurityError::Unauthenticated)?;
        let site = crate::db::require_id("site", &profile.site_id)
            .map_err(|_| SecurityError::BadRequest)?;
        let tx = client
            .transaction()
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        // tenant-guard: platform — moves one account's session between its own profiles.
        crate::db::tx_bind_platform(&tx)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        let updated = tx
            .execute(
                "UPDATE auth_sessions SET site_id = $1, active_role = $2 WHERE id = $3 AND user_id = $4 AND revoked_at IS NULL AND expires_at > now()",
                &[&site, &active_role.map(|role| role.as_str()), &claims.sid, &uid],
            )
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        if updated != 1 {
            return Err(SecurityError::Unauthenticated);
        }
        tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
    } else {
        let mut store = state.security.lock().await;
        let session = store
            .sessions
            .get_mut(&claims.sid)
            .filter(|s| s.user_id == user.id && !s.revoked && s.expires_at > Utc::now())
            .ok_or(SecurityError::Unauthenticated)?;
        session.site_id = profile.site_id.clone();
        session.active_role = active_role;
    }
    tracing::info!(
        user_id = %user.id,
        site_id = %profile.site_id,
        role = profile.role.as_str(),
        "PROFILE_SWITCHED"
    );
    Ok(Json(crate::models::SwitchProfileResponse {
        site_id: profile.site_id,
        role: profile.role,
    }))
}
