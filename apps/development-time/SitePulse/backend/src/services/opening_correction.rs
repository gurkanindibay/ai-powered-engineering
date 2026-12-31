//! Corrections of confirmed opening balances (SPEC-010 OB-12, #1739). Nothing
//! posted is edited: a correction records the old and the new figure, and the
//! books post a reversal and a new line from it.

use chrono::{DateTime, Datelike, NaiveDate, Utc};
use rust_decimal::Decimal;
use sitepulse_domain::domain::opening_balance::{
    check_amount, check_debt, check_money, OpeningMoney,
};

use crate::db::opening_correction_repository::{self as repo, StoredCorrection};
use crate::domain::billing_period::BillingPeriod;
use crate::domain::fiscal_year::FiscalYearState;
use crate::models::*;
use crate::services::finance_common::*;
use crate::services::opening_balance_service::{confirmed_opening, opening_due_ids, view};
use crate::state::{AppState, AppStateInner};

/// OB-12: dated on the opening date while the first month and year are open,
/// otherwise today, in the first month that still takes entries.
fn correction_date(
    inner: &AppStateInner,
    site_id: &str,
    opening_date: NaiveDate,
    now: DateTime<Utc>,
) -> NaiveDate {
    let closed = |date: NaiveDate| {
        let key = BillingPeriod::of_date(date).key();
        inner.dues_periods.iter().any(|period| {
            crate::auth::same_id(&period.site_id, site_id)
                && matches!(
                    period.status,
                    DuesPeriodStatus::Closed | DuesPeriodStatus::Locked
                )
                && BillingPeriod::parse(&period.period_name).is_ok_and(|p| p.key() == key)
        })
    };
    let year_locked = inner.fiscal_years.iter().any(|year| {
        crate::auth::same_id(&year.site_id, site_id)
            && (year.start_date..=year.end_date).contains(&opening_date)
            && year.state == FiscalYearState::Locked
    });
    if !closed(opening_date) && !year_locked {
        return opening_date;
    }
    let mut date = site_today_at(inner, site_id, now).max(opening_date);
    while closed(date) {
        let next = NaiveDate::from_ymd_opt(date.year(), date.month(), 1)
            .and_then(|first| first.checked_add_months(chrono::Months::new(1)));
        match next {
            Some(next) => date = next,
            None => break,
        }
    }
    date
}

