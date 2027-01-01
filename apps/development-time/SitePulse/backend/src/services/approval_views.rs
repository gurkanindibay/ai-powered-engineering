//! Fills the approval cards with the flat, person, month and money of each
//! request (#1851, #1858, #1859).

use chrono::NaiveDate;
use rust_decimal::Decimal;

use crate::domain::billing_period::BillingPeriod;
use crate::models::*;
use crate::services::capital_project_service::CapitalProjectService;
use crate::services::dues_ledger;
use crate::services::finance_common::*;
use crate::services::party_names::person_name;
use crate::services::DuesCalculationService;
use crate::state::{AppState, AppStateInner};

/// Turkish text for the reasons the system writes on its own correction
/// requests; anything a person typed is returned unchanged.
fn localized_reason(reason: &str) -> String {
    let period = |key: &str| BillingPeriod::parse(key).ok().map(|p| p.label());
    if let Some(date) = reason
        .strip_prefix("Capital installment responsibility transfer after sale effective ")
        .and_then(|date| date.parse::<NaiveDate>().ok())
    {
        return format!(
            "Satış sonrası demirbaş taksiti sorumluluk devri (geçerlilik: {})",
            date.format("%d.%m.%Y")
        );
    }
    if let Some(label) = reason
        .strip_prefix("Occupancy changed during open period ")
        .and_then(period)
    {
        return format!("Açık dönemde ikamet değişikliği: {label}");
    }
    if let Some(label) = reason
        .strip_prefix("Responsibility transfer for closed period ")
        .and_then(period)
    {
        return format!("Kapalı dönem için sorumluluk devri: {label}");
    }
    if let Some((date, label)) = reason
        .strip_prefix("Title transfer effective ")
        .and_then(|rest| rest.split_once(" splits period "))
        .and_then(|(date, key)| Some((date.parse::<NaiveDate>().ok()?, period(key)?)))
    {
        return format!(
            "Tapu devri {} dönemini böldü (geçerlilik: {})",
            label,
            date.format("%d.%m.%Y")
        );
    }
    reason.to_string()
}

fn flat_of(inner: &AppStateInner, unit_id: &str) -> String {
    label_of(inner, unit_id)
}

/// Name of the person who owes `due`: the liable person on the liability, else
/// whoever holds that role on the flat.
fn debtor_of(inner: &AppStateInner, unit_id: &str, due: Option<&DuesLiability>) -> String {
    let Some(due) = due else {
        return String::new();
    };
    due.liable_person_id
        .and_then(|person| person_name(inner, person))
        .or_else(|| {
            inner
                .units
                .iter()
                .find(|u| crate::auth::same_id(&u.id, unit_id))
                .map(|unit| debtor_name(inner, unit, due.debtor_type.as_str()))
        })
        .unwrap_or_default()
}

fn stored_due<'a>(inner: &'a AppStateInner, due_id: &str) -> Option<&'a DuesLiability> {
    inner
        .dues
        .iter()
        .find(|d| crate::auth::same_id(&d.id, due_id))
}

/// The rule `decide` applies, with the password step-up assumed done.
fn may_approve(inner: &AppStateInner, caller: &Caller, requested_by: &str) -> bool {
    authorize_four_eyes_decision(
        inner,
        &caller.site_id,
        &caller.user_id,
        caller.role,
        same_actor(requested_by, &caller.actor()),
        true,
        true,
    )
    .is_ok()
}

/// Who can approve an adjustment or correction on this site. Derived from the
/// same role permissions and accountant presence the four-eyes rule uses.
fn approver_label(inner: &AppStateInner, site_id: &str) -> String {
    let has_permission = |role: Role| {
        Permission::permissions_for_role(role).contains(&Permission::AdjustmentApprove)
    };
    let has_accountant =
        crate::services::accountant_service::site_has_accountant_in_memory(inner, site_id);
    let mut labels = Vec::new();
    if has_permission(Role::SiteManager) {
        labels.push("site yöneticisi");
    }
    if has_accountant && has_permission(Role::Accountant) {
        labels.push("muhasebeci");
    }
    if labels.is_empty() {
        "yetkili onaylayan yok".to_string()
    } else {
        labels.join(" veya ")
    }
}

