//! STORY-07-24 audit report signature (Y3, YC5, RL-3, RL-5).

use axum::body::Body;
use axum::http::{Request, StatusCode};
use chrono::NaiveDate;
use sitepulse_backend::domain::fiscal_year::FiscalYearState;
use sitepulse_backend::models::*;
use sitepulse_backend::services::finance_common::{Caller, FinanceError};
use sitepulse_backend::services::fiscal_year_audit_service::{
    audit_report_pdf, audit_report_view, get_audit_report, save_audit_board_settings,
    sign_audit_report,
};
use sitepulse_backend::services::fiscal_year_pack_service::{capture_year_snapshot, year_end_pack};
use sitepulse_backend::services::receipt_document::render_text_document;
use sitepulse_backend::state::AppState;
use tower::ServiceExt;

use crate::billing_period_lifecycle_tests::{fixture, manager, SITE};

fn auditor(user_id: &str) -> Caller {
    Caller {
        site_id: SITE.to_string(),
        user_id: user_id.to_string(),
        email: format!("{user_id}@begonya.com"),
        role: Role::Auditor,
        unit_id: None,
    }
}

fn push_user(
    inner: &mut sitepulse_backend::state::AppStateInner,
    id: &str,
    role: Role,
    created_at: chrono::DateTime<chrono::Utc>,
) {
    inner.users.push(User {
        id: id.to_string(),
        site_id: SITE.to_string(),
        full_name: format!("User {id}"),
        email: format!("{id}@begonya.com"),
        phone: String::new(),
        password_hash: None,
        role,
        must_change_password: false,
        auth_provider: AuthProvider::Local,
        google_sub: None,
        avatar_url: None,
        created_at,
        person_id: None,
    });
}

async fn closed_year_fixture(auditor_ids: &[&str]) -> AppState {
    let state = fixture(DuesPeriodStatus::Closed, "200.00", "0.00").await;
    let now = state.now();
    {
        let mut inner = state.inner.write().await;
        inner.fiscal_years.push(FiscalYearRecord {
            id: "fy-2026".to_string(),
            site_id: SITE.to_string(),
            year: 2026,
            start_month: 1,
            start_date: NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
            end_date: NaiveDate::from_ymd_opt(2026, 12, 31).unwrap(),
            state: FiscalYearState::Closed,
            snapshot_voided: false,
            audit_signature_voided: false,
            rejection_flag: false,
        });
        for id in auditor_ids {
            push_user(&mut inner, id, Role::Auditor, now);
        }
        push_user(&mut inner, "mgr-notif", Role::SiteManager, now);
        push_user(&mut inner, "acc-notif", Role::Accountant, now);
    }
    capture_year_snapshot(
        &state,
        SITE,
        2026,
        "acc@begonya.com",
        state.now(),
        FiscalYearSnapshotStatus::Draft,
    )
    .await
    .unwrap();
    state
}

// covers: SC-07-24-01
// covers: SC-07-24-12
#[tokio::test]
async fn y3_single_auditor_signs_audit_report_and_moves_year_to_audited() {
    let state = closed_year_fixture(&["auditor-1"]).await;
    let report = sign_audit_report(
        &state,
        &auditor("auditor-1"),
        2026,
        SignAuditReportRequest {
            summary: Some("2026 yılı hesapları uygundur.".to_string()),
            vote: Some(AuditBoardVote::Approve),
            dissent_note: None,
            no_independent_review: false,
            findings: Vec::new(),
        },
        "y3-sign-1",
    )
    .await
    .unwrap();

    assert_eq!(report.status, "SIGNED");
    assert!(!report.no_independent_review);

    let inner = state.inner.read().await;
    assert_eq!(inner.fiscal_years[0].state, FiscalYearState::Audited);
    assert!(inner
        .fiscal_year_snapshots
        .last()
        .unwrap()
        .audit_report
        .as_ref()
        .is_some_and(|a| !a.no_independent_review));
    drop(inner);

    let view = audit_report_view(&state, report).await;
    assert!(view.figures.is_some());
    assert!(view.signer_names.values().all(|name| !name.contains('@')));

    let pdf_doc = audit_report_pdf(&state, SITE, 2026).await.unwrap();
    let rows = &pdf_doc.document.sections[0].rows;
    for label in ["Toplam gelir", "Toplam gider", "Yedek akçe bakiyesi"] {
        assert!(rows.iter().any(|(key, _)| key == label), "{label}");
    }
    assert!(rows.iter().any(|(key, _)| key == "Daire borçları"));
    assert!(rows
        .iter()
        .any(|(key, value)| key == "Durum" && value == "İmzalandı"));
    let bytes = render_text_document(&pdf_doc.document).unwrap();
    assert!(bytes.starts_with(b"%PDF-"));
}

