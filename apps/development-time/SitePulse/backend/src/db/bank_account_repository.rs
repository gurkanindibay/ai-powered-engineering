use chrono::{DateTime, Utc};
use deadpool_postgres::Pool;
use tracing::info;

use super::base::{parse_id_to_i64, require_id, RepositoryError};
use crate::models::SiteBankAccount;
pub async fn save_site_bank_account(
    pool: &Pool,
    account: &SiteBankAccount,
) -> Result<(), RepositoryError> {
    let mut client = pool.get().await?;
    let maybe_id = parse_id_to_i64(&account.id);
    let site_id_num =
        require_id("entity", &account.site_id).map_err(RepositoryError::InvalidInput)?;
    let config_by_num = account.configured_by.as_deref().and_then(parse_id_to_i64);
    let tx = super::tenant_guard::begin_tenant_tx(&mut client, site_id_num).await?;

    match maybe_id {
        Some(id_num) if id_num > 0 => {
            tx
                .execute(
                    r#"
                    INSERT INTO site_bank_accounts (id, site_id, bank_code, bank_name, iban, account_holder, statement_format, is_active, configured_by, created_at, updated_at)
                    VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
                    ON CONFLICT (id) DO UPDATE SET
                        site_id = EXCLUDED.site_id,
                        bank_code = EXCLUDED.bank_code,
                        bank_name = EXCLUDED.bank_name,
                        iban = EXCLUDED.iban,
                        account_holder = EXCLUDED.account_holder,
                        statement_format = EXCLUDED.statement_format,
                        is_active = EXCLUDED.is_active,
                        configured_by = EXCLUDED.configured_by,
                        updated_at = CURRENT_TIMESTAMP
                    "#,
                    &[
                        &id_num,
                        &site_id_num,
                        &account.bank_code,
                        &account.bank_name,
                        &account.iban,
                        &account.account_holder,
                        &account.statement_format,
                        &account.is_active,
                        &config_by_num,
                        &account.created_at,
                        &account.updated_at,
                    ],
                )
                .await?;
            info!(
                "Saved site bank account {} (numeric ID: {}) to PostgreSQL",
                account.id, id_num
            );
        }
        _ => {
            let row = tx
                .query_one(
                    r#"
                    INSERT INTO site_bank_accounts (site_id, bank_code, bank_name, iban, account_holder, statement_format, is_active, configured_by, created_at, updated_at)
                    VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
                    RETURNING id
                    "#,
                    &[
                        &site_id_num,
                        &account.bank_code,
                        &account.bank_name,
                        &account.iban,
                        &account.account_holder,
                        &account.statement_format,
                        &account.is_active,
                        &config_by_num,
                        &account.created_at,
                        &account.updated_at,
                    ],
                )
                .await?;
            let new_id: i64 = row.get(0);
            info!(
                "Saved site bank account (auto-assigned ID: {}) to PostgreSQL",
                new_id
            );
        }
    }
    tx.commit().await?;
    Ok(())
}

pub async fn get_active_site_bank_account(
    pool: &Pool,
    site_id: &str,
) -> Result<Option<SiteBankAccount>, RepositoryError> {
    let mut client = pool.get().await?;
    let site_id_num = require_id("entity", site_id).map_err(RepositoryError::InvalidInput)?;
    let tx = super::tenant_guard::begin_tenant_read(&mut client, site_id_num).await?;
    let row = tx
        .query_opt(
            "SELECT id, site_id, bank_code, bank_name, iban, account_holder, statement_format, is_active, configured_by, created_at, updated_at FROM site_bank_accounts WHERE site_id = $1 AND is_active = TRUE ORDER BY updated_at DESC LIMIT 1",
            &[&site_id_num],
        )
        .await?;
    tx.commit().await?;

    Ok(row.as_ref().map(account_from_row))
}