/// The figure the correction replaces, and everything it needs to replace it.
fn plan(
    opening: &SiteOpening,
    request: &CorrectOpeningRequest,
    effective_date: NaiveDate,
    actor: &str,
) -> FinanceResult<OpeningCorrection> {
    let reason = request.reason.trim().to_string();
    if !(5..=500).contains(&reason.chars().count()) {
        return Err(invalid("The reason needs 5 to 500 characters"));
    }
    let checked = |amount: Decimal| check_amount(amount).map_err(|e| invalid(e.to_string()));
    checked(request.amount)?;
    checked(request.late_fee)?;
    let mut correction = OpeningCorrection {
        id: 0,
        target: request.target,
        unit_id: None,
        debtor_type: None,
        liable_person_id: None,
        period_key: None,
        due_date: None,
        due_id: None,
        old_amount: Decimal::ZERO,
        old_late_fee: Decimal::ZERO,
        new_amount: request.amount,
        new_late_fee: Decimal::ZERO,
        effective_date,
        reason,
        created_by: actor.to_string(),
        created_at: Utc::now(),
    };
    let flat = || {
        request
            .unit_id
            .clone()
            .zip(request.debtor_type)
            .ok_or_else(|| invalid("Choose the flat and the debtor"))
    };
    match request.target {
        OpeningTarget::Debt => {
            correction.new_late_fee = request.late_fee;
            if let Some(due_id) = request.due_id.as_deref() {
                let debts = opening.debts();
                let (principal, fee) = debts
                    .get(due_id)
                    .copied()
                    .ok_or_else(|| not_found("The opening debt was not found"))?;
                let line = opening
                    .lines
                    .iter()
                    .find(|l| l.due_id.as_deref() == Some(due_id));
                let added = opening
                    .corrections
                    .iter()
                    .find(|c| c.due_id.as_deref() == Some(due_id));
                correction.unit_id = line
                    .map(|l| l.unit_id.clone())
                    .or_else(|| added.and_then(|c| c.unit_id.clone()));
                correction.debtor_type = line
                    .map(|l| l.debtor_type)
                    .or_else(|| added.and_then(|c| c.debtor_type));
                correction.liable_person_id = line
                    .and_then(|l| l.liable_person_id)
                    .or_else(|| added.and_then(|c| c.liable_person_id));
                correction.period_key = line
                    .and_then(|l| l.period_key.clone())
                    .or_else(|| added.and_then(|c| c.period_key.clone()));
                correction.due_date = line
                    .and_then(|l| l.due_date)
                    .or_else(|| added.and_then(|c| c.due_date));
                // A debt corrected to nothing is removed, so there is no line to check.
                if !(request.amount + request.late_fee).is_zero() {
                    let (Some(month), Some(due_date)) =
                        (correction.period_key.as_deref(), correction.due_date)
                    else {
                        return Err(invalid("A debt needs its original month and due date"));
                    };
                    let month = BillingPeriod::parse(month)
                        .map_err(|_| invalid(format!("Invalid month '{month}'")))?;
                    check_debt(
                        opening.opening_date,
                        month.first_day(),
                        due_date,
                        request.amount,
                        request.late_fee,
                    )
                    .map_err(|e| invalid(e.to_string()))?;
                }
                correction.due_id = Some(due_id.to_string());
                correction.old_amount = principal;
                correction.old_late_fee = fee;
            } else {
                let (unit, debtor) = flat()?;
                let (Some(month), Some(due_date)) =
                    (request.period_key.as_deref(), request.due_date)
                else {
                    return Err(invalid("A debt needs its original month and due date"));
                };
                let month = BillingPeriod::parse(month)
                    .map_err(|_| invalid(format!("Invalid month '{month}'")))?;
                check_debt(
                    opening.opening_date,
                    month.first_day(),
                    due_date,
                    request.amount,
                    request.late_fee,
                )
                .map_err(|e| invalid(e.to_string()))?;
                if opening
                    .credits()
                    .get(&(unit.as_str(), debtor))
                    .is_some_and(|credit| *credit > Decimal::ZERO)
                {
                    return Err(invalid(
                        "A flat and debtor cannot have both a debt and a credit",
                    ));
                }
                correction.unit_id = Some(unit);
                correction.debtor_type = Some(debtor);
                correction.liable_person_id = request.liable_person_id;
                correction.period_key = Some(month.key());
                correction.due_date = Some(due_date);
            }
        }
        OpeningTarget::Credit => {
            let (unit, debtor) = flat()?;
            correction.old_amount = opening
                .credits()
                .get(&(unit.as_str(), debtor))
                .copied()
                .unwrap_or_default();
            let debts = opening.debts();
            let open = |due: Option<&str>| {
                due.and_then(|due| debts.get(due))
                    .is_some_and(|(p, f)| !(p + f).is_zero())
            };
            let owes = opening.lines.iter().any(|l| {
                l.kind == OpeningLineKind::Debt
                    && l.unit_id == unit
                    && l.debtor_type == debtor
                    && open(l.due_id.as_deref())
            }) || opening.corrections.iter().any(|c| {
                c.target == OpeningTarget::Debt
                    && c.unit_id.as_deref() == Some(unit.as_str())
                    && c.debtor_type == Some(debtor)
                    && open(c.due_id.as_deref())
            });
            if owes && !request.amount.is_zero() {
                return Err(invalid(
                    "A flat and debtor cannot have both a debt and a credit",
                ));
            }
            correction.liable_person_id = request
                .liable_person_id
                .or_else(|| opening.credit_holder(&unit, debtor));
            correction.unit_id = Some(unit);
            correction.debtor_type = Some(debtor);
        }
        target => {
            correction.old_amount = opening.money(target);
            let figure = |wanted: OpeningTarget| {
                if wanted == target {
                    request.amount
                } else {
                    opening.money(wanted)
                }
            };
            check_money(OpeningMoney {
                cash: figure(OpeningTarget::Cash),
                bank: figure(OpeningTarget::Bank),
                reserve: figure(OpeningTarget::Reserve),
                vendor_payables: figure(OpeningTarget::VendorPayables),
            })
            .map_err(|e| invalid(e.to_string()))?;
        }
    }
    if correction.old_amount == correction.new_amount
        && correction.old_late_fee == correction.new_late_fee
    {
        return Err(invalid("The correction changes nothing"));
    }
    Ok(correction)
}

/// Applies a correction without a database, checking what the database would.
fn correct_in_memory(
    inner: &AppStateInner,
    opening_date: NaiveDate,
    current_due: Option<DuesLiability>,
    mut correction: OpeningCorrection,
) -> FinanceResult<StoredCorrection> {
    correction.id = max_correction_id(inner) + 1;
    let mut due = None;
    match (correction.target, correction.due_id.is_some()) {
        (OpeningTarget::Debt, true) => {
            let current = current_due.ok_or_else(|| not_found("The debt was not found"))?;
            if current.status == DebtStatus::Cancelled {
                return Err(conflict(repo::DEBT_ALREADY_REMOVED));
            }
            due = Some(corrected_liability(current, &correction)?);
        }
        (OpeningTarget::Debt, false) => {
            let next = inner
                .dues
                .iter()
                .filter_map(|due| crate::domain::parse_id_to_i64(&due.id))
                .max()
                .unwrap_or(0)
                + 1;
            correction.due_id = Some(next.to_string());
            if correction.liable_person_id.is_none() {
                correction.liable_person_id = correction
                    .unit_id
                    .as_deref()
                    .zip(correction.debtor_type)
                    .and_then(|(unit, debtor)| current_person(inner, unit, debtor));
            }
            due = Some(crate::db::opening_balance_repository::opening_liability(
                next.to_string(),
                &debt_line(&correction)?,
                opening_date,
            ));
        }
        (OpeningTarget::Credit, _) => {
            let delta = correction.new_amount - correction.old_amount;
            let held = correction
                .unit_id
                .as_deref()
                .zip(correction.debtor_type)
                .map_or(Decimal::ZERO, |(unit, debtor)| {
                    inner.advance_of(unit, debtor.as_str())
                });
            if held + delta < Decimal::ZERO {
                return Err(conflict(
                    crate::db::opening_balance_repository::CREDIT_ALREADY_USED,
                ));
            }
        }
        _ => {}
    }
    Ok(StoredCorrection {
        correction,
        due,
        owners: Vec::new(),
    })
}

