//! Tenant-scoped persistence for Y1 fiscal-year transitions.

use chrono::NaiveDate;
use deadpool_postgres::Pool;

use crate::{
    db::{base::require_id, tenant_guard::tx_bind_tenant},
    domain::fiscal_year::{FiscalYear, FiscalYearState},
};

#[derive(Clone)]
pub enum FiscalYearRepository {
    Memory,
    Postgres(Pool),
}

#[derive(Debug, Clone)]
pub struct FiscalYearStart {
    pub id: String,
    pub year: FiscalYear,
}

#[derive(Debug, Clone)]
pub struct FiscalYearSettingsSaved {
    pub y1_start: Option<FiscalYearStart>,
    pub effective_on: Option<NaiveDate>,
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
    ) -> Result<FiscalYearSettingsSaved, sitepulse_domain::domain::FinanceError> {
        if let Self::Postgres(pool) = self {
            return save_fiscal_year_settings_postgres(pool, site_id, settings, local_date).await;
        }
        Ok(FiscalYearSettingsSaved {
            y1_start: None,
            effective_on: None,
        })
    }

    pub async fn start_closing(
        &self,
        site_id: &str,
        year: FiscalYear,
        request_id: &str,
    ) -> Result<Option<FiscalYearStart>, Box<dyn std::error::Error + Send + Sync>> {
        self.start_closing_as(
            site_id,
            year,
            request_id,
            "SERVICE",
            "scheduler",
            "scheduler",
        )
        .await
    }

    /// Y1 started by a named caller instead of the scheduler.
    pub async fn start_closing_as(
        &self,
        site_id: &str,
        year: FiscalYear,
        request_id: &str,
        actor_kind: &str,
        actor_id: &str,
        actor_role: &str,
    ) -> Result<Option<FiscalYearStart>, Box<dyn std::error::Error + Send + Sync>> {
        let Self::Postgres(pool) = self else {
            return Ok(Some(FiscalYearStart {
                id: format!("{}:{}", site_id, year.year),
                year,
            }));
        };
        start_closing_postgres(
            pool, site_id, year, request_id, actor_kind, actor_id, actor_role,
        )
        .await
    }

    /// Clears a start-month effective date whose first year can never be
    /// stored, so a later year is not blocked by it (FY-7).
    pub async fn clear_effective_on(
        &self,
        site_id: &str,
    ) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        let Self::Postgres(pool) = self else {
            return Ok(());
        };
        let site = require_id("site", site_id)?;
        let mut client = pool.get().await?;
        let tx = client.transaction().await?;
        tx_bind_tenant(&tx, site).await?;
        tx.execute(
            "UPDATE sites SET fiscal_year_start_effective_on=NULL WHERE id=$1 AND deleted_at IS NULL",
            &[&site],
        )
        .await?;
        tx.commit().await?;
        Ok(())
    }
}

async fn start_closing_postgres(
    pool: &Pool,
    site_id: &str,
    year: FiscalYear,
    request_id: &str,
    actor_kind: &str,
    actor_id: &str,
    actor_role: &str,
) -> Result<Option<FiscalYearStart>, Box<dyn std::error::Error + Send + Sync>> {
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
    let open_status = FiscalYearState::Open.as_str();
    let closing_status = FiscalYearState::Open
        .transition(sitepulse_domain::domain::FiscalYearTransition::Y1StartClosing)?
        .as_str();
    let row = tx
        .query_opt(
            "INSERT INTO fiscal_years (site_id,fiscal_year,start_month,start_date,end_date,status) \
             VALUES ($1,$2,$3,$4,$5,$6) \
             ON CONFLICT (site_id,fiscal_year) DO UPDATE SET status=EXCLUDED.status,updated_at=CURRENT_TIMESTAMP \
             WHERE fiscal_years.status=$7 RETURNING id",
            &[
                &site,
                &year_number,
                &start_month,
                &year.start,
                &year.end,
                &closing_status,
                &open_status,
            ],
        )
        .await?;
    let started = row.map(|row| {
        let id: i64 = row.get(0);
        FiscalYearStart {
            id: id.to_string(),
            year,
        }
    });
    if let Some(started) = &started {
        tx.execute(
            // An older year caught up late must not end a later short first year.
            "UPDATE sites SET fiscal_year_start_effective_on=NULL WHERE id=$1 AND fiscal_year_start_effective_on <= $2",
            &[&site, &year.end],
        )
        .await?;
        tx.execute(
            "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
             VALUES ($1,$2,$3,$4,$5,'FISCAL_YEAR_CLOSING_STARTED','fiscal_year',$6,'SUCCESS',jsonb_build_object('fiscal_year',$7::int,'start_date',$8::date,'end_date',$9::date))",
            &[
                &request_id,
                &actor_kind,
                &actor_id,
                &actor_role,
                &site,
                &started.id,
                &year_number,
                &year.start,
                &year.end,
            ],
        )
        .await?;
    }
    tx.commit().await?;
    Ok(started)
}