// covers: SC-07-24-02
#[tokio::test]
async fn y3_blocking_finding_prevents_audit_report_signature() {
    let state = closed_year_fixture(&["auditor-1"]).await;
    let err = sign_audit_report(
        &state,
        &auditor("auditor-1"),
        2026,
        SignAuditReportRequest {
            summary: Some("Eksik belge".to_string()),
            vote: Some(AuditBoardVote::Approve),
            dissent_note: None,
            no_independent_review: false,
            findings: vec![AuditReportFinding {
                id: "F-1".to_string(),
                period_key: Some("2026-10".to_string()),
                severity: "BLOCKING".to_string(),
                message: "Banka dekontu eksik".to_string(),
                blocking: true,
                resolved: false,
            }],
        },
        "y3-blocking-1",
    )
    .await
    .unwrap_err();
    assert!(matches!(err, FinanceError::Conflict(_)));
    {
        let inner = state.inner.read().await;
        assert_eq!(inner.fiscal_years[0].state, FiscalYearState::Closed);
        assert_eq!(inner.fiscal_year_audit_reports[0].findings.len(), 1);
    }

    // A follow-up sign call with empty findings must still be refused.
    let err2 = sign_audit_report(
        &state,
        &auditor("auditor-1"),
        2026,
        SignAuditReportRequest {
            vote: Some(AuditBoardVote::Approve),
            ..Default::default()
        },
        "y3-blocking-2",
    )
    .await
    .unwrap_err();
    assert!(matches!(err2, FinanceError::Conflict(_)));
    assert_eq!(
        state.inner.read().await.fiscal_years[0].state,
        FiscalYearState::Closed
    );

    // Resolving the blocking finding allows signing to succeed.
    let ok = sign_audit_report(
        &state,
        &auditor("auditor-1"),
        2026,
        SignAuditReportRequest {
            vote: Some(AuditBoardVote::Approve),
            findings: vec![AuditReportFinding {
                id: "F-1".to_string(),
                period_key: Some("2026-10".to_string()),
                severity: "BLOCKING".to_string(),
                message: "Banka dekontu eksik".to_string(),
                blocking: true,
                resolved: true,
            }],
            ..Default::default()
        },
        "y3-blocking-3",
    )
    .await
    .unwrap();
    assert_eq!(ok.status, "SIGNED");
    assert_eq!(
        state.inner.read().await.fiscal_years[0].state,
        FiscalYearState::Audited
    );
}

// covers: SC-07-24-03
#[tokio::test]
async fn rl3_no_independent_review_allowed_only_without_active_auditor() {
    let state_with_auditor = closed_year_fixture(&["auditor-1"]).await;
    let err = sign_audit_report(
        &state_with_auditor,
        &manager("mgr-1"),
        2026,
        SignAuditReportRequest {
            no_independent_review: true,
            ..Default::default()
        },
        "rl3-refused",
    )
    .await
    .unwrap_err();
    assert!(matches!(err, FinanceError::Conflict(_)));

    let state_without_auditor = closed_year_fixture(&[]).await;
    let report = sign_audit_report(
        &state_without_auditor,
        &manager("mgr-1"),
        2026,
        SignAuditReportRequest {
            summary: Some("Denetçi atanmamıştır.".to_string()),
            no_independent_review: true,
            ..Default::default()
        },
        "rl3-ok",
    )
    .await
    .unwrap();
    assert_eq!(report.status, "SIGNED");
    assert!(report.no_independent_review);
    let inner = state_without_auditor.inner.read().await;
    assert_eq!(inner.fiscal_years[0].state, FiscalYearState::Audited);
}

