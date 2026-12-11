//! Tenant-scoped PostgreSQL persistence for Y3 audit reports and RL-5 board settings.

use deadpool_postgres::Pool;

use crate::db::{base::require_id, tenant_guard::tx_bind_tenant};
use crate::domain::finance_error::{FinanceError, FinanceResult};
use crate::domain::fiscal_year::FiscalYearState;
use crate::models::{FiscalYearAuditReport, FiscalYearSnapshot};

#[derive(Clone)]
pub enum FiscalYearAuditRepository {
    Memory,
    Postgres(Pool),
}

impl FiscalYearAuditRepository {
    pub fn for_pool(pool: Option<&Pool>) -> Self {
        pool.cloned().map_or(Self::Memory, Self::Postgres)
    }

    pub async fn save_unanimity_setting(
        &self,
        actor_id: &str,
        actor_role: &str,
        site_id: &str,
        unanimity_required: bool,
        request_id: &str,
    ) -> FinanceResult<()> {
        let Self::Postgres(pool) = self else {
            return Ok(());
        };
        let site = require_id("site", site_id).map_err(FinanceError::Invalid)?;
        let mut conn = pool.get().await.map_err(unavailable)?;
        let tx = conn.transaction().await.map_err(unavailable)?;
        tx_bind_tenant(&tx, site).await.map_err(unavailable)?;
        tx.execute(
            "UPDATE sites SET audit_board_unanimity_required=$2 WHERE id=$1 AND deleted_at IS NULL",
            &[&site, &unanimity_required],
        )
        .await
        .map_err(unavailable)?;
        tx.execute(
            "INSERT INTO audit_events \
             (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
             VALUES ($1,'USER',$2,$3,$4,'AUDIT_BOARD_SETTINGS_UPDATED','site',$5,'SUCCESS',\
             jsonb_build_object('unanimity_required',$6::boolean))",
            &[
                &request_id,
                &actor_id,
                &actor_role,
                &site,
                &site_id,
                &unanimity_required,
            ],
        )
        .await
        .map_err(unavailable)?;
        tx.commit().await.map_err(unavailable)?;
        Ok(())
    }

    pub async fn save_audit_report_in_tx(
        tx: &deadpool_postgres::Transaction<'_>,
        actor_id: &str,
        actor_role: &str,
        report: &FiscalYearAuditReport,
        transitioned_to_audited: bool,
        updated_snapshot: Option<&FiscalYearSnapshot>,
        request_id: &str,
    ) -> FinanceResult<String> {
        let site = require_id("site", &report.site_id).map_err(FinanceError::Invalid)?;
        let year_id =
            require_id("fiscal_year", &report.fiscal_year_id).map_err(FinanceError::Invalid)?;
        let findings = serde_json::to_value(&report.findings)
            .map(tokio_postgres::types::Json)
            .map_err(unavailable)?;
        let signatures = serde_json::to_value(&report.signatures)
            .map(tokio_postgres::types::Json)
            .map_err(unavailable)?;

        let row = tx
            .query_one(
                "INSERT INTO fiscal_year_audit_reports \
                 (site_id,fiscal_year_id,fiscal_year,snapshot_version,no_independent_review,status,summary,findings,signatures,signed_by,signed_at) \
                 VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) \
                 ON CONFLICT (site_id, fiscal_year, snapshot_version) WHERE status <> 'VOIDED' DO UPDATE SET \
                 no_independent_review=EXCLUDED.no_independent_review, status=EXCLUDED.status, \
                 summary=EXCLUDED.summary, findings=EXCLUDED.findings, signatures=EXCLUDED.signatures, \
                 signed_by=EXCLUDED.signed_by, signed_at=EXCLUDED.signed_at, updated_at=CURRENT_TIMESTAMP \
                 RETURNING id",
                &[
                    &site,
                    &year_id,
                    &report.fiscal_year,
                    &report.snapshot_version,
                    &report.no_independent_review,
                    &report.status,
                    &report.summary,
                    &findings,
                    &signatures,
                    &report.signed_by,
                    &report.signed_at,
                ],
            )
            .await
            .map_err(unavailable)?;
        let persisted_id: i64 = row.get(0);

        if transitioned_to_audited {
            let updated = tx
                .execute(
                    "UPDATE fiscal_years SET status=$3, audit_signature_voided=FALSE, updated_at=CURRENT_TIMESTAMP \
                     WHERE id=$1 AND site_id=$2 AND status=$4",
                    &[
                        &year_id,
                        &site,
                        &FiscalYearState::Audited.as_str(),
                        &FiscalYearState::Closed.as_str(),
                    ],
                )
                .await
                .map_err(unavailable)?;
            if updated != 1 {
                return Err(FinanceError::Conflict(
                    "Only a CLOSED fiscal year can be signed off for audit (Y3)".to_string(),
                ));
            }

            if let Some(snap) = updated_snapshot {
                let content = serde_json::to_value(snap)
                    .map(tokio_postgres::types::Json)
                    .map_err(unavailable)?;
                tx.execute(
                    "UPDATE fiscal_year_snapshots SET content=$4 \
                     WHERE site_id=$1 AND fiscal_year_id=$2 AND snapshot_version=$3",
                    &[&site, &year_id, &snap.snapshot_version, &content],
                )
                .await
                .map_err(unavailable)?;
            }

            tx.execute(
                "INSERT INTO audit_events \
                 (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
                 VALUES ($1,'USER',$2,$3,$4,'FISCAL_YEAR_AUDITED','fiscal_year',$5,'SUCCESS',\
                 jsonb_build_object('fiscal_year',$6::int,'no_independent_review',$7::boolean))",
                &[
                    &request_id,
                    &actor_id,
                    &actor_role,
                    &site,
                    &report.fiscal_year_id,
                    &report.fiscal_year,
                    &report.no_independent_review,
                ],
            )
            .await
            .map_err(unavailable)?;
        }

        Ok(persisted_id.to_string())
    }
}

fn unavailable<E: ToString>(error: E) -> FinanceError {
    FinanceError::Unavailable(error.to_string())
}
