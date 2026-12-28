//! STORY-07-20 year-end pack (FY-3, Y2, Y4, SM-5, EC-12) and final per-unit year statements (FY-4).

use axum::body::Body;
use axum::http::{Request, StatusCode};
use chrono::NaiveDate;
use rust_decimal::Decimal;
use sitepulse_backend::domain::fiscal_year::FiscalYearState;
use sitepulse_backend::models::*;
use sitepulse_backend::services::fiscal_year_pack_service::{
    capture_year_snapshot, finalize_year_snapshot, unit_year_statement, unit_year_statement_pdf,
    unit_year_statements, year_end_pack, YearEndPack,
};
use sitepulse_backend::services::receipt_document::render_text_document;
use sitepulse_backend::state::AppState;
use tower::ServiceExt;

use crate::billing_period_lifecycle_tests::{fixture, manager, PERIOD_ID, SITE, UNIT};

async fn bearer(state: &AppState, user_id: &str, role: Role, unit_id: Option<&str>) -> String {
    let token = crate::support::token(state, user_id, role, SITE, unit_id).await;
    format!("Bearer {token}")
}

async fn year_fixture() -> AppState {
    let state = fixture(DuesPeriodStatus::Closed, "250.00", "50.00").await;
    let now = state.now();
    let mut inner = state.inner.write().await;
    inner.fiscal_years.push(FiscalYearRecord {
        id: "fy-2026".to_string(),
        site_id: SITE.to_string(),
        year: 2026,
        start_month: 1,
        start_date: NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
        end_date: NaiveDate::from_ymd_opt(2026, 12, 31).unwrap(),
        state: FiscalYearState::Closing,
        snapshot_voided: false,
        audit_signature_voided: false,
        rejection_flag: false,
    });
    // Prior-year unpaid liability (FY-4): must stay attached to 2025-12 and show as opening_balance.
    inner.dues.push(DuesLiability {
        id: "due-2025-12".to_string(),
        unit_id: UNIT.to_string(),
        period: "2025-12".to_string(),
        principal_amount: Decimal::new(15000, 2),
        delay_penalty: Decimal::ZERO,
        total_amount: Decimal::new(15000, 2),
        due_date: NaiveDate::from_ymd_opt(2025, 12, 15).unwrap(),
        status: DebtStatus::Overdue,
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        debtor_type: DebtorType::Owner,
        expense_type: ExpenseType::OperationalDues,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    });
    // Next year's operating budget draft (Part 7).
    inner.operating_budgets.push(OperatingBudget {
        id: "budget-2027".to_string(),
        site_id: SITE.to_string(),
        fiscal_year: 2027,
        period_start: NaiveDate::from_ymd_opt(2027, 1, 1).unwrap(),
        period_end: NaiveDate::from_ymd_opt(2027, 12, 31).unwrap(),
        status: "DRAFT".to_string(),
        previous_budget_id: None,
        baseline_annual_amount: Decimal::new(120000, 2),
        total_annual_amount: Decimal::new(132000, 2),
        increase_rate: Some(Decimal::new(10, 0)),
        cap_rate: None,
        assembly_decision_ref: None,
        assembly_decision_date: None,
        interim_issued_on: None,
        interim_deadline: None,
        objection_deadline: None,
        effective_from: None,
        superseded_from: None,
        notes: None,
        created_by: "manager@begonya.com".to_string(),
        created_at: now,
        lines: vec![OperatingBudgetLine {
            id: "line-1".to_string(),
            category: "MAINTENANCE".to_string(),
            description: Some("Ortak alan bakımı".to_string()),
            annual_amount: Decimal::new(132000, 2),
            allocation_key: "EQUAL".to_string(),
            unit_weights: Vec::new(),
        }],
        unit_shares: Vec::new(),
        service_records: Vec::new(),
        objections: Vec::new(),
    });
    // Self-approved reopen (SM-5, EC-12) and self-approved adjustment (Part 5).
    inner
        .dues_period_reopen_requests
        .push(DuesPeriodReopenRequest {
            id: "reopen-self-1".to_string(),
            site_id: SITE.to_string(),
            period_id: PERIOD_ID.to_string(),
            period_name: Some("2026-10".to_string()),
            reason: "Fatura düzeltmesi".to_string(),
            additional_period_ids: Vec::new(),
            requested_by: "solo-manager@begonya.com".to_string(),
            requested_by_user_id: Some("solo-manager".to_string()),
            requested_at: now,
            status: "APPROVED".to_string(),
            decided_by: Some("solo-manager@begonya.com".to_string()),
            decided_at: Some(now),
            decision_note: Some("Tek yönetici step-up onayı".to_string()),
            self_approved: true,
            requested_by_caller: None,
            caller_can_decide: None,
            requested_by_name: None,
            requested_by_role: None,
        });
    inner.finance.adjustments.push(LedgerAdjustment {
        id: 77,
        site_id: SITE.to_string(),
        unit_id: UNIT.to_string(),
        due_id: "due-oct".to_string(),
        kind: "WAIVER".to_string(),
        amount: Decimal::new(-2000, 2),
        reason: "Yönetici feragati".to_string(),
        source: "MANUAL".to_string(),
        requested_by: "solo-manager@begonya.com".to_string(),
        requested_at: now,
        status: "APPROVED".to_string(),
        decided_by: Some("solo-manager@begonya.com".to_string()),
        decided_at: Some(now),
        decision_note: Some("SM-5 self-approval".to_string()),
        principal_before: None,
        penalty_before: None,
        booked_on: Some(NaiveDate::from_ymd_opt(2026, 10, 20).unwrap()),
        self_approved: true,
    });
    drop(inner);
    state
}

