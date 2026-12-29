//! Application service wrappers for dues periods, accrual batches, and run logs.

use std::collections::HashSet;

use deadpool_postgres::Pool;

use crate::db::{self, DbResult};
pub use crate::db::{AccrualBatch, AccrualRunRecord, CommittedAccrual};
use crate::models::{DebtorType, DuesPeriod};

pub async fn save_dues_period(pool: &Pool, period: &DuesPeriod) -> DbResult<()> {
    db::save_dues_period(pool, period).await
}

pub async fn tenanted_unit_ids(pool: &Pool, site_id: &str) -> DbResult<HashSet<String>> {
    db::tenanted_unit_ids(pool, site_id).await
}

pub async fn owned_unit_ids(pool: &Pool, site_id: &str) -> DbResult<HashSet<String>> {
    db::owned_unit_ids(pool, site_id).await
}

pub async fn canonical_unit_ids(
    pool: Option<&Pool>,
    site_id: &str,
) -> DbResult<Option<HashSet<String>>> {
    db::unit_repository::canonical_unit_ids(pool, site_id).await
}

/// Who owes a flat's charge: its tenant, else its titled owner. A flat with
/// neither has no debtor and must not be charged.
pub(crate) fn primary_debtor(is_owned: bool, is_tenanted: bool) -> Option<DebtorType> {
    if is_tenanted {
        Some(DebtorType::Tenant)
    } else if is_owned {
        Some(DebtorType::Owner)
    } else {
        None
    }
}

pub async fn commit_accrual_batch(
    pool: &Pool,
    batch: &AccrualBatch<'_>,
) -> DbResult<CommittedAccrual> {
    db::commit_accrual_batch(pool, batch).await
}

pub async fn list_accrual_runs(
    pool: &Pool,
    site_id: &str,
    limit: i64,
) -> DbResult<Vec<AccrualRunRecord>> {
    db::list_accrual_runs(pool, site_id, limit).await
}

/// Skipped units that are not already counted as vacant without an accrual, so a
/// period names each flat once. A skip line reads `<unit label>: <reason>`, as
/// `accrue_monthly_dues` and the scheduler write it: this match depends on that
/// `<label>:` prefix (pinned by `a_vacant_flat_that_was_skipped_is_not_counted_twice`).
pub fn skipped_besides(skipped: &[String], vacant_labels: &[String]) -> usize {
    skipped
        .iter()
        .filter(|line| {
            !vacant_labels.iter().any(|label| {
                line.strip_prefix(label.as_str())
                    .is_some_and(|rest| rest.starts_with(':'))
            })
        })
        .count()
}

/// [`skipped_besides`] for the vacant units of `inner` without an accrual.
pub(crate) fn skipped_besides_vacant(
    inner: &crate::state::AppStateInner,
    skipped: &[String],
    vacant_unit_ids: &[&str],
) -> usize {
    let labels: Vec<String> = inner
        .units
        .iter()
        .filter(|unit| vacant_unit_ids.contains(&unit.id.as_str()))
        .map(|unit| inner.unit_label(&unit.block_id, unit.unit_number))
        .collect();
    skipped_besides(skipped, &labels)
}

/// Units skipped by the latest accrual run of each billing period of a site.
pub async fn skipped_units_by_period(
    pool: &Pool,
    site_id: &str,
) -> DbResult<std::collections::HashMap<String, Vec<String>>> {
    let mut latest = std::collections::HashMap::new();
    for run in db::list_accrual_runs(pool, site_id, 1000).await? {
        latest.entry(run.period_key).or_insert(run.skipped_units);
    }
    Ok(latest)
}
