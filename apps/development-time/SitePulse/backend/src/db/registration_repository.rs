use deadpool_postgres::Pool;
use tracing::info;

use super::base::{require_id, RepositoryError};
use crate::models::{PendingRegistrationResponse, RegistrationDecisionResponse};

pub async fn save_pending_registration(
    pool: &Pool,
    req: &PendingRegistrationResponse,
) -> Result<(), RepositoryError> {
    let mut client = pool.get().await?;
    let site_id_num = require_id("entity", &req.site_id).map_err(RepositoryError::InvalidInput)?;
    let tx = super::tenant_guard::begin_tenant_tx(&mut client, site_id_num).await?;
    insert_pending_registration(&tx, req, site_id_num).await?;
    tx.commit().await?;
    info!(
        "Saved pending registration {} to PostgreSQL",
        req.request_id
    );
    Ok(())
}

async fn insert_pending_registration(
    tx: &tokio_postgres::Transaction<'_>,
    req: &PendingRegistrationResponse,
    site_id_num: i64,
) -> Result<(), RepositoryError> {
    tx
        .execute(
            r#"
            INSERT INTO pending_registrations (request_id, site_id, block, unit_no, floor, full_name, email, phone, is_resident, status, submitted_at)
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
            ON CONFLICT (request_id) DO UPDATE SET
                status = EXCLUDED.status,
                full_name = EXCLUDED.full_name,
                email = EXCLUDED.email,
                phone = EXCLUDED.phone
            "#,
            &[
                &req.request_id,
                &site_id_num,
                &req.block,
                &req.unit_no,
                &req.floor,
                &req.full_name,
                &req.email,
                &req.phone,
                &req.is_resident,
                &req.status,
                &req.submitted_at,
            ],
        )
        .await?;
    Ok(())
}

/// Validates the flat and counts the invitation in the submission transaction.
pub async fn save_invited_registration(
    pool: &Pool,
    req: &PendingRegistrationResponse,
    token_digest: &str,
) -> Result<(), RegistrationDbError> {
    let site_id = require_id("site", &req.site_id).map_err(|_| RegistrationDbError::NotFound)?;
    let mut client = pool
        .get()
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?;
    let tx = super::tenant_guard::begin_tenant_tx(&mut client, site_id)
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?;
    let updated = tx.execute(
        "UPDATE invitation_tokens SET use_count = use_count + 1, last_used_at = $3 WHERE token = $1 AND token_type = 'SITE' AND site_id = $2 AND revoked_at IS NULL AND expires_at > $3",
        &[&token_digest, &site_id, &crate::e2e_clock::now_utc()],
    ).await.map_err(|_| RegistrationDbError::Unavailable)?;
    if updated != 1 {
        return Err(RegistrationDbError::NotFound);
    }
    resolve_registration_unit(&tx, site_id, &req.block, req.unit_no).await?;
    // NOTE(#1493): Single-instance concurrency is serialized by `registration_submit_lock`.
    // Multi-instance enforcement will need a partial unique index with a normalized block-code column.
    let email_norm = crate::domain::email::NormalizedEmail::normalize(&req.email);
    let block_code = crate::domain::text::registration_block_code(&req.block);
    let existing = tx
        .query(
            "SELECT block, email FROM pending_registrations WHERE site_id = $1 AND status = 'PENDING' AND unit_no = $2",
            &[&site_id, &req.unit_no],
        )
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?;
    if existing.iter().any(|row| {
        crate::domain::text::registration_block_code(row.get::<_, &str>(0)) == block_code
            && crate::domain::email::same_email(row.get::<_, &str>(1), &email_norm)
    }) {
        return Err(RegistrationDbError::Conflict);
    }
    insert_pending_registration(&tx, req, site_id)
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?;
    tx.commit()
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?;
    Ok(())
}

