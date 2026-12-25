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
    let inner = state.inner.read().await;
    let items = request
        .lines
        .into_iter()
        .filter_map(|line| {
            let unit = inner.units.iter().find(|u| {
                u.id == line.unit_id && crate::auth::same_id(&u.site_id, &request.site_id)
            })?;
            let (payer_role, _) = resolve_payer(&inner, unit, line.sender_name.as_deref());
            Some(PayerPreviewItem {
                match_id: line.match_id,
                payer_role,
            })
        })
        .collect();
    Ok(Json(PayerPreview { items }))
}
