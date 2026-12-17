//! Handover of a management term (#1010, TM-6, TM-7, TM-8).
//!
//! Every election of a manager records a handover: a snapshot of the books at
//! the election date, and the outgoing and incoming managers who each
//! acknowledge it. The election recorded with the year-end assembly decision
//! produces a `YEAR_END` handover; one recorded on its own is a mid-term
//! change and produces an `INTERIM` handover that leaves the year open.

use crate::{
    authorization::{same_site, SiteId},
    db::management_handover_repository as repo,
    models::{
        HandoverAdvance, HandoverDebtor, HandoverDocument, HandoverItem, HandoverKind,
        HandoverParty, HandoverSide, HandoverSnapshot, ManagementHandover, ManagementHandoverView,
        ManagementHandoversResponse, ManagementTermRecord, Role, User, EXPENSE_PENDING,
        PLAN_ACTIVE, REQUEST_PENDING,
    },
    services::{
        accounting_service::book_lines,
        finance_common::{label_of, local_date, Caller, FinanceResult},
        fiscal_year_snapshot::{advance_offsets, year_figures},
        management_term_service::{holders_on, year_of},
    },
    state::{AppState, AppStateInner},
};
use chrono::{DateTime, Datelike, NaiveDate, Utc};
use rust_decimal::Decimal;
use sitepulse_domain::domain::{double_entry as de, FinanceError};

/// Case statuses after which nothing is left to hand over.
const CASE_DONE: [&str; 2] = ["COLLECTED", "WRITTEN_OFF"];

fn unavailable(error: impl std::fmt::Display) -> FinanceError {
    FinanceError::Unavailable(error.to_string())
}

/// What a handover is made from.
pub(crate) struct HandoverContext<'a> {
    pub site_id: &'a str,
    pub kind: HandoverKind,
    /// The year the assembly decision closes, for a `YEAR_END` handover.
    pub fiscal_year: Option<i32>,
    /// The election date: the day the incoming term starts.
    pub date: NaiveDate,
    pub decision_number: i32,
    /// The terms recorded before the election.
    pub seen: &'a [ManagementTermRecord],
    /// The managers the election names.
    pub managers: &'a [String],
    pub actor: &'a str,
    pub now: DateTime<Utc>,
}

/// The managers in office the day before `date`: the elected ones once the
/// site records terms, otherwise the accounts holding the role (TM-2).
pub(crate) fn outgoing_managers(
    inner: &AppStateInner,
    site_id: &str,
    seen: &[ManagementTermRecord],
    date: NaiveDate,
) -> Vec<String> {
    let day_before = date.pred_opt().unwrap_or(date);
    let mut ids = holders_on(seen, Role::SiteManager, day_before).unwrap_or_else(|| {
        inner
            .users
            .iter()
            .filter(|u| {
                crate::services::profile_service::holds_site_role(
                    inner,
                    u,
                    site_id,
                    Role::SiteManager,
                )
            })
            .map(|u| u.id.clone())
            .collect()
    });
    ids.sort();
    ids.dedup();
    ids
}

fn parties(outgoing: &[String], incoming: &[String]) -> Vec<HandoverParty> {
    let side = |ids: &[String], side: HandoverSide| -> Vec<HandoverParty> {
        ids.iter()
            .map(|id| HandoverParty {
                user_id: id.clone(),
                full_name: String::new(),
                side,
                acknowledged_at: None,
            })
            .collect()
    };
    let mut all = side(outgoing, HandoverSide::Outgoing);
    all.extend(side(incoming, HandoverSide::Incoming));
    all
}

/// The year a mid-term change falls in, as recorded or as the site's start
/// month would give it.
fn year_containing(inner: &AppStateInner, site_id: &str, date: NaiveDate) -> Option<i32> {
    (date.year() - 1..=date.year())
        .filter_map(|number| year_of(inner, site_id, number).map(|(year, _)| year))
        .find(|year| year.start <= date && date <= year.end)
        .map(|year| year.year)
}

