//! Read immutable closing records without mixing in live period figures.

use super::{
    collection_for, find_period, not_found, BillingPeriodService, DuesPeriodCollection,
    FinanceResult,
};

use crate::{models::PeriodSnapshotHistory, services::finance_common::actor_display_name};

impl BillingPeriodService<'_> {
    /// Live collection figures; the close snapshot itself is never changed.
    pub async fn collection(
        &self,
        site_id: &str,
        period_id: &str,
    ) -> FinanceResult<DuesPeriodCollection> {
        let inner = self.state.inner.read().await;
        collection_for(&inner, site_id, period_id)
    }

    /// Returns closing records in version order, scoped to the caller's site.
    pub async fn snapshots(
        &self,
        site_id: &str,
        period_id: &str,
    ) -> FinanceResult<Vec<PeriodSnapshotHistory>> {
        let inner = self.state.inner.read().await;
        find_period(&inner, site_id, period_id)
            .ok_or_else(|| not_found("Billing period was not found"))?;
        let timezone: chrono_tz::Tz =
            crate::services::finance_common::site_timezone(&inner, site_id)
                .parse()
                .unwrap_or(chrono_tz::Europe::Istanbul);
        let mut snapshots: Vec<_> = inner
            .dues_period_snapshots
            .iter()
            .filter(|snapshot| {
                crate::auth::same_id(&snapshot.site_id, site_id)
                    && crate::auth::same_id(&snapshot.period_id, period_id)
            })
            .map(|snapshot| PeriodSnapshotHistory {
                snapshot_version: snapshot.snapshot_version,
                closed_by: actor_display_name(&inner, &snapshot.closed_by),
                closed_at: snapshot.closed_at,
                closed_at_local: snapshot.closed_at.with_timezone(&timezone).naive_local(),
                accrued: snapshot.accrued,
                collected: snapshot.collected,
                outstanding: snapshot.outstanding,
                corrections: snapshot.corrections,
                change_note: snapshot.change_note.clone(),
            })
            .collect();
        snapshots.sort_by_key(|snapshot| snapshot.snapshot_version);
        Ok(snapshots)
    }
}
