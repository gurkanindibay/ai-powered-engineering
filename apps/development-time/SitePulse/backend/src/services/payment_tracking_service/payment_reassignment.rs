use super::*;
use crate::models::{
    DecidePaymentReassignmentRequest, DuesPeriodStatus, PaymentDesignation, PaymentReassignment,
    RequestPaymentReassignmentRequest, REQUEST_APPROVED, REQUEST_PENDING, REQUEST_REJECTED,
};
use crate::money_format::format_try;
use crate::services::finance_common::{authorize_four_eyes_decision, local_date, same_actor};
use sitepulse_domain::domain::self_approval::FourEyesApprovalError;

pub(super) struct ReassignmentApproval {
    pub item: PaymentReassignment,
    pub actor: String,
    pub actor_role: Role,
    pub stepped_up: bool,
    pub decision_note: Option<String>,
    pub self_approved: bool,
}

pub(super) const VIRMAN_REASSIGNMENT_REFUSAL: &str =
    "Avans mahsup makbuzları başka daireye aktarılamaz. Bunun yerine mahsup işlemini ters kaydedin.";

/// Refuses a reassignment whose reversal can never post: the advance the receipt
/// credited has since been used, so it can no longer be taken back (#2116).
pub(super) fn check_reassignable_advance(
    original: &PaymentReceipt,
    spendable: Decimal,
) -> PaymentResult<()> {
    if spendable >= original.allocated_advance {
        return Ok(());
    }
    Err(PaymentError::Conflict(used_advance_refusal(
        &original.receipt_number,
        original.allocated_advance,
        spendable,
    )))
}

fn used_advance_refusal(receipt_number: &str, advance: Decimal, spendable: Decimal) -> String {
    format!(
        "{receipt_number} makbuzunun avansa aktardığı ₺{} kullanılmış (kalan avans ₺{}); \
         ödeme aktarılamaz. Önce sonraki mahsupları ters kaydedin.",
        format_try(advance),
        format_try(spendable.max(Decimal::ZERO))
    )
}

/// Exact RC-6 refusal message from PERIOD_AND_YEAR_CLOSE_ANALYSIS.md.
pub const RC_6_CLOSED_MONTH_PAYMENT_EDIT: &str =
    "RC-6: Bu ödeme kapalı bir aya ait. Ters kayıt ve bugünün tarihiyle yeni ödeme oluşturulabilir.";

