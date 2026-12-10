use chrono::{Datelike, NaiveDate, Utc};
use rust_decimal::Decimal;
use std::collections::HashMap;
use std::time::Duration;

use crate::domain::billing_period::BillingPeriod;
use crate::models::{DebtStatus, DebtorType, DuesLiability, ExpenseType};
use crate::services::advance_offset_service::{settle_advances, OffsetScope};
use crate::services::unit_store::UnitStore;
use crate::state::AppState;

/// Formats a naive date into standard Turkish month and year, e.g. "Ekim 2026".
pub fn format_turkish_month_year(date: NaiveDate) -> String {
    let month_name = match date.month() {
        1 => "Ocak",
        2 => "Şubat",
        3 => "Mart",
        4 => "Nisan",
        5 => "Mayıs",
        6 => "Haziran",
        7 => "Temmuz",
        8 => "Ağustos",
        9 => "Eylül",
        10 => "Ekim",
        11 => "Kasım",
        12 => "Aralık",
        _ => "Bilinmeyen",
    };
    format!("{} {}", month_name, date.year())
}

/// One site's planned accrual for the current period.
struct SiteBatch {
    site_id: String,
    period_key: String,
    period: String,
    due_date: NaiveDate,
    dues: Vec<(DuesLiability, Option<String>)>,
    skipped: Vec<String>,
}

struct CommittedSiteBatch {
    batch: SiteBatch,
    period_db_id: Option<String>,
    period_opened: bool,
    joint_owners: std::collections::HashMap<String, Vec<crate::models::JointLiabilityOwner>>,
}

/// Today's date in a site's time zone (falls back to Europe/Istanbul).
pub fn site_local_date(timezone: &str, now: chrono::DateTime<Utc>) -> NaiveDate {
    crate::domain::clock::local_date(timezone, now)
}

/// Monthly dues for a unit: the tariff of its house type in its own site.
#[cfg(test)]
pub fn tariff_for(
    inner: &crate::state::AppStateInner,
    unit: &crate::models::IndependentUnit,
) -> Option<Decimal> {
    // An explicit amount the manager typed for this unit wins over the
    // house-type tariff (issue #297); the budget share still wins over both,
    // and that precedence lives in `operational_dues_basis`.
    if let Some(override_amount) = unit.monthly_tariff_override {
        return Some(override_amount);
    }
    let house_type = unit.house_type.as_deref()?;
    inner
        .house_types
        .iter()
        .find(|h| {
            crate::auth::same_id(&h.site_id, &unit.site_id)
                && h.type_name.eq_ignore_ascii_case(house_type)
        })
        .map(|h| h.dues_amount)
}

/// Resolves the unit's configured or house-type tariff from caller-loaded rows.
pub fn tariff_for_with_house_types(
    unit: &crate::models::IndependentUnit,
    house_types: &[crate::models::HouseTypeTariff],
) -> Option<Decimal> {
    if let Some(override_amount) = unit.monthly_tariff_override {
        return Some(override_amount);
    }
    let house_type = unit.house_type.as_deref()?;
    house_types
        .iter()
        .find(|h| {
            crate::auth::same_id(&h.site_id, &unit.site_id)
                && h.type_name.eq_ignore_ascii_case(house_type)
        })
        .map(|h| h.dues_amount)
}

/// One period the scheduler accrued for a site, with the liabilities it created.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AccruedPeriod {
    pub site_id: String,
    pub period_key: String,
    pub liabilities: usize,
    pub opened: bool,
}

/// Periods a site's catch-up limit left out: `first_key` to `last_key`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LimitedPeriods {
    pub site_id: String,
    pub first_key: String,
    pub last_key: String,
}

/// What one scheduler run did: every period it accrued (oldest first per site) and the
/// periods it did not accrue because of the catch-up limit.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct AccrualRunReport {
    pub periods: Vec<AccruedPeriod>,
    pub limited: Vec<LimitedPeriods>,
}

impl AccrualRunReport {
    pub fn sites(&self) -> usize {
        let mut ids: Vec<&str> = self.periods.iter().map(|p| p.site_id.as_str()).collect();
        ids.sort_unstable();
        ids.dedup();
        ids.len()
    }

    pub fn liabilities(&self) -> usize {
        self.periods.iter().map(|p| p.liabilities).sum()
    }
}

/// Runs the monthly accrual for every site, idempotently, and returns the number of sites and
/// of new liabilities. See [`run_accrual_with_report`].
pub async fn run_periodic_accrual_for_all_sites(
    state: &AppState,
    now: chrono::DateTime<Utc>,
) -> (usize, usize) {
    let report = run_accrual_with_report(state, now).await;
    (report.sites(), report.liabilities())
}

