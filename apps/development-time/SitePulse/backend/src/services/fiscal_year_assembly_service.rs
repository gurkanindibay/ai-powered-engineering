//! Y4 assembly approval (`AUDITED -> LOCKED` with T7 month lock cascade) and
//! Y6 assembly rejection (`AUDITED` flagged "Genel kurul onaylamadı"), linked to
//! the decisions book (`assembly_decisions`).

use sitepulse_domain::domain::fiscal_year::{FiscalYearState, FiscalYearTransition};
use sitepulse_domain::domain::period_lifecycle::PeriodTransition;

use crate::db::billing_period_repository::lock_site_period_lifecycle;
use crate::db::fiscal_year_assembly_repository::{
    insert_decisions_book_entry_in_tx, save_assembly_decision_in_tx,
};
use crate::domain::billing_period::BillingPeriod;
use crate::domain::finance_error::FinanceError;
use crate::models::{
    AssemblyDecision, AssemblyDecisionOutcome, DuesPeriodStatus, FiscalYearAssemblyDecision,
    RecordFiscalYearAssemblyDecisionRequest, Role,
};
use crate::services::advance_offset_service::{settle_advances, OffsetScope};
use crate::services::assembly_budget_service::{self, AdoptionContext};
use crate::services::finance_common::{conflict, invalid, not_found, Caller, FinanceResult};
use crate::services::management_handover_service;
use crate::services::period_notification_service::{
    deliver_prepared_notifications, prepare_role_notifications, PeriodNotificationEvent,
    RoleNotificationPayload,
};
use crate::services::unit_store::UnitStore;
use crate::state::{AppState, AppStateInner};

/// Returns the latest recorded assembly decision for `(site_id, fiscal_year)`, if any.
pub async fn get_assembly_decision(
    state: &AppState,
    site_id: &str,
    fiscal_year: i32,
) -> FinanceResult<Option<FiscalYearAssemblyDecision>> {
    let inner = state.inner.read().await;
    if !inner
        .fiscal_years
        .iter()
        .any(|y| crate::auth::same_id(&y.site_id, site_id) && y.year == fiscal_year)
    {
        return Err(not_found("Fiscal year was not found"));
    }
    Ok(latest_decision(&inner, site_id, fiscal_year).cloned())
}

fn latest_decision<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
    fiscal_year: i32,
) -> Option<&'a FiscalYearAssemblyDecision> {
    inner
        .fiscal_year_assembly_decisions
        .iter()
        .filter(|d| crate::auth::same_id(&d.site_id, site_id) && d.fiscal_year == fiscal_year)
        .max_by_key(|d| (d.recorded_at, d.decision_number))
}

fn next_decision_number(inner: &AppStateInner, site_id: &str) -> i32 {
    inner
        .finance
        .decisions
        .iter()
        .filter(|d| crate::auth::same_id(&d.site_id, site_id))
        .map(|d| d.decision_number)
        .max()
        .unwrap_or(0)
        + 1
}

