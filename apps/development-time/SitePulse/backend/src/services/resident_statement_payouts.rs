//! Exit refunds paid from a unit's advance, for the account statement.

use crate::models::{IndependentUnit, StatementAdvancePayout};
use crate::state::AppStateInner;

/// The unit's paid refunds, newest first. A resident reads only refunds paid to
/// them; site staff (no `viewer` role) read all.
pub(super) fn advance_payouts(
    inner: &AppStateInner,
    unit: &IndependentUnit,
    viewer: Option<&str>,
    viewer_person_id: Option<i64>,
) -> Vec<StatementAdvancePayout> {
    let mut payouts: Vec<StatementAdvancePayout> = inner
        .finance
        .exit_payouts
        .iter()
        .filter(|s| crate::auth::same_id(&s.unit_id, &unit.id))
        .filter(|s| {
            viewer.is_none()
                || viewer_person_id.is_some_and(|person| {
                    s.beneficiary_person_id.as_deref() == Some(person.to_string().as_str())
                })
        })
        .map(|s| StatementAdvancePayout {
            debtor_type: s.source_debtor.clone(),
            amount: s.amount,
            paid_at: s.decided_at,
            payment_reference: s.payment_reference.clone(),
        })
        .collect();
    payouts.sort_by_key(|p| std::cmp::Reverse(p.paid_at));
    payouts
}

#[cfg(test)]
mod tests {
    use chrono::Utc;
    use rust_decimal::Decimal;

    use super::advance_payouts;
    use crate::models::AdvanceExitSettlement;
    use crate::state::AppStateInner;

    // covers: SC-11-05-99
    #[test]
    fn a_paid_exit_refund_is_listed_for_staff_and_its_beneficiary_only() {
        let mut inner = AppStateInner::new();
        let unit = inner.units[0].clone();
        inner.finance.exit_payouts.push(AdvanceExitSettlement {
            id: 1,
            site_id: unit.site_id.clone(),
            unit_id: unit.id.clone(),
            unit_label: String::new(),
            request_key: "refund-1".into(),
            kind: "PAYOUT".into(),
            source_debtor: "TENANT".into(),
            target_debtor: None,
            amount: Decimal::new(37750, 2),
            beneficiary_name: "Departing Tenant".into(),
            beneficiary_person_id: Some("7".into()),
            note: None,
            requested_by: "manager".into(),
            status: "APPROVED".into(),
            decided_by: Some("accountant".into()),
            decided_at: Some(Utc::now()),
            decision_note: None,
            payment_reference: Some("bank-1".into()),
            self_approved: false,
            created_at: Utc::now(),
        });

        let staff = advance_payouts(&inner, &unit, None, None);
        assert_eq!(staff.len(), 1);
        assert_eq!(staff[0].amount, Decimal::new(37750, 2));
        assert_eq!(staff[0].debtor_type, "TENANT");
        let beneficiary = advance_payouts(&inner, &unit, Some("TENANT"), Some(7));
        assert_eq!(beneficiary, staff);
        assert!(advance_payouts(&inner, &unit, Some("TENANT"), Some(8)).is_empty());
    }
}
