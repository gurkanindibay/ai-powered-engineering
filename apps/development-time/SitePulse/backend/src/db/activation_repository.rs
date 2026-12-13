//! PostgreSQL persistence for single-use account activation and email-confirmation tokens.

use chrono::{DateTime, Utc};
use deadpool_postgres::{GenericClient, Pool};

use super::base::RepositoryError;

/// Result returned when checking/issuing an activation target in PostgreSQL.
pub enum ActivationLookup {
    Ok {
        user_id: i64,
        name: String,
        email: String,
    },
    UnitNotFound,
    NoLoginAccount,
    AlreadyActive,
}

/// Persists a hashed activation/confirmation token inside the caller's transaction,
/// voiding any older unused token of the same purpose.
pub async fn tx_store_activation_token<C: GenericClient>(
    client: &C,
    user_id: i64,
    site_id: Option<i64>,
    purpose: &str,
    new_email: Option<&str>,
    token_digest: &str,
    expires_at: DateTime<Utc>,
) -> Result<(), tokio_postgres::Error> {
    client
        .execute(
            "UPDATE account_activations SET used_at = now() WHERE user_id = $1 AND purpose = $2 AND used_at IS NULL",
            &[&user_id, &purpose],
        )
        .await?;
    client
        .execute(
            "INSERT INTO account_activations (token_hash, user_id, site_id, purpose, new_email, expires_at) VALUES ($1, $2, $3, $4, $5, $6)",
            &[
                &token_digest,
                &user_id,
                &site_id,
                &purpose,
                &new_email,
                &expires_at,
            ],
        )
        .await?;
    Ok(())
}

pub async fn issue_unit_activation_in_db(
    pool: &Pool,
    site: i64,
    unit: i64,
    tenant: bool,
    token_digest: &str,
    expires_at: DateTime<Utc>,
) -> Result<ActivationLookup, RepositoryError> {
    let mut connection = pool.get().await?;
    let tx = connection.transaction().await?;
    super::tenant_guard::tx_bind_tenant(&tx, site).await?;
    let sql = if tenant {
        "SELECT usr.id, COALESCE(p.full_name, ''), usr.email, usr.password_hash IS NULL AND usr.google_sub IS NULL FROM units u \
         JOIN persons p ON p.id = u.tenant_person_id JOIN users usr ON usr.person_id = p.id AND usr.is_active \
         WHERE u.id = $1 AND u.site_id = $2 AND u.deleted_at IS NULL"
    } else {
        "SELECT usr.id, COALESCE(p.full_name, ''), usr.email, usr.password_hash IS NULL AND usr.google_sub IS NULL FROM units u \
         JOIN persons p ON p.id = u.owner_person_id JOIN users usr ON usr.person_id = p.id AND usr.is_active \
         WHERE u.id = $1 AND u.site_id = $2 AND u.deleted_at IS NULL"
    };
    let unit_exists = tx
        .query_opt(
            "SELECT 1 FROM units WHERE id = $1 AND site_id = $2 AND deleted_at IS NULL",
            &[&unit, &site],
        )
        .await?
        .is_some();
    if !unit_exists {
        return Ok(ActivationLookup::UnitNotFound);
    }
    let Some(row) = tx.query_opt(sql, &[&unit, &site]).await? else {
        return Ok(ActivationLookup::NoLoginAccount);
    };
    let user_id: i64 = row.get(0);
    let awaiting: bool = row.get(3);
    if !awaiting {
        return Ok(ActivationLookup::AlreadyActive);
    }
    tx_store_activation_token(
        &tx,
        user_id,
        Some(site),
        "ACTIVATE",
        None,
        token_digest,
        expires_at,
    )
    .await?;
    tx.commit().await?;
    Ok(ActivationLookup::Ok {
        user_id,
        name: row.get(1),
        email: row.get(2),
    })
}

