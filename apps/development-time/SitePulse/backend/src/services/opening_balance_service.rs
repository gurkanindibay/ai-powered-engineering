//! Entry and confirmation of a site's opening balances (SPEC-010, #1739).

use std::collections::HashSet;

use chrono::Utc;
use rust_decimal::Decimal;

use crate::db::opening_balance_repository::{self as repo, ConfirmedOpening};
use crate::domain::billing_period::BillingPeriod;
use crate::models::*;
use crate::services::finance_common::*;
use crate::state::{AppState, AppStateInner};
use sitepulse_domain::domain::opening_balance::{
    check_amount, check_debt, check_money, check_opening_date, first_fiscal_year, OpeningMoney,
};

/// OB-3: refuses a billing month before the confirmed opening date.
pub fn refuse_month_before_opening(
    inner: &AppStateInner,
    site_id: &str,
    month: BillingPeriod,
) -> FinanceResult<()> {
    match confirmed_opening(inner, site_id) {
        Some(opening) if month.first_day() < opening.opening_date => Err(conflict(format!(
            "The site starts on {}; no earlier month can be billed",
            opening.opening_date
        ))),
        _ => Ok(()),
    }
}

pub fn opening_of<'a>(inner: &'a AppStateInner, site_id: &str) -> Option<&'a SiteOpening> {
    inner
        .openings
        .iter()
        .find(|opening| crate::auth::same_id(&opening.site_id, site_id))
}

/// Liability ids created by a confirmed opening debt, entered or added later (OB-7).
pub fn opening_due_ids<'a>(inner: &'a AppStateInner, site_id: &str) -> HashSet<&'a str> {
    confirmed_opening(inner, site_id)
        .into_iter()
        .flat_map(|opening| opening.debts().into_keys())
        .collect()
}

pub fn confirmed_opening<'a>(inner: &'a AppStateInner, site_id: &str) -> Option<&'a SiteOpening> {
    opening_of(inner, site_id).filter(|opening| opening.status == OpeningStatus::Confirmed)
}

pub(crate) fn view(inner: &AppStateInner, site_id: &str) -> OpeningBalanceView {
    // A confirmed opening is shown as its corrections left it.
    let mut opening = opening_of(inner, site_id).map(SiteOpening::current);
    for correction in opening.iter_mut().flat_map(|o| o.corrections.iter_mut()) {
        // The history names the person, not the stored actor string.
        correction.created_by =
            crate::services::finance_common::actor_display_name(inner, &correction.created_by);
    }
    let start_month = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, site_id))
        .map(|site| site.fiscal_year_start_month);
    let first_year = opening
        .as_ref()
        .zip(start_month)
        .and_then(|(o, month)| first_fiscal_year(o.opening_date, month))
        .map(|year| OpeningFiscalYear {
            year: year.year,
            start_date: year.start,
            end_date: year.end,
        });
    let total = |kind: OpeningLineKind| -> Decimal {
        opening
            .iter()
            .flat_map(|o| o.lines.iter())
            .filter(|line| line.kind == kind)
            .map(|line| line.principal + line.late_fee)
            .sum()
    };
    let mut units: Vec<OpeningUnit> = site_units(inner, site_id)
        .map(|unit| OpeningUnit {
            unit_id: unit.id.clone(),
            block: inner.block_label(&unit.block_id),
            unit_number: unit.unit_number,
            has_tenant: unit.tenant_user_id.is_some(),
        })
        .collect();
    units.sort_by(|a, b| (&a.block, a.unit_number).cmp(&(&b.block, b.unit_number)));
    OpeningBalanceView {
        fiscal_year_start_month: start_month.map_or_else(
            || u32::from(crate::models::default_fiscal_year_start_month()),
            u32::from,
        ),
        units,
        total_debts: total(OpeningLineKind::Debt),
        total_credits: total(OpeningLineKind::Credit),
        first_year,
        opening,
    }
}