/// Works out the handover of an election, without storing it. `None` when the
/// election names no manager: an auditor-only election changes no management.
/// A re-election of the same person still gives one (TM-7).
pub(crate) fn plan(inner: &AppStateInner, ctx: &HandoverContext) -> Option<ManagementHandover> {
    if ctx.managers.is_empty() {
        return None;
    }
    let outgoing = outgoing_managers(inner, ctx.site_id, ctx.seen, ctx.date);
    let mut incoming = ctx.managers.to_vec();
    incoming.sort();
    incoming.dedup();
    let fiscal_year = ctx
        .fiscal_year
        .or_else(|| year_containing(inner, ctx.site_id, ctx.date));
    Some(ManagementHandover {
        id: 0,
        site_id: ctx.site_id.to_string(),
        kind: ctx.kind,
        fiscal_year,
        handover_date: ctx.date,
        decision_number: ctx.decision_number,
        snapshot: capture(inner, ctx.site_id, ctx.date, ctx.now),
        parties: parties(&outgoing, &incoming),
        recorded_by: ctx.actor.to_string(),
        recorded_at: ctx.now,
    })
}

fn item(
    inner: &AppStateInner,
    id: i64,
    unit_id: Option<&str>,
    reference: String,
    status: &str,
    amount: Option<Decimal>,
) -> HandoverItem {
    HandoverItem {
        id,
        unit_id: unit_id.map(ToString::to_string),
        unit_label: unit_id.map(|unit| label_of(inner, unit)),
        reference,
        installments: None,
        status: status.to_string(),
        amount,
    }
}

/// The documents the incoming manager receives.
fn documents(inner: &AppStateInner, site_id: &str) -> Vec<HandoverDocument> {
    let book = &inner.finance;
    let mut documents: Vec<HandoverDocument> = book
        .decisions
        .iter()
        .filter(|d| same_site(&d.site_id, site_id))
        .map(|d| HandoverDocument {
            kind: "DECISION".to_string(),
            reference: d.attachment_ref.clone().unwrap_or_default(),
            title: format!("Karar No {} · {}", d.decision_number, d.title),
            date: Some(d.decided_on),
        })
        .collect();
    documents.extend(
        book.expenses
            .iter()
            .filter(|e| same_site(&e.site_id, site_id))
            .filter_map(|e| {
                Some(HandoverDocument {
                    kind: "EXPENSE_DOCUMENT".to_string(),
                    reference: e.document_ref.clone()?,
                    title: e.invoice_number.clone(),
                    date: Some(e.invoice_date),
                })
            }),
    );
    documents.extend(
        inner
            .fiscal_year_audit_reports
            .iter()
            .filter(|r| same_site(&r.site_id, site_id))
            .map(|r| HandoverDocument {
                kind: "AUDIT_REPORT".to_string(),
                reference: r.id.clone(),
                title: format!("Denetim raporu {}", r.fiscal_year),
                date: None,
            }),
    );
    documents
}

/// What each unit held in advance on `as_of`: the advance its receipts added up
/// to that day, less what offset its debts (the same reading as the year
/// snapshot's unit balances).
///
/// Offsets carry no date of their own, so an advance used after `as_of` against
/// a debt due on or before it still lowers the unit's advance here. The year
/// snapshot has the same limit.
fn advances_on(inner: &AppStateInner, site_id: &str, as_of: NaiveDate) -> Vec<HandoverAdvance> {
    let mut held = std::collections::BTreeMap::<String, Decimal>::new();
    for receipt in inner
        .payment_receipts
        .iter()
        .filter(|r| same_site(&r.site_id, site_id))
        .filter(|r| local_date(inner, site_id, r.issued_at) <= as_of)
    {
        let change = if receipt.payment_channel == crate::models::PaymentChannel::InterLedger {
            -(receipt.allocated_principal + receipt.allocated_penalty)
        } else {
            receipt.allocated_advance
        };
        let sign = if receipt.receipt_type == crate::models::LEDGER_KIND_REVERSAL {
            -Decimal::ONE
        } else {
            Decimal::ONE
        };
        *held.entry(receipt.unit_id.clone()).or_default() += sign * change;
    }
    for (unit_id, offset) in advance_offsets(inner, site_id, as_of) {
        *held.entry(unit_id).or_default() -= offset;
    }
    let mut advances: Vec<HandoverAdvance> =
        held.into_iter()
            .filter(|(unit_id, amount)| {
                *amount > Decimal::ZERO
                    && inner.units.iter().any(|u| {
                        same_site(&u.site_id, site_id) && crate::auth::same_id(&u.id, unit_id)
                    })
            })
            .map(|(unit_id, amount)| HandoverAdvance {
                unit_label: label_of(inner, &unit_id),
                unit_id,
                amount,
            })
            .collect();
    advances.sort_by(|a, b| a.unit_label.cmp(&b.unit_label));
    advances
}