/// Records an assembly approval (Y4 + T7) or rejection (Y6) for an `AUDITED` fiscal year.
pub async fn record_assembly_decision(
    state: &AppState,
    caller: &Caller,
    fiscal_year: i32,
    req: RecordFiscalYearAssemblyDecisionRequest,
    request_id: &str,
) -> FinanceResult<FiscalYearAssemblyDecision> {
    if !matches!(caller.role, Role::SiteManager | Role::SaasAdmin) {
        return Err(FinanceError::Forbidden(
            "Only a site manager can record the assembly decision for a fiscal year".to_string(),
        ));
    }

    let call_number = req.call_number.unwrap_or(1);
    if !(1..=2).contains(&call_number) {
        return Err(invalid("call_number must be 1 or 2"));
    }

    let site_id = &caller.site_id;
    let now = state.now();

    let mut client = match state.db_pool() {
        Some(pool) => Some(
            pool.get()
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?,
        ),
        None => None,
    };

    let tx = match client.as_mut() {
        Some(client) => {
            let tx = client
                .transaction()
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            let site =
                crate::db::base::require_id("site", site_id).map_err(|e| invalid(e.to_string()))?;
            crate::db::tenant_guard::tx_bind_tenant(&tx, site)
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            lock_site_period_lifecycle(&tx, site)
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            state
                .reload_from_db()
                .await
                .map_err(FinanceError::Unavailable)?;
            Some(tx)
        }
        None => None,
    };

    if let Some(transaction) = &tx {
        let site = crate::db::base::require_id("site", site_id).map_err(invalid)?;
        crate::db::management_term_repository::lock_election_in_tx(transaction, site)
            .await
            .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
    }
    let election_seen =
        crate::services::management_term_service::site_terms(state, site_id).await?;

    {
        let accountable =
            crate::services::management_term_service::accountable(state, site_id, fiscal_year)
                .await?;
        if req.election.is_some()
            && !accountable
                .iter()
                .any(|term| term.role == Role::SiteManager)
        {
            return Err(conflict(
                "Record the fiscal year's accountable management before recording an election",
            ));
        }
        if req.outcome == AssemblyDecisionOutcome::Approved
            && req.manager_releases.iter().any(|release| !release.released)
        {
            return Err(conflict(
                "A fiscal year cannot be locked when a manager's release was refused (TM-9)",
            ));
        }
        for (index, release) in req.manager_releases.iter().enumerate() {
            if release.manager_user_id.trim().is_empty()
                || req.manager_releases[..index].iter().any(|previous| {
                    crate::auth::same_id(&previous.manager_user_id, &release.manager_user_id)
                })
            {
                return Err(invalid(
                    "Each manager must have exactly one release decision",
                ));
            }
            if !accountable.iter().any(|term| {
                term.role == Role::SiteManager
                    && crate::auth::same_id(&term.user_id, &release.manager_user_id)
            }) {
                return Err(invalid(
                    "Release decisions must name managers accountable for this fiscal year",
                ));
            }
        }
        if accountable
            .iter()
            .filter(|term| term.role == Role::SiteManager)
            .any(|term| {
                !req.manager_releases
                    .iter()
                    .any(|release| crate::auth::same_id(&term.user_id, &release.manager_user_id))
            })
        {
            return Err(invalid(
                "Record a release decision for every accountable manager",
            ));
        }
    }

    let (
        fiscal_year_id,
        decision_id,
        decision_number,
        decided_on,
        new_book_entry,
        locked_period_ids,
        planned_notifications,
    ) = {
        let inner = state.inner.read().await;
        let year = inner
            .fiscal_years
            .iter()
            .find(|y| crate::auth::same_id(&y.site_id, site_id) && y.year == fiscal_year)
            .ok_or_else(|| not_found("Fiscal year was not found"))?;

        if year.state == FiscalYearState::Locked {
            return Err(conflict(
                "The fiscal year is already locked by the assembly (FY-5)",
            ));
        }
        let transition = match req.outcome {
            AssemblyDecisionOutcome::Approved => FiscalYearTransition::Y4Lock,
            AssemblyDecisionOutcome::Rejected => FiscalYearTransition::Y6Reject,
        };
        year.state.transition(transition).map_err(|_| {
            conflict("Only an AUDITED fiscal year can record an assembly decision (Y4/Y6)")
        })?;

        let today = crate::services::management_term_service::today_for(state, &inner, site_id);
        let expected_book_outcome = match req.outcome {
            AssemblyDecisionOutcome::Approved => "ACCEPTED",
            AssemblyDecisionOutcome::Rejected => "REJECTED",
        };

        let (decision_id, decision_number, decided_on, new_book_entry) = if let Some(existing_id) =
            req.decision_id
        {
            let entry = inner
                .finance
                .decisions
                .iter()
                .find(|d| crate::auth::same_id(&d.site_id, site_id) && d.id == existing_id)
                .ok_or_else(|| not_found("Decisions book entry was not found"))?;
            if entry.outcome != expected_book_outcome {
                return Err(conflict(
                        "The selected decisions book entry outcome does not match the assembly decision",
                    ));
            }
            (entry.id, entry.decision_number, entry.decided_on, None)
        } else {
            let decided_on = req.decided_on.unwrap_or(today);
            if decided_on > today {
                return Err(invalid("decided_on cannot be in the future"));
            }
            let number = next_decision_number(&inner, site_id);
            let title = req
                .title
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(ToString::to_string)
                .unwrap_or_else(|| match req.outcome {
                    AssemblyDecisionOutcome::Approved => {
                        format!("{fiscal_year} mali yılı hesaplarının onayı ve ibrası")
                    }
                    AssemblyDecisionOutcome::Rejected => {
                        format!("{fiscal_year} mali yılı hesaplarının reddi")
                    }
                });
            let text = req
                .text
                .as_deref()
                .or(req.notes.as_deref())
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(ToString::to_string)
                .unwrap_or_else(|| title.clone());
            let entry = AssemblyDecision {
                id: inner
                    .finance
                    .decisions
                    .iter()
                    .map(|d| d.id)
                    .max()
                    .unwrap_or(0)
                    + 1,
                site_id: site_id.to_string(),
                meeting_id: None,
                decision_number: number,
                decided_on,
                title,
                text,
                outcome: expected_book_outcome.to_string(),
                rule: "RECORDED".to_string(),
                yes_count: 0,
                no_count: 0,
                abstain_count: 0,
                yes_land_share: 0,
                total_land_share: 0,
                linked_budget_id: None,
                attachment_ref: None,
                recorded_by: caller.actor(),
                created_at: now,
            };
            (entry.id, number, decided_on, Some(entry))
        };

        let mut locked_period_ids = Vec::new();
        if req.outcome == AssemblyDecisionOutcome::Approved {
            for period in inner.dues_periods.iter().filter(|p| {
                crate::auth::same_id(&p.site_id, site_id)
                    && BillingPeriod::parse(&p.period_name).ok().is_some_and(|m| {
                        let day = m.first_day();
                        day >= year.start_date && day <= year.end_date
                    })
            }) {
                period
                    .status
                    .transition(PeriodTransition::Lock)
                    .map_err(|_| {
                        conflict(
                        "All billing months in the fiscal year must be CLOSED before locking (T7)",
                    )
                    })?;
                locked_period_ids.push(period.id.clone());
            }
        }

        let (event, subject, body) = match req.outcome {
            AssemblyDecisionOutcome::Approved => (
                PeriodNotificationEvent::YearLocked,
                format!("{fiscal_year} mali yılı kilitlendi"),
                format!(
                    "{fiscal_year} mali yılı genel kurul kararı (#{decision_number}) ile onaylandı ve kilitlendi (Y4)."
                ),
            ),
            AssemblyDecisionOutcome::Rejected => (
                PeriodNotificationEvent::YearAssemblyRejected,
                format!("{fiscal_year} genel kurul onaylamadı"),
                format!(
                    "{fiscal_year} mali yılı hesapları genel kurul kararı (#{decision_number}) ile reddedildi (Y6)."
                ),
            ),
        };
        let ref_key = format!("{fiscal_year}:decision:{decision_number}");
        let planned_notifications = prepare_role_notifications(
            &inner,
            site_id,
            event,
            RoleNotificationPayload {
                today: crate::services::management_term_service::today_for(state, &inner, site_id),
                reference_key: &ref_key,
                subject: &subject,
                body: &body,
                requester_ref: None,
                closer_ref: None,
            },
        );

        (
            year.id.clone(),
            decision_id,
            decision_number,
            decided_on,
            new_book_entry,
            locked_period_ids,
            planned_notifications,
        )
    };

    let notes = req
        .notes
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string);

    let (election, handover) = if let Some(input) = &req.election {
        let mut managers = input.manager_user_ids.clone();
        let mut auditors = input.auditor_user_ids.clone();
        for ids in [&mut managers, &mut auditors] {
            ids.sort();
            ids.dedup();
        }
        let inner = state.inner.read().await;
        let today = crate::services::management_term_service::today_for(state, &inner, site_id);
        let terms = crate::services::management_term_service::prepare_election(
            &inner,
            site_id,
            &election_seen,
            &managers,
            &auditors,
            decided_on,
            decision_number,
            input.handover_days,
            today,
        )?;
        // The election at the year-end assembly hands the year over (TM-6).
        let handover = management_handover_service::plan(
            &inner,
            &management_handover_service::HandoverContext {
                site_id,
                kind: crate::models::HandoverKind::YearEnd,
                fiscal_year: Some(fiscal_year),
                date: decided_on,
                decision_number,
                seen: &election_seen,
                managers: &managers,
                actor: &caller.actor(),
                now,
            },
        );
        (Some(terms), handover)
    } else {
        (None, None)
    };

    let adoption = match &req.budget {
        Some(input) => {
            let house_types = crate::services::unit_store::unit_store(state)
                .get_house_types_for_site(site_id)
                .await
                .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
            let inner = state.inner.read().await;
            let year_end = inner
                .fiscal_years
                .iter()
                .find(|y| crate::auth::same_id(&y.site_id, site_id) && y.year == fiscal_year)
                .map(|y| y.end_date)
                .ok_or_else(|| not_found("Fiscal year was not found"))?;
            Some(assembly_budget_service::plan_adoption(
                &inner,
                &AdoptionContext {
                    site_id,
                    year_end,
                    decision_number,
                    decided_on,
                    today: crate::services::management_term_service::today_for(
                        state, &inner, site_id,
                    ),
                    now,
                    actor: &caller.actor(),
                    house_types: &house_types,
                },
                input,
            )?)
        }
        None => None,
    };

    let mut persisted_book_entry = new_book_entry;
    if let (Some(entry), Some(plan)) = (persisted_book_entry.as_mut(), &adoption) {
        entry.linked_budget_id = Some(plan.budget_id.clone());
    }
    let mut record = FiscalYearAssemblyDecision {
        id: format!("{site_id}:{fiscal_year}:{}", now.timestamp_millis()),
        site_id: site_id.to_string(),
        fiscal_year_id: fiscal_year_id.clone(),
        fiscal_year,
        decision_id,
        decision_number,
        outcome: req.outcome,
        decided_on,
        call_number,
        notes,
        manager_releases: req.manager_releases,
        adopted_budget: adoption.as_ref().map(|plan| plan.adopted.clone()),
        recorded_by: caller.actor(),
        recorded_at: now,
    };

    let mut charge_ids = Vec::new();
    let mut correction_ids = Vec::new();
    if let Some(tx) = tx {
        if let Some(ref mut entry) = persisted_book_entry {
            let db_dec_id = insert_decisions_book_entry_in_tx(&tx, entry).await?;
            entry.id = db_dec_id;
            record.decision_id = db_dec_id;
        }
        if let Some(terms) = &election {
            let site = crate::db::base::require_id("site", site_id).map_err(invalid)?;
            let saved = crate::db::management_term_repository::save_election_in_tx(
                &tx,
                site,
                &election_seen,
                terms,
                &caller.actor(),
            )
            .await
            .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
            if !saved {
                return Err(conflict("Another election was just recorded; please retry"));
            }
            if let Some(handover) = &handover {
                crate::db::management_handover_repository::insert_in_tx(&tx, site, handover)
                    .await
                    .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
            }
        }
        if let Some(plan) = &adoption {
            let site = crate::db::base::require_id("site", site_id).map_err(invalid)?;
            let saved = crate::db::assembly_budget_repository::save_adoption_in_tx(&tx, site, plan)
                .await
                .map_err(|error| FinanceError::Unavailable(error.to_string()))?;
            charge_ids = saved.charge_ids;
            correction_ids = saved.correction_ids;
        }
        let persisted_id = save_assembly_decision_in_tx(
            &tx,
            &caller.user_id,
            caller.role.as_str(),
            &record,
            &locked_period_ids,
            request_id,
        )
        .await?;
        record.id = persisted_id;
        tx.commit()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
    }

    let credited_units: Vec<String> = adoption
        .iter()
        .flat_map(|plan| &plan.credits)
        .filter(|credit| credit.plan.advance_credit > rust_decimal::Decimal::ZERO)
        .map(|credit| credit.correction.unit_id.clone())
        .collect();

    {
        let mut inner = state.inner.write().await;
        if state.db_pool().is_none()
            && !inner
                .management_terms
                .iter()
                .filter(|term| crate::auth::same_id(&term.site_id, site_id))
                .eq(election_seen.iter())
        {
            return Err(conflict("Another election was just recorded; please retry"));
        }
        if let Some(terms) = election {
            crate::services::management_term_service::replace_site_terms(
                &mut inner, site_id, terms,
            );
            if let (None, Some(handover)) = (state.db_pool(), handover) {
                management_handover_service::store_in_memory(&mut inner, handover);
            }
        }
        if let Some(plan) = adoption {
            let today = crate::services::management_term_service::today_for(state, &inner, site_id);
            assembly_budget_service::apply_to_memory(
                &mut inner,
                plan,
                &charge_ids,
                &correction_ids,
                today,
            );
        }
        if let Some(entry) = persisted_book_entry {
            inner.finance.decisions.push(entry);
        }
        inner.fiscal_year_assembly_decisions.push(record.clone());
        if let Some(year) = inner
            .fiscal_years
            .iter_mut()
            .find(|y| crate::auth::same_id(&y.site_id, site_id) && y.year == fiscal_year)
        {
            match req.outcome {
                AssemblyDecisionOutcome::Approved => {
                    year.state = FiscalYearState::Locked;
                    year.rejection_flag = false;
                    crate::services::fiscal_year_pack_service::finalize_latest_draft(
                        &mut inner,
                        site_id,
                        fiscal_year,
                        &record.recorded_by,
                        now,
                    );
                }
                AssemblyDecisionOutcome::Rejected => {
                    year.rejection_flag = true;
                }
            }
        }
        if req.outcome == AssemblyDecisionOutcome::Approved {
            for period in inner.dues_periods.iter_mut().filter(|p| {
                crate::auth::same_id(&p.site_id, site_id) && locked_period_ids.contains(&p.id)
            }) {
                period.status = DuesPeriodStatus::Locked;
            }
        }
    }

    // The decision stands even if offsetting a credited advance fails.
    for unit_id in credited_units {
        let scope = OffsetScope::Unit {
            site_id,
            unit_id: &unit_id,
        };
        if let Err(error) = settle_advances(state, scope).await {
            tracing::warn!(site_id = %site_id, unit_id = %unit_id, %error, "advance offset after a budget adjustment failed");
        }
    }
    deliver_prepared_notifications(state, planned_notifications).await;
    Ok(record)
}
