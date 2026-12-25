//! A change to a published announcement and its audit event, in one transaction.

use deadpool_postgres::Pool;

use super::{require_id, tenant_guard, DbResult};
use chrono::{DateTime, Utc};

/// The only fields a manager can change on a published announcement.
pub enum AnnouncementChange {
    Edit { title: String, body: String },
    Withdraw { at: DateTime<Utc>, by: String },
}

/// Applies `change` only while the announcement is still published. Returns
/// `false`, writing nothing, when it has been withdrawn in the meantime.
pub async fn update_with_audit(
    pool: &Pool,
    site_id: &str,
    id: i64,
    change: &AnnouncementChange,
    actor_id: &str,
    action: &str,
    changes: &serde_json::Value,
) -> DbResult<bool> {
    let site = require_id("site", site_id)?;
    // tenant-guard: platform — the statement is pinned to the caller's site_id.
    let mut client = pool.get().await?;
    let tx = tenant_guard::begin_platform_tx(&mut client).await?;
    let updated = match change {
        AnnouncementChange::Edit { title, body } => {
            tx.execute(
                "UPDATE notifications SET subject = $3, body = $4 \
                 WHERE id = $1 AND site_id = $2 AND withdrawn_at IS NULL",
                &[&id, &site, title, body],
            )
            .await?
        }
        AnnouncementChange::Withdraw { at, by } => {
            tx.execute(
                "UPDATE notifications SET withdrawn_at = $3, withdrawn_by = $4 \
                 WHERE id = $1 AND site_id = $2 AND withdrawn_at IS NULL",
                &[&id, &site, at, by],
            )
            .await?
        }
    };
    if updated == 0 {
        return Ok(false);
    }
    let context = crate::audit::current_context();
    let request_id = context.as_ref().map_or_else(
        || uuid::Uuid::new_v4().to_string(),
        |c| c.request_id.clone(),
    );
    let role = context.and_then(|c| c.actor_role);
    tx.execute(
        "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
         VALUES ($1,'USER',$2,$3,$4,$5,'announcement',$6,'SUCCESS',$7)",
        &[
            &request_id,
            &actor_id,
            &role,
            &site,
            &action,
            &id.to_string(),
            changes,
        ],
    )
    .await?;
    tx.commit().await?;
    Ok(true)
}
