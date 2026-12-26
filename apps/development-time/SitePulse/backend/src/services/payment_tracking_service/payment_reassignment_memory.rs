//! Optimistic atomic commit for demo and test deployments without PostgreSQL.
use super::*;
use crate::models::{DecidePaymentReassignmentRequest, PaymentReassignment};
use serde::Serialize;

fn value<T: Serialize>(item: &T) -> PaymentResult<serde_json::Value> {
    serde_json::to_value(item).map_err(|e| PaymentError::Unavailable(e.to_string()))
}

// Include every state input that affects authorization, reversal or allocation,
// and every state collection changed by those operations. Any concurrent writer
// to these inputs invalidates the staged result before it can be published.
//
// Serializes most of the state on every call, so this path is for demo and test
// deployments only. Do not reuse it for production-sized data; PostgreSQL mode
// uses row and advisory locks instead.
fn fingerprint(inner: &crate::state::AppStateInner) -> PaymentResult<Vec<serde_json::Value>> {
    let mut reservations: Vec<_> = inner.pending_exit_advance_reservations.iter().collect();
    reservations.sort_by(|a, b| a.0.cmp(b.0));
    let agreements: Vec<_> = inner
        .accountant_data_agreements
        .iter()
        .map(|a| (&a.user_id, &a.site_id))
        .collect();
    Ok(vec![
        value(&inner.sites)?,
        value(&inner.users)?,
        value(&inner.user_site_roles)?,
        value(&inner.management_terms)?,
        value(&agreements)?,
        value(&inner.units)?,
        value(&inner.unit_occupancies)?,
        value(&inner.dues)?,
        value(&inner.dues_periods)?,
        value(&inner.joint_liability_owners)?,
        value(&inner.advance_balances)?,
        value(&reservations)?,
        value(&inner.payment_entries)?,
        value(&inner.payment_receipts)?,
        value(&inner.homeowner_payments)?,
        value(&inner.finance.payment_reassignments)?,
        value(&inner.finance.adjustments)?,
        value(&inner.finance.late_fee_accruals)?,
    ])
}

pub(super) async fn decide(
    service: &PaymentTrackingService,
    site_id: &str,
    reassignment_id: &str,
    req: DecidePaymentReassignmentRequest,
    ctx: &crate::authorization::AuthzContext,
) -> PaymentResult<PaymentReassignment> {
    let (snapshot, before) = {
        let inner = service.state.inner.read().await;
        (inner.clone(), fingerprint(&inner)?)
    };
    let mut staged_state = service.state.clone();
    staged_state.inner = std::sync::Arc::new(tokio::sync::RwLock::new(snapshot));
    let staged_service = PaymentTrackingService::new(staged_state.clone());
    let result = staged_service
        .decide_payment_reassignment_inner(site_id, reassignment_id, req, ctx)
        .await?;
    let staged = staged_state.inner.read().await.clone();
    let mut inner = service.state.inner.write().await;
    if fingerprint(&inner)? != before {
        return Err(PaymentError::Conflict(
            "Payment state changed while deciding; retry the request".to_string(),
        ));
    }
    inner.dues = staged.dues;
    inner.advance_balances = staged.advance_balances;
    inner.payment_entries = staged.payment_entries;
    inner.payment_receipts = staged.payment_receipts;
    inner.homeowner_payments = staged.homeowner_payments;
    inner.finance.payment_reassignments = staged.finance.payment_reassignments;
    inner.finance.adjustments = staged.finance.adjustments;
    inner.finance.late_fee_accruals = staged.finance.late_fee_accruals;
    Ok(result)
}
