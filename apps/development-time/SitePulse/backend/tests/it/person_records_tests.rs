//! Person module F7/F8/F9/F10: CSV import, duplicate detection and the routes that
//! guard national IDs and contact preferences.
use crate::support;
use axum::{
    body::Body,
    http::{Request, StatusCode},
};
use rust_decimal::Decimal;
use sitepulse_backend::app::build_router;
use sitepulse_backend::models::*;
use sitepulse_backend::services::person_import_service::{ImportReport, PersonImportService};
use sitepulse_backend::services::person_record_service::{
    DuplicateQuery, DuplicateReason, PersonRecordService,
};
use sitepulse_backend::services::SiteAdminService;
use sitepulse_backend::state::AppState;
use tower::ServiceExt;

const SITE: &str = "site-1";
const HEADER: &str = "block,unit_no,floor,owner_full_name,owner_email,owner_phone,land_share,monthly_dues,is_resident,tenant_full_name,tenant_email,tenant_phone";

fn manager() -> sitepulse_backend::authorization::AuthzContext {
    let token =
        sitepulse_backend::auth::issue_token("usr-import", "", Role::SiteManager, SITE, None)
            .unwrap();
    let claims = sitepulse_backend::auth::verify_token(&token).unwrap();
    sitepulse_backend::authorization::AuthzContext {
        claims,
        permissions: Permission::permissions_for_role(Role::SiteManager),
        request_id: "person-import".to_string(),
        stepped_up: false,
    }
}

fn file() -> String {
    format!(
        "{HEADER}\n\
         Z Blok,901,9,Deniz Arslan,deniz.import@example.com,0532 700 10 01,12,1500,evet,,,\n\
         Z Blok,902,9,Ece Kara,ece.import@example.com,0532 700 10 02,,,hayır,Can Kiracı,can.import@example.com,0532 700 10 03\n"
    )
}

#[tokio::test]
async fn a_dry_run_checks_every_row_and_changes_nothing() {
    let state = AppState::new_with_test_fixtures();
    let before = state.inner.read().await.users.len();
    let report = PersonImportService::new(state.clone())
        .import(&manager(), SITE, &file(), true)
        .await
        .unwrap();
    assert_eq!((report.total, report.invalid, report.created), (2, 0, 0));
    assert!(report.dry_run && !report.committed);
    assert_eq!(state.inner.read().await.users.len(), before);
}

#[tokio::test]
async fn a_commit_registers_the_rows_and_a_second_import_is_refused_row_by_row() {
    let state = AppState::new_with_test_fixtures();
    let service = PersonImportService::new(state.clone());
    let report = service
        .import(&manager(), SITE, &file(), false)
        .await
        .unwrap();
    assert!(report.committed, "{:?}", report.rows);
    assert_eq!(report.created, 2);
    assert!(report.rows.iter().all(|r| r.unit_id.is_some()));
    assert_eq!(report.rows[0].activation.as_deref(), Some("SENT"));

    let again = service
        .import(&manager(), SITE, &file(), false)
        .await
        .unwrap();
    assert!(!again.committed);
    assert_eq!((again.invalid, again.created), (2, 0));
    let row = &again.rows[0];
    assert_eq!(row.errors, ["Bu satır daha önce içe aktarılmış."]);
    assert!(row.warnings.is_empty(), "{:?}", row.warnings);
    let details = &row.details;
    assert!(
        details.iter().any(|e| e.contains("zaten kayıtlı")),
        "{details:?}"
    );
    assert!(
        details.iter().any(|e| e.contains("başka bir hesapta")),
        "{details:?}"
    );

    // Turkish casing of the name is still the same person.
    let recased = file().replace("Deniz Arslan", "DENİZ ARSLAN");
    let report = service
        .import(&manager(), SITE, &recased, true)
        .await
        .unwrap();
    assert_eq!(
        report.rows[0].errors,
        ["Bu satır daha önce içe aktarılmış."]
    );

    // Another person on a taken unit is not "already imported".
    let other = file().replace("deniz", "other").replace("Deniz", "Other");
    let report = service
        .import(&manager(), SITE, &other, true)
        .await
        .unwrap();
    assert!(report.rows[0]
        .errors
        .iter()
        .any(|e| e.contains("zaten kayıtlı")));
    assert!(report.rows[0].details.is_empty());
}

