//! Persistent sessions, refresh rotation and current identity resolution.
use crate::{
    auth::{self, Claims},
    authorization::SecurityError,
    models::{Role, User},
    state::AppState,
};
use axum::{extract::State, Extension, Json};
use chrono::{DateTime, Duration, Utc};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use uuid::Uuid;

const REFRESH_SECONDS: i64 = 7 * 24 * 3600;

#[derive(Clone)]
pub struct Session {
    pub id: String,
    pub user_id: String,
    pub version: i64,
    pub fingerprint: String,
    pub expires_at: DateTime<Utc>,
    pub revoked: bool,
    pub stepped_up_at: Option<DateTime<Utc>>,
    pub site_id: String,
    /// The profile in use when it is not the account's stored role (#1056).
    pub active_role: Option<Role>,
}
#[derive(Default)]
pub struct MemorySecurity {
    pub sessions: HashMap<String, Session>,
    pub refresh: HashMap<String, (String, bool)>,
    pub login_attempts: HashMap<String, (std::time::Instant, u32)>,
}
#[derive(Serialize)]
pub struct Credentials {
    pub access_token: String,
    pub refresh_token: String,
    pub expires_in: i64,
    pub token_type: &'static str,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RefreshRequest {
    pub refresh_token: String,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct StepUpRequest {
    pub password: String,
}

fn fingerprint(user: &User) -> String {
    auth::token_digest(&format!(
        "{:?}|{}|{}|{:?}",
        user.role, user.site_id, user.id, user.password_hash
    ))
}

/// Load the identity from authoritative storage, never from a cache after a DB miss.
///
/// # Errors
/// Fails closed on an unavailable dependency or unknown user.
pub async fn user(state: &AppState, id: &str) -> Result<User, SecurityError> {
    if let Some(client) = crate::db::security_connection(state.db_pool()).await? {
        return crate::db::get_user_by_id_from_client(&client, id)
            .await
            .map_err(|_| SecurityError::Unavailable)?
            .ok_or(SecurityError::Unauthenticated);
    }
    state
        .inner
        .read()
        .await
        .users
        .iter()
        .find(|u| u.id == id)
        .cloned()
        .ok_or(SecurityError::Unauthenticated)
}

async fn version(state: &AppState, user: &User) -> Result<i64, SecurityError> {
    if let Some(client) = crate::db::security_connection(state.db_pool()).await? {
        let id =
            crate::db::require_id("user", &user.id).map_err(|_| SecurityError::Unauthenticated)?;
        let row = client
            .query_opt(
                // person-scope: identity — session validation by the authenticated user id
                "SELECT auth_version FROM users WHERE id=$1 AND is_active",
                &[&id],
            )
            .await
            .map_err(|_| SecurityError::Unavailable)?
            .ok_or(SecurityError::Unauthenticated)?;
        return Ok(row.get(0));
    }
    Ok(1)
}

async fn site_active(state: &AppState, user: &User) -> Result<(), SecurityError> {
    if user.role == Role::SaasAdmin {
        return Ok(());
    }
    if let Some(mut conn) = crate::db::security_connection(state.db_pool()).await? {
        let site = crate::db::require_id("site", &user.site_id)
            .map_err(|_| SecurityError::Unauthenticated)?;
        let client = crate::db::begin_tenant_read(&mut conn, site)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        let active = crate::db::site_is_active_from_client(&*client, &user.site_id)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        if !active {
            return Err(SecurityError::Unauthenticated);
        }
    } else if !state.inner.read().await.sites.iter().any(|s| {
        auth::same_id(&s.id, &user.site_id) && matches!(s.status, crate::models::SiteStatus::Active)
    }) {
        return Err(SecurityError::Unauthenticated);
    }
    Ok(())
}

fn mint(
    user: &User,
    session: &Session,
    unit_id: Option<&str>,
) -> Result<Credentials, SecurityError> {
    let refresh_token = format!("{}{}", Uuid::new_v4().simple(), Uuid::new_v4().simple());
    let access_token = auth::issue_session_token(user, &session.id, session.version, unit_id)
        .map_err(|_| SecurityError::Unavailable)?;
    Ok(Credentials {
        access_token,
        refresh_token,
        expires_in: auth::TOKEN_TTL_SECONDS,
        token_type: "Bearer",
    })
}

/// Create a durable session and hashed renewal credential.
///
/// # Errors
/// Returns unavailable if persistence or signing fails.
pub async fn create(
    state: &AppState,
    user: &User,
    unit_id: Option<&str>,
) -> Result<Credentials, SecurityError> {
    // A new session starts in the stored profile, or the first one still usable.
    let acting = if user.role == Role::SaasAdmin {
        user.clone()
    } else {
        let profiles = crate::services::profile_service::held_profiles(state, user).await?;
        let profile = crate::services::profile_service::default_profile(user, &profiles)
            .ok_or(SecurityError::Forbidden)?;
        crate::services::profile_service::acting_as(user, profile)
    };
    let active_role = (acting.role != user.role).then_some(acting.role);
    site_active(state, &acting).await?;
    let session = Session {
        id: Uuid::new_v4().to_string(),
        user_id: user.id.clone(),
        version: version(state, user).await?,
        fingerprint: fingerprint(user),
        expires_at: Utc::now() + Duration::seconds(REFRESH_SECONDS),
        revoked: false,
        stepped_up_at: None,
        site_id: acting.site_id.clone(),
        active_role,
    };
    let result = mint(&acting, &session, unit_id)?;
    crate::audit::identify(&user.id, acting.role.as_str(), &session.id, &acting.site_id);
    let digest = auth::token_digest(&result.refresh_token);
    if let Some(mut client) = crate::db::security_connection(state.db_pool()).await? {
        let user_id =
            crate::db::require_id("user", &user.id).map_err(|_| SecurityError::Unauthenticated)?;
        let site = if user.role == Role::SaasAdmin {
            None
        } else {
            Some(
                crate::db::require_id("site", &acting.site_id)
                    .map_err(|_| SecurityError::Unauthenticated)?,
            )
        };
        let active_role = active_role.map(|role| role.as_str());
        let tx = client
            .transaction()
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        if let Some(site_id) = site {
            crate::db::tx_bind_tenant(&tx, site_id)
                .await
                .map_err(|_| SecurityError::Unavailable)?;
        } else {
            // tenant-guard: platform — SaaS admin session has no site_id.
            crate::db::tx_bind_platform(&tx)
                .await
                .map_err(|_| SecurityError::Unavailable)?;
        }
        let inserted=tx.execute("INSERT INTO auth_sessions(id,user_id,auth_version,site_id,expires_at,active_role) SELECT $1,id,$3,$4,$5,$9 FROM users WHERE id=$2 AND auth_version=$3 AND password_hash IS NOT DISTINCT FROM $6 AND role=$7 AND is_active AND site_id IS NOT DISTINCT FROM $4 AND google_sub IS NOT DISTINCT FROM $8",
            &[&session.id,&user_id,&session.version,&site,&session.expires_at,&user.password_hash,&user.role.as_str(),&user.google_sub,&active_role]).await.map_err(|_|SecurityError::Unavailable)?;
        if inserted != 1 {
            return Err(SecurityError::Unauthenticated);
        }
        tx.execute(
            "INSERT INTO auth_refresh_tokens(digest,session_id,expires_at) VALUES ($1,$2,$3)",
            &[&digest, &session.id, &session.expires_at],
        )
        .await
        .map_err(|_| SecurityError::Unavailable)?;
        tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
    } else {
        let mut store = state.security.lock().await;
        store.refresh.insert(digest, (session.id.clone(), false));
        store.sessions.insert(session.id.clone(), session);
    }
    Ok(result)
}

/// Refuses `path` to an account out of office, outside the years it may still
/// work on (TM-3, TM-4). `years` is the limit [`validate`] found.
///
/// # Errors
/// [`SecurityError::Forbidden`] outside those years.
pub(crate) fn within_term(years: Option<&[i32]>, path: &str) -> Result<(), SecurityError> {
    match years {
        Some(years) if !crate::services::management_term_service::path_open_to(years, path) => {
            Err(SecurityError::Forbidden)
        }
        _ => Ok(()),
    }
}

/// Check a session and refresh the request's identity from current storage.
///
/// # Errors
/// Rejects stale, revoked or expired credentials and unavailable dependencies.
/// The account in the session's profile. A professional profile is checked on
/// every request, so removing it ends open sessions at once.
async fn acting_user(
    state: &AppState,
    user: &User,
    session_site_id: Option<String>,
    active_role: Option<Role>,
) -> Result<(User, Option<Vec<i32>>), SecurityError> {
    let role = active_role.unwrap_or(user.role);
    if active_role.is_none()
        && !matches!(role, Role::Accountant | Role::Auditor | Role::SiteManager)
    {
        return Ok((user.clone(), None));
    }
    let site_id = session_site_id
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| user.site_id.clone());
    let (profiles, terms) =
        crate::services::profile_service::held_profiles_with_terms(state, user).await?;
    let acting = profiles
        .iter()
        .find(|p| p.role == role && crate::authorization::same_site(&p.site_id, &site_id))
        .map(|p| crate::services::profile_service::acting_as(user, p))
        .ok_or(SecurityError::Forbidden)?;
    let years = crate::services::management_term_service::limited_to_years(
        state,
        &terms,
        &acting.site_id,
        &user.id,
        acting.role,
    )
    .await;
    Ok((acting, years))
}
pub async fn validate(
    state: &AppState,
    mut claims: Claims,
) -> Result<(Claims, bool, bool, Option<Vec<i32>>), SecurityError> {
    let user = user(state, &claims.sub).await?;
    let current_version = version(state, &user).await?;
    let (step_up, session_site_id, active_role) = if let Some(client) =
        crate::db::security_connection(state.db_pool()).await?
    {
        let id =
            crate::db::require_id("user", &user.id).map_err(|_| SecurityError::Unauthenticated)?;
        let row = client
                .query_opt(
                    "SELECT stepped_up_at, site_id::text, active_role FROM auth_sessions WHERE id=$1 AND user_id=$2 AND auth_version=$3 AND revoked_at IS NULL AND expires_at>now()",
                    &[&claims.sid, &id, &current_version],
                )
                .await
                .map_err(|_| SecurityError::Unavailable)?
                .ok_or(SecurityError::Unauthenticated)?;
        (
            row.get::<_, Option<DateTime<Utc>>>(0),
            row.get::<_, Option<String>>(1),
            row.get::<_, Option<String>>(2)
                .map(|role| Role::parse(&role))
                .transpose()
                .map_err(|_| SecurityError::Unauthenticated)?,
        )
    } else {
        let store = state.security.lock().await;
        let s = store
            .sessions
            .get(&claims.sid)
            .filter(|s| {
                s.user_id == user.id
                    && !s.revoked
                    && s.expires_at > Utc::now()
                    && s.fingerprint == fingerprint(&user)
            })
            .ok_or(SecurityError::Unauthenticated)?;
        (s.stepped_up_at, Some(s.site_id.clone()), s.active_role)
    };
    if current_version != claims.ver {
        return Err(SecurityError::Unauthenticated);
    }
    claims.sub = user.id.clone();
    claims.email = user.email.clone();
    let (acting, years) = acting_user(state, &user, session_site_id, active_role).await?;
    site_active(state, &acting).await?;
    claims.role = acting.role;
    claims.site_id = if acting.role == Role::SaasAdmin {
        String::new()
    } else {
        acting.site_id.clone()
    };
    claims.unit_id = crate::services::AuthService::new(state.clone())
        .resolve_unit_id(&acting)
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    Ok((
        claims,
        user.must_change_password,
        step_up.is_some_and(|at| at > Utc::now() - Duration::minutes(5)),
        years,
    ))
}

