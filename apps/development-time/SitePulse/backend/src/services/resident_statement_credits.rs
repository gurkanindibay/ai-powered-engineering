//! Approved accrual corrections and their advance credits for one statement.

use rust_decimal::Decimal;

use chrono::NaiveDate;

use crate::authorization::StatementAccess;
use crate::models::{
    AccrualCorrection, IndependentUnit, StatementAdvanceCredit, StatementCorrection,
    StatementPendingChange, CORRECTION_CANCEL, CORRECTION_CREDIT_NOTE, CORRECTION_REISSUE,
    CORRECTION_SPLIT_REISSUE, REQUEST_APPROVED, REQUEST_PENDING,
};
use crate::services::dues_ledger;
use crate::services::resident_statement::due_debtors;
use crate::services::DuesCalculationService;
use crate::state::AppStateInner;

/// The persons liable for the liability `due_id`, including its joint owners.
pub(super) fn due_liable_persons(inner: &AppStateInner, due_id: &str) -> Vec<i64> {
    let mut persons: Vec<i64> = Vec::new();
    if let Some(due) = inner
        .dues
        .iter()
        .find(|due| crate::auth::same_id(&due.id, due_id))
        .and_then(|due| due.liable_person_id)
    {
        persons.push(due);
    }
    for (joint_due_id, owners) in &inner.joint_liability_owners {
        if !crate::auth::same_id(joint_due_id, due_id) {
            continue;
        }
        for owner in owners {
            if !persons.contains(&owner.person_id) {
                persons.push(owner.person_id);
            }
        }
    }
    persons
}

/// Every person a correction concerns: the liability it corrected, the
/// liabilities it replaced and the person each replacement share belongs to.
/// A correction that cannot be attributed to any person belongs to nobody.
fn correction_persons(
    inner: &AppStateInner,
    correction: &crate::models::AccrualCorrection,
) -> Vec<i64> {
    let mut persons = due_liable_persons(inner, &correction.due_id);
    let mut extra: Vec<i64> = Vec::new();
    if let Some(due_id) = &correction.replacement_due_id {
        extra.extend(due_liable_persons(inner, due_id));
    }
    for due_id in &correction.replacement_due_ids {
        extra.extend(due_liable_persons(inner, due_id));
    }
    for share in &correction.replacement_shares {
        extra.extend(share.liable_person_id);
    }
    for person in extra {
        if !persons.contains(&person) {
            persons.push(person);
        }
    }
    persons
}

/// Approved corrections visible to the viewer and the advance credits they made.
pub(super) fn corrections_and_credits(
    inner: &AppStateInner,
    unit: &IndependentUnit,
    viewer: Option<&str>,
    viewer_person_id: Option<i64>,
) -> (Vec<StatementCorrection>, Vec<StatementAdvanceCredit>) {
    let visible: Vec<&AccrualCorrection> = inner
        .finance
        .corrections
        .iter()
        .filter(|c| c.status == REQUEST_APPROVED && crate::auth::same_id(&c.unit_id, &unit.id))
        .filter(|c| match (viewer, viewer_person_id) {
            (None, _) => true,
            (Some(_), Some(person_id)) => correction_persons(inner, c).contains(&person_id),
            (Some(_), None) => false,
        })
        .collect();
    let mut corrections: Vec<StatementCorrection> = visible
        .iter()
        .map(|c| StatementCorrection {
            correction_id: c.id,
            period: c.period.clone(),
            kind: c.kind.clone(),
            original_amount: c.principal_before.unwrap_or(c.amount),
            credited_amount: if c.kind == CORRECTION_REISSUE || c.kind == CORRECTION_SPLIT_REISSUE {
                c.principal_before.unwrap_or_default()
            } else {
                c.amount
            },
            reason: c.reason.clone(),
            decided_at: c.decided_at,
        })
        .collect();
    corrections.sort_by_key(|c| std::cmp::Reverse(c.correction_id));
    let mut advance_credits: Vec<StatementAdvanceCredit> = visible
        .iter()
        .filter_map(|c| {
            let amount = c.advance_credited.unwrap_or_default();
            (amount > Decimal::ZERO).then(|| StatementAdvanceCredit {
                reference: format!("KOR-{}", c.id),
                period: c.period.clone(),
                debtor_type: c.debtor_type.clone(),
                amount,
                credited_at: c.decided_at,
            })
        })
        .collect();
    advance_credits.sort_by_key(|c| std::cmp::Reverse(c.credited_at));
    (corrections, advance_credits)
}

