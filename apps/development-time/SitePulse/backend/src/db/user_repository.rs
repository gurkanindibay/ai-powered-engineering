use chrono::{DateTime, Utc};
use deadpool_postgres::Pool;
use tracing::{info, warn};

use super::base::{parse_id_to_i64, require_id};
use crate::models::{AuthProvider, Role, UnitInviteLinkResponse, User};
pub async fn save_user(
    pool: &Pool,
    user: &User,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let mut connection = pool.get().await?;
    let client = connection.transaction().await?;
    let role_str = user.role.as_str();
    let email = crate::domain::email::NormalizedEmail::normalize(&user.email);
    let site_id_num = if user.site_id.is_empty() {
        None
    } else {
        Some(require_id("site", &user.site_id)?)
    };
    if let Some(site) = site_id_num {
        super::tx_bind_tenant(&client, site).await?;
    } else {
        // tenant-guard: platform — platform/SaaS user has no site_id.
        super::tx_bind_platform(&client).await?;
    }

    // Resolve, link, and synchronize person_id
    let person_id: Option<i64> = if let Some(pid) = user.person_id {
        if !user.full_name.is_empty() {
            client
                .execute(
                    // person-scope: person — the person id belongs to the user row being saved; callers resolve it in their site
                    "UPDATE persons SET full_name = $1, phone = $2 WHERE id = $3",
                    &[&user.full_name, &user.phone, &pid],
                )
                .await?;
        }
        Some(pid)
    } else {
        let p_row = client
            .query_opt(
                "SELECT id FROM persons WHERE site_id IS NOT DISTINCT FROM $2 AND LOWER(email) = $1 AND deleted_at IS NULL",
                &[&email, &site_id_num],
            )
            .await?;
        if let Some(r) = p_row {
            let pid: i64 = r.get(0);
            if !user.full_name.is_empty() {
                client
                    .execute(
                        // person-scope: person — the person id belongs to the user row being saved; callers resolve it in their site
                        "UPDATE persons SET full_name = $1, phone = $2 WHERE id = $3",
                        &[&user.full_name, &user.phone, &pid],
                    )
                    .await?;
            }
            Some(pid)
        } else if !user.full_name.is_empty() {
            let p_type = match user.role {
                Role::HomeOwner => "HOME_OWNER",
                Role::HomeResident => "HOME_RESIDENT",
                Role::SaasAdmin => "SAAS_ADMIN",
                Role::SiteManager => "SITE_MANAGER",
                Role::Auditor => "AUDITOR",
                Role::Accountant => "ACCOUNTANT",
            };
            Some(if let Some(site_id) = site_id_num {
                super::person_repository::resolve_new_site_person(
                    &client,
                    &user.full_name,
                    Some(&user.phone),
                    Some(&email),
                    p_type,
                    site_id,
                    true,
                )
                .await?
            } else {
                super::person_repository::insert_site_person(
                    &client,
                    &user.full_name,
                    Some(&user.phone),
                    Some(&email),
                    p_type,
                    None,
                )
                .await?
            })
        } else {
            None
        }
    };

    // Accounts are identified by e-mail (unique, case-insensitive). The database
    // assigns ids; an in-memory id is never used to pick the row to overwrite.
    let updated = client
        .execute(
            // person-scope: identity — accounts are identified by the globally unique email
            r#"
            UPDATE users SET
                site_id = COALESCE($1, site_id),
                password_hash = COALESCE($3, password_hash),
                role = $4,
                must_change_password = $5,
                auth_provider = $6,
                google_sub = COALESCE($7, google_sub),
                avatar_url = COALESCE($8, avatar_url),
                person_id = COALESCE($9, person_id)
            WHERE LOWER(email) = $2 AND is_active
            "#,
            &[
                &site_id_num,
                &email,
                &user.password_hash,
                &role_str,
                &user.must_change_password,
                &user.auth_provider,
                &user.google_sub,
                &user.avatar_url,
                &person_id,
            ],
        )
        .await?;
    if updated == 0 {
        client
            .execute(
                // person-scope: site — inserts the account for the site in $1
                r#"
                INSERT INTO users (site_id, email, password_hash, role, must_change_password, auth_provider, google_sub, avatar_url, person_id, created_at)
                VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
                "#,
                &[
                    &site_id_num,
                    &email,
                    &user.password_hash,
                    &role_str,
                    &user.must_change_password,
                    &user.auth_provider,
                    &user.google_sub,
                    &user.avatar_url,
                    &person_id,
                    &user.created_at,
                ],
            )
            .await?;
    }
    client.commit().await?;
    Ok(())
}

