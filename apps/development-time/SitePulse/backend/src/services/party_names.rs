//! Names of the people behind finance records (#2001), so screens never show ids.

use crate::services::finance_common::debtor_user;
use crate::state::AppStateInner;

/// The full name on record for a person id.
pub fn person_name(inner: &AppStateInner, person_id: i64) -> Option<String> {
    let entry = format!("person-{person_id}");
    inner
        .users
        .iter()
        .find(|u| u.id == entry)
        .or_else(|| inner.users.iter().find(|u| u.person_id == Some(person_id)))
        .map(|u| u.full_name.clone())
}

/// `person_name`, falling back to the occupancy history for someone with no account.
pub fn person_or_occupant_name(inner: &AppStateInner, person_id: i64) -> Option<String> {
    person_name(inner, person_id).or_else(|| {
        inner
            .unit_occupancies
            .values()
            .flatten()
            .find(|occupancy| occupancy.person_id == person_id)
            .map(|occupancy| occupancy.person_name.clone())
    })
}

/// Who owes `due_ids`: the liable persons on those liabilities, else whoever holds
/// the debtor role on the flat; empty when nobody is on record.
pub fn owing_names(
    inner: &AppStateInner,
    unit_id: &str,
    due_ids: &[String],
    debtor: &str,
) -> String {
    let mut names: Vec<String> = Vec::new();
    for name in inner
        .dues
        .iter()
        .filter(|due| due_ids.contains(&due.id))
        .filter_map(|due| due.liable_person_id)
        .filter_map(|person| person_name(inner, person))
    {
        if !names.contains(&name) {
            names.push(name);
        }
    }
    if !names.is_empty() {
        return names.join(", ");
    }
    inner
        .units
        .iter()
        .find(|unit| crate::auth::same_id(&unit.id, unit_id))
        .and_then(|unit| debtor_user(inner, unit, debtor))
        .map(|user| user.full_name.clone())
        .unwrap_or_default()
}