pub async fn update_pending_registration_status(
    pool: &Pool,
    request_id: &str,
    status: &str,
) -> Result<(), RepositoryError> {
    // tenant-guard: platform — registration status update keyed by request_id.
    let mut client = pool.get().await?;
    let tx = super::tenant_guard::begin_platform_tx(&mut client).await?;
    tx.execute(
        "UPDATE pending_registrations SET status = $2 WHERE request_id = $1",
        &[&request_id, &status],
    )
    .await?;
    tx.commit().await?;
    info!(
        "Updated pending registration {} status to {} in PostgreSQL",
        request_id, status
    );
    Ok(())
}

pub async fn save_site_invitation_token(
    pool: Option<&Pool>,
    token_digest: &str,
    site_id: &str,
    expires_at: chrono::DateTime<chrono::Utc>,
) -> Result<(), RepositoryError> {
    let Some(pool) = pool else {
        return Ok(());
    };
    let site_id_num = require_id("site", site_id).map_err(RepositoryError::InvalidInput)?;
    let mut client = pool.get().await?;
    let tx = super::tenant_guard::begin_tenant_tx(&mut client, site_id_num).await?;
    // Prune only expired site links for this tenant when issuing the next link.
    tx.execute(
        "DELETE FROM invitation_tokens WHERE site_id = $1 AND token_type = 'SITE' AND expires_at <= $2",
        &[&site_id_num, &crate::e2e_clock::now_utc()],
    )
    .await?;
    tx.execute(
        r#"
        INSERT INTO invitation_tokens (token, token_type, site_id, unit_id, invite_url, expires_at)
        VALUES ($1, 'SITE', $2, NULL, '', $3)
        ON CONFLICT (token) DO UPDATE SET
            site_id = EXCLUDED.site_id,
            expires_at = EXCLUDED.expires_at
        "#,
        &[&token_digest, &site_id_num, &expires_at],
    )
    .await?;
    tx.commit().await?;
    Ok(())
}

/// Stored state of a site invitation token looked up by digest.
#[derive(Debug, Clone, Copy)]
pub struct SiteInvitationRecord {
    pub expires_at: chrono::DateTime<chrono::Utc>,
    pub revoked_at: Option<chrono::DateTime<chrono::Utc>>,
}

pub async fn find_site_invitation_token(
    pool: Option<&Pool>,
    token_digest: &str,
    site_id: &str,
) -> Result<Option<Option<SiteInvitationRecord>>, RepositoryError> {
    let Some(pool) = pool else {
        return Ok(None);
    };
    let site_id_num = require_id("site", site_id).map_err(RepositoryError::InvalidInput)?;
    let mut conn = pool.get().await?;
    let client = super::tenant_guard::begin_tenant_read(&mut conn, site_id_num).await?;
    let row = client
        .query_opt(
            "SELECT expires_at, revoked_at FROM invitation_tokens WHERE token = $1 AND token_type = 'SITE' AND site_id = $2",
            &[&token_digest, &site_id_num],
        )
        .await?;
    Ok(Some(row.map(|r| SiteInvitationRecord {
        expires_at: r.get(0),
        revoked_at: r.get(1),
    })))
}

/// Revokes every active site link of the tenant; returns how many were revoked.
pub async fn revoke_site_invitation_tokens(
    pool: Option<&Pool>,
    site_id: &str,
) -> Result<u64, RepositoryError> {
    let Some(pool) = pool else {
        return Ok(0);
    };
    let site_id_num = require_id("site", site_id).map_err(RepositoryError::InvalidInput)?;
    let mut client = pool.get().await?;
    let tx = super::tenant_guard::begin_tenant_tx(&mut client, site_id_num).await?;
    let revoked = tx
        .execute(
            "UPDATE invitation_tokens SET revoked_at = $2 WHERE site_id = $1 AND token_type = 'SITE' AND revoked_at IS NULL",
            &[&site_id_num, &crate::e2e_clock::now_utc()],
        )
        .await?;
    tx.commit().await?;
    info!("Revoked {} site invitation link(s)", revoked);
    Ok(revoked)
}

