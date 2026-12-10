//! Persists a year close (Y2) inside the caller's site-lifecycle transaction.

use deadpool_postgres::Transaction;

use crate::{
    db::billing_period_repository::BillingActor,
    domain::{
        finance_error::{conflict, FinanceError, FinanceResult},
        fiscal_year::FiscalYearState,
    },
    models::FiscalYearSnapshot,
};

/// Moves the year from `CLOSING` to `CLOSED`, stores its snapshot and audits it.
/// The caller holds the site's period lifecycle lock, so no month can change.
pub async fn close_fiscal_year_in_transaction(
    tx: &Transaction<'_>,
    actor: BillingActor<'_>,
    snapshot: &FiscalYearSnapshot,
    closed_status: FiscalYearState,
    request_id: &str,
) -> FinanceResult<()> {
    let site = parse(actor.site_id, "site")?;
    let year_id = parse(&snapshot.fiscal_year_id, "fiscal year")?;
    let updated = tx
        .execute(
            "UPDATE fiscal_years SET status=$3,snapshot_version=$4,snapshot_voided=FALSE,updated_at=CURRENT_TIMESTAMP \
             WHERE id=$1 AND site_id=$2 AND status=$5",
            &[
                &year_id,
                &site,
                &closed_status.as_str(),
                &snapshot.snapshot_version,
                &FiscalYearState::Closing.as_str(),
            ],
        )
        .await
        .map_err(unavailable)?;
    if updated != 1 {
        return Err(conflict(
            "The fiscal year is no longer waiting to be closed",
        ));
    }
    let content = serde_json::to_value(snapshot)
        .map(tokio_postgres::types::Json)
        .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
    tx.execute(
        "INSERT INTO fiscal_year_snapshots (site_id,fiscal_year_id,fiscal_year,snapshot_version,content,closed_by,closed_at) \
         VALUES ($1,$2,$3,$4,$5,$6,$7)",
        &[
            &site,
            &year_id,
            &snapshot.fiscal_year,
            &snapshot.snapshot_version,
            &content,
            &snapshot.closed_by,
            &snapshot.closed_at,
        ],
    )
    .await
    .map_err(unavailable)?;
    tx.execute(
        "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
         VALUES ($1,$2,$3,$4,$5,'FISCAL_YEAR_CLOSED','fiscal_year',$6,'SUCCESS',jsonb_build_object('fiscal_year',$7::int,'snapshot_version',$8::int))",
        &[
            &request_id,
            &actor.actor_kind,
            &actor.user_id,
            &actor.role_str,
            &site,
            &snapshot.fiscal_year_id,
            &snapshot.fiscal_year,
            &snapshot.snapshot_version,
        ],
    )
    .await
    .map_err(unavailable)?;
    Ok(())
}

fn parse(value: &str, what: &str) -> FinanceResult<i64> {
    crate::db::base::require_id(what, value)
        .map_err(|error| FinanceError::Invalid(error.to_string()))
}

fn unavailable(error: tokio_postgres::Error) -> FinanceError {
    FinanceError::Unavailable(error.to_string())
}
