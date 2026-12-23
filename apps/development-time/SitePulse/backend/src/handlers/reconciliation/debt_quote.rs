use super::*;

#[derive(Debug, Clone, Deserialize)]
pub struct DebtQuoteQuery {
    #[serde(default)]
    pub site_id: String,
    /// Bank value date of the statement line.
    pub value_date: chrono::NaiveDate,
}

/// Debt per unit, split into principal and late fee, as a transfer with this
/// value date would find it. Shown before a statement line is posted.
pub async fn get_reconciliation_debt_quote(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Query(mut query): Query<DebtQuoteQuery>,
) -> Result<Json<crate::models::DebtQuote>, (StatusCode, String)> {
    scope.pin(&mut query.site_id)?;
    crate::services::PaymentTrackingService::new(state)
        .debt_quote(&query.site_id, query.value_date)
        .await
        .map(Json)
        .map_err(payment_error_status)
}