/// Apply the authenticated security operation.
///
/// # Errors
/// Rejects unauthorized requests, invalid state and unavailable persistence.
pub async fn refresh(
    State(state): State<AppState>,
    Json(input): Json<RefreshRequest>,
) -> Result<Json<Credentials>, SecurityError> {
    if input.refresh_token.len() > 256 {
        return Err(SecurityError::Unauthenticated);
    }
    let digest = auth::token_digest(&input.refresh_token);
    if let Some(mut client) = crate::db::security_connection(state.db_pool()).await? {
        // tenant-guard: platform — refresh token lookup before user/site is known.
        let tx = client
            .transaction()
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        crate::db::tx_bind_platform(&tx)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        // person-scope: identity — refresh token validation by session user id
        let row=tx.query_opt("SELECT s.id,s.user_id,s.auth_version,s.expires_at,s.revoked_at,t.consumed_at,u.auth_version,u.is_active FROM auth_refresh_tokens t JOIN auth_sessions s ON s.id=t.session_id JOIN users u ON u.id=s.user_id WHERE t.digest=$1 AND t.expires_at>now() FOR UPDATE OF s,t",&[&digest]).await.map_err(|_|SecurityError::Unavailable)?.ok_or(SecurityError::Unauthenticated)?;
        let sid: String = row.get(0);
        if row.get::<_, Option<DateTime<Utc>>>(5).is_some() {
            tx.execute(
                "UPDATE auth_sessions SET revoked_at=now() WHERE id=$1",
                &[&sid],
            )
            .await
            .map_err(|_| SecurityError::Unavailable)?;
            tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
            return Err(SecurityError::Unauthenticated);
        }
        if row.get::<_, Option<DateTime<Utc>>>(4).is_some()
            || row.get::<_, i64>(2) != row.get::<_, i64>(6)
            || !row.get::<_, bool>(7)
            || row.get::<_, DateTime<Utc>>(3) <= Utc::now()
        {
            return Err(SecurityError::Unauthenticated);
        }
        let id = row.get::<_, i64>(1).to_string();
        // Use the same connection while holding the session lock; no second pool checkout.
        let user_row = tx
            .query_one(
                // person-scope: identity — refresh token validation by session user id
                "SELECT email,role,site_id FROM users WHERE id=$1",
                &[&row.get::<_, i64>(1)],
            )
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        let role = Role::parse(&user_row.get::<_, String>(1))
            .map_err(|_| SecurityError::Unauthenticated)?;
        let site = user_row.get::<_, Option<i64>>(2);
        if role != Role::SaasAdmin {
            let active=tx.query_opt("SELECT 1 FROM sites WHERE id=$1 AND status IN ('ACTIVE','TRIAL') AND deleted_at IS NULL",&[&site]).await.map_err(|_|SecurityError::Unavailable)?.is_some();
            if !active {
                return Err(SecurityError::Unauthenticated);
            }
        }
        let refresh_token = format!("{}{}", Uuid::new_v4().simple(), Uuid::new_v4().simple());
        let token = auth::issue_token_for_session(
            &id,
            &user_row.get::<_, String>(0),
            role,
            &site.map(|s| s.to_string()).unwrap_or_default(),
            None,
            &sid,
            row.get(2),
        )
        .map_err(|_| SecurityError::Unavailable)?;
        tx.execute(
            "UPDATE auth_refresh_tokens SET consumed_at=now() WHERE digest=$1",
            &[&digest],
        )
        .await
        .map_err(|_| SecurityError::Unavailable)?;
        tx.execute(
            "INSERT INTO auth_refresh_tokens(digest,session_id,expires_at) VALUES ($1,$2,$3)",
            &[
                &auth::token_digest(&refresh_token),
                &sid,
                &row.get::<_, DateTime<Utc>>(3),
            ],
        )
        .await
        .map_err(|_| SecurityError::Unavailable)?;
        tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
        return Ok(Json(Credentials {
            access_token: token,
            refresh_token,
            expires_in: auth::TOKEN_TTL_SECONDS,
            token_type: "Bearer",
        }));
    }
    let mut store = state.security.lock().await;
    let (sid, consumed) = store
        .refresh
        .get(&digest)
        .cloned()
        .ok_or(SecurityError::Unauthenticated)?;
    if consumed {
        if let Some(s) = store.sessions.get_mut(&sid) {
            s.revoked = true;
        }
        return Err(SecurityError::Unauthenticated);
    }
    let session = store
        .sessions
        .get(&sid)
        .cloned()
        .filter(|s| !s.revoked && s.expires_at > Utc::now())
        .ok_or(SecurityError::Unauthenticated)?;
    let user = user(&state, &session.user_id).await?;
    site_active(&state, &user).await?;
    if session.fingerprint != fingerprint(&user) {
        return Err(SecurityError::Unauthenticated);
    }
    let result = mint(&user, &session, None)?;
    store.refresh.insert(digest, (sid.clone(), true));
    store
        .refresh
        .insert(auth::token_digest(&result.refresh_token), (sid, false));
    Ok(Json(result))
}

