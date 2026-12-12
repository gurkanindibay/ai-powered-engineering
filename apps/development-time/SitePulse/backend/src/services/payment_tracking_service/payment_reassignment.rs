use super::*;
use crate::models::{
    DecidePaymentReassignmentRequest, DuesPeriodStatus, PaymentDesignation, PaymentReassignment,
    RequestPaymentReassignmentRequest, REQUEST_APPROVED, REQUEST_PENDING, REQUEST_REJECTED,
};
use crate::services::finance_common::{authorize_four_eyes_decision, local_date, same_actor};
use sitepulse_domain::domain::self_approval::FourEyesApprovalError;

/// Exact RC-6 refusal message from PERIOD_AND_YEAR_CLOSE_ANALYSIS.md.
pub const RC_6_CLOSED_MONTH_PAYMENT_EDIT: &str =
    "RC-6: Bu ödeme kapalı bir aya ait. Ters kayıt ve bugünün tarihiyle yeni ödeme oluşturulabilir.";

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

    /// Requests a four-eyes payment reassignment (CR-5, PY-2): reverses a
    /// settled payment and records a replacement payment dated today on the
    /// target unit/debtor account.
    pub async fn request_payment_reassignment(
        &self,
        req: RequestPaymentReassignmentRequest,
        ctx: &crate::authorization::AuthzContext,
    ) -> PaymentResult<PaymentReassignment> {
        let site_id = req
            .site_id
            .clone()
            .filter(|s| !s.trim().is_empty())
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

        let original = self.get_receipt(&site_id, req.receipt.trim()).await?;
        if original.receipt_type != LEDGER_KIND_COLLECTION {
            return Err(PaymentError::Conflict(format!(
                "{} is a reversal receipt and cannot be reassigned",
                original.receipt_number
            )));
        }

        let now = self.state.clock.now();
        let mut inner = self.state.inner.write().await;
        let entry = inner
            .payment_entries
            .iter()
            .find(|e| e.receipt_id == Some(original.id))
            .ok_or_else(|| {
                PaymentError::NotFound(format!("{} has no ledger entry", original.receipt_number))
            })?;
        check_reversible(&original, entry.settlement_status)?;

        let target_unit = inner
            .units
            .iter()
            .find(|u| {
                crate::auth::same_id(&u.id, &req.target_unit_id)
                    && crate::auth::same_id(&u.site_id, &site_id)
            })
            .ok_or_else(|| {
                PaymentError::NotFound(format!("Daire bulunamadı: {}", req.target_unit_id))
            })?
            .clone();

        for due_id in &req.target_due_ids {
            let due = inner
                .dues
                .iter()
                .find(|d| crate::auth::same_id(&d.id, due_id))
                .ok_or_else(|| {
                    PaymentError::NotFound(format!("Target liability {} not found", due_id))
                })?;
            if !crate::auth::same_id(&due.unit_id, &target_unit.id) {
                return Err(PaymentError::Invalid(format!(
                    "Target liability {} does not belong to unit {}",
                    due_id, target_unit.id
                )));
            }
            if due.debtor_type != req.target_payer_role {
                return Err(PaymentError::Invalid(format!(
                    "DP-4: Target liability {} belongs to {:?}, not {:?}",
                    due_id, due.debtor_type, req.target_payer_role
                )));
            }
        }

        let seq = inner.finance.payment_reassignments.len() + 1;
        let reassignment = PaymentReassignment {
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
        inner
            .finance
            .payment_reassignments
            .push(reassignment.clone());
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
        ctx.require(crate::models::Permission::PaymentReverse, site_id)
            .map_err(|e| PaymentError::Forbidden(e.to_string()))?;
        let actor = ctx.claims.sub.trim().to_string();
        if actor.is_empty() {
            return Err(PaymentError::Invalid(
                "The operator deciding the reassignment must be known".to_string(),
            ));
        }

        let (reassignment, original_channel, resolved_payer_name, self_approved) = {
            let inner = self.state.inner.read().await;
            let current = inner
                .finance
                .payment_reassignments
                .iter()
                .find(|r| {
                    crate::auth::same_id(&r.site_id, site_id)
                        && crate::auth::same_id(&r.id, reassignment_id)
                })
                .cloned()
                .ok_or_else(|| {
                    PaymentError::NotFound(format!(
                        "Payment reassignment {} not found",
                        reassignment_id
                    ))
                })?;
            if current.status != REQUEST_PENDING {
                return Err(PaymentError::Conflict(format!(
                    "Payment reassignment {} is already {}",
                    reassignment_id, current.status
                )));
            }
            let self_approved = authorize_four_eyes_decision(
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
                FourEyesApprovalError::StepUpRequired => PaymentError::Forbidden(err.to_string()),
            })?;
            let original = inner
                .payment_receipts
                .iter()
                .find(|r| r.id == current.original_receipt_id)
                .ok_or_else(|| {
                    PaymentError::NotFound(format!(
                        "Original receipt {} not found",
                        current.original_receipt_number
                    ))
                })?;
            let unit = inner
                .units
                .iter()
                .find(|u| crate::auth::same_id(&u.id, &current.target_unit_id));
            let user_id = unit.and_then(|u| match current.target_payer_role {
                DebtorType::Owner => u.owner_user_id.as_ref(),
                DebtorType::Tenant => u.tenant_user_id.as_ref(),
            });
            let resident_name = user_id
                .and_then(|uid| inner.users.iter().find(|user| &user.id == uid))
                .map(|user| user.full_name.clone());
            let payer_name = current
                .target_payer_name
                .clone()
                .or(resident_name)
                .unwrap_or_else(|| original.payer_name.clone());
            (current, original.payment_channel, payer_name, self_approved)
        };

        let now = self.state.clock.now();
        let decision_note = req
            .decision_note
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());

        if !req.approve {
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

        let reversal = self
            .reverse_payment(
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

        let designation = (!reassignment.target_due_ids.is_empty()).then(|| PaymentDesignation {
            due_ids: reassignment.target_due_ids.clone(),
            ..Default::default()
        });
        let replacement = self
            .record_and_allocate_payment(RecordManualPaymentRequest {
                site_id: Some(site_id.to_string()),
                unit_id: reassignment.target_unit_id.clone(),
                amount: reassignment.amount,
                payer_name: resolved_payer_name,
                payer_role: reassignment.target_payer_role,
                payment_channel: original_channel,
                description: Some(format!(
                    "Reassigned from {} ({})",
                    reassignment.original_receipt_number, reassignment.reason
                )),
                payment_date: Some(now),
                designation,
                ..Default::default()
            })
            .await?;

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
        let inner = self.state.inner.read().await;
        Ok(inner
            .finance
            .payment_reassignments
            .iter()
            .filter(|r| crate::auth::same_id(&r.site_id, site_id))
            .cloned()
            .collect())
    }
}
