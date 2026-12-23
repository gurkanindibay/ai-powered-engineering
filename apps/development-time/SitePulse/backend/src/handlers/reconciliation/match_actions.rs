use super::*;

pub async fn get_reconciliation_queue(
    State(state): State<AppState>,
    Query(params): Query<std::collections::HashMap<String, String>>,
) -> Result<Json<Vec<ReconciliationMatch>>, crate::error::AppError> {
    let site_id = params
        .get("site_id")
        .or_else(|| params.get("siteId"))
        .map(String::as_str);
    let queue = crate::services::reconciliation_store::reconciliation_store(&state)
        .get_queue(site_id)
        .await?;
    Ok(Json(queue))
}

/// Confirms reconciliation matches atomically in Phase 1: all requested
/// `match_ids` must resolve to valid units on the target site (`404` for an
/// unknown match id, `422` when no valid unit assignment is available) before
/// any payment or receipt is recorded.
pub async fn confirm_reconciliation(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Json(mut payload): Json<ConfirmReconciliationRequest>,
) -> Result<(StatusCode, Json<ConfirmReconciliationResponse>), (StatusCode, String)> {
    scope.pin(&mut payload.site_id)?;
    // Phase 1 (state lock): tenant boundary and the lines to settle.
    struct Line {
        match_id: String,
        unit: crate::models::IndependentUnit,
        payer_role: DebtorType,
        payer_name: String,
        payer_person_id: Option<i64>,
        settles_owner_capital_dues: bool,
        item: ReconciliationMatch,
    }
    let lines: Vec<Line> = {
        let inner = state.inner.read().await;
        let submitted: std::collections::HashMap<_, _> = payload
            .matches
            .iter()
            .map(|m| (m.match_id.as_str(), m))
            .collect();
        for match_id in &payload.match_ids {
            if let Some(m) = inner
                .reconciliation_queue
                .iter()
                .find(|m| m.match_id == *match_id)
                .or_else(|| submitted.get(match_id.as_str()).copied())
            {
                if !m.site_id.is_empty() && !crate::auth::same_id(&m.site_id, &payload.site_id) {
                    return Err((
                        StatusCode::FORBIDDEN,
                        format!(
                            "Match {} belongs to site {}, not {}",
                            match_id, m.site_id, payload.site_id
                        ),
                    ));
                }
            }
        }
        let mut lines = Vec::new();
        for match_id in &payload.match_ids {
            let Some(m) = inner
                .reconciliation_queue
                .iter()
                .find(|m| m.match_id == *match_id)
                .or_else(|| submitted.get(match_id.as_str()).copied())
            else {
                return Err((
                    StatusCode::NOT_FOUND,
                    format!("Match {} was not found", match_id),
                ));
            };
            let queued = inner
                .reconciliation_queue
                .iter()
                .find(|q| q.match_id == *match_id);
            if queued.is_some_and(|q| q.status == ReconciliationStatus::Rejected) {
                return Err((
                    StatusCode::CONFLICT,
                    format!("Match {} is rejected and cannot be approved", match_id),
                ));
            }
            if match_id.starts_with(DEBTOR_REVIEW_PREFIX)
                && queued.is_some_and(|q| q.status == ReconciliationStatus::Approved)
            {
                return Err((
                    StatusCode::CONFLICT,
                    format!("Match {} is already approved", match_id),
                ));
            }
            // A manager assignment only stands in for a missing automatic unit
            // match; an item that already matched a unit keeps that unit.
            let submitted_item = submitted.get(match_id.as_str()).copied();
            let assignment = if m.matched_unit_id.is_none() {
                m.assigned_unit_id
                    .clone()
                    .zip(m.assigned_debtor_role)
                    .or_else(|| {
                        submitted_item.and_then(|item| {
                            item.assigned_unit_id.clone().zip(item.assigned_debtor_role)
                        })
                    })
            } else {
                None
            };
            let submitted_unit_id = if m.matched_unit_id.is_none() {
                m.assigned_unit_id.clone().or_else(|| {
                    submitted_item.and_then(|item| {
                        item.assigned_unit_id
                            .clone()
                            .or_else(|| item.matched_unit_id.clone())
                    })
                })
            } else {
                None
            };
            let unit_id = m
                .matched_unit_id
                .clone()
                .or_else(|| assignment.as_ref().map(|(unit_id, _)| unit_id.clone()))
                .or(submitted_unit_id);
            let Some(unit) = unit_id
                .as_deref()
                .and_then(|uid| inner.units.iter().find(|u| u.id == uid).cloned())
            else {
                return Err((
                    StatusCode::UNPROCESSABLE_ENTITY,
                    format!("Match {} has no valid unit assignment", match_id),
                ));
            };
            if !crate::auth::same_id(&unit.site_id, &payload.site_id) {
                return Err((
                    StatusCode::FORBIDDEN,
                    format!(
                        "Unit {} does not belong to site {}",
                        unit.id, payload.site_id
                    ),
                ));
            }
            let assigned = payload
                .debtor_assignments
                .get(match_id)
                .cloned()
                .or_else(|| {
                    assignment
                        .as_ref()
                        .map(|(_, role)| crate::models::DebtorAssignment::Role(*role))
                })
                .or_else(|| {
                    m.assigned_debtor_role
                        .map(crate::models::DebtorAssignment::Role)
                });
            if assigned.is_none()
                && queued.is_some_and(|q| {
                    q.status == ReconciliationStatus::Unmatched
                        && q.notes.as_deref() == Some(SEVERAL_OPEN_DEBTORS_REASON)
                })
            {
                return Err((
                    StatusCode::UNPROCESSABLE_ENTITY,
                    format!(
                        "Match {} needs a debtor assignment (several open debtors)",
                        match_id
                    ),
                ));
            }
            let (payer_role, payer_name, payer_person_id) = resolve_payer_with_assignment(
                &inner,
                &unit,
                m.transaction.sender_name.as_deref(),
                assigned.as_ref(),
            )?;
            lines.push(Line {
                match_id: match_id.clone(),
                unit: unit.clone(),
                payer_role,
                payer_name,
                payer_person_id,
                settles_owner_capital_dues: payload.owner_capital_match_ids.contains(match_id),
                item: ReconciliationMatch {
                    site_id: payload.site_id.clone(),
                    assigned_unit_id: m.matched_unit_id.is_none().then(|| unit.id.clone()),
                    assigned_debtor_role: assignment
                        .as_ref()
                        .map(|(_, role)| *role)
                        .or(m.assigned_debtor_role),
                    ..m.clone()
                },
            });
        }
        lines
    };

    // Phase 2: each line through the canonical ingestion path (SPEC-005 R1),
    // idempotent on the statement transaction, so a re-confirmation is harmless.
    let service = crate::services::PaymentTrackingService::new(state.clone());
    let mut confirmed: Vec<(Line, crate::models::PaymentReceipt)> = Vec::new();
    let mut failure: Option<(StatusCode, String)> = None;
    for line in lines {
        let txn = &line.item.transaction;
        let payment_date = {
            let inner = state.inner.read().await;
            let arrival_date = crate::services::finance_common::payment_arrival_date(
                &inner,
                &line.unit.site_id,
                txn.date,
            );
            crate::services::finance_common::site_local_noon_utc(
                &inner,
                &line.unit.site_id,
                arrival_date,
            )
        };
        let key = if txn.transaction_id.trim().is_empty() {
            line.match_id.clone()
        } else {
            txn.transaction_id.clone()
        };
        let result = service
            .record_and_allocate_payment(crate::models::RecordManualPaymentRequest {
                site_id: Some(line.unit.site_id.clone()),
                unit_id: line.unit.id.clone(),
                amount: txn.amount,
                payer_name: line.payer_name.clone(),
                payer_role: line.payer_role,
                payer_person_id: line.payer_person_id,
                payment_channel: PaymentChannel::BankStatement,
                description: Some(txn.description.clone()),
                // Keep an open month's arrival date for penalty calculation. A
                // closed-month bank value date is booked in the current open period.
                payment_date: Some(payment_date),
                value_date: Some(txn.date),
                idempotency_key: Some(format!("STMT:{}", key)),
                designation: None,
                settles_owner_capital_dues: line.settles_owner_capital_dues,
                settles_tenant_joint_liability: false,
                external_reference: txn.reference_no.clone().or_else(|| Some(key.clone())),
                designate_from_description: true,
                settles_unmatched_entry_id: None,
            })
            .await;
        match result {
            Ok(receipt) => confirmed.push((line, receipt)),
            Err(e) => {
                let (code, msg) = payment_error_status(e);
                failure = Some((
                    code,
                    format!("Statement line {} was not settled: {}", line.match_id, msg),
                ));
                break;
            }
        }
    }

    // Phase 3 (state lock): queue status and remembered sender IBANs for what settled.
    let mut inner = state.inner.write().await;
    let mut confirmed_matches = Vec::new();
    let mut updated_unit_ids = Vec::new();
    let mut total_amount_cleared = Decimal::ZERO;
    let mut remembered: Vec<(String, String)> = Vec::new();
    for (line, receipt) in &confirmed {
        if let Some(m) = inner
            .reconciliation_queue
            .iter_mut()
            .find(|m| m.match_id == line.match_id)
        {
            m.matched_due_id = receipt
                .allocation_breakdown
                .first()
                .and_then(|line| line.due_id.clone());
            if m.matched_unit_id.is_none() && m.assigned_unit_id.is_none() {
                m.assigned_unit_id = line.item.assigned_unit_id.clone();
                m.assigned_debtor_role = line.item.assigned_debtor_role;
            }
            m.status = ReconciliationStatus::Approved;
            m.status_code = ReconciliationStatus::Approved.as_str().to_string();
            m.notes = Some(format!(
                "Makbuz {}: ₺{:.2} borca, ₺{:.2} avansa işlendi",
                receipt.receipt_number,
                receipt.allocated_principal + receipt.allocated_penalty,
                receipt.allocated_advance
            ));
            confirmed_matches.push(m.clone());
        } else {
            let mut m = line.item.clone();
            m.matched_due_id = receipt
                .allocation_breakdown
                .first()
                .and_then(|line| line.due_id.clone());
            m.status = ReconciliationStatus::Approved;
            m.status_code = ReconciliationStatus::Approved.as_str().to_string();
            m.notes = Some(format!(
                "Makbuz {}: ₺{:.2} borca, ₺{:.2} avansa işlendi",
                receipt.receipt_number,
                receipt.allocated_principal + receipt.allocated_penalty,
                receipt.allocated_advance
            ));
            inner.reconciliation_queue.push(m.clone());
            confirmed_matches.push(m);
        }
        updated_unit_ids.push(line.unit.id.clone());
        total_amount_cleared += line.item.transaction.amount;
        if payload.remember_sender_iban == Some(true) {
            if let Some(sender_iban) = &line.item.transaction.sender_iban {
                let clean = sender_iban.replace(' ', "").to_uppercase();
                if !clean.is_empty() {
                    remembered.push((line.unit.id.clone(), clean));
                }
            }
        }
    }
    if state.db_pool().is_none() {
        for (unit_id, iban) in &remembered {
            inner
                .remembered_sender_ibans
                .insert(iban.clone(), unit_id.clone());
        }
    }
    let confirmed_count = confirmed_matches.len();
    // The queue is updated in memory; release the global lock before the
    // database writes below.
    drop(inner);

    if let Some(ref pool) = state.pool {
        for m in &confirmed_matches {
            crate::services::ReconciliationService::save_match_for_site(
                pool,
                m,
                &payload.site_id,
                None,
            )
            .await
            .map_err(|e| {
                (
                    StatusCode::SERVICE_UNAVAILABLE,
                    crate::error::sanitized("Database write failed", &e),
                )
            })?;
            crate::services::ReconciliationService::update_status(
                pool,
                &m.match_id,
                ReconciliationStatus::Approved,
                m.notes.as_deref(),
            )
            .await
            .map_err(|e| {
                (
                    StatusCode::SERVICE_UNAVAILABLE,
                    crate::error::sanitized("Database write failed", &e),
                )
            })?;
        }
        for (uid, iban) in &remembered {
            // (iban, unit_id): the arguments used to be swapped, so remembering a
            // sender IBAN always failed after the payments had settled.
            crate::services::ReconciliationService::save_remembered_sender_iban(
                pool, iban, uid, None, None,
            )
            .await
            .map_err(|e| {
                (
                    StatusCode::SERVICE_UNAVAILABLE,
                    crate::error::sanitized("Database write failed", &e),
                )
            })?;
        }
    }
    if let Some((code, msg)) = failure {
        // Lines before the failing one are settled and recorded; retrying the
        // whole batch is safe (each line is idempotent).
        return Err((
            code,
            format!(
                "{} ({} line(s) settled before the failure)",
                msg, confirmed_count
            ),
        ));
    }

    let message_sent = payload
        .optional_message
        .as_ref()
        .map(|msg| !msg.trim().is_empty())
        .unwrap_or(false);
    let notification_summary = if message_sent {
        Some(format!(
            "{} ev sahibine/kat sakinine bilgilendirme mesajı iletildi.",
            confirmed_count
        ))
    } else {
        None
    };

    Ok((
        StatusCode::OK,
        Json(ConfirmReconciliationResponse {
            confirmed_count,
            total_amount_cleared,
            updated_unit_ids,
            confirmed_matches,
            message_sent,
            notification_summary,
            remembered_ibans_count: remembered.len(),
        }),
    ))
}

