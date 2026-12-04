//! Typed dues-report persistence port with PostgreSQL and memory adapters.

use std::future::Future;

use chrono::{DateTime, Utc};
use rust_decimal::Decimal;

use crate::models::{DebtAgingBracket, DebtAgingReport, DebtStatus, DebtorType};
use crate::services::dues_ledger;
use crate::state::{AppState, AppStateInner};

/// A ledger read that could not be served from PostgreSQL.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum LedgerReadError {
    #[error("ledger unavailable: {0}")]
    Unavailable(String),
}

pub trait DuesStore {
    fn debt_aging_report_at<'a>(
        &'a self,
        site_id: &'a str,
        now: DateTime<Utc>,
    ) -> impl Future<Output = Result<DebtAgingReport, LedgerReadError>> + Send + 'a;
}

pub enum DuesStoreBackend {
    Postgres(Box<PostgresDuesStore>),
    Memory(Box<MemoryDuesStore>),
}

pub struct PostgresDuesStore {
    state: AppState,
    pool: deadpool_postgres::Pool,
}

pub struct MemoryDuesStore {
    state: AppState,
}

pub fn dues_store(state: &AppState) -> DuesStoreBackend {
    match state.db_pool() {
        Some(pool) => DuesStoreBackend::Postgres(Box::new(PostgresDuesStore {
            state: state.clone(),
            pool: pool.clone(),
        })),
        None => DuesStoreBackend::Memory(Box::new(MemoryDuesStore {
            state: state.clone(),
        })),
    }
}

async fn site_today(state: &AppState, site_id: &str, now: DateTime<Utc>) -> chrono::NaiveDate {
    let inner = state.inner.read().await;
    crate::services::finance_common::site_today_at(&inner, site_id, now)
}

impl DuesStore for DuesStoreBackend {
    #[allow(clippy::manual_async_fn)]
    fn debt_aging_report_at<'a>(
        &'a self,
        site_id: &'a str,
        now: DateTime<Utc>,
    ) -> impl Future<Output = Result<DebtAgingReport, LedgerReadError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.debt_aging_report_at(site_id, now).await,
                Self::Memory(store) => store.debt_aging_report_at(site_id, now).await,
            }
        }
    }
}

impl DuesStore for PostgresDuesStore {
    #[allow(clippy::manual_async_fn)]
    fn debt_aging_report_at<'a>(
        &'a self,
        site_id: &'a str,
        now: DateTime<Utc>,
    ) -> impl Future<Output = Result<DebtAgingReport, LedgerReadError>> + Send + 'a {
        async move {
            let today = site_today(&self.state, site_id, now).await;
            crate::db::dues_repository::fetch_debt_aging_report_from_db(&self.pool, site_id, today)
                .await
                .map_err(|error| {
                    LedgerReadError::Unavailable(format!("debt aging report: {error}"))
                })
        }
    }
}

impl DuesStore for MemoryDuesStore {
    #[allow(clippy::manual_async_fn)]
    fn debt_aging_report_at<'a>(
        &'a self,
        site_id: &'a str,
        now: DateTime<Utc>,
    ) -> impl Future<Output = Result<DebtAgingReport, LedgerReadError>> + Send + 'a {
        async move {
            let today = site_today(&self.state, site_id, now).await;
            let inner = self.state.inner.read().await;
            Ok(build_memory_debt_aging_report(&inner, site_id, today))
        }
    }
}

fn build_memory_debt_aging_report(
    inner: &AppStateInner,
    site_id: &str,
    today: chrono::NaiveDate,
) -> DebtAgingReport {
    let mut brackets_map: std::collections::HashMap<(String, DebtorType), DebtAgingBracket> =
        std::collections::HashMap::new();
    let calc = crate::services::DuesCalculationService::new();

    for stored in &inner.dues {
        if stored.status == DebtStatus::Paid {
            continue;
        }
        let due = calc.calculate_delay_penalty(stored.clone(), today);
        let due = &due;
        let Some(unit) = inner.units.iter().find(|unit| unit.id == due.unit_id) else {
            continue;
        };
        if unit.site_id != site_id && site_id != "all" {
            continue;
        }

        let debtor_type = due.debtor_type;
        let tenant_id = unit
            .tenant_user_id
            .as_ref()
            .filter(|_| debtor_type == DebtorType::Tenant);
        let resident_name = if let Some(tenant_id) = tenant_id {
            inner
                .users
                .iter()
                .find(|user| &user.id == tenant_id)
                .map(|user| user.full_name.clone())
                .unwrap_or_else(|| "Kiracı".to_string())
        } else if let Some(owner_id) = &unit.owner_user_id {
            inner
                .users
                .iter()
                .find(|user| &user.id == owner_id)
                .map(|user| user.full_name.clone())
                .unwrap_or_else(|| "Kat Maliki".to_string())
        } else {
            "Daire Sakini".to_string()
        };

        let unit_label = inner.unit_label(&unit.block_id, unit.unit_number);
        let key = (unit.id.clone(), debtor_type);
        let bracket = brackets_map.entry(key).or_insert_with(|| DebtAgingBracket {
            unit_id: unit.id.clone(),
            unit_label,
            resident_name,
            debtor_type,
            current_due: Decimal::ZERO,
            overdue_1_30_days: Decimal::ZERO,
            overdue_31_60_days: Decimal::ZERO,
            overdue_60_plus_days: Decimal::ZERO,
            accrued_delay_penalty: Decimal::ZERO,
            total_outstanding: Decimal::ZERO,
        });

        let principal_remaining = dues_ledger::outstanding_principal(due);
        let penalty = dues_ledger::outstanding_penalty(due);
        bracket.accrued_delay_penalty += penalty;
        let days_overdue = (today - due.fee_due_date()).num_days();
        if days_overdue <= 0 {
            bracket.current_due += principal_remaining;
        } else if days_overdue <= 30 {
            bracket.overdue_1_30_days += principal_remaining;
        } else if days_overdue <= 60 {
            bracket.overdue_31_60_days += principal_remaining;
        } else {
            bracket.overdue_60_plus_days += principal_remaining;
        }
        bracket.total_outstanding += principal_remaining + penalty;
    }

    let mut brackets: Vec<_> = brackets_map.into_values().collect();
    brackets.sort_by_key(|bracket| std::cmp::Reverse(bracket.total_outstanding));
    let total_current = brackets.iter().map(|bracket| bracket.current_due).sum();
    let total_1_30_days = brackets
        .iter()
        .map(|bracket| bracket.overdue_1_30_days)
        .sum();
    let total_31_60_days = brackets
        .iter()
        .map(|bracket| bracket.overdue_31_60_days)
        .sum();
    let total_60_plus_days = brackets
        .iter()
        .map(|bracket| bracket.overdue_60_plus_days)
        .sum();
    let total_penalty = brackets
        .iter()
        .map(|bracket| bracket.accrued_delay_penalty)
        .sum();
    let grand_total = brackets
        .iter()
        .map(|bracket| bracket.total_outstanding)
        .sum();

    DebtAgingReport {
        as_of_date: today,
        total_current,
        total_1_30_days,
        total_31_60_days,
        total_60_plus_days,
        total_penalty,
        grand_total,
        brackets,
    }
}
