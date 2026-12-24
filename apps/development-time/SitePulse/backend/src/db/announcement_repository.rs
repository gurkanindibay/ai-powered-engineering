//! A change to a published announcement and its audit event, in one transaction.

use deadpool_postgres::Pool;

use super::{finance_records as rec, require_id, tenant_guard, DbResult};
use crate::models::Notification;

pub async fn update_with_audit(
    pool: &Pool,
    record: &Notification,
    actor_id: &str,
    action: &str,
    changes: &serde_json::Value,
) -> DbResult<()> {
    // tenant-guard: platform — the service pins the announcement's site_id.
    let mut client = pool.get().await?;
    let tx = tenant_guard::begin_platform_tx(&mut client).await?;
    rec::update(&*tx, record).await?;
    let context = crate::audit::current_context();
    let request_id = context.as_ref().map_or_else(
        || uuid::Uuid::new_v4().to_string(),
        |c| c.request_id.clone(),
    );
    let role = context.and_then(|c| c.actor_role);
    let site = require_id("site", &record.site_id)?;
    tx.execute(
        "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
         VALUES ($1,'USER',$2,$3,$4,$5,'announcement',$6,'SUCCESS',$7)",
        &[
            &request_id,
            &actor_id,
            &role,
            &site,
            &action,
            &record.id.to_string(),
            changes,
        ],
    )
    .await?;
    tx.commit().await?;
    Ok(())
}
