use super::*;

pub(super) struct PreparedManualPayment {
    pub(super) site_id: String,
    pub(super) unit_id: String,
    pub(super) payment_amount: Decimal,
    pub(super) issued_at: DateTime<Utc>,
    pub(super) value_date: Option<chrono::NaiveDate>,
    pub(super) payer_role: DebtorType,
    pub(super) idempotency_key: Option<String>,
    pub(super) unmatched_entry: Option<String>,
    pub(super) designation: Option<crate::models::PaymentDesignation>,
    pub(super) transfer_designation: Option<crate::models::PaymentDesignation>,
    pub(super) on_behalf_of_owner: bool,
    pub(super) on_behalf_of_tenant: bool,
    pub(super) settling_role: DebtorType,
    pub(super) credit_debtor: String,
}

pub(super) fn prepare_manual_payment(
    req: &RecordManualPaymentRequest,
) -> PaymentResult<PreparedManualPayment> {
    let site_id = req
        .site_id
        .clone()
        .filter(|site| !site.trim().is_empty())
        .ok_or_else(|| PaymentError::Invalid("site_id is required".to_string()))?;
    let payment_amount = req.amount;
    let issued_at = req.payment_date.unwrap_or_else(crate::e2e_clock::now_utc);
    if matches!(
        req.payment_channel,
        PaymentChannel::ManualCash | PaymentChannel::Cash | PaymentChannel::Other
    ) {
        if let Some(reason) = PaymentTrackingService::payment_date_violation(
            issued_at,
            crate::e2e_clock::now_utc(),
            PaymentTrackingService::backdate_window_days(),
        ) {
            return Err(PaymentError::Invalid(reason));
        }
    }
    if payment_amount <= Decimal::ZERO {
        return Err(PaymentError::Invalid(
            "Ödeme tutarı 0.00'dan büyük olmalıdır".to_string(),
        ));
    }
    if payment_amount.scale() > 2 {
        return Err(PaymentError::Invalid(
            "Payment amount must have at most 2 decimal places".to_string(),
        ));
    }
    let payer_role = req.payer_role;
    let idempotency_key = req
        .idempotency_key
        .as_deref()
        .map(str::trim)
        .filter(|key| !key.is_empty())
        .map(str::to_string);
    let unmatched_entry = req
        .settles_unmatched_entry_id
        .as_deref()
        .map(str::trim)
        .filter(|key| !key.is_empty())
        .map(str::to_string);
    let designation = req.designation.clone().filter(|value| !value.is_empty());
    if designation.as_ref().is_some_and(|target| {
        target.exact && (target.due_ids.is_empty() || target.periods.len() != 1)
    }) {
        return Err(PaymentError::Invalid(
            "Select the billing period and debts to pay".to_string(),
        ));
    }
    let transfer_designation = if designation.is_none() && req.designate_from_description {
        req.description
            .as_deref()
            .and_then(dues_ledger::transfer_period_designation)
    } else {
        None
    };
    let on_behalf_of_owner = payer_role == DebtorType::Tenant && req.settles_owner_capital_dues;
    let on_behalf_of_tenant = payer_role == DebtorType::Owner && req.settles_tenant_joint_liability;
    let settling_role = if on_behalf_of_owner {
        DebtorType::Owner
    } else if on_behalf_of_tenant {
        DebtorType::Tenant
    } else {
        payer_role
    };
    let credit_debtor = if on_behalf_of_tenant {
        DebtorType::Owner.as_str().to_string()
    } else {
        settling_role.as_str().to_string()
    };
    Ok(PreparedManualPayment {
        site_id,
        unit_id: req.unit_id.clone(),
        payment_amount,
        issued_at,
        value_date: req.value_date,
        payer_role,
        idempotency_key,
        unmatched_entry,
        designation,
        transfer_designation,
        on_behalf_of_owner,
        on_behalf_of_tenant,
        settling_role,
        credit_debtor,
    })
}

/// Allocate only to the selected debts when the payer named a bank period or
/// the manager is collecting an exact dues row. General collection uses the
/// default waterfall for any amount left after a preferred designation.
pub(super) fn allocate_payment(
    dues: &mut [DuesLiability],
    candidates: &[usize],
    designated: &[usize],
    amount: Decimal,
    designation: Option<&crate::models::PaymentDesignation>,
    named_transfer: bool,
) -> PaymentResult<(Vec<dues_ledger::AllocationLine>, Decimal, bool)> {
    if let Some(target) = designation.filter(|target| target.exact) {
        if !target.due_ids.iter().all(|id| {
            designated
                .iter()
                .any(|&index| crate::auth::same_id(id, &dues[index].id))
        }) {
            return Err(PaymentError::Conflict(
                "The selected debts are no longer payable. Refresh the dues and try again."
                    .to_string(),
            ));
        }
        let (lines, remainder) = dues_ledger::allocate_waterfall(dues, designated, amount);
        if remainder > Decimal::ZERO {
            return Err(PaymentError::Invalid(
                "The payment exceeds the selected outstanding balance".to_string(),
            ));
        }
        return Ok((lines, remainder, true));
    }

    // A transfer already arrived. Retain any amount that does not fit its
    // named debts as advance for the payer.
    if named_transfer {
        let eligible: Vec<_> = designated
            .iter()
            .copied()
            .filter(|index| candidates.contains(index))
            .collect();
        let (lines, remainder) = dues_ledger::allocate_waterfall(dues, &eligible, amount);
        return Ok((lines, remainder, !eligible.is_empty()));
    }
    let (lines, remainder) =
        dues_ledger::allocate_with_designation(dues, candidates, designated, amount);
    Ok((lines, remainder, !designated.is_empty()))
}
