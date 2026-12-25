//! Fills the approval cards with the flat, person, month and money of each
//! request (#1851, #1858, #1859).

use rust_decimal::Decimal;

use crate::models::*;
use crate::services::capital_project_service::CapitalProjectService;
use crate::services::dues_ledger;
use crate::services::finance_common::*;
use crate::services::DuesCalculationService;
use crate::state::{AppState, AppStateInner};

fn person_name(inner: &AppStateInner, person_id: i64) -> Option<String> {
    let entry = format!("person-{person_id}");
    inner
        .users
        .iter()
        .find(|u| u.id == entry)
        .or_else(|| inner.users.iter().find(|u| u.person_id == Some(person_id)))
        .map(|u| u.full_name.clone())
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
        .map(|adjustment| {
            let due = stored_due(&inner, &adjustment.due_id);
            let debt_before = due
                .filter(|_| adjustment.status == REQUEST_PENDING)
                .map(|due| {
                    dues_ledger::outstanding(&calc.calculate_delay_penalty(due.clone(), today))
                });
            AdjustmentView {
                unit_label: flat_of(&inner, &adjustment.unit_id),
                debtor_name: debtor_of(&inner, &adjustment.unit_id, due),
                period: due.map(|d| d.period.clone()).unwrap_or_default(),
                expense_type: due
                    .map(|d| d.expense_type.as_str().to_string())
                    .unwrap_or_default(),
                debt_after: debt_before.map(|d| (d - adjustment.amount).max(Decimal::ZERO)),
                debt_before,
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
        .map(|correction| {
            let own = same_actor(&correction.requested_by, &caller.actor());
            // The rule `decide` applies, with the password step-up assumed done.
            let caller_can_approve = authorize_four_eyes_decision(
                &inner,
                &caller.site_id,
                &caller.user_id,
                caller.role,
                own,
                true,
                true,
            )
            .is_ok();
            AccrualCorrectionView {
                unit_label: flat_of(&inner, &correction.unit_id),
                debtor_name: debtor_of(
                    &inner,
                    &correction.unit_id,
                    stored_due(&inner, &correction.due_id),
                ),
                caller_can_approve,
                correction,
            }
        })
        .collect()
}

/// The not-yet-accrued installments of the site and this flat's share of each.
async fn open_installments(
    state: &AppState,
    site_id: &str,
    unit_id: &str,
) -> Vec<SellerPaysInstallment> {
    let service = CapitalProjectService::new(state.clone());
    let units: Vec<IndependentUnit> = {
        let inner = state.inner.read().await;
        site_units(&inner, site_id).cloned().collect()
    };
    let Some(index) = units
        .iter()
        .position(|u| crate::auth::same_id(&u.id, unit_id))
    else {
        return Vec::new();
    };
    let mut open = Vec::new();
    for project in service.list_projects(site_id).await {
        for installment in service.list_installments(&project.id).await {
            if installment.is_accrued {
                continue;
            }
            let share = CapitalProjectService::apportion_to_units(
                &project,
                installment.installment_budget,
                &units,
            )
            .ok()
            .and_then(|shares| shares.get(index).copied());
            if let Some(amount) = share {
                open.push(SellerPaysInstallment {
                    project_title: project.title.clone(),
                    installment_number: installment.installment_number,
                    due_date: installment.due_date,
                    amount,
                });
            }
        }
    }
    open.sort_by_key(|i| (i.due_date, i.installment_number));
    open
}

pub async fn seller_pays_views(
    state: &AppState,
    caller: &Caller,
    requests: Vec<SellerPaysOverride>,
) -> Vec<SellerPaysOverrideView> {
    let mut views = Vec::with_capacity(requests.len());
    for request in requests {
        let installments = if request.status == REQUEST_PENDING {
            open_installments(state, &caller.site_id, &request.unit_id).await
        } else {
            Vec::new()
        };
        let inner = state.inner.read().await;
        views.push(SellerPaysOverrideView {
            unit_label: flat_of(&inner, &request.unit_id),
            seller_name: person_name(&inner, request.seller_person_id).unwrap_or_default(),
            buyer_name: person_name(&inner, request.buyer_person_id).unwrap_or_default(),
            installments_total: installments.iter().map(|i| i.amount).sum(),
            installments,
            request,
        });
    }
    views
}
