//! Accrued, collected and outstanding figures of one billing period.

use super::*;
use crate::models::ExpenseType;
use std::collections::{HashMap, HashSet};

pub(super) fn collection_for(
    inner: &AppStateInner,
    site_id: &str,
    period_id: &str,
) -> FinanceResult<DuesPeriodCollection> {
    use rust_decimal::Decimal;
    let period = find_period(inner, site_id, period_id)
        .ok_or_else(|| not_found("Billing period was not found"))?;
    let key = BillingPeriod::parse(&period.period_name)
        .map_err(|_| invalid("The billing period does not have a valid month key"))?;
    let live = summary_for_live(inner, site_id, &period.id, key, period.status)?;
    let snapshot = matches!(
        period.status,
        DuesPeriodStatus::Closed | DuesPeriodStatus::Locked
    )
    .then(|| {
        inner
            .dues_period_snapshots
            .iter()
            .filter(|snapshot| {
                crate::auth::same_id(&snapshot.site_id, site_id)
                    && crate::auth::same_id(&snapshot.period_id, period_id)
            })
            .max_by_key(|snapshot| snapshot.snapshot_version)
    })
    .flatten();
    let (accrued, collected_by_close) = snapshot
        .map(|snapshot| (snapshot.accrued, snapshot.collected))
        .unwrap_or((live.accrued, live.collected));
    let mut collected_after_close = Decimal::ZERO;
    let mut late_fees_after_close = Decimal::ZERO;
    let mut corrections_after_close = Decimal::ZERO;
    if let Some(snapshot) = snapshot {
        for receipt in inner.payment_receipts.iter().filter(|receipt| {
            crate::auth::same_id(&receipt.site_id, site_id)
                && receipt.issued_at > snapshot.closed_at
        }) {
            let sign = if receipt.receipt_type == crate::models::LEDGER_KIND_REVERSAL {
                -Decimal::ONE
            } else {
                Decimal::ONE
            };
            for item in receipt
                .allocation_breakdown
                .iter()
                .filter(|item| BillingPeriod::parse(&item.period).ok() == Some(key))
            {
                collected_after_close += sign * (item.principal_paid + item.penalty_paid);
                late_fees_after_close += sign * item.penalty_paid;
            }
        }
        corrections_after_close = inner
            .finance
            .corrections
            .iter()
            .filter(|correction| {
                correction.status == crate::models::REQUEST_APPROVED
                    && crate::auth::same_id(&correction.site_id, site_id)
                    && BillingPeriod::parse(&correction.period).ok() == Some(key)
                    && correction
                        .decided_at
                        .is_some_and(|decided_at| decided_at > snapshot.closed_at)
            })
            .map(|correction| correction.amount)
            .sum();
    }
    let units_owing = u32::try_from(
        live.per_unit
            .iter()
            .filter(|unit| unit.outstanding > Decimal::ZERO)
            .count(),
    )
    .unwrap_or(u32::MAX);
    let collected_percent = if accrued > Decimal::ZERO {
        ((collected_by_close + collected_after_close) * Decimal::from(100) / accrued)
            .round_dp_with_strategy(1, rust_decimal::RoundingStrategy::MidpointNearestEven)
    } else {
        Decimal::ZERO
    };
    let finding = inner
        .dues_period_reviews
        .iter()
        .rev()
        .find(|review| {
            crate::auth::same_id(&review.site_id, site_id)
                && crate::auth::same_id(&review.period_id, period_id)
                && review.status
                    == sitepulse_domain::domain::PeriodReviewStatus::FindingRaised.as_str()
        })
        .and_then(|review| {
            Some(crate::models::PeriodFinding {
                comment: review.comment.clone()?,
                author_name: crate::services::finance_common::actor_display_name(
                    inner,
                    &review.reviewer_id,
                ),
                recorded_at: review.reviewed_at,
            })
        });
    let latest_review = inner
        .dues_period_reviews
        .iter()
        .rev()
        .find(|review| {
            crate::auth::same_id(&review.site_id, site_id)
                && crate::auth::same_id(&review.period_id, period_id)
        })
        .map(|review| crate::models::PeriodReviewEntry {
            status: review.status.clone(),
            comment: review.comment.clone(),
            author_name: crate::services::finance_common::actor_display_name(
                inner,
                &review.reviewer_id,
            ),
            recorded_at: review.reviewed_at,
        });
    let mut per_unit: Vec<_> = live
        .per_unit
        .iter()
        .map(|row| crate::models::PeriodUnitCollection {
            unit_label: inner
                .units
                .iter()
                .find(|unit| {
                    crate::auth::same_id(&unit.site_id, site_id)
                        && crate::auth::same_id(&unit.id, &row.unit_id)
                })
                .map_or_else(
                    || row.unit_id.clone(),
                    |unit| crate::services::finance_common::unit_label(inner, unit),
                ),
            accrued: row.accrued,
            collected: row.collected,
            outstanding: row.outstanding,
            late_fees: row.late_fees,
        })
        .collect();
    per_unit.sort_by(|a, b| {
        sitepulse_domain::domain::flat_key(&a.unit_label)
            .cmp(&sitepulse_domain::domain::flat_key(&b.unit_label))
    });
    // A closed month answers from its closing record, so later flats do not change it.
    let uncharged_units = match snapshot {
        Some(snapshot) => snapshot
            .account_report
            .uncharged_units
            .clone()
            .unwrap_or_default(),
        None => uncharged_unit_labels(
            inner,
            site_id,
            live.per_unit.iter().map(|unit| unit.unit_id.as_str()),
        ),
    };
    let accrued_late_fees = if let Some(snapshot) = snapshot {
        snapshot.per_unit.iter().map(|unit| unit.late_fees).sum()
    } else {
        inner
            .dues
            .iter()
            .filter(|due| {
                due.status != crate::models::DebtStatus::Cancelled
                    && BillingPeriod::parse(&due.period).ok() == Some(key)
                    && inner.units.iter().any(|unit| {
                        crate::auth::same_id(&unit.id, &due.unit_id)
                            && crate::auth::same_id(&unit.site_id, site_id)
                    })
            })
            .map(|due| due.delay_penalty)
            .sum()
    };
    Ok(DuesPeriodCollection {
        accrued_late_fees,
        charged_late_fees_after_close: if snapshot.is_some() {
            let current_fees: Decimal = inner
                .dues
                .iter()
                .filter(|due| {
                    due.status != crate::models::DebtStatus::Cancelled
                        && BillingPeriod::parse(&due.period).ok() == Some(key)
                        && inner.units.iter().any(|unit| {
                            crate::auth::same_id(&unit.id, &due.unit_id)
                                && crate::auth::same_id(&unit.site_id, site_id)
                        })
                })
                .map(|due| due.delay_penalty)
                .sum();
            current_fees - accrued_late_fees
        } else {
            Decimal::ZERO
        },
        uncharged_units,
        finding,
        latest_review,
        per_unit,
        period_id: period.id.clone(),
        period_key: key.key(),
        status: period.status,
        accrued,
        collected_by_close,
        collected_after_close,
        late_fees_after_close,
        corrections_after_close,
        current_outstanding: live.outstanding,
        units_owing,
        collected_percent,
    })
}