#[tokio::test]
async fn one_bad_row_does_not_block_valid_rows_from_the_commit() {
    let state = AppState::new_with_test_fixtures();
    let before = state.inner.read().await.users.len();
    let mixed = format!(
        "{}Z Blok,903,9,Invalid Email Person,not-an-email,0532 700 10 04,12,1500,evet,,,\n",
        file()
    );
    let report = PersonImportService::new(state.clone())
        .import(&manager(), SITE, &mixed, false)
        .await
        .unwrap();
    assert!(report.committed);
    assert_eq!((report.total, report.invalid, report.created), (3, 1, 2));
    assert!(report.rows[0].unit_id.is_some());
    assert!(report.rows[1].unit_id.is_some());
    assert_eq!(report.rows[2].line, 4);
    assert!(report.rows[2]
        .errors
        .iter()
        .any(|error| error.contains("e-posta")));
    assert!(report.rows[2].unit_id.is_none());
    let snapshot = state.inner.read().await;
    let users = &snapshot.users;
    assert!(users.len() > before);
    assert!(!users.iter().any(|user| user.email == "not-an-email"));
}

/// Two blocks of flats created in bulk, typed 3+1, on a site with no other resident.
async fn bulk_site() -> AppState {
    let state = AppState::new_with_test_fixtures();
    let admin = SiteAdminService::new(state.clone());
    admin
        .update_house_type(
            SITE,
            "ht-3_1",
            CreateHouseTypeRequest {
                type_name: "3+1".to_string(),
                dues_amount: Decimal::new(150050, 2),
                description: None,
            },
        )
        .await
        .unwrap();
    for block in ["B Blok", "C-Blok"] {
        admin
            .create_units(
                SITE,
                CreateUnitsRequest {
                    block_name: block.to_string(),
                    unit_number: None,
                    start_unit: Some(1),
                    end_unit: Some(2),
                    unit_numbers: None,
                    floor: Some(5),
                    land_share: Some(7),
                    house_type: Some("3+1".to_string()),
                },
            )
            .await
            .unwrap();
    }
    state
}

/// The one cached flat with this number in the named block.
async fn flat(state: &AppState, block: &str, unit_no: i32) -> IndependentUnit {
    let inner = state.inner.read().await;
    let block_id = &inner
        .blocks
        .iter()
        .find(|b| b.block_name == block)
        .unwrap()
        .id;
    let mut found = inner
        .units
        .iter()
        .filter(|u| &u.block_id == block_id && u.unit_number == unit_no);
    let unit = found.next().unwrap().clone();
    assert!(found.next().is_none(), "{block} {unit_no} is listed twice");
    unit
}

async fn import(state: &AppState, rows: &str, dry_run: bool) -> ImportReport {
    PersonImportService::new(state.clone())
        .import(&manager(), SITE, &format!("{HEADER}\n{rows}"), dry_run)
        .await
        .unwrap()
}

const BULK_ROWS: &str = "B,1,,Deniz Arslan,deniz.bulk@example.com,0532 700 20 01,,,evet,,,\n\
    c blok,2,,Ece Kara,ece.bulk@example.com,0532 700 20 02,,,hayır,Can Kiracı,can.bulk@example.com,0532 700 20 03\n";

// covers: SC-12-09-13
#[tokio::test]
async fn importing_without_a_tariff_reports_the_gap_and_leaves_the_flat_unbillable_by_tariff() {
    let state = bulk_site().await;
    {
        let mut inner = state.inner.write().await;
        inner.house_types.retain(|h| h.site_id != SITE);
        // Keep an unrelated tariff so the memory adapter does not supply demo defaults.
        inner.house_types.push(HouseTypeTariff {
            id: "other-tariff".to_string(),
            site_id: SITE.to_string(),
            type_name: "1+1".to_string(),
            dues_amount: Decimal::new(1000, 0),
            description: None,
        });
    }
    let row = "B,1,,Deniz Arslan,deniz.bulk@example.com,0532 700 20 01,,,evet,,,\n";
    let report = import(&state, row, false).await;
    assert_eq!(report.created, 1, "{:?}", report.rows);
    assert!(report.rows[0]
        .warnings
        .iter()
        .any(|w| w == "DUES_TARIFF_MISSING"));
    let unit = flat(&state, "B Blok", 1).await;
    assert_eq!(unit.monthly_tariff_override, None);
    let inner = state.inner.read().await;
    assert_eq!(
        sitepulse_backend::scheduler::tariff_for_with_house_types(&unit, &inner.house_types),
        None
    );
}