/// Runs the monthly accrual for every site, idempotently.
///
/// * Each site's schedule (accrual day, due day, grace period, catch-up limit; STORY-07-10)
///   and local date (site `timezone`) decide which periods are accrued: the current one once
///   its accrual day has come, plus every earlier period the site has no dues for, oldest
///   first, never further back than the catch-up limit. A catch-up liability keeps its own
///   period's due date, so its late fee runs from that date.
/// * The amount is the unit's monthly share of the operating budget in force
///   (SPEC-007 R5), recorded as the liability's legal basis; a site without a
///   budget that does not require one falls back to its house-type tariff.
///   Units with neither are skipped with a warning instead of an invented amount.
/// * The tenant is liable when the unit has one; a vacant unit's dues fall to
///   the owner (KMK), so vacancy changes the debtor rather than being ignored.
/// * With PostgreSQL the liability is inserted first (the unique index
///   `uq_unit_period_expense` is the duplicate guard) and only then added to
///   memory with its database id, so accruals survive restarts.
pub async fn run_accrual_with_report(
    state: &AppState,
    now: chrono::DateTime<Utc>,
) -> AccrualRunReport {
    let mut report = AccrualRunReport::default();
    // Occupancy and title from PostgreSQL when available, like the manual run: a tenant without
    // a user account is not visible on the in-memory unit, and its owner can lag the units table.
    let (tenanted, owned) = match state.pool {
        Some(ref pool) => match tokio::try_join!(
            crate::db::tenanted_unit_ids(pool, ""),
            crate::db::owned_unit_ids(pool, "")
        ) {
            Ok((tenanted, owned)) => (Some(tenanted), Some(owned)),
            Err(e) => {
                tracing::error!(
                    error = %e,
                    "[Scheduler] Occupancy or ownership could not be read; accrual skipped"
                );
                return report;
            }
        },
        None => (None, None),
    };
    let house_types_by_site = {
        let site_ids: Vec<String> = state
            .inner
            .read()
            .await
            .sites
            .iter()
            .map(|site| site.id.clone())
            .collect();
        let store = crate::services::unit_store::unit_store(state);
        let mut tariffs = HashMap::new();
        for site_id in site_ids {
            match store.get_house_types_for_site(&site_id).await {
                Ok(rows) => {
                    tariffs.insert(site_id, rows);
                }
                Err(error) => {
                    tracing::error!(
                        %error,
                        site_id,
                        "[Scheduler] House-type tariffs could not be read; accrual skipped"
                    );
                    return report;
                }
            }
        }
        tariffs
    };
    // 1. Inspect state with a READ lock and plan one batch per site and period.
    let batches: Vec<SiteBatch> = {
        let inner = state.inner.read().await;
        let sites: Vec<(String, String, bool)> = inner
            .sites
            .iter()
            .map(|s| (s.id.clone(), s.timezone.clone(), s.proration_enabled))
            .collect();
        let mut planned = Vec::new();

        for (site_id, timezone, proration_enabled) in sites {
            let local = site_local_date(&timezone, now);
            let schedule = inner
                .site_accrual_schedules
                .get(&site_id)
                .copied()
                .unwrap_or_default();
            let units_in_site: Vec<_> = inner
                .units
                .iter()
                .filter(|u| u.site_id == site_id)
                .collect();
            let accrued_periods: std::collections::HashSet<BillingPeriod> = inner
                .dues
                .iter()
                .filter(|d| {
                    d.expense_type == ExpenseType::OperationalDues
                        && units_in_site.iter().any(|u| u.id == d.unit_id)
                })
                .filter_map(|d| {
                    crate::services::supplementary_charge_service::billed_period(&inner, d)
                })
                .collect();
            let plan = schedule.catch_up_plan(local, accrued_periods.iter().min().copied(), |p| {
                accrued_periods.contains(&p)
            });
            if let Some((first, last)) = plan.limited {
                tracing::warn!(
                    "[Scheduler] Site {}: periods {} to {} were not accrued because of the catch-up limit of {} months",
                    site_id, first.key(), last.key(), schedule.catch_up_limit_months
                );
                report.limited.push(LimitedPeriods {
                    site_id: site_id.clone(),
                    first_key: first.key(),
                    last_key: last.key(),
                });
            }
            for billing_period in plan.periods {
                let period = billing_period.label();
                let due_date = schedule.due_date_for(billing_period);
                let mut batch = SiteBatch {
                    site_id: site_id.clone(),
                    period_key: billing_period.key(),
                    period: period.clone(),
                    due_date,
                    dues: Vec::new(),
                    skipped: Vec::new(),
                };
                for unit in &units_in_site {
                    let already = inner.dues.iter().any(|d| {
                        d.unit_id == unit.id
                            && crate::services::supplementary_charge_service::billed_period(
                                &inner, d,
                            ) == Some(billing_period)
                            && d.expense_type == ExpenseType::OperationalDues
                    });
                    if already {
                        continue;
                    }
                    // Occupancy-aware accrual never charges a unit without a titled owner: the
                    // manual run reports such units separately (units_without_owner) and leaves
                    // them uncharged, so a unit no one owns must not accrue a debt the scheduler
                    // would then allocate to nobody.
                    let is_owned = owned
                        .as_ref()
                        .map(|o| o.contains(&unit.id))
                        .unwrap_or(unit.owner_user_id.is_some());
                    if proration_enabled && !is_owned {
                        batch.skipped.push(format!(
                            "{}: no titled owner",
                            inner.unit_label(&unit.block_id, unit.unit_number)
                        ));
                        continue;
                    }
                    let basis_result = crate::services::operating_budget_service::operational_dues_basis_with_house_types(
                        &inner,
                        unit,
                        due_date,
                        house_types_by_site.get(&site_id).map(Vec::as_slice).unwrap_or_default(),
                    );
                    let basis = match basis_result {
                        Ok(b) => b,
                        Err(reason) => {
                            tracing::warn!(
                                "[Scheduler] Unit {} in site {}: dues not accrued: {}",
                                unit.id,
                                site_id,
                                reason
                            );
                            batch.skipped.push(format!(
                                "{}: {}",
                                inner.unit_label(&unit.block_id, unit.unit_number),
                                reason
                            ));
                            continue;
                        }
                    };
                    let amount = basis.amount;
                    let let_to_tenant = tenanted
                        .as_ref()
                        .map(|t| t.contains(&unit.id))
                        .unwrap_or(unit.tenant_user_id.is_some());
                    let debtor = if let_to_tenant {
                        DebtorType::Tenant
                    } else {
                        DebtorType::Owner
                    };
                    let shares = if proration_enabled {
                        let history = inner
                            .unit_occupancies
                            .get(&unit.id)
                            .map(Vec::as_slice)
                            .unwrap_or_default();
                        crate::services::occupancy_service::accrual_shares(
                            amount,
                            billing_period,
                            unit.created_on,
                            history,
                            true,
                            local,
                        )
                    } else {
                        vec![(debtor, amount, None)]
                    };
                    // Days no session covers are the titled owner's; the database insert names
                    // the same person, so the value only matters for the in-memory path.
                    let owner_person_id = unit.owner_user_id.as_deref().and_then(|id| {
                        inner
                            .users
                            .iter()
                            .find(|u| u.id == id)
                            .and_then(|u| u.person_id)
                            .or_else(|| id.strip_prefix("person-").and_then(|s| s.parse().ok()))
                    });
                    for (share_debtor, share_amount, share_person) in shares {
                        batch.dues.push((
                            DuesLiability {
                                id: String::new(),
                                unit_id: unit.id.clone(),
                                period: period.clone(),
                                principal_amount: share_amount,
                                delay_penalty: Decimal::ZERO,
                                total_amount: share_amount,
                                due_date,
                                status: DebtStatus::Pending,
                                paid_principal: Decimal::ZERO,
                                paid_penalty: Decimal::ZERO,
                                debtor_type: share_debtor,
                                expense_type: ExpenseType::OperationalDues,
                                penalty_accrued_through: None,
                                grace_days: schedule.grace_days,
                                effective_due_date: Some(DuesLiability::effective_due_date_for(
                                    due_date, local,
                                )),
                                liable_person_id: share_person.or_else(|| {
                                    if share_debtor == DebtorType::Owner {
                                        owner_person_id
                                    } else {
                                        None
                                    }
                                }),
                            },
                            basis.operating_budget_id.clone(),
                        ));
                    }
                }
                if !batch.dues.is_empty() || !batch.skipped.is_empty() {
                    planned.push(batch);
                }
            }
        }
        planned
    };

    if batches.is_empty() {
        return report;
    }

    // 2. One transaction per site batch, without holding the global memory lock: a failure
    //    leaves that site with no liability at all, in the database or in memory.
    let mut committed_batches: Vec<CommittedSiteBatch> = Vec::new();
    for mut batch in batches {
        let mut period_db_id = None;
        let mut period_opened = {
            let inner = state.inner.read().await;
            !inner.dues_periods.iter().any(|period| {
                crate::auth::same_id(&period.site_id, &batch.site_id)
                    && BillingPeriod::parse(&period.period_name).ok()
                        == BillingPeriod::parse(&batch.period_key).ok()
                    && period.status.is_open()
            })
        };
        let mut joint_owners = std::collections::HashMap::new();
        if let Some(ref pool) = state.pool {
            let outcome = crate::db::commit_accrual_batch(
                pool,
                &crate::db::AccrualBatch {
                    site_id: &batch.site_id,
                    period_key: &batch.period_key,
                    period_label: &batch.period,
                    due_date: batch.due_date,
                    source: "SCHEDULER",
                    dues: &batch.dues,
                    skipped: &batch.skipped,
                },
            )
            .await;
            match outcome {
                Ok(committed) => {
                    period_opened = committed.period_opened;
                    period_db_id = committed.period_id.map(|id| id.to_string());
                    joint_owners = committed.joint_owners;
                    let mut kept = Vec::new();
                    for (((mut due, basis), id), liable_pid) in batch
                        .dues
                        .drain(..)
                        .zip(committed.due_ids)
                        .zip(committed.liable_person_ids)
                    {
                        if let Some(id) = id {
                            due.id = id.to_string();
                            if liable_pid.is_some() {
                                due.liable_person_id = liable_pid;
                            }
                            kept.push((due, basis));
                        } // else: already accrued in DB
                    }
                    batch.dues = kept;
                }
                Err(e) => {
                    tracing::error!(
                        "[Scheduler] Accrual of period {} for site {} failed and was rolled back: {}",
                        batch.period_key,
                        batch.site_id,
                        e
                    );
                    continue;
                }
            }
        }
        if !batch.dues.is_empty() || period_opened {
            committed_batches.push(CommittedSiteBatch {
                batch,
                period_db_id,
                period_opened,
                joint_owners,
            });
        }
    }

    if committed_batches.is_empty() {
        return report;
    }

    // 3. Briefly acquire WRITE lock to record the committed liabilities (no I/O under it)
    for committed in &committed_batches {
        report.periods.push(AccruedPeriod {
            site_id: committed.batch.site_id.clone(),
            period_key: committed.batch.period_key.clone(),
            liabilities: committed.batch.dues.len(),
            opened: committed.period_opened,
        });
    }

    {
        let mut inner = state.inner.write().await;
        for committed in committed_batches {
            let CommittedSiteBatch {
                batch,
                period_db_id,
                period_opened: _,
                joint_owners,
            } = committed;
            let known = inner.dues_periods.iter().any(|p| {
                crate::auth::same_id(&p.site_id, &batch.site_id)
                    && BillingPeriod::parse(&p.period_name).ok()
                        == BillingPeriod::parse(&batch.period_key).ok()
            });
            if !known {
                let id = period_db_id.unwrap_or_else(|| {
                    (inner
                        .dues_periods
                        .iter()
                        .filter_map(|p| crate::db::parse_id_to_i64(&p.id))
                        .max()
                        .unwrap_or(0)
                        + 1)
                    .to_string()
                });
                inner.dues_periods.push(crate::models::DuesPeriod {
                    id,
                    site_id: batch.site_id.clone(),
                    period_name: batch.period.clone(),
                    due_date: batch.due_date,
                    status: crate::models::DuesPeriodStatus::Active,
                    review_status: Default::default(),
                    created_at: Some(Utc::now()),
                });
            } else if let Some(period) = inner.dues_periods.iter_mut().find(|period| {
                crate::auth::same_id(&period.site_id, &batch.site_id)
                    && BillingPeriod::parse(&period.period_name).ok()
                        == BillingPeriod::parse(&batch.period_key).ok()
            }) {
                if period.status == crate::models::DuesPeriodStatus::Draft {
                    period.status = crate::models::DuesPeriodStatus::Active;
                }
            }
            for (mut due, basis) in batch.dues {
                if due.id.is_empty() {
                    let max_d = inner
                        .dues
                        .iter()
                        .filter_map(|d| crate::db::parse_id_to_i64(&d.id))
                        .max()
                        .unwrap_or(0);
                    due.id = (max_d + 1).to_string();
                }
                if let Some(b) = basis {
                    inner.dues_budget_basis.insert(due.id.clone(), b);
                }
                tracing::info!(
                    "[Scheduler] Accrued unit {} for site '{}' for period '{}'",
                    due.unit_id,
                    batch.site_id,
                    batch.period_key
                );
                inner.dues.push(due);
            }
            inner.joint_liability_owners.extend(joint_owners);
        }
    }

    // 4. Offset advances against the new liabilities (transactional per unit).
    sweep_advance_offsets(state).await;

    for accrued in report.periods.iter().filter(|period| period.opened) {
        if let Ok(period_key) = BillingPeriod::parse(&accrued.period_key) {
            emit_open_period_warning(state, &accrued.site_id, period_key).await;
        }
    }

    report
}