// covers: SC-07-20-07
#[tokio::test]
async fn a_mid_term_change_splits_the_year_end_pack_by_manager() {
    let state = year_fixture().await;
    let change = NaiveDate::from_ymd_opt(2026, 7, 1).unwrap();
    {
        let mut inner = state.inner.write().await;
        for (user, starts_on, ends_before) in [
            (
                "mgr-a",
                NaiveDate::from_ymd_opt(2020, 1, 1).unwrap(),
                Some(change),
            ),
            ("mgr-b", change, None),
        ] {
            inner.management_terms.push(ManagementTermRecord {
                site_id: SITE.to_string(),
                user_id: user.to_string(),
                role: Role::SiteManager,
                starts_on,
                ends_before,
                decision_ref: "Karar No 1".to_string(),
            });
        }
    }
    let snapshot = capture_year_snapshot(
        &state,
        SITE,
        2026,
        &manager("accountant-1").actor(),
        state.now(),
        FiscalYearSnapshotStatus::Draft,
    )
    .await
    .unwrap();

    let split = &snapshot.manager_figures;
    assert_eq!(split.len(), 2);
    assert_eq!(
        (split[0].user_ids[0].as_str(), split[0].from, split[0].to),
        (
            "mgr-a",
            NaiveDate::from_ymd_opt(2026, 1, 1).unwrap(),
            NaiveDate::from_ymd_opt(2026, 6, 30).unwrap()
        )
    );
    assert_eq!(
        (split[1].user_ids[0].as_str(), split[1].from, split[1].to),
        (
            "mgr-b",
            change,
            NaiveDate::from_ymd_opt(2026, 12, 31).unwrap()
        )
    );
    let income: Decimal = split.iter().map(|m| m.total_income).sum();
    let expense: Decimal = split.iter().map(|m| m.total_expense).sum();
    assert_eq!(income, snapshot.total_income);
    assert_eq!(expense, snapshot.total_expense);

    let pack = year_end_pack(&state, SITE, 2026, None).await.unwrap();
    let headings: Vec<&str> = pack
        .document
        .sections
        .iter()
        .filter_map(|s| s.heading.as_deref())
        .collect();
    assert_eq!(headings.len(), 9);
    assert!(headings[8].starts_with("9. "));
}

// covers: SC-07-20-08
#[tokio::test]
async fn a_re_election_or_joint_managers_do_not_split_the_year_end_pack() {
    let term =
        |user: &str, starts_on: NaiveDate, ends_before: Option<NaiveDate>| ManagementTermRecord {
            site_id: SITE.to_string(),
            user_id: user.to_string(),
            role: Role::SiteManager,
            starts_on,
            ends_before,
            decision_ref: "Karar No 1".to_string(),
        };
    let day = |month, day| NaiveDate::from_ymd_opt(2026, month, day).unwrap();
    let cases = [
        // The same manager re-elected in January: two terms, no change.
        vec![
            term(
                "mgr-a",
                day(1, 1) - chrono::Days::new(3000),
                Some(day(1, 15)),
            ),
            term("mgr-a", day(1, 15), None),
        ],
        // Two managers serving together the whole year.
        vec![
            term("mgr-a", day(1, 1) - chrono::Days::new(3000), None),
            term("mgr-b", day(1, 1) - chrono::Days::new(3000), None),
        ],
    ];
    for terms in cases {
        let state = year_fixture().await;
        state.inner.write().await.management_terms.extend(terms);
        let snapshot = capture_year_snapshot(
            &state,
            SITE,
            2026,
            &manager("accountant-1").actor(),
            state.now(),
            FiscalYearSnapshotStatus::Draft,
        )
        .await
        .unwrap();
        assert!(snapshot.manager_figures.is_empty());
        let pack = year_end_pack(&state, SITE, 2026, None).await.unwrap();
        assert_eq!(pack.document.sections.len(), 8);
    }
}