pub enum RegistrationDbError {
    InvalidUnit,
    NotFound,
    Conflict,
    PersonNameMismatch,
    OwnerRequired,
    /// The tenant's move-in date precedes the flat's vacancy.
    BeforeVacancy {
        date: chrono::NaiveDate,
        vacant_since: chrono::NaiveDate,
    },
    Unavailable,
}

pub async fn fetch_pending_registrations_in_db(
    pool: &Pool,
    site_num: i64,
) -> Option<Vec<PendingRegistrationResponse>> {
    let mut conn = pool.get().await.ok()?;
    let client = super::tenant_guard::begin_tenant_read(&mut conn, site_num)
        .await
        .ok()?;
    let rows_res = client
        .query(
            "SELECT request_id, site_id, block, unit_no, floor, full_name, email, phone, is_resident, status, submitted_at FROM pending_registrations WHERE site_id = $1 AND status = 'PENDING' ORDER BY submitted_at DESC",
            &[&site_num],
        )
        .await;
    let rows = super::base::logged(rows_res, "fetch_pending_registrations_in_db")?;
    Some(
        rows.into_iter()
            .map(|row| PendingRegistrationResponse {
                request_id: row.get(0),
                site_id: row.get::<_, i64>(1).to_string(),
                block: row.get(2),
                unit_no: row.get(3),
                floor: row.get(4),
                full_name: row.get(5),
                email: row.get(6),
                phone: row.get(7),
                is_resident: row.get(8),
                status: row.get(9),
                submitted_at: row
                    .get::<_, Option<chrono::DateTime<chrono::Utc>>>(10)
                    .unwrap_or_else(chrono::Utc::now),
            })
            .collect(),
    )
}

async fn resolve_registration_unit(
    tx: &tokio_postgres::Transaction<'_>,
    site: i64,
    block: &str,
    number: i32,
) -> Result<i64, RegistrationDbError> {
    use crate::domain::text::registration_block_code;
    let code = registration_block_code(block);
    let rows = tx
        .query(
            "SELECT u.id, b.block_name FROM units u JOIN blocks b ON b.id = u.block_id AND b.site_id = u.site_id
             WHERE u.site_id = $1 AND u.unit_number = $2 AND u.deleted_at IS NULL
             ORDER BY u.id FOR UPDATE OF u FOR SHARE OF b",
            &[&site, &number],
        )
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?;
    let mut matching = rows
        .iter()
        .filter(|row| registration_block_code(row.get::<_, &str>(1)) == code);
    match (matching.next(), matching.next()) {
        (Some(row), None) => Ok(row.get(0)),
        _ => Err(RegistrationDbError::InvalidUnit),
    }
}

pub struct ApprovedRegistrationDbOutcome {
    pub unit_id: i64,
    pub email: String,
}

/// When an approval takes effect: the tenant's move-in date and the site's today.
#[derive(Debug, Clone, Copy)]
pub struct ApprovalDates {
    pub effective_date: chrono::NaiveDate,
    pub today: chrono::NaiveDate,
}

