//! Shared validation and replacement inputs for reassignment requests and previews.
use super::*;

/// Validate the target against the caller's site and debtor before requesting or previewing.
pub(super) fn validate_reassignment_target(
    inner: &crate::state::AppStateInner,
    site_id: &str,
    original: &PaymentReceipt,
    req: &RequestPaymentReassignmentRequest,
) -> PaymentResult<crate::models::IndependentUnit> {
    let target_unit = inner
        .units
        .iter()
        .find(|u| {
            crate::auth::same_id(&u.id, &req.target_unit_id)
                && crate::auth::same_id(&u.site_id, site_id)
        })
        .ok_or_else(|| PaymentError::NotFound(format!("Daire bulunamadı: {}", req.target_unit_id)))?
        .clone();

    if crate::auth::same_id(&target_unit.id, &original.unit_id) {
        return Err(PaymentError::Invalid(
            "The target unit must differ from the original unit".to_string(),
        ));
    }
    for due_id in &req.target_due_ids {
        let due = inner
            .dues
            .iter()
            .find(|d| {
                crate::auth::same_id(&d.id, due_id)
                    && crate::auth::same_id(&d.unit_id, &target_unit.id)
            })
            .ok_or_else(|| {
                PaymentError::NotFound(format!("Target liability {} not found", due_id))
            })?;
        if due.debtor_type != req.target_payer_role {
            return Err(PaymentError::Invalid(format!(
                "DP-4: Target liability {} belongs to {:?}, not {:?}",
                due_id, due.debtor_type, req.target_payer_role
            )));
        }
    }

    Ok(target_unit)
}

pub(super) fn check_active_reassignment(
    inner: &crate::state::AppStateInner,
    original: &PaymentReceipt,
) -> PaymentResult<()> {
    if inner.finance.payment_reassignments.iter().any(|item| {
        item.original_receipt_id == original.id
            && (item.status == REQUEST_PENDING || item.status == REQUEST_APPROVED)
    }) {
        return Err(PaymentError::Conflict(
            "Bu makbuz için bekleyen veya onaylanmış bir aktarım talebi zaten var.".to_string(),
        ));
    }
    Ok(())
}

/// Recheck the original in a tenant-bound transaction: writers pass `lock`, previews do not.
pub(super) async fn reassignment_source(
    tx: &deadpool_postgres::Transaction<'_>,
    site_num: i64,
    identifier: &str,
    lock: bool,
) -> PaymentResult<PaymentReceipt> {
    let target = crate::db::tx_entry_of_receipt(tx, site_num, identifier, lock)
        .await
        .map_err(|e| PaymentError::Unavailable(e.to_string()))?
        .ok_or_else(|| PaymentError::NotFound("Original payment not found".to_string()))?;
    if target.receipt.receipt_type != LEDGER_KIND_COLLECTION
        || target.entry_type != LEDGER_KIND_COLLECTION
    {
        return Err(PaymentError::Conflict(
            "A reversal receipt cannot be reassigned".to_string(),
        ));
    }
    if is_virman(&target.receipt) {
        return Err(PaymentError::Conflict(
            VIRMAN_REASSIGNMENT_REFUSAL.to_string(),
        ));
    }
    check_reversible(&target.receipt, target.settlement_status)?;
    if target.receipt.allocated_advance > Decimal::ZERO {
        let debtor = advance_debtor_of(&target.receipt);
        let have = crate::db::tx_advance_balance(tx, target.unit_id, &debtor, lock)
            .await
            .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
        let reserved = crate::db::payment_ops_repository::tx_pending_exit_advance_reserved(
            tx,
            site_num,
            target.unit_id,
            &debtor,
        )
        .await
        .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
        check_reassignable_advance(&target.receipt, have - reserved)?;
    }
    Ok(target.receipt)
}

