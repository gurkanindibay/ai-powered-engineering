//! STORY-07-14 closing pack scenarios (T2, T6, CL-8).

use rust_decimal::Decimal;
use sitepulse_backend::models::*;
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::finance_common::FinanceError;
use sitepulse_backend::services::receipt_document::{
    render_text_document, DocSection, TextDocument,
};
use sitepulse_backend::state::AppState;

use crate::billing_period_lifecycle_tests::{
    fixture, liability, manager, reclose_request, PERIOD_ID, SITE, UNIT,
};

fn section<'a>(document: &'a TextDocument, heading: &str) -> &'a DocSection {
    document
        .sections
        .iter()
        .find(|section| {
            section
                .heading
                .as_deref()
                .is_some_and(|value| value.starts_with(heading))
        })
        .unwrap_or_else(|| panic!("missing section {heading}"))
}

async fn disputed_fixture() -> AppState {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    let created_at = state.now();
    state
        .inner
        .write()
        .await
        .finance
        .disputes
        .push(LedgerDispute {
            id: 1,
            site_id: SITE.to_string(),
            unit_id: UNIT.to_string(),
            due_id: "due-oct".to_string(),
            debtor_type: "OWNER".to_string(),
            reason: "Charge is disputed".to_string(),
            raised_by: "resident-1".to_string(),
            status: "OPEN".to_string(),
            resolution_note: None,
            resolved_by: None,
            resolved_at: None,
            created_at,
        });
    state
}

fn accept_dispute(reason: &str) -> ClosePeriodRequest {
    ClosePeriodRequest {
        accepted_warnings: vec![AcceptedCloseWarning {
            period_id: PERIOD_ID.to_string(),
            check_id: "C9".to_string(),
            reason: reason.to_string(),
        }],
        change_note: None,
    }
}

// covers: SC-07-14-01
// covers: SC-07-14-90
#[tokio::test]
async fn closing_a_month_yields_a_pack_with_the_accepted_warning_reason() {
    let state = disputed_fixture().await;
    let service = BillingPeriodService::new(&state);
    service
        .close_with_request(
            &manager("manager-close"),
            PERIOD_ID,
            "close-with-warning",
            &accept_dispute("Reviewed with the resident"),
        )
        .await
        .unwrap();

    let pack = service.closing_pack(SITE, PERIOD_ID, None).await.unwrap();

    assert_eq!(pack.filename, "kapanis-paketi-2026-10-v1");
    assert_eq!(pack.document.title, "Ekim 2026 AY KAPANIŞ PAKETİ");
    assert!(!pack.document.issuer_lines[1].contains('@'));
    let warnings = section(&pack.document, "Kabul edilen uyarılar");
    // Plain wording: the pack prints no internal check codes.
    assert_eq!(
        warnings.paragraphs,
        ["Açık itiraz var. Gerekçe: Reviewed with the resident"]
    );
    let summary = section(&pack.document, "Kapanış özeti");
    assert!(summary
        .rows
        .contains(&("Tahakkuk".to_string(), "₺100,00".to_string())));
    let units = section(&pack.document, "Daire bazında")
        .table
        .as_ref()
        .unwrap();
    assert_eq!(units.rows.len(), 1);
    let balance = section(&pack.document, "Mizan");
    let first = &balance.table.as_ref().unwrap().rows[0][0];
    let (code, name) = first.split_once(' ').unwrap();
    assert!(code.chars().all(|c| c.is_ascii_digit()) && !name.is_empty());
    assert!(balance
        .rows
        .iter()
        .any(|(label, _)| label == "Mutabakat farkı"));
    assert!(render_text_document(&pack.document)
        .unwrap()
        .starts_with(b"%PDF"));
}

// covers: SC-07-14-93
#[tokio::test]
async fn closing_pack_breaks_down_the_reconciliation_difference() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "25.00").await;
    let service = BillingPeriodService::new(&state);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-breakdown")
        .await
        .unwrap();
    let pack = service.closing_pack(SITE, PERIOD_ID, None).await.unwrap();
    let mizan = section(&pack.document, "Mizan");
    let labels: Vec<&str> = mizan.rows.iter().map(|(label, _)| label.as_str()).collect();
    assert!(labels.contains(&"120 hesabı bakiyesi"), "{labels:?}");
    assert!(
        labels.contains(&"120 açılış (önceki dönemler)"),
        "{labels:?}"
    );
    assert!(labels.contains(&"Bu ay 120 tahakkuku"), "{labels:?}");
    assert!(labels.contains(&"Mutabakat farkı"), "{labels:?}");
}

