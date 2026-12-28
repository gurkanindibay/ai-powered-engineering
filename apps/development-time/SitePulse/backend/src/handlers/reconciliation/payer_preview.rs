use super::*;
use serde::Serialize;

#[derive(Debug, Clone, Deserialize)]
pub struct PayerPreviewLine {
    pub match_id: String,
    pub unit_id: String,
    #[serde(default)]
    pub sender_name: Option<String>,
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
    let dues = crate::services::reconciliation_store::reconciliation_store(&state)
        .open_dues(&request.site_id)
        .await
        .map_err(|_| {
            (
                StatusCode::SERVICE_UNAVAILABLE,
                "Unable to load statement liabilities".to_string(),
            )
        })?;
    // PostgreSQL is authoritative for open liabilities. Resolve against the same
    // site-scoped snapshot used to check payer eligibility.
    let mut inner = state.inner.read().await.clone();
    inner.dues = dues;
    let items = request
        .lines
        .into_iter()
        .filter_map(|line| {
            let unit = inner.units.iter().find(|u| {
                u.id == line.unit_id && crate::auth::same_id(&u.site_id, &request.site_id)
            })?;
            let (payer_role, _, person) =
                statement_payer(&inner, unit, line.sender_name.as_deref(), None).ok()?;
            let candidates = crate::services::dues_ledger::open_dues_for(
                &inner.dues,
                |id| crate::auth::same_id(id, &unit.id),
                payer_role.as_str(),
            );
            let payable = crate::services::dues_ledger::filter_candidates_by_payer(
                &inner.dues,
                &candidates,
                &[],
                person,
            );
            let has_payable_debt = payable.iter().any(|&index| {
                crate::services::dues_ledger::outstanding(&inner.dues[index])
                    > rust_decimal::Decimal::ZERO
            });
            Some(PayerPreviewItem {
                match_id: line.match_id,
                payer_role,
                has_payable_debt,
            })
        })
        .collect();
    Ok(Json(PayerPreview { items }))
}