pub async fn save_invitation_token(
    pool: &Pool,
    invite: &UnitInviteLinkResponse,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    // tenant-guard: platform — invitation token persistence keyed by token/unit_id.
    let mut client = pool.get().await?;
    let tx = super::tenant_guard::begin_platform_tx(&mut client).await?;
    let unit_id_num = if invite.unit_id.is_empty() {
        None
    } else {
        parse_id_to_i64(&invite.unit_id)
    };
    // The token carries its site: the tenant policy, the site purge and the
    // start-up load all key on `site_id`, so a NULL row is unreachable to its tenant.
    let site_id_num = match unit_id_num {
        Some(unit) => tx
            .query_opt(
                "SELECT site_id FROM units WHERE id = $1 AND deleted_at IS NULL",
                &[&unit],
            )
            .await?
            .and_then(|row| row.get::<_, Option<i64>>(0)),
        None => None,
    };
    tx
        .execute(
            r#"
            INSERT INTO invitation_tokens (token, token_type, site_id, unit_id, building, unit_number, relationship, invite_url, security_notice, expires_at)
            VALUES ($1, 'UNIT', $2, $3, $4, $5, $6, $7, $8, $9)
            ON CONFLICT (token) DO UPDATE SET
                site_id = EXCLUDED.site_id,
                expires_at = EXCLUDED.expires_at
            "#,
            &[
                &invite.token,
                &site_id_num,
                &unit_id_num,
                &invite.building,
                &invite.unit_number,
                &invite.relationship,
                &invite.invite_url,
                &invite.security_notice,
                &invite.expires_at,
            ],
        )
        .await?;
    tx.commit().await?;
    info!("Saved unit invitation to PostgreSQL");
    Ok(())
}

/// Records a bank webhook transaction id. Returns `false` when it was already processed.
/// Removes every recoverable clear-text password from `users`: legacy placeholder
/// formats (`ARGON2_HASH_x`, `HASH_x`, `argon2id_hash_placeholder:x`, plaintext) are
/// re-hashed with argon2id and the account must change its password on next login.
/// Unsalted SHA-256 digests cannot be upgraded, so those accounts are locked until
/// an administrator resets them. Returns the number of rows changed.
pub async fn upgrade_legacy_password_hashes(
    pool: &Pool,
) -> Result<u64, Box<dyn std::error::Error + Send + Sync>> {
    let client = pool.get().await?;
    let rows = client
        // person-scope: platform — startup migration of legacy password hashes across every site
        .query("SELECT id, password_hash FROM users WHERE password_hash IS NOT NULL AND password_hash NOT LIKE '$argon2%'", &[])
        .await?;
    let mut changed = 0;
    for row in rows {
        let id: i64 = row.get(0);
        let stored: String = row.get(1);
        let new_hash = match crate::auth::legacy_plaintext(&stored) {
            Some(plain) => crate::auth::hash_password_async(plain).await?,
            None => crate::auth::hash_password_async(uuid::Uuid::new_v4().to_string()).await?,
        };
        changed += client
            .execute(
                // person-scope: platform — startup migration of legacy password hashes
                "UPDATE users SET password_hash = $1, must_change_password = TRUE, temporary_password_expires_at = NULL WHERE id = $2",
                &[&new_hash, &id],
            )
            .await?;
    }
    if changed > 0 {
        warn!("Upgraded {} legacy password hash(es) to argon2id; affected users must change their password", changed);
    }
    Ok(changed)
}

/// Whether startup may overwrite the bootstrap admin password: only a
/// non-production E2E backend (`SITEPULSE_E2E=true`) with an explicitly
/// configured `SITEPULSE_BOOTSTRAP_ADMIN_PASSWORD`.
fn e2e_password_resync_enabled() -> bool {
    !crate::config::is_production()
        && std::env::var("SITEPULSE_E2E").is_ok_and(|v| v == "true")
        && std::env::var("SITEPULSE_BOOTSTRAP_ADMIN_PASSWORD")
            .is_ok_and(|p| p.chars().count() >= crate::auth::MIN_PASSWORD_LENGTH)
}

