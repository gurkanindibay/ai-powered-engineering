//! Year-end pack PDF (8 parts, FY-3) and final per-unit year statements (FY-4).
//!
//! Packs and statements are rendered solely from the immutable
//! `FiscalYearSnapshot` captured at Y2 (`Draft`) and archived at Y4 (`Final`).
//! Unpaid debts are never moved or re-created at year end (FY-4); prior-year
//! remaining balances appear in `opening_balance` and `carried_forward_debts`.

mod pdf;
mod review_warnings;
pub use pdf::{all_unit_statements_pdf, unit_year_statement_pdf, year_end_pack, YearEndPack};
pub(crate) use pdf::{format_audit_finding, same_finding};
use review_warnings::merge_review_warnings;

use std::collections::HashMap;

use chrono::{DateTime, NaiveDate, Utc};

use crate::domain::billing_period::BillingPeriod;
use crate::domain::fiscal_year::{FiscalYear, FiscalYearState};
use crate::models::{
    AcceptedYearWarning, FiscalYearMonth, FiscalYearSnapshot, FiscalYearSnapshotStatus,
    FiscalYearUnitStatementView, PaymentReassignment, YearAuditFindingSnapshot,
    YearAuditReportSnapshot, YearBudgetDraftSnapshot, YearBudgetLineSnapshot,
    YearGovernanceEventSnapshot, YearManagerFigures,
};
use crate::services::finance_common::{local_date, not_found, site_name, FinanceResult};
use crate::services::fiscal_year_snapshot::year_figures;
use crate::state::{AppState, AppStateInner};

/// Captures an immutable 8-part `FiscalYearSnapshot` for `fiscal_year`.
///
/// Shared helper for tests and future Y4/year-close callers; production Y2 closes
/// go through `FiscalYearCloseService::close`.
pub async fn capture_year_snapshot(
    state: &AppState,
    site_id: &str,
    fiscal_year: i32,
    actor: &str,
    closed_at: DateTime<Utc>,
    status: FiscalYearSnapshotStatus,
) -> FinanceResult<FiscalYearSnapshot> {
    let inner = super::fiscal_year_snapshot::fiscal_read_view(state, site_id).await?;
    let reassignments = &inner.finance.payment_reassignments;
    let (fiscal_year_id, start_date, end_date, year_state, audit_voided) = inner
        .fiscal_years
        .iter()
        .find(|y| crate::auth::same_id(&y.site_id, site_id) && y.year == fiscal_year)
        .map(|y| {
            (
                y.id.clone(),
                y.start_date,
                y.end_date,
                y.state,
                y.audit_signature_voided,
            )
        })
        .ok_or_else(|| not_found("Fiscal year record was not found"))?;

    let next_version = inner
        .fiscal_year_snapshots
        .iter()
        .filter(|s| crate::auth::same_id(&s.site_id, site_id) && s.fiscal_year == fiscal_year)
        .map(|s| s.snapshot_version)
        .max()
        .unwrap_or(0)
        + 1;

    let figures = year_figures(&inner, site_id, start_date, end_date);
    let months = collect_year_months(&inner, site_id, start_date, end_date);
    let adjustments_and_reopens =
        build_governance_events(&inner, site_id, start_date, end_date, reassignments);
    let audit_report = build_audit_report(
        &inner,
        site_id,
        start_date,
        end_date,
        year_state,
        audit_voided,
        &[],
    );
    let next_year_budget = build_next_year_budget(&inner, site_id, fiscal_year);
    let manager_figures = build_manager_figures(&inner, site_id, start_date, end_date);

    let mut snapshot = FiscalYearSnapshot {
        site_id: site_id.to_string(),
        fiscal_year_id,
        fiscal_year,
        snapshot_version: next_version,
        start_date,
        end_date,
        total_income: figures.total_income,
        total_expense: figures.total_expense,
        income: figures.income,
        expense: figures.expense,
        units: figures.units,
        unassigned_receivables: figures.unassigned_receivables,
        opening_balances: figures.opening_balances,
        debtors: figures.debtors,
        reserve_balance: figures.reserve_balance,
        projects: figures.projects,
        months,
        accepted_warnings: Vec::new(),
        closed_by: actor.to_string(),
        closed_at,
        snapshot_status: status,
        finalized_by: (status == FiscalYearSnapshotStatus::Final).then(|| actor.to_string()),
        finalized_at: (status == FiscalYearSnapshotStatus::Final).then_some(closed_at),
        adjustments_and_reopens,
        audit_report: Some(audit_report),
        next_year_budget,
        manager_figures,
        person_balances: crate::services::fiscal_year_snapshot::person_balances(
            &inner, site_id, start_date, end_date,
        ),
    };
    let mut shared = state.inner.write().await;
    let shared_max = shared
        .fiscal_year_snapshots
        .iter()
        .filter(|item| {
            crate::auth::same_id(&item.site_id, site_id) && item.fiscal_year == fiscal_year
        })
        .map(|item| item.snapshot_version)
        .max()
        .unwrap_or(0);
    if shared_max >= snapshot.snapshot_version {
        snapshot.snapshot_version = shared_max.checked_add(1).ok_or_else(|| {
            crate::services::finance_common::FinanceError::Unavailable(
                "Snapshot version exhausted".to_string(),
            )
        })?;
    }
    shared.fiscal_year_snapshots.push(snapshot.clone());
    Ok(snapshot)
}