/// Assigns an unmatched statement item to a unit and the debtor who paid it.
///
/// The choice is stored beside the automatic match (never in `matched_unit_id`),
/// so confirm-reconciliation can settle an item no rule matched and the decision
/// survives a restart with the rest of the queue row. Assigning the same pair
/// again is a no-op, and a manager may move an unapproved item to another unit.
pub async fn assign_reconciliation_match(
    Path(match_id): Path<String>,
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Json(mut payload): Json<AssignReconciliationMatchRequest>,
) -> Result<Json<ReconciliationMatch>, (StatusCode, String)> {
    scope.pin(&mut payload.site_id)?;

    // Phase 1 (state lock): tenant boundary, approval state and the target unit.
    let unit = {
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
        // An item with no site belongs to no tenant; assigning it would let any
        // site's manager settle another tenant's statement line.
        if queued.site_id.is_empty() {
            return Err((
                StatusCode::FORBIDDEN,
                format!(
                    "Match {} is not bound to a site and cannot be assigned",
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
        if matches!(
            queued.status,
            ReconciliationStatus::Approved
                | ReconciliationStatus::AlreadyProcessed
                | ReconciliationStatus::Rejected
        ) {
            return Err((
                StatusCode::CONFLICT,
                format!(
                    "Match {} is already {} and cannot be assigned",
                    match_id,
                    queued.status.as_str()
                ),
            ));
        }
        // An automatic match always wins at confirmation, so accepting an
        // assignment for it would report success while settling another unit.
        if let Some(matched_unit) = queued.matched_unit_id.as_deref() {
            return Err((
                StatusCode::CONFLICT,
                format!(
                    "Match {} is already matched to unit {}; only unmatched items can be assigned",
                    match_id, matched_unit
                ),
            ));
        }
        let Some(unit) = inner
            .units
            .iter()
            .find(|u| u.id == payload.unit_id && u.site_id == payload.site_id)
            .cloned()
        else {
            return Err((
                StatusCode::NOT_FOUND,
                format!("Unit '{}' not found in this site.", payload.unit_id),
            ));
        };
        // Settling a role the unit does not owe would turn the line into that
        // role's advance, so only a role with an open charge can be assigned.
        if !open_debtor_types(&inner, &unit.id).contains(&payload.debtor_role) {
            return Err((
                StatusCode::UNPROCESSABLE_ENTITY,
                format!(
                    "Unit {} has no open {} debt to settle; the assignment was not stored",
                    unit.id,
                    payload.debtor_role.as_str()
                ),
            ));
        }
        unit
    };

    // Phase 2: the database row first, without the global lock; the update is
    // scoped to the match's site, so a foreign match can never be written.
    if let Some(p) = state.db_pool() {
        let saved = crate::services::ReconciliationService::save_assignment(
            p,
            &match_id,
            &payload.site_id,
            &unit.id,
            payload.debtor_role,
        )
        .await
        .map_err(|e| {
            (
                StatusCode::SERVICE_UNAVAILABLE,
                crate::error::sanitized("Database write failed", &e),
            )
        })?;
        if !saved {
            return Err((
                StatusCode::NOT_FOUND,
                format!("Match {} not found in this site", match_id),
            ));
        }
    }

    // Phase 3 (state lock): the read model follows the stored assignment.
    let mut inner = state.inner.write().await;
    let Some(assigned) = inner
        .reconciliation_queue
        .iter_mut()
        .find(|m| m.match_id == match_id)
    else {
        return Err((
            StatusCode::NOT_FOUND,
            format!("Match {} not found", match_id),
        ));
    };
    if assigned.status == ReconciliationStatus::Approved {
        // Another request settled the item while this one was persisting.
        return Err((
            StatusCode::CONFLICT,
            format!("Match {} is already approved", match_id),
        ));
    }
    assigned.assigned_unit_id = Some(unit.id);
    assigned.assigned_debtor_role = Some(payload.debtor_role);
    Ok(Json(assigned.clone()))
}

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
        let mut existing_match_ids: std::collections::HashSet<String> = inner
            .reconciliation_queue
            .iter()
            .filter(|m| crate::auth::same_id(&m.site_id, &payload.site_id))
            .map(|m| m.match_id.clone())
            .collect();

        // Deduplicate only on match_id (not transaction_id), because client-parsed
        // statements without bank references use repeating FILE-ROW-*/TXN-ROW-* IDs.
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

    // Persist before updating in-memory state so a storage failure does not expose
    // unpersisted rows in memory.
    let store = crate::services::reconciliation_store::reconciliation_store(&state);
    for m in &candidates {
        store
            .save_staged_match(m, &payload.site_id, site_bank_id)
            .await
            .map_err(|e| {
                (
                    StatusCode::SERVICE_UNAVAILABLE,
                    crate::error::sanitized("Database write failed", &e),
                )
            })?;
    }

    {
        let mut inner = state.inner.write().await;
        for m in &candidates {
            if !inner
                .reconciliation_queue
                .iter()
                .any(|existing| existing.match_id == m.match_id)
            {
                inner.reconciliation_queue.push(m.clone());
            }
        }
    }

    Ok((StatusCode::CREATED, Json(candidates)))
}

#[cfg(test)]
mod stage_queue_tests {
    use super::*;
    use chrono::NaiveDate;
    use rust_decimal::Decimal;

    fn sample_match(
        match_id: &str,
        txn_id: &str,
        site_id: &str,
        amount: &str,
        date: &str,
        status: ReconciliationStatus,
    ) -> ReconciliationMatch {
        ReconciliationMatch {
            match_id: match_id.to_string(),
            site_id: site_id.to_string(),
            transaction: BankTransactionItem {
                transaction_id: txn_id.to_string(),
                date: NaiveDate::parse_from_str(date, "%Y-%m-%d").expect("valid date"),
                amount: amount.parse::<Decimal>().expect("valid decimal"),
                currency: "TRY".to_string(),
                description: "Dues transfer".to_string(),
                sender_name: None,
                sender_iban: None,
                reference_no: None,
            },
            matched_unit_id: None,
            matched_block: None,
            matched_unit_number: None,
            matched_resident_name: None,
            confidence_score: 0,
            matched_due_id: None,
            outstanding_balance: None,
            amount_matches_balance: false,
            assigned_unit_id: None,
            assigned_debtor_role: None,
            status,
            status_code: status.as_str().to_string(),
            notes: None,
        }
    }

    fn site_scope(site_id: &str) -> crate::tenancy::TenantScope {
        crate::tenancy::TenantScope::site(site_id)
    }

    #[tokio::test]
    async fn stage_keeps_rows_sharing_generated_transaction_id_from_different_batches() {
        let state = AppState::new();
        let scope = site_scope("site-1");

        let (status1, Json(staged1)) = stage_reconciliation_queue(
            State(state.clone()),
            scope.clone(),
            Json(StageReconciliationQueueRequest {
                site_id: "site-1".to_string(),
                matches: vec![sample_match(
                    "m-nov-1",
                    "FILE-ROW-1",
                    "site-1",
                    "1500.00",
                    "2026-11-10",
                    ReconciliationStatus::Unmatched,
                )],
            }),
        )
        .await
        .expect("nov batch stages");
        assert_eq!(status1, StatusCode::CREATED);
        assert_eq!(staged1.len(), 1);

        let (status2, Json(staged2)) = stage_reconciliation_queue(
            State(state.clone()),
            scope,
            Json(StageReconciliationQueueRequest {
                site_id: "site-1".to_string(),
                matches: vec![sample_match(
                    "m-dec-1",
                    "FILE-ROW-1",
                    "site-1",
                    "1800.00",
                    "2026-12-10",
                    ReconciliationStatus::Unmatched,
                )],
            }),
        )
        .await
        .expect("dec batch stages");
        assert_eq!(status2, StatusCode::CREATED);
        assert_eq!(staged2.len(), 1);

        let inner = state.inner.read().await;
        assert_eq!(inner.reconciliation_queue.len(), 2);
        assert!(inner
            .reconciliation_queue
            .iter()
            .any(|m| m.match_id == "m-nov-1"));
        assert!(inner
            .reconciliation_queue
            .iter()
            .any(|m| m.match_id == "m-dec-1"));
    }

    #[tokio::test]
    async fn stage_downgrades_approved_and_rejected_and_preserves_unmatched() {
        let state = AppState::new();
        let (_, Json(staged)) = stage_reconciliation_queue(
            State(state.clone()),
            site_scope("site-1"),
            Json(StageReconciliationQueueRequest {
                site_id: "site-1".to_string(),
                matches: vec![
                    sample_match(
                        "m-approved",
                        "TXN-1",
                        "other-site",
                        "100.00",
                        "2026-11-01",
                        ReconciliationStatus::Approved,
                    ),
                    sample_match(
                        "m-rejected",
                        "TXN-2",
                        "other-site",
                        "200.00",
                        "2026-11-02",
                        ReconciliationStatus::Rejected,
                    ),
                    sample_match(
                        "m-unmatched",
                        "TXN-3",
                        "other-site",
                        "250.00",
                        "2026-11-03",
                        ReconciliationStatus::Unmatched,
                    ),
                    sample_match(
                        "m-already",
                        "TXN-4",
                        "other-site",
                        "300.00",
                        "2026-11-04",
                        ReconciliationStatus::AlreadyProcessed,
                    ),
                ],
            }),
        )
        .await
        .expect("stage succeeds");

        assert_eq!(staged.len(), 4);
        assert!(staged.iter().all(|m| m.site_id == "site-1"));
        assert_eq!(staged[0].status, ReconciliationStatus::PendingApproval);
        assert_eq!(staged[1].status, ReconciliationStatus::PendingApproval);
        assert_eq!(staged[2].status, ReconciliationStatus::Unmatched);
        assert_eq!(staged[3].status, ReconciliationStatus::AlreadyProcessed);
    }

    #[tokio::test]
    async fn stage_skips_empty_and_duplicate_match_ids_and_enforces_tenant_pin() {
        let state = AppState::new();
        let mismatch = stage_reconciliation_queue(
            State(state.clone()),
            site_scope("site-1"),
            Json(StageReconciliationQueueRequest {
                site_id: "site-2".to_string(),
                matches: vec![],
            }),
        )
        .await;
        assert!(mismatch.is_err());

        let (_, Json(first)) = stage_reconciliation_queue(
            State(state.clone()),
            site_scope("site-1"),
            Json(StageReconciliationQueueRequest {
                site_id: "site-1".to_string(),
                matches: vec![
                    sample_match(
                        "   ",
                        "TXN-EMPTY",
                        "site-1",
                        "50.00",
                        "2026-11-01",
                        ReconciliationStatus::Unmatched,
                    ),
                    sample_match(
                        "m-dup",
                        "TXN-DUP",
                        "site-1",
                        "150.00",
                        "2026-11-01",
                        ReconciliationStatus::Unmatched,
                    ),
                    sample_match(
                        "m-dup",
                        "TXN-DUP-2",
                        "site-1",
                        "150.00",
                        "2026-11-02",
                        ReconciliationStatus::Unmatched,
                    ),
                ],
            }),
        )
        .await
        .expect("stage succeeds");
        assert_eq!(first.len(), 1);
        assert_eq!(first[0].match_id, "m-dup");
    }
}