/// Platform-wide advance offset after a scheduled accrual. Offsets are write
/// operations: they run on the events that create liabilities or credit
/// advances (accruals, virman reversals), never on reads or on a timer.
pub async fn sweep_advance_offsets(state: &AppState) {
    match settle_advances(state, OffsetScope::Platform).await {
        Ok(summary) if summary.settled_lines > 0 => tracing::info!(
            "[Scheduler] Advance offset: {} liabilities settled, total ₺{}",
            summary.settled_lines,
            summary.total_offset
        ),
        Ok(_) => {}
        Err(e) => tracing::error!("[Scheduler] {}", e),
    }
}

/// Key of the advisory lock that lets only one backend instance run a
/// scheduler tick at a time ("SPSCHED").
const SCHEDULER_LOCK_KEY: i64 = 0x0053_5053_4348_4544;

/// Runs `job` only if this instance wins the cluster-wide scheduler lock.
/// Without a database there is a single instance, so the job always runs.
/// Returns `None` when another instance holds the lock.
pub async fn with_scheduler_lock<F, Fut, T>(state: &AppState, job: F) -> Option<T>
where
    F: FnOnce() -> Fut,
    Fut: std::future::Future<Output = T>,
{
    let Some(pool) = state.db_pool() else {
        return Some(job().await);
    };
    let client = match pool.get().await {
        Ok(c) => c,
        Err(e) => {
            tracing::error!("[Scheduler] Lock connection unavailable: {}", e);
            return None;
        }
    };
    let acquired = match client
        .query_one("SELECT pg_try_advisory_lock($1)", &[&SCHEDULER_LOCK_KEY])
        .await
    {
        Ok(row) => row.get::<_, bool>(0),
        Err(e) => {
            tracing::error!("[Scheduler] Lock query failed: {}", e);
            return None;
        }
    };
    if !acquired {
        return None;
    }
    let out = job().await;
    if let Err(e) = client
        .execute("SELECT pg_advisory_unlock($1)", &[&SCHEDULER_LOCK_KEY])
        .await
    {
        tracing::error!("[Scheduler] Lock release failed: {}", e);
    }
    Some(out)
}