/// Finalizes the year snapshot in memory and returns it.
pub async fn finalize_year_snapshot(
    state: &AppState,
    site_id: &str,
    fiscal_year: i32,
    actor: &str,
    finalized_at: DateTime<Utc>,
) -> FinanceResult<FiscalYearSnapshot> {
    let mut inner = state.inner.write().await;
    finalize_latest_draft(&mut inner, site_id, fiscal_year, actor, finalized_at);
    select_snapshot(&inner, site_id, fiscal_year, None).cloned()
}

/// Marks the latest non-voided `Draft` snapshot of `fiscal_year` `Final` (Y4).
pub(crate) fn finalize_latest_draft(
    inner: &mut AppStateInner,
    site_id: &str,
    fiscal_year: i32,
    actor: &str,
    finalized_at: DateTime<Utc>,
) {
    let latest = inner
        .fiscal_year_snapshots
        .iter_mut()
        .filter(|s| {
            crate::auth::same_id(&s.site_id, site_id)
                && s.fiscal_year == fiscal_year
                && s.snapshot_status != FiscalYearSnapshotStatus::Voided
        })
        .max_by_key(|s| s.snapshot_version);
    if let Some(snapshot) = latest.filter(|s| s.snapshot_status == FiscalYearSnapshotStatus::Draft)
    {
        snapshot.snapshot_status = FiscalYearSnapshotStatus::Final;
        snapshot.finalized_by = Some(actor.to_string());
        snapshot.finalized_at = Some(finalized_at);
    }
}

/// Lists per-unit year statements solely from the stored `FiscalYearSnapshot` (FY-4).
pub async fn unit_year_statements(
    state: &AppState,
    site_id: &str,
    fiscal_year: i32,
) -> FinanceResult<Vec<FiscalYearUnitStatementView>> {
    let inner = state.inner.read().await;
    let snapshot = select_snapshot(&inner, site_id, fiscal_year, None)?;
    let status = effective_snapshot_status(&inner, snapshot);
    let sname = site_name(&inner, site_id);
    let decision = year_decision_number(&inner, site_id, fiscal_year);
    Ok(snapshot
        .units
        .iter()
        .cloned()
        .map(|statement| {
            let mut view = to_statement_view(&sname, snapshot, status, statement);
            view.decision_number = decision;
            add_party_names(&inner, &mut view);
            view
        })
        .collect())
}