pub async fn approve_registration_in_db(
    pool: Option<&Pool>,
    site: i64,
    request_id: &str,
    person_id: Option<i64>,
    password_hash: &str,
    dates: ApprovalDates,
    decided_by: Option<i64>,
) -> Result<Option<ApprovedRegistrationDbOutcome>, RegistrationDbError> {
    let Some(mut client) = crate::db::security_connection(pool)
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?
    else {
        return Ok(None);
    };
    let tx = client
        .transaction()
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?;
    // Tenant guardrail (RLS, V21): other sites' rows are invisible from here on.
    super::tenant_guard::tx_bind_tenant(&tx, site)
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?;
    let row = tx
        .query_opt(
            "SELECT block,unit_no,full_name,email,phone,is_resident,status FROM pending_registrations WHERE request_id=$1 AND site_id=$2 FOR UPDATE",
            &[&request_id, &site],
        )
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?
        .ok_or(RegistrationDbError::NotFound)?;
    if row.get::<_, String>(6) != "PENDING" {
        return Err(RegistrationDbError::Conflict);
    }
    let block: String = row.get(0);
    let number: i32 = row.get(1);
    let name: String = row.get(2);
    let email: String = row.get(3);
    let phone: String = row.get(4);
    let resident: bool = row.get(5);
    let active = tx
        .query_opt(
            "SELECT 1 FROM sites WHERE id=$1 AND status IN ('ACTIVE','TRIAL') AND deleted_at IS NULL FOR SHARE",
            &[&site],
        )
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?
        .is_some();
    if !active {
        return Err(RegistrationDbError::NotFound);
    }
    let unit_id = resolve_registration_unit(&tx, site, &block, number).await?;
    let role = if resident {
        crate::models::Role::HomeResident
    } else {
        crate::models::Role::HomeOwner
    };
    // A manager may have already recorded the applicant as a person without
    // creating a login. Reuse that card only when both email and name match.
    let matching_card = if person_id.is_none() {
        tx.query_opt(
            "SELECT id, full_name FROM persons WHERE site_id=$1 AND lower(trim(email))=lower(trim($2)) AND deleted_at IS NULL AND merged_into_person_id IS NULL FOR UPDATE",
            &[&site, &email],
        )
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?
    } else {
        None
    };
    let mut matched_id = match matching_card {
        Some(card) => {
            let existing_name: String = card.get(1);
            if crate::domain::fold_turkish(existing_name.trim())
                != crate::domain::fold_turkish(name.trim())
            {
                return Err(RegistrationDbError::PersonNameMismatch);
            }
            Some(card.get::<_, i64>(0))
        }
        None => None,
    };
    // The manager may have recorded the tenant without an email. In that
    // case the application can activate that same person, provided the
    // current tenant's name matches and no different email is overwritten.
    if resident && person_id.is_none() && matched_id.is_none() {
        // The occupancy transition later rechecks the lock in the same transaction.
        let snapshot =
            super::occupancy_repository::lock_unit_snapshot(&tx, site, unit_id, dates.today)
                .await
                .map_err(|_| RegistrationDbError::Unavailable)?;
        if let Some(session) = snapshot.session.filter(|session| {
            session.role == crate::domain::unit_state::SessionRole::Tenant
                && crate::domain::fold_turkish(session.full_name.trim())
                    == crate::domain::fold_turkish(name.trim())
        }) {
            let card = tx.query_opt(
                "SELECT id FROM persons WHERE id=$1 AND site_id=$2 AND deleted_at IS NULL AND merged_into_person_id IS NULL AND (email IS NULL OR trim(email)='') FOR UPDATE",
                &[&session.person_id, &site],
            ).await.map_err(|_| RegistrationDbError::Unavailable)?;
            if card.is_some() {
                tx.execute(
                    "UPDATE persons SET email=$1, version=version+1 WHERE id=$2 AND site_id=$3",
                    &[&email, &session.person_id, &site],
                )
                .await
                .map_err(|_| RegistrationDbError::Unavailable)?;
                matched_id = Some(session.person_id);
            }
        }
    }
    let person = if let Some(chosen) = person_id.or(matched_id) {
        let card = tx
            .query_opt(
                "SELECT id FROM persons WHERE id=$1 AND site_id=$2 AND deleted_at IS NULL AND merged_into_person_id IS NULL FOR UPDATE",
                &[&chosen, &site],
            )
            .await
            .map_err(|_| RegistrationDbError::Unavailable)?
            .ok_or(RegistrationDbError::NotFound)?;
        let has_login = tx
            .query_opt(
                // person-scope: person — the person id was resolved within the site
                "SELECT 1 FROM users WHERE person_id=$1 AND is_active",
                &[&chosen],
            )
            .await
            .map_err(|_| RegistrationDbError::Unavailable)?
            .is_some();
        if has_login {
            return Err(RegistrationDbError::Conflict);
        }
        card.get::<_, i64>(0)
    } else {
        super::person_repository::resolve_new_site_person(
            &tx,
            &name,
            Some(&phone),
            Some(&email),
            role.as_str(),
            site,
            true,
        )
        .await
        .map_err(|_| RegistrationDbError::Conflict)?
    };
    // person-scope: site — registers the approved person's login for the site
    let user_id: i64 = tx
        .query_one(
            "INSERT INTO users(site_id,person_id,email,password_hash,role,must_change_password) VALUES ($1,$2,$3,$4,$5,true) RETURNING id",
            &[&site, &person, &email, &password_hash, &role.as_str()],
        )
        .await
        .map_err(|_| RegistrationDbError::Conflict)?
        .get(0);
    tx.execute(
        // person-scope: site — role row for the approved person's site
        "INSERT INTO user_site_roles(user_id,site_id,role) VALUES ($1,$2,$3)",
        &[&user_id, &site, &role.as_str()],
    )
    .await
    .map_err(|_| RegistrationDbError::Unavailable)?;
    approve_registration_occupancy(&tx, site, unit_id, person, resident, dates).await?;
    tx.execute(
        "UPDATE pending_registrations SET status='APPROVED', decided_by=$3, decided_at=NOW() WHERE request_id=$1 AND site_id=$2",
        &[&request_id, &site, &decided_by],
    )
    .await
    .map_err(|_| RegistrationDbError::Unavailable)?;
    tx.commit()
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?;
    Ok(Some(ApprovedRegistrationDbOutcome { unit_id, email }))
}

