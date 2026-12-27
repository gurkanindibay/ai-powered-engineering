use crate::models::User;

/// Database unit holders use person-<id> references. Other references identify
/// users directly, including numeric user IDs.
pub(crate) fn unit_holder_person_id(
    inner: &crate::state::AppStateInner,
    holder: Option<&str>,
) -> Option<i64> {
    let holder = holder?;
    if let Some(person) = holder.strip_prefix("person-") {
        return person.parse().ok();
    }
    inner.users.iter().find(|user| user.id == holder)?.person_id
}

pub(crate) fn unit_holder_user<'a>(
    inner: &'a crate::state::AppStateInner,
    holder: Option<&str>,
) -> Option<&'a User> {
    let holder = holder?;
    if let Some(person) = holder.strip_prefix("person-") {
        let person = person.parse::<i64>().ok()?;
        return inner
            .users
            .iter()
            .find(|user| user.person_id == Some(person));
    }
    inner.users.iter().find(|user| user.id == holder)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::state::AppState;

    #[tokio::test]
    async fn person_and_user_references_do_not_collide() {
        let state = AppState::new_with_test_fixtures();
        let mut inner = state.inner.write().await;
        let template = inner.users[0].clone();
        let mut account = template.clone();
        account.id = "42".into();
        account.person_id = Some(77);
        account.full_name = "Account".into();
        let mut person = template;
        person.id = "usr-other".into();
        person.person_id = Some(42);
        person.full_name = "Person".into();
        inner.users.retain(|user| user.person_id != Some(42));
        inner.users.push(account);
        inner.users.push(person);

        assert_eq!(unit_holder_person_id(&inner, Some("42")), Some(77));
        assert_eq!(
            unit_holder_user(&inner, Some("42")).map(|user| user.full_name.as_str()),
            Some("Account")
        );
        assert_eq!(unit_holder_person_id(&inner, Some("person-42")), Some(42));
        assert_eq!(
            unit_holder_user(&inner, Some("person-42")).map(|user| user.full_name.as_str()),
            Some("Person")
        );
        assert_eq!(unit_holder_person_id(&inner, Some("person-invalid")), None);
    }
}