/// Returns one unit's year statement solely from the stored `FiscalYearSnapshot` (FY-4).
pub async fn unit_year_statement(
    state: &AppState,
    site_id: &str,
    fiscal_year: i32,
    unit_id: &str,
) -> FinanceResult<FiscalYearUnitStatementView> {
    let inner = state.inner.read().await;
    let snapshot = select_snapshot(&inner, site_id, fiscal_year, None)?;
    let status = effective_snapshot_status(&inner, snapshot);
    let sname = site_name(&inner, site_id);
    let statement = snapshot
        .units
        .iter()
        .find(|u| crate::auth::same_id(&u.unit_id, unit_id))
        .cloned()
        .ok_or_else(|| not_found("Unit statement was not found in this year snapshot"))?;
    let mut view = to_statement_view(&sname, snapshot, status, statement);
    view.decision_number = year_decision_number(&inner, site_id, fiscal_year);
    add_party_names(&inner, &mut view);
    Ok(view)
}

fn year_decision_number(inner: &AppStateInner, site_id: &str, fiscal_year: i32) -> Option<i32> {
    inner
        .fiscal_year_assembly_decisions
        .iter()
        .filter(|decision| {
            crate::auth::same_id(&decision.site_id, site_id) && decision.fiscal_year == fiscal_year
        })
        .max_by_key(|decision| (decision.recorded_at, decision.decision_number))
        .map(|decision| decision.decision_number)
}

fn add_party_names(inner: &AppStateInner, view: &mut FiscalYearUnitStatementView) {
    let Some(unit) = inner
        .units
        .iter()
        .find(|u| crate::auth::same_id(&u.id, &view.statement.unit_id))
    else {
        return;
    };
    let name = |role| {
        crate::services::finance_common::debtor_user(inner, unit, role)
            .map(|user| user.full_name.clone())
    };
    view.owner_name = name(crate::services::dues_ledger::DEBTOR_OWNER);
    view.tenant_name = name(crate::services::dues_ledger::DEBTOR_TENANT);
}

/// Derives the effective snapshot status, honoring both the persisted
/// `snapshot_status` and the persisted `FiscalYearRecord.snapshot_voided` flag (Y5).
pub(super) fn effective_snapshot_status(
    inner: &AppStateInner,
    snapshot: &FiscalYearSnapshot,
) -> FiscalYearSnapshotStatus {
    if snapshot.snapshot_status == FiscalYearSnapshotStatus::Voided {
        return FiscalYearSnapshotStatus::Voided;
    }
    let year = inner.fiscal_years.iter().find(|y| {
        crate::auth::same_id(&y.site_id, &snapshot.site_id) && y.year == snapshot.fiscal_year
    });
    match year {
        Some(y) if y.snapshot_voided => FiscalYearSnapshotStatus::Voided,
        // Years locked before the snapshot was finalized on Y4 read as final too (#1812).
        Some(y) if y.state == FiscalYearState::Locked => FiscalYearSnapshotStatus::Final,
        _ => snapshot.snapshot_status,
    }
}

pub(super) fn select_snapshot<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
    fiscal_year: i32,
    version: Option<i32>,
) -> FinanceResult<&'a FiscalYearSnapshot> {
    let mut matching: Vec<&FiscalYearSnapshot> = inner
        .fiscal_year_snapshots
        .iter()
        .filter(|s| crate::auth::same_id(&s.site_id, site_id) && s.fiscal_year == fiscal_year)
        .collect();
    matching.sort_by_key(|s| s.snapshot_version);
    match version {
        Some(ver) => matching
            .into_iter()
            .find(|s| s.snapshot_version == ver)
            .ok_or_else(|| not_found("No year snapshot was found for this version")),
        None => matching
            .iter()
            .rev()
            .find(|s| effective_snapshot_status(inner, s) != FiscalYearSnapshotStatus::Voided)
            .copied()
            .or_else(|| matching.last().copied())
            .ok_or_else(|| not_found("No year snapshot was found for this fiscal year")),
    }
}

fn to_statement_view(
    site_name: &str,
    snapshot: &FiscalYearSnapshot,
    snapshot_status: FiscalYearSnapshotStatus,
    statement: crate::models::FiscalYearUnitBalance,
) -> FiscalYearUnitStatementView {
    FiscalYearUnitStatementView {
        site_id: snapshot.site_id.clone(),
        site_name: site_name.to_string(),
        fiscal_year: snapshot.fiscal_year,
        period_start: snapshot.start_date,
        period_end: snapshot.end_date,
        snapshot_version: snapshot.snapshot_version,
        snapshot_status,
        is_final: snapshot_status == FiscalYearSnapshotStatus::Final,
        advance_balance: snapshot
            .person_balances
            .iter()
            .filter(|row| row.unit_id == statement.unit_id)
            .map(|row| row.advance_balance)
            .sum(),
        statement,
        owner_name: None,
        tenant_name: None,
        decision_number: None,
    }
}