/// Makes the configured bootstrap password the source of truth for repeatable
/// E2E runs: a database created by an earlier backend start keeps that start's
/// (possibly random) hash, which would lock the Workbench out with HTTP 401.
async fn resync_e2e_bootstrap_admin_password(
    client: &mut deadpool_postgres::Object,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    if !e2e_password_resync_enabled() {
        return Ok(());
    }
    let email = std::env::var("SITEPULSE_BOOTSTRAP_ADMIN_EMAIL")
        .unwrap_or_else(|_| "admin@sitepulse.io".to_string())
        .to_lowercase();
    let password = crate::auth::bootstrap_admin_password();
    let tx = super::tenant_guard::begin_platform_tx(client).await?;
    let existing_hash: Option<String> = tx
        .query_opt(
            // person-scope: platform — E2E-only bootstrap admin password check
            "SELECT password_hash FROM users WHERE role = 'SAAS_ADMIN' AND lower(email) = $1 LIMIT 1",
            &[&email],
        )
        .await?
        .and_then(|row| row.get::<_, Option<String>>(0));
    if let Some(current_hash) = existing_hash {
        if crate::auth::verify_password_async(password.clone(), current_hash)
            .await
            .unwrap_or(false)
        {
            return Ok(());
        }
    }
    let hash = crate::auth::hash_password_async(password).await?;
    let updated = tx
        .execute(
            // person-scope: platform — E2E-only bootstrap admin password resync
            "UPDATE users SET password_hash = $1 WHERE role = 'SAAS_ADMIN' AND lower(email) = $2",
            &[&hash, &email],
        )
        .await?;
    tx.commit().await?;
    if updated > 0 {
        warn!(
            "E2E mode: reset bootstrap SaaS administrator {} password to the configured value",
            email
        );
    }
    Ok(())
}

/// Creates the first SaaS administrator when none exists (see `bootstrap_admin_password`).
pub async fn ensure_bootstrap_admin(
    pool: &Pool,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let mut client = pool.get().await?;
    let tx = super::tenant_guard::begin_platform_tx(&mut client).await?;
    let exists = tx
        // person-scope: platform — bootstrap/startup check for the platform admin
        .query_opt("SELECT 1 FROM users WHERE role = 'SAAS_ADMIN' LIMIT 1", &[])
        .await?
        .is_some();
    if exists {
        drop(tx);
        resync_e2e_bootstrap_admin_password(&mut client).await?;
        return Ok(());
    }
    let email = std::env::var("SITEPULSE_BOOTSTRAP_ADMIN_EMAIL")
        .unwrap_or_else(|_| "admin@sitepulse.io".to_string())
        .to_lowercase();
    let hash = crate::auth::hash_password_async(crate::auth::bootstrap_admin_password()).await?;
    // Platform people have no site; persons are unique per site, so look up before inserting.
    let existing = tx
        .query_opt(
            // person-scope: platform — the SaaS admin person has no site
            "SELECT id FROM persons WHERE site_id IS NULL AND lower(email) = $1 AND deleted_at IS NULL",
            &[&email],
        )
        .await?;
    let person_id: i64 = match existing {
        Some(row) => row.get(0),
        None => {
            super::person_repository::insert_platform_person(
                &tx,
                "SaaS Platform Admin",
                &email,
                "SAAS_ADMIN",
            )
            .await?
        }
    };
    tx.execute(
        // person-scope: platform — bootstrap platform admin
        "INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
             VALUES (NULL, $1, $2, $3, 'SAAS_ADMIN', TRUE)",
        &[&person_id, &email, &hash],
    )
    .await?;
    tx.commit().await?;
    warn!("Created bootstrap SaaS administrator {}", email);
    Ok(())
}

pub async fn delete_invitation_token(
    pool: &Pool,
    token_digest: &str,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    // tenant-guard: platform — invitation token deletion keyed by token digest.
    let mut client = pool.get().await?;
    let tx = super::tenant_guard::begin_platform_tx(&mut client).await?;
    tx.execute(
        "DELETE FROM invitation_tokens WHERE token = $1",
        &[&token_digest],
    )
    .await?;
    tx.commit().await?;
    Ok(())
}

