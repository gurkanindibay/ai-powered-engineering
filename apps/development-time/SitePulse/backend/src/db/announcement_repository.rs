//! A change to a published announcement and its audit event, in one transaction.

use deadpool_postgres::Pool;

use super::audit_in_tx::{self, SuccessAudit};
use super::{require_id, tenant_guard, DbResult};
use chrono::{DateTime, Utc};

/// The only fields a manager can change on a published announcement.
pub enum AnnouncementChange {
    Edit {
        title: String,
        body: String,
        at: DateTime<Utc>,
    },
    Withdraw {
        at: DateTime<Utc>,
        by: String,
    },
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
        AnnouncementChange::Edit { title, body, at } => {
            tx.execute(
                "UPDATE notifications SET subject = $3, body = $4, edited_at = $5 \
                 WHERE id = $1 AND site_id = $2 AND withdrawn_at IS NULL",
                &[&id, &site, title, body, at],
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
    let event = SuccessAudit {
        site_id: site,
        actor_id,
        action,
        resource_type: "announcement",
        resource_id: id,
        changes,
    };
    audit_in_tx::insert(&tx, event).await?;
    tx.commit().await?;
    Ok(true)
}
