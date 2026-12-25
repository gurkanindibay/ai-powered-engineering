//! Tenant-scoped PostgreSQL persistence for Y4/Y6 fiscal-year assembly decisions and T7 month locking.

use deadpool_postgres::Transaction;

use crate::db::base::require_id;
use crate::domain::finance_error::{conflict, FinanceError, FinanceResult};
use crate::domain::fiscal_year::FiscalYearState;
use crate::models::{
    AssemblyDecision, AssemblyDecisionOutcome, DuesPeriodStatus, FiscalYearAssemblyDecision,
};

fn unavailable(error: tokio_postgres::Error) -> FinanceError {
    FinanceError::Unavailable(error.to_string())
}

fn map_unique_conflict(error: tokio_postgres::Error) -> FinanceError {
    if error
        .as_db_error()
        .is_some_and(|db| db.code() == &tokio_postgres::error::SqlState::UNIQUE_VIOLATION)
    {
        conflict("Decision number conflicted with a concurrent decisions book entry; please retry")
    } else {
        unavailable(error)
    }
}

/// Inserts a new decisions-book row inside `tx` when the caller did not link an
/// existing `decision_id`, returning its generated primary key.
pub async fn insert_decisions_book_entry_in_tx(
    tx: &Transaction<'_>,
    decision: &AssemblyDecision,
) -> FinanceResult<i64> {
    let site = require_id("site", &decision.site_id).map_err(FinanceError::Invalid)?;
    let linked_budget_id = decision
        .linked_budget_id
        .as_deref()
        .map(|id| require_id("budget", id))
        .transpose()
        .map_err(FinanceError::Invalid)?;
    let row = tx
        .query_one(
            "INSERT INTO assembly_decisions \
             (site_id,meeting_id,decision_number,decided_on,title,text,outcome,rule,\
              yes_count,no_count,abstain_count,yes_land_share,total_land_share,\
              linked_budget_id,attachment_ref,recorded_by,created_at) \
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17) \
             RETURNING id",
            &[
                &site,
                &decision.meeting_id,
                &decision.decision_number,
                &decision.decided_on,
                &decision.title,
                &decision.text,
                &decision.outcome,
                &decision.rule,
                &decision.yes_count,
                &decision.no_count,
                &decision.abstain_count,
                &decision.yes_land_share,
                &decision.total_land_share,
                &linked_budget_id,
                &decision.attachment_ref,
                &decision.recorded_by,
                &decision.created_at,
            ],
        )
        .await
        .map_err(map_unique_conflict)?;
    Ok(row.get(0))
}

