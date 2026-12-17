use super::{holders_on, path_open_to};
use crate::models::{ManagementTermRecord, Role};
use chrono::NaiveDate;

#[test]
fn a_recorded_role_with_no_term_in_force_has_no_holder() {
    let day = |month| NaiveDate::from_ymd_opt(2026, month, 1).unwrap_or(NaiveDate::MIN);
    let ended = [ManagementTermRecord {
        site_id: "1".to_string(),
        user_id: "7".to_string(),
        role: Role::SiteManager,
        starts_on: day(1),
        ends_before: Some(day(3)),
        decision_ref: "Karar No 1".to_string(),
    }];
    assert_eq!(
        holders_on(&ended, Role::SiteManager, day(4)),
        Some(Vec::new())
    );
    assert_eq!(holders_on(&ended, Role::Auditor, day(4)), None);
}

#[test]
fn an_outgoing_account_reaches_only_sign_in_handovers_and_its_own_years() {
    for open in [
        "/api/v1/auth/me",
        "/api/v1/auth/logout",
        "/api/v1/management-handovers",
        "/api/v1/management-handovers/7/acknowledge",
        "/api/v1/fiscal-years/2026/management",
        "/api/v1/fiscal-years/2026/audit",
    ] {
        assert!(path_open_to(&[2026], open), "{open} should be open");
    }
    for closed in [
        "/api/v1/fiscal-years",
        "/api/v1/fiscal-years/2027/management",
        "/api/v1/management-terms",
        "/api/v1/management-handoversX",
        "/api/v1/notifications",
        "/api/v1/profile",
    ] {
        assert!(!path_open_to(&[2026], closed), "{closed} should be refused");
    }
}
