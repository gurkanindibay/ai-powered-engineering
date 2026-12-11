//! Persistence for accountant and auditor accounts (#1056).

use super::activation_repository::tx_store_activation_token;
use chrono::{DateTime, NaiveDate, Utc};
use deadpool_postgres::{Pool, Transaction};

use crate::db::{person_repository, tx_bind_platform, tx_bind_tenant, DbResult};
use crate::models::{AccountantDataAgreement, ProfessionalAccount, Role};

/// Name of the constraint raised when a manager would audit their own site.
pub const SELF_AUDIT_CONSTRAINT: &str = "chk_no_self_audit";

/// What an invitation needs to know about the person invited.
/// A prepared activation link: only its digest is stored.
pub struct NewActivation<'a> {
    pub digest: &'a str,
    pub expires_at: DateTime<Utc>,
}

pub struct Invitation<'a> {
    pub activation: NewActivation<'a>,
    pub site: i64,
    pub caller_user_id: i64,
    pub email: &'a str,
    pub full_name: &'a str,
    pub role: Role,
    pub agreement: Option<(NaiveDate, &'a str)>,
    pub recorded_by: &'a str,
}

/// The stored outcome of an invitation.
pub enum InviteOutcome {
    /// The account has the role; `pending` means it was never activated, so the
    /// activation link was stored and has to be sent.
    Granted {
        user_id: i64,
        name: String,
        pending: bool,
    },
    /// The address belongs to an account that cannot take a site role.
    Refused,
    /// The caller invited their own account.
    OwnAccount,
}

pub async fn invite(pool: &Pool, input: &Invitation<'_>) -> DbResult<InviteOutcome> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, input.site).await?;
    let existing = tx
        .query_opt(
            // person-scope: identity — a login address is unique across sites; only id, role and activation state are read
            "SELECT u.id, u.role, (u.password_hash IS NOT NULL OR u.google_sub IS NOT NULL),
                    COALESCE(p.full_name, u.email)
             FROM users u LEFT JOIN persons p ON p.id = u.person_id
             WHERE lower(u.email) = lower($1) AND u.is_active
             FOR UPDATE OF u",
            &[&input.email],
        )
        .await?;
    let (user_id, name, activated) = match existing {
        Some(row) => {
            let user_id: i64 = row.get(0);
            if row.get::<_, String>(1) == Role::SaasAdmin.as_str() {
                return Ok(InviteOutcome::Refused);
            }
            if user_id == input.caller_user_id {
                return Ok(InviteOutcome::OwnAccount);
            }
            (user_id, row.get::<_, String>(3), row.get::<_, bool>(2))
        }
        None => (
            create_account(&tx, input).await?,
            input.full_name.to_string(),
            false,
        ),
    };
    // person-scope: site — inserts the user_site_roles row for the site in $2
    tx.execute(
        "INSERT INTO user_site_roles (user_id, site_id, role) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING",
        &[&user_id, &input.site, &input.role.as_str()],
    )
    .await?;
    if let Some((signed_on, reference)) = input.agreement {
        write_agreement(
            &tx,
            input.site,
            user_id,
            signed_on,
            reference,
            input.recorded_by,
        )
        .await?;
    }
    if !activated {
        store_activation(&tx, user_id, input.site, &input.activation).await?;
    }
    tx.commit().await?;
    Ok(InviteOutcome::Granted {
        user_id,
        name,
        pending: !activated,
    })
}

async fn store_activation(
    tx: &Transaction<'_>,
    user: i64,
    site: i64,
    activation: &NewActivation<'_>,
) -> DbResult<()> {
    tx_store_activation_token(
        tx,
        user,
        Some(site),
        "ACTIVATE",
        None,
        activation.digest,
        activation.expires_at,
    )
    .await?;
    Ok(())
}

/// A new login without a password, linked to the site's person card for the address.
async fn create_account(tx: &Transaction<'_>, input: &Invitation<'_>) -> DbResult<i64> {
    let person = match tx
        .query_opt(
            "SELECT id FROM persons WHERE site_id = $1 AND lower(email) = lower($2) AND deleted_at IS NULL",
            &[&input.site, &input.email],
        )
        .await?
    {
        Some(row) => row.get::<_, i64>(0),
        None => {
            person_repository::insert_site_person(
                tx,
                input.full_name,
                None,
                Some(input.email),
                input.role.as_str(),
                Some(input.site),
            )
            .await?
        }
    };
    let row = tx
        .query_one(
            // person-scope: site — creates the login for the person card in the site in $1
            "INSERT INTO users (site_id, email, password_hash, role, must_change_password, person_id)
             VALUES ($1, $2, NULL, $3, false, $4) RETURNING id",
            &[&input.site, &input.email, &input.role.as_str(), &person],
        )
        .await?;
    Ok(row.get(0))
}