// covers: SC-07-20-01
// covers: SC-07-20-11
#[tokio::test]
async fn y2_draft_year_end_pack_contains_all_eight_parts_and_renders_pdf() {
    let state = year_fixture().await;
    let closed_at = state.now();
    let actor = manager("accountant-1").actor();
    let snap = capture_year_snapshot(
        &state,
        SITE,
        2026,
        &actor,
        closed_at,
        FiscalYearSnapshotStatus::Draft,
    )
    .await
    .unwrap();

    assert_eq!(snap.snapshot_status, FiscalYearSnapshotStatus::Draft);
    let pack = year_end_pack(&state, SITE, 2026, None).await.unwrap();
    assert_eq!(pack.filename, "yil-sonu-paketi-2026-v1");
    assert!(pack.document.title.contains("Denetim için taslak"));

    let headings: Vec<&str> = pack
        .document
        .sections
        .iter()
        .filter_map(|s| s.heading.as_deref())
        .collect();
    assert_eq!(headings.len(), 8);
    assert!(headings[0].starts_with("1. "));
    assert!(headings[1].starts_with("2. "));
    assert!(headings[2].starts_with("3. "));
    assert!(headings[3].starts_with("4. "));
    assert!(headings[4].starts_with("5. "));
    assert!(headings[5].starts_with("6. "));
    assert!(headings[6].starts_with("7. "));
    assert!(headings[7].starts_with("8. "));

    assert!(pack.document.sections[5]
        .paragraphs
        .iter()
        .any(|p| p.contains("henüz imzalanmadı")));
    assert_part8_review_labels(&pack);
    let pdf_bytes = render_text_document(&pack.document).unwrap();
    assert!(pdf_bytes.starts_with(b"%PDF-"));
}

/// Part 8 must print a Turkish review label for the months of the year, never a raw status code,
/// and at least one month must carry a real label so an all-"—" column cannot pass unnoticed.
fn assert_part8_review_labels(pack: &YearEndPack) {
    const LABELS: [&str; 4] = [
        "İnceleme bekliyor",
        "İncelendi",
        "Bulgu bildirildi",
        "Bulgu çözüldü",
    ];
    let review_column: Vec<&str> = pack.document.sections[7]
        .table
        .as_ref()
        .expect("part 8 has the month table")
        .rows
        .iter()
        .map(|row| row[4].as_str())
        .collect();
    assert!(!review_column.is_empty());
    for cell in &review_column {
        assert!(
            *cell == "—" || LABELS.contains(cell),
            "part 8 review column must use Turkish labels, got {cell}"
        );
    }
    assert!(
        review_column.contains(&"İnceleme bekliyor"),
        "an unreviewed closed month prints its label, got {review_column:?}"
    );
}

// covers: SC-07-20-02
#[tokio::test]
async fn year_end_pack_lists_every_self_approval_sm5_ec12() {
    let state = year_fixture().await;
    let closed_at = state.now();
    capture_year_snapshot(
        &state,
        SITE,
        2026,
        "solo-manager@begonya.com",
        closed_at,
        FiscalYearSnapshotStatus::Draft,
    )
    .await
    .unwrap();

    let pack = year_end_pack(&state, SITE, 2026, None).await.unwrap();
    let part5 = &pack.document.sections[4];
    assert!(part5
        .paragraphs
        .iter()
        .any(|p| p.contains("REOPEN") && p.contains("[kendi onayı]")));
    assert!(part5
        .paragraphs
        .iter()
        .any(|p| p.contains("ADJUSTMENT (WAIVER)") && p.contains("[kendi onayı]")));
    assert!(part5
        .paragraphs
        .iter()
        .all(|p| !p.contains("self-approved")));
    assert_part8_review_labels(&pack);
}