pub(crate) fn build_governance_events(
    inner: &AppStateInner,
    site_id: &str,
    start_date: NaiveDate,
    end_date: NaiveDate,
    reassignments: &[PaymentReassignment],
) -> Vec<YearGovernanceEventSnapshot> {
    let mut events = Vec::new();
    for adj in inner
        .finance
        .adjustments
        .iter()
        .filter(|a| crate::auth::same_id(&a.site_id, site_id) && a.status == "APPROVED")
    {
        let date = local_date(inner, site_id, adj.decided_at.unwrap_or(adj.requested_at));
        if date >= start_date && date <= end_date {
            let self_approved = adj.self_approved
                || adj
                    .decided_by
                    .as_deref()
                    .is_some_and(|d| d.trim().eq_ignore_ascii_case(adj.requested_by.trim()));
            events.push(YearGovernanceEventSnapshot {
                event_kind: format!("ADJUSTMENT ({})", adj.kind),
                reference_id: adj.id.to_string(),
                period_key: None,
                unit_id: Some(adj.unit_id.clone()),
                amount: Some(adj.amount),
                reason: adj.reason.clone(),
                requested_by: adj.requested_by.clone(),
                decided_by: adj.decided_by.clone(),
                decided_at: adj.decided_at,
                self_approved,
            });
        }
    }
    for corr in inner
        .finance
        .corrections
        .iter()
        .filter(|c| crate::auth::same_id(&c.site_id, site_id) && c.status == "APPROVED")
    {
        let in_year = BillingPeriod::parse(&corr.period)
            .ok()
            .is_some_and(|m| m.first_day() >= start_date && m.first_day() <= end_date)
            || corr.decided_at.is_some_and(|d| {
                let nd = local_date(inner, site_id, d);
                nd >= start_date && nd <= end_date
            });
        if in_year {
            let kind = if corr.new_debtor_type.is_some() {
                "RESPONSIBILITY_TRANSFER"
            } else {
                "CORRECTION"
            };
            let self_approved = corr.self_approved
                || corr
                    .decided_by
                    .as_deref()
                    .is_some_and(|d| d.trim().eq_ignore_ascii_case(corr.requested_by.trim()));
            events.push(YearGovernanceEventSnapshot {
                event_kind: format!("{kind} ({})", corr.kind),
                reference_id: corr.id.to_string(),
                period_key: Some(corr.period.clone()),
                unit_id: Some(corr.unit_id.clone()),
                amount: Some(corr.amount),
                reason: corr.reason.clone(),
                requested_by: corr.requested_by.clone(),
                decided_by: corr.decided_by.clone(),
                decided_at: corr.decided_at,
                self_approved,
            });
        }
    }
    let period_keys: HashMap<&str, &str> = inner
        .dues_periods
        .iter()
        .filter(|p| crate::auth::same_id(&p.site_id, site_id))
        .map(|p| (p.id.as_str(), p.period_name.as_str()))
        .collect();
    for req in inner
        .dues_period_reopen_requests
        .iter()
        .filter(|r| crate::auth::same_id(&r.site_id, site_id) && r.status == "APPROVED")
    {
        let pkey = req
            .period_name
            .as_deref()
            .or_else(|| period_keys.get(req.period_id.as_str()).copied());
        let in_year = pkey
            .and_then(|k| BillingPeriod::parse(k).ok())
            .is_some_and(|m| m.first_day() >= start_date && m.first_day() <= end_date);
        if in_year {
            let self_approved = req.self_approved
                || req
                    .decided_by
                    .as_deref()
                    .is_some_and(|d| d == req.requested_by);
            events.push(YearGovernanceEventSnapshot {
                event_kind: "REOPEN".to_string(),
                reference_id: req.id.clone(),
                period_key: pkey.map(ToString::to_string),
                unit_id: None,
                amount: None,
                reason: req.reason.clone(),
                requested_by: req.requested_by.clone(),
                decided_by: req.decided_by.clone(),
                decided_at: req.decided_at,
                self_approved,
            });
        }
    }
    for pr in reassignments
        .iter()
        .filter(|r| crate::auth::same_id(&r.site_id, site_id) && r.status == "APPROVED")
    {
        let date = local_date(inner, site_id, pr.decided_at.unwrap_or(pr.requested_at));
        if date >= start_date && date <= end_date {
            let self_approved = pr.self_approved
                || pr
                    .decided_by
                    .as_deref()
                    .is_some_and(|d| d.trim().eq_ignore_ascii_case(pr.requested_by.trim()));
            events.push(YearGovernanceEventSnapshot {
                event_kind: "PAYMENT_REASSIGNMENT".to_string(),
                reference_id: pr.id.clone(),
                period_key: None,
                unit_id: Some(pr.target_unit_id.clone()),
                amount: Some(pr.amount),
                reason: pr.reason.clone(),
                requested_by: pr.requested_by.clone(),
                decided_by: pr.decided_by.clone(),
                decided_at: pr.decided_at,
                self_approved,
            });
        }
    }
    events
}