async fn write_agreement(
    tx: &Transaction<'_>,
    site: i64,
    accountant: i64,
    signed_on: NaiveDate,
    reference: &str,
    recorded_by: &str,
) -> DbResult<()> {
    tx.execute(
        "UPDATE accountant_data_agreements SET revoked_at = now(), revoked_by = $3
         WHERE site_id = $1 AND accountant_user_id = $2 AND revoked_at IS NULL",
        &[&site, &accountant, &recorded_by],
    )
    .await?;
    tx.execute(
        "INSERT INTO accountant_data_agreements (site_id, accountant_user_id, signed_on, reference, recorded_by)
         VALUES ($1, $2, $3, $4, $5)",
        &[&site, &accountant, &signed_on, &reference, &recorded_by],
    )
    .await?;
    Ok(())
}

/// The site's accountants and auditors, with their current agreement.
pub async fn list(pool: &Pool, site: i64) -> DbResult<Vec<ProfessionalAccount>> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    let rows = tx
        .query(
            // person-scope: site — the accounts holding a professional role in the site in $1
            "SELECT u.id::text, COALESCE(p.full_name, u.email), u.email, r.role,
                    (u.password_hash IS NOT NULL OR u.google_sub IS NOT NULL),
                    a.signed_on, a.reference
             FROM user_site_roles r
             JOIN users u ON u.id = r.user_id AND u.is_active
             LEFT JOIN persons p ON p.id = u.person_id
             LEFT JOIN accountant_data_agreements a
               ON a.site_id = r.site_id AND a.accountant_user_id = u.id
              AND a.revoked_at IS NULL AND r.role = 'ACCOUNTANT'
             WHERE r.site_id = $1 AND r.role IN ('ACCOUNTANT', 'AUDITOR')
             ORDER BY r.role, 2",
            &[&site],
        )
        .await?;
    tx.commit().await?;
    rows.iter()
        .map(|row| {
            let role = Role::parse(&row.get::<_, String>(3))?;
            Ok(ProfessionalAccount::new(
                row.get(0),
                row.get(1),
                row.get(2),
                role,
                row.get(4),
                row.get::<_, Option<NaiveDate>>(5)
                    .zip(row.get::<_, Option<String>>(6)),
            ))
        })
        .collect::<Result<Vec<_>, String>>()
        .map_err(Into::into)
}

/// A fresh activation token for a never-activated holder of `role` in the site.
pub enum ResendOutcome {
    Issued { name: String, email: String },
    NotFound,
    AlreadyActive,
}

pub async fn resend(
    pool: &Pool,
    site: i64,
    user: i64,
    role: Role,
    activation: &NewActivation<'_>,
) -> DbResult<ResendOutcome> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    let Some(row) = tx
        .query_opt(
            // person-scope: site — the holder of the role in the site in $2
            "SELECT COALESCE(p.full_name, u.email), u.email,
                    (u.password_hash IS NOT NULL OR u.google_sub IS NOT NULL)
             FROM user_site_roles r
             JOIN users u ON u.id = r.user_id AND u.is_active
             LEFT JOIN persons p ON p.id = u.person_id
             WHERE r.user_id = $1 AND r.site_id = $2 AND r.role = $3",
            &[&user, &site, &role.as_str()],
        )
        .await?
    else {
        return Ok(ResendOutcome::NotFound);
    };
    if row.get::<_, bool>(2) {
        return Ok(ResendOutcome::AlreadyActive);
    }
    store_activation(&tx, user, site, activation).await?;
    tx.commit().await?;
    Ok(ResendOutcome::Issued {
        name: row.get(0),
        email: row.get(1),
    })
}