pub async fn adjustment_views(
    state: &AppState,
    caller: &Caller,
    adjustments: Vec<LedgerAdjustment>,
) -> Vec<AdjustmentView> {
    let inner = state.inner.read().await;
    let today = site_today(&inner, &caller.site_id);
    let calc = DuesCalculationService::new();
    adjustments
        .into_iter()
        .map(|mut adjustment| {
            let due = stored_due(&inner, &adjustment.due_id);
            let debt_before = due
                .filter(|_| adjustment.status == REQUEST_PENDING)
                .map(|due| {
                    dues_ledger::outstanding(&calc.calculate_delay_penalty(due.clone(), today))
                });
            let caller_can_approve = may_approve(&inner, caller, &adjustment.requested_by);
            let is_own_request = same_actor(&adjustment.requested_by, &caller.actor());
            adjustment.requested_by = actor_display_name(&inner, &adjustment.requested_by);
            adjustment.decided_by = adjustment
                .decided_by
                .as_deref()
                .map(|actor| actor_display_name(&inner, actor));
            AdjustmentView {
                unit_label: flat_of(&inner, &adjustment.unit_id),
                debtor_name: debtor_of(&inner, &adjustment.unit_id, due),
                period: due.map(|d| d.period.clone()).unwrap_or_default(),
                expense_type: due
                    .map(|d| d.expense_type.as_str().to_string())
                    .unwrap_or_default(),
                debt_after: debt_before.map(|d| (d - adjustment.amount).max(Decimal::ZERO)),
                debt_before,
                is_own_request,
                caller_can_approve,
                approver_label: approver_label(&inner, &caller.site_id),
                adjustment,
            }
        })
        .collect()
}

pub async fn correction_views(
    state: &AppState,
    caller: &Caller,
    corrections: Vec<AccrualCorrection>,
) -> Vec<AccrualCorrectionView> {
    let inner = state.inner.read().await;
    corrections
        .into_iter()
        .map(|correction| card_of(&inner, caller, correction))
        .collect()
}

/// The card of one request, so a create or decide response shows what the list shows.
pub async fn correction_view(
    state: &AppState,
    caller: &Caller,
    correction: AccrualCorrection,
) -> AccrualCorrectionView {
    let inner = state.inner.read().await;
    card_of(&inner, caller, correction)
}

fn card_of(
    inner: &AppStateInner,
    caller: &Caller,
    mut correction: AccrualCorrection,
) -> AccrualCorrectionView {
    let caller_can_approve = may_approve(inner, caller, &correction.requested_by);
    let is_own_request = same_actor(&correction.requested_by, &caller.actor());
    correction.requested_by = actor_display_name(inner, &correction.requested_by);
    correction.decided_by = correction
        .decided_by
        .as_deref()
        .map(|actor| actor_display_name(inner, actor));
    correction.reason = localized_reason(&correction.reason);
    let new_debts: Vec<CorrectionNewDebt> = correction
        .replacement_due_ids
        .iter()
        .filter_map(|id| stored_due(inner, id))
        .map(|due| CorrectionNewDebt {
            debtor_type: due.debtor_type,
            debtor_name: due
                .liable_person_id
                .and_then(|person| person_name(inner, person))
                .unwrap_or_default(),
            amount: due.principal_amount,
            late_fee: due.delay_penalty,
        })
        .collect();
    let original = stored_due(inner, &correction.due_id);
    let (remaining_principal, advance_credit_estimate, penalty_reversed_estimate) =
        if correction.status == REQUEST_PENDING {
            original
                .as_ref()
                .and_then(|due| {
                    let plan = crate::services::correction_service::plan_correction(
                        due,
                        &correction.kind,
                        correction.amount,
                    )
                    .ok()?;
                    let remaining = match correction.kind.as_str() {
                        CORRECTION_CANCEL => Decimal::ZERO,
                        CORRECTION_REISSUE => correction.amount,
                        CORRECTION_SPLIT_REISSUE => correction
                            .replacement_shares
                            .iter()
                            .map(|share| share.amount)
                            .sum(),
                        CORRECTION_RESPONSIBILITY_TRANSFER => {
                            if correction.replacement_shares.is_empty() {
                                (due.principal_amount - correction.amount).max(Decimal::ZERO)
                            } else {
                                correction
                                    .replacement_shares
                                    .iter()
                                    .map(|share| share.amount)
                                    .sum()
                            }
                        }
                        _ => plan.principal,
                    };
                    Some((remaining, plan.advance_credit, plan.penalty_reversed))
                })
                .map_or((None, None, None), |(remaining, advance, penalty)| {
                    (Some(remaining), Some(advance), Some(penalty))
                })
        } else {
            (None, None, None)
        };
    let share_names = correction
        .replacement_shares
        .iter()
        .enumerate()
        .map(|(index, share)| {
            share
                .liable_person_id
                .and_then(|person| person_name(inner, person))
                .or_else(|| new_debts.get(index).map(|debt| debt.debtor_name.clone()))
                .unwrap_or_else(|| {
                    expected_name(inner, &correction.unit_id, original, share.debtor_type)
                })
        })
        .collect();
    AccrualCorrectionView {
        share_names,
        unit_label: flat_of(inner, &correction.unit_id),
        debtor_name: debtor_of(inner, &correction.unit_id, original),
        new_debts,
        remaining_principal,
        advance_credit_estimate,
        penalty_reversed_estimate,
        is_own_request,
        caller_can_approve,
        approver_label: approver_label(inner, &correction.site_id),
        correction,
    }
}

