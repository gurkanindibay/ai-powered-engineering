//! A fault report's status change and its audit event, in one transaction.

use deadpool_postgres::Pool;

use super::audit_in_tx::{self, SuccessAudit};
use super::{finance_records as rec, require_id, tenant_guard, DbResult};
use crate::models::ResidentIssueReport;

pub async fn update_status_with_audit(
    pool: Option<&Pool>,
    report: &ResidentIssueReport,
    actor_id: &str,
    changes: &serde_json::Value,
) -> DbResult<()> {
    let Some(pool) = pool else {
        return Ok(());
    };
    let site_id = require_id("site", &report.site_id)?;
    // tenant-guard: platform — the report was looked up within the caller's site.
    let mut client = pool.get().await?;
    let tx = tenant_guard::begin_platform_tx(&mut client).await?;
    rec::update(&*tx, report).await?;
    let event = SuccessAudit {
        site_id,
        actor_id,
        action: "ISSUE_REPORT_STATUS_CHANGED",
        resource_type: "issue_report",
        resource_id: report.id,
        changes,
    };
    audit_in_tx::insert(&tx, event).await?;
    tx.commit().await?;
    Ok(())
}