// covers: SC-07-14-03
#[tokio::test]
async fn re_closing_yields_a_revised_pack_with_the_difference_from_the_previous_version() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    let service = BillingPeriodService::new(&state);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-v1")
        .await
        .unwrap();
    let request = service
        .request_reopen(
            &manager("manager-requester"),
            PERIOD_ID,
            RequestPeriodReopen {
                reason: "Missed supplier invoice".to_string(),
            },
            "reopen-request",
        )
        .await
        .unwrap();
    service
        .decide_reopen(
            &manager("manager-approver"),
            &request.id,
            DecidePeriodReopen {
                approve: true,
                decision_note: None,
            },
            true,
            "reopen-approval",
        )
        .await
        .unwrap();
    state
        .inner
        .write()
        .await
        .dues
        .push(liability("due-oct-late", "25.00", "0.00"));
    service
        .close_with_request(
            &manager("manager-close"),
            PERIOD_ID,
            "close-v2",
            &reclose_request("A late due was added after the reopen"),
        )
        .await
        .unwrap();

    let revised = service.closing_pack(SITE, PERIOD_ID, None).await.unwrap();

    assert_eq!(revised.filename, "kapanis-paketi-2026-10-v2");
    assert!(revised.document.title.ends_with("Revize v2"));
    let note = section(&revised.document, "Ne değişti");
    assert_eq!(note.paragraphs[0], "A late due was added after the reopen");
    let reopen = section(&revised.document, "Yeniden açma gerekçesi");
    assert_eq!(reopen.paragraphs[0], "Gerekçe: Missed supplier invoice");
    let totals = section(&revised.document, "Toplam farkları (v1 → v2)")
        .table
        .as_ref()
        .unwrap();
    assert_eq!(
        totals.rows[0],
        ["Toplam", "Tahakkuk", "₺100,00", "₺125,00", "₺25,00"]
    );
    let units = section(&revised.document, "Daire farkları")
        .table
        .as_ref()
        .unwrap();
    assert_eq!(units.rows.len(), 2, "accrued and outstanding changed");
    let journal = section(&revised.document, "Yevmiye farkları");
    assert!(journal
        .paragraphs
        .iter()
        .any(|line| line.starts_with("Eklendi") && line.contains("₺25,00")));
    assert!(render_text_document(&revised.document)
        .unwrap()
        .starts_with(b"%PDF"));

    let original = service
        .closing_pack(SITE, PERIOD_ID, Some(1))
        .await
        .unwrap();
    assert_eq!(original.document.title, "Ekim 2026 AY KAPANIŞ PAKETİ");
    assert!(section(&original.document, "Kapanış özeti")
        .rows
        .contains(&(
            "Tahakkuk".to_string(),
            sitepulse_backend::services::receipt_document::try_amount(Decimal::new(100, 0))
        )));
}

// covers: SC-07-14-04
#[tokio::test]
async fn a_pack_exists_only_for_a_closing_record_of_the_callers_site() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    let service = BillingPeriodService::new(&state);
    let never_closed = service.closing_pack(SITE, PERIOD_ID, None).await;
    assert!(matches!(never_closed, Err(FinanceError::NotFound(_))));

    service
        .close(&manager("manager-close"), PERIOD_ID, "close-v1")
        .await
        .unwrap();

    let unknown_version = service.closing_pack(SITE, PERIOD_ID, Some(2)).await;
    assert!(matches!(unknown_version, Err(FinanceError::NotFound(_))));
    let other_site = service.closing_pack("site-2", PERIOD_ID, None).await;
    assert!(matches!(other_site, Err(FinanceError::NotFound(_))));
}