/// Embedded Tokio background scheduler daemon.
/// Periodically evaluates whether a new period requires accrual across all sites.
pub async fn start_automated_dues_accrual_scheduler(state: AppState) {
    tracing::info!("⏱️ [Scheduler] Automated monthly dues accrual background worker started");

    let mut ticker = tokio::time::interval(Duration::from_secs(60));
    loop {
        ticker.tick().await;

        let is_enabled = {
            let inner = state.inner.read().await;
            inner.auto_scheduler_enabled
        };

        let Some(((sites_accrued, units_accrued), closed_periods, years_started)) =
            with_scheduler_lock(&state, || async {
                let now = state.clock.now();
                let accrual = if is_enabled {
                    let report = run_accrual_with_report(&state, now).await;
                    (report.sites(), report.liabilities())
                } else {
                    (0, 0)
                };
                let closed = run_automatic_period_closes(&state, now).await;
                let years_started = run_fiscal_year_start(&state, now).await;
                (accrual, closed, years_started)
            })
            .await
        else {
            continue;
        };

        if units_accrued > 0 {
            tracing::info!(
                "✅ [Scheduler] Batch accrual tick complete: {} sites, {} units accrued",
                sites_accrued,
                units_accrued
            );
        }
        if closed_periods > 0 {
            tracing::info!(closed_periods, "Automatic billing period closes completed");
        }
        if years_started > 0 {
            tracing::info!(years_started, "Fiscal year close tasks started");
        }
    }
}