async fn consume_activation_token<C: GenericClient>(
    client: &C,
    digest: &str,
    expected_purpose: &str,
) -> Result<Option<(i64, Option<String>)>, tokio_postgres::Error> {
    let Some(row) = client
        .query_opt(
            "UPDATE account_activations SET used_at = now() WHERE token_hash = $1 AND used_at IS NULL AND expires_at > now() RETURNING user_id, purpose, new_email",
            &[&digest],
        )
        .await?
    else {
        return Ok(None);
    };
    let stored: String = row.get(1);
    if stored != expected_purpose {
        return Ok(None);
    }
    Ok(Some((row.get(0), row.get(2))))
}

/// Consumes an activation token and sets the account's first password atomically.
/// Returns `Ok(Some(user_id))` on success, `Ok(None)` for any invalid/expired token.
pub async fn activate_account_in_db(
    pool: &Pool,
    digest: &str,
    password_hash: &str,
) -> Result<Option<i64>, RepositoryError> {
    let mut client = pool.get().await?;
    // tenant-guard: platform — identity flow keyed by a one-time token; the
    // site is unknown until it is consumed and only users/activations change.
    let tx = client.transaction().await?;
    super::tenant_guard::tx_bind_platform(&tx).await?;
    let Some((user_id, _)) = consume_activation_token(&tx, digest, "ACTIVATE").await? else {
        return Ok(None);
    };
    let updated = tx
        .execute(
            // person-scope: identity — the activation token names the user; no site is known yet
            "UPDATE users SET password_hash = $1, must_change_password = false WHERE id = $2 AND is_active AND password_hash IS NULL AND google_sub IS NULL",
            &[&password_hash, &user_id],
        )
        .await?;
    if updated != 1 {
        return Ok(None);
    }
    tx.commit().await?;
    Ok(Some(user_id))
}

/// Consumes an `EMAIL_CHANGE` token and updates both `users` and linked `persons`.
/// Returns `Ok(Some((user_id_str, new_email)))`, or `Ok(None)` if invalid/taken.
pub async fn confirm_email_change_in_db(
    pool: &Pool,
    digest: &str,
) -> Result<Option<(String, String)>, RepositoryError> {
    let mut client = pool.get().await?;
    // tenant-guard: platform — identity flow keyed by a one-time token (users only).
    let tx = client.transaction().await?;
    super::tenant_guard::tx_bind_platform(&tx).await?;
    let Some((user_id, maybe_email)) =
        consume_activation_token(&tx, digest, "EMAIL_CHANGE").await?
    else {
        return Ok(None);
    };
    let Some(new_email) = maybe_email else {
        return Ok(None);
    };
    let taken = tx
        .query_opt(
            // person-scope: identity — activation flow: the user id comes from the token and its person id from that user
            "SELECT 1 FROM users WHERE lower(email) = lower($1) AND id <> $2 AND is_active",
            &[&new_email, &user_id],
        )
        .await?;
    if taken.is_some() {
        return Ok(None);
    }
    let Some(row) = tx
        .query_opt(
            // person-scope: identity — the activation names its user; no site is known yet
            "UPDATE users SET email = $1 WHERE id = $2 AND is_active RETURNING person_id",
            &[&new_email, &user_id],
        )
        .await?
    else {
        return Ok(None);
    };
    let person_id: Option<i64> = row.get(0);
    if let Some(person_id) = person_id {
        tx.execute(
            // person-scope: identity — the person id comes from the activated user
            "UPDATE persons SET email = $1 WHERE id = $2",
            &[&new_email, &person_id],
        )
        .await?;
    }
    tx.commit().await?;
    Ok(Some((user_id.to_string(), new_email)))
}