pub async fn get_user_by_email(
    pool: &Pool,
    email: &str,
) -> Result<Option<User>, Box<dyn std::error::Error + Send + Sync>> {
    let client = pool.get().await?;
    let email_norm = crate::domain::email::NormalizedEmail::normalize(email);
    let row = client
        .query_opt(
            // person-scope: identity — sign-in lookup by globally unique email
            "SELECT u.id, u.site_id, COALESCE(p.full_name, ''), u.email, COALESCE(p.phone, ''), u.password_hash, u.role, u.must_change_password, u.auth_provider, u.google_sub, u.avatar_url, u.created_at, u.person_id
             FROM users u
             LEFT JOIN persons p ON u.person_id = p.id
             WHERE LOWER(u.email) = $1 AND u.is_active LIMIT 1",
            &[&email_norm],
        )
        .await?;

    if let Some(row) = row {
        let id: i64 = row.get(0);
        let site_id: Option<i64> = row.get(1);
        let full_name: String = row.get(2);
        let email: String = row.get(3);
        let phone: Option<String> = row.get(4);
        let password_hash: Option<String> = row.get(5);
        let role_str: String = row.get(6);
        let must_change_password: bool = row.get(7);
        let auth_provider: Option<String> = row.get(8);
        let google_sub: Option<String> = row.get(9);
        let avatar_url: Option<String> = row.get(10);
        let created_at: Option<DateTime<Utc>> = row.get(11);
        let person_id: Option<i64> = row.try_get(12).ok().flatten();

        let user = User {
            id: id.to_string(),
            site_id: site_id.map(|s| s.to_string()).unwrap_or_default(),
            full_name,
            email,
            phone: phone.unwrap_or_default(),
            password_hash,
            role: Role::parse(&role_str)?,
            must_change_password,
            auth_provider: auth_provider
                .as_deref()
                .map(AuthProvider::from_str_loose)
                .unwrap_or(AuthProvider::Local),
            google_sub,
            avatar_url,
            created_at: created_at.unwrap_or_else(Utc::now),
            person_id,
        };
        return Ok(Some(user));
    }
    Ok(None)
}

pub async fn get_user_by_id(
    pool: &Pool,
    user_id: &str,
) -> Result<Option<User>, Box<dyn std::error::Error + Send + Sync>> {
    let client = pool.get().await?;
    get_user_by_id_from_client(&client, user_id).await
}

/// Read current identity using an already attributed repository connection.
///
/// # Errors
/// Propagates database and identity decoding failures.
pub async fn get_user_by_id_from_client(
    client: &tokio_postgres::Client,
    user_id: &str,
) -> Result<Option<User>, Box<dyn std::error::Error + Send + Sync>> {
    let id_num = parse_id_to_i64(user_id);
    let row = if let Some(num) = id_num {
        client
            .query_opt(
                // person-scope: identity — session lookup by user id
                "SELECT u.id, u.site_id, COALESCE(p.full_name, ''), u.email, COALESCE(p.phone, ''), u.password_hash, u.role, u.must_change_password, u.auth_provider, u.google_sub, u.avatar_url, u.created_at, u.person_id
                 FROM users u
                 LEFT JOIN persons p ON u.person_id = p.id
                 WHERE u.id = $1 LIMIT 1",
                &[&num],
            )
            .await?
    } else {
        None
    };

    if let Some(row) = row {
        let id: i64 = row.get(0);
        let site_id: Option<i64> = row.get(1);
        let full_name: String = row.get(2);
        let email: String = row.get(3);
        let phone: Option<String> = row.get(4);
        let password_hash: Option<String> = row.get(5);
        let role_str: String = row.get(6);
        let must_change_password: bool = row.get(7);
        let auth_provider: Option<String> = row.get(8);
        let google_sub: Option<String> = row.get(9);
        let avatar_url: Option<String> = row.get(10);
        let created_at: Option<DateTime<Utc>> = row.get(11);
        let person_id: Option<i64> = row.try_get(12).ok().flatten();

        let user = User {
            id: id.to_string(),
            site_id: site_id.map(|s| s.to_string()).unwrap_or_default(),
            full_name,
            email,
            phone: phone.unwrap_or_default(),
            password_hash,
            role: Role::parse(&role_str)?,
            must_change_password,
            auth_provider: auth_provider
                .as_deref()
                .map(AuthProvider::from_str_loose)
                .unwrap_or(AuthProvider::Local),
            google_sub,
            avatar_url,
            created_at: created_at.unwrap_or_else(Utc::now),
            person_id,
        };
        return Ok(Some(user));
    }
    Ok(None)
}