/// Who a share without a named person will be billed to on approval: the flat's owner, or
/// for a tenant share the tenant of the original debt, else the current tenant.
fn expected_name(
    inner: &AppStateInner,
    unit_id: &str,
    original: Option<&DuesLiability>,
    debtor: DebtorType,
) -> String {
    let billed_tenant = original
        .filter(|due| due.debtor_type == DebtorType::Tenant)
        .and_then(|due| due.liable_person_id);
    if let (DebtorType::Tenant, Some(person)) = (debtor, billed_tenant) {
        return person_name(inner, person).unwrap_or_default();
    }
    inner
        .units
        .iter()
        .find(|u| crate::auth::same_id(&u.id, unit_id))
        .and_then(|unit| debtor_user(inner, unit, debtor.as_str()))
        .map(|user| user.full_name.clone())
        .unwrap_or_default()
}

/// A not-yet-accrued installment with every flat's share, in `units` order.
struct OpenInstallment {
    project_title: String,
    installment_number: i32,
    due_date: NaiveDate,
    shares: Vec<Decimal>,
}

/// The site's flats and its not-yet-accrued installments, earliest first.
async fn open_installments(
    state: &AppState,
    site_id: &str,
) -> (Vec<IndependentUnit>, Vec<OpenInstallment>) {
    let service = CapitalProjectService::new(state.clone());
    let units: Vec<IndependentUnit> = {
        let inner = state.inner.read().await;
        site_units(&inner, site_id).cloned().collect()
    };
    let mut open = Vec::new();
    for project in service.list_projects(site_id).await {
        for installment in service.list_installments(&project.id).await {
            if installment.is_accrued {
                continue;
            }
            if let Ok(shares) = CapitalProjectService::apportion_to_units(
                &project,
                installment.installment_budget,
                &units,
            ) {
                open.push(OpenInstallment {
                    project_title: project.title.clone(),
                    installment_number: installment.installment_number,
                    due_date: installment.due_date,
                    shares,
                });
            }
        }
    }
    open.sort_by_key(|i| (i.due_date, i.installment_number));
    (units, open)
}

/// This flat's share of each open installment.
fn installments_of(
    units: &[IndependentUnit],
    open: &[OpenInstallment],
    unit_id: &str,
) -> Vec<SellerPaysInstallment> {
    let Some(index) = units
        .iter()
        .position(|u| crate::auth::same_id(&u.id, unit_id))
    else {
        return Vec::new();
    };
    open.iter()
        .filter_map(|installment| {
            Some(SellerPaysInstallment {
                project_title: installment.project_title.clone(),
                installment_number: installment.installment_number,
                due_date: installment.due_date,
                amount: *installment.shares.get(index)?,
            })
        })
        .collect()
}