/// Labels of the site's flats that are not among the charged unit ids.
pub(crate) fn uncharged_unit_labels<'a>(
    inner: &AppStateInner,
    site_id: &str,
    charged: impl Iterator<Item = &'a str>,
) -> Vec<String> {
    let charged: Vec<&str> = charged.collect();
    let mut labels: Vec<String> = inner
        .units
        .iter()
        .filter(|unit| {
            crate::auth::same_id(&unit.site_id, site_id)
                && !charged.iter().any(|id| crate::auth::same_id(id, &unit.id))
        })
        .map(|unit| crate::services::finance_common::unit_label(inner, unit))
        .collect();
    labels.sort();
    labels
}

/// Units nobody occupies in `month` and that have no accrual: the close check
/// does not ask for them.
pub(crate) fn vacant_unaccrued_units<'a>(
    inner: &AppStateInner,
    site_units: &HashSet<&'a str>,
    accrued: Option<&HashSet<&str>>,
    month: BillingPeriod,
) -> Vec<&'a str> {
    site_units
        .iter()
        .filter(|id| !accrued.is_some_and(|units| units.contains(*id)))
        .filter(|id| {
            !close_evaluation::has_occupancy_between(inner, id, month.first_day(), month.last_day())
        })
        .copied()
        .collect()
}

/// The site's units that already have an operational dues accrual, per month.
pub(crate) fn accrued_units_by_period<'a>(
    inner: &'a AppStateInner,
    site_units: &HashSet<&str>,
) -> HashMap<BillingPeriod, HashSet<&'a str>> {
    let mut accrued: HashMap<BillingPeriod, HashSet<&str>> = HashMap::new();
    for due in inner.dues.iter().filter(|due| {
        site_units.contains(due.unit_id.as_str())
            && due.expense_type == ExpenseType::OperationalDues
    }) {
        if let Ok(key) = BillingPeriod::parse(&due.period) {
            accrued.entry(key).or_default().insert(due.unit_id.as_str());
        }
    }
    accrued
}
