//! Explicit permissions and resource authorization, independent of path prefixes.
use crate::{
    audit_filter::{AuditFilter, RawAuditFilter},
    auth::Claims,
    models::{Permission, Role},
    state::AppState,
};
use axum::{
    extract::{FromRequestParts, Query, State},
    http::{request::Parts, StatusCode},
    response::{IntoResponse, Response},
    Json,
};
use serde::{Deserialize, Serialize};

#[derive(Debug, thiserror::Error)]
pub enum SecurityError {
    #[error("Security context missing")]
    Misconfigured,
    #[error("Authentication required")]
    Unauthenticated,
    #[error("Permission denied")]
    Forbidden,
    #[error("Resource not found")]
    NotFound,
    #[error("Invalid identifier or request")]
    BadRequest,
    #[error("Password change required")]
    PasswordChange,
    #[error("Recent password verification required")]
    StepUp,
    #[error("Security dependency unavailable")]
    Unavailable,
    #[error("Request conflicts with current state")]
    Conflict,
    #[error("The existing person has a different name; select the correct person explicitly")]
    RegistrationPersonNameMismatch,
    #[error("Register an owner for the unit before approving the tenant application")]
    RegistrationOwnerRequired,
    #[error(transparent)]
    RegistrationBeforeVacancy(crate::domain::unit_state::TransitionError),
    #[error("Registration address no longer matches one existing flat")]
    RegistrationInvalidUnit,
    #[error("Too many authentication attempts")]
    RateLimited,
}
impl IntoResponse for SecurityError {
    fn into_response(self) -> Response {
        let (status, code) = match self {
            Self::Misconfigured => (
                StatusCode::INTERNAL_SERVER_ERROR,
                "SECURITY_CONTEXT_MISSING",
            ),
            Self::Unauthenticated => (StatusCode::UNAUTHORIZED, "AUTHENTICATION_REQUIRED"),
            Self::Forbidden => (StatusCode::FORBIDDEN, "PERMISSION_DENIED"),
            Self::NotFound => (StatusCode::NOT_FOUND, "NOT_FOUND"),
            Self::BadRequest => (StatusCode::BAD_REQUEST, "INVALID_REQUEST"),
            Self::PasswordChange => (StatusCode::FORBIDDEN, "PASSWORD_CHANGE_REQUIRED"),
            Self::StepUp => (StatusCode::FORBIDDEN, "STEP_UP_REQUIRED"),
            Self::Unavailable => (StatusCode::SERVICE_UNAVAILABLE, "SECURITY_UNAVAILABLE"),
            Self::Conflict => (StatusCode::CONFLICT, "CONFLICT"),
            Self::RegistrationPersonNameMismatch => {
                (StatusCode::CONFLICT, "REGISTRATION_PERSON_NAME_MISMATCH")
            }
            Self::RegistrationOwnerRequired => {
                (StatusCode::CONFLICT, "REGISTRATION_OWNER_REQUIRED")
            }
            Self::RegistrationBeforeVacancy(_) => (StatusCode::BAD_REQUEST, "INVALID_REQUEST"),
            Self::RegistrationInvalidUnit => (StatusCode::CONFLICT, "REGISTRATION_INVALID_UNIT"),
            Self::RateLimited => (StatusCode::TOO_MANY_REQUESTS, "RATE_LIMITED"),
        };
        let trace_id = format!("req-{}", uuid::Uuid::new_v4());
        let timestamp = chrono::Utc::now();
        let envelope = crate::error::ErrorEnvelope {
            error: crate::error::ErrorBody {
                code: code.to_string(),
                message: self.to_string(),
                details: None,
                trace_id,
                timestamp,
            },
        };
        let mut response = (status, Json(envelope)).into_response();
        if status == StatusCode::UNAUTHORIZED {
            response.headers_mut().insert(
                "www-authenticate",
                axum::http::HeaderValue::from_static("Bearer"),
            );
        }
        if status == StatusCode::TOO_MANY_REQUESTS {
            response
                .headers_mut()
                .insert("retry-after", axum::http::HeaderValue::from_static("60"));
        }
        response
    }
}
#[derive(Clone, Copy, Debug)]
pub enum RoutePolicy {
    Public,
    SelfOnly,
    Require(Permission),
    RequireAny(&'static [Permission]),
    Development,
    DevPublic,
}
#[derive(Clone, Debug)]
pub struct AuthzContext {
    pub claims: Claims,
    pub permissions: Vec<Permission>,
    pub request_id: String,
    /// The caller re-entered their password recently (sensitive actions).
    pub stepped_up: bool,
}
impl AuthzContext {
    /// Require a permission for the currently authorized tenant context.
    ///
    /// # Errors
    /// Rejects missing permission or another tenant's resource.
    pub fn require(&self, permission: Permission, site: &str) -> Result<(), SecurityError> {
        if !self.permissions.contains(&permission) {
            return Err(SecurityError::Forbidden);
        }
        if !same_site(&self.claims.site_id, site) {
            return Err(SecurityError::NotFound);
        }
        Ok(())
    }