// covers: SC-07-20-03
#[tokio::test]
async fn fy4_unpaid_prior_year_debt_stays_attached_and_appears_as_opening_balance() {
    let state = year_fixture().await;
    let closed_at = state.now();
    capture_year_snapshot(
        &state,
        SITE,
        2026,
        "accountant@begonya.com",
        closed_at,
        FiscalYearSnapshotStatus::Draft,
    )
    .await
    .unwrap();

    let view = unit_year_statement(&state, SITE, 2026, UNIT).await.unwrap();
    assert!(view.owner_name.is_some(), "the statement names whose it is");
    assert_eq!(view.statement.opening_balance, Decimal::new(15000, 2));
    assert_eq!(view.statement.carried_forward_debts.len(), 1);
    assert_eq!(
        view.statement.carried_forward_debts[0].due_id,
        "due-2025-12"
    );
    assert_eq!(
        view.statement.carried_forward_debts[0].period_key,
        "2025-12"
    );

    // Original liability in `inner.dues` was never moved or re-created.
    let inner = state.inner.read().await;
    let orig = inner.dues.iter().find(|d| d.id == "due-2025-12").unwrap();
    assert_eq!(orig.period, "2025-12");
    assert_eq!(
        orig.due_date,
        NaiveDate::from_ymd_opt(2025, 12, 15).unwrap()
    );
}

// covers: SC-07-20-04
#[tokio::test]
async fn y4_final_pack_and_statements_read_only_from_snapshot_ignoring_live_mutations() {
    let state = year_fixture().await;
    let closed_at = state.now();
    capture_year_snapshot(
        &state,
        SITE,
        2026,
        "accountant@begonya.com",
        closed_at,
        FiscalYearSnapshotStatus::Draft,
    )
    .await
    .unwrap();

    let finalized = finalize_year_snapshot(&state, SITE, 2026, "manager@begonya.com", state.now())
        .await
        .unwrap();
    assert_eq!(finalized.snapshot_status, FiscalYearSnapshotStatus::Final);

    let before_statements = unit_year_statements(&state, SITE, 2026).await.unwrap();
    let before_pdf = unit_year_statement_pdf(&state, SITE, 2026, UNIT)
        .await
        .unwrap();
    assert!(before_pdf.document.title.contains("Kesinleşmiş"));

    // Mutate live dues & budgets after snapshot finalization.
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.operating_budgets.clear();
        inner.finance.adjustments.clear();
    }

    let after_pack = year_end_pack(&state, SITE, 2026, None).await.unwrap();
    assert!(after_pack.document.title.contains("Kesinleşmiş"));
    assert!(after_pack.document.sections[6].table.is_some());

    let after_statements = unit_year_statements(&state, SITE, 2026).await.unwrap();
    assert_eq!(
        before_statements[0].statement,
        after_statements[0].statement
    );
    assert!(after_statements[0].is_final);
}

