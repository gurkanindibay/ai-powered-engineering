//! PostgreSQL repository helpers for authentication and user identity workflows.

use deadpool_postgres::Pool;

use crate::domain::household_relationship::HouseholdRelationship;
use crate::models::User;

/// Errors returned when redeeming a unit invitation token in PostgreSQL.
pub enum AuthInviteDbError {
    Invalid(String),
    Conflict(String),
    NoActiveHousehold,
    AccountExists,
    Unavailable(String),
}

pub struct AcceptedUnitInvite {
    pub user_id: i64,
    pub unit_id: i64,
    pub site_id: i64,
    pub person_id: i64,
}

/// Resolves the active or debt-bearing unit linked to a home owner/resident within `site`.
/// Returns `Ok(None)` when PostgreSQL is not configured so callers can fall back cleanly.
pub async fn find_user_unit_id(
    pool: Option<&Pool>,
    site: i64,
    person_id: Option<i64>,
) -> Result<Option<Option<String>>, String> {
    let Some(mut conn) = crate::db::security_connection(pool)
        .await
        .map_err(|e| e.to_string())?
    else {
        return Ok(None);
    };
    let client = crate::db::begin_tenant_read(&mut conn, site)
        .await
        .map_err(|_| "Identity storage unavailable".to_string())?;
    // A former resident whose charge is still open keeps the unit, so the
    // statement they must settle stays reachable; a current tie wins the pick.
    let row = client
        .query_opt(
            "SELECT u.id FROM units u WHERE u.site_id=$1 AND u.deleted_at IS NULL AND (u.owner_person_id=$2 OR u.tenant_person_id=$2 OR EXISTS(SELECT 1 FROM occupancy_members m JOIN unit_occupancies o ON o.id=m.occupancy_id WHERE o.unit_id=u.id AND o.is_active AND o.end_date IS NULL AND m.person_id=$2) OR EXISTS(SELECT 1 FROM dues_liabilities d WHERE d.unit_id=u.id AND d.liable_person_id=$2 AND d.status NOT IN ('PAID','CANCELLED'))) ORDER BY (CASE WHEN u.owner_person_id=$2 OR u.tenant_person_id=$2 THEN 0 ELSE 1 END), u.id LIMIT 1",
            &[&site, &person_id],
        )
        .await
        .map_err(|_| "Identity storage unavailable".to_string())?;
    Ok(Some(row.map(|r| r.get::<_, i64>(0).to_string())))
}

/// Whether the person currently holds the resolved unit. Returns None without PostgreSQL.
pub async fn is_current_user_unit(
    pool: Option<&Pool>,
    site: i64,
    person_id: Option<i64>,
    unit: i64,
) -> Result<Option<bool>, String> {
    let Some(mut conn) = crate::db::security_connection(pool)
        .await
        .map_err(|e| e.to_string())?
    else {
        return Ok(None);
    };
    let client = crate::db::begin_tenant_read(&mut conn, site)
        .await
        .map_err(|_| "Identity storage unavailable".to_string())?;
    let row = client.query_one(
        "SELECT EXISTS(SELECT 1 FROM units u WHERE u.id=$1 AND u.site_id=$2 \
         AND u.deleted_at IS NULL AND (u.owner_person_id=$3 OR u.tenant_person_id=$3 \
         OR EXISTS(SELECT 1 FROM occupancy_members m JOIN unit_occupancies o ON o.id=m.occupancy_id \
         WHERE o.unit_id=u.id AND o.is_active AND o.end_date IS NULL AND m.person_id=$3)))",
        &[&unit, &site, &person_id],
    ).await.map_err(|_| "Identity storage unavailable".to_string())?;
    Ok(Some(row.get(0)))
}

/// Finds an active user id by Google `sub`.
pub async fn find_user_id_by_google_sub(pool: &Pool, sub: &str) -> Result<Option<String>, String> {
    let client = pool
        .get()
        .await
        .map_err(|_| "Identity storage unavailable".to_string())?;
    let id = client
        // person-scope: identity — sign-in by global identity (google_sub) before a site is known
        .query_opt("SELECT id FROM users WHERE google_sub=$1", &[&sub])
        .await
        .map_err(|_| "Identity storage unavailable".to_string())?
        .map(|r| r.get::<_, i64>(0).to_string());
    Ok(id)
}

/// Best-effort lookup of an active user's numeric id by normalized email.
pub async fn find_active_user_id_by_email(pool: &Pool, normalized_email: &str) -> Option<i64> {
    let client = pool.get().await.ok()?;
    let row = client
        .query_opt(
            // person-scope: identity — sign-in/registration lookup by globally unique email
            "SELECT id FROM users WHERE LOWER(email) = $1 AND is_active",
            &[&normalized_email],
        )
        .await
        .ok()??;
    Some(row.get("id"))
}