    /// Access to one receipt of the session's site. Returns whether the caller
    /// is limited to their own units: a role that reads the books (the auditor,
    /// #1754) reads every receipt of the site.
    ///
    /// # Errors
    /// Rejects a caller with neither permission, or another tenant's site.
    pub fn receipt_access(&self, site: &str) -> Result<bool, SecurityError> {
        if self.permissions.contains(&Permission::UnitRead) {
            self.require(Permission::UnitRead, site)?;
            return Ok(true);
        }
        self.require(Permission::FinanceRead, site)?;
        Ok(false)
    }
}
impl<S: Send + Sync> FromRequestParts<S> for AuthzContext {
    type Rejection = SecurityError;
    async fn from_request_parts(parts: &mut Parts, _: &S) -> Result<Self, Self::Rejection> {
        parts
            .extensions
            .get::<Self>()
            .cloned()
            .ok_or(SecurityError::Misconfigured)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SiteId(i64);
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct UnitId(i64);
fn parse(value: &str, prefixes: &[&str]) -> Result<i64, SecurityError> {
    let raw = prefixes
        .iter()
        .find_map(|p| value.strip_prefix(p))
        .unwrap_or(value);
    raw.parse::<i64>()
        .ok()
        .filter(|id| *id > 0)
        .ok_or(SecurityError::BadRequest)
}
impl SiteId {
    /// Parse a site identifier, rejecting identifiers belonging to another entity.
    ///
    /// # Errors
    /// Rejects malformed, nonpositive and wrong-kind IDs.
    pub fn parse(value: &str) -> Result<Self, SecurityError> {
        parse(value, &["site-"]).map(Self)
    }

    pub fn as_i64(self) -> i64 {
        self.0
    }
}
impl UnitId {
    /// Parse a unit identifier.
    ///
    /// # Errors
    /// Rejects malformed, nonpositive and wrong-kind IDs.
    pub fn parse(value: &str) -> Result<Self, SecurityError> {
        parse(value, &["unit-", "d-"]).map(Self)
    }
}
pub fn same_site(a: &str, b: &str) -> bool {
    matches!((SiteId::parse(a),SiteId::parse(b)),(Ok(x),Ok(y)) if x==y)
}
pub fn same_unit(a: &str, b: &str) -> bool {
    matches!((UnitId::parse(a),UnitId::parse(b)),(Ok(x),Ok(y)) if x==y)
}

/// Authorize a unit using its current parent tenant and caller relationship.
///
/// # Errors
/// Returns a scoped 404 or dependency failure. Never falls back from DB to memory.
pub async fn unit(state: &AppState, claims: &Claims, id: &str) -> Result<(), SecurityError> {
    unit_relationship(state, claims, id, false).await
}

/// How the statement route was authorized for the caller.
///
/// The statement is built from a state read that is separate from the guard's
/// decision, so the decision travels to the handler in the request extensions.
/// A historical grant must never widen into a current holder's section when the
/// liability it was based on no longer produces an open item.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StatementAccess {
    /// The normal current-relationship rule of [`unit`] authorized the caller.
    Current,
    /// Only the historical rule authorized the caller: their remaining tie to
    /// the unit is an outstanding charge, so they may read their own sections.
    Historical,
}

/// Authorize the resident statement of a unit, which is a historical record.
///
/// A current owner, tenant or household member may read it, and so may a former
/// owner or tenant who still owes a charge, has an advance held, or has a
/// receipt or a paid refund of their own on the unit (after a move-out or a
/// sale), because the statement then returns only that person's own lines.
/// Every other unit endpoint keeps the current-relationship rule of [`unit`].
///
/// # Errors
/// Returns a scoped 404 or dependency failure. Never falls back from DB to memory.
pub async fn statement_unit(
    state: &AppState,
    claims: &Claims,
    id: &str,
) -> Result<StatementAccess, SecurityError> {
    // The accountant holds no unit and reads any flat of the assigned site the
    // session is pinned to, read-only (#1742).
    if claims.role == Role::Accountant {
        site_unit(state, claims, id).await?;
        return Ok(StatementAccess::Current);
    }
    match unit(state, claims, id).await {
        Ok(()) => return Ok(StatementAccess::Current),
        Err(SecurityError::NotFound) => {}
        Err(err) => return Err(err),
    }
    let unit_id = UnitId::parse(id)?;
    if let Some(mut conn) = crate::db::security_connection(state.db_pool()).await? {
        let site = SiteId::parse(&claims.site_id)?;
        let user = crate::db::require_id("user", &claims.sub)
            .map_err(|_| SecurityError::Unauthenticated)?;
        let client = crate::db::begin_tenant_read(&mut conn, site.0)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        // `advance_exit_disbursements` is append-only and written only when a payout
        // is approved, so each row is a paid refund (as `has_paid_history`).
        let row = client
            .query_opt(
                "SELECT 1 FROM units u JOIN users actor ON actor.id=$3 \
                 WHERE u.id=$1 AND u.site_id=$2 AND u.deleted_at IS NULL \
                 AND actor.person_id IS NOT NULL AND (EXISTS ( \
                    SELECT 1 FROM dues_liabilities d WHERE d.unit_id=u.id \
                    AND d.liable_person_id=actor.person_id \
                    AND d.status IN ('PENDING','OVERDUE')) OR EXISTS ( \
                    SELECT 1 FROM dues_liability_joint_owners j \
                    JOIN dues_liabilities d ON d.id=j.due_id WHERE d.unit_id=u.id \
                    AND j.owner_person_id=actor.person_id \
                    AND d.status IN ('PENDING','OVERDUE')) OR EXISTS ( \
                    SELECT 1 FROM person_advance_holds h WHERE h.unit_id=u.id \
                    AND h.person_id=actor.person_id AND h.balance > 0) OR EXISTS ( \
                    SELECT 1 FROM payment_receipts r WHERE r.unit_id=u.id AND r.site_id=$2 \
                    AND actor.person_id IN (r.payer_person_id, r.on_behalf_of_person_id)) \
                    OR EXISTS ( \
                    SELECT 1 FROM advance_exit_disbursements x WHERE x.unit_id=u.id \
                    AND x.site_id=$2 AND x.beneficiary_person_id=actor.person_id))",
                &[&unit_id.0, &site.0, &user],
            )
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        return row
            .map(|_| StatementAccess::Historical)
            .ok_or(SecurityError::NotFound);
    }
    let inner = state.inner.read().await;
    let target = inner
        .units
        .iter()
        .find(|u| same_unit(&u.id, id) && same_site(&u.site_id, &claims.site_id))
        .ok_or(SecurityError::NotFound)?;
    let person_id = crate::auth::find_account(&inner.users, &claims.sub).and_then(|u| u.person_id);
    let has_history_on_unit = person_id.is_some_and(|pid| {
        inner.dues.iter().any(|due| {
            same_unit(&due.unit_id, &target.id)
                && due.status.is_collectable()
                && (due.liable_person_id == Some(pid)
                    || inner
                        .joint_liability_owners
                        .get(&due.id)
                        .is_some_and(|owners| owners.iter().any(|o| o.person_id == pid)))
        }) || !inner
            .held_advances_for(&target.id, Some(pid), None)
            .is_empty()
            || inner.has_paid_history(&target.id, pid)
    });
    if has_history_on_unit {
        Ok(StatementAccess::Historical)
    } else {
        Err(SecurityError::NotFound)
    }
}

/// True when the given user currently holds `target` (owner, tenant, or active
/// household member), or holds a staff role.
pub(crate) fn is_current_unit_holder_for(
    inner: &crate::state::AppStateInner,
    target: &crate::models::IndependentUnit,
    role: Role,
    user_id: &str,
    email: &str,
) -> bool {
    if matches!(role, Role::SiteManager | Role::SaasAdmin) {
        return true;
    }
    let person_ref = crate::auth::find_account(&inner.users, user_id)
        .and_then(|u| u.person_id)
        .map(|pid| format!("person-{pid}"));
    let matches_holder = |holder: Option<&str>| {
        holder.is_some_and(|h| {
            h == user_id
                || (h.starts_with("person-") == user_id.starts_with("person-")
                    && crate::auth::same_id(h, user_id))
                || person_ref.as_deref() == Some(h)
        })
    };
    matches_holder(target.owner_user_id.as_deref())
        || matches_holder(target.tenant_user_id.as_deref())
        || inner
            .unit_members
            .get(&target.id)
            .is_some_and(|members| members.iter().any(|m| m.email.eq_ignore_ascii_case(email)))
}

/// True when `claims` currently holds `target` (owner, tenant, or active household member).
pub(crate) fn is_current_unit_holder(
    inner: &crate::state::AppStateInner,
    target: &crate::models::IndependentUnit,
    claims: &Claims,
) -> bool {
    is_current_unit_holder_for(inner, target, claims.role, &claims.sub, &claims.email)
}

/// Authorize paying or disputing an open liability on a unit.
///
/// Current occupants keep normal unit access ([`StatementAccess::Current`]).
/// A former owner or tenant who still owes a collectable charge of their own on
/// the unit keeps [`StatementAccess::Historical`] access so they can settle it.
///
/// # Errors
/// Returns a scoped 404 or dependency failure. Never falls back from DB to memory.
pub async fn payable_unit(
    state: &AppState,
    claims: &Claims,
    id: &str,
) -> Result<StatementAccess, SecurityError> {
    match unit(state, claims, id).await {
        Ok(()) => return Ok(StatementAccess::Current),
        Err(SecurityError::NotFound) => {}
        Err(err) => return Err(err),
    }
    let unit_id = UnitId::parse(id)?;
    if let Some(mut conn) = crate::db::security_connection(state.db_pool()).await? {
        let site = SiteId::parse(&claims.site_id)?;
        let user = crate::db::require_id("user", &claims.sub)
            .map_err(|_| SecurityError::Unauthenticated)?;
        let client = crate::db::begin_tenant_read(&mut conn, site.0)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        let row = client
            .query_opt(
                "SELECT 1 FROM units u JOIN users actor ON actor.id=$3 \
                 WHERE u.id=$1 AND u.site_id=$2 AND u.deleted_at IS NULL \
                 AND actor.person_id IS NOT NULL AND EXISTS ( \
                    SELECT 1 FROM dues_liabilities d WHERE d.unit_id=u.id \
                    AND d.liable_person_id=actor.person_id \
                    AND d.status IN ('PENDING','OVERDUE'))",
                &[&unit_id.0, &site.0, &user],
            )
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        return row
            .map(|_| StatementAccess::Historical)
            .ok_or(SecurityError::NotFound);
    }
    let inner = state.inner.read().await;
    let target = inner
        .units
        .iter()
        .find(|u| same_unit(&u.id, id) && same_site(&u.site_id, &claims.site_id))
        .ok_or(SecurityError::NotFound)?;
    let person_id = crate::auth::find_account(&inner.users, &claims.sub).and_then(|u| u.person_id);
    let owes_on_unit = person_id.is_some_and(|pid| {
        inner.dues.iter().any(|due| {
            same_unit(&due.unit_id, &target.id)
                && due.status.is_collectable()
                && due.liable_person_id == Some(pid)
        })
    });
    if owes_on_unit {
        Ok(StatementAccess::Historical)
    } else {
        Err(SecurityError::NotFound)
    }
}
/// Authorize a unit belonging to the caller's site.
///
/// # Errors
/// Returns a scoped 404 or dependency failure.
pub(crate) async fn site_unit(
    state: &AppState,
    claims: &Claims,
    id: &str,
) -> Result<(), SecurityError> {
    let unit = UnitId::parse(id)?;
    if let Some(mut conn) = crate::db::security_connection(state.db_pool()).await? {
        let site = SiteId::parse(&claims.site_id)?;
        let client = crate::db::begin_tenant_read(&mut conn, site.0)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        return client
            .query_opt(
                "SELECT 1 FROM units WHERE id=$1 AND site_id=$2 AND deleted_at IS NULL",
                &[&unit.0, &site.0],
            )
            .await
            .map_err(|_| SecurityError::Unavailable)?
            .map(|_| ())
            .ok_or(SecurityError::NotFound);
    }
    let inner = state.inner.read().await;
    inner
        .units
        .iter()
        .any(|u| same_unit(&u.id, id) && same_site(&u.site_id, &claims.site_id))
        .then_some(())
        .ok_or(SecurityError::NotFound)
}

/// Apply the authenticated security operation.
///
/// # Errors
/// Rejects unauthorized requests, invalid state and unavailable persistence.
pub async fn owned_unit(state: &AppState, claims: &Claims, id: &str) -> Result<(), SecurityError> {
    unit_relationship(state, claims, id, true).await
}
async fn unit_relationship(
    state: &AppState,
    claims: &Claims,
    id: &str,
    owner_only: bool,
) -> Result<(), SecurityError> {
    let unit = UnitId::parse(id)?;
    if let Some(mut conn) = crate::db::security_connection(state.db_pool()).await? {
        let site = SiteId::parse(&claims.site_id)?;
        let user = crate::db::require_id("user", &claims.sub)
            .map_err(|_| SecurityError::Unauthenticated)?;
        let client = crate::db::begin_tenant_read(&mut conn, site.0)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        let row=client.query_opt("SELECT u.site_id FROM units u JOIN users actor ON actor.id=$3 WHERE u.id=$1 AND u.site_id=$2 AND u.deleted_at IS NULL AND (NOT $5 OR u.owner_person_id=actor.person_id) AND ($6='SITE_MANAGER' OR $4 OR u.owner_person_id=actor.person_id OR u.tenant_person_id=actor.person_id OR EXISTS (SELECT 1 FROM occupancy_members m JOIN unit_occupancies o ON o.id=m.occupancy_id WHERE o.unit_id=u.id AND o.end_date IS NULL AND m.person_id=actor.person_id))",&[&unit.0,&site.0,&user,&claims.is_saas_admin(),&owner_only,&claims.role.as_str()]).await.map_err(|_|SecurityError::Unavailable)?;
        return row.map(|_| ()).ok_or(SecurityError::NotFound);
    }
    let inner = state.inner.read().await;
    let target = inner
        .units
        .iter()
        .find(|u| same_unit(&u.id, id) && same_site(&u.site_id, &claims.site_id))
        .ok_or(SecurityError::NotFound)?;
    if owner_only && target.owner_user_id.as_deref() != Some(&claims.sub) {
        return Err(SecurityError::NotFound);
    }
    let related = target.owner_user_id.as_deref() == Some(&claims.sub)
        || target.tenant_user_id.as_deref() == Some(&claims.sub)
        || inner.unit_members.get(&target.id).is_some_and(|members| {
            members
                .iter()
                .any(|m| m.email.eq_ignore_ascii_case(&claims.email))
        });
    if claims.role == Role::SiteManager || claims.is_saas_admin() || related {
        Ok(())
    } else {
        Err(SecurityError::NotFound)
    }
}

/// Resolve indirect resources before a handler can observe or change them.
///
/// # Errors
/// Fails closed for a missing resource, wrong site or database error.
pub async fn resource(
    state: &AppState,
    claims: &Claims,
    kind: &str,
    id: &str,
) -> Result<(), SecurityError> {
    if let Some(mut conn) = crate::db::security_connection(state.db_pool()).await? {
        let site = SiteId::parse(&claims.site_id)?;
        let client = crate::db::begin_tenant_read(&mut conn, site.0)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        let row=match kind {
            "registration"=>client.query_opt("SELECT site_id FROM pending_registrations WHERE request_id=$1 AND site_id=$2",&[&id,&site.0]).await,
            "project"=>{let id=parse(id,&["cproj-"])?;client.query_opt("SELECT site_id FROM capital_projects WHERE id=$1 AND site_id=$2",&[&id,&site.0]).await},
            "receipt" => {
                let row = client
                    .query_opt(
                        "SELECT r.site_id, r.unit_id, r.payer_person_id, r.on_behalf_of_person_id, r.payer_role \
                         FROM payment_receipts r WHERE (r.id::text = $1 OR r.receipt_number = $1) AND r.site_id = $2",
                        &[&id, &site.0],
                    )
                    .await
                    .map_err(|_| SecurityError::Unavailable)?
                    .ok_or(SecurityError::NotFound)?;
                let unit_id: i64 = row.get(1);
                let payer_person_id: Option<i64> = row.get(2);
                let on_behalf_of_person_id: Option<i64> = row.get(3);
                let payer_role: String = row.get(4);
                let user = crate::db::require_id("user", &claims.sub)
                    .map_err(|_| SecurityError::Unauthenticated)?;
                let actor_row = client
                    .query_opt(
                        // person-scope: identity — the actor is the session user (claims.sub); the receipt itself was fetched with the caller's site
                        "SELECT u.role, u.person_id FROM users AS u WHERE u.id = $1",
                        &[&user],
                    )
                    .await
                    .map_err(|_| SecurityError::Unavailable)?
                    .ok_or(SecurityError::Unauthenticated)?;
                let actor_role: String = actor_row.get(0);
                let actor_person_id: i64 = actor_row.get(1);
                // The receipt is site-scoped. Use the current role so a stale
                // token cannot retain finance-reader access after a role change.
                if matches!(actor_role.as_str(), "AUDITOR" | "ACCOUNTANT") {
                    return Ok(());
                }
                drop(client);
                drop(conn);
                // A former resident keeps their own receipts; ownership is checked below.
                statement_unit(state, claims, &unit_id.to_string()).await?;
                if actor_role != "SITE_MANAGER" && !claims.is_saas_admin() {
                    let allowed = match actor_role.as_str() {
                        "HOME_OWNER" => {
                            if payer_role != "OWNER" && on_behalf_of_person_id != Some(actor_person_id) {
                                false
                            } else if let Some(pid) = payer_person_id {
                                pid == actor_person_id || on_behalf_of_person_id == Some(actor_person_id)
                            } else {
                                false
                            }
                        }
                        "HOME_RESIDENT" => {
                            // Paid on the tenant's behalf: her proof of payment.
                            if on_behalf_of_person_id == Some(actor_person_id) {
                                true
                            } else if payer_role != "TENANT" {
                                false
                            } else if let Some(pid) = payer_person_id {
                                pid == actor_person_id
                            } else {
                                false
                            }
                        }
                        _ => false,
                    };
                    if !allowed {
                        return Err(SecurityError::NotFound);
                    }
                }
                return Ok(());
            }
            "house_type"=>{let id=parse(id,&["ht-"])?;client.query_opt("SELECT site_id FROM house_types WHERE id=$1 AND site_id=$2",&[&id,&site.0]).await},
            _=>return Err(SecurityError::BadRequest),
        }.map_err(|_|SecurityError::Unavailable)?;
        return row.map(|_| ()).ok_or(SecurityError::NotFound);
    }
    let inner = state.inner.read().await;
    let site = match kind {
        "registration" => inner
            .pending_registrations
            .iter()
            .find(|r| r.request_id == id)
            .map(|r| r.site_id.clone()),
        "project" => inner
            .capital_projects
            .iter()
            .find(|r| r.id == id)
            .map(|r| r.site_id.clone()),
        "receipt" => inner
            .payment_receipts
            .iter()
            .find(|r| r.id.to_string() == id || r.receipt_number == id)
            .map(|r| r.site_id.clone()),
        "house_type" => inner
            .house_types
            .iter()
            .find(|r| r.id == id)
            .map(|r| r.site_id.clone()),
        _ => None,
    }
    .ok_or(SecurityError::NotFound)?;
    if !same_site(&site, &claims.site_id) {
        return Err(SecurityError::NotFound);
    }
    if kind == "receipt" {
        if matches!(claims.role, Role::Auditor | Role::Accountant) {
            return Ok(());
        }
        let r = inner
            .payment_receipts
            .iter()
            .find(|r| r.id.to_string() == id || r.receipt_number == id)
            .ok_or(SecurityError::NotFound)?;
        let unit_id = r.unit_id.clone();
        let payer_person_id = r.payer_person_id;
        let on_behalf_of_person_id = r.on_behalf_of_person_id;
        let payer_role = r.payer_role;
        let on_behalf_of_role = r.on_behalf_of_role;
        drop(inner);
        statement_unit(state, claims, &unit_id).await?;
        if !claims.is_site_staff() && !claims.is_saas_admin() {
            let inner = state.inner.read().await;
            let user = crate::auth::find_account(&inner.users, &claims.sub)
                .ok_or(SecurityError::Unauthenticated)?;
            let Some(actor_person_id) = user.person_id else {
                return Err(SecurityError::NotFound);
            };
            let allowed = match claims.role {
                crate::models::Role::HomeOwner => {
                    (payer_role == crate::models::DebtorType::Owner
                        && payer_person_id == Some(actor_person_id))
                        || (on_behalf_of_role == Some(crate::models::DebtorType::Owner)
                            && on_behalf_of_person_id == Some(actor_person_id))
                }
                crate::models::Role::HomeResident => {
                    (payer_role == crate::models::DebtorType::Tenant
                        && payer_person_id == Some(actor_person_id))
                        || on_behalf_of_person_id == Some(actor_person_id)
                }
                _ => false,
            };
            if !allowed {
                return Err(SecurityError::NotFound);
            }
        }
        return Ok(());
    }
    Ok(())
}

#[derive(Deserialize)]
pub struct AuditQuery {
    pub before: Option<i64>,
    pub limit: Option<i64>,
    /// When true, audit-log access events (`AUDIT_LOG_READ`, `AUDIT_LOG_EXPORTED`) are included.
    pub include_access_events: Option<bool>,
    /// Inclusive RFC 3339 start of the date range; requires `to`.
    pub from: Option<String>,
    /// Exclusive RFC 3339 end of the date range; requires `from`.
    pub to: Option<String>,
    pub action: Option<String>,
    /// First segment of the action name, e.g. `PAYMENT`.
    pub action_category: Option<String>,
    pub actor: Option<String>,
    pub outcome: Option<String>,
    pub resource_type: Option<String>,
    pub resource_id: Option<String>,
    /// Site an event belongs to; only narrows the caller's own scope.
    pub scope_site_id: Option<String>,
    /// Export only: `json` (default) or `csv`.
    pub format: Option<String>,
    /// Export only: include `source_ip`, `user_agent` and `session_reference`.
    pub include_sensitive: Option<bool>,
}
/// Apply the authenticated security operation.
///
/// # Errors
/// Rejects unauthorized requests, invalid state and unavailable persistence.
pub async fn audit_events(
    State(state): State<AppState>,
    ctx: AuthzContext,
    path: axum::extract::MatchedPath,
    Query(query): Query<AuditQuery>,
) -> Result<Response, SecurityError> {
    let is_export = path.as_str().ends_with("/export");
    let format = crate::audit_export::ExportFormat::parse(query.format.as_deref())
        .ok_or(SecurityError::BadRequest)?;
    // Sensitive columns need an explicit request and a platform administrator.
    let include_sensitive = is_export && query.include_sensitive.unwrap_or(false);
    if include_sensitive && !ctx.claims.is_saas_admin() {
        return Err(SecurityError::Forbidden);
    }
    let pool = state.db_pool().ok_or(SecurityError::Unavailable)?;
    let mut conn = pool.get().await.map_err(|_| SecurityError::Unavailable)?;
    // Only a platform administrator may read without a site (platform events).
    let site = if ctx.claims.site_id.is_empty() && ctx.claims.is_saas_admin() {
        None
    } else {
        Some(SiteId::parse(&ctx.claims.site_id)?.0)
    };
    let limit = if is_export {
        query
            .limit
            .unwrap_or(crate::audit_export::DEFAULT_EXPORT_ROWS)
            .clamp(1, crate::audit_export::MAX_EXPORT_ROWS)
    } else {
        query.limit.unwrap_or(100).clamp(1, 1000)
    };
    let before = query.before.unwrap_or(i64::MAX);
    // The opt-in filter applies to the list route only; an export keeps every event.
    let include_access = is_export || query.include_access_events.unwrap_or(false);
    let filter = AuditFilter::parse(&RawAuditFilter {
        from: query.from,
        to: query.to,
        action: query.action,
        action_category: query.action_category,
        actor: query.actor,
        outcome: query.outcome,
        resource_type: query.resource_type,
        resource_id: query.resource_id,
        scope_site_id: query.scope_site_id,
    })
    .map_err(|_| SecurityError::BadRequest)?;
    let (predicates, bound) = filter.predicates(5);
    // `actor_name` is the historical person name of the actor inside the event's own tenant;
    // deactivated users keep their name because an audit trail must stay attributable.
    // Only the full name is read, never the email.
    let scope_site = crate::audit_filter::SCOPE_SITE_SQL;
    let sql = format!(
        "SELECT (row_to_json(e)::jsonb || jsonb_build_object('actor_name', \
         (SELECT p.full_name FROM users u JOIN persons p ON p.id = u.person_id \
          WHERE u.id = CASE WHEN e.actor_id ~ '^[0-9]{{1,18}}$' THEN e.actor_id::bigint END \
          AND (u.site_id IS NOT DISTINCT FROM e.site_id \
               OR (u.site_id IS NULL AND e.actor_role = 'SAAS_ADMIN')) LIMIT 1), \
         'scope_site_id', {scope_site}, \
         'resource_name', CASE WHEN e.resource_type='dues_period' THEN \
          (SELECT d.period_name FROM dues_periods d WHERE d.site_id = e.site_id \
           AND d.id = CASE WHEN e.resource_id ~ '^[0-9]{{1,18}}$' THEN e.resource_id::bigint END) END, \
         'site_name', (SELECT s.name FROM sites s WHERE s.id = {scope_site}), \
         'site_deleted', (SELECT s.deleted_at IS NOT NULL FROM sites s WHERE s.id = {scope_site})))::text \
         FROM audit_events e WHERE ($1::bigint IS NULL OR e.site_id IS NOT DISTINCT FROM $1::bigint) AND event_id<$2 AND ($4 OR action NOT IN ('AUDIT_LOG_READ','AUDIT_LOG_EXPORTED')){predicates}{once} ORDER BY event_id DESC LIMIT $3",
        once = crate::audit_filter::ONE_ROW_PER_ACTION_SQL
    );
    let mut params: Vec<&(dyn tokio_postgres::types::ToSql + Sync)> =
        vec![&site, &before, &limit, &include_access];
    for value in &bound {
        params.push(value.as_ref());
    }
    let client = match site {
        Some(site_id) => crate::db::tenant_guard::begin_tenant_tx(&mut conn, site_id).await,
        // tenant-guard: platform — platform events may name any site.
        None => crate::db::tenant_guard::begin_platform_tx(&mut conn).await,
    }
    .map_err(|_| SecurityError::Unavailable)?;
    let rows = client.query(&sql, &params).await.map_err(|error| {
        tracing::error!(%error, "audit event query failed");
        SecurityError::Unavailable
    })?;
    let mut events = rows
        .into_iter()
        .map(|row| serde_json::from_str::<serde_json::Value>(&row.get::<_, String>(0)))
        .collect::<Result<Vec<_>, _>>()
        .map_err(|_| SecurityError::Unavailable)?;
    let action = if is_export {
        "AUDIT_LOG_EXPORTED"
    } else {
        "AUDIT_LOG_READ"
    };
    // Event catalog 6.5: record the filter summary and row count.
    let changes = serde_json::json!({
        "filters": filter.summary(),
        "include_access_events": include_access,
        "row_count": events.len(),
        "format": if is_export { format.extension() } else { "json" },
        "include_sensitive": include_sensitive,
    });
    client.execute("INSERT INTO audit_events(request_id,actor_kind,actor_id,site_id,action,resource_type,outcome,changes) VALUES ($1,'USER',$2,$3,$4,'audit_events','SUCCESS',$5)",&[&ctx.request_id,&ctx.claims.sub,&site,&action,&changes]).await.map_err(|_|SecurityError::Unavailable)?;
    client
        .commit()
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    if !is_export {
        return Ok(Json(serde_json::json!({"events":events})).into_response());
    }
    crate::audit_export::mask_events(&mut events, include_sensitive);
    let filename = format!(
        "audit-export-{}.{}",
        chrono::Utc::now().format("%Y%m%dT%H%M%SZ"),
        format.extension()
    );
    let (content_type, body) = match format {
        crate::audit_export::ExportFormat::Csv => (
            "text/csv; charset=utf-8",
            crate::audit_export::to_csv(&events, include_sensitive),
        ),
        crate::audit_export::ExportFormat::Json => (
            "application/json",
            serde_json::json!({"events":events}).to_string(),
        ),
    };
    tracing::info!(
        rows = events.len(),
        format = format.extension(),
        "audit export generated"
    );
    Ok((
        [
            (axum::http::header::CONTENT_TYPE, content_type.to_string()),
            (
                axum::http::header::CONTENT_DISPOSITION,
                format!("attachment; filename=\"{filename}\""),
            ),
            (axum::http::header::CACHE_CONTROL, "no-store".to_string()),
        ],
        body,
    )
        .into_response())
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct GrantRequest {
    pub site_id: String,
    pub operator_user_id: String,
    pub permissions: Vec<Permission>,
    pub reason: String,
    pub minutes: i64,
}
#[derive(Deserialize)]
pub struct GrantAction {
    pub id: String,
}
#[derive(Serialize)]
pub struct GrantResult {
    pub id: String,
}
/// Apply the authenticated security operation.
///
/// # Errors
/// Rejects unauthorized requests, invalid state and unavailable persistence.
pub async fn request_grant(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<GrantRequest>,
) -> Result<Json<GrantResult>, SecurityError> {
    if !ctx.claims.is_saas_admin() || !ctx.permissions.contains(&Permission::SupportAccess) {
        return Err(SecurityError::Forbidden);
    }

    if input.reason.len() < 10
        || input.reason.len() > 500
        || input.permissions.is_empty()
        || input.permissions.len() > 20
        || !(1..=60).contains(&input.minutes)
    {
        return Err(SecurityError::BadRequest);
    }
    let allowed = [
        Permission::UnitRead,
        Permission::SiteManage,
        Permission::PersonRead,
        Permission::ResidentInviteSite,
        Permission::ResidentApprove,
        Permission::LedgerManageAll,
        Permission::PaymentRecordManual,
        Permission::BankAccountManage,
        Permission::ReconciliationConfirm,
        Permission::AuditLogRead,
        Permission::AuditLogExport,
    ];
    if input.permissions.iter().any(|p| !allowed.contains(p)) {
        return Err(SecurityError::Forbidden);
    }
    let operator = crate::db::require_id("user", &input.operator_user_id)
        .map_err(|_| SecurityError::BadRequest)?;
    if operator
        != crate::db::require_id("user", &ctx.claims.sub).map_err(|_| SecurityError::BadRequest)?
    {
        return Err(SecurityError::Forbidden);
    }
    let site = SiteId::parse(&input.site_id)?;
    let permissions = input
        .permissions
        .iter()
        .map(|p| serde_json::to_value(p).and_then(serde_json::from_value::<String>))
        .collect::<Result<Vec<_>, _>>()
        .map_err(|_| SecurityError::BadRequest)?;
    let mut conn = state
        .pool
        .as_ref()
        .ok_or(SecurityError::Unavailable)?
        .get()
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    // tenant-guard: platform — a SaaS admin grants cross-site support access.
    let tx = crate::db::begin_platform_tx(&mut conn)
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    let id = uuid::Uuid::new_v4().to_string();
    let expiry = chrono::Utc::now() + chrono::Duration::minutes(input.minutes);
    tx.execute("INSERT INTO support_grants(id,operator_user_id,site_id,permissions,reason,expires_at) VALUES ($1,$2,$3,$4,$5,$6)",&[&id,&operator,&site.0,&permissions,&input.reason,&expiry]).await.map_err(|_|SecurityError::Unavailable)?;
    tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
    Ok(Json(GrantResult { id }))
}
/// Apply the authenticated security operation.
///
/// # Errors
/// Rejects unauthorized requests, invalid state and unavailable persistence.
pub async fn approve_grant(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<GrantAction>,
) -> Result<Json<serde_json::Value>, SecurityError> {
    if !ctx.claims.is_saas_admin() || !ctx.permissions.contains(&Permission::SupportAccess) {
        return Err(SecurityError::Forbidden);
    }

    let mut conn = state
        .pool
        .as_ref()
        .ok_or(SecurityError::Unavailable)?
        .get()
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    // tenant-guard: platform — a second SaaS admin approves a cross-site grant.
    let tx = crate::db::begin_platform_tx(&mut conn)
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    let id = crate::db::require_id("user", &ctx.claims.sub)
        .map_err(|_| SecurityError::Unauthenticated)?;
    let n=tx.execute("UPDATE support_grants SET approved_by=$1 WHERE id=$2 AND operator_user_id<>$1 AND approved_by IS NULL AND revoked_at IS NULL AND expires_at>now()",&[&id,&input.id]).await.map_err(|_|SecurityError::Unavailable)?;
    if n != 1 {
        return Err(SecurityError::NotFound);
    }
    tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
    Ok(Json(serde_json::json!({"status":"SUCCESS"})))
}
/// Apply the authenticated security operation.
///
/// # Errors
/// Rejects unauthorized requests, invalid state and unavailable persistence.
pub async fn revoke_grant(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<GrantAction>,
) -> Result<Json<serde_json::Value>, SecurityError> {
    if !ctx.claims.is_saas_admin() || !ctx.permissions.contains(&Permission::SupportAccess) {
        return Err(SecurityError::Forbidden);
    }

    let mut conn = state
        .pool
        .as_ref()
        .ok_or(SecurityError::Unavailable)?
        .get()
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    // tenant-guard: platform — a SaaS admin revokes a cross-site grant.
    let tx = crate::db::begin_platform_tx(&mut conn)
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    tx.execute(
        "UPDATE support_grants SET revoked_at=now() WHERE id=$1 AND revoked_at IS NULL",
        &[&input.id],
    )
    .await
    .map_err(|_| SecurityError::Unavailable)?;
    tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
    tracing::info!(actor_id=%ctx.claims.sub,"Support grant revoked");
    Ok(Json(serde_json::json!({"status":"SUCCESS"})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RoleAssignment {
    pub user_id: String,
    pub role: Role,
}

/// Apply the authenticated security operation.
///
/// # Errors
/// Rejects unauthorized requests, invalid state and unavailable persistence.
pub async fn assign_role(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<RoleAssignment>,
) -> Result<Json<serde_json::Value>, SecurityError> {
    ctx.require(Permission::RoleGrant, &ctx.claims.site_id)?;
    if crate::db::parse_id_to_i64(&input.user_id) == crate::db::parse_id_to_i64(&ctx.claims.sub)
        || !matches!(input.role, Role::HomeOwner | Role::HomeResident)
    {
        return Err(SecurityError::Forbidden);
    }
    let pool = state.db_pool().ok_or(SecurityError::Unavailable)?;
    let mut client = pool.get().await.map_err(|_| SecurityError::Unavailable)?;
    let site = SiteId::parse(&ctx.claims.site_id)?.0;
    let user =
        crate::db::require_id("user", &input.user_id).map_err(|_| SecurityError::BadRequest)?;
    let tx = client
        .transaction()
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    crate::db::tx_bind_tenant(&tx, site)
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    let row=tx.query_opt("SELECT role FROM users WHERE id=$1 AND site_id=$2 AND is_active AND role IN ('HOME_OWNER','HOME_RESIDENT') FOR UPDATE",&[&user,&site]).await.map_err(|_|SecurityError::Unavailable)?.ok_or(SecurityError::NotFound)?;
    let old: String = row.get(0);
    tx.execute(
        "DELETE FROM user_site_roles WHERE user_id=$1 AND site_id=$2 AND role=$3",
        &[&user, &site, &old],
    )
    .await
    .map_err(|_| SecurityError::Unavailable)?;
    tx.execute(
        "UPDATE users SET role=$1 WHERE id=$2 AND site_id=$3",
        &[&input.role.as_str(), &user, &site],
    )
    .await
    .map_err(|_| SecurityError::Unavailable)?;
    // person-scope: site — inserts the user_site_roles row for the site in $2
    tx.execute("INSERT INTO user_site_roles(user_id,site_id,role) VALUES ($1,$2,$3) ON CONFLICT DO NOTHING",&[&user,&site,&input.role.as_str()]).await.map_err(|_|SecurityError::Unavailable)?;
    tx.execute(
        "UPDATE auth_sessions SET revoked_at=now() WHERE user_id=$1 AND revoked_at IS NULL",
        &[&user],
    )
    .await
    .map_err(|_| SecurityError::Unavailable)?;
    tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
    if let Some(u) = state
        .inner
        .write()
        .await
        .users
        .iter_mut()
        .find(|u| crate::db::parse_id_to_i64(&u.id) == Some(user))
    {
        u.role = input.role;
    }
    Ok(Json(serde_json::json!({"status":"SUCCESS"})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PlatformRoleAssignment {
    pub user_id: String,
    pub enabled: bool,
}

/// Platform role changes are isolated from tenant role grants and revoke sessions.
/// Apply the authenticated security operation.
///
/// # Errors
/// Rejects unauthorized requests, invalid state and unavailable persistence.
pub async fn assign_platform_role(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(input): Json<PlatformRoleAssignment>,
) -> Result<Json<serde_json::Value>, SecurityError> {
    if !ctx.claims.is_saas_admin()
        || !ctx.permissions.contains(&Permission::RoleGrant)
        || crate::db::parse_id_to_i64(&ctx.claims.sub) == crate::db::parse_id_to_i64(&input.user_id)
    {
        return Err(SecurityError::Forbidden);
    }
    let id =
        crate::db::require_id("user", &input.user_id).map_err(|_| SecurityError::BadRequest)?;
    let mut client = state
        .pool
        .as_ref()
        .ok_or(SecurityError::Unavailable)?
        .get()
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    // tenant-guard: platform — SaaS admin role assignment.
    let tx = client
        .transaction()
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    crate::db::tx_bind_platform(&tx)
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    let n = if input.enabled {
        tx.execute(
            // person-scope: platform — SaaS admin assignment in a platform-bound transaction
            "UPDATE users SET role='SAAS_ADMIN',site_id=NULL,is_active=true WHERE id=$1",
            &[&id],
        )
        .await
    } else {
        tx.execute(
            // person-scope: platform — SaaS admin role assignment runs in a platform-bound transaction
            "UPDATE users SET is_active=false WHERE id=$1 AND role='SAAS_ADMIN'",
            &[&id],
        )
        .await
    }
    .map_err(|_| SecurityError::Unavailable)?;
    if n != 1 {
        return Err(SecurityError::NotFound);
    }
    // person-scope: platform — SaaS admin assignment in a platform-bound transaction
    tx.execute("DELETE FROM user_site_roles WHERE user_id=$1", &[&id])
        .await
        .map_err(|_| SecurityError::Unavailable)?;
    tx.execute(
        "UPDATE auth_sessions SET revoked_at=now() WHERE user_id=$1 AND revoked_at IS NULL",
        &[&id],
    )
    .await
    .map_err(|_| SecurityError::Unavailable)?;
    tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
    Ok(Json(serde_json::json!({"status":"SUCCESS"})))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn context(site_id: &str, permissions: Vec<Permission>) -> AuthzContext {
        AuthzContext {
            claims: Claims {
                sid: "sid-1".into(),
                ver: 1,
                iss: "iss".into(),
                aud: "aud".into(),
                jti: "jti-1".into(),
                sub: "usr-1".into(),
                email: "a@example.test".into(),
                role: Role::SiteManager,
                site_id: site_id.into(),
                unit_id: None,
                iat: 0,
                exp: 0,
            },
            permissions,
            request_id: "req-1".into(),
            stepped_up: false,
        }
    }

    #[test]
    fn require_refuses_a_permission_the_caller_does_not_hold() {
        let ctx = context("1", vec![Permission::UnitRead]);
        assert!(ctx.require(Permission::UnitRead, "1").is_ok());
        assert!(matches!(
            ctx.require(Permission::RoleGrant, "1"),
            Err(SecurityError::Forbidden)
        ));
        assert!(matches!(
            context("1", vec![]).require(Permission::UnitRead, "1"),
            Err(SecurityError::Forbidden)
        ));
    }

    #[test]
    fn require_refuses_another_sites_resource_even_with_the_permission() {
        let ctx = context("1", vec![Permission::RoleGrant]);
        assert!(matches!(
            ctx.require(Permission::RoleGrant, "2"),
            Err(SecurityError::NotFound)
        ));
        assert!(matches!(
            ctx.require(Permission::RoleGrant, "site-2"),
            Err(SecurityError::NotFound)
        ));
    }
}
