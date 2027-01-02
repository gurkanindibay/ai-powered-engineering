//! EC-6 bulk tariff correction for a whole closed billing period.

use rust_decimal::Decimal;

use crate::models::*;
use crate::services::correction_service::CorrectionService;
use crate::services::finance_common::*;
use crate::state::AppState;

/// Requests an EC-6 bulk tariff correction for every eligible non-cancelled
/// operational dues liability in a closed billing period whose amount differs
/// from the target tariff.
///
/// Pre-validates all candidates before writing anything so a batch never
/// fails mid-loop: `Paid` liabilities and liabilities with an already-pending
/// correction are returned in `skipped` with an explicit reason instead of
/// aborting the batch.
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

    let (period_key, open_due_date, candidates, mut skipped) = {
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

        // Align precheck with apply(): the current open month (of site_today)
        // must not be closed, and an open period must exist.
        let today = site_today_at(&inner, &caller.site_id, state.now());
        let current_month = crate::domain::billing_period::BillingPeriod::of_date(today);
        let current_month_closed = inner.dues_periods.iter().any(|p| {
            crate::auth::same_id(&p.site_id, &caller.site_id)
                && crate::domain::billing_period::BillingPeriod::parse(&p.period_name).ok()
                    == Some(current_month)
                && matches!(
                    p.status,
                    DuesPeriodStatus::Closed | DuesPeriodStatus::Locked
                )
        });
        let open_period = inner
            .dues_periods
            .iter()
            .filter(|p| crate::auth::same_id(&p.site_id, &caller.site_id) && p.status.is_open())
            .max_by_key(|p| p.period_name.clone())
            .cloned()
            .filter(|_| !current_month_closed);
        let Some(open_period) = open_period else {
            return Err(conflict(
                sitepulse_domain::domain::PeriodRefusalCode::Rc3.format_conflict(
                    "An open billing period is required to post bulk tariff corrections",
                ),
            ));
        };
        let open_due_date = open_period.due_date;

        let mut items: Vec<(DuesLiability, Decimal)> = Vec::new();
        let mut skipped_items: Vec<BulkTariffSkippedItem> = Vec::new();

        for due in inner.dues.iter().filter(|d| {
            d.period == period.period_name
                && d.expense_type == ExpenseType::OperationalDues
                && d.status != DebtStatus::Cancelled
        }) {
            let Some(unit) = inner.units.iter().find(|u| {
                crate::auth::same_id(&u.site_id, &caller.site_id)
                    && crate::auth::same_id(&u.id, &due.unit_id)
            }) else {
                continue;
            };
            if let Some(ref filter) = house_type_filter {
                let matches_type = unit
                    .house_type
                    .as_deref()
                    .is_some_and(|ht| ht.trim().to_ascii_lowercase() == *filter);
                if !matches_type {
                    continue;
                }
            }
            let Some(target_amount) = req.new_amount.or_else(|| {
                crate::scheduler::tariff_for_with_house_types(unit, &inner.house_types)
            }) else {
                continue;
            };
            if target_amount == due.principal_amount {
                continue;
            }
            if due.status == DebtStatus::Paid {
                skipped_items.push(BulkTariffSkippedItem {
                    due_id: due.id.clone(),
                    unit_label: label_of(&inner, &due.unit_id),
                    reason: "Borç tamamen ödendi. Tutarı değiştirmek için önce ödemeyi geri alın, ardından ek borç oluşturun.".to_string(),
                });
                continue;
            }
            let has_pending =
                inner.finance.corrections.iter().any(|c| {
                    c.status == REQUEST_PENDING && crate::auth::same_id(&c.due_id, &due.id)
                });
            if has_pending {
                skipped_items.push(BulkTariffSkippedItem {
                    due_id: due.id.clone(),
                    unit_label: label_of(&inner, &due.unit_id),
                    reason: "Bu borç için onay bekleyen bir düzeltme var. Önce bekleyen düzeltmeyi sonuçlandırın.".to_string(),
                });
                continue;
            }
            items.push((due.clone(), target_amount));
        }

        (period.period_name, open_due_date, items, skipped_items)
    };

    if req.dry_run {
        let inner = state.inner.read().await;
        let preview = candidates
            .iter()
            .map(|(due, target)| BulkTariffPreviewItem {
                unit_label: label_of(&inner, &due.unit_id),
                current_amount: due.principal_amount,
                new_amount: *target,
                advance_amount: (due.paid_principal - *target).max(Decimal::ZERO),
            })
            .collect();
        return Ok(BulkTariffCorrectionResult {
            period_key,
            created_count: 0,
            skipped_count: skipped.len(),
            corrections: Vec::new(),
            skipped,
            preview,
        });
    }

    if candidates.is_empty() && skipped.is_empty() {
        return Err(conflict(
            "No eligible closed-period dues liabilities differ from the target tariff",
        ));
    }

    let svc = CorrectionService::new(state);
    let mut created = Vec::with_capacity(candidates.len());
    for (due, target_amount) in candidates {
        let due_id = due.id;
        let unit_id = due.unit_id;
        let req_item = if target_amount < due.principal_amount {
            RequestCorrectionRequest {
                due_id: due_id.clone(),
                kind: CORRECTION_CREDIT_NOTE.to_string(),
                amount: Some(due.principal_amount - target_amount),
                due_date: None,
                debtor_type: None,
                replacement_shares: Vec::new(),
                reason: reason.clone(),
            }
        } else {
            RequestCorrectionRequest {
                due_id: due_id.clone(),
                kind: CORRECTION_REISSUE.to_string(),
                amount: Some(target_amount),
                due_date: Some(open_due_date),
                debtor_type: None,
                replacement_shares: Vec::new(),
                reason: reason.clone(),
            }
        };
        match svc.request(caller, req_item).await {
            Ok(correction) => created.push(correction),
            Err(error) => {
                tracing::warn!(
                    due_id = %due_id,
                    error = %error,
                    "Bulk tariff correction item was skipped"
                );
                let unit_label = {
                    let inner = state.inner.read().await;
                    label_of(&inner, &unit_id)
                };
                skipped.push(BulkTariffSkippedItem {
                    due_id,
                    unit_label,
                    reason: "Düzeltme oluşturulamadı. Borcu Finans Masası'ndan kontrol edip yeniden deneyin.".to_string(),
                });
            }
        }
    }

    Ok(BulkTariffCorrectionResult {
        period_key,
        created_count: created.len(),
        skipped_count: skipped.len(),
        corrections: created,
        skipped,
        preview: Vec::new(),
    })
}