pub(crate) fn build_audit_report(
    inner: &AppStateInner,
    site_id: &str,
    start_date: NaiveDate,
    end_date: NaiveDate,
    year_state: FiscalYearState,
    audit_voided: bool,
    accepted_warnings: &[AcceptedYearWarning],
) -> YearAuditReportSnapshot {
    let mut findings: Vec<YearAuditFindingSnapshot> = accepted_warnings
        .iter()
        .map(|w| YearAuditFindingSnapshot {
            check_id: w.check_id.clone(),
            period_key: None,
            severity: "WARNING".to_string(),
            message: w.check_id.clone(),
            reason: Some(w.reason.clone()),
        })
        .collect();
    for review in &inner.dues_period_reviews {
        if review.status != sitepulse_domain::domain::PeriodReviewStatus::FindingRaised.as_str()
            || !crate::auth::same_id(&review.site_id, site_id)
        {
            continue;
        }
        let Some(period) = inner.dues_periods.iter().find(|period| {
            crate::auth::same_id(&period.site_id, site_id)
                && crate::auth::same_id(&period.id, &review.period_id)
        }) else {
            continue;
        };
        let in_year = BillingPeriod::parse(&period.period_name)
            .ok()
            .is_some_and(|month| month.first_day() >= start_date && month.first_day() <= end_date);
        if in_year {
            let resolution = inner.dues_period_reviews.iter().find(|other| {
                crate::auth::same_id(&other.site_id, site_id)
                    && crate::auth::same_id(&other.period_id, &review.period_id)
                    && other.status
                        == sitepulse_domain::domain::PeriodReviewStatus::FindingResolved.as_str()
                    && other.reviewed_at >= review.reviewed_at
            });
            findings.push(YearAuditFindingSnapshot {
                check_id: "T3".to_string(),
                period_key: Some(period.period_name.clone()),
                severity: if resolution.is_some() {
                    "RESOLVED".to_string()
                } else {
                    "FINDING".to_string()
                },
                message: review.comment.clone().unwrap_or_default(),
                reason: resolution.map(|resolved| {
                    resolved
                        .comment
                        .clone()
                        .unwrap_or_else(|| "Çözüldü".to_string())
                }),
            });
        }
    }
    for key in missing_review_intervals(inner, site_id, start_date, end_date) {
        findings.push(YearAuditFindingSnapshot {
            check_id: "YC5".to_string(),
            period_key: Some(key),
            severity: "WARNING".to_string(),
            message: "Auditor review is missing for this interval".to_string(),
            reason: None,
        });
    }
    merge_review_warnings(&mut findings);
    let audited = matches!(
        year_state,
        FiscalYearState::Audited | FiscalYearState::Locked
    ) && !audit_voided;
    YearAuditReportSnapshot {
        no_independent_review: !audited,
        auditor_name: None,
        signed_at: None,
        summary: audited.then(|| "Denetim raporu onaylandı.".to_string()),
        findings,
        signatures: Vec::new(),
    }
}

