//! Manual payment entry points: record, or preview where the money would go.

use super::*;
use crate::models::{ManualPaymentPreview, ManualPaymentPreviewItem};

impl PaymentTrackingService {
    /// The single ingestion path for every payment channel (SPEC-005 R1).
    ///
    /// Allocation: the payer's designated liabilities first (TBK 101), each with
    /// the TBK 100 waterfall (penalty, then principal); then the payer's other
    /// open liabilities oldest first (TBK 102); the surplus goes to the advance
    /// ledger of the settling debtor. Penalties are brought up to the payment
    /// date first (KMK 20 segmented accrual).
    ///
    /// With PostgreSQL the whole payment is one transaction: the unit and its open
    /// liabilities are locked (`FOR UPDATE`), the receipt number comes from the
    /// per-site counter row, and receipt, entry, allocations, liability updates,
    /// advance credit and idempotency key commit together. A back-dated payment
    /// also re-checks and share-locks its month's period row, so a closed month
    /// refuses it. In-memory state is updated only after the commit, from the
    /// committed values. Any failure is returned to the caller and nothing is
    /// applied. A retry with the same idempotency key returns the first receipt.
    pub async fn record_and_allocate_payment(
        &self,
        req: RecordManualPaymentRequest,
    ) -> PaymentResult<PaymentReceipt> {
        let mut receipt = self.record_or_preview(req, None, None).await?;
        self.fill_unit_label(&mut receipt).await;
        Ok(receipt)
    }

    /// Names a blank payer after the flat's person in `role`. A preview writes
    /// nothing and the form asks before the name is typed, so it never refuses.
    pub(super) async fn fill_blank_payer(
        &self,
        req: &mut RecordManualPaymentRequest,
        names: (&Option<String>, &Option<String>),
        unit_id: &str,
        role: DebtorType,
        previewing: bool,
    ) -> PaymentResult<()> {
        if !req.payer_name.trim().is_empty() {
            return Ok(());
        }
        match self.default_payer_name(names, unit_id, role).await {
            Ok(name) => req.payer_name = name,
            Err(_) if previewing => {}
            Err(error) => return Err(error),
        }
        Ok(())
    }

    /// The receipt must identify who paid: the flat's person in `role`, used
    /// when the payer name was left blank.
    async fn default_payer_name(
        &self,
        (owner, tenant): (&Option<String>, &Option<String>),
        unit_id: &str,
        role: DebtorType,
    ) -> PaymentResult<String> {
        let registered = match role {
            DebtorType::Owner => owner,
            DebtorType::Tenant => tenant,
        };
        if let Some(name) = registered {
            return Ok(name.clone());
        }
        self.state
            .inner
            .read()
            .await
            .unit_occupancies
            .get(unit_id)
            .and_then(|occupancies| {
                occupancies
                    .iter()
                    .find(|item| item.is_active && item.role == role)
            })
            .map(|item| item.person_name.clone())
            .ok_or_else(|| PaymentError::Invalid("Ödeyen kişinin adını girin.".to_string()))
    }

    /// Runs the recording path for `req` up to the allocation and reports where
    /// the money would go. Nothing is written.
    pub async fn preview_manual_payment(
        &self,
        mut req: RecordManualPaymentRequest,
    ) -> PaymentResult<ManualPaymentPreview> {
        req.idempotency_key = None;
        let exact = req.designation.as_ref().is_some_and(|target| target.exact);
        let mut preview = None;
        self.record_or_preview(req, Some(&mut preview), None)
            .await?;
        let mut preview = preview
            .ok_or_else(|| PaymentError::Invalid("No preview for this payment".to_string()))?;
        // Selected debts take no advance: the surplus is what recording refuses.
        if exact {
            preview.excess = std::mem::take(&mut preview.advance);
        }
        Ok(preview)
    }
}

/// Every open liability of the unit, oldest first, with what `lines` would put on it.
pub(super) fn allocation_preview(
    dues: &[DuesLiability],
    lines: &[dues_ledger::AllocationLine],
    advance: Decimal,
) -> ManualPaymentPreview {
    let mut order: Vec<usize> = (0..dues.len()).collect();
    order.sort_by(|&a, &b| {
        (dues[a].due_date, &dues[a].period).cmp(&(dues[b].due_date, &dues[b].period))
    });
    let items = order
        .into_iter()
        .map(|index| {
            let due = &dues[index];
            let (applied_principal, applied_penalty) = lines
                .iter()
                .filter(|line| line.due_index == index)
                .fold((Decimal::ZERO, Decimal::ZERO), |(p, z), line| {
                    (p + line.settlement.principal, z + line.settlement.penalty)
                });
            ManualPaymentPreviewItem {
                due_id: due.id.clone(),
                period: due.period.clone(),
                expense_type: due.expense_type,
                debtor_type: due.debtor_type,
                applied_principal,
                applied_penalty,
                remaining: dues_ledger::outstanding(due),
            }
        })
        .filter(|item| {
            item.remaining > Decimal::ZERO
                || item.applied_principal + item.applied_penalty > Decimal::ZERO
        })
        .collect();
    ManualPaymentPreview {
        items,
        advance,
        excess: Decimal::ZERO,
    }
}