/// Freezes the books on `as_of` and the open work at `now` (TM-6).
pub(crate) fn capture(
    inner: &AppStateInner,
    site_id: &str,
    as_of: NaiveDate,
    now: DateTime<Utc>,
) -> HandoverSnapshot {
    let lines = book_lines(inner, site_id);
    let balance = |account: &str, credit_side: bool| -> Decimal {
        lines
            .iter()
            .filter(|line| line.account == account && line.date <= as_of)
            .map(|line| {
                if credit_side {
                    line.credit - line.debit
                } else {
                    line.debit - line.credit
                }
            })
            .sum()
    };
    let advances = advances_on(inner, site_id, as_of);
    let book = &inner.finance;
    HandoverSnapshot {
        as_of,
        captured_at: now,
        cash_balance: balance(de::CASH, false),
        bank_balance: balance(de::BANK, false),
        advances_total: advances.iter().map(|a| a.amount).sum(),
        open_debts: year_figures(inner, site_id, as_of, as_of)
            .debtors
            .into_iter()
            .map(|d| HandoverDebtor {
                unit_id: d.unit_id,
                unit_label: d.unit_label,
                balance: d.balance,
                oldest_due_date: d.oldest_due_date,
                days_overdue: d.days_overdue,
            })
            .collect(),
        advances,
        pending_corrections: book
            .corrections
            .iter()
            .filter(|c| same_site(&c.site_id, site_id) && c.status == REQUEST_PENDING)
            .map(|c| {
                item(
                    inner,
                    c.id,
                    Some(&c.unit_id),
                    format!("{} · {}", c.kind, c.period),
                    &c.status,
                    Some(c.amount),
                )
            })
            .collect(),
        disputes: book
            .disputes
            .iter()
            .filter(|d| same_site(&d.site_id, site_id) && d.status == crate::models::DISPUTE_OPEN)
            .map(|d| {
                item(
                    inner,
                    d.id,
                    Some(&d.unit_id),
                    d.reason.clone(),
                    &d.status,
                    None,
                )
            })
            .collect(),
        collection_cases: book
            .cases
            .iter()
            .filter(|c| same_site(&c.site_id, site_id) && !CASE_DONE.contains(&c.status.as_str()))
            .map(|c| {
                item(
                    inner,
                    c.id,
                    Some(&c.unit_id),
                    c.due_ids.join(", "),
                    &c.status,
                    Some(c.opened_amount),
                )
            })
            .collect(),
        payment_plans: book
            .plans
            .iter()
            .filter(|p| same_site(&p.site_id, site_id) && p.status == PLAN_ACTIVE)
            .map(|p| HandoverItem {
                installments: Some(p.installment_count),
                ..item(
                    inner,
                    p.id,
                    Some(&p.unit_id),
                    String::new(),
                    &p.status,
                    Some(p.total_amount),
                )
            })
            .collect(),
        expenses_awaiting_approval: book
            .expenses
            .iter()
            .filter(|e| same_site(&e.site_id, site_id) && e.status == EXPENSE_PENDING)
            .map(|e| {
                item(
                    inner,
                    e.id,
                    None,
                    e.invoice_number.clone(),
                    &e.status,
                    Some(e.total_amount),
                )
            })
            .collect(),
        documents: documents(inner, site_id),
    }
}

/// Keeps the handover in the in-memory read model, assigning its id.
pub(crate) fn store_in_memory(inner: &mut AppStateInner, mut handover: ManagementHandover) {
    handover.id = inner
        .management_handovers
        .iter()
        .map(|h| h.id)
        .max()
        .unwrap_or(0)
        + 1;
    inner.management_handovers.push(handover);
}

fn view(inner: &AppStateInner, mut handover: ManagementHandover) -> ManagementHandoverView {
    for party in &mut handover.parties {
        party.full_name = inner
            .users
            .iter()
            .find(|u| crate::auth::same_id(&u.id, &party.user_id))
            .map(|u| u.full_name.clone())
            .unwrap_or_default();
    }
    let acknowledged = handover.is_acknowledged();
    ManagementHandoverView {
        handover,
        acknowledged,
    }
}

