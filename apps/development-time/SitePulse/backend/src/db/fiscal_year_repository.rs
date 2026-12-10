//! Tenant-scoped persistence for Y1 fiscal-year transitions.

use chrono::NaiveDate;
use deadpool_postgres::Pool;

use crate::{
    db::{base::require_id, tenant_guard::tx_bind_tenant},
    domain::fiscal_year::FiscalYear,
};

#[derive(Clone)]
pub enum FiscalYearRepository {
    Memory,
    Postgres(Pool),
}

impl FiscalYearRepository {
    pub fn for_pool(pool: Option<&Pool>) -> Self {
        pool.cloned().map_or(Self::Memory, Self::Postgres)
    }

    pub async fn save_settings(
        &self,
        site_id: &str,
        settings: crate::models::FiscalYearSettings,
        local_date: NaiveDate,
    ) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        if let Self::Postgres(pool) = self {
            crate::db::save_fiscal_year_settings(pool, site_id, settings, local_date).await?;
        }
        Ok(())
    }

    pub async fn start_closing(
        &self,
        site_id: &str,
        year: FiscalYear,
        request_id: &str,
    ) -> Result<bool, Box<dyn std::error::Error + Send + Sync>> {
        let Self::Postgres(pool) = self else {
            return Ok(true);
        };
        start_closing_postgres(pool, site_id, year, request_id).await
    }
}

async fn start_closing_postgres(
    pool: &Pool,
    site_id: &str,
    year: FiscalYear,
    request_id: &str,
) -> Result<bool, Box<dyn std::error::Error + Send + Sync>> {
    let site = require_id("site", site_id)?;
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    tx_bind_tenant(&tx, site).await?;
    tx.query_opt(
        "SELECT id FROM sites WHERE id=$1 AND deleted_at IS NULL FOR UPDATE",
        &[&site],
    )
    .await?
    .ok_or_else(|| format!("Site {} not found", site_id))?;
    let year_number = year.year;
    let start_month = i16::from(year.start_month);
    let row = tx
        .query_opt(
            "INSERT INTO fiscal_years (site_id,fiscal_year,start_month,start_date,end_date,status) \
             VALUES ($1,$2,$3,$4,$5,'CLOSING') \
             ON CONFLICT (site_id,fiscal_year) DO UPDATE SET status='CLOSING',updated_at=CURRENT_TIMESTAMP \
             WHERE fiscal_years.status='OPEN' RETURNING id",
            &[&site, &year_number, &start_month, &year.start, &year.end],
        )
        .await?;
    let started = row.is_some();
    if let Some(row) = row {
        let id: i64 = row.get(0);
        tx.execute(
            "UPDATE sites SET fiscal_year_start_effective_on=NULL WHERE id=$1 AND fiscal_year_start_effective_on IS NOT NULL",
            &[&site],
        )
        .await?;
        tx.execute(
            "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
             VALUES ($1,'SYSTEM','scheduler','SYSTEM',$2,'FISCAL_YEAR_CLOSING_STARTED','fiscal_year',$3,'SUCCESS',jsonb_build_object('fiscal_year',$4::int,'start_date',$5::date,'end_date',$6::date))",
            &[&request_id, &site, &id.to_string(), &year_number, &year.start, &year.end],
        )
        .await?;
    }
    tx.commit().await?;
    Ok(started)
}
