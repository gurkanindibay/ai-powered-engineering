//! Reopen impact preview (RO-7, RO-1): which units' already-sent statements a
//! reopen could change, and which later closed months it would take along.

use super::{
    conflict, find_period, later_closed_periods, not_found, require_manager_or_accountant,
    BillingPeriodService, FinanceResult,
};
use crate::models::{DuesPeriod, DuesPeriodStatus};
use crate::services::finance_common::Caller;
use crate::state::AppStateInner;

/// RC-7 / RO-1: the later closed months a reopen request must carry.
///
/// Without `include_later_months` a closed later month refuses the request (RC-7);
/// with it, every later month must be plainly closed and in the same fiscal year as
/// the first, so one approval can reopen them all.
pub(super) fn later_months_to_request_together(
    inner: &AppStateInner,
    site_id: &str,
    period: &DuesPeriod,
    include_later_months: bool,
    anchor_year: Option<&(String, i32)>,
) -> FinanceResult<Vec<String>> {
    let later = later_closed_periods(inner, site_id, period);
    if later.is_empty() {
        return Ok(Vec::new());
    }
    let rc7 = || {
        conflict(
            sitepulse_domain::domain::PeriodRefusalCode::Rc7
                .format_conflict("Reopen later billing periods first"),
        )
    };
    if !include_later_months
        || later
            .iter()
            .any(|candidate| candidate.status != DuesPeriodStatus::Closed)
    {
        return Err(rc7());
    }
    for candidate in &later {
        let target = super::super::fiscal_year_service::reopenable_year_of(
            inner,
            site_id,
            &candidate.period_name,
        )?
        .map(|year| (year.id.clone(), year.year));
        if target.as_ref() != anchor_year {
            return Err(conflict(
                "Months of different fiscal years need separate reopen requests",
            ));
        }
    }
    Ok(later.iter().map(|candidate| candidate.id.clone()).collect())
}

impl BillingPeriodService<'_> {
    /// RO-7: previews which units' already-sent statements a reopen could change.
    /// With `include_later_months` it covers the month and every later closed month
    /// (RO-1, RC-7). It only reports: it never blocks a request.
    pub async fn reopen_impact(
        &self,
        caller: &Caller,
        period_id: &str,
        include_later_months: bool,
    ) -> FinanceResult<crate::models::ReopenImpactPreview> {
        // The auditor decides reopen requests, so they see the impact too (#1839).
        if !caller.is_auditor() {
            require_manager_or_accountant(caller)?;
        }
        let inner = self.state.inner.read().await;
        let period = find_period(&inner, &caller.site_id, period_id)
            .ok_or_else(|| not_found("Billing period was not found"))?;
        let to_row = |period: &DuesPeriod| crate::models::ReopenImpactPeriod {
            period_id: period.id.clone(),
            period_key: period.period_name.clone(),
        };
        let later = later_closed_periods(&inner, &caller.site_id, period);
        let mut covered = vec![to_row(period)];
        if include_later_months {
            covered.extend(later.iter().map(|later| to_row(later)));
        }
        // Filter the notifications once, then match units against the result.
        let sent_unit_ids: std::collections::HashSet<&str> = inner
            .finance
            .notifications
            .iter()
            .filter(|notice| {
                crate::auth::same_id(&notice.site_id, &caller.site_id)
                    && notice.status == crate::models::NOTIFY_SENT
                    && matches!(
                        notice.category.as_str(),
                        "PERIOD_CLOSED_STATEMENT" | "PERIOD_RECLOSED_REVISED_STATEMENT"
                    )
                    && notice
                        .dedupe_key
                        .split(':')
                        .nth(1)
                        .is_some_and(|key| covered.iter().any(|row| row.period_key == key))
            })
            .filter_map(|notice| notice.unit_id.as_deref())
            .collect();
        let mut units: Vec<crate::models::ReopenImpactUnit> = inner
            .units
            .iter()
            .filter(|unit| {
                crate::auth::same_id(&unit.site_id, &caller.site_id)
                    && sent_unit_ids
                        .iter()
                        .any(|id| crate::auth::same_id(id, &unit.id))
            })
            .map(|unit| crate::models::ReopenImpactUnit {
                unit_id: unit.id.clone(),
                unit_number: unit.unit_number,
            })
            .collect();
        units.sort_by_key(|unit| unit.unit_number);
        let count = u32::try_from(units.len()).unwrap_or(u32::MAX);
        let threshold = crate::models::DEFAULT_REOPEN_IMPACT_THRESHOLD;
        let exceeds = count > threshold;
        Ok(crate::models::ReopenImpactPreview {
            period_id: period.id.clone(),
            period_key: period.period_name.clone(),
            later_closed_periods: later.iter().map(|later| to_row(later)).collect(),
            covered_periods: covered,
            affected_units: units,
            affected_unit_count: count,
            threshold,
            exceeds_threshold: exceeds,
            reason_required: exceeds,
            suggest_adjustment: exceeds,
        })
    }
}