async fn site_handovers(state: &AppState, site_id: &str) -> FinanceResult<Vec<ManagementHandover>> {
    if let (Some(pool), Ok(site)) = (state.db_pool(), SiteId::parse(site_id)) {
        return repo::site_handovers(pool, site.as_i64())
            .await
            .map_err(unavailable);
    }
    let mut all: Vec<ManagementHandover> = state
        .inner
        .read()
        .await
        .management_handovers
        .iter()
        .filter(|h| same_site(&h.site_id, site_id))
        .cloned()
        .collect();
    all.sort_by_key(|h| std::cmp::Reverse((h.handover_date, h.id)));
    Ok(all)
}

/// The site's handovers, newest first. An account out of office sees only the
/// handovers that name it (TM-3), and an auditor out of office none (TM-4).
///
/// # Errors
/// [`FinanceError::Unavailable`] when they cannot be read and
/// [`FinanceError::Forbidden`] for an auditor out of office.
pub async fn list(state: &AppState, caller: &Caller) -> FinanceResult<ManagementHandoversResponse> {
    let site_id = caller.site_id.as_str();
    let mut handovers = site_handovers(state, site_id).await?;
    let terms = crate::services::management_term_service::site_terms(state, site_id).await?;
    let out_of_office = crate::services::management_term_service::limited_to_years(
        state,
        &terms,
        site_id,
        &caller.user_id,
        caller.role,
    )
    .await
    .is_some();
    if out_of_office {
        if caller.role != Role::SiteManager {
            return Err(FinanceError::Forbidden(
                "An account out of office cannot read the handovers".to_string(),
            ));
        }
        handovers.retain(|h| {
            h.parties
                .iter()
                .any(|p| crate::auth::same_id(&p.user_id, &caller.user_id))
        });
    }
    let inner = state.inner.read().await;
    Ok(ManagementHandoversResponse {
        handovers: handovers.into_iter().map(|h| view(&inner, h)).collect(),
    })
}

/// A person named on the handover acknowledges it for every side they hold.
/// Doing it again changes nothing.
///
/// # Errors
/// [`FinanceError::NotFound`] for an unknown handover and
/// [`FinanceError::Forbidden`] for anyone not named on it.
pub async fn acknowledge(
    state: &AppState,
    caller: &Caller,
    handover_id: i64,
) -> FinanceResult<ManagementHandoverView> {
    let site_id = caller.site_id.as_str();
    let missing = || FinanceError::NotFound("Handover was not found".to_string());
    let current = site_handovers(state, site_id)
        .await?
        .into_iter()
        .find(|h| h.id == handover_id)
        .ok_or_else(missing)?;
    if !current
        .parties
        .iter()
        .any(|p| crate::auth::same_id(&p.user_id, &caller.user_id))
    {
        return Err(FinanceError::Forbidden(
            "Only the outgoing and incoming managers acknowledge a handover".to_string(),
        ));
    }
    let now = state.clock.now();
    if let (Some(pool), Ok(site), Some(user)) = (
        state.db_pool(),
        SiteId::parse(site_id),
        crate::db::parse_id_to_i64(&caller.user_id),
    ) {
        repo::acknowledge(pool, site.as_i64(), handover_id, user, now)
            .await
            .map_err(unavailable)?;
    }
    if let Some(stored) = state
        .inner
        .write()
        .await
        .management_handovers
        .iter_mut()
        .find(|h| h.id == handover_id && same_site(&h.site_id, site_id))
    {
        for party in stored
            .parties
            .iter_mut()
            .filter(|p| crate::auth::same_id(&p.user_id, &caller.user_id))
            .filter(|p| p.acknowledged_at.is_none())
        {
            party.acknowledged_at = Some(now);
        }
    }
    tracing::info!(
        site_id = %site_id,
        handover_id,
        "MANAGEMENT_HANDOVER_ACKNOWLEDGED"
    );
    let updated = site_handovers(state, site_id)
        .await?
        .into_iter()
        .find(|h| h.id == handover_id)
        .ok_or_else(missing)?;
    Ok(view(&*state.inner.read().await, updated))
}