/// Issue a reset for an active password account under platform identity scope.
pub async fn issue_password_reset(
    pool: &Pool,
    email: &str,
    digest: &str,
    expires_at: DateTime<Utc>,
) -> Result<Option<(i64, String, String)>, RepositoryError> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    super::tenant_guard::tx_bind_platform(&tx).await?;
    // person-scope: identity — recovery starts with a globally unique login email.
    let row = tx.query_opt("SELECT u.id, COALESCE(p.full_name, ''), u.email, u.site_id FROM users u LEFT JOIN persons p ON p.id = u.person_id WHERE lower(trim(u.email)) = $1 AND u.is_active AND (u.password_hash IS NOT NULL OR u.google_sub IS NULL) FOR UPDATE OF u", &[&email]).await?;
    let Some(row) = row else { return Ok(None) };
    let id: i64 = row.get(0);
    let site: Option<i64> = row.get(3);
    if tx.query_opt("SELECT 1 FROM account_activations WHERE user_id = $1 AND purpose = 'PASSWORD_RESET' AND created_at > now() - interval '1 minute'", &[&id]).await?.is_some() { return Ok(None); }
    tx_store_activation_token(&tx, id, site, "PASSWORD_RESET", None, digest, expires_at).await?;
    let recovery_email: String = row.get(2);
    tx.execute(
        "UPDATE account_activations SET recovery_email = $1 WHERE token_hash = $2",
        &[&recovery_email, &digest],
    )
    .await?;
    let result = (id, row.get(1), recovery_email);
    tx.commit().await?;
    Ok(Some(result))
}

/// Outcome of a recovery attempt, with policy failures distinct from unusable links.
#[derive(Debug, PartialEq, Eq)]
pub enum PasswordResetResult {
    InvalidToken,
    PasswordRejected(String),
    Reset(i64),
}

/// Atomically validate and consume the token, change the password and revoke all sessions.
pub async fn reset_password_in_db(
    pool: &Pool,
    digest: &str,
    hash: &str,
    password: &str,
) -> Result<PasswordResetResult, RepositoryError> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    super::tenant_guard::tx_bind_platform(&tx).await?;
    // Resolve without locking, then acquire the user lock before the token lock,
    // matching issuance. The guarded UPDATE below rechecks all token conditions.
    let Some(row) = tx.query_opt("SELECT user_id FROM account_activations WHERE token_hash = $1 AND purpose = 'PASSWORD_RESET'", &[&digest]).await? else { return Ok(PasswordResetResult::InvalidToken) };
    let id: i64 = row.get(0);
    // person-scope: identity — the token identifies the account to lock.
    let Some(user) = tx.query_opt("SELECT email FROM users WHERE id = $1 AND is_active AND (password_hash IS NOT NULL OR google_sub IS NULL) FOR UPDATE", &[&id]).await? else { return Ok(PasswordResetResult::InvalidToken) };
    let email: String = user.get(0);
    let valid = tx.query_opt("SELECT 1 FROM account_activations WHERE token_hash = $1 AND user_id = $2 AND purpose = 'PASSWORD_RESET' AND used_at IS NULL AND expires_at > now() AND lower(trim(recovery_email)) = lower(trim($3))", &[&digest, &id, &email]).await?.is_some();
    if !valid {
        return Ok(PasswordResetResult::InvalidToken);
    }
    if let Err(message) = crate::auth::validate_password_for_account(password, &email, "") {
        return Ok(PasswordResetResult::PasswordRejected(message));
    }
    let consumed = tx.execute("UPDATE account_activations SET used_at = now() WHERE token_hash = $1 AND user_id = $2 AND purpose = 'PASSWORD_RESET' AND used_at IS NULL AND expires_at > now() AND lower(trim(recovery_email)) = lower(trim($3))", &[&digest, &id, &email]).await?;
    if consumed != 1 {
        return Ok(PasswordResetResult::InvalidToken);
    }
    // person-scope: identity — the one-time token identifies the account.
    let updated = tx.execute("UPDATE users SET password_hash = $1, must_change_password = false WHERE id = $2 AND is_active AND (password_hash IS NOT NULL OR google_sub IS NULL)", &[&hash, &id]).await?;
    if updated != 1 {
        return Ok(PasswordResetResult::InvalidToken);
    }
    tx.execute(
        "UPDATE auth_sessions SET revoked_at = now() WHERE user_id = $1 AND revoked_at IS NULL",
        &[&id],
    )
    .await?;
    tx.commit().await?;
    Ok(PasswordResetResult::Reset(id))
}