async fn approve_registration_occupancy(
    tx: &deadpool_postgres::Transaction<'_>,
    site: i64,
    unit: i64,
    person: i64,
    tenant: bool,
    dates: ApprovalDates,
) -> Result<(), RegistrationDbError> {
    use super::occupancy_repository::{self as repo, OccupancyError, TransitionInput};
    use crate::domain::unit_state::{self, Command};

    let refuse = |e: OccupancyError| match e {
        OccupancyError::Storage(detail) => {
            tracing::error!(error = %detail, "Registration approval occupancy storage failure");
            RegistrationDbError::Unavailable
        }
        other => {
            tracing::warn!(unit_id = unit, reason = %other, "Registration approval refused by unit state");
            match other {
                OccupancyError::Rule(unit_state::TransitionError::OwnerRequired) => {
                    RegistrationDbError::OwnerRequired
                }
                OccupancyError::Rule(unit_state::TransitionError::BeforeVacancy {
                    date,
                    vacant_since,
                }) => RegistrationDbError::BeforeVacancy { date, vacant_since },
                _ => RegistrationDbError::Conflict,
            }
        }
    };
    // Only a tenant's move-in can be backdated; an owner is registered as of today.
    let today = dates.today;
    let input = TransitionInput {
        effective_date: if tenant { dates.effective_date } else { today },
        today,
        tenant_person_id: tenant.then_some(person),
        owner_person_id: (!tenant).then_some(person),
        new_owner_person_id: None,
        notes: None,
    };
    if tenant {
        let snapshot = repo::lock_unit_snapshot(tx, site, unit, today)
            .await
            .map_err(refuse)?;
        if snapshot.state.occupancy == unit_state::Occupancy::TenantOccupied
            && snapshot.session.as_ref().is_some_and(|session| {
                session.role == unit_state::SessionRole::Tenant && session.person_id == person
            })
        {
            return Ok(());
        }
        let command = unit_state::tenant_entry_command(snapshot.state);
        repo::apply_occupancy_command(tx, site, unit, command, &input)
            .await
            .map_err(refuse)?;
        return Ok(());
    }
    let snapshot = repo::lock_unit_snapshot(tx, site, unit, today)
        .await
        .map_err(refuse)?;
    let plan = unit_state::plan(snapshot.state, Command::RegisterOwner { resides: true })
        .map_err(|e| refuse(e.into()))?;
    tx.execute(
        "INSERT INTO unit_ownerships (unit_id, person_id, share_percentage, start_date, is_active) VALUES ($1, $2, 100.00, $3, TRUE)",
        &[&unit, &person, &today],
    )
    .await
    .map_err(|_| RegistrationDbError::Unavailable)?;
    repo::execute_plan(tx, &snapshot, plan, Some(person), &input)
        .await
        .map_err(refuse)?;
    Ok(())
}

