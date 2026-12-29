//! The flats a signed-in resident is tied to (#1711).

use chrono::NaiveDate;

use crate::services::resident_statement::{build_statement_for_person, caller_debtor_role};
use crate::state::AppStateInner;

/// The flats of `site_id` the resident no longer holds but has a payment, refund,
/// held advance, or open liability of their own on, so their history stays reachable (#2114, #2173).
pub fn past_units(
    inner: &AppStateInner,
    site_id: &str,
    person_id: i64,
) -> Vec<crate::models::PastUnitDto> {
    let person_ref = format!("person-{person_id}");
    let holds = |holder: &Option<String>| {
        holder.as_deref().is_some_and(|id| {
            id == person_ref
                || crate::auth::find_account(&inner.users, id)
                    .is_some_and(|u| u.person_id == Some(person_id))
        })
    };
    let has_open_debt = |unit_id: &str| {
        inner.dues.iter().any(|due| {
            crate::auth::same_id(&due.unit_id, unit_id)
                && due.status.is_collectable()
                && (due.liable_person_id == Some(person_id)
                    || inner
                        .joint_liability_owners
                        .get(&due.id)
                        .is_some_and(|owners| owners.iter().any(|o| o.person_id == person_id)))
        })
    };
    let mut units: Vec<crate::models::PastUnitDto> = inner
        .units
        .iter()
        .filter(|unit| crate::auth::same_id(&unit.site_id, site_id))
        .filter(|unit| !holds(&unit.owner_user_id) && !holds(&unit.tenant_user_id))
        .filter(|unit| {
            inner.has_paid_history(&unit.id, person_id)
                || has_open_debt(&unit.id)
                || !inner
                    .held_advances_for(&unit.id, Some(person_id), None)
                    .is_empty()
        })
        .map(|unit| crate::models::PastUnitDto {
            unit_id: unit.id.clone(),
            unit_label: inner.unit_label(&unit.block_id, unit.unit_number),
        })
        .collect();
    units.sort_by(|a, b| a.unit_label.cmp(&b.unit_label));
    units
}

/// The flats of `site_id` the resident owns, rents or still owes on, each with
/// what they owe there. Empty for site staff and for a single flat.
pub fn viewer_units(
    inner: &AppStateInner,
    claims: &crate::auth::Claims,
    site_id: &str,
    viewer_person_id: Option<i64>,
    today: NaiveDate,
) -> Vec<crate::models::MyUnitDto> {
    let Some(person_id) = viewer_person_id else {
        return Vec::new();
    };
    if claims.is_site_staff() {
        return Vec::new();
    }
    let person_ref = format!("person-{person_id}");
    let is_viewer = |holder: &Option<String>| {
        holder.as_deref().is_some_and(|id| {
            id == person_ref
                || crate::auth::find_account(&inner.users, id)
                    .is_some_and(|u| u.person_id == Some(person_id))
        })
    };
    // One pass over the dues, not one per unit of the site.
    let owed_unit_ids: Vec<&str> = inner
        .dues
        .iter()
        .filter(|due| due.status.is_collectable() && due.liable_person_id == Some(person_id))
        .map(|due| due.unit_id.as_str())
        .collect();
    let mut units: Vec<crate::models::MyUnitDto> = inner
        .units
        .iter()
        .filter(|unit| crate::auth::same_id(&unit.site_id, site_id))
        .filter(|unit| {
            is_viewer(&unit.owner_user_id)
                || is_viewer(&unit.tenant_user_id)
                || owed_unit_ids
                    .iter()
                    .any(|id| crate::auth::same_id(id, &unit.id))
        })
        .map(|unit| {
            let viewer = caller_debtor_role(inner, claims, unit, viewer_person_id);
            let statement =
                build_statement_for_person(inner, unit, viewer, viewer_person_id, today);
            crate::models::MyUnitDto {
                unit_id: unit.id.clone(),
                block: inner.block_label(&unit.block_id),
                unit_number: unit.unit_number,
                outstanding: statement
                    .debtors
                    .iter()
                    .map(|section| section.total_outstanding)
                    .sum(),
                jointly_liable: statement
                    .debtors
                    .iter()
                    .map(|section| section.jointly_liable_total)
                    .sum(),
                oldest_due_date: statement
                    .debtors
                    .iter()
                    .flat_map(|section| &section.open_items)
                    .map(|item| item.due_date)
                    .min(),
                virtual_iban: unit.virtual_iban.clone(),
            }
        })
        .collect();
    if units.len() < 2 {
        return Vec::new();
    }
    units.sort_by(|a, b| (&a.block, a.unit_number).cmp(&(&b.block, b.unit_number)));
    units
}