// covers: SC-12-09-03, SC-12-09-05
#[tokio::test]
async fn importing_into_vacant_flats_attaches_people_and_keeps_the_flat() {
    let state = bulk_site().await;
    let before = state.inner.read().await.units.len();
    let kept = flat(&state, "B Blok", 1).await;

    let dry = import(&state, BULK_ROWS, true).await;
    assert_eq!((dry.total, dry.invalid), (2, 0), "{:?}", dry.rows);
    assert!(
        dry.rows.iter().all(|r| r.warnings.is_empty()),
        "{:?}",
        dry.rows
    );

    let report = import(&state, BULK_ROWS, false).await;
    assert_eq!(report.created, 2, "{:?}", report.rows);
    assert!(
        report.rows.iter().all(|r| r.warnings.is_empty()),
        "{:?}",
        report.rows
    );
    assert_eq!(
        state.inner.read().await.units.len(),
        before,
        "no flat added"
    );

    let owned = flat(&state, "B Blok", 1).await;
    assert_eq!(owned.id, kept.id);
    assert!(owned.owner_user_id.is_some() && owned.tenant_user_id.is_none());
    assert_eq!(owned.house_type.as_deref(), Some("3+1"));
    assert_eq!(owned.monthly_tariff_override, None);
    assert_eq!((owned.floor, owned.land_share), (5, 7));
    assert_eq!(owned.virtual_iban, kept.virtual_iban);
    let let_out = flat(&state, "C-Blok", 2).await;
    assert!(let_out.owner_user_id.is_some() && let_out.tenant_user_id.is_some());

    let again = import(&state, BULK_ROWS, false).await;
    assert_eq!((again.invalid, again.created), (2, 0));
    assert!(again
        .rows
        .iter()
        .all(|r| r.errors == ["Bu satır daha önce içe aktarılmış."]));

    // Another person on a flat that is now occupied is still refused.
    let other = import(
        &state,
        "B,1,,Mert Demir,mert.bulk@example.com,0532 700 20 04,,,evet,,,\n",
        false,
    )
    .await;
    assert_eq!(other.rows[0].errors, ["Bu daire zaten kayıtlı."]);
}

// covers: SC-12-09-04
#[tokio::test]
async fn values_given_in_the_file_replace_those_of_a_vacant_flat() {
    let state = bulk_site().await;
    let report = import(
        &state,
        "B,1,2,Deniz Arslan,deniz.bulk@example.com,0532 700 20 01,9,\"1.999,99\",evet,,,\n\
         B,2,0,Ece Kara,ece.bulk@example.com,0532 700 20 02,,\"1.500,50\",evet,,,\n",
        false,
    )
    .await;
    assert_eq!(report.created, 2, "{:?}", report.rows);
    let first = flat(&state, "B Blok", 1).await;
    assert_eq!((first.floor, first.land_share), (2, 9));
    assert_eq!(first.monthly_tariff_override, Some(Decimal::new(199999, 2)));
    assert_eq!(first.house_type.as_deref(), Some("3+1"));
    // The house-type tariff itself is not frozen on the flat; an explicit floor 0 applies.
    let second = flat(&state, "B Blok", 2).await;
    assert_eq!((second.floor, second.land_share), (0, 7));
    assert_eq!(second.monthly_tariff_override, None);
}

// covers: SC-12-09-04
#[tokio::test]
async fn a_new_flat_takes_an_explicit_floor_zero_and_derives_an_omitted_one() {
    let state = bulk_site().await;
    let report = import(
        &state,
        "B,11,0,Deniz Arslan,deniz.bulk@example.com,0532 700 20 01,,,evet,,,\n\
         B,10,,Ece Kara,ece.bulk@example.com,0532 700 20 02,,,evet,,,\n",
        false,
    )
    .await;
    assert_eq!(report.created, 2, "{:?}", report.rows);
    let floor_of = |unit_no: i32| {
        let state = &state;
        async move {
            let inner = state.inner.read().await;
            let found = inner.units.iter().find(|u| u.unit_number == unit_no);
            found.map(|u| u.floor)
        }
    };
    assert_eq!(floor_of(11).await, Some(0));
    assert_eq!(floor_of(10).await, Some(3));
}

