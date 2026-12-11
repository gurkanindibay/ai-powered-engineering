//! Persistence of management terms (#1007).

use deadpool_postgres::Pool;

use crate::db::{require_id, tx_bind_platform, tx_bind_tenant, DbResult};
use crate::models::{AssemblyScheduleSettings, ManagementTermRecord, Role};

#[derive(Clone)]
pub enum AssemblyScheduleRepository {
    Memory,
    Postgres(Pool),
}

impl AssemblyScheduleRepository {
    pub fn for_pool(pool: Option<&Pool>) -> Self {
        pool.cloned().map_or(Self::Memory, Self::Postgres)
    }

    pub async fn load(&self, site_id: &str) -> DbResult<Option<AssemblyScheduleSettings>> {
        match self {
            Self::Memory => Ok(None),
            Self::Postgres(pool) => {
                let site = require_id("site", site_id)?;
                assembly_schedule(pool, site).await.map(Some)
            }
        }
    }

    pub async fn save(&self, site_id: &str, settings: &AssemblyScheduleSettings) -> DbResult<()> {
        match self {
            Self::Memory => Ok(()),
            Self::Postgres(pool) => {
                let site = require_id("site", site_id)?;
                save_assembly_schedule(pool, site, settings).await
            }
        }
    }
}

const COLUMNS: &str = "site_id::text, user_id::text, role, starts_on, ends_before, decision_ref";

fn record(row: &tokio_postgres::Row) -> DbResult<ManagementTermRecord> {
    Ok(ManagementTermRecord {
        site_id: row.get(0),
        user_id: row.get(1),
        role: Role::parse(&row.get::<_, String>(2))?,
        starts_on: row.get(3),
        ends_before: row.get(4),
        decision_ref: row.get(5),
    })
}

fn site_query() -> String {
    format!("SELECT {COLUMNS} FROM management_terms WHERE site_id = $1 ORDER BY starts_on, role, user_id")
}

/// Every term of one site.
pub async fn site_terms(pool: &Pool, site: i64) -> DbResult<Vec<ManagementTermRecord>> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    let rows = tx.query(&site_query(), &[&site]).await?;
    tx.commit().await?;
    rows.iter().map(record).collect()
}

/// The terms of every site where `user` has ever been elected, including the
/// other holders' terms: they decide whether a role is governed by terms there.
pub async fn terms_around_user(pool: &Pool, user: i64) -> DbResult<Vec<ManagementTermRecord>> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    // tenant-guard: platform — one account's profiles span sites.
    tx_bind_platform(&tx).await?;
    let rows = tx
        .query(
            // person-scope: identity — terms of the authenticated user's own sites
            &format!(
                "SELECT {COLUMNS} FROM management_terms WHERE site_id IN (
                     SELECT site_id FROM users WHERE id = $1 AND site_id IS NOT NULL
                     UNION SELECT site_id FROM user_site_roles WHERE user_id = $1
                     UNION SELECT site_id FROM management_terms WHERE user_id = $1)"
            ),
            &[&user],
        )
        .await?;
    tx.commit().await?;
    rows.iter().map(record).collect()
}

/// Stores the site's terms after an election: new ones, and the end dates of
/// those the election closed. A per-site lock makes it safe across instances:
/// `false`, storing nothing, when the terms are no longer the `seen` ones the
/// election was worked out from.
pub async fn save_election(
    pool: &Pool,
    site: i64,
    seen: &[ManagementTermRecord],
    terms: &[ManagementTermRecord],
    recorded_by: &str,
) -> DbResult<bool> {
    save_election_with_handover(pool, site, seen, terms, recorded_by, None).await
}

/// [`save_election`], with the handover the election causes stored in the same
/// transaction (TM-6): neither is kept without the other.
pub async fn save_election_with_handover(
    pool: &Pool,
    site: i64,
    seen: &[ManagementTermRecord],
    terms: &[ManagementTermRecord],
    recorded_by: &str,
    handover: Option<&crate::models::ManagementHandover>,
) -> DbResult<bool> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    let saved = save_election_in_tx(&tx, site, seen, terms, recorded_by).await?;
    if saved {
        if let Some(handover) = handover {
            crate::db::management_handover_repository::insert_in_tx(&tx, site, handover).await?;
        }
        tx.commit().await?;
    }
    Ok(saved)
}

