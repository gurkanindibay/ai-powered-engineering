use super::*;
use serde::Serialize;

fn default_included_in_batch() -> bool {
    true
}

#[derive(Debug, Clone, Deserialize)]
pub struct PayerPreviewLine {
    pub match_id: String,
    pub unit_id: String,
    #[serde(default)]
    pub sender_name: Option<String>,
    #[serde(default)]
    pub value_date: Option<chrono::NaiveDate>,
    #[serde(default)]
    pub amount: Option<rust_decimal::Decimal>,
    #[serde(default)]
    pub description: Option<String>,
    #[serde(default)]
    pub assigned_debtor_role: Option<DebtorType>,
    #[serde(default = "default_included_in_batch")]
    pub included_in_batch: bool,
    #[serde(default)]
    pub settles_owner_capital_dues: bool,
}

impl Default for PayerPreviewLine {
    fn default() -> Self {
        Self {
            match_id: String::new(),
            unit_id: String::new(),
            sender_name: None,
            value_date: None,
            amount: None,
            description: None,
            assigned_debtor_role: None,
            included_in_batch: true,
            settles_owner_capital_dues: false,
        }
    }
}

#[derive(Debug, Clone, Deserialize)]
pub struct PayerPreviewRequest {
    #[serde(default)]
    pub site_id: String,
    pub lines: Vec<PayerPreviewLine>,
}

#[derive(Debug, Clone, Serialize)]
pub struct PayerPreviewItem {
    pub match_id: String,
    pub payer_role: DebtorType,
    pub has_payable_debt: bool,
    pub payable_debt: rust_decimal::Decimal,
    pub assignment_debts: std::collections::BTreeMap<String, rust_decimal::Decimal>,
    #[serde(default)]
    pub debtors: Vec<crate::models::DebtQuoteItem>,
}

#[derive(Debug, Clone, Serialize)]
pub struct PayerPreview {
    pub items: Vec<PayerPreviewItem>,
}

/// Whose debt posting each statement line would settle, by the same rule the
/// confirmation applies, so the import preview can announce it (#1774). Lines
/// for a unit outside the site are left out.
///
/// When `amount` is provided on lines in the batch, lines marked
/// `included_in_batch` are simulated sequentially in batch order so later lines
/// see the exact remaining principal and KMK 20 late-fee cutoff left by earlier
/// lines.
pub async fn preview_statement_payers(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Json(mut request): Json<PayerPreviewRequest>,
) -> Result<Json<PayerPreview>, (StatusCode, String)> {
    scope.pin(&mut request.site_id)?;
    let (lines_with_dates, default_date): (
        Vec<(usize, &PayerPreviewLine, chrono::NaiveDate)>,
        chrono::NaiveDate,
    ) = {
        let inner = state.inner.read().await;
        let default_date = crate::services::finance_common::site_today_at(
            &inner,
            &request.site_id,
            state.clock.now(),
        );
        let lines = request
            .lines
            .iter()
            .enumerate()
            .map(|(index, line)| {
                let date = crate::services::finance_common::payment_arrival_date(
                    &inner,
                    &request.site_id,
                    line.value_date.unwrap_or(default_date),
                );
                (index, line, date)
            })
            .collect();
        (lines, default_date)
    };

    if lines_with_dates.is_empty() {
        return Ok(Json(PayerPreview { items: Vec::new() }));
    }

    let simulate_batch = request
        .lines
        .iter()
        .any(|line| line.included_in_batch && line.amount.is_some());

    if !simulate_batch {
        let mut by_date = std::collections::BTreeMap::<_, Vec<_>>::new();
        for (index, line, date) in &lines_with_dates {
            by_date.entry(*date).or_default().push((*index, *line));
        }
        let mut items = Vec::new();
        if let Some((&earliest, _)) = by_date.first_key_value() {
            let service = crate::services::PaymentTrackingService::new(state.clone());
            let snapshot = service
                .open_dues_snapshot(&request.site_id, earliest)
                .await
                .map_err(|_| {
                    (
                        StatusCode::SERVICE_UNAVAILABLE,
                        "Unable to load statement liabilities".to_string(),
                    )
                })?;
            // No state lock is held while loading from the store.
            let inner = state.inner.read().await;
            for (date, lines) in by_date {
                let dues = snapshot.accrue(date);
                for (index, line) in lines {
                    if let Some(item) = preview_line(&inner, &dues, &request.site_id, line) {
                        items.push((index, item));
                    }
                }
            }
        }
        items.sort_by_key(|(index, _)| *index);
        return Ok(Json(PayerPreview {
            items: items.into_iter().map(|(_, item)| item).collect(),
        }));
    }

    let earliest = lines_with_dates
        .iter()
        .map(|(_, _, date)| *date)
        .min()
        .unwrap_or(default_date);
    let has_out_of_order = lines_with_dates
        .windows(2)
        .any(|pair| pair[1].2 < pair[0].2);
    let service = crate::services::PaymentTrackingService::new(state.clone());
    let snapshot = service
        .open_dues_snapshot_with_history(&request.site_id, earliest, has_out_of_order)
        .await
        .map_err(|_| {
            (
                StatusCode::SERVICE_UNAVAILABLE,
                "Unable to load statement liabilities".to_string(),
            )
        })?;
    let mut sim_dues = snapshot.dues;
    let mut sim_histories = snapshot.histories;
    let openings = snapshot.openings;

    let inner = state.inner.read().await;
    let mut items = Vec::with_capacity(lines_with_dates.len());
    for (_, line, arrival_date) in lines_with_dates {
        let Some(unit) = inner
            .units
            .iter()
            .find(|u| u.id == line.unit_id && crate::auth::same_id(&u.site_id, &request.site_id))
        else {
            continue;
        };
        let unit_indices: Vec<usize> = sim_dues
            .iter()
            .enumerate()
            .filter_map(|(idx, due)| crate::auth::same_id(&due.unit_id, &unit.id).then_some(idx))
            .collect();
        let mut unit_dues: Vec<crate::models::DuesLiability> = unit_indices
            .iter()
            .map(|&idx| sim_dues[idx].clone())
            .collect();
        let rewinds =
            crate::services::payment_tracking_service::debt_quote::prepare_unit_dues_for_date(
                &mut unit_dues,
                &sim_histories,
                &openings,
                arrival_date,
            );
        let Some(item) = preview_line(&inner, &unit_dues, &request.site_id, line) else {
            continue;
        };
        items.push(item);

        if line.included_in_batch {
            if let Some(amount) = line.amount {
                if amount > rust_decimal::Decimal::ZERO && amount.scale() <= 2 {
                    let assignment = line
                        .assigned_debtor_role
                        .map(crate::models::DebtorAssignment::Role);
                    if let Ok((sim_role, _, sim_person)) = statement_payer(
                        &inner,
                        &unit_dues,
                        unit,
                        line.sender_name.as_deref(),
                        assignment.as_ref(),
                    ) {
                        let on_behalf_of_owner =
                            sim_role == DebtorType::Tenant && line.settles_owner_capital_dues;
                        let settling_role = if on_behalf_of_owner {
                            DebtorType::Owner
                        } else {
                            sim_role
                        };
                        crate::services::payment_tracking_service::debt_quote::simulate_statement_line_settlement(
                            &mut unit_dues,
                            &mut sim_histories,
                            &openings,
                            rewinds,
                            arrival_date,
                            settling_role,
                            if on_behalf_of_owner { None } else { sim_person },
                            on_behalf_of_owner,
                            line.description.as_deref(),
                            amount,
                        );
                        for (pos, &idx) in unit_indices.iter().enumerate() {
                            sim_dues[idx] = unit_dues[pos].clone();
                        }
                    }
                }
            }
        }
    }
    Ok(Json(PayerPreview { items }))
}