/// Starts Y1 for sites whose configured fiscal year ended at today's local boundary.
/// A unique `(site_id, fiscal_year)` row makes the minute scheduler idempotent.
pub async fn run_fiscal_year_start(state: &AppState, now: chrono::DateTime<Utc>) -> usize {
    let sites: Vec<(String, String, u8, Option<NaiveDate>)> = {
        let inner = state.inner.read().await;
        inner
            .sites
            .iter()
            .filter(|site| site.status == crate::models::SiteStatus::Active)
            .map(|site| {
                (
                    site.id.clone(),
                    site.timezone.clone(),
                    site.fiscal_year_start_month,
                    site.fiscal_year_start_effective_on,
                )
            })
            .collect()
    };
    let repository =
        crate::db::fiscal_year_repository::FiscalYearRepository::for_pool(state.pool.as_ref());
    let mut started = 0;
    for (site_id, timezone, start_month, effective_start) in sites {
        let local_date = site_local_date(&timezone, now);
        if local_date.day() != 1 || local_date.month() != u32::from(start_month) {
            continue;
        }
        let fiscal_year_number = if start_month == 1 {
            let Some(year) = local_date.year().checked_sub(1) else {
                continue;
            };
            year
        } else {
            local_date.year()
        };
        let Some(year) = sitepulse_domain::domain::FiscalYear::new_with_effective_start(
            fiscal_year_number,
            start_month,
            effective_start,
        ) else {
            continue;
        };
        if year.y1_due_on() != Some(local_date) {
            continue;
        }
        if state.db_pool().is_none() {
            let inner = state.inner.read().await;
            if inner.fiscal_years.iter().any(|existing| {
                crate::auth::same_id(&existing.site_id, &site_id)
                    && existing.year == year.year
                    && existing.state != sitepulse_domain::domain::FiscalYearState::Open
            }) {
                continue;
            }
        }
        let request_id = uuid::Uuid::new_v4().to_string();
        let persisted = match repository.start_closing(&site_id, year, &request_id).await {
            Ok(started) => started,
            Err(error) => {
                tracing::error!(site_id, fiscal_year = year.year, error = %error, "Y1 fiscal year transition failed");
                continue;
            }
        };
        if let Some(persisted_year) = persisted {
            let mut inner = state.inner.write().await;
            let changed = if let Some(existing) = inner.fiscal_years.iter_mut().find(|existing| {
                crate::auth::same_id(&existing.site_id, &site_id)
                    && existing.year == persisted_year.year.year
            }) {
                let changed = existing.state != sitepulse_domain::domain::FiscalYearState::Closing;
                existing.id = persisted_year.id.clone();
                existing.start_month = persisted_year.year.start_month;
                existing.start_date = persisted_year.year.start;
                existing.end_date = persisted_year.year.end;
                existing.state = sitepulse_domain::domain::FiscalYearState::Closing;
                changed
            } else {
                inner.fiscal_years.push(crate::models::FiscalYearRecord {
                    id: persisted_year.id,
                    site_id: site_id.clone(),
                    year: persisted_year.year.year,
                    start_month: persisted_year.year.start_month,
                    start_date: persisted_year.year.start,
                    end_date: persisted_year.year.end,
                    state: sitepulse_domain::domain::FiscalYearState::Closing,
                    snapshot_voided: false,
                    audit_signature_voided: false,
                    rejection_flag: false,
                });
                true
            };
            if changed {
                if let Some(site) = inner
                    .sites
                    .iter_mut()
                    .find(|site| crate::auth::same_id(&site.id, &site_id))
                {
                    site.fiscal_year_start_effective_on = None;
                }
                started += 1;
            }
        }
    }
    started
}