pub async fn seller_pays_views(
    state: &AppState,
    caller: &Caller,
    requests: Vec<SellerPaysOverride>,
) -> Vec<SellerPaysOverrideView> {
    // Once per call: every request belongs to the caller's site.
    let (units, open) = if requests.iter().any(|r| r.status == REQUEST_PENDING) {
        open_installments(state, &caller.site_id).await
    } else {
        (Vec::new(), Vec::new())
    };
    let inner = state.inner.read().await;
    requests
        .into_iter()
        .map(|mut request| {
            // The same rule `decide` enforces; there is no sole-manager exception here.
            let caller_can_approve = !same_actor(&request.requested_by, &caller.actor());
            request.requested_by = actor_display_name(&inner, &request.requested_by);
            request.decided_by = request
                .decided_by
                .as_deref()
                .map(|actor| actor_display_name(&inner, actor));
            let installments = if request.status == REQUEST_PENDING {
                installments_of(&units, &open, &request.unit_id)
            } else {
                Vec::new()
            };
            SellerPaysOverrideView {
                unit_label: flat_of(&inner, &request.unit_id),
                seller_name: person_name(&inner, request.seller_person_id).unwrap_or_default(),
                buyer_name: person_name(&inner, request.buyer_person_id).unwrap_or_default(),
                installments_total: installments.iter().map(|i| i.amount).sum(),
                caller_can_approve,
                installments,
                request,
            }
        })
        .collect()
}

pub async fn advance_exit_settlement_views(
    state: &AppState,
    caller: &Caller,
    settlements: Vec<AdvanceExitSettlement>,
    can_self_approve: bool,
) -> Vec<AdvanceExitSettlementView> {
    let inner = state.inner.read().await;
    let actor = caller.actor();
    settlements
        .into_iter()
        .map(|mut settlement| {
            let own = same_actor(&settlement.requested_by, &actor);
            let is_pending = settlement.status == REQUEST_PENDING;
            settlement.unit_label = flat_of(&inner, &settlement.unit_id);
            settlement.requested_by = actor_display_name(&inner, &settlement.requested_by);
            AdvanceExitSettlementView {
                caller_can_approve: is_pending && (!own || can_self_approve),
                settlement,
            }
        })
        .collect()
}

pub async fn dispute_views(state: &AppState, disputes: Vec<LedgerDispute>) -> Vec<DisputeView> {
    let inner = state.inner.read().await;
    let calc = DuesCalculationService::new();
    disputes
        .into_iter()
        .map(|dispute| {
            let due = stored_due(&inner, &dispute.due_id);
            let today = site_today(&inner, &dispute.site_id);
            DisputeView {
                unit_label: flat_of(&inner, &dispute.unit_id),
                debtor_name: debtor_of(&inner, &dispute.unit_id, due),
                period: due.map(|d| d.period.clone()).unwrap_or_default(),
                expense_type: due
                    .map(|d| d.expense_type.as_str().to_string())
                    .unwrap_or_default(),
                open_amount: due.map(|d| {
                    dues_ledger::outstanding(&calc.calculate_delay_penalty(d.clone(), today))
                }),
                dispute,
            }
        })
        .collect()
}

#[cfg(test)]
mod reason_tests {
    use super::{localized_reason, BillingPeriod};

    #[test]
    fn a_title_transfer_reason_is_shown_in_turkish() {
        let period = BillingPeriod::parse("2026-11").expect("valid period");
        let reason = format!(
            "Title transfer effective 2026-11-19 splits period {}",
            period.key()
        );
        assert_eq!(
            localized_reason(&reason),
            format!(
                "Tapu devri {} dönemini böldü (geçerlilik: 19.11.2026)",
                period.label()
            )
        );
    }

    #[test]
    fn occupancy_reasons_are_shown_in_turkish() {
        let period = BillingPeriod::parse("2026-11").expect("valid period");
        let key = period.key();
        let label = period.label();
        assert_eq!(
            localized_reason(&format!("Occupancy changed during open period {key}")),
            format!("Açık dönemde ikamet değişikliği: {label}")
        );
        assert_eq!(
            localized_reason(&format!("Responsibility transfer for closed period {key}")),
            format!("Kapalı dönem için sorumluluk devri: {label}")
        );
    }
}
