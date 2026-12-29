//! Advance pool deductions shared by unexplained offsets and approved exit payouts.

use std::collections::{BTreeMap, HashMap};

use chrono::NaiveDate;
use rust_decimal::Decimal;

use crate::{
    models::{DuesLiability, REQUEST_APPROVED},
    services::{
        dues_ledger::{DEBTOR_OWNER, DEBTOR_TENANT},
        resident_statement::due_debtors,
    },
    state::AppStateInner,
};

/// Subtracts approved `PAYOUT` exit settlements dated on or before `end` from
/// the per-person/role advance pools.
pub(super) fn apply_exit_payouts<'a>(
    advances: &mut BTreeMap<(&'a str, i64, &'a str), Decimal>,
    inner: &AppStateInner,
    site_id: &str,
    units: &HashMap<&'a str, String>,
    end: NaiveDate,
    unit_holder_person_id: impl Fn(&AppStateInner, &str, &str) -> Option<i64>,
) {
    for payout in inner.finance.exit_payouts.iter().filter(|p| {
        crate::auth::same_id(&p.site_id, site_id)
            && p.status == REQUEST_APPROVED
            && p.kind == "PAYOUT"
            && p.amount > Decimal::ZERO
            && crate::services::finance_common::local_date(
                inner,
                site_id,
                p.decided_at.unwrap_or(p.created_at),
            ) <= end
    }) {
        let Some((&unit_key, _)) = units.get_key_value(payout.unit_id.as_str()) else {
            continue;
        };
        let role_key = if payout.source_debtor == DEBTOR_TENANT {
            DEBTOR_TENANT
        } else {
            DEBTOR_OWNER
        };
        let preferred = payout
            .beneficiary_person_id
            .as_deref()
            .and_then(crate::db::parse_id_to_i64)
            .or_else(|| unit_holder_person_id(inner, unit_key, role_key));
        deduct_from_advance_pool(advances, unit_key, role_key, preferred, payout.amount);
    }
}

/// Charges an unexplained due payment (`paid_end - alloc_by_end`) against the
/// advance pool.
///
/// Key resolution tries `due.liable_person_id`, then the first `due_debtors`
/// entry, then the current unit holder for `due.debtor_type`. When a positive
/// offset exceeds what that person key holds (for instance, when an advance
/// receipt was credited under a different `payer_person_id` or
/// `on_behalf_of_person_id`), any remaining positive offset is deducted across
/// other positive holders in the same `(unit_key, debtor_type)` pool because
/// live advances are tracked per `(unit, role)`. Negative offsets adjust only
/// the resolved due key, and all balances are clamped at zero afterwards.
pub(super) fn charge_unexplained_offset<'a>(
    advances: &mut BTreeMap<(&'a str, i64, &'a str), Decimal>,
    inner: &AppStateInner,
    unit_key: &'a str,
    due: &DuesLiability,
    offset: Decimal,
    unit_holder_person_id: impl Fn(&AppStateInner, &str, &str) -> Option<i64>,
) {
    if offset.is_zero() {
        return;
    }
    let role = due.debtor_type.as_str();
    let preferred = due
        .liable_person_id
        .or_else(|| due_debtors(inner, &due.id).into_iter().next())
        .or_else(|| unit_holder_person_id(inner, unit_key, role));

    if offset < Decimal::ZERO {
        if let Some(pid) = preferred {
            *advances.entry((unit_key, pid, role)).or_default() -= offset;
        }
        return;
    }

    deduct_from_advance_pool(advances, unit_key, role, preferred, offset);
}

/// Deducts a positive `amount` from the `(unit_key, role)` advance pool,
/// preferring `preferred` first and spilling over to other positive holders in
/// the same `(unit_key, role)` pool because live advances are tracked per
/// `(unit, role)`. Any excess below zero is charged to `preferred`.
fn deduct_from_advance_pool<'a>(
    advances: &mut BTreeMap<(&'a str, i64, &'a str), Decimal>,
    unit_key: &'a str,
    role: &'a str,
    preferred: Option<i64>,
    amount: Decimal,
) {
    let mut remaining = amount;
    if let Some(pid) = preferred {
        if let Some(bal) = advances.get_mut(&(unit_key, pid, role)) {
            if *bal > Decimal::ZERO {
                let take = (*bal).min(remaining);
                *bal -= take;
                remaining -= take;
            }
        }
    }
    if remaining > Decimal::ZERO {
        for ((u, p, r), bal) in advances.iter_mut() {
            if *u == unit_key
                && *r == role
                && Some(*p) != preferred
                && *bal > Decimal::ZERO
                && remaining > Decimal::ZERO
            {
                let take = (*bal).min(remaining);
                *bal -= take;
                remaining -= take;
            }
        }
    }
    if remaining > Decimal::ZERO {
        if let Some(pid) = preferred {
            *advances.entry((unit_key, pid, role)).or_default() -= remaining;
        }
    }
}
