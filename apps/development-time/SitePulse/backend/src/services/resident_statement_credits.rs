//! Approved accrual corrections and their advance credits for one statement.

use rust_decimal::Decimal;

use crate::models::{
    AccrualCorrection, IndependentUnit, StatementAdvanceCredit, StatementCorrection,
    CORRECTION_REISSUE, CORRECTION_SPLIT_REISSUE, REQUEST_APPROVED,
};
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