/// Persists a Y4 approval (`AUDITED -> LOCKED` + T7 month locks) or Y6 rejection
/// (`AUDITED` + `rejection_flag = TRUE`) inside the caller's lifecycle transaction.
pub async fn save_assembly_decision_in_tx(
    tx: &Transaction<'_>,
    actor_id: &str,
    actor_role: &str,
    record: &FiscalYearAssemblyDecision,
    locked_period_ids: &[String],
    request_id: &str,
) -> FinanceResult<String> {
    let site = require_id("site", &record.site_id).map_err(FinanceError::Invalid)?;
    let year_id =
        require_id("fiscal_year", &record.fiscal_year_id).map_err(FinanceError::Invalid)?;
    let manager_releases = tokio_postgres::types::Json(
        serde_json::to_value(&record.manager_releases)
            .map_err(|error| FinanceError::Unavailable(error.to_string()))?,
    );

    let adopted_budget = record
        .adopted_budget
        .as_ref()
        .map(serde_json::to_value)
        .transpose()
        .map_err(|error| FinanceError::Unavailable(error.to_string()))?
        .map(tokio_postgres::types::Json);

    let row = tx
        .query_one(
            "INSERT INTO fiscal_year_assembly_decisions \
             (site_id,fiscal_year_id,fiscal_year,decision_id,decision_number,outcome,decided_on,call_number,notes,recorded_by,recorded_at,manager_releases,adopted_budget) \
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13) \
             RETURNING id",
            &[
                &site,
                &year_id,
                &record.fiscal_year,
                &record.decision_id,
                &record.decision_number,
                &record.outcome.as_str(),
                &record.decided_on,
                &i16::try_from(record.call_number).unwrap_or(1),
                &record.notes,
                &record.recorded_by,
                &record.recorded_at,
                &manager_releases,
                &adopted_budget,
            ],
        )
        .await
        .map_err(unavailable)?;
    let persisted_id: i64 = row.get(0);

    match record.outcome {
        AssemblyDecisionOutcome::Approved => {
            // Y4: the latest non-voided year snapshot becomes FINAL with the lock.
            tx.execute(
                "UPDATE fiscal_year_snapshots SET content = content || \
                 jsonb_build_object('snapshot_status','FINAL','finalized_by',$3::text,'finalized_at',$4::text) \
                 WHERE site_id=$1 AND fiscal_year_id=$2 \
                 AND COALESCE(content->>'snapshot_status','DRAFT')='DRAFT' \
                 AND snapshot_version=(SELECT MAX(snapshot_version) FROM fiscal_year_snapshots \
                     WHERE site_id=$1 AND fiscal_year_id=$2 \
                     AND COALESCE(content->>'snapshot_status','DRAFT')<>'VOIDED')",
                &[
                    &site,
                    &year_id,
                    &record.recorded_by,
                    &record
                        .recorded_at
                        .to_rfc3339_opts(chrono::SecondsFormat::Micros, true),
                ],
            )
            .await
            .map_err(unavailable)?;

            let updated = tx
                .execute(
                    "UPDATE fiscal_years SET status=$3, rejection_flag=FALSE, updated_at=CURRENT_TIMESTAMP \
                     WHERE id=$1 AND site_id=$2 AND status=$4",
                    &[
                        &year_id,
                        &site,
                        &FiscalYearState::Locked.as_str(),
                        &FiscalYearState::Audited.as_str(),
                    ],
                )
                .await
                .map_err(unavailable)?;
            if updated != 1 {
                return Err(conflict(
                    "Only an AUDITED fiscal year can be locked by the assembly (Y4)",
                ));
            }

            let locked_str = DuesPeriodStatus::Locked.as_str();
            let closed_str = DuesPeriodStatus::Closed.as_str();
            for period_id_str in locked_period_ids {
                let period_id =
                    require_id("dues_period", period_id_str).map_err(FinanceError::Invalid)?;
                let period_updated = tx
                    .execute(
                        "UPDATE dues_periods SET status=$3 \
                         WHERE id=$1 AND site_id=$2 AND status=$4",
                        &[&period_id, &site, &locked_str, &closed_str],
                    )
                    .await
                    .map_err(unavailable)?;
                if period_updated != 1 {
                    return Err(conflict(
                        "All billing months in the fiscal year must be CLOSED before locking (T7)",
                    ));
                }
                tx.execute(
                    "INSERT INTO audit_events \
                     (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
                     VALUES ($1,'USER',$2,$3,$4,'DUES_PERIOD_LOCKED','dues_period',$5,'SUCCESS',\
                     jsonb_build_object('fiscal_year',$6::int,'decision_id',$7::bigint))",
                    &[
                        &request_id,
                        &actor_id,
                        &actor_role,
                        &site,
                        &period_id_str,
                        &record.fiscal_year,
                        &record.decision_id,
                    ],
                )
                .await
                .map_err(unavailable)?;
            }

            tx.execute(
                "INSERT INTO audit_events \
                 (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
                 VALUES ($1,'USER',$2,$3,$4,'FISCAL_YEAR_LOCKED','fiscal_year',$5,'SUCCESS',\
                 jsonb_build_object('fiscal_year',$6::int,'decision_id',$7::bigint,'decision_number',$8::int,'locked_months',$9::int))",
                &[
                    &request_id,
                    &actor_id,
                    &actor_role,
                    &site,
                    &record.fiscal_year_id,
                    &record.fiscal_year,
                    &record.decision_id,
                    &record.decision_number,
                    &i32::try_from(locked_period_ids.len()).unwrap_or(i32::MAX),
                ],
            )
            .await
            .map_err(unavailable)?;
        }
        AssemblyDecisionOutcome::Rejected => {
            let updated = tx
                .execute(
                    "UPDATE fiscal_years SET rejection_flag=TRUE, updated_at=CURRENT_TIMESTAMP \
                     WHERE id=$1 AND site_id=$2 AND status=$3",
                    &[&year_id, &site, &FiscalYearState::Audited.as_str()],
                )
                .await
                .map_err(unavailable)?;
            if updated != 1 {
                return Err(conflict(
                    "Only an AUDITED fiscal year can record an assembly rejection (Y6)",
                ));
            }
            tx.execute(
                "INSERT INTO audit_events \
                 (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
                 VALUES ($1,'USER',$2,$3,$4,'FISCAL_YEAR_REJECTED','fiscal_year',$5,'SUCCESS',\
                 jsonb_build_object('fiscal_year',$6::int,'decision_id',$7::bigint,'decision_number',$8::int))",
                &[
                    &request_id,
                    &actor_id,
                    &actor_role,
                    &site,
                    &record.fiscal_year_id,
                    &record.fiscal_year,
                    &record.decision_id,
                    &record.decision_number,
                ],
            )
            .await
            .map_err(unavailable)?;
        }
    }

    Ok(persisted_id.to_string())
}