/// Emits the open-period limit warning only for a month opened by a successful
/// accrual. Callers pass the period actually accrued so manual and scheduled
/// accruals share the same limit check and deduplication key.
pub async fn emit_open_period_warning(state: &AppState, site_id: &str, period: BillingPeriod) {
    let warning = {
        let inner = state.inner.read().await;
        let Some(site) = inner
            .sites
            .iter()
            .find(|site| crate::auth::same_id(&site.id, site_id))
        else {
            return;
        };
        let opened = inner.dues_periods.iter().any(|candidate| {
            crate::auth::same_id(&candidate.site_id, site_id)
                && candidate.status.is_open()
                && BillingPeriod::parse(&candidate.period_name).ok() == Some(period)
        });
        if !opened {
            return;
        }
        let open_count = inner
            .dues_periods
            .iter()
            .filter(|candidate| {
                crate::auth::same_id(&candidate.site_id, site_id) && candidate.status.is_open()
            })
            .count();
        if open_count > usize::from(site.max_open_periods) {
            Some((open_count, site.max_open_periods))
        } else {
            None
        }
    };
    let Some((count, max_open)) = warning else {
        return;
    };
    let period_key = period.key();
    {
        let dedupe_key = format!("open-period-limit:{}:{}", site_id, period_key);
        let message = format!("{} billing periods are open. The configured maximum is {}. Close periods in order to keep the ledger current.", count, max_open);
        if let Err(error) = crate::services::notification_service::NotificationService::new(state)
            .notify_staff(
                site_id,
                "SYSTEM",
                "Open billing period limit exceeded",
                &message,
                &dedupe_key,
            )
            .await
        {
            tracing::error!(site_id, error = %error, "Open billing period warning failed");
        }
    }
}

/// Applies each opted-in site's close policy once per local calendar day.
/// Successful persisted notifications provide the durable three-day notice.
pub async fn run_automatic_period_closes(state: &AppState, now: chrono::DateTime<Utc>) -> usize {
    let configured = {
        let inner = state.inner.read().await;
        inner
            .sites
            .iter()
            .filter(|site| site.auto_close_enabled)
            .map(|site| (site.id.clone(), site.timezone.clone(), site.auto_close_day))
            .collect::<Vec<_>>()
    };
    let mut closed = 0;
    for (site_id, timezone, close_day) in configured {
        let local = site_local_date(&timezone, now);
        let current = BillingPeriod::of_date(local);
        let target = crate::domain::accrual_schedule::previous_period(current);
        let target_id = {
            let inner = state.inner.read().await;
            inner
                .dues_periods
                .iter()
                .find(|period| {
                    crate::auth::same_id(&period.site_id, &site_id)
                        && BillingPeriod::parse(&period.period_name).ok() == Some(target)
                        && period.status.is_open()
                })
                .map(|period| period.id.clone())
        };
        let reminder_day = u32::from(close_day.saturating_sub(3));
        if local.day() >= reminder_day {
            if let Some(period_id) = &target_id {
                let prefix = format!("period-close-reminder:{}:{}:", site_id, target.key());
                let notified_at = {
                    let inner = state.inner.read().await;
                    let notifications = inner
                        .finance
                        .notifications
                        .iter()
                        .filter(|notice| {
                            notice.dedupe_key.starts_with(&prefix)
                                && notice.status == crate::models::NOTIFY_SENT
                        })
                        .filter_map(|notice| notice.sent_at.or(Some(notice.created_at)))
                        .max();
                    notifications
                };
                if notified_at.is_none() {
                    let key = format!("{}{}", prefix, local);
                    match crate::services::notification_service::NotificationService::new(state)
                        .notify_staff(&site_id, "SYSTEM", "Billing period closes soon", "The previous billing period is scheduled to close in three days. Review it before the automatic close.", &key).await
                    {
                        Ok(notices) if !notices.is_empty() && notices.iter().all(|n| n.status == crate::models::NOTIFY_SENT) => {}
                        Ok(_) => {}
                        Err(error) => tracing::error!(site_id, period_id, error = %error, "Billing period close reminder failed"),
                    }
                }
            }
        }
        if local.day() >= u32::from(close_day) {
            if let Some(period_id) = target_id {
                let reminder_prefix =
                    format!("period-close-reminder:{}:{}:", site_id, target.key());
                let notice_is_old_enough = {
                    let inner = state.inner.read().await;
                    inner
                        .finance
                        .notifications
                        .iter()
                        .filter(|notice| {
                            notice.dedupe_key.starts_with(&reminder_prefix)
                                && notice.status == crate::models::NOTIFY_SENT
                        })
                        .filter_map(|notice| notice.sent_at.or(Some(notice.created_at)))
                        .max()
                        .is_some_and(|sent_at| {
                            local >= site_local_date(&timezone, sent_at) + chrono::Days::new(3)
                        })
                };
                if !notice_is_old_enough {
                    continue;
                }
                let should_close = {
                    let inner = state.inner.read().await;
                    !inner.dues_periods.iter().any(|candidate| {
                        if !crate::auth::same_id(&candidate.site_id, &site_id)
                            || !candidate.status.is_open()
                            || !BillingPeriod::parse(&candidate.period_name)
                                .is_ok_and(|month| month <= target)
                        {
                            return false;
                        }
                        let last_close = inner
                            .dues_period_snapshots
                            .iter()
                            .filter(|snapshot| {
                                crate::auth::same_id(&snapshot.site_id, &site_id)
                                    && crate::auth::same_id(&snapshot.period_id, &candidate.id)
                            })
                            .map(|snapshot| snapshot.closed_at)
                            .max();
                        last_close.is_some_and(|closed_at| {
                            inner.dues_period_reopen_requests.iter().any(|request| {
                                crate::auth::same_id(&request.site_id, &site_id)
                                    && crate::auth::same_id(&request.period_id, &candidate.id)
                                    && request.status == "APPROVED"
                                    && request
                                        .decided_at
                                        .is_some_and(|decided_at| decided_at > closed_at)
                            })
                        })
                    })
                };
                if !should_close {
                    continue;
                }
                match crate::services::billing_period_service::BillingPeriodService::new(state)
                    .close_through(
                        &crate::services::finance_common::Caller::system(
                            &site_id,
                            "dues-scheduler",
                        ),
                        &period_id,
                        &format!("auto-close:{}:{}", site_id, local),
                    )
                    .await
                {
                    Ok(snapshots) => closed += snapshots.len(),
                    Err(error) => {
                        tracing::error!(site_id, period_id, error = %error, "Automatic billing period close failed")
                    }
                }
            }
        }
    }
    closed
}