pub(super) fn authorize_reassignment_request(
    req: &RequestPaymentReassignmentRequest,
    ctx: &crate::authorization::AuthzContext,
) -> PaymentResult<(String, String, String)> {
    let site_id = req
        .site_id
        .clone()
        .filter(|s| !s.trim().is_empty() && s.trim() != "all")
        .ok_or_else(|| PaymentError::Invalid("site_id is required".to_string()))?;
    let reason = req.reason.trim().to_string();
    if reason.chars().count() < 3 {
        return Err(PaymentError::Invalid(
            "A reassignment reason of at least 3 characters is required".to_string(),
        ));
    }
    ctx.require(crate::models::Permission::PaymentReverse, &site_id)
        .map_err(|e| PaymentError::Forbidden(e.to_string()))?;
    let actor = ctx.claims.sub.trim().to_string();
    if actor.is_empty() {
        return Err(PaymentError::Invalid(
            "The operator requesting the reassignment must be known".to_string(),
        ));
    }

    Ok((site_id, reason, actor))
}

pub(super) fn validate_memory_reassignment_source(
    inner: &crate::state::AppStateInner,
    original: &PaymentReceipt,
) -> PaymentResult<()> {
    let entry = inner
        .payment_entries
        .iter()
        .find(|e| e.receipt_id == Some(original.id))
        .ok_or_else(|| {
            PaymentError::NotFound(format!("{} has no ledger entry", original.receipt_number))
        })?;
    check_reversible(original, entry.settlement_status)?;
    check_reassignable_advance(
        original,
        inner.available_advance_of(&original.unit_id, &advance_debtor_of(original)),
    )?;
    Ok(())
}

pub(super) fn validate_original_kind(original: &PaymentReceipt) -> PaymentResult<()> {
    if is_virman(original) {
        return Err(PaymentError::Conflict(
            VIRMAN_REASSIGNMENT_REFUSAL.to_string(),
        ));
    }
    if original.receipt_type != LEDGER_KIND_COLLECTION {
        return Err(PaymentError::Conflict(format!(
            "{} is a reversal receipt and cannot be reassigned",
            original.receipt_number
        )));
    }
    Ok(())
}

pub(super) fn replacement_record(
    req: &RequestPaymentReassignmentRequest,
    original: &PaymentReceipt,
    payer_name: String,
    now: DateTime<Utc>,
) -> RecordManualPaymentRequest {
    RecordManualPaymentRequest {
        site_id: req.site_id.clone(),
        unit_id: req.target_unit_id.clone(),
        amount: original.total_amount,
        payer_name,
        payer_role: req.target_payer_role,
        payment_channel: original.payment_channel,
        description: Some(format!(
            "Reassigned from {} ({})",
            original.receipt_number,
            req.reason.trim()
        )),
        payment_date: Some(now),
        designation: (!req.target_due_ids.is_empty()).then(|| PaymentDesignation {
            due_ids: req.target_due_ids.clone(),
            ..Default::default()
        }),
        ..Default::default()
    }
}

pub(super) fn reassignment_payer_name(
    inner: &crate::state::AppStateInner,
    req: &RequestPaymentReassignmentRequest,
    original: &PaymentReceipt,
) -> String {
    let unit = inner.units.iter().find(|u| {
        crate::auth::same_id(&u.id, &req.target_unit_id)
            && req
                .site_id
                .as_deref()
                .is_some_and(|site| crate::auth::same_id(&u.site_id, site))
    });
    let user_id = unit.and_then(|u| match req.target_payer_role {
        DebtorType::Owner => u.owner_user_id.as_ref(),
        DebtorType::Tenant => u.tenant_user_id.as_ref(),
    });
    req.target_payer_name
        .clone()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .or_else(|| {
            user_id
                .and_then(|uid| inner.users.iter().find(|user| &user.id == uid))
                .map(|user| user.full_name.clone())
        })
        .unwrap_or_else(|| original.payer_name.clone())
}

/// The request a stored reassignment was made with, for re-validation at approval.
pub(super) fn as_request(
    item: &PaymentReassignment,
    site_id: &str,
) -> RequestPaymentReassignmentRequest {
    RequestPaymentReassignmentRequest {
        site_id: Some(site_id.to_string()),
        receipt: item.original_receipt_number.clone(),
        target_unit_id: item.target_unit_id.clone(),
        target_payer_role: item.target_payer_role,
        target_payer_name: item.target_payer_name.clone(),
        target_due_ids: item.target_due_ids.clone(),
        reason: item.reason.clone(),
    }
}