/// Checks OB-1, OB-4, OB-6 and OB-8 and returns the lines in their stored form.
fn checked_lines(
    inner: &AppStateInner,
    site_id: &str,
    request: &SaveOpeningRequest,
) -> FinanceResult<Vec<OpeningLine>> {
    let date = request.opening_date;
    let mut debts = HashSet::new();
    let mut credits = HashSet::new();
    let mut lines = Vec::with_capacity(request.lines.len());
    for (index, line) in request.lines.iter().enumerate() {
        let row = index + 1;
        let refused = |error: &dyn std::fmt::Display| invalid(format!("Line {row}: {error}"));
        let unit = inner
            .units
            .iter()
            .find(|unit| {
                crate::auth::same_id(&unit.id, &line.unit_id)
                    && crate::auth::same_id(&unit.site_id, site_id)
            })
            .ok_or_else(|| not_found(format!("Line {row}: unit {} not found", line.unit_id)))?;
        let mut line = line.clone();
        line.unit_id = unit.id.clone();
        line.due_id = None;
        line.note = line
            .note
            .map(|note| note.trim().to_string())
            .filter(|note| !note.is_empty());
        if line
            .note
            .as_ref()
            .is_some_and(|note| note.chars().count() > 500)
        {
            return Err(refused(&"the note is longer than 500 characters"));
        }
        let key = (line.unit_id.clone(), line.debtor_type);
        match line.kind {
            OpeningLineKind::Debt => {
                let (Some(month), Some(due_date)) = (line.period_key.as_deref(), line.due_date)
                else {
                    return Err(refused(&"a debt needs its original month and due date"));
                };
                let month = BillingPeriod::parse(month)
                    .map_err(|_| refused(&format!("invalid month '{month}'")))?;
                check_debt(
                    date,
                    month.first_day(),
                    due_date,
                    line.principal,
                    line.late_fee,
                )
                .map_err(|e| refused(&e))?;
                line.period_key = Some(month.key());
                debts.insert(key);
            }
            OpeningLineKind::Credit => {
                check_amount(line.principal).map_err(|e| refused(&e))?;
                if line.principal <= Decimal::ZERO || !line.late_fee.is_zero() {
                    return Err(refused(&"a credit needs an amount and has no late fee"));
                }
                line.period_key = None;
                line.due_date = None;
                credits.insert(key);
            }
        }
        lines.push(line);
    }
    if debts.intersection(&credits).next().is_some() {
        return Err(invalid(
            "A flat and debtor cannot have both a debt and a credit",
        ));
    }
    Ok(lines)
}

pub struct OpeningBalanceService {
    state: AppState,
}

impl OpeningBalanceService {
    pub fn new(state: &AppState) -> Self {
        Self {
            state: state.clone(),
        }
    }

    pub async fn get(&self, site_id: &str) -> OpeningBalanceView {
        view(&*self.state.inner.read().await, site_id)
    }

    /// Saves the draft, replacing the previous one. A draft affects nothing.
    pub async fn save_draft(
        &self,
        caller: &Caller,
        request: SaveOpeningRequest,
    ) -> FinanceResult<OpeningBalanceView> {
        let draft = {
            let inner = self.state.inner.read().await;
            if confirmed_opening(&inner, &caller.site_id).is_some() {
                return Err(conflict("Opening balances are already confirmed"));
            }
            check_opening_date(request.opening_date, site_today(&inner, &caller.site_id))
                .map_err(|e| invalid(e.to_string()))?;
            check_money(OpeningMoney {
                cash: request.cash,
                bank: request.bank,
                reserve: request.reserve,
                vendor_payables: request.vendor_payables,
            })
            .map_err(|e| invalid(e.to_string()))?;
            SiteOpening {
                site_id: caller.site_id.clone(),
                opening_date: request.opening_date,
                status: OpeningStatus::Draft,
                cash: request.cash,
                bank: request.bank,
                reserve: request.reserve,
                vendor_payables: request.vendor_payables,
                lines: checked_lines(&inner, &caller.site_id, &request)?,
                confirmed_by: None,
                confirmed_at: None,
                corrections: Vec::new(),
            }
        };
        repo::save_draft(self.state.db_pool(), &draft).await?;
        let mut inner = self.state.inner.write().await;
        if confirmed_opening(&inner, &caller.site_id).is_some() {
            return Err(conflict("Opening balances are already confirmed"));
        }
        inner
            .openings
            .retain(|o| !crate::auth::same_id(&o.site_id, &caller.site_id));
        inner.openings.push(draft);
        Ok(view(&inner, &caller.site_id))
    }