async fn save_fiscal_year_settings_postgres(
    pool: &Pool,
    site_id: &str,
    settings: crate::models::FiscalYearSettings,
    local_date: NaiveDate,
) -> Result<
    crate::db::fiscal_year_repository::FiscalYearSettingsSaved,
    sitepulse_domain::domain::FinanceError,
> {
    use sitepulse_domain::domain::{
        plan_start_month_change, ExistingFiscalYear, FinanceError, FiscalYearState,
        StartMonthChange,
    };

    let closing_status = FiscalYearState::Open
        .transition(sitepulse_domain::domain::FiscalYearTransition::Y1StartClosing)
        .map_err(|_| FinanceError::Unavailable("Y1 transition is not configured".into()))?
        .as_str();

    let id =
        require_id("site", site_id).map_err(|error| FinanceError::Invalid(error.to_string()))?;
    let mut conn = pool
        .get()
        .await
        .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
    let tx = super::tenant_guard::begin_tenant_tx(&mut conn, id)
        .await
        .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
    let row = tx
        .query_opt(
            "SELECT fiscal_year_start_month,fiscal_year_start_effective_on FROM sites WHERE id=$1 AND deleted_at IS NULL FOR UPDATE",
            &[&id],
        )
        .await
        .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
    let Some(row) = row else {
        return Err(FinanceError::NotFound(format!(
            "Site {} not found",
            site_id
        )));
    };
    let current_month = sitepulse_domain::domain::parse_start_month(row.get(0))
        .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
    let effective_start: Option<NaiveDate> = row.get(1);
    let mut y1_start = None;
    let mut saved_effective_on = effective_start;
    if current_month != settings.start_month {
        let years = tx
            .query(
                "SELECT id,fiscal_year,start_month,start_date,end_date,status FROM fiscal_years WHERE site_id=$1 ORDER BY fiscal_year FOR UPDATE",
                &[&id],
            )
            .await
            .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
        let has_billing_activity = tx
            .query_one(
                "SELECT EXISTS(SELECT 1 FROM dues_periods WHERE site_id=$1)",
                &[&id],
            )
            .await
            .map_err(|error| FinanceError::Unavailable(error.to_string()))?
            .get::<_, bool>(0);
        let existing = years
            .iter()
            .map(|year| {
                Ok(ExistingFiscalYear {
                    year: year.get(1),
                    start_month: sitepulse_domain::domain::parse_start_month(year.get(2))
                        .map_err(|error| FinanceError::Unavailable(error.to_string()))?,
                    start: year.get(3),
                    end: year.get(4),
                    state: FiscalYearState::parse(&year.get::<_, String>(5)),
                })
            })
            .collect::<Result<Vec<_>, FinanceError>>()?;
        let change = plan_start_month_change(
            current_month,
            settings.start_month,
            effective_start,
            local_date,
            &existing,
            has_billing_activity,
        )
        .map_err(|error| FinanceError::Conflict(error.to_string()))?;
        if let StartMonthChange::EndsYear {
            year: fiscal_year,
            stored,
        } = change
        {
            let matching = stored.map(|index| &years[index]);
            let existing_year_state = matching.map(|year| {
                (
                    year.get::<_, i64>(0),
                    FiscalYearState::parse(&year.get::<_, String>(5)),
                )
            });
            match existing_year_state {
                Some((year_id, Some(FiscalYearState::Open))) => {
                    tx.execute(
                        "UPDATE fiscal_years SET status=$3,updated_at=CURRENT_TIMESTAMP WHERE id=$1 AND site_id=$2 AND status=$4",
                        &[&year_id, &id, &closing_status, &FiscalYearState::Open.as_str()],
                    )
                        .await
                    .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
                    record_fiscal_year_y1(&tx, id, year_id, fiscal_year, "fiscal-year-settings")
                        .await?;
                    y1_start = Some(crate::db::fiscal_year_repository::FiscalYearStart {
                        id: year_id.to_string(),
                        year: fiscal_year,
                    });
                }
                Some((year_id, Some(FiscalYearState::Closing))) => {
                    y1_start = Some(crate::db::fiscal_year_repository::FiscalYearStart {
                        id: year_id.to_string(),
                        year: fiscal_year,
                    });
                }
                Some((_, Some(_))) => {}
                Some((_, None)) => {
                    return Err(FinanceError::Unavailable(
                        "The stored fiscal year has an unknown state".into(),
                    ));
                }
                None => {
                    let start_month = i16::from(fiscal_year.start_month);
                    let inserted = tx
                        .query_one(
                            "INSERT INTO fiscal_years (site_id,fiscal_year,start_month,start_date,end_date,status) VALUES ($1,$2,$3,$4,$5,$6) RETURNING id",
                            &[&id, &fiscal_year.year, &start_month, &fiscal_year.start, &fiscal_year.end, &closing_status],
                        )
                        .await
                        .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
                    let year_id: i64 = inserted.get(0);
                    record_fiscal_year_y1(&tx, id, year_id, fiscal_year, "fiscal-year-settings")
                        .await?;
                    y1_start = Some(crate::db::fiscal_year_repository::FiscalYearStart {
                        id: year_id.to_string(),
                        year: fiscal_year,
                    });
                }
            }
        }
        let new_month = i16::from(settings.start_month);
        let effective_on =
            matches!(change, StartMonthChange::EndsYear { .. }).then_some(local_date);
        saved_effective_on = effective_on;
        tx.execute(
            "UPDATE sites SET fiscal_year_start_month=$2,fiscal_year_start_effective_on=$3 WHERE id=$1 AND deleted_at IS NULL",
            &[&id, &new_month, &effective_on],
        )
        .await
        .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
    }
    tx.commit()
        .await
        .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
    Ok(crate::db::fiscal_year_repository::FiscalYearSettingsSaved {
        y1_start,
        effective_on: saved_effective_on,
    })
}

async fn record_fiscal_year_y1(
    tx: &tokio_postgres::Transaction<'_>,
    site_id: i64,
    year_id: i64,
    year: sitepulse_domain::domain::FiscalYear,
    actor_id: &str,
) -> Result<(), sitepulse_domain::domain::FinanceError> {
    tx.execute(
        "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) VALUES ($1,'SERVICE',$2,'scheduler',$3,'FISCAL_YEAR_CLOSING_STARTED','fiscal_year',$4,'SUCCESS',jsonb_build_object('fiscal_year',$5::int,'start_date',$6::date,'end_date',$7::date))",
        &[&uuid::Uuid::new_v4().to_string(), &actor_id, &site_id, &year_id.to_string(), &year.year, &year.start, &year.end],
    )
    .await
    .map_err(|error| sitepulse_domain::domain::FinanceError::Unavailable(error.to_string()))?;
    Ok(())
}