/// Sites whose local calendar day differs from the day their job last ran, with
/// that local day. Each site rolls over at its own midnight, not at UTC midnight.
pub fn sites_due_today(
    sites: &[(String, String)],
    now: chrono::DateTime<Utc>,
    last_run: &std::collections::HashMap<String, NaiveDate>,
) -> Vec<(String, NaiveDate)> {
    sites
        .iter()
        .map(|(id, tz)| (id.clone(), site_local_date(tz, now)))
        .filter(|(id, day)| last_run.get(id) != Some(day))
        .collect()
}

async fn site_timezones(state: &AppState) -> Vec<(String, String)> {
    let inner = state.inner.read().await;
    inner
        .sites
        .iter()
        .map(|s| (s.id.clone(), s.timezone.clone()))
        .collect()
}

/// Daily debt aging snapshot worker (O-8, regulatory report F17): once per
/// site-local calendar day it writes the site's aging report to
/// `debt_aging_snapshots`, so collection trends survive restarts.
pub async fn start_debt_aging_snapshot_worker(state: AppState) {
    let mut ticker = tokio::time::interval(Duration::from_secs(3600));
    let mut last_run: std::collections::HashMap<String, NaiveDate> = Default::default();
    loop {
        ticker.tick().await;
        if state.pool.is_none() {
            continue;
        }
        let sites = site_timezones(&state).await;
        for (site, day) in sites_due_today(&sites, Utc::now(), &last_run) {
            match crate::services::PaymentTrackingService::new(state.clone())
                .snapshot_debt_aging(Some(&site))
                .await
            {
                Ok(rows) => {
                    last_run.insert(site.clone(), day);
                    tracing::info!(
                        "[Scheduler] Debt aging snapshot for site {} on {}: {} rows",
                        site,
                        day,
                        rows
                    );
                }
                Err(e) => tracing::error!(
                    "[Scheduler] Debt aging snapshot failed for site {}: {}",
                    site,
                    e
                ),
            }
        }
    }
}

/// SPEC-009 daily collections worker: once per site-local calendar day it closes
/// or breaks payment plans, charges autopay mandates, runs each site's dunning
/// schedule and reminds managers of interim budget deadlines. Each step is
/// idempotent, so a pass triggered by one site's new day repeats nothing for the
/// others. Requires `auto_scheduler_enabled`.
pub async fn start_collections_worker(state: AppState) {
    let mut ticker = tokio::time::interval(Duration::from_secs(3600));
    let mut last_run: std::collections::HashMap<String, NaiveDate> = Default::default();
    loop {
        ticker.tick().await;
        let enabled = state.inner.read().await.auto_scheduler_enabled;
        if !enabled {
            continue;
        }
        let sites = site_timezones(&state).await;
        let due = sites_due_today(&sites, Utc::now(), &last_run);
        if due.is_empty() {
            continue;
        }
        let (plans, autopay, dunning, reminders) = run_daily_collections(&state).await;
        last_run.extend(due);
        tracing::info!(
            "[Scheduler] Daily collections: {} plans closed, {} autopay charges, {} dunning steps, {} budget reminders",
            plans,
            autopay,
            dunning,
            reminders
        );
    }
}

