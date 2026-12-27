use crate::models::User;

/// Unit holder references loaded from PostgreSQL identify people, while older
/// in-memory fixtures may reference a user directly.
pub(crate) fn unit_holder_person_id(
    inner: &crate::state::AppStateInner,
    holder: Option<&str>,
) -> Option<i64> {
    let holder = holder?;
    holder
        .strip_prefix("person-")
        .unwrap_or(holder)
        .parse::<i64>()
        .ok()
        .or_else(|| inner.users.iter().find(|user| user.id == holder)?.person_id)
}

pub(crate) fn unit_holder_user<'a>(
    inner: &'a crate::state::AppStateInner,
    holder: Option<&str>,
) -> Option<&'a User> {
    let holder = holder?;
    unit_holder_person_id(inner, Some(holder))
        .and_then(|person| {
            inner
                .users
                .iter()
                .find(|user| user.person_id == Some(person))
        })
        .or_else(|| inner.users.iter().find(|user| user.id == holder))
}
