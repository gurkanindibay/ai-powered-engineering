//! Applies an already-committed payment to the process-local read model.
use super::super::*;
use crate::models::IndependentUnit;
use std::collections::HashMap;

pub(super) struct PaymentMirror<'a> {
    pub reversal_effects: Option<&'a super::super::payment_reversal_transaction::ReversalEffects>,
    pub today: NaiveDate,
    pub settled_dues: &'a [DuesLiability],
    pub reassignment: bool,
    pub due_baseline: &'a HashMap<String, serde_json::Value>,
    pub receipt: &'a PaymentReceipt,
    pub unit: &'a IndependentUnit,
    pub credit_debtor: &'a str,
    pub penalty_refund: Decimal,
    pub adjustments: Vec<crate::models::LedgerAdjustment>,
    pub accrual_rewrites: Vec<AccrualRewrite>,
    pub idempotency_key: Option<&'a str>,
    pub site_id: &'a str,
    pub unmatched_entry: Option<&'a str>,
    pub entry: PaymentEntry,
    pub req: &'a RecordManualPaymentRequest,
    pub payment_amount: Decimal,
    pub issued_at: DateTime<Utc>,
}

pub(super) fn apply(inner: &mut crate::state::AppStateInner, data: PaymentMirror<'_>) {
    let PaymentMirror {
        reversal_effects,
        today,
        settled_dues,
        reassignment,
        due_baseline,
        receipt,
        unit,
        credit_debtor,
        penalty_refund,
        adjustments,
        accrual_rewrites,
        idempotency_key,
        site_id,
        unmatched_entry,
        mut entry,
        req,
        payment_amount,
        issued_at,
    } = data;
    if let Some(effects) = reversal_effects {
        super::payment_reversal_transaction::apply_reversal(inner, effects, today);
    }
    let mut stale_due_ids = std::collections::HashSet::new();
    for settled in settled_dues {
        if let Some(d) = inner
            .dues
            .iter_mut()
            .find(|d| crate::auth::same_id(&d.id, &settled.id))
        {
            if reassignment {
                let unchanged = serde_json::to_value(&*d)
                    .ok()
                    .is_some_and(|current| due_baseline.get(&d.id) == Some(&current));
                if !unchanged {
                    tracing::warn!(due_id = %d.id, "Skipping stale reassignment cache update");
                    stale_due_ids.insert(d.id.clone());
                    continue;
                }
            }
            let unit_key = d.unit_id.clone();
            *d = settled.clone();
            d.unit_id = unit_key;
        }
    }
    if receipt.allocated_advance > Decimal::ZERO {
        inner.adjust_advance(&unit.id, credit_debtor, receipt.allocated_advance);
    }
    if penalty_refund > Decimal::ZERO {
        inner.adjust_advance(&unit.id, credit_debtor, penalty_refund);
    }
    inner.finance.adjustments.extend(adjustments);
    for rewrite in accrual_rewrites {
        if stale_due_ids.contains(&rewrite.due_id) {
            continue;
        }
        let stale = |a: &crate::models::LateFeeAccrual| {
            a.due_id == rewrite.due_id && a.accrual_date > rewrite.after
        };
        let had_rows = inner.finance.late_fee_accruals.iter().any(stale);
        // With PostgreSQL the rows were rewritten in the transaction (ids set);
        // in memory they are rewritten only where the daily job had written some.
        if !had_rows && rewrite.rows.iter().all(|r| r.id == 0) {
            continue;
        }
        inner.finance.late_fee_accruals.retain(|a| !stale(a));
        let mut next_id = inner
            .finance
            .late_fee_accruals
            .iter()
            .map(|a| a.id)
            .max()
            .unwrap_or(0)
            + 1;
        for mut row in rewrite.rows {
            if row.id == 0 {
                row.id = next_id;
                next_id += 1;
            }
            inner.finance.late_fee_accruals.push(row);
        }
    }
    if let Some(key) = idempotency_key {
        inner
            .payment_idempotency
            .insert(idempotency_slot(site_id, key), receipt.id);
    }
    let cleared = receipt.allocated_principal + receipt.allocated_penalty;
    let match_status = if cleared > Decimal::ZERO && receipt.allocated_advance > Decimal::ZERO {
        PaymentMatchStatus::PartiallyMatched
    } else if cleared > Decimal::ZERO {
        PaymentMatchStatus::MatchedDebt
    } else {
        PaymentMatchStatus::MatchedAdvance
    };
    inner.payment_receipts.push(receipt.clone());
    let homeowner_id = match unmatched_entry {
        Some(uid) => uid.to_string(),
        None => format!("rec-{}", receipt.id),
    };
    if let Some(existing) = inner
        .payment_entries
        .iter_mut()
        .find(|e| unmatched_entry.is_some() && e.id == entry.id)
    {
        existing.settlement_status = SettlementStatus::Settled;
        existing.receipt_id = entry.receipt_id;
        existing.receipt_number = entry.receipt_number.clone();
    } else {
        if unmatched_entry.is_some() {
            // The pending row lives only in the legacy homeowner view.
            entry.external_reference = entry
                .external_reference
                .clone()
                .or_else(|| Some(homeowner_id.clone()));
        }
        inner.payment_entries.push(entry);
    }
    if let Some(h) = inner
        .homeowner_payments
        .iter_mut()
        .find(|h| h.id == homeowner_id)
    {
        h.status = match_status;
        h.cleared_debt_amount = cleared;
        h.advance_credit_amount = receipt.allocated_advance;
        h.reference_code = h
            .reference_code
            .clone()
            .or_else(|| Some(receipt.receipt_number.clone()));
    } else {
        inner
            .homeowner_payments
            .push(crate::models::HomeownerPaymentRecord {
                id: homeowner_id,
                unit_id: unit.id.clone(),
                block_id: unit.block_id.clone(),
                unit_number: unit.unit_number,
                homeowner_name: Some(req.payer_name.clone()),
                amount: payment_amount,
                payment_method: req.payment_channel,
                reference_code: Some(receipt.receipt_number.clone()),
                note: req.description.clone(),
                status: match_status,
                cleared_debt_amount: cleared,
                advance_credit_amount: receipt.allocated_advance,
                created_at: issued_at,
            });
    }
}