/// One pass of the daily collections jobs over every site (also used by tests).
pub async fn run_daily_collections(state: &AppState) -> (usize, usize, usize, usize) {
    use crate::services::{
        autopay_service::AutopayService, budget_compliance_service::BudgetComplianceService,
        dunning_service::DunningService, plan_service::PlanService,
    };
    let sites: Vec<String> = state
        .inner
        .read()
        .await
        .sites
        .iter()
        .map(|s| s.id.clone())
        .collect();
    let (mut plans, mut charges) = (0, 0);
    for site in &sites {
        match PlanService::new(state).run(site, None).await {
            Ok(r) => plans += r.completed.len() + r.broken.len(),
            Err(e) => tracing::error!("[Scheduler] Plans for site {}: {}", site, e),
        }
        match AutopayService::new(state).run(site, None).await {
            Ok(r) => charges += r.charged,
            Err(e) => tracing::warn!("[Scheduler] Autopay for site {}: {}", site, e),
        }
    }
    // STORY-07-13: persist the day's late fee first, so dunning and the ledger see it.
    let late_fees = crate::services::late_fee_service::LateFeeService::new(state)
        .run_all()
        .await;
    if late_fees > 0 {
        tracing::info!("[Scheduler] Late fees accrued on {} liabilities", late_fees);
    }
    let dunning = DunningService::new(state).run_all().await;
    let reminders = match BudgetComplianceService::new(state)
        .remind_interim_deadlines()
        .await
    {
        Ok(n) => n,
        Err(e) => {
            tracing::error!("[Scheduler] Interim budget reminders: {}", e);
            0
        }
    };
    (plans, charges, dunning, reminders)
}

/// Summary of the scheduled jobs completed by one deterministic E2E clock tick.
#[cfg(feature = "e2e")]
#[derive(Debug, Clone, Default, serde::Serialize)]
pub struct E2eTickReport {
    pub date: NaiveDate,
    pub accrued_sites: usize,
    pub accrued_liabilities: usize,
    pub late_fee_liabilities: usize,
    pub aging_rows: usize,
    pub reminders_sent: usize,
}

/// Runs date-driven scheduled jobs once using the enabled E2E clock.
///
/// Timer workers are not spawned while E2E mode is active, so the test runner
/// controls precisely when accrual, late fees, aging and reminders execute.
#[cfg(feature = "e2e")]
pub async fn run_e2e_tick(
    state: &AppState,
) -> Result<E2eTickReport, crate::e2e_clock::E2eClockError> {
    let clock = state
        .e2e_clock
        .as_ref()
        .ok_or(crate::e2e_clock::E2eClockError::Disabled)?;
    let _tick_guard = clock.begin_tick()?;
    let now = clock.now()?;
    let date = crate::domain::clock::local_date(&crate::models::default_site_timezone(), now);
    let enabled = state.inner.read().await.auto_scheduler_enabled;
    let mut report = E2eTickReport {
        date,
        ..E2eTickReport::default()
    };

    if enabled {
        let (sites, liabilities) = run_periodic_accrual_for_all_sites(state, now).await;
        report.accrued_sites = sites;
        report.accrued_liabilities = liabilities;
        report.late_fee_liabilities = crate::services::late_fee_service::LateFeeService::new(state)
            .run_all_at(now)
            .await;
        report.reminders_sent =
            match crate::services::budget_compliance_service::BudgetComplianceService::new(state)
                .remind_interim_deadlines_at(now)
                .await
            {
                Ok(sent) => sent,
                Err(error) => {
                    tracing::error!("[Scheduler] E2E interim budget reminders failed: {}", error);
                    0
                }
            };
    }

    report.aging_rows = crate::services::PaymentTrackingService::new(state.clone())
        .snapshot_debt_aging_at(None, now)
        .await
        .map_err(|error| crate::e2e_clock::E2eClockError::Scheduler(error.to_string()))?;

    Ok(report)
}

#[cfg(test)]
#[cfg(feature = "e2e")]
mod tests {
    use super::*;
    use chrono::{TimeZone, Utc};

    #[tokio::test]
    async fn when_run_e2e_tick_at_late_evening_utc_then_report_date_is_next_day_in_istanbul() {
        let evening = Utc
            .with_ymd_and_hms(2026, 11, 30, 22, 30, 0)
            .single()
            .expect("valid instant");
        let clock = std::sync::Arc::new(crate::e2e_clock::E2eClock::new(
            chrono::NaiveDate::from_ymd_opt(2026, 11, 30).unwrap(),
        ));
        clock.set_instant(evening).expect("set instant");
        let mut state = AppState::new();
        state.e2e_clock = Some(clock);
        state.inner.write().await.auto_scheduler_enabled = false;

        let report = run_e2e_tick(&state).await.expect("tick succeeds");
        assert_eq!(
            report.date,
            chrono::NaiveDate::from_ymd_opt(2026, 12, 1).unwrap()
        );
        assert_ne!(report.date, evening.date_naive());
    }
}