/// Apply the authenticated security operation.
///
/// # Errors
/// Rejects unauthorized requests, invalid state and unavailable persistence.
pub async fn logout(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
) -> Result<Json<serde_json::Value>, SecurityError> {
    revoke(&state, &claims.sub, Some(&claims.sid)).await?;
    Ok(Json(serde_json::json!({"status":"SUCCESS"})))
}
/// Apply the authenticated security operation.
///
/// # Errors
/// Rejects unauthorized requests, invalid state and unavailable persistence.
pub async fn logout_all(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
) -> Result<Json<serde_json::Value>, SecurityError> {
    revoke(&state, &claims.sub, None).await?;
    Ok(Json(serde_json::json!({"status":"SUCCESS"})))
}
/// Revoke one or all sessions belonging to a user.
///
/// # Errors
/// Returns unavailable on persistence failure.
pub async fn revoke(state: &AppState, user: &str, sid: Option<&str>) -> Result<(), SecurityError> {
    if let Some(client) = crate::db::security_connection(state.db_pool()).await? {
        let id = crate::db::require_id("user", user).map_err(|_| SecurityError::Unauthenticated)?;
        client.execute("UPDATE auth_sessions SET revoked_at=now() WHERE user_id=$1 AND ($2::text IS NULL OR id=$2) AND revoked_at IS NULL",&[&id,&sid]).await.map_err(|_|SecurityError::Unavailable)?;
    } else {
        for s in state
            .security
            .lock()
            .await
            .sessions
            .values_mut()
            .filter(|s| s.user_id == user && sid.is_none_or(|id| s.id == id))
        {
            s.revoked = true;
        }
    }
    Ok(())
}
/// Apply the authenticated security operation.
///
/// # Errors
/// Rejects unauthorized requests, invalid state and unavailable persistence.
pub async fn step_up(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
    Json(input): Json<StepUpRequest>,
) -> Result<Json<serde_json::Value>, SecurityError> {
    {
        let mut store = state.security.lock().await;
        store
            .login_attempts
            .retain(|_, (at, _)| at.elapsed().as_secs() < 60);
        let attempt = store
            .login_attempts
            .entry(format!("step-up:{}", claims.sid))
            .or_insert((std::time::Instant::now(), 0));
        attempt.1 += 1;
        if attempt.1 > 10 {
            return Err(SecurityError::RateLimited);
        }
    }
    let user = user(&state, &claims.sub).await?;
    let hash = user.password_hash.ok_or(SecurityError::Unauthenticated)?;
    if input.password.len() > 1024 {
        return Err(SecurityError::Unauthenticated);
    }
    let permit = auth::password_permit()
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    let valid = tokio::task::spawn_blocking(move || {
        let _permit = permit;
        auth::verify_password(&input.password, &hash)
    })
    .await
    .map_err(|_| SecurityError::Unavailable)?;
    if !valid {
        return Err(SecurityError::Unauthenticated);
    }
    if let Some(client) = crate::db::security_connection(state.db_pool()).await? {
        client
            .execute(
                "UPDATE auth_sessions SET stepped_up_at=now() WHERE id=$1 AND revoked_at IS NULL",
                &[&claims.sid],
            )
            .await
            .map_err(|_| SecurityError::Unavailable)?;
    } else if let Some(s) = state.security.lock().await.sessions.get_mut(&claims.sid) {
        s.stepped_up_at = Some(Utc::now());
    }
    Ok(Json(
        serde_json::json!({"status":"SUCCESS","expires_in":300}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct LinkGoogleRequest {
    pub id_token: String,
}
/// Apply the authenticated security operation.
///
/// # Errors
/// Rejects unauthorized requests, invalid state and unavailable persistence.
pub async fn link_google(
    State(state): State<AppState>,
    Extension(claims): Extension<Claims>,
    Json(input): Json<LinkGoogleRequest>,
) -> Result<Json<crate::models::AuthResponse>, SecurityError> {
    if input.id_token.len() > 16384 {
        return Err(SecurityError::BadRequest);
    }
    crate::services::AuthService::new(state)
        .link_google(&claims.sub, &input.id_token)
        .await
        .map(Json)
        .map_err(|_| SecurityError::BadRequest)
}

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