/// Returns the last month of each interval without a completed review.
pub(crate) fn missing_review_intervals(
    inner: &AppStateInner,
    site_id: &str,
    start: NaiveDate,
    end: NaiveDate,
) -> Vec<String> {
    let months = FiscalYear::months_between(start, end);
    let go_live = crate::services::fiscal_year_snapshot::first_billing_month(inner, site_id);
    let interval = usize::from(
        *inner
            .auditor_review_intervals
            .get(site_id)
            .unwrap_or(&crate::models::DEFAULT_AUDITOR_REVIEW_INTERVAL_MONTHS),
    )
    .clamp(1, 12);
    months
        .chunks(interval)
        .filter(|chunk| go_live.is_none_or(|first| chunk.iter().any(|month| *month >= first)))
        .filter_map(|chunk| {
            let reviewed = inner.dues_periods.iter().any(|period| {
                crate::auth::same_id(&period.site_id, site_id)
                    && BillingPeriod::parse(&period.period_name)
                        .ok()
                        .is_some_and(|month| chunk.contains(&month))
                    && matches!(
                        period.status,
                        crate::models::DuesPeriodStatus::Closed
                            | crate::models::DuesPeriodStatus::Locked
                    )
                    && matches!(
                        period.review_status,
                        sitepulse_domain::domain::PeriodReviewStatus::Reviewed
                            | sitepulse_domain::domain::PeriodReviewStatus::FindingResolved
                    )
            });
            if reviewed {
                None
            } else {
                chunk.last().map(BillingPeriod::key)
            }
        })
        .collect()
}

/// The stretches of the year with the same managers in office, earliest first;
/// stretches with nobody in office are left out (TM-8).
fn manager_segments(
    periods: &[(String, NaiveDate, NaiveDate)],
) -> Vec<(Vec<String>, NaiveDate, NaiveDate)> {
    let mut edges: Vec<NaiveDate> = periods
        .iter()
        .flat_map(|(_, from, to)| [Some(*from), to.succ_opt()])
        .flatten()
        .collect();
    edges.sort();
    edges.dedup();
    let mut segments: Vec<(Vec<String>, NaiveDate, NaiveDate)> = Vec::new();
    for pair in edges.windows(2) {
        let (from, to) = (pair[0], pair[1].pred_opt().unwrap_or(pair[1]));
        let mut members: Vec<String> = periods
            .iter()
            .filter(|(_, start, end)| *start <= from && from <= *end)
            .map(|(id, _, _)| id.clone())
            .collect();
        members.sort();
        members.dedup();
        if members.is_empty() {
            continue;
        }
        match segments.last_mut() {
            Some(last) if last.0 == members && last.2.succ_opt() == Some(from) => last.2 = to,
            _ => segments.push((members, from, to)),
        }
    }
    segments
}

/// Splits the year's income and expense by who was in office when management
/// changed during it (TM-8). Empty when the same managers served all of it:
/// a re-election, or managers serving together, is not a change.
pub(crate) fn build_manager_figures(
    inner: &AppStateInner,
    site_id: &str,
    start: NaiveDate,
    end: NaiveDate,
) -> Vec<YearManagerFigures> {
    let periods =
        crate::services::management_term_service::manager_periods(inner, site_id, start, end);
    let segments = manager_segments(&periods);
    if segments.len() < 2 {
        return Vec::new();
    }
    segments
        .into_iter()
        .map(|(user_ids, from, to)| {
            let figures = year_figures(inner, site_id, from, to);
            YearManagerFigures {
                full_names: user_ids
                    .iter()
                    .map(|id| {
                        crate::auth::find_account(&inner.users, id)
                            .map(|u| u.full_name.clone())
                            .unwrap_or_default()
                    })
                    .collect(),
                user_ids,
                from,
                to,
                total_income: figures.total_income,
                total_expense: figures.total_expense,
            }
        })
        .collect()
}