/// Waivers and corrections of this unit still waiting for approval, limited to
/// the same sections the viewer may read. Historical access never exposes a
/// pending request. With no linked person, adjustments fall back to the
/// viewer's current role while corrections require a linked person and hide.
pub(super) fn pending_changes(
    inner: &AppStateInner,
    unit: &IndependentUnit,
    viewer: Option<&str>,
    viewer_person_id: Option<i64>,
    access: StatementAccess,
    today: NaiveDate,
) -> Vec<StatementPendingChange> {
    if viewer.is_some() && access != StatementAccess::Current {
        return Vec::new();
    }
    let mut pending: Vec<(StatementPendingChange, String)> = Vec::new();
    for adjustment in inner
        .finance
        .adjustments
        .iter()
        .filter(|a| a.status == REQUEST_PENDING && crate::auth::same_id(&a.unit_id, &unit.id))
    {
        let Some(due) = inner
            .dues
            .iter()
            .find(|due| crate::auth::same_id(&due.id, &adjustment.due_id))
        else {
            continue;
        };
        let allowed = match viewer {
            None => true,
            Some(role) => {
                let persons = due_debtors(inner, &adjustment.due_id);
                if persons.is_empty() {
                    due.debtor_type.as_str() == role
                } else {
                    viewer_person_id.is_some_and(|person_id| persons.contains(&person_id))
                }
            }
        };
        if !allowed {
            continue;
        }
        pending.push((
            StatementPendingChange {
                id: adjustment.id,
                kind: adjustment.kind.clone(),
                period: due.period.clone(),
                debtor_type: due.debtor_type.as_str().to_string(),
                amount: adjustment.amount,
                reason: adjustment.reason.clone(),
                estimated_reduction: adjustment.amount,
            },
            adjustment.due_id.clone(),
        ));
    }
    for correction in inner
        .finance
        .corrections
        .iter()
        .filter(|c| c.status == REQUEST_PENDING && crate::auth::same_id(&c.unit_id, &unit.id))
    {
        let allowed = match (viewer, viewer_person_id) {
            (None, _) => true,
            (Some(_), Some(person_id)) => {
                correction_persons(inner, correction).contains(&person_id)
            }
            (Some(_), None) => false,
        };
        if !allowed {
            continue;
        }
        let due = inner
            .dues
            .iter()
            .find(|due| crate::auth::same_id(&due.id, &correction.due_id));
        let estimated_reduction = match correction.kind.as_str() {
            CORRECTION_CANCEL | CORRECTION_CREDIT_NOTE => correction.amount,
            CORRECTION_REISSUE => {
                let before = correction
                    .principal_before
                    .or_else(|| due.map(|due| due.principal_amount))
                    .unwrap_or(correction.amount);
                (before - correction.amount).max(Decimal::ZERO)
            }
            _ => Decimal::ZERO,
        };
        pending.push((
            StatementPendingChange {
                id: correction.id,
                kind: correction.kind.clone(),
                period: correction.period.clone(),
                debtor_type: correction.debtor_type.clone(),
                amount: correction.amount,
                reason: correction.reason.clone(),
                estimated_reduction,
            },
            correction.due_id.clone(),
        ));
    }
    pending.sort_by(|(a, _), (b, _)| {
        a.period
            .cmp(&b.period)
            .then_with(|| a.kind.cmp(&b.kind))
            .then_with(|| a.id.cmp(&b.id))
    });
    // Two requests on the same liability cannot lower it by more than it owes.
    let mut reduced_by_due = std::collections::HashMap::<String, Decimal>::new();
    let mut capped = Vec::with_capacity(pending.len());
    for (mut change, due_id) in pending {
        if let Some(due) = inner
            .dues
            .iter()
            .find(|due| crate::auth::same_id(&due.id, &due_id))
        {
            let open = dues_ledger::outstanding(
                &DuesCalculationService::new().calculate_delay_penalty(due.clone(), today),
            )
            .max(Decimal::ZERO);
            let already = reduced_by_due
                .get(&due_id)
                .copied()
                .unwrap_or(Decimal::ZERO);
            let room = (open - already).max(Decimal::ZERO);
            let applied = change.estimated_reduction.min(room);
            change.estimated_reduction = applied;
            reduced_by_due.insert(due_id, already + applied);
        }
        capped.push(change);
    }
    capped
}