/// Inputs for the locked first half of an atomic reassignment.
pub(super) struct ReassignmentInput<'a> {
    pub state: &'a AppState,
    pub site_id: &'a str,
    pub site_num: i64,
    pub request: &'a RecordManualPaymentRequest,
    pub approval: &'a mut super::super::payment_reassignment::ReassignmentApproval,
    pub unit_num: i64,
    pub now: DateTime<Utc>,
    pub today: NaiveDate,
}

pub(super) async fn prepare_reassignment(
    tx: &deadpool_postgres::Transaction<'_>,
    input: ReassignmentInput<'_>,
) -> PaymentResult<super::super::payment_reversal_transaction::ReversalEffects> {
    let ReassignmentInput {
        state,
        site_id,
        site_num,
        request: req,
        approval,
        unit_num,
        now,
        today,
    } = input;
    let db_err = |e: Box<dyn std::error::Error + Send + Sync>| {
        PaymentError::Unavailable(format!(
            "Payment was not recorded: {}",
            crate::db::describe_db_error(e.as_ref())
        ))
    };
    crate::db::payment_reassignment_repository::tx_lock_reassignment_site(tx, site_num)
        .await
        .map_err(db_err)?;
    let current = crate::db::payment_reassignment_repository::tx_get_for_update(
        tx,
        site_num,
        &approval.item.id,
    )
    .await
    .map_err(db_err)?
    .ok_or_else(|| PaymentError::NotFound("Payment reassignment not found".to_string()))?;
    if current.status != crate::models::REQUEST_PENDING {
        return Err(PaymentError::Conflict(
            "Payment reassignment is no longer pending".to_string(),
        ));
    }
    // A decision must use the same immutable request details that
    // were used to prepare the replacement, even if another writer
    // changed the row between the list and this lock.
    let stored = serde_json::to_value(&current)
        .map_err(|error| PaymentError::Unavailable(error.to_string()))?;
    let prepared = serde_json::to_value(&approval.item)
        .map_err(|error| PaymentError::Unavailable(error.to_string()))?;
    if stored != prepared {
        return Err(PaymentError::Conflict(
            "Payment reassignment changed; reload and retry".to_string(),
        ));
    }
    approval.self_approved = crate::db::payment_reassignment_repository::tx_authorize_four_eyes(
        tx,
        site_num,
        &approval.actor,
        approval.actor_role,
        crate::services::finance_common::same_actor(&current.requested_by, &approval.actor),
        true,
        approval.stepped_up,
        now,
    )
    .await
    .map_err(db_err)?
    .map_err(|error| match error {
        sitepulse_domain::domain::self_approval::FourEyesApprovalError::FourEyesRequired => {
            PaymentError::Conflict(
                "CR-5: Four-eyes approval requires a different actor than the requester"
                    .to_string(),
            )
        }
        sitepulse_domain::domain::self_approval::FourEyesApprovalError::StepUpRequired => {
            PaymentError::StepUp(error.to_string())
        }
    })?;
    if let Some(requested_at) = req.payment_date {
        super::super::payment_period::ensure_month_open_in_transaction(
            state,
            tx,
            site_id,
            site_num,
            requested_at,
            req.value_date,
        )
        .await?;
    }

    // The durable row is locked and immutable until the decision is stored.
    let (_, effects) = super::super::payment_reversal_transaction::tx_reverse_payment(
        tx,
        super::super::payment_reversal_transaction::ReversalInput {
            site_num,
            identifier: &current.original_receipt_number,
            reason: &format!("Payment reassignment ({}): {}", current.id, current.reason),
            actor: &approval.actor,
            now,
            today,
            target_unit: Some(unit_num),
        },
    )
    .await?;
    effects.ok_or_else(|| {
        PaymentError::Conflict("The original payment is already reversed".to_string())
    })
}