/// Stores an election inside an existing tenant-bound transaction.
pub(crate) async fn save_election_in_tx(
    tx: &deadpool_postgres::Transaction<'_>,
    site: i64,
    seen: &[ManagementTermRecord],
    terms: &[ManagementTermRecord],
    recorded_by: &str,
) -> DbResult<bool> {
    lock_election_in_tx(tx, site).await?;
    let current = tx
        .query(&site_query(), &[&site])
        .await?
        .iter()
        .map(record)
        .collect::<DbResult<Vec<_>>>()?;
    if current != seen {
        return Ok(false);
    }
    for term in terms {
        let user = crate::db::require_id("user", &term.user_id)?;
        tx.execute(
            "INSERT INTO management_terms (site_id,user_id,role,starts_on,ends_before,decision_ref,recorded_by)
             VALUES ($1,$2,$3,$4,$5,$6,$7)
             ON CONFLICT ON CONSTRAINT uq_management_terms
             DO UPDATE SET ends_before = EXCLUDED.ends_before",
            &[
                &site,
                &user,
                &term.role.as_str(),
                &term.starts_on,
                &term.ends_before,
                &term.decision_ref,
                &recorded_by,
            ],
        )
        .await?;
    }
    Ok(true)
}

/// Serializes a site's election snapshot with other election writers.
pub(crate) async fn lock_election_in_tx(
    tx: &deadpool_postgres::Transaction<'_>,
    site: i64,
) -> DbResult<()> {
    tx.execute(
        "SELECT pg_advisory_xact_lock(7709, hashtext($1::bigint::text))",
        &[&site],
    )
    .await?;
    Ok(())
}

pub async fn term_years(pool: &Pool, site: i64) -> DbResult<u8> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    let years: i16 = tx
        .query_one(
            "SELECT management_term_years FROM sites WHERE id = $1",
            &[&site],
        )
        .await?
        .get(0);
    tx.commit().await?;
    Ok(u8::try_from(years)?)
}

pub async fn assembly_schedule(pool: &Pool, site: i64) -> DbResult<AssemblyScheduleSettings> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    let row = tx
        .query_one(
            "SELECT assembly_plan_month, assembly_plan_article FROM sites WHERE id = $1",
            &[&site],
        )
        .await?;
    let month: Option<i16> = row.get(0);
    let settings = AssemblyScheduleSettings {
        plan_month: month.map(u8::try_from).transpose()?,
        plan_article: row.get(1),
    };
    tx.commit().await?;
    Ok(settings)
}

pub async fn save_assembly_schedule(
    pool: &Pool,
    site: i64,
    settings: &AssemblyScheduleSettings,
) -> DbResult<()> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    let month = settings.plan_month.map(i16::from);
    tx.execute(
        "UPDATE sites SET assembly_plan_month = $2, assembly_plan_article = $3 WHERE id = $1",
        &[&site, &month, &settings.plan_article],
    )
    .await?;
    tx.commit().await?;
    Ok(())
}

pub async fn save_term_years(pool: &Pool, site: i64, years: u8) -> DbResult<()> {
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    tx.execute(
        "UPDATE sites SET management_term_years = $2 WHERE id = $1",
        &[&site, &i16::from(years)],
    )
    .await?;
    tx.commit().await?;
    Ok(())
}

/// Every term of every site, for the platform-wide read model.
pub(crate) async fn all_terms(
    client: &deadpool_postgres::Transaction<'_>,
) -> DbResult<Vec<ManagementTermRecord>> {
    client
        .query(
            &format!(
                "SELECT {COLUMNS} FROM management_terms ORDER BY site_id, starts_on, role, user_id"
            ),
            &[],
        )
        .await?
        .iter()
        .map(record)
        .collect()
}