/// The sites where `user` still has to acknowledge a handover as the outgoing
/// manager, who keeps access to those handovers until they have (TM-3). The
/// incoming manager is in office from the election date and needs no such
/// access.
pub(crate) async fn pending_sites(state: &AppState, user: &User) -> Vec<String> {
    if let (Some(pool), Some(id)) = (state.db_pool(), crate::db::parse_id_to_i64(&user.id)) {
        return repo::pending_sites(pool, id).await.unwrap_or_else(|error| {
            tracing::error!(error = %error, "Pending handovers could not be read");
            Vec::new()
        });
    }
    let inner = state.inner.read().await;
    let mut sites: Vec<String> = inner
        .management_handovers
        .iter()
        .filter(|h| {
            h.parties.iter().any(|p| {
                p.side == HandoverSide::Outgoing
                    && p.acknowledged_at.is_none()
                    && crate::auth::same_id(&p.user_id, &user.id)
            })
        })
        .map(|h| h.site_id.clone())
        .collect();
    sites.sort();
    sites.dedup();
    sites
}

/// Ends the outgoing `SITE_MANAGER` handover overlap early (`ends_before = today`)
/// when an active incoming `SITE_MANAGER` completes the takeover.
pub async fn complete_handover(
    state: &AppState,
    caller: &Caller,
    target_user_id: Option<String>,
) -> FinanceResult<crate::models::ManagementTermsResponse> {
    use crate::services::management_term_service as terms;

    let site_id = caller.site_id.as_str();
    let seen = terms::site_terms(state, site_id).await?;
    let today = terms::today(state, site_id).await;
    let caller_is_open_manager = seen.iter().any(|t| {
        t.role == Role::SiteManager
            && crate::auth::same_id(&t.user_id, &caller.user_id)
            && terms::in_force(t, today)
            && t.ends_before.is_none()
    });
    if !caller_is_open_manager {
        return Err(FinanceError::Forbidden(
            "Only an active incoming site manager can complete the handover".to_string(),
        ));
    }

    let mut updated_terms = seen.clone();
    let mut revoked_user_ids = Vec::new();
    for record in updated_terms.iter_mut() {
        if record.role != Role::SiteManager
            || !terms::in_force(record, today)
            || crate::auth::same_id(&record.user_id, &caller.user_id)
            || record.ends_before.is_none_or(|end| end <= today)
        {
            continue;
        }
        if let Some(target) = target_user_id.as_deref() {
            if !crate::auth::same_id(&record.user_id, target) {
                continue;
            }
        }
        if today <= record.starts_on {
            return Err(FinanceError::Conflict(
                "Cannot end a management term on or before its start date".to_string(),
            ));
        }
        record.ends_before = Some(today);
        revoked_user_ids.push(record.user_id.clone());
    }
    if revoked_user_ids.is_empty() {
        return Err(FinanceError::NotFound(
            "No active outgoing manager handover was found".to_string(),
        ));
    }

    if let (Some(pool), Ok(site)) = (state.db_pool(), SiteId::parse(site_id)) {
        let saved = crate::db::management_term_repository::save_election(
            pool,
            site.as_i64(),
            &seen,
            &updated_terms,
            &caller.actor(),
        )
        .await
        .map_err(unavailable)?;
        if !saved {
            return Err(terms::concurrent_election());
        }
        terms::replace_site_terms(&mut *state.inner.write().await, site_id, updated_terms);
    } else {
        let mut inner = state.inner.write().await;
        let current = inner
            .management_terms
            .iter()
            .filter(|t| same_site(&t.site_id, site_id));
        if !current.eq(seen.iter()) {
            return Err(terms::concurrent_election());
        }
        terms::replace_site_terms(&mut inner, site_id, updated_terms);
    }

    tracing::info!(
        site_id = %site_id,
        actor = %caller.user_id,
        revoked_count = revoked_user_ids.len(),
        revoked_user_ids = ?revoked_user_ids,
        "MANAGEMENT_HANDOVER_COMPLETED"
    );
    terms::describe(state, site_id).await
}

#[cfg(test)]
mod tests {
    use super::parties;
    use crate::models::HandoverSide;

    #[test]
    fn when_the_same_person_is_re_elected_then_they_acknowledge_both_sides() {
        let all = parties(&["7".to_string()], &["7".to_string()]);
        let sides: Vec<_> = all.iter().map(|p| p.side).collect();
        assert_eq!(sides, [HandoverSide::Outgoing, HandoverSide::Incoming]);
    }

    #[test]
    fn when_the_site_had_no_manager_then_only_the_incoming_side_remains() {
        let all = parties(&[], &["9".to_string()]);
        assert_eq!(all.len(), 1);
        assert_eq!(all[0].side, HandoverSide::Incoming);
    }
}
