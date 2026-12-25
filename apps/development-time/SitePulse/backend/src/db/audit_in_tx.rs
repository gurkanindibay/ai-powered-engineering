//! The audit event written inside the transaction of the change it records.

use deadpool_postgres::Transaction;

use super::DbResult;

pub(super) struct SuccessAudit<'a> {
    pub site_id: i64,
    pub actor_id: &'a str,
    pub action: &'a str,
    pub resource_type: &'a str,
    pub resource_id: i64,
    pub changes: &'a serde_json::Value,
}

pub(super) async fn insert(tx: &Transaction<'_>, event: SuccessAudit<'_>) -> DbResult<()> {
    let context = crate::audit::current_context();
    let request_id = context.as_ref().map_or_else(
        || uuid::Uuid::new_v4().to_string(),
        |c| c.request_id.clone(),
    );
    let role = context.and_then(|c| c.actor_role);
    tx.execute(
        "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
         VALUES ($1,'USER',$2,$3,$4,$5,$6,$7,'SUCCESS',$8)",
        &[
            &request_id,
            &event.actor_id,
            &role,
            &event.site_id,
            &event.action,
            &event.resource_type,
            &event.resource_id.to_string(),
            event.changes,
        ],
    )
    .await?;
    Ok(())
}