// covers: SC-07-14-07
#[tokio::test]
async fn a_record_without_a_stored_reason_does_not_claim_there_were_no_warnings() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    let service = BillingPeriodService::new(&state);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-v1")
        .await
        .unwrap();

    let pack = service.closing_pack(SITE, PERIOD_ID, None).await.unwrap();

    assert_eq!(
        section(&pack.document, "Kabul edilen uyarılar").paragraphs,
        ["Bu kapanış kaydında yazılı uyarı gerekçesi bulunmuyor."]
    );
}

// covers: SC-07-25-03
#[tokio::test]
async fn raising_a_finding_records_review_notifies_closer_and_manager_and_updates_packs() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    {
        let mut inner = state.inner.write().await;
        inner.users.push(User {
            id: "manager-close".to_string(),
            email: "manager-close@begonya.com".to_string(),
            password_hash: None,
            auth_provider: AuthProvider::default(),
            google_sub: None,
            avatar_url: None,
            full_name: "Manager Close".to_string(),
            phone: "5550000001".to_string(),
            role: Role::SiteManager,
            site_id: SITE.to_string(),
            must_change_password: false,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: None,
        });
    }
    let service = BillingPeriodService::new(&state);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-v1")
        .await
        .unwrap();

    let auditor = sitepulse_backend::services::finance_common::Caller {
        site_id: SITE.to_string(),
        user_id: "auditor-1".to_string(),
        email: "auditor-1@begonya.com".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };
    let reviewed = sitepulse_backend::services::billing_period_review_service::review(
        &state,
        &auditor,
        PERIOD_ID,
        ReviewDuesPeriodRequest {
            status: sitepulse_domain::domain::PeriodReviewStatus::FindingRaised,
            comment: Some("Missing October invoice".to_string()),
        },
        "raise-finding-sc03",
    )
    .await
    .unwrap();
    assert_eq!(
        reviewed.review_status,
        sitepulse_domain::domain::PeriodReviewStatus::FindingRaised
    );

    {
        let inner = state.inner.read().await;
        assert!(inner.dues_period_reviews.iter().any(|record| {
            record.period_id == PERIOD_ID
                && record.status == "FINDING_RAISED"
                && record.comment.as_deref() == Some("Missing October invoice")
        }));
        assert!(inner
            .finance
            .notifications
            .iter()
            .any(|item| item.category == "PERIOD_FINDING_RAISED"));
    }

    let closing_pack = service.closing_pack(SITE, PERIOD_ID, None).await.unwrap();
    let findings = &section(&closing_pack.document, "Denetim bulguları").paragraphs;
    assert_eq!(findings.len(), 1);
    assert!(findings[0].starts_with("Missing October invoice · Bildiren: "));

    {
        let mut inner = state.inner.write().await;
        inner.fiscal_years.push(FiscalYearRecord {
            id: "year-2026".to_string(),
            site_id: SITE.to_string(),
            year: 2026,
            start_month: 1,
            start_date: chrono::NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
            end_date: chrono::NaiveDate::from_ymd_opt(2026, 12, 31).unwrap(),
            state: sitepulse_backend::domain::fiscal_year::FiscalYearState::Closing,
            snapshot_voided: false,
            audit_signature_voided: false,
            rejection_flag: false,
        });
    }
    let year_snapshot =
        sitepulse_backend::services::fiscal_year_pack_service::capture_year_snapshot(
            &state,
            SITE,
            2026,
            "manager-close@begonya.com",
            state.now(),
            FiscalYearSnapshotStatus::Final,
        )
        .await
        .unwrap();
    assert!(year_snapshot
        .audit_report
        .expect("audit report")
        .findings
        .iter()
        .any(|finding| {
            finding.check_id == "T3"
                && finding.severity == "FINDING"
                && finding.message == "Missing October invoice"
        }));
}