/// Links a verified Google `sub` onto an existing user account when not already claimed.
pub async fn link_google_sub(
    client: &deadpool_postgres::Object,
    id: i64,
    sub: &str,
) -> Result<bool, String> {
    // person-scope: identity — links google_sub to the authenticated user
    let n = client
        .execute(
            "UPDATE users SET google_sub=$1,auth_provider='HYBRID' WHERE id=$2 AND (google_sub IS NULL OR google_sub=$1)",
            &[&sub, &id],
        )
        .await
        .map_err(|_| "Google identity cannot be linked".to_string())?;
    Ok(n == 1)
}

/// Returns the unit of a live unit invitation without consuming it, under the
/// same conditions `accept_unit_invite` applies.
pub async fn find_live_unit_invite(
    pool: &Pool,
    digest: &str,
) -> Result<Option<i64>, crate::db::RepositoryError> {
    let mut client = pool.get().await?;
    // tenant-guard: platform — the site is unknown until the token is resolved.
    let tx = crate::db::tenant_guard::begin_platform_read(&mut client).await?;
    let row = tx
        .query_opt(
            "SELECT invite.unit_id FROM invitation_tokens invite JOIN units unit ON unit.id=invite.unit_id JOIN sites site ON site.id=unit.site_id WHERE invite.token=$1 AND invite.token_type='UNIT' AND invite.expires_at>now() AND unit.deleted_at IS NULL AND site.deleted_at IS NULL AND site.status IN ('ACTIVE','TRIAL')",
            &[&digest],
        )
        .await?;
    Ok(row.map(|row| row.get(0)))
}