// covers: SC-07-20-05
#[tokio::test]
async fn fiscal_year_pack_and_statement_http_endpoints_enforce_snapshot_and_auth() {
    let state = year_fixture().await;
    let app = sitepulse_backend::app::build_router(state.clone());
    let auth = bearer(&state, "mgr-1", Role::SiteManager, None).await;

    // Before snapshot: 404 Not Found.
    let res = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/v1/fiscal-years/2026/year-end-pack")
                .header("Authorization", &auth)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(res.status(), StatusCode::NOT_FOUND);

    // Capture snapshot and query endpoints.
    capture_year_snapshot(
        &state,
        SITE,
        2026,
        "mgr@begonya.com",
        state.now(),
        FiscalYearSnapshotStatus::Final,
    )
    .await
    .unwrap();

    let pack_res = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/v1/fiscal-years/2026/year-end-pack")
                .header("Authorization", &auth)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(pack_res.status(), StatusCode::OK);
    assert_eq!(
        pack_res.headers().get("content-type").unwrap(),
        "application/pdf"
    );

    let stmt_res = app
        .clone()
        .oneshot(
            Request::builder()
                .uri(format!("/api/v1/fiscal-years/2026/units/{UNIT}/statement"))
                .header("Authorization", &auth)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(stmt_res.status(), StatusCode::OK);

    let stmt_pdf_res = app
        .oneshot(
            Request::builder()
                .uri(format!(
                    "/api/v1/fiscal-years/2026/units/{UNIT}/statement/pdf"
                ))
                .header("Authorization", &auth)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(stmt_pdf_res.status(), StatusCode::OK);
    assert_eq!(
        stmt_pdf_res.headers().get("content-type").unwrap(),
        "application/pdf"
    );
}

// covers: SC-07-20-06
#[tokio::test]
async fn y5_reopen_voids_snapshot_across_state_reload() {
    let state = year_fixture().await;
    {
        let mut inner = state.inner.write().await;
        inner.fiscal_years[0].state = FiscalYearState::Closed;
    }
    let snap = capture_year_snapshot(
        &state,
        SITE,
        2026,
        "accountant@begonya.com",
        state.now(),
        FiscalYearSnapshotStatus::Draft,
    )
    .await
    .unwrap();
    assert_eq!(snap.snapshot_status, FiscalYearSnapshotStatus::Draft);

    // Trigger Y5 reopen on the closed fiscal year.
    {
        let mut inner = state.inner.write().await;
        let caller = manager("auditor-1");
        let target = ("fy-2026".to_string(), 2026);
        sitepulse_backend::services::fiscal_year_service::apply_period_reopen(
            &mut inner,
            &caller,
            Some(&target),
            "reopen-y5-1",
            chrono::NaiveDate::from_ymd_opt(2027, 1, 15).expect("valid date"),
        )
        .unwrap();
    }

    // Reload into a fresh AppState from the persisted FiscalYearRecord and JSON-deserialized snapshot.
    let (persisted_site, persisted_year, persisted_json) = {
        let inner = state.inner.read().await;
        let site = inner.sites.iter().find(|s| s.id == SITE).cloned().unwrap();
        let year = inner.fiscal_years[0].clone();
        let json = serde_json::to_value(&inner.fiscal_year_snapshots[0]).unwrap();
        (site, year, json)
    };

    let reloaded = AppState::new();
    {
        let mut inner = reloaded.inner.write().await;
        inner.sites.push(persisted_site);
        inner.fiscal_years.push(persisted_year);
        let loaded_snap: FiscalYearSnapshot = serde_json::from_value(persisted_json).unwrap();
        inner.fiscal_year_snapshots.push(loaded_snap);
    }

    let pack = year_end_pack(&reloaded, SITE, 2026, None).await.unwrap();
    assert!(
        pack.document.title.contains("Geçersiz (Y5)"),
        "expected voided Y5 title after reload, got: {}",
        pack.document.title
    );
    let statements = unit_year_statements(&reloaded, SITE, 2026).await.unwrap();
    assert_eq!(
        statements[0].snapshot_status,
        FiscalYearSnapshotStatus::Voided
    );
    assert!(!statements[0].is_final);
}

// covers: SC-07-20-13
#[tokio::test]
async fn resident_roles_cannot_read_aggregate_unit_year_statements() {
    let state = year_fixture().await;
    capture_year_snapshot(
        &state,
        SITE,
        2026,
        "mgr@begonya.com",
        state.now(),
        FiscalYearSnapshotStatus::Final,
    )
    .await
    .unwrap();
    let owner = bearer(&state, "owner-1", Role::HomeOwner, Some(UNIT)).await;
    let tenant = bearer(&state, "tenant-1", Role::HomeResident, None).await;
    {
        let mut inner = state.inner.write().await;
        let unit = inner.units.iter_mut().find(|unit| unit.id == UNIT).unwrap();
        unit.owner_user_id = Some("owner-1".to_string());
        unit.tenant_user_id = Some("tenant-1".to_string());
    }
    let app = sitepulse_backend::app::build_router(state.clone());
    for authorization in [&owner, &tenant] {
        for suffix in ["statement", "statement/pdf"] {
            let response = app
                .clone()
                .oneshot(
                    Request::builder()
                        .uri(format!("/api/v1/fiscal-years/2026/units/{UNIT}/{suffix}"))
                        .header("Authorization", authorization)
                        .body(Body::empty())
                        .unwrap(),
                )
                .await
                .unwrap();
            assert_eq!(response.status(), StatusCode::FORBIDDEN);
        }
    }
}

// covers: SC-07-20-13
#[tokio::test]
async fn finance_roles_read_only_their_sites_annual_unit_snapshots() {
    let state = year_fixture().await;
    capture_year_snapshot(
        &state,
        SITE,
        2026,
        "mgr@begonya.com",
        state.now(),
        FiscalYearSnapshotStatus::Final,
    )
    .await
    .unwrap();
    {
        let mut inner = state.inner.write().await;
        let mut foreign = inner.fiscal_year_snapshots[0].clone();
        foreign.site_id = "other-site".to_string();
        foreign.units[0].unit_id = "other-unit".to_string();
        inner.fiscal_year_snapshots.push(foreign);
        inner
            .accountant_data_agreements
            .push(AccountantDataAgreement {
                user_id: "accountant-test".to_string(),
                site_id: SITE.to_string(),
                signed_on: NaiveDate::from_ymd_opt(2025, 1, 1).unwrap(),
                reference: "DPA-TEST".to_string(),
            });
    }
    let app = sitepulse_backend::app::build_router(state.clone());
    for (user, role) in [
        ("manager-test", Role::SiteManager),
        ("accountant-test", Role::Accountant),
        ("auditor-test", Role::Auditor),
    ] {
        let authorization = bearer(&state, user, role, None).await;
        for suffix in ["statement", "statement/pdf"] {
            for (unit, expected) in [
                (UNIT, StatusCode::OK),
                ("other-unit", StatusCode::NOT_FOUND),
            ] {
                let response = app
                    .clone()
                    .oneshot(
                        Request::builder()
                            .uri(format!("/api/v1/fiscal-years/2026/units/{unit}/{suffix}"))
                            .header("Authorization", &authorization)
                            .body(Body::empty())
                            .unwrap(),
                    )
                    .await
                    .unwrap();
                assert_eq!(response.status(), expected, "{role:?} {unit} {suffix}");
            }
        }
    }
}

// covers: SC-07-20-14
#[tokio::test]
async fn residents_read_only_their_own_year_statement() {
    let state = year_fixture().await;
    {
        let mut inner = state.inner.write().await;
        // The prior-year debt is the former owner's; the 2026 debt is the tenant's.
        for due in &mut inner.dues {
            if due.id == "due-2025-12" {
                due.liable_person_id = Some(9001);
            } else {
                due.liable_person_id = Some(9002);
                due.debtor_type = DebtorType::Tenant;
            }
        }
    }
    let owner = bearer(&state, "owner-1", Role::HomeOwner, Some(UNIT)).await;
    let tenant = bearer(&state, "tenant-1", Role::HomeResident, None).await;
    {
        let mut inner = state.inner.write().await;
        for (user, person) in [("owner-1", 9001), ("tenant-1", 9002)] {
            inner
                .users
                .iter_mut()
                .find(|u| u.id == user)
                .unwrap()
                .person_id = Some(person);
        }
        let unit = inner.units.iter_mut().find(|unit| unit.id == UNIT).unwrap();
        unit.owner_user_id = Some("owner-1".to_string());
        unit.tenant_user_id = Some("tenant-1".to_string());
    }
    capture_year_snapshot(
        &state,
        SITE,
        2026,
        "mgr@begonya.com",
        state.now(),
        FiscalYearSnapshotStatus::Final,
    )
    .await
    .unwrap();
    let app = sitepulse_backend::app::build_router(state.clone());
    let get = |authorization: String, path: String| {
        let app = app.clone();
        async move {
            let response = app
                .oneshot(
                    Request::builder()
                        .uri(path)
                        .header("Authorization", authorization)
                        .body(Body::empty())
                        .unwrap(),
                )
                .await
                .unwrap();
            let status = response.status();
            let body = axum::body::to_bytes(response.into_body(), usize::MAX)
                .await
                .unwrap();
            (status, body)
        }
    };
    let base = format!("/api/v1/residents/{UNIT}/year-statements");

    let (status, body) = get(owner.clone(), base.clone()).await;
    assert_eq!(status, StatusCode::OK);
    let rows: Vec<ResidentYearStatement> = serde_json::from_slice(&body).unwrap();
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].debtor_type, "OWNER");
    assert_eq!(rows[0].opening_balance, Decimal::new(15000, 2));
    assert_eq!(rows[0].charges, Decimal::ZERO);

    let (status, body) = get(tenant.clone(), base.clone()).await;
    assert_eq!(status, StatusCode::OK);
    let rows: Vec<ResidentYearStatement> = serde_json::from_slice(&body).unwrap();
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].debtor_type, "TENANT");
    assert_eq!(rows[0].opening_balance, Decimal::ZERO);
    assert_eq!(rows[0].charges, Decimal::new(25000, 2));
    assert_eq!(rows[0].paid, Decimal::new(5000, 2));
    assert_eq!(
        rows[0].closing_balance,
        rows[0].charges + rows[0].late_fees - rows[0].paid
    );

    let (status, body) = get(owner.clone(), format!("{base}/2026/pdf")).await;
    assert_eq!(status, StatusCode::OK);
    assert!(body.starts_with(b"%PDF"));
    let (status, _) = get(owner, format!("{base}/2025/pdf")).await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}