/// Decided (approved or rejected) requests of one site, newest decision first.
/// Contact details are left out: the history answers who decided what, and why.
pub async fn fetch_registration_history_in_db(
    pool: Option<&Pool>,
    site_num: i64,
) -> Option<Vec<RegistrationDecisionResponse>> {
    let mut conn = pool?.get().await.ok()?;
    let client = super::tenant_guard::begin_tenant_read(&mut conn, site_num)
        .await
        .ok()?;
    let rows_res = client
        .query(
            "SELECT r.request_id, r.block, r.unit_no, r.full_name, r.is_resident, r.status, r.submitted_at, r.decided_at, p.full_name, r.rejection_reason
             FROM pending_registrations r
             LEFT JOIN users u ON u.id = r.decided_by
             LEFT JOIN persons p ON p.id = u.person_id
             WHERE r.site_id = $1 AND r.status IN ('APPROVED','REJECTED')
             ORDER BY r.decided_at DESC NULLS LAST, r.submitted_at DESC
             LIMIT 100",
            &[&site_num],
        )
        .await;
    let rows = super::base::logged(rows_res, "fetch_registration_history_in_db")?;
    Some(
        rows.into_iter()
            .map(|row| RegistrationDecisionResponse {
                request_id: row.get(0),
                block: row.get(1),
                unit_no: row.get(2),
                full_name: row.get(3),
                is_resident: row.get(4),
                status: row.get(5),
                submitted_at: row.get(6),
                decided_at: row.get(7),
                decided_by_name: row.get(8),
                rejection_reason: row.get(9),
            })
            .collect(),
    )
}

pub async fn reject_registration_in_db(
    pool: Option<&Pool>,
    site: i64,
    request_id: &str,
    reason: Option<&str>,
    decided_by: Option<i64>,
) -> Result<Option<PendingRegistrationResponse>, RegistrationDbError> {
    let Some(mut client) = crate::db::security_connection(pool)
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?
    else {
        return Ok(None);
    };
    let tx = client
        .transaction()
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?;
    super::tenant_guard::tx_bind_tenant(&tx, site)
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?;
    let row = tx
        .query_opt(
            "UPDATE pending_registrations SET status='REJECTED', rejection_reason=$3, decided_by=$4, decided_at=NOW() WHERE request_id=$1 AND site_id=$2 AND status='PENDING' RETURNING block,unit_no,floor,full_name,email,phone,is_resident,submitted_at",
            &[&request_id, &site, &reason, &decided_by],
        )
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?
        .ok_or(RegistrationDbError::NotFound)?;
    let result = PendingRegistrationResponse {
        request_id: request_id.to_string(),
        site_id: site.to_string(),
        block: row.get(0),
        unit_no: row.get(1),
        floor: row.get(2),
        full_name: row.get(3),
        email: row.get(4),
        phone: row.get(5),
        is_resident: row.get(6),
        status: crate::models::RegistrationStatus::Rejected,
        submitted_at: row.get(7),
    };
    tx.commit()
        .await
        .map_err(|_| RegistrationDbError::Unavailable)?;
    Ok(Some(result))
}