fn preview_line(
    inner: &crate::state::AppStateInner,
    dues: &[crate::models::DuesLiability],
    site_id: &str,
    line: &PayerPreviewLine,
) -> Option<PayerPreviewItem> {
    let unit = inner
        .units
        .iter()
        .find(|u| u.id == line.unit_id && crate::auth::same_id(&u.site_id, site_id))?;
    let (payer_role, _, person) =
        statement_payer(inner, dues, unit, line.sender_name.as_deref(), None).ok()?;
    let transfer_designation = line
        .description
        .as_deref()
        .and_then(crate::services::dues_ledger::transfer_period_designation);
    let capital_only = payer_role == DebtorType::Tenant && line.settles_owner_capital_dues;
    let payable_debt = if capital_only {
        payable_amount(
            dues,
            unit,
            DebtorType::Owner,
            None,
            transfer_designation.as_ref(),
            true,
        )
    } else {
        payable_amount(
            dues,
            unit,
            payer_role,
            person,
            transfer_designation.as_ref(),
            false,
        )
    };
    let assignment_debts = [DebtorType::Owner, DebtorType::Tenant]
        .into_iter()
        .filter_map(|role| {
            let (_, _, person) = statement_payer(
                inner,
                dues,
                unit,
                line.sender_name.as_deref(),
                Some(&crate::models::DebtorAssignment::Role(role)),
            )
            .ok()?;
            Some((
                role.as_str().to_string(),
                payable_amount(
                    dues,
                    unit,
                    role,
                    person,
                    transfer_designation.as_ref(),
                    false,
                ),
            ))
        })
        .collect();
    let debtors = crate::services::payment_tracking_service::debt_quote::unit_debt_quote_items(
        &unit.id, dues,
    );
    Some(PayerPreviewItem {
        match_id: line.match_id.clone(),
        payer_role,
        has_payable_debt: payable_debt > rust_decimal::Decimal::ZERO,
        payable_debt,
        assignment_debts,
        debtors,
    })
}

fn payable_amount(
    dues: &[crate::models::DuesLiability],
    unit: &crate::models::IndependentUnit,
    role: DebtorType,
    person: Option<i64>,
    transfer_designation: Option<&crate::models::PaymentDesignation>,
    capital_only: bool,
) -> rust_decimal::Decimal {
    use crate::services::dues_ledger;
    let mut candidates =
        dues_ledger::open_dues_for(dues, |id| crate::auth::same_id(id, &unit.id), role.as_str());
    if capital_only {
        candidates.retain(|&i| dues[i].expense_type == ExpenseType::CapitalDues);
    } else {
        candidates = dues_ledger::filter_candidates_by_payer(dues, &candidates, &[], person);
    }
    if let Some(des) = transfer_designation {
        let designated = dues_ledger::designated_dues(dues, &candidates, Some(des), None);
        candidates.retain(|index| designated.contains(index));
    }
    candidates
        .into_iter()
        .map(|index| dues_ledger::outstanding(&dues[index]))
        .sum()
}