// covers: SC-07-24-04
#[tokio::test]
async fn rl5_three_person_audit_board_majority_and_dissent_printed_in_pack() {
    let state = closed_year_fixture(&["aud-1", "aud-2", "aud-3"]).await;

    // 1st member approves -> still PENDING / CLOSED.
    let r1 = sign_audit_report(
        &state,
        &auditor("aud-1"),
        2026,
        SignAuditReportRequest {
            vote: Some(AuditBoardVote::Approve),
            ..Default::default()
        },
        "rl5-1",
    )
    .await
    .unwrap();
    assert_eq!(r1.status, "PENDING");
    assert_eq!(
        state.inner.read().await.fiscal_years[0].state,
        FiscalYearState::Closed
    );

    // Dissent without note is rejected.
    let err = sign_audit_report(
        &state,
        &auditor("aud-2"),
        2026,
        SignAuditReportRequest {
            vote: Some(AuditBoardVote::Dissent),
            dissent_note: None,
            ..Default::default()
        },
        "rl5-dissent-invalid",
    )
    .await
    .unwrap_err();
    assert!(matches!(err, FinanceError::Invalid(_)));

    // 2nd member dissents with note -> still PENDING.
    let r2 = sign_audit_report(
        &state,
        &auditor("aud-2"),
        2026,
        SignAuditReportRequest {
            vote: Some(AuditBoardVote::Dissent),
            dissent_note: Some("Kasa sayımı gecikmeli yapıldı.".to_string()),
            ..Default::default()
        },
        "rl5-2",
    )
    .await
    .unwrap();
    assert_eq!(r2.status, "PENDING");

    // 3rd member approves -> 2/3 majority reached -> SIGNED / AUDITED.
    let r3 = sign_audit_report(
        &state,
        &auditor("aud-3"),
        2026,
        SignAuditReportRequest {
            summary: Some("Oy çokluğu ile onaylandı.".to_string()),
            vote: Some(AuditBoardVote::Approve),
            ..Default::default()
        },
        "rl5-3",
    )
    .await
    .unwrap();
    assert_eq!(r3.status, "SIGNED");
    assert_eq!(r3.signatures.len(), 3);
    assert_eq!(
        state.inner.read().await.fiscal_years[0].state,
        FiscalYearState::Audited
    );

    let pack = year_end_pack(&state, SITE, 2026, None).await.unwrap();
    let part6 = &pack.document.sections[5];
    let votes = part6.table.as_ref().expect("board vote table");
    assert!(votes
        .rows
        .iter()
        .any(|row| row[1] == "Şerh" && row[2] == "Kasa sayımı gecikmeli yapıldı."));
}

// covers: SC-07-24-05
#[tokio::test]
async fn rl5_unanimity_setting_requires_all_audit_board_members() {
    let state = closed_year_fixture(&["aud-1", "aud-2", "aud-3"]).await;
    save_audit_board_settings(
        &state,
        &manager("mgr-1"),
        AuditBoardSettings {
            unanimity_required: true,
        },
        "unanimity-set",
    )
    .await
    .unwrap();

    for id in ["aud-1", "aud-2"] {
        let r = sign_audit_report(
            &state,
            &auditor(id),
            2026,
            SignAuditReportRequest {
                vote: Some(AuditBoardVote::Approve),
                ..Default::default()
            },
            id,
        )
        .await
        .unwrap();
        assert_eq!(r.status, "PENDING");
    }
    assert_eq!(
        state.inner.read().await.fiscal_years[0].state,
        FiscalYearState::Closed
    );

    let r3 = sign_audit_report(
        &state,
        &auditor("aud-3"),
        2026,
        SignAuditReportRequest {
            vote: Some(AuditBoardVote::Approve),
            ..Default::default()
        },
        "aud-3",
    )
    .await
    .unwrap();
    assert_eq!(r3.status, "SIGNED");
    assert_eq!(
        state.inner.read().await.fiscal_years[0].state,
        FiscalYearState::Audited
    );
}