/// The flat's current owner or tenant, as `liable_person` resolves it in SQL.
fn current_person(inner: &AppStateInner, unit_id: &str, debtor: DebtorType) -> Option<i64> {
    let unit = inner.units.iter().find(|unit| unit.id == unit_id)?;
    let user = match debtor {
        DebtorType::Tenant => unit.tenant_user_id.as_deref(),
        DebtorType::Owner => unit.owner_user_id.as_deref(),
    }?;
    inner
        .users
        .iter()
        .find(|u| crate::auth::same_id(&u.id, user))
        .and_then(|u| u.person_id)
}

fn max_correction_id(inner: &AppStateInner) -> i64 {
    inner
        .openings
        .iter()
        .flat_map(|o| o.corrections.iter())
        .map(|c| c.id)
        .max()
        .unwrap_or(0)
}

fn apply(inner: &mut AppStateInner, site_id: &str, stored: StoredCorrection) {
    let StoredCorrection {
        correction,
        due,
        owners,
    } = stored;
    if let Some(due) = due {
        if !owners.is_empty() {
            inner.joint_liability_owners.insert(due.id.clone(), owners);
        }
        match inner.dues.iter_mut().find(|d| d.id == due.id) {
            Some(existing) => *existing = due,
            None => inner.dues.push(due),
        }
    }
    if let (OpeningTarget::Credit, Some(unit), Some(debtor)) = (
        correction.target,
        correction.unit_id.as_deref(),
        correction.debtor_type,
    ) {
        inner.adjust_advance(
            unit,
            debtor.as_str(),
            correction.new_amount - correction.old_amount,
        );
    }
    tracing::info!(
        site_id,
        correction_id = correction.id,
        target = correction.target.as_str(),
        effective_date = %correction.effective_date,
        "Opening balance corrected"
    );
    if let Some(opening) = inner
        .openings
        .iter_mut()
        .find(|o| crate::auth::same_id(&o.site_id, site_id))
    {
        opening.corrections.push(correction);
    }
}

/// OB-12: replaces one confirmed figure, with a reason.
pub async fn correct(
    state: &AppState,
    caller: &Caller,
    mut request: CorrectOpeningRequest,
) -> FinanceResult<OpeningBalanceView> {
    // No payment may change the debt between reading it and mirroring the result.
    let _ledger_write = state.ledger_write_lock.lock().await;
    let (effective_date, current_due, opening) = {
        let inner = state.inner.read().await;
        let opening = confirmed_opening(&inner, &caller.site_id)
            .ok_or_else(|| conflict("Confirm the opening balances first"))?
            .clone();
        if let Some(unit_id) = request.unit_id.take() {
            let unit = inner
                .units
                .iter()
                .find(|u| {
                    crate::auth::same_id(&u.id, &unit_id)
                        && crate::auth::same_id(&u.site_id, &caller.site_id)
                })
                .ok_or_else(|| not_found(format!("Unit {unit_id} not found")))?;
            request.unit_id = Some(unit.id.clone());
        }
        let current_due = request
            .due_id
            .as_deref()
            .filter(|id| opening_due_ids(&inner, &caller.site_id).contains(*id))
            .and_then(|id| inner.dues.iter().find(|d| d.id == id))
            .cloned();
        (
            correction_date(&inner, &caller.site_id, opening.opening_date, state.now()),
            current_due,
            opening,
        )
    };
    let actor = caller.actor();
    let stored = repo::correct(
        state.db_pool(),
        &caller.site_id,
        current_due.clone(),
        |locked| plan(locked, &request, effective_date, &actor),
    )
    .await?;
    let mut inner = state.inner.write().await;
    let stored = match stored {
        Some(stored) => stored,
        None => {
            let planned = plan(
                confirmed_opening(&inner, &caller.site_id).unwrap_or(&opening),
                &request,
                effective_date,
                &actor,
            )?;
            correct_in_memory(&inner, opening.opening_date, current_due, planned)?
        }
    };
    apply(&mut inner, &caller.site_id, stored);
    Ok(view(&inner, &caller.site_id))
}