    /// OB-10: posts everything together or nothing.
    pub async fn confirm(&self, caller: &Caller) -> FinanceResult<OpeningBalanceView> {
        {
            let inner = self.state.inner.read().await;
            let draft = opening_of(&inner, &caller.site_id)
                .ok_or_else(|| not_found("Save the opening balances first"))?;
            // The month may have moved on since the draft was saved.
            check_opening_date(draft.opening_date, site_today(&inner, &caller.site_id))
                .map_err(|e| invalid(e.to_string()))?;
        }
        let stored = repo::confirm(self.state.db_pool(), &caller.site_id, &caller.actor()).await?;
        let mut inner = self.state.inner.write().await;
        let confirmed = match stored {
            Some(confirmed) => confirmed,
            None => confirm_in_memory(&inner, caller)?,
        };
        apply(&mut inner, &caller.site_id, confirmed);
        Ok(view(&inner, &caller.site_id))
    }
}

fn confirm_in_memory(inner: &AppStateInner, caller: &Caller) -> FinanceResult<ConfirmedOpening> {
    let site_id = caller.site_id.as_str();
    let mut opening = opening_of(inner, site_id)
        .cloned()
        .ok_or_else(|| not_found("Save the opening balances first"))?;
    if opening.status == OpeningStatus::Confirmed {
        return Err(conflict("Opening balances are already confirmed"));
    }
    let billed = site_dues(inner, site_id).any(|due| due.status != DebtStatus::Cancelled)
        || inner
            .dues_periods
            .iter()
            .any(|period| crate::auth::same_id(&period.site_id, site_id))
        || inner
            .fiscal_years
            .iter()
            .any(|year| crate::auth::same_id(&year.site_id, site_id));
    if billed {
        return Err(conflict(crate::db::OPENING_AFTER_BILLING));
    }
    let start_month = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, site_id))
        .map(|site| site.fiscal_year_start_month)
        .ok_or_else(|| not_found("Site was not found"))?;
    let date = opening.opening_date;
    let first_year = first_fiscal_year(date, start_month)
        .ok_or_else(|| invalid("The opening date gives no fiscal year"))?;
    let mut next_id = inner
        .dues
        .iter()
        .filter_map(|due| crate::domain::parse_id_to_i64(&due.id))
        .max()
        .unwrap_or(0);
    let mut dues = Vec::new();
    for line in &mut opening.lines {
        if line.kind == OpeningLineKind::Debt {
            next_id += 1;
            line.due_id = Some(next_id.to_string());
            dues.push((
                repo::opening_liability(next_id.to_string(), line, date),
                Vec::new(),
            ));
        }
    }
    opening.status = OpeningStatus::Confirmed;
    opening.confirmed_by = Some(caller.actor());
    opening.confirmed_at = Some(Utc::now());
    let natural = sitepulse_domain::domain::FiscalYear::new(first_year.year, start_month);
    Ok(ConfirmedOpening {
        opening,
        dues,
        fiscal_year_id: format!("{}:{}", site_id, first_year.year),
        effective_on: (natural.map(|year| year.start) != Some(date)).then_some(date),
    })
}

fn apply(inner: &mut AppStateInner, site_id: &str, confirmed: ConfirmedOpening) {
    let ConfirmedOpening {
        opening,
        dues,
        fiscal_year_id,
        effective_on,
    } = confirmed;
    let mut start_month = None;
    if let Some(site) = inner
        .sites
        .iter_mut()
        .find(|site| crate::auth::same_id(&site.id, site_id))
    {
        site.fiscal_year_start_effective_on = effective_on;
        start_month = Some(site.fiscal_year_start_month);
    }
    if let Some(year) = start_month.and_then(|month| first_fiscal_year(opening.opening_date, month))
    {
        inner.fiscal_years.push(FiscalYearRecord {
            id: fiscal_year_id,
            site_id: opening.site_id.clone(),
            year: year.year,
            start_month: year.start_month,
            start_date: year.start,
            end_date: year.end,
            state: crate::domain::fiscal_year::FiscalYearState::Open,
            snapshot_voided: false,
            audit_signature_voided: false,
            rejection_flag: false,
        });
    }
    for (due, owners) in dues {
        if !owners.is_empty() {
            inner.joint_liability_owners.insert(due.id.clone(), owners);
        }
        inner.dues.push(due);
    }
    for line in &opening.lines {
        if line.kind == OpeningLineKind::Credit {
            inner.adjust_advance(&line.unit_id, line.debtor_type.as_str(), line.principal);
        }
    }
    tracing::info!(
        site_id,
        opening_date = %opening.opening_date,
        lines = opening.lines.len(),
        "Opening balances confirmed"
    );
    inner
        .openings
        .retain(|o| !crate::auth::same_id(&o.site_id, site_id));
    inner.openings.push(opening);
}
