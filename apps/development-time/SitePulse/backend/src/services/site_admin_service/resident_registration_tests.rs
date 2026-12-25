use super::*;
use crate::models::{NewPerson, PersonRef};

fn base_request(owner: Option<PersonRef>, phone: &str) -> RegisterHomeOwnerRequest {
    RegisterHomeOwnerRequest {
        block: "A".to_string(),
        unit_no: 1,
        floor: 1,
        owner,
        tenant: None,
        members: Vec::new(),
        owner_full_name: "Deniz Arslan".to_string(),
        email: "deniz.arslan@example.com".to_string(),
        phone: phone.to_string(),
        tenant_full_name: None,
        tenant_email: None,
        tenant_phone: None,
        land_share: None,
        monthly_dues: None,
        house_type: None,
        is_resident: false,
        role: None,
    }
}

#[test]
fn number_only_match_is_limited_to_flats_with_an_unresolvable_block() {
    let state = crate::state::AppState::new();
    let Ok(shared) = state.inner.try_read() else {
        panic!("unshared state");
    };
    let mut inner = shared.clone();
    drop(shared);
    let mut unit = inner.units[0].clone();
    unit.unit_number = 5;
    unit.block_id = "A".to_string();
    inner.units = vec![unit.clone()];
    assert_eq!(find_unit_position(&inner, &unit.site_id, "B", 5), None);
    assert_eq!(find_unit_position(&inner, &unit.site_id, "A", 5), Some(0));

    inner.units[0].block_id = "987654".to_string();
    assert_eq!(find_unit_position(&inner, &unit.site_id, "B", 5), Some(0));
}

#[test]
fn existing_owner_without_phone_is_allowed() {
    let req = base_request(Some(PersonRef::Existing { person_id: 22 }), "");
    assert_eq!(validate_owner_phone(&req), Ok(()));

    let whitespace_req = base_request(Some(PersonRef::Existing { person_id: 22 }), "   ");
    assert_eq!(validate_owner_phone(&whitespace_req), Ok(()));
}

#[test]
fn existing_owner_with_non_empty_phone_is_still_validated() {
    let valid_req = base_request(Some(PersonRef::Existing { person_id: 22 }), "05325550001");
    assert_eq!(validate_owner_phone(&valid_req), Ok(()));

    let invalid_req = base_request(Some(PersonRef::Existing { person_id: 22 }), "123");
    assert_eq!(
        validate_owner_phone(&invalid_req),
        Err(SiteAdminError::Invalid(
            "Geçerli bir cep telefonu numarası giriniz (örn: 05XX XXX XX XX).".to_string()
        ))
    );
}

#[test]
fn new_or_legacy_owner_still_requires_valid_phone() {
    let legacy_empty = base_request(None, "");
    assert_eq!(
        validate_owner_phone(&legacy_empty),
        Err(SiteAdminError::Invalid(
            "Telefon numarası boş bırakılamaz.".to_string()
        ))
    );

    let new_empty = base_request(
        Some(PersonRef::New {
            card: NewPerson {
                full_name: "Deniz Arslan".to_string(),
                phone: None,
                email: Some("deniz.arslan@example.com".to_string()),
                national_id: None,
            },
            confirm_distinct: false,
        }),
        "",
    );
    assert_eq!(
        validate_owner_phone(&new_empty),
        Err(SiteAdminError::Invalid(
            "Telefon numarası boş bırakılamaz.".to_string()
        ))
    );
}