/// Ends the role: the row, the agreement and the sessions acting in it on this
/// site go. The person's sessions in other roles stay signed in.
/// Returns `false` when the account did not hold the role.
pub async fn remove(
    pool: &Pool,
    site: i64,
    user: i64,
    role: Role,
    removed_by: &str,
) -> DbResult<bool> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    let removed = tx
        .execute(
            "DELETE FROM user_site_roles WHERE user_id = $1 AND site_id = $2 AND role = $3",
            &[&user, &site, &role.as_str()],
        )
        .await?;
    if removed == 0 {
        return Ok(false);
    }
    if role == Role::Accountant {
        tx.execute(
            "UPDATE accountant_data_agreements SET revoked_at = now(), revoked_by = $3
             WHERE site_id = $1 AND accountant_user_id = $2 AND revoked_at IS NULL",
            &[&site, &user, &removed_by],
        )
        .await?;
    }
    tx.execute(
        "UPDATE auth_sessions s SET revoked_at = now()
           FROM users u
          WHERE u.id = s.user_id AND s.user_id = $1 AND s.site_id = $2 AND s.revoked_at IS NULL
            AND COALESCE(s.active_role, u.role) = $3",
        &[&user, &site, &role.as_str()],
    )
    .await?;
    tx.commit().await?;
    Ok(true)
}

/// Records the signed agreement of an accountant already invited to the site.
/// Returns `false` when the account is not an accountant of the site.
pub async fn record_agreement(
    pool: &Pool,
    site: i64,
    accountant: i64,
    signed_on: NaiveDate,
    reference: &str,
    recorded_by: &str,
) -> DbResult<bool> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    if tx
        .query_opt(
            "SELECT 1 FROM user_site_roles WHERE user_id = $1 AND site_id = $2 AND role = 'ACCOUNTANT' FOR UPDATE",
            &[&accountant, &site],
        )
        .await?
        .is_none()
    {
        return Ok(false);
    }
    write_agreement(&tx, site, accountant, signed_on, reference, recorded_by).await?;
    tx.commit().await?;
    Ok(true)
}

/// The `(site, role)` professional rows of one account, for active sites only.
/// Accountant rows count only with a recorded agreement (RL-4).
pub async fn professional_profiles(pool: &Pool, user: i64) -> DbResult<Vec<(String, Role)>> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    // tenant-guard: platform — one account's profiles span sites.
    tx_bind_platform(&tx).await?;
    let rows = tx
        .query(
            // person-scope: identity — the authenticated user's own role rows
            "SELECT r.site_id::text, r.role
             FROM user_site_roles r
             JOIN sites s ON s.id = r.site_id AND s.status IN ('ACTIVE', 'TRIAL') AND s.deleted_at IS NULL
             WHERE r.user_id = $1 AND r.role IN ('ACCOUNTANT', 'AUDITOR')
               AND (r.role <> 'ACCOUNTANT' OR EXISTS (
                    SELECT 1 FROM accountant_data_agreements a
                    WHERE a.site_id = r.site_id AND a.accountant_user_id = r.user_id AND a.revoked_at IS NULL))
             ORDER BY r.site_id, r.role",
            &[&user],
        )
        .await?;
    tx.commit().await?;
    rows.iter()
        .map(|row| Ok((row.get(0), Role::parse(&row.get::<_, String>(1))?)))
        .collect::<Result<Vec<_>, String>>()
        .map_err(Into::into)
}

/// Every professional role row, for the in-memory read model.
pub async fn load_all(
    pool: &Pool,
) -> DbResult<(
    Vec<crate::models::UserSiteRoleRecord>,
    Vec<AccountantDataAgreement>,
)> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    // tenant-guard: platform — boot snapshot across tenants.
    tx_bind_platform(&tx).await?;
    let roles = tx
        .query(
            // person-scope: platform — boot snapshot of professional role rows
            "SELECT user_id::text, site_id::text, role FROM user_site_roles
             WHERE role IN ('ACCOUNTANT', 'AUDITOR') ORDER BY id",
            &[],
        )
        .await?;
    let agreements = tx
        .query(
            "SELECT accountant_user_id::text, site_id::text, signed_on, reference
             FROM accountant_data_agreements WHERE revoked_at IS NULL ORDER BY id",
            &[],
        )
        .await?;
    tx.commit().await?;
    let roles = roles
        .iter()
        .map(|row| {
            Ok(crate::models::UserSiteRoleRecord {
                user_id: row.get(0),
                site_id: row.get(1),
                role: Role::parse(&row.get::<_, String>(2))?,
            })
        })
        .collect::<Result<Vec<_>, String>>()?;
    let agreements = agreements
        .iter()
        .map(|row| AccountantDataAgreement {
            user_id: row.get(0),
            site_id: row.get(1),
            signed_on: row.get(2),
            reference: row.get(3),
        })
        .collect();
    Ok((roles, agreements))
}