/// Lists active users for the development quick-login panel on `/#/login`.
pub async fn list_dev_users(
    pool: &Pool,
) -> Result<Vec<crate::models::DevQuickUserItem>, Box<dyn std::error::Error + Send + Sync>> {
    let mut conn = pool.get().await?;
    let client = super::tenant_guard::begin_platform_read(&mut conn).await?;
    let rows = client
        .query(
            // person-scope: platform — development-only quick-login user listing
            // tenant-guard: platform — lists users across sites for dev quick-login
            "SELECT u.email,
                    COALESCE(NULLIF(TRIM(p.full_name), ''), u.email) AS full_name,
                    u.role,
                    COALESCE(u.site_id::text, '') AS site_id,
                    COALESCE(s.name, '') AS site_name
             FROM users u
             LEFT JOIN persons p ON p.id = u.person_id AND p.deleted_at IS NULL
             LEFT JOIN sites s ON s.id = u.site_id AND s.deleted_at IS NULL
             WHERE u.is_active = TRUE
               AND (
                   u.site_id IS NULL
                   OR (
                       s.id IS NOT NULL
                       AND s.status = 'ACTIVE'
                       AND (s.license_end_date IS NULL OR s.license_end_date >= CURRENT_DATE)
                   )
               )
             ORDER BY (
                 u.email NOT LIKE 'pm.manager.%'
                 AND u.email NOT LIKE '%.e2e.test'
                 AND u.email NOT LIKE '%@sitepulse.test'
             ) DESC,
             CASE u.role
                 WHEN 'SAAS_ADMIN' THEN 0
                 WHEN 'SITE_MANAGER' THEN 1
                 WHEN 'HOME_OWNER' THEN 2
                 WHEN 'HOME_RESIDENT' THEN 3
                 ELSE 4
             END,
             u.id ASC
             LIMIT 20",
            &[],
        )
        .await?;
    Ok(rows
        .into_iter()
        .map(|r| crate::models::DevQuickUserItem {
            email: r.get(0),
            full_name: r.get(1),
            role: r.get(2),
            site_id: r.get(3),
            site_name: r.get(4),
        })
        .collect())
}

/// Looks up the active user id matching `email_norm` across the platform.
pub async fn find_active_user_id_by_email(pool: &Pool, email_norm: &str) -> Option<i64> {
    let client = pool.get().await.ok()?;
    let row = client
        .query_opt(
            // person-scope: identity — invitation checks that the email is globally unique
            "SELECT id FROM users WHERE LOWER(email) = $1 AND is_active",
            &[&email_norm],
        )
        .await
        .ok()??;
    Some(row.get("id"))
}

/// Lists active household members for a unit.
pub async fn list_active_unit_members(
    pool: &Pool,
    unit_id: i64,
) -> Option<Vec<crate::models::UnitMemberDto>> {
    // tenant-guard: platform — unit_id already verified by handler scope.
    let mut conn = pool.get().await.ok()?;
    let client = super::tenant_guard::begin_platform_read(&mut conn)
        .await
        .ok()?;
    let rows_res = client
        .query(
            r#"
            SELECT om.id, om.full_name, om.relationship, om.phone, om.email,
                   COALESCE(om.person_id = unit.owner_person_id, false), om.occupancy_id, om.person_id, om.resident_user_id
            FROM occupancy_members om
            JOIN unit_occupancies uo ON om.occupancy_id = uo.id
            JOIN units unit ON unit.id = uo.unit_id
            WHERE uo.unit_id = $1 AND uo.is_active = true
            ORDER BY om.id ASC
            "#,
            &[&unit_id],
        )
        .await;
    let rows = super::base::logged(rows_res, "list_active_unit_members")?;
    Some(
        rows.into_iter()
            .map(|r| crate::models::UnitMemberDto {
                resident_id: r.get::<_, i64>(0).to_string(),
                full_name: r.get(1),
                relationship: r.get(2),
                phone: r.get::<_, Option<String>>(3).unwrap_or_default(),
                email: r.get::<_, Option<String>>(4).unwrap_or_default(),
                is_owner: r.get(5),
                occupancy_id: r.try_get(6).ok().flatten(),
                person_id: r.try_get(7).ok().flatten(),
                resident_user_id: r.try_get(8).ok().flatten(),
            })
            .collect(),
    )
}