/// Validate the target against the caller's site and debtor before requesting or previewing.
fn validate_reassignment_target(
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

fn check_active_reassignment(
    inner: &crate::state::AppStateInner,
    original: &PaymentReceipt,
) -> PaymentResult<()> {
    if inner.finance.payment_reassignments.iter().any(|item| {
        item.original_receipt_id == original.id
            && (item.status == REQUEST_PENDING || item.status == REQUEST_APPROVED)
    }) {
        return Err(PaymentError::Conflict(
            "The receipt already has an active reassignment".to_string(),
        ));
    }
    Ok(())
}

/// Recheck the original under the same tenant-bound ledger locks used by requests.
async fn locked_reassignment_source(
    tx: &deadpool_postgres::Transaction<'_>,
    site_num: i64,
    identifier: &str,
) -> PaymentResult<PaymentReceipt> {
    let target = crate::db::tx_lock_entry_of_receipt(tx, site_num, identifier)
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
        let have = crate::db::tx_lock_advance(tx, target.unit_id, &debtor)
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

fn authorize_reassignment_request(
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

fn validate_memory_reassignment_source(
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

fn validate_original_kind(original: &PaymentReceipt) -> PaymentResult<()> {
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

fn replacement_record(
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

fn reassignment_payer_name(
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

impl PaymentTrackingService {
    /// Rejects in-place editing of a payment whose local date falls in a closed
    /// billing period (CL-1, PY-2, RC-6).
    pub async fn reject_closed_month_payment_edit(
        &self,
        site_id: &str,
        receipt_identifier: &str,
    ) -> PaymentResult<()> {
        let receipt = self.get_receipt(site_id, receipt_identifier).await?;
        let inner = self.state.inner.read().await;
        let payment_local_date = local_date(&inner, site_id, receipt.issued_at);
        let period_key = crate::domain::billing_period::BillingPeriod::of_date(payment_local_date);
        let is_closed = inner.dues_periods.iter().any(|period| {
            crate::auth::same_id(&period.site_id, site_id)
                && matches!(
                    period.status,
                    DuesPeriodStatus::Closed | DuesPeriodStatus::Locked
                )
                && crate::domain::billing_period::BillingPeriod::parse(&period.period_name).ok()
                    == Some(period_key)
        });
        if is_closed {
            return Err(PaymentError::Conflict(
                RC_6_CLOSED_MONTH_PAYMENT_EDIT.to_string(),
            ));
        }
        Ok(())
    }

    /// Preview the replacement using the same inputs and allocation as approval.
    /// No request, reversal, receipt or ledger entry is persisted.
    pub async fn preview_payment_reassignment(
        &self,
        req: RequestPaymentReassignmentRequest,
        ctx: &crate::authorization::AuthzContext,
    ) -> PaymentResult<crate::models::PaymentReassignmentPreview> {
        let (site_id, _, _) = authorize_reassignment_request(&req, ctx)?;
        let original = if let Some(database) = self.state.db_pool() {
            let site_num =
                crate::db::require_id("site", &site_id).map_err(PaymentError::Invalid)?;
            let mut client = database
                .get()
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
            let tx = client
                .transaction()
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
            crate::db::tx_bind_tenant(&tx, site_num)
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
            let original = locked_reassignment_source(&tx, site_num, req.receipt.trim()).await?;
            tx.rollback()
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
            drop(client);
            let items = self.list_payment_reassignments(&site_id).await?;
            if items.iter().any(|item| {
                item.original_receipt_id == original.id
                    && (item.status == REQUEST_PENDING || item.status == REQUEST_APPROVED)
            }) {
                return Err(PaymentError::Conflict(
                    "The receipt already has an active reassignment".to_string(),
                ));
            }
            original
        } else {
            let original = self.get_receipt(&site_id, req.receipt.trim()).await?;
            validate_original_kind(&original)?;
            let inner = self.state.inner.read().await;
            validate_memory_reassignment_source(&inner, &original)?;
            check_active_reassignment(&inner, &original)?;
            original
        };
        let payer_name = {
            let inner = self.state.inner.read().await;
            validate_reassignment_target(&inner, &site_id, &original, &req)?;
            reassignment_payer_name(&inner, &req, &original)
        };
        let record = replacement_record(&req, &original, payer_name, self.state.clock.now());
        let allocation = self.preview_manual_payment(record).await?;
        Ok(crate::models::PaymentReassignmentPreview {
            allocation,
            may_change: true,
        })
    }

    /// Requests a four-eyes payment reassignment (CR-5, PY-2): reverses a
    /// settled payment and records a replacement payment dated today on the
    /// target unit/debtor account.
    pub async fn request_payment_reassignment(
        &self,
        req: RequestPaymentReassignmentRequest,
        ctx: &crate::authorization::AuthzContext,
    ) -> PaymentResult<PaymentReassignment> {
        let (site_id, reason, actor) = authorize_reassignment_request(&req, ctx)?;
        let original = self.get_receipt(&site_id, req.receipt.trim()).await?;
        validate_original_kind(&original)?;

        let now = self.state.clock.now();
        let mut inner = self.state.inner.write().await;
        if self.state.db_pool().is_none() {
            validate_memory_reassignment_source(&inner, &original)?;
        }

        let target_unit = validate_reassignment_target(&inner, &site_id, &original, &req)?;
        if self.state.db_pool().is_none() {
            check_active_reassignment(&inner, &original)?;
        }

        let seq = inner.finance.payment_reassignments.len() + 1;
        let mut reassignment = PaymentReassignment {
            id: format!("PRG-{:06}", seq),
            site_id,
            original_receipt_number: original.receipt_number,
            original_receipt_id: original.id,
            original_unit_id: original.unit_id,
            original_payer_role: original.payer_role,
            amount: original.total_amount,
            target_unit_id: target_unit.id,
            target_payer_role: req.target_payer_role,
            target_payer_name: req
                .target_payer_name
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty()),
            target_due_ids: req.target_due_ids,
            reason,
            status: REQUEST_PENDING.to_string(),
            requested_by: actor,
            requested_at: now,
            decided_by: None,
            decided_at: None,
            decision_note: None,
            reversal_receipt_number: None,
            replacement_receipt_number: None,
            self_approved: false,
        };
        if let Some(database) = self.state.db_pool() {
            drop(inner);
            let site_num = crate::db::require_id("site", &reassignment.site_id)
                .map_err(PaymentError::Invalid)?;
            let mut client = database
                .get()
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
            let tx = client
                .transaction()
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
            crate::db::tx_bind_tenant(&tx, site_num)
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
            crate::db::payment_reassignment_repository::tx_lock_reassignment_site(&tx, site_num)
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
            let original =
                locked_reassignment_source(&tx, site_num, &reassignment.original_receipt_number)
                    .await?;
            if crate::auth::same_id(&original.unit_id, &reassignment.target_unit_id) {
                return Err(PaymentError::Invalid(
                    "The target unit must differ from the original unit".to_string(),
                ));
            }
            // Receipt details come from the locked ledger, not the process cache.
            reassignment.original_receipt_id = original.id;
            reassignment.original_receipt_number = original.receipt_number.clone();
            reassignment.original_unit_id = original.unit_id.clone();
            reassignment.original_payer_role = original.payer_role;
            reassignment.amount = original.total_amount;
            crate::db::payment_reassignment_repository::tx_insert(&tx, site_num, &mut reassignment)
                .await
                .map_err(|error| {
                    if error
                        .downcast_ref::<tokio_postgres::Error>()
                        .and_then(|e| e.as_db_error())
                        .and_then(|e| e.constraint())
                        == Some("uq_payment_reassignments_active_receipt")
                    {
                        PaymentError::Conflict(
                            "The receipt already has an active reassignment".to_string(),
                        )
                    } else {
                        PaymentError::Unavailable(error.to_string())
                    }
                })?;
            tx.commit()
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
        } else {
            inner
                .finance
                .payment_reassignments
                .push(reassignment.clone());
        }
        Ok(reassignment)
    }

    /// Approves or rejects a pending payment reassignment (CR-5, PY-2).
    /// Approval reverses the original payment and posts a replacement payment
    /// dated today on the target account.
    pub async fn decide_payment_reassignment(
        &self,
        site_id: &str,
        reassignment_id: &str,
        req: DecidePaymentReassignmentRequest,
        ctx: &crate::authorization::AuthzContext,
    ) -> PaymentResult<PaymentReassignment> {
        if self.state.db_pool().is_none() {
            return super::payment_reassignment_memory::decide(
                self,
                site_id,
                reassignment_id,
                req,
                ctx,
            )
            .await;
        }
        self.decide_payment_reassignment_inner(site_id, reassignment_id, req, ctx)
            .await
    }

    pub(super) async fn decide_payment_reassignment_inner(
        &self,
        site_id: &str,
        reassignment_id: &str,
        req: DecidePaymentReassignmentRequest,
        ctx: &crate::authorization::AuthzContext,
    ) -> PaymentResult<PaymentReassignment> {
        ctx.require(
            crate::models::Permission::PaymentReassignmentApprove,
            site_id,
        )
        .map_err(|e| PaymentError::Forbidden(e.to_string()))?;
        let actor = ctx.claims.sub.trim().to_string();
        if actor.is_empty() {
            return Err(PaymentError::Invalid(
                "The operator deciding the reassignment must be known".to_string(),
            ));
        }

        let current = if self.state.db_pool().is_some() {
            self.list_payment_reassignments(site_id)
                .await?
                .into_iter()
                .find(|item| crate::auth::same_id(&item.id, reassignment_id))
        } else {
            let inner = self.state.inner.read().await;
            inner
                .finance
                .payment_reassignments
                .iter()
                .find(|item| {
                    crate::auth::same_id(&item.site_id, site_id)
                        && crate::auth::same_id(&item.id, reassignment_id)
                })
                .cloned()
        }
        .ok_or_else(|| {
            PaymentError::NotFound(format!(
                "Payment reassignment {} not found",
                reassignment_id
            ))
        })?;
        let original = self
            .get_receipt(site_id, &current.original_receipt_number)
            .await?;
        let (reassignment, resolved_payer_name, self_approved) = {
            let inner = self.state.inner.read().await;
            if current.status != REQUEST_PENDING {
                return Err(PaymentError::Conflict(format!(
                    "Payment reassignment {} is already {}",
                    reassignment_id, current.status
                )));
            }
            let self_approved = if self.state.db_pool().is_some() {
                false // Authoritative roster validation runs under the database transaction.
            } else {
                authorize_four_eyes_decision(
                    &inner,
                    site_id,
                    &actor,
                    ctx.claims.role,
                    same_actor(&current.requested_by, &actor),
                    req.approve,
                    ctx.stepped_up,
                )
                .map_err(|err| match err {
                    FourEyesApprovalError::FourEyesRequired => PaymentError::Conflict(
                        "CR-5: Four-eyes approval requires a different actor than the requester"
                            .to_string(),
                    ),
                    FourEyesApprovalError::StepUpRequired => PaymentError::StepUp(err.to_string()),
                })?
            };
            let target = RequestPaymentReassignmentRequest {
                site_id: Some(site_id.to_string()),
                target_unit_id: current.target_unit_id.clone(),
                target_payer_role: current.target_payer_role,
                target_payer_name: current.target_payer_name.clone(),
                target_due_ids: current.target_due_ids.clone(),
                reason: current.reason.clone(),
                receipt: current.original_receipt_number.clone(),
            };
            let payer_name = reassignment_payer_name(&inner, &target, &original);
            (current, payer_name, self_approved)
        };

        let now = self.state.clock.now();
        let decision_note = req
            .decision_note
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());

        if !req.approve {
            if let Some(database) = self.state.db_pool() {
                let site_num =
                    crate::db::require_id("site", site_id).map_err(PaymentError::Invalid)?;
                let mut client = database
                    .get()
                    .await
                    .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
                let tx = client
                    .transaction()
                    .await
                    .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
                crate::db::tx_bind_tenant(&tx, site_num)
                    .await
                    .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
                crate::db::payment_reassignment_repository::tx_lock_reassignment_site(
                    &tx, site_num,
                )
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
                let mut item = crate::db::payment_reassignment_repository::tx_get_for_update(
                    &tx,
                    site_num,
                    reassignment_id,
                )
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?
                .ok_or_else(|| {
                    PaymentError::NotFound("Payment reassignment not found".to_string())
                })?;
                if item.status != REQUEST_PENDING {
                    return Err(PaymentError::Conflict(
                        "Payment reassignment is no longer pending".to_string(),
                    ));
                }
                item.status = REQUEST_REJECTED.to_string();
                item.decided_by = Some(actor);
                item.decided_at = Some(now);
                item.decision_note = decision_note;
                crate::db::payment_reassignment_repository::tx_update(&tx, site_num, &item)
                    .await
                    .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
                tx.commit()
                    .await
                    .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
                return Ok(item);
            }
            let mut inner = self.state.inner.write().await;
            let item = inner
                .finance
                .payment_reassignments
                .iter_mut()
                .find(|r| {
                    crate::auth::same_id(&r.site_id, site_id)
                        && crate::auth::same_id(&r.id, reassignment_id)
                })
                .ok_or_else(|| {
                    PaymentError::NotFound(format!(
                        "Payment reassignment {} not found",
                        reassignment_id
                    ))
                })?;
            item.status = REQUEST_REJECTED.to_string();
            item.decided_by = Some(actor);
            item.decided_at = Some(now);
            item.decision_note = decision_note;
            return Ok(item.clone());
        }

        if original.total_amount != reassignment.amount {
            return Err(PaymentError::Conflict(
                "Original payment amount changed".to_string(),
            ));
        }
        let target = RequestPaymentReassignmentRequest {
            site_id: Some(site_id.to_string()),
            receipt: reassignment.original_receipt_number.clone(),
            target_unit_id: reassignment.target_unit_id.clone(),
            target_payer_role: reassignment.target_payer_role,
            target_payer_name: reassignment.target_payer_name.clone(),
            target_due_ids: reassignment.target_due_ids.clone(),
            reason: reassignment.reason.clone(),
        };
        let record = replacement_record(&target, &original, resolved_payer_name, now);
        if self.state.db_pool().is_some() {
            let mut approval = ReassignmentApproval {
                item: reassignment,
                actor,
                actor_role: ctx.claims.role,
                stepped_up: ctx.stepped_up,
                decision_note,
                self_approved,
            };
            self.record_or_preview(record, None, Some(&mut approval))
                .await?;
            return Ok(approval.item);
        }

        if is_virman(&original) {
            return Err(PaymentError::Conflict(
                VIRMAN_REASSIGNMENT_REFUSAL.to_string(),
            ));
        }

        let reversal = self
            .reverse_for_reassignment(
                ReversePaymentRequest {
                    site_id: Some(site_id.to_string()),
                    receipt: reassignment.original_receipt_number.clone(),
                    reason: format!(
                        "Payment reassignment ({}): {}",
                        reassignment.id, reassignment.reason
                    ),
                },
                ctx,
            )
            .await?;

        let replacement = self.record_and_allocate_payment(record).await?;

        let mut inner = self.state.inner.write().await;
        let item = inner
            .finance
            .payment_reassignments
            .iter_mut()
            .find(|r| {
                crate::auth::same_id(&r.site_id, site_id)
                    && crate::auth::same_id(&r.id, reassignment_id)
            })
            .ok_or_else(|| {
                PaymentError::NotFound(format!(
                    "Payment reassignment {} not found",
                    reassignment_id
                ))
            })?;
        item.status = REQUEST_APPROVED.to_string();
        item.decided_by = Some(actor);
        item.decided_at = Some(now);
        item.decision_note = decision_note;
        item.reversal_receipt_number = Some(reversal.reversal_receipt.receipt_number);
        item.replacement_receipt_number = Some(replacement.receipt_number);
        item.self_approved = self_approved;
        Ok(item.clone())
    }

    pub async fn list_payment_reassignments(
        &self,
        site_id: &str,
    ) -> PaymentResult<Vec<PaymentReassignment>> {
        self.list_payment_reassignments_with_eligibility(site_id, None)
            .await
            .map(|(items, _)| items)
    }

    /// Return queue items and whether the requesting caller may approve their own request.
    pub async fn list_payment_reassignments_with_eligibility(
        &self,
        site_id: &str,
        ctx: Option<&crate::authorization::AuthzContext>,
    ) -> PaymentResult<(Vec<PaymentReassignment>, bool)> {
        if let Some(database) = self.state.db_pool() {
            let site_num = crate::db::require_id("site", site_id).map_err(PaymentError::Invalid)?;
            let items = crate::db::payment_reassignment_repository::list(database, site_num)
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?;
            let own = ctx.filter(|c| {
                items
                    .iter()
                    .any(|r| same_actor(&r.requested_by, &c.claims.sub))
            });
            let allowed = match own {
                Some(c) => crate::db::payment_reassignment_repository::self_approval_allowed(
                    database,
                    site_num,
                    &c.claims.sub,
                    c.claims.role,
                    self.state.clock.now(),
                )
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?,
                None => false,
            };
            return Ok((items, allowed));
        }
        let inner = self.state.inner.read().await;
        let items: Vec<_> = inner
            .finance
            .payment_reassignments
            .iter()
            .filter(|r| crate::auth::same_id(&r.site_id, site_id))
            .cloned()
            .collect();
        let allowed = ctx
            .filter(|c| {
                items
                    .iter()
                    .any(|r| same_actor(&r.requested_by, &c.claims.sub))
            })
            .is_some_and(|c| {
                authorize_four_eyes_decision(
                    &inner,
                    site_id,
                    &c.claims.sub,
                    c.claims.role,
                    true,
                    true,
                    true,
                )
                .is_ok()
            });
        Ok((items, allowed))
    }
}

#[cfg(test)]
mod refusal_tests {
    use super::{used_advance_refusal, Decimal};

    #[test]
    fn a_used_advance_refusal_writes_turkish_amounts() {
        let message = used_advance_refusal("MKB-1", Decimal::new(24950, 2), Decimal::ZERO);

        assert!(
            message.contains("₺249,50 kullanılmış (kalan avans ₺0,00)"),
            "{message}"
        );
    }
}