// covers: SC-12-09-06
// covers: SC-12-09-08
#[tokio::test]
async fn a_flat_number_missing_from_an_existing_block_is_warned_before_commit() {
    let state = bulk_site().await;
    // Block B exists without a flat 99, so that row is warned; block D is new, so it is not.
    let rows = "B,99,,Deniz Arslan,deniz.bulk@example.com,0532 700 20 01,,,evet,,,\n\
        D,1,,Ece Kara,ece.bulk@example.com,0532 700 20 02,,,evet,,,\n";
    let dry = import(&state, rows, true).await;
    assert_eq!(dry.invalid, 0, "{:?}", dry.rows);
    // The new flat takes the block's type and the note says what it will owe.
    let note = &dry.rows[0].warnings[0];
    assert!(
        note.starts_with("B Blok: 99 numaralı daire yok; içe aktarılırsa 3+1 tipinde"),
        "{note}"
    );
    assert!(note.contains("aylık aidat ₺"), "{note}");
    assert!(dry.rows[1].warnings.is_empty(), "{:?}", dry.rows[1]);

    import(&state, rows, false).await;
    let inner = state.inner.read().await;
    let created = inner.units.iter().find(|u| u.unit_number == 99);
    assert_eq!(created.and_then(|u| u.house_type.as_deref()), Some("3+1"));
}

/// Registers flat B 1 by hand, on a floor other than the one it already has.
async fn register_existing_flat_by_hand(state: &AppState) -> HomeOwnerResponse {
    let request = serde_json::from_value(serde_json::json!({
        "block": "B",
        "unit_no": 1,
        "floor": 2,
        "owner_full_name": "Deniz Arslan",
        "email": "deniz.manual@example.com",
        "phone": "0532 700 20 01",
        "is_resident": true,
    }))
    .unwrap();
    SiteAdminService::new(state.clone())
        .register_home_owner(SITE, request)
        .await
        .unwrap()
}

#[tokio::test]
async fn a_manual_registration_keeps_the_floor_of_an_existing_flat() {
    let state = bulk_site().await;
    let response = register_existing_flat_by_hand(&state).await;
    assert_eq!(response.floor, 5);
    let inner = state.inner.read().await;
    let stored = inner.units.iter().find(|u| u.id == response.unit_id);
    assert_eq!(stored.map(|u| u.floor), Some(5));
}

#[tokio::test]
async fn a_manual_registration_reports_the_stored_land_share_without_a_warning() {
    let state = bulk_site().await;
    let response = register_existing_flat_by_hand(&state).await;
    assert!(
        response.land_share.starts_with("7/"),
        "{}",
        response.land_share
    );
    assert!(!response
        .warnings
        .iter()
        .any(|warning| warning == "LAND_SHARE_DEFAULTED"));
}

#[tokio::test]
async fn duplicates_are_found_by_phone_email_and_name() {
    let state = AppState::new_with_test_fixtures();
    PersonImportService::new(state.clone())
        .import(&manager(), SITE, &file(), false)
        .await
        .unwrap();
    let records = PersonRecordService::new(state);
    let found = records
        .duplicates(
            SITE,
            &DuplicateQuery {
                full_name: Some("ARSLAN deniz".into()),
                phone: Some("+905327001001".into()),
                ..DuplicateQuery::default()
            },
        )
        .await
        .unwrap();
    assert_eq!(found.len(), 1);
    assert_eq!(found[0].person.full_name, "Deniz Arslan");
    assert_eq!(
        found[0].reasons,
        vec![DuplicateReason::SamePhone, DuplicateReason::SimilarName]
    );
    let other_site = records
        .duplicates(
            "site-2",
            &DuplicateQuery {
                phone: Some("05327001001".into()),
                ..DuplicateQuery::default()
            },
        )
        .await
        .unwrap();
    assert!(other_site.is_empty(), "another site's people never match");
}

async fn send(
    state: &AppState,
    method: &str,
    path: &str,
    token: &str,
    body: serde_json::Value,
) -> (StatusCode, String) {
    let response = build_router(state.clone())
        .oneshot(
            Request::builder()
                .method(method)
                .uri(path)
                .header("content-type", "application/json")
                .header("authorization", format!("Bearer {token}"))
                .body(Body::from(body.to_string()))
                .unwrap(),
        )
        .await
        .unwrap();
    let status = response.status();
    let bytes = axum::body::to_bytes(response.into_body(), 1 << 20)
        .await
        .unwrap();
    (status, String::from_utf8_lossy(&bytes).into_owned())
}

