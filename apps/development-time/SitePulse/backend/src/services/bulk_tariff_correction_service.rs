//! EC-6 bulk tariff correction for a whole closed billing period.

use rust_decimal::Decimal;

use crate::models::*;
use crate::services::correction_service::CorrectionService;
use crate::services::finance_common::*;
use crate::state::AppState;

/// Requests an EC-6 bulk tariff correction for every non-cancelled operational
/// dues liability in a closed billing period whose amount differs from the
/// target tariff. Creates pending four-eyes `AccrualCorrection` requests
/// (`CORRECTION_CREDIT_NOTE` or `CORRECTION_REISSUE`) without reopening the
/// closed period.
pub async fn request_bulk_tariff_correction(
    state: &AppState,
    caller: &Caller,
    period_id: &str,
    req: BulkTariffCorrectionRequest,
) -> FinanceResult<BulkTariffCorrectionResult> {
    let reason = non_empty(&req.reason, 5, "reason")?;
    if let Some(amount) = req.new_amount {
        money(amount, "new_amount")?;
    }
    let house_type_filter = req
        .house_type
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_ascii_lowercase);

    let (period_key, candidates) = {
        let inner = state.inner.read().await;
        let period = inner
            .dues_periods
            .iter()
            .find(|p| {
                crate::auth::same_id(&p.site_id, &caller.site_id)
                    && (crate::auth::same_id(&p.id, period_id) || p.period_name == period_id)
            })
            .cloned()
            .ok_or_else(|| not_found("Billing period was not found"))?;
        if !matches!(
            period.status,
            DuesPeriodStatus::Closed | DuesPeriodStatus::Locked
        ) {
            return Err(conflict(
                "Bulk tariff correction (EC-6) applies only to closed billing periods",
            ));
        }
        let has_open_period = inner
            .dues_periods
            .iter()
            .any(|p| crate::auth::same_id(&p.site_id, &caller.site_id) && p.status.is_open());
        if !has_open_period {
            return Err(conflict(
                sitepulse_domain::domain::PeriodRefusalCode::Rc3.format_conflict(
                    "An open billing period is required to post bulk tariff corrections",
                ),
            ));
        }
        let items: Vec<(DuesLiability, Decimal)> = inner
            .dues
            .iter()
            .filter(|d| {
                d.period == period.period_name
                    && d.expense_type == ExpenseType::OperationalDues
                    && d.status != DebtStatus::Cancelled
            })
            .filter_map(|d| {
                let unit = inner.units.iter().find(|u| {
                    crate::auth::same_id(&u.site_id, &caller.site_id)
                        && crate::auth::same_id(&u.id, &d.unit_id)
                })?;
                if let Some(ref filter) = house_type_filter {
                    let matches_type = unit
                        .house_type
                        .as_deref()
                        .is_some_and(|ht| ht.trim().to_ascii_lowercase() == *filter);
                    if !matches_type {
                        return None;
                    }
                }
                let target_amount = req.new_amount.or_else(|| {
                    crate::scheduler::tariff_for_with_house_types(unit, &inner.house_types)
                })?;
                if target_amount == d.principal_amount {
                    return None;
                }
                Some((d.clone(), target_amount))
            })
            .collect();
        (period.period_name, items)
    };

    if candidates.is_empty() {
        return Err(conflict(
            "No eligible closed-period dues liabilities differ from the target tariff",
        ));
    }

    let svc = CorrectionService::new(state);
    let mut created = Vec::with_capacity(candidates.len());
    for (due, target_amount) in candidates {
        let req_item = if target_amount < due.principal_amount && due.status != DebtStatus::Paid {
            RequestCorrectionRequest {
                due_id: due.id,
                kind: CORRECTION_CREDIT_NOTE.to_string(),
                amount: Some(due.principal_amount - target_amount),
                due_date: None,
                debtor_type: None,
                replacement_shares: Vec::new(),
                reason: reason.clone(),
            }
        } else {
            RequestCorrectionRequest {
                due_id: due.id,
                kind: CORRECTION_REISSUE.to_string(),
                amount: Some(target_amount),
                due_date: None,
                debtor_type: None,
                replacement_shares: Vec::new(),
                reason: reason.clone(),
            }
        };
        created.push(svc.request(caller, req_item).await?);
    }

    Ok(BulkTariffCorrectionResult {
        period_key,
        created_count: created.len(),
        corrections: created,
    })
}