/// Consumes a unit invitation token, ensures person/user/membership creation atomically.
pub async fn accept_unit_invite(
    pool: &Pool,
    digest: &str,
    user: &User,
    selected: Option<HouseholdRelationship>,
) -> Result<AcceptedUnitInvite, AuthInviteDbError> {
    let mut client = pool
        .get()
        .await
        .map_err(|_| AuthInviteDbError::Unavailable("Identity storage unavailable".to_string()))?;
    let tx = client
        .transaction()
        .await
        .map_err(|_| AuthInviteDbError::Unavailable("Identity storage unavailable".to_string()))?;
    // The site is unknown until the invitation is consumed, and `invitation_tokens`
    // is tenant-isolated: resolve it as an explicit platform step, then bind the
    // invitation's tenant for every write below (RLS, V21).
    crate::db::tx_bind_platform(&tx)
        .await
        .map_err(|_| AuthInviteDbError::Unavailable("Identity storage unavailable".to_string()))?;
    let row = tx
        .query_opt(
            "DELETE FROM invitation_tokens invite USING units unit,sites site WHERE invite.token=$1 AND invite.token_type='UNIT' AND invite.expires_at>now() AND invite.unit_id=unit.id AND unit.site_id=site.id AND unit.deleted_at IS NULL AND site.deleted_at IS NULL AND site.status IN ('ACTIVE','TRIAL') RETURNING invite.unit_id,unit.site_id,invite.relationship",
            &[&digest],
        )
        .await
        .map_err(|_| AuthInviteDbError::Unavailable("Invitation storage unavailable".to_string()))?
        .ok_or_else(|| {
            AuthInviteDbError::Invalid("Invitation token is invalid or has already been used.".to_string())
        })?;
    let unit: i64 = row.get(0);
    let site: i64 = row.get(1);
    let relationship: Option<String> = row.get(2);
    // The invitation has been validated. Check the global login identity while
    // still platform-bound, before switching to the invitation's tenant.
    let account_exists = tx
        .query_opt(
            // person-scope: identity — a valid invitation must not create a duplicate global login.
            "SELECT 1 FROM users WHERE lower(email)=lower($1) AND is_active",
            &[&user.email],
        )
        .await
        .map_err(|_| AuthInviteDbError::Unavailable("Identity storage unavailable".to_string()))?
        .is_some();
    if account_exists {
        return Err(AuthInviteDbError::AccountExists);
    }
    crate::db::tx_bind_tenant(&tx, site)
        .await
        .map_err(|_| AuthInviteDbError::Unavailable("Identity storage unavailable".to_string()))?;
    tx.query_one(
        "SELECT id FROM sites WHERE id=$1 AND status IN ('ACTIVE','TRIAL') FOR SHARE",
        &[&site],
    )
    .await
    .map_err(|_| AuthInviteDbError::Unavailable("Site is unavailable".to_string()))?;
    tx.query_opt(
        "SELECT id FROM units WHERE id = $1 AND site_id = $2 AND deleted_at IS NULL FOR UPDATE",
        &[&unit, &site],
    )
    .await
    .map_err(|_| AuthInviteDbError::Unavailable("Household storage unavailable".to_string()))?
    .ok_or_else(|| AuthInviteDbError::Unavailable("The invited unit is unavailable".to_string()))?;
    let occupancy = tx
        .query_opt(
            "SELECT id FROM unit_occupancies WHERE unit_id=$1 AND is_active AND end_date IS NULL ORDER BY start_date DESC,id DESC LIMIT 1 FOR UPDATE",
            &[&unit],
        )
        .await
        .map_err(|_| AuthInviteDbError::Unavailable("Household storage unavailable".to_string()))?;
    // Invariant 6 (EPIC-08 §3.4): joining a household never opens a session.
    let occupancy: i64 = occupancy
        .map(|row| row.get(0))
        .ok_or(AuthInviteDbError::NoActiveHousehold)?;
    let person = crate::db::person_repository::resolve_new_site_person(
        &tx,
        &user.full_name,
        Some(&user.phone),
        Some(&user.email),
        "HOME_RESIDENT",
        site,
        true,
    )
    .await
    .map_err(|_| {
        AuthInviteDbError::Conflict(
            "This identity cannot be registered; ask your site manager for assistance".to_string(),
        )
    })?;
    // person-scope: site — registers the invited user for the invitation's site
    let id: i64 = tx
        .query_one(
            "INSERT INTO users(site_id,person_id,email,password_hash,role,must_change_password,auth_provider,google_sub,avatar_url) VALUES ($1,$2,$3,$4,'HOME_RESIDENT',$5,$6,$7,$8) RETURNING id",
            &[
                &site,
                &person,
                &user.email,
                &user.password_hash,
                &user.must_change_password,
                &user.auth_provider,
                &user.google_sub,
                &user.avatar_url,
            ],
        )
        .await
        .map_err(|_| {
            AuthInviteDbError::Conflict("This identity cannot be registered".to_string())
        })?
        .get(0);
    tx.execute(
        "INSERT INTO occupancy_members(occupancy_id,person_id,resident_user_id,full_name,email,phone,relationship) VALUES ($1,$2,$3,$4,$5,$6,$7)",
        &[
            &occupancy,
            &person,
            &id,
            &user.full_name,
            &user.email,
            &user.phone,
            &selected
                .or_else(|| relationship.as_deref().and_then(HouseholdRelationship::from_input))
                .unwrap_or(HouseholdRelationship::Other)
                .as_str(),
        ],
    )
    .await
    .map_err(|_| AuthInviteDbError::Unavailable("Household storage unavailable".to_string()))?;
    tx.execute(
        // person-scope: site — role row for the invitation's site
        "INSERT INTO user_site_roles(user_id,site_id,role) VALUES ($1,$2,'HOME_RESIDENT')",
        &[&id, &site],
    )
    .await
    .map_err(|_| AuthInviteDbError::Unavailable("Membership storage unavailable".to_string()))?;
    tx.commit()
        .await
        .map_err(|_| AuthInviteDbError::Unavailable("Identity storage unavailable".to_string()))?;
    Ok(AcceptedUnitInvite {
        user_id: id,
        unit_id: unit,
        site_id: site,
        person_id: person,
    })
}

/// Updates an active user's password hash after verification by normalized email.
pub async fn update_password_by_email(
    pool: &Pool,
    normalized_email: &str,
    new_hash: &str,
) -> Result<(), String> {
    let failed = |e: String| format!("Failed to persist new password: {}", e);
    let mut client = pool.get().await.map_err(|e| failed(e.to_string()))?;
    let tx = client
        .transaction()
        .await
        .map_err(|e| failed(e.to_string()))?;
    // tenant-guard: platform — identity is keyed by the globally unique email, and
    // the audit trigger must see the user's site, which row-level security hides
    // from an unbound connection.
    crate::db::tenant_guard::tx_bind_platform(&tx)
        .await
        .map_err(|e| failed(e.to_string()))?;
    tx.execute(
        // person-scope: identity — password change by the globally unique email before sign-in
        "UPDATE users SET password_hash = $1, must_change_password = false WHERE LOWER(email) = $2 AND is_active",
        &[&new_hash, &normalized_email],
    )
    .await
    .map_err(|e| failed(e.to_string()))?;
    tx.commit().await.map_err(|e| failed(e.to_string()))
}