// covers: SC-07-14-92
#[tokio::test]
async fn the_pack_splits_late_fees_lists_uncharged_flats_and_signs_findings_by_name() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    {
        let mut inner = state.inner.write().await;
        inner.dues[0].delay_penalty = Decimal::new(350, 0);
        let mut vacant = inner
            .units
            .iter()
            .find(|unit| unit.id == UNIT)
            .unwrap()
            .clone();
        vacant.id = "unit-uncharged".to_string();
        inner.units.push(vacant);
    }
    let service = BillingPeriodService::new(&state);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-v1")
        .await
        .unwrap();
    let auditor = sitepulse_backend::services::finance_common::Caller {
        site_id: SITE.to_string(),
        user_id: "auditor-1".to_string(),
        email: "auditor-1@begonya.com".to_string(),
        role: Role::Auditor,
        unit_id: None,
    };
    for (status, key) in [
        (
            sitepulse_domain::domain::PeriodReviewStatus::FindingRaised,
            "raise",
        ),
        (
            sitepulse_domain::domain::PeriodReviewStatus::FindingResolved,
            "resolve",
        ),
        (
            sitepulse_domain::domain::PeriodReviewStatus::FindingRaised,
            "raise-again",
        ),
    ] {
        sitepulse_backend::services::billing_period_review_service::review(
            &state,
            &auditor,
            PERIOD_ID,
            ReviewDuesPeriodRequest {
                status,
                comment: Some("Missing invoice".to_string()),
            },
            key,
        )
        .await
        .unwrap();
    }

    // A flat added after the close is not part of that month's evidence.
    {
        let mut inner = state.inner.write().await;
        let mut later = inner
            .units
            .iter()
            .find(|unit| unit.id == UNIT)
            .unwrap()
            .clone();
        later.id = "unit-added-later".to_string();
        inner.units.push(later);
    }
    let pack = service.closing_pack(SITE, PERIOD_ID, None).await.unwrap();

    let summary = section(&pack.document, "Kapanış özeti");
    assert!(summary.rows.contains(&(
        "Tahakkuk içindeki gecikme bedeli".to_string(),
        "₺350,00".to_string()
    )));
    assert!(!summary.paragraphs.is_empty());
    let units = section(&pack.document, "Daire bazında")
        .table
        .as_ref()
        .unwrap();
    let uncharged = units.rows.iter().filter(|row| row[1] == "Tahakkuk yok");
    assert_eq!(uncharged.count(), 1);
    let findings = &section(&pack.document, "Denetim bulguları").paragraphs;
    assert!(findings[0].contains("Bildiren: ") && findings[0].ends_with("Durum: Çözüldü"));
    assert!(findings[1].ends_with("Durum: Açık"), "{findings:?}");
    assert!(!findings[0].contains('@'));
}

#[tokio::test]
async fn closing_pack_orders_flats_naturally_by_block_and_unit_number() {
    let state = fixture(DuesPeriodStatus::Active, "100.00", "0.00").await;
    {
        let mut inner = state.inner.write().await;
        let template_unit = inner.units.iter().find(|u| u.id == UNIT).unwrap().clone();
        let mut template_due = inner
            .dues
            .iter()
            .find(|d| d.id == "due-oct")
            .unwrap()
            .clone();
        template_due.delay_penalty = Decimal::ZERO;
        inner.units.retain(|u| u.site_id != SITE);
        inner.dues.clear();
        // Add units in shuffled ID/insertion order that previously caused D:3..D:6, D:1, D:2, D:7.
        for (unit_id, unit_number) in [
            ("id-a", 3),
            ("id-b", 4),
            ("id-c", 5),
            ("id-d", 6),
            ("id-e", 1),
            ("id-f", 2),
            ("id-g", 7),
            ("id-h", 10),
        ] {
            let mut unit = template_unit.clone();
            unit.id = unit_id.to_string();
            unit.unit_number = unit_number;
            inner.units.push(unit);

            let mut due = template_due.clone();
            due.id = format!("due-{unit_id}");
            due.unit_id = unit_id.to_string();
            inner.dues.push(due);
        }
    }
    let service = BillingPeriodService::new(&state);
    service
        .close(&manager("manager-close"), PERIOD_ID, "close-order")
        .await
        .unwrap();

    let pack = service.closing_pack(SITE, PERIOD_ID, None).await.unwrap();
    let units = section(&pack.document, "Daire bazında")
        .table
        .as_ref()
        .unwrap();
    let labels: Vec<&str> = units.rows.iter().map(|row| row[0].as_str()).collect();
    assert_eq!(
        labels,
        vec![
            "A Blok D:1",
            "A Blok D:2",
            "A Blok D:3",
            "A Blok D:4",
            "A Blok D:5",
            "A Blok D:6",
            "A Blok D:7",
            "A Blok D:10",
        ]
    );
}