/// Every active account of the site: one per account type can be active at once.
pub async fn list_active_site_bank_accounts(
    pool: &Pool,
    site_id: &str,
) -> Result<Vec<SiteBankAccount>, RepositoryError> {
    let mut client = pool.get().await?;
    let site_id_num = require_id("entity", site_id).map_err(RepositoryError::InvalidInput)?;
    let tx = super::tenant_guard::begin_tenant_read(&mut client, site_id_num).await?;
    let rows = tx
        .query(
            "SELECT id, site_id, bank_code, bank_name, iban, account_holder, statement_format, is_active, configured_by, created_at, updated_at FROM site_bank_accounts WHERE site_id = $1 AND is_active = TRUE ORDER BY id",
            &[&site_id_num],
        )
        .await?;
    tx.commit().await?;
    Ok(rows.iter().map(account_from_row).collect())
}

fn account_from_row(row: &tokio_postgres::Row) -> SiteBankAccount {
    let id: i64 = row.get(0);
    let site_id: i64 = row.get(1);
    let configured_by: Option<i64> = row.get(8);
    let created_at: Option<DateTime<Utc>> = row.get(9);
    let updated_at: Option<DateTime<Utc>> = row.get(10);
    SiteBankAccount {
        id: id.to_string(),
        site_id: site_id.to_string(),
        bank_code: row.get(2),
        bank_name: row.get(3),
        iban: row.get(4),
        account_holder: row.get(5),
        statement_format: row.get(6),
        is_active: row.get(7),
        configured_by: configured_by.map(|c| c.to_string()),
        created_at: created_at.unwrap_or_else(Utc::now),
        updated_at: updated_at.unwrap_or_else(Utc::now),
    }
}

/// Finds the site that owns an active bank account by its normalized IBAN.
pub async fn find_site_for_active_iban(
    pool: &Pool,
    iban: &str,
) -> Result<Option<(String, String)>, RepositoryError> {
    let mut client = pool.get().await?;
    let tx = super::tenant_guard::begin_platform_read(&mut client).await?;
    let account = tx
        .query_opt(
            "SELECT site_id, id FROM site_bank_accounts WHERE iban = $1 AND is_active = TRUE ORDER BY updated_at DESC LIMIT 1",
            &[&iban],
        )
        .await?
        .map(|row| {
            let site_id: i64 = row.get(0);
            let account_id: i64 = row.get(1);
            (site_id.to_string(), account_id.to_string())
        });
    tx.commit().await?;
    Ok(account)
}

/// Deactivates previous active bank accounts for `site_id` and inserts a new active one,
/// returning the newly assigned row id.
#[allow(clippy::too_many_arguments)]
pub async fn replace_active_site_bank_account(
    pool: &Pool,
    site_id_num: i64,
    bank_code: &str,
    bank_display_name: &str,
    iban_clean: &str,
    account_holder: &str,
    format_str: &str,
    configured_by: Option<i64>,
    now: DateTime<Utc>,
) -> Result<i64, RepositoryError> {
    let mut conn = pool.get().await?;
    let client = super::tenant_guard::begin_tenant_tx(&mut conn, site_id_num).await?;
    client
        .execute(
            "UPDATE site_bank_accounts SET is_active = false, updated_at = CURRENT_TIMESTAMP WHERE site_id = $1 AND is_active = true",
            &[&site_id_num],
        )
        .await?;
    let row = client
        .query_one(
            r#"
            INSERT INTO site_bank_accounts (site_id, bank_code, bank_name, iban, account_holder, statement_format, is_active, configured_by, created_at, updated_at)
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
            RETURNING id
            "#,
            &[
                &site_id_num,
                &bank_code,
                &bank_display_name,
                &iban_clean,
                &account_holder,
                &format_str,
                &true,
                &configured_by,
                &now,
                &now,
            ],
        )
        .await?;
    let db_id: i64 = row.get(0);
    client.commit().await?;
    Ok(db_id)
}
