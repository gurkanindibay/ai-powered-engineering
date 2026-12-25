//! Rejecting and staging unapproved reconciliation queue rows.

use super::*;

#[derive(Debug, Clone, Deserialize, Default)]
pub struct RejectReconciliationMatchRequest {
    pub site_id: String,
    #[serde(default)]
    pub reason: Option<String>,
}

pub async fn reject_reconciliation_match(
    Path(match_id): Path<String>,
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Json(mut payload): Json<RejectReconciliationMatchRequest>,
) -> Result<Json<ReconciliationMatch>, (StatusCode, String)> {
    scope.pin(&mut payload.site_id)?;

    // Phase 1 (state lock): tenant boundary and approval check
    {
        let inner = state.inner.read().await;
        let Some(queued) = inner
            .reconciliation_queue
            .iter()
            .find(|m| m.match_id == match_id)
        else {
            return Err((
                StatusCode::NOT_FOUND,
                format!("Match {} not found", match_id),
            ));
        };
        if queued.site_id.is_empty() {
            return Err((
                StatusCode::FORBIDDEN,
                format!(
                    "Match {} is not bound to a site and cannot be rejected",
                    match_id
                ),
            ));
        }
        if !crate::auth::same_id(&queued.site_id, &payload.site_id) {
            return Err((
                StatusCode::FORBIDDEN,
                format!(
                    "Match {} belongs to site {}, not {}",
                    match_id, queued.site_id, payload.site_id
                ),
            ));
        }
        if queued.status == ReconciliationStatus::Approved {
            return Err((
                StatusCode::CONFLICT,
                format!(
                    "Match {} is already approved and cannot be rejected",
                    match_id
                ),
            ));
        }
        if queued.status == ReconciliationStatus::Rejected {
            return Err((
                StatusCode::CONFLICT,
                format!("Match {} is already rejected", match_id),
            ));
        }
    }

    let reason_note = payload
        .reason
        .clone()
        .unwrap_or_else(|| "Rejected by manager".to_string());

    // Phase 2: update in PostgreSQL
    if let Some(p) = state.db_pool() {
        crate::services::ReconciliationService::update_status(
            p,
            &match_id,
            ReconciliationStatus::Rejected,
            Some(&reason_note),
        )
        .await
        .map_err(|e| {
            (
                StatusCode::SERVICE_UNAVAILABLE,
                crate::error::sanitized("Database write failed", &e),
            )
        })?;
    }

    // Phase 3: update in-memory read model
    let mut inner = state.inner.write().await;
    let Some(item) = inner
        .reconciliation_queue
        .iter_mut()
        .find(|m| m.match_id == match_id)
    else {
        return Err((
            StatusCode::NOT_FOUND,
            format!("Match {} not found", match_id),
        ));
    };
    item.status = ReconciliationStatus::Rejected;
    item.status_code = ReconciliationStatus::Rejected.as_str().to_string();
    item.notes = Some(reason_note);
    Ok(Json(item.clone()))
}

#[derive(Debug, Clone, Deserialize)]
pub struct StageReconciliationQueueRequest {
    pub site_id: String,
    pub matches: Vec<ReconciliationMatch>,
}

/// Persists unapproved statement rows parsed by the client (including binary
/// Excel files) so they survive reloads before approval or rejection.
pub async fn stage_reconciliation_queue(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Json(mut payload): Json<StageReconciliationQueueRequest>,
) -> Result<(StatusCode, Json<Vec<ReconciliationMatch>>), (StatusCode, String)> {
    scope.pin(&mut payload.site_id)?;
    if payload.matches.is_empty() {
        return Ok((StatusCode::CREATED, Json(Vec::new())));
    }

    let bank_service = SiteBankAccountService::new(state.clone());
    let active_account = bank_service
        .get_active_account(&payload.site_id)
        .await
        .map_err(|error| {
            (
                StatusCode::SERVICE_UNAVAILABLE,
                crate::error::sanitized("Bank account could not be read", &error),
            )
        })?;
    let site_bank_id = active_account
        .as_ref()
        .and_then(|a| crate::domain::parse_id_to_i64(&a.id));

    let candidates: Vec<ReconciliationMatch> = {
        let inner = state.inner.read().await;
        // match_id is globally unique in reconciliation_queue (PK), so deduplicate
        // against all sites to prevent cross-site conflicts or silent memory drops.
        let mut existing_match_ids: std::collections::HashSet<String> = inner
            .reconciliation_queue
            .iter()
            .map(|m| m.match_id.clone())
            .collect();

        // A line uploaded again (same reference, date, amount) is not stored twice,
        // whatever its status. Positional FILE-ROW-*/TXN-ROW-* ids are not compared.
        let line_key = |m: &ReconciliationMatch| {
            let id = m.transaction.transaction_id.trim();
            (!id.is_empty() && !id.starts_with("FILE-ROW-") && !id.starts_with("TXN-ROW-")).then(
                || {
                    (
                        id.to_string(),
                        m.transaction.date,
                        m.transaction.amount.normalize(),
                    )
                },
            )
        };
        let existing_lines: std::collections::HashSet<_> = inner
            .reconciliation_queue
            .iter()
            .filter(|m| crate::auth::same_id(&m.site_id, &payload.site_id))
            .filter_map(line_key)
            .collect();
        let mut added = Vec::new();
        for mut m in payload.matches {
            let match_id = m.match_id.trim().to_string();
            if match_id.is_empty() {
                tracing::debug!(
                    site_id = %payload.site_id,
                    "Skipping staged reconciliation row with empty match_id"
                );
                continue;
            }
            if existing_match_ids.contains(&match_id) {
                tracing::debug!(
                    site_id = %payload.site_id,
                    match_id = %match_id,
                    "Skipping already-staged reconciliation row"
                );
                continue;
            }
            if line_key(&m).is_some_and(|key| existing_lines.contains(&key)) {
                tracing::info!(
                    site_id = %payload.site_id,
                    match_id = %match_id,
                    "Skipping bank line that is already in the queue"
                );
                continue;
            }
            m.match_id = match_id.clone();
            m.site_id = payload.site_id.clone();
            // Staging never allows spoofing an already-approved or rejected payment.
            let staged_status = match m.status {
                ReconciliationStatus::Unmatched => ReconciliationStatus::Unmatched,
                ReconciliationStatus::AlreadyProcessed => ReconciliationStatus::AlreadyProcessed,
                _ => ReconciliationStatus::PendingApproval,
            };
            m.status = staged_status;
            m.status_code = staged_status.as_str().to_string();

            existing_match_ids.insert(match_id);
            added.push(m);
        }
        added
    };

    // Persist each row before appending it to in-memory state so a partial batch
    // failure keeps memory and storage consistent for every completed row.
    let store = crate::services::reconciliation_store::reconciliation_store(&state);
    let mut persisted = Vec::with_capacity(candidates.len());
    for m in candidates {
        store
            .save_staged_match(&m, &payload.site_id, site_bank_id)
            .await
            .map_err(|e| {
                (
                    StatusCode::SERVICE_UNAVAILABLE,
                    crate::error::sanitized("Database write failed", &e),
                )
            })?;
        let mut inner = state.inner.write().await;
        if !inner
            .reconciliation_queue
            .iter()
            .any(|existing| existing.match_id == m.match_id)
        {
            inner.reconciliation_queue.push(m.clone());
        }
        persisted.push(m);
    }

    Ok((StatusCode::CREATED, Json(persisted)))
}