pub(crate) fn build_next_year_budget(
    inner: &AppStateInner,
    site_id: &str,
    fiscal_year: i32,
) -> Option<YearBudgetDraftSnapshot> {
    inner
        .operating_budgets
        .iter()
        .filter(|b| {
            crate::auth::same_id(&b.site_id, site_id)
                && b.fiscal_year == fiscal_year + 1
                && crate::models::BUDGET_LIVE_STATUSES.contains(&b.status.as_str())
        })
        .max_by_key(|b| b.created_at)
        .map(|b| YearBudgetDraftSnapshot {
            budget_id: b.id.clone(),
            fiscal_year: b.fiscal_year,
            status: b.status.clone(),
            total_annual_amount: b.total_annual_amount,
            lines: b
                .lines
                .iter()
                .map(|l| YearBudgetLineSnapshot {
                    category: l.category.clone(),
                    label: l.description.clone().unwrap_or_else(|| l.category.clone()),
                    annual_amount: l.annual_amount,
                })
                .collect(),
        })
}

fn collect_year_months(
    inner: &AppStateInner,
    site_id: &str,
    start_date: NaiveDate,
    end_date: NaiveDate,
) -> Vec<FiscalYearMonth> {
    let mut periods: Vec<_> = inner
        .dues_periods
        .iter()
        .filter(|p| {
            crate::auth::same_id(&p.site_id, site_id)
                && BillingPeriod::parse(&p.period_name)
                    .ok()
                    .is_some_and(|m| m.first_day() >= start_date && m.first_day() <= end_date)
        })
        .collect();
    periods.sort_by(|a, b| a.period_name.cmp(&b.period_name));

    periods
        .into_iter()
        .map(|p| {
            let snap = inner
                .dues_period_snapshots
                .iter()
                .filter(|s| {
                    crate::auth::same_id(&s.site_id, site_id)
                        && crate::auth::same_id(&s.period_id, &p.id)
                })
                .max_by_key(|s| s.snapshot_version);
            FiscalYearMonth {
                period_key: p.period_name.clone(),
                period_id: Some(p.id.clone()),
                status: Some(p.status),
                review_status: Some(p.review_status),
                snapshot_version: snap.map(|s| s.snapshot_version),
                closed_by: snap.map(|s| s.closed_by.clone()),
                closed_at: snap.map(|s| s.closed_at),
                before_start: false,
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::manager_segments;
    use chrono::NaiveDate;

    fn day(month: u32, day: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(2026, month, day).expect("valid date")
    }

    fn period(id: &str, from: NaiveDate, to: NaiveDate) -> (String, NaiveDate, NaiveDate) {
        (id.to_string(), from, to)
    }

    #[test]
    fn when_a_manager_is_re_elected_then_the_year_has_one_segment() {
        let segments = manager_segments(&[
            period("a", day(1, 1), day(1, 14)),
            period("a", day(1, 15), day(12, 31)),
        ]);
        assert_eq!(segments, [(vec!["a".to_string()], day(1, 1), day(12, 31))]);
    }

    #[test]
    fn when_managers_serve_together_then_they_share_one_segment() {
        let segments = manager_segments(&[
            period("a", day(1, 1), day(12, 31)),
            period("b", day(1, 1), day(12, 31)),
        ]);
        assert_eq!(
            segments,
            [(
                vec!["a".to_string(), "b".to_string()],
                day(1, 1),
                day(12, 31)
            )]
        );
    }

    #[test]
    fn when_the_managers_change_then_each_stretch_is_a_segment() {
        let segments = manager_segments(&[
            period("a", day(1, 1), day(6, 30)),
            period("b", day(7, 1), day(12, 31)),
        ]);
        assert_eq!(segments.len(), 2);
        assert_eq!(segments[0].2, day(6, 30));
        assert_eq!(segments[1].1, day(7, 1));
    }

    #[test]
    fn when_a_co_manager_joins_then_the_stretch_with_both_is_its_own_segment() {
        let segments = manager_segments(&[
            period("a", day(1, 1), day(12, 31)),
            period("b", day(7, 1), day(12, 31)),
        ]);
        let members: Vec<_> = segments.iter().map(|s| s.0.len()).collect();
        assert_eq!(members, [1, 2]);
    }
}
