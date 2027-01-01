//! What waits for the caller's decision, counted per approval queue (#1863).
//! The caller's own requests are never counted: four-eyes needs another person.

use crate::models::*;
use crate::services::accounting_service::expense_awaits;
use crate::services::advance_exit_settlement_service::AdvanceExitSettlementService;
use crate::services::finance_common::*;
use crate::services::plan_service::PlanService;
use crate::services::sale_clearance_service::SaleClearanceService;
use crate::services::BillingPeriodService;
use crate::state::AppState;

/// The non-empty queues the caller can decide, in the order of the enum.
///
/// # Errors
/// Returns an error when a stored queue cannot be read.
pub async fn waiting_approvals(
    state: &AppState,
    caller: &Caller,
) -> FinanceResult<Vec<WaitingApproval>> {
    let permissions = Permission::permissions_for_role(caller.role);
    let may = |permission: Permission| permissions.contains(&permission);
    let others = |requested_by: &str| !same_actor(requested_by, &caller.actor());
    let mut counts: Vec<(ApprovalQueue, usize)> = Vec::new();
    {
        let inner = state.inner.read().await;
        let own_site = |site_id: &str| crate::auth::same_id(site_id, &caller.site_id);
        let finance = &inner.finance;
        if may(Permission::ExpenseApprove) {
            counts.push((
                ApprovalQueue::ExpenseInvoices,
                finance
                    .expenses
                    .iter()
                    .filter(|e| expense_awaits(&inner, caller, e))
                    .count(),
            ));
        }
        if may(Permission::AdjustmentApprove) {
            counts.push((
                ApprovalQueue::Adjustments,
                finance
                    .adjustments
                    .iter()
                    .filter(|a| own_site(&a.site_id) && a.status == REQUEST_PENDING)
                    .filter(|a| others(&a.requested_by))
                    .count(),
            ));
            counts.push((
                ApprovalQueue::Corrections,
                finance
                    .corrections
                    .iter()
                    .filter(|c| own_site(&c.site_id) && c.status == REQUEST_PENDING)
                    .filter(|c| others(&c.requested_by))
                    .count(),
            ));
        }
        if may(Permission::FinanceManage) {
            counts.push((
                ApprovalQueue::VirmanRequests,
                finance
                    .virman_requests
                    .iter()
                    .filter(|r| own_site(&r.site_id) && r.status == REQUEST_PENDING)
                    .filter(|r| others(&r.requested_by))
                    .count(),
            ));
            counts.push((
                ApprovalQueue::Disputes,
                finance
                    .disputes
                    .iter()
                    .filter(|d| own_site(&d.site_id) && d.status == DISPUTE_OPEN)
                    .filter(|d| others(&d.raised_by))
                    .count(),
            ));
        }
        // Payment reassignments are decided with PaymentReassignmentApprove, which
        // managers and accountants hold; keep this gate aligned with the decider.
        if may(Permission::PaymentReassignmentApprove) {
            counts.push((
                ApprovalQueue::PaymentReassignments,
                finance
                    .payment_reassignments
                    .iter()
                    .filter(|r| own_site(&r.site_id) && r.status == REQUEST_PENDING)
                    .filter(|r| others(&r.requested_by))
                    .count(),
            ));
        }
    }
    if may(Permission::PeriodReopenApprove) || may(Permission::LedgerManageAll) {
        let reopens = BillingPeriodService::new(state)
            .list_reopen_requests(caller, Some("PENDING"))
            .await?;
        counts.push((
            ApprovalQueue::PeriodReopens,
            reopens
                .iter()
                .filter(|r| {
                    r.caller_can_decide == Some(true) && r.requested_by_caller != Some(true)
                })
                .count(),
        ));
    }
    if may(Permission::FinanceManage) {
        if let Some(overrides) = stored(SaleClearanceService::new(state).list(caller).await)? {
            counts.push((
                ApprovalQueue::SellerPaysOverrides,
                overrides
                    .iter()
                    .filter(|r| r.status == REQUEST_PENDING && others(&r.requested_by))
                    .count(),
            ));
        }
    }
    if may(Permission::FinanceManage) || may(Permission::AdjustmentApprove) {
        if let Some((settlements, can_self_approve)) = stored(
            AdvanceExitSettlementService::new(state)
                .list_with_self_approval(caller)
                .await,
        )? {
            counts.push((
                ApprovalQueue::AdvanceExitSettlements,
                settlements
                    .iter()
                    .filter(|r| {
                        r.status == REQUEST_PENDING && (others(&r.requested_by) || can_self_approve)
                    })
                    .count(),
            ));
        }
    }
    // `can_decide` is the rule `decide_plan` applies, without the own request.
    let plans = PlanService::new(state).plans_for(caller, None).await;
    counts.push((
        ApprovalQueue::PaymentPlans,
        plans.iter().filter(|p| p.can_decide).count(),
    ));
    counts.sort_by_key(|(queue, _)| *queue as u8);
    Ok(counts
        .into_iter()
        .filter(|(_, count)| *count > 0)
        .map(|(queue, count)| WaitingApproval { queue, count })
        .collect())
}

/// A queue that exists only in PostgreSQL is empty without a database.
fn stored<T>(rows: FinanceResult<T>) -> FinanceResult<Option<T>> {
    match rows {
        Ok(rows) => Ok(Some(rows)),
        Err(FinanceError::Unavailable(_)) => Ok(None),
        Err(error) => Err(error),
    }
}