#[tokio::test]
async fn a_national_id_change_needs_identity_rights_and_a_step_up() {
    let state = AppState::new_with_test_fixtures();
    let path = "/api/v1/site-admin/persons/1/national-id";
    let body = serde_json::json!({"national_id": "10000000146"});

    let owner = support::token(&state, "owner-f10", Role::HomeOwner, SITE, Some("d-14")).await;
    assert_eq!(
        send(&state, "PUT", path, &owner, body.clone()).await.0,
        StatusCode::FORBIDDEN
    );

    let manager = support::token(&state, "manager-f10", Role::SiteManager, SITE, None).await;
    let (status, text) = send(&state, "PUT", path, &manager, body).await;
    assert!(text.contains("STEP_UP_REQUIRED"), "{status} {text}");
}

#[tokio::test]
async fn residents_cannot_import_people_or_edit_preferences() {
    let state = AppState::new_with_test_fixtures();
    let resident = support::token(
        &state,
        "resident-f8",
        Role::HomeResident,
        SITE,
        Some("d-14"),
    )
    .await;
    let (import, _) = send(
        &state,
        "POST",
        "/api/v1/site-admin/persons/import",
        &resident,
        serde_json::json!({"csv": file(), "dry_run": true}),
    )
    .await;
    assert_eq!(import, StatusCode::FORBIDDEN);
    let (prefs, _) = send(
        &state,
        "PUT",
        "/api/v1/site-admin/persons/1/preferences",
        &resident,
        serde_json::json!({"preferred_channel": "SMS", "preferred_language": "tr"}),
    )
    .await;
    assert_eq!(prefs, StatusCode::FORBIDDEN);
}

#[tokio::test]
async fn the_import_route_answers_a_manager_with_a_report() {
    let state = AppState::new_with_test_fixtures();
    let manager = support::token(&state, "manager-f8", Role::SiteManager, SITE, None).await;
    let (status, text) = send(
        &state,
        "POST",
        "/api/v1/site-admin/persons/import",
        &manager,
        serde_json::json!({"csv": "block,unit_no\nA,1\n", "dry_run": true}),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "{text}");
    assert!(text.contains("owner_full_name"), "{text}");
}

// covers: SC-12-09-09
#[tokio::test]
async fn an_imported_owner_needs_no_phone() {
    let state = bulk_site().await;
    let report = import(
        &state,
        "B,1,,Deniz Arslan,deniz.bulk@example.com,,,,evet,,,\n",
        false,
    )
    .await;
    assert_eq!(report.created, 1, "{:?}", report.rows);
}

/// #1817: one owner listed on two flats is one person with one account.
#[tokio::test]
async fn an_owner_of_two_flats_is_imported_as_one_person() {
    let state = bulk_site().await;
    let rows = "B Blok,1,1,Ayşe Kaya,ayse@example.com,,,,evet,,,\n\
                B Blok,2,1,Ayşe Kaya,ayse@example.com,,,,evet,,,";
    let report = import(&state, rows, false).await;

    assert_eq!(
        (report.created, report.invalid),
        (2, 0),
        "{:?}",
        report.rows
    );
    let first = flat(&state, "B Blok", 1).await;
    let second = flat(&state, "B Blok", 2).await;
    assert_eq!(first.owner_user_id, second.owner_user_id);
    let inner = state.inner.read().await;
    assert_eq!(
        inner
            .users
            .iter()
            .filter(|u| u.email == "ayse@example.com")
            .count(),
        1
    );
}

// covers: SC-12-09-12
#[test]
fn a_row_amount_differing_from_the_type_is_named_as_the_flats_own() {
    use sitepulse_backend::services::person_import_service::new_flat_dues_note;
    let tariff = rust_decimal::Decimal::new(175_075, 2);
    let own = new_flat_dues_note(Some(rust_decimal::Decimal::new(125_050, 2)), Some(tariff));
    assert!(
        own.starts_with("daireye özel aylık aidat ₺1.250,50"),
        "{own}"
    );
    assert!(own.contains("tip aidatı ₺1.750,75"), "{own}");
    assert_eq!(
        new_flat_dues_note(None, Some(tariff)),
        "aylık aidat ₺1.750,75"
    );
}