// covers: SC-07-24-06
#[tokio::test]
async fn y3_audit_report_http_endpoints_work_end_to_end() {
    let state = closed_year_fixture(&["aud-http"]).await;
    let app = sitepulse_backend::app::build_router(state.clone());
    let aud_token = crate::support::token(&state, "aud-http", Role::Auditor, SITE, None).await;
    let mgr_token = crate::support::token(&state, "mgr-http", Role::SiteManager, SITE, None).await;

    let settings_res = app
        .clone()
        .oneshot(
            Request::builder()
                .method("PUT")
                .uri("/api/v1/fiscal-year-settings/audit-board")
                .header("Authorization", format!("Bearer {mgr_token}"))
                .header("content-type", "application/json")
                .body(Body::from(r#"{"unanimity_required":false}"#))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(settings_res.status(), StatusCode::OK);

    let sign_res = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/v1/fiscal-years/2026/audit-report/sign")
                .header("Authorization", format!("Bearer {aud_token}"))
                .header("content-type", "application/json")
                .body(Body::from(r#"{"summary":"Onaylandı","vote":"APPROVE"}"#))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(sign_res.status(), StatusCode::OK);

    let get_res = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/v1/fiscal-years/2026/audit-report")
                .header("Authorization", format!("Bearer {mgr_token}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(get_res.status(), StatusCode::OK);

    let pdf_res = app
        .oneshot(
            Request::builder()
                .uri("/api/v1/fiscal-years/2026/audit-report/pdf")
                .header("Authorization", format!("Bearer {mgr_token}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(pdf_res.status(), StatusCode::OK);
    assert_eq!(
        pdf_res.headers().get("content-type").unwrap(),
        "application/pdf"
    );
    let _ = get_audit_report(&state, SITE, 2026).await.unwrap();
}

// covers: SC-07-24-11
#[tokio::test]
async fn the_only_auditors_signature_completes_beside_their_person_card() {
    let state = closed_year_fixture(&["auditor-1"]).await;
    state
        .inner
        .write()
        .await
        .users
        .push(crate::billing_period_lifecycle_tests::auditor_person_card());

    let report = sign_audit_report(
        &state,
        &auditor("auditor-1"),
        2026,
        SignAuditReportRequest {
            summary: None,
            vote: Some(AuditBoardVote::Approve),
            dissent_note: None,
            no_independent_review: false,
            findings: Vec::new(),
        },
        "y3-sign-person-card",
    )
    .await
    .unwrap();

    assert_eq!(report.status, "SIGNED");
}

#[tokio::test]
// covers: SC-07-24-13
async fn signed_audit_report_and_pdf_keep_close_warnings_and_accepted_reasons() {
    let state = closed_year_fixture(&["auditor-1"]).await;
    {
        let mut inner = state.inner.write().await;
        let snap = inner.fiscal_year_snapshots.last_mut().unwrap();
        snap.audit_report = Some(YearAuditReportSnapshot {
            no_independent_review: true,
            auditor_name: None,
            signed_at: None,
            summary: None,
            findings: vec![
                YearAuditFindingSnapshot {
                    check_id: "YC5".to_string(),
                    period_key: None,
                    severity: "WARNING".to_string(),
                    message: "YC5".to_string(),
                    reason: Some("Denetçi sonradan inceleyecek.".to_string()),
                },
                YearAuditFindingSnapshot {
                    check_id: "YC5".to_string(),
                    period_key: Some("2026-12".to_string()),
                    severity: "WARNING".to_string(),
                    message: "Auditor review is missing for this interval".to_string(),
                    reason: None,
                },
                YearAuditFindingSnapshot {
                    check_id: "YC6".to_string(),
                    period_key: None,
                    severity: "WARNING".to_string(),
                    message: "YC6".to_string(),
                    reason: Some("Yeni yıl bütçesi genel kurulda görüşülecek.".to_string()),
                },
            ],
            signatures: Vec::new(),
        });
    }

    let report = sign_audit_report(
        &state,
        &auditor("auditor-1"),
        2026,
        SignAuditReportRequest {
            summary: Some("Uyarılar not edilerek onaylandı.".to_string()),
            vote: Some(AuditBoardVote::Approve),
            dissent_note: None,
            no_independent_review: false,
            findings: Vec::new(),
        },
        "t5-07-sign",
    )
    .await
    .unwrap();
    assert_eq!(report.status, "SIGNED");

    let view = audit_report_view(&state, report).await;
    assert!(
        view.open_findings
            .iter()
            .any(|f| f.contains("Denetçi sonradan inceleyecek.")),
        "{:?}",
        view.open_findings
    );
    assert!(
        view.open_findings
            .iter()
            .any(|f| f.contains("Aralık 2026") && !f.contains("2026-12")),
        "{:?}",
        view.open_findings
    );
    assert!(
        view.open_findings
            .iter()
            .any(|f| f.contains("Yeni yıl bütçesi genel kurulda görüşülecek.")),
        "{:?}",
        view.open_findings
    );

    assert!(!view.open_findings.iter().any(|f| f.contains("[Uyarı]")));

    let pdf_doc = audit_report_pdf(&state, SITE, 2026).await.unwrap();
    assert!(!pdf_doc.document.title.contains("(Y3)"));
    assert!(!pdf_doc
        .document
        .title
        .as_bytes()
        .windows(2)
        .any(|w| w[0] == b'Y' && w[1].is_ascii_digit()));
    let findings_section = pdf_doc
        .document
        .sections
        .iter()
        .find(|s| s.heading.as_deref() == Some("Kabul edilen uyarılar"))
        .expect("signed PDF retains open warnings section");
    assert!(findings_section
        .paragraphs
        .iter()
        .any(|p| p.contains("Denetçi sonradan inceleyecek.")));
    assert!(findings_section
        .paragraphs
        .iter()
        .any(|p| p.contains("Aralık 2026")));
}
