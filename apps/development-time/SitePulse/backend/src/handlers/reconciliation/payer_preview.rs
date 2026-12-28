use super::*;
use serde::Serialize;

#[derive(Debug, Clone, Deserialize)]
pub struct PayerPreviewLine {
    pub match_id: String,
    pub unit_id: String,
    #[serde(default)]
    pub sender_name: Option<String>,
    #[serde(default)]
    pub value_date: Option<chrono::NaiveDate>,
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
}

#[derive(Debug, Clone, Serialize)]
pub struct PayerPreview {
    pub items: Vec<PayerPreviewItem>,
}

/// Whose debt posting each statement line would settle, by the same rule the
/// confirmation applies, so the import preview can announce it (#1774). Lines
/// for a unit outside the site are left out.
pub async fn preview_statement_payers(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Json(mut request): Json<PayerPreviewRequest>,
) -> Result<Json<PayerPreview>, (StatusCode, String)> {
    scope.pin(&mut request.site_id)?;
    let mut inner = state.inner.read().await.clone();
    let default_date =
        crate::services::finance_common::site_today_at(&inner, &request.site_id, state.clock.now());
    let dates: std::collections::BTreeSet<_> = request
        .lines
        .iter()
        .map(|line| line.value_date.unwrap_or(default_date))
        .collect();
    let service = crate::services::PaymentTrackingService::new(state.clone());
    let mut items = Vec::new();
    for date in dates {
        let (_, dues) = service
            .accrued_open_dues(&request.site_id, date)
            .await
            .map_err(|_| {
                (
                    StatusCode::SERVICE_UNAVAILABLE,
                    "Unable to load statement liabilities".to_string(),
                )
            })?;
        // Resolve against the site-scoped liabilities accrued on the same
        // arrival date used by posting. Release each snapshot before the next.
        inner.dues = dues;
        for (index, line) in request
            .lines
            .iter()
            .enumerate()
            .filter(|(_, line)| line.value_date.unwrap_or(default_date) == date)
        {
            if let Some(item) = preview_line(&inner, &request.site_id, line) {
                items.push((index, item));
            }
        }
    }
    items.sort_by_key(|(index, _)| *index);
    Ok(Json(PayerPreview {
        items: items.into_iter().map(|(_, item)| item).collect(),
    }))
}

fn preview_line(
    inner: &crate::state::AppStateInner,
    site_id: &str,
    line: &PayerPreviewLine,
) -> Option<PayerPreviewItem> {
    let unit = inner
        .units
        .iter()
        .find(|u| u.id == line.unit_id && crate::auth::same_id(&u.site_id, site_id))?;
    let (payer_role, _, person) =
        statement_payer(inner, unit, line.sender_name.as_deref(), None).ok()?;
    let payable_debt = payable_amount(inner, unit, payer_role, person);
    let assignment_debts = [DebtorType::Owner, DebtorType::Tenant]
        .into_iter()
        .filter_map(|role| {
            let (_, _, person) = statement_payer(
                inner,
                unit,
                line.sender_name.as_deref(),
                Some(&crate::models::DebtorAssignment::Role(role)),
            )
            .ok()?;
            Some((
                role.as_str().to_string(),
                payable_amount(inner, unit, role, person),
            ))
        })
        .collect();
    Some(PayerPreviewItem {
        match_id: line.match_id.clone(),
        payer_role,
        has_payable_debt: payable_debt > rust_decimal::Decimal::ZERO,
        payable_debt,
        assignment_debts,
    })
}

fn payable_amount(
    inner: &crate::state::AppStateInner,
    unit: &crate::models::IndependentUnit,
    role: DebtorType,
    person: Option<i64>,
) -> rust_decimal::Decimal {
    use crate::services::dues_ledger;
    let candidates = dues_ledger::open_dues_for(
        &inner.dues,
        |id| crate::auth::same_id(id, &unit.id),
        role.as_str(),
    );
    dues_ledger::filter_candidates_by_payer(&inner.dues, &candidates, &[], person)
        .into_iter()
        .map(|index| dues_ledger::outstanding(&inner.dues[index]))
        .sum()
}
