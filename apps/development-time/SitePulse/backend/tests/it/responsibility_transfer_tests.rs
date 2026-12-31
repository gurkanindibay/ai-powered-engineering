use chrono::{NaiveDate, TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::models::{
    CorrectionReplacementShare, DebtStatus, DebtorType, DecideRequest, DuesLiability, DuesPeriod,
    DuesPeriodSnapshot, DuesPeriodStatus, DuesPeriodSummary, DuesPeriodUnitSnapshot, ExpenseType,
    OccupancyHistoryItem, RequestCorrectionRequest, Role, TrialBalance,
    CORRECTION_RESPONSIBILITY_TRANSFER, REQUEST_APPROVED, REQUEST_PENDING,
};
use sitepulse_backend::services::accounting_service::AccountingService;
use sitepulse_backend::services::billing_period_service::BillingPeriodService;
use sitepulse_backend::services::correction_service::CorrectionService;
use sitepulse_backend::services::finance_common::{Caller, FinanceError};
use sitepulse_backend::services::occupancy_service::OccupancyService;
use sitepulse_backend::services::sale_clearance_service::SaleClearanceService;
use sitepulse_backend::state::AppState;

const SITE: &str = "site-1";
const UNIT: &str = "d-14";

fn d(s: &str) -> Decimal {
    Decimal::from_str_exact(s).unwrap()
}

fn date(s: &str) -> NaiveDate {
    NaiveDate::parse_from_str(s, "%Y-%m-%d").unwrap()
}

fn manager(user: &str) -> Caller {
    Caller {
        site_id: SITE.to_string(),
        user_id: user.to_string(),
        email: format!("{user}@begonya.com"),
        role: Role::SiteManager,
        unit_id: None,
    }
}

fn first_manager() -> Caller {
    manager("usr-site-manager-1")
}

fn second_manager() -> Caller {
    manager("usr-site-manager-2")
}

async fn closed_nov_open_dec_fixture() -> AppState {
    // November closed, December open: "today" must be in December 2026.
    let state =
        AppState::new_with_test_fixtures().with_clock(crate::support::clock_at(2026, 12, 10));
    let mut inner = state.inner.write().await;
    inner.dues.clear();
    inner.advance_balances.clear();
    inner.payment_receipts.clear();
    inner.payment_entries.clear();
    inner.payment_idempotency.clear();
    if let Some(site) = inner.sites.iter_mut().find(|s| s.id == SITE) {
        site.proration_enabled = true;
    }
    if let Some(unit) = inner.units.iter_mut().find(|u| u.id == UNIT) {
        unit.owner_user_id = Some("person-11".into());
        unit.tenant_user_id = None;
        unit.created_on = Some(date("2026-01-01"));
    }
    let closed_at = Utc.with_ymd_and_hms(2026, 12, 1, 9, 0, 0).unwrap();
    inner.dues_periods = vec![
        DuesPeriod {
            id: "period-nov".into(),
            site_id: SITE.into(),
            period_name: "2026-11".into(),
            due_date: date("2026-11-15"),
            status: DuesPeriodStatus::Closed,
            review_status: Default::default(),
            created_at: Some(Utc.with_ymd_and_hms(2026, 11, 1, 8, 0, 0).unwrap()),
        },
        DuesPeriod {
            id: "period-dec".into(),
            site_id: SITE.into(),
            period_name: "2026-12".into(),
            due_date: date("2026-12-15"),
            status: DuesPeriodStatus::Active,
            review_status: Default::default(),
            created_at: Some(Utc.with_ymd_and_hms(2026, 12, 1, 8, 0, 0).unwrap()),
        },
    ];
    inner.dues_period_snapshots = vec![DuesPeriodSnapshot {
        site_id: SITE.into(),
        period_id: "period-nov".into(),
        period_key: "2026-11".into(),
        accrued: d("1500.00"),
        collected: d("1500.00"),
        outstanding: Decimal::ZERO,
        corrections: Decimal::ZERO,
        per_unit: vec![DuesPeriodUnitSnapshot {
            unit_id: UNIT.into(),
            accrued: d("1500.00"),
            late_fees: Decimal::ZERO,
            collected: d("1500.00"),
            outstanding: Decimal::ZERO,
        }],
        trial_balance: TrialBalance {
            site_id: SITE.into(),
            from: None,
            to: None,
            rows: Vec::new(),
            total_debit: Decimal::ZERO,
            total_credit: Decimal::ZERO,
            balanced: true,
        },
        account_report: DuesPeriodSummary {
            period_id: "period-nov".into(),
            period_key: "2026-11".into(),
            status: DuesPeriodStatus::Closed,
            review_status: Default::default(),
            accrued: d("1500.00"),
            collected: d("1500.00"),
            outstanding: Decimal::ZERO,
            corrections: Decimal::ZERO,
            uncharged_units: None,
            per_unit: Vec::new(),
        },
        journal_entries: Vec::new(),
        snapshot_version: 1,
        closed_by: "accountant-1".into(),
        closed_at,
        accepted_warnings: Vec::new(),
        change_note: None,
    }];
    drop(inner);
    state
}

fn nov_due(id: &str, debtor_type: DebtorType, person_id: i64, paid: &str) -> DuesLiability {
    let paid_amt = d(paid);
    let status = if paid_amt >= d("1500.00") {
        DebtStatus::Paid
    } else {
        DebtStatus::Pending
    };
    DuesLiability {
        id: id.into(),
        unit_id: UNIT.into(),
        period: "November 2026".into(),
        principal_amount: d("1500.00"),
        delay_penalty: Decimal::ZERO,
        total_amount: d("1500.00") - paid_amt,
        due_date: date("2026-11-15"),
        status,
        paid_principal: paid_amt,
        paid_penalty: Decimal::ZERO,
        debtor_type,
        expense_type: ExpenseType::OperationalDues,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: Some(date("2026-11-15")),
        liable_person_id: Some(person_id),
    }
}

// covers: SC-07-12-82
#[tokio::test]
async fn rt1_responsibility_transfer_posts_in_open_month_linked_to_closed_and_credits_advance() {
    let state = closed_nov_open_dec_fixture().await;
    {
        let mut inner = state.inner.write().await;
        inner
            .dues
            .push(nov_due("nov-1", DebtorType::Owner, 11, "1500.00"));
    }

    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            RequestCorrectionRequest {
                due_id: "nov-1".into(),
                kind: CORRECTION_RESPONSIBILITY_TRANSFER.into(),
                amount: None,
                due_date: None,
                debtor_type: None,
                replacement_shares: vec![CorrectionReplacementShare {
                    debtor_type: DebtorType::Tenant,
                    amount: d("750.00"),
                    liable_person_id: Some(22),
                    due_date: None,
                }],
                reason: "Tenant moved in mid-November".into(),
            },
        )
        .await
        .unwrap();
    assert_eq!(requested.kind, CORRECTION_RESPONSIBILITY_TRANSFER);
    assert_eq!(requested.status, REQUEST_PENDING);
    assert_eq!(requested.amount, d("750.00"));

    let approved = corrections
        .decide(
            &second_manager(),
            requested.id,
            DecideRequest {
                approve: true,
                note: Some("Verified lease".into()),
            },
        )
        .await
        .unwrap();
    assert_eq!(approved.status, REQUEST_APPROVED);
    assert_eq!(approved.advance_credited, Some(d("750.00")));
    assert_eq!(approved.replacement_due_ids.len(), 1);

    let new_due_id = &approved.replacement_due_ids[0];
    let inner = state.inner.read().await;
    // Closed month snapshot is never changed.
    let snap = &inner.dues_period_snapshots[0];
    assert_eq!(snap.accrued, d("1500.00"));
    assert_eq!(snap.collected, d("1500.00"));
    // Original debtor's paid excess moved to owner advance.
    assert_eq!(inner.advance_of(UNIT, "OWNER"), d("750.00"));
    // New debt is in the open month (December 2026) and linked to 2026-11.
    let new_due = inner.dues.iter().find(|d| d.id == *new_due_id).unwrap();
    assert_eq!(new_due.period, "Aralık 2026");
    assert_eq!(new_due.debtor_type, DebtorType::Tenant);
    assert_eq!(new_due.liable_person_id, Some(22));
    assert_eq!(new_due.principal_amount, d("750.00"));
    assert_eq!(
        inner.dues_source_period.get(new_due_id).map(String::as_str),
        Some("2026-11")
    );
    drop(inner);

    // Since-close collection view lists the transfer.
    let collection = BillingPeriodService::new(&state)
        .collection(SITE, "period-nov")
        .await
        .unwrap();
    assert_eq!(collection.accrued, d("1500.00"));
    assert_eq!(collection.corrections_after_close, d("750.00"));

    // General ledger stays balanced.
    let tb = AccountingService::new(&state)
        .trial_balance(SITE, None, None)
        .await;
    assert!(tb.balanced);
}

// covers: SC-07-12-83
#[tokio::test]
async fn cr3_four_eyes_enforced_on_responsibility_transfer() {
    let state = closed_nov_open_dec_fixture().await;
    {
        let mut inner = state.inner.write().await;
        inner
            .dues
            .push(nov_due("nov-1", DebtorType::Owner, 11, "0.00"));
    }
    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            RequestCorrectionRequest {
                due_id: "nov-1".into(),
                kind: CORRECTION_RESPONSIBILITY_TRANSFER.into(),
                amount: None,
                due_date: None,
                debtor_type: None,
                replacement_shares: vec![CorrectionReplacementShare {
                    debtor_type: DebtorType::Tenant,
                    amount: d("750.00"),
                    liable_person_id: Some(22),
                    due_date: None,
                }],
                reason: "Back-dated tenant move-in".into(),
            },
        )
        .await
        .unwrap();

    let refused = {
        let mut inner = state.inner.write().await;
        inner.users.push(sitepulse_backend::models::User {
            id: "usr-site-manager-2".to_string(),
            site_id: SITE.to_string(),
            full_name: "Second Manager".to_string(),
            email: "usr-site-manager-2@example.com".to_string(),
            phone: String::new(),
            password_hash: Some("h".to_string()),
            role: Role::SiteManager,
            must_change_password: false,
            auth_provider: sitepulse_backend::models::AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: None,
        });
        drop(inner);
        corrections
            .decide(
                &first_manager(),
                requested.id,
                DecideRequest {
                    approve: true,
                    note: None,
                },
            )
            .await
    };
    assert!(matches!(refused, Err(FinanceError::Forbidden(_))));
}

// covers: SC-07-12-84
#[tokio::test]
async fn oc2_ec7_rs1_backdated_tenant_move_in_into_closed_month_creates_responsibility_transfer() {
    let state = closed_nov_open_dec_fixture().await;
    {
        let mut inner = state.inner.write().await;
        inner
            .dues
            .push(nov_due("nov-1", DebtorType::Owner, 11, "0.00"));
        inner.unit_occupancies.insert(
            UNIT.into(),
            vec![OccupancyHistoryItem {
                id: 2,
                unit_id: 14,
                person_id: 22,
                person_name: "Tenant".into(),
                person_phone: None,
                person_email: None,
                role: DebtorType::Tenant,
                start_date: "2026-11-16".into(),
                end_date: None,
                is_active: true,
                exit_balance: Decimal::ZERO,
                notes: None,
                created_at: Utc.with_ymd_and_hms(2026, 11, 1, 8, 0, 0).unwrap(),
            }],
        );
    }

    let created = OccupancyService::new(state.clone())
        .request_occupancy_corrections(&first_manager(), UNIT, date("2026-11-16"))
        .await
        .unwrap();
    assert_eq!(created.len(), 1);
    assert_eq!(created[0].kind, CORRECTION_RESPONSIBILITY_TRANSFER);
    assert_eq!(created[0].amount, d("750.00"));
    assert_eq!(
        created[0].replacement_shares[0].debtor_type,
        DebtorType::Tenant
    );
    assert_eq!(created[0].replacement_shares[0].liable_person_id, Some(22));

    CorrectionService::new(&state)
        .decide(
            &second_manager(),
            created[0].id,
            DecideRequest {
                approve: true,
                note: None,
            },
        )
        .await
        .unwrap();

    let inner = state.inner.read().await;
    assert_eq!(inner.dues_period_snapshots[0].accrued, d("1500.00"));
    let nov_owner = inner.dues.iter().find(|d| d.id == "nov-1").unwrap();
    assert_eq!(nov_owner.principal_amount, d("750.00"));
    let dec_tenant = inner
        .dues
        .iter()
        .find(|d| d.period == "Aralık 2026" && d.debtor_type == DebtorType::Tenant)
        .unwrap();
    assert_eq!(dec_tenant.principal_amount, d("750.00"));
}

// covers: SC-07-12-85
#[tokio::test]
async fn oc4_backdated_move_out_into_closed_month_creates_responsibility_transfer_for_owner_days() {
    let state = closed_nov_open_dec_fixture().await;
    {
        let mut inner = state.inner.write().await;
        inner
            .dues
            .push(nov_due("nov-1", DebtorType::Tenant, 22, "0.00"));
        inner.unit_occupancies.insert(
            UNIT.into(),
            vec![OccupancyHistoryItem {
                id: 2,
                unit_id: 14,
                person_id: 22,
                person_name: "Tenant".into(),
                person_phone: None,
                person_email: None,
                role: DebtorType::Tenant,
                start_date: "2026-01-01".into(),
                end_date: Some("2026-11-16".into()),
                is_active: false,
                exit_balance: Decimal::ZERO,
                notes: None,
                created_at: Utc.with_ymd_and_hms(2026, 11, 1, 8, 0, 0).unwrap(),
            }],
        );
    }

    let created = OccupancyService::new(state.clone())
        .request_occupancy_corrections(&first_manager(), UNIT, date("2026-11-16"))
        .await
        .unwrap();
    assert_eq!(created.len(), 1);
    assert_eq!(created[0].kind, CORRECTION_RESPONSIBILITY_TRANSFER);
    assert_eq!(created[0].amount, d("750.00"));
    assert_eq!(
        created[0].replacement_shares[0].debtor_type,
        DebtorType::Owner
    );
}

// covers: SC-07-12-86
#[tokio::test]
async fn oc6_sale_in_closed_month_keeps_closed_operational_debts_with_seller() {
    let state = closed_nov_open_dec_fixture().await;
    {
        let mut inner = state.inner.write().await;
        inner
            .dues
            .push(nov_due("nov-1", DebtorType::Owner, 11, "0.00"));
    }

    let split = OccupancyService::new(state.clone())
        .request_sale_split(&first_manager(), UNIT, 11, 33, date("2026-11-16"))
        .await
        .unwrap();
    assert!(split.is_none());
    assert!(CorrectionService::new(&state).list(SITE).await.is_empty());
}

// covers: SC-07-12-87
#[tokio::test]
async fn ec8_rs2_late_sale_moves_post_transfer_capital_installments_to_buyer() {
    let state = closed_nov_open_dec_fixture().await;
    {
        let mut inner = state.inner.write().await;
        let mut pre_sale = nov_due("cap-pre", DebtorType::Owner, 11, "0.00");
        pre_sale.expense_type = ExpenseType::CapitalDues;
        pre_sale.due_date = date("2026-11-05");
        let mut accrued_before_due_later =
            nov_due("cap-pre-not-due", DebtorType::Owner, 11, "0.00");
        accrued_before_due_later.expense_type = ExpenseType::CapitalDues;
        accrued_before_due_later.due_date = date("2026-11-30");
        let mut post_sale = nov_due("cap-post", DebtorType::Owner, 11, "1500.00");
        post_sale.expense_type = ExpenseType::CapitalDues;
        post_sale.due_date = date("2026-11-20");
        inner.dues.push(pre_sale);
        inner.dues.push(accrued_before_due_later);
        inner.dues.push(post_sale);
        inner.dues_created_at.insert(
            "cap-pre".into(),
            Utc.with_ymd_and_hms(2026, 11, 5, 7, 0, 0).unwrap(),
        );
        inner.dues_created_at.insert(
            "cap-pre-not-due".into(),
            Utc.with_ymd_and_hms(2026, 11, 10, 7, 0, 0).unwrap(),
        );
        inner.dues_created_at.insert(
            "cap-post".into(),
            Utc.with_ymd_and_hms(2026, 11, 20, 7, 0, 0).unwrap(),
        );
    }

    let transfers = SaleClearanceService::new(&state)
        .request_capital_transfer_after_sale(&first_manager(), UNIT, 11, 33, date("2026-11-10"))
        .await
        .unwrap();
    assert_eq!(transfers.len(), 1);
    assert_eq!(transfers[0].due_id, "cap-post");
    assert_eq!(transfers[0].kind, CORRECTION_RESPONSIBILITY_TRANSFER);
    assert_eq!(
        transfers[0].replacement_shares[0].liable_person_id,
        Some(33)
    );

    CorrectionService::new(&state)
        .decide(
            &second_manager(),
            transfers[0].id,
            DecideRequest {
                approve: true,
                note: None,
            },
        )
        .await
        .unwrap();

    let inner = state.inner.read().await;
    // Pre-transfer capital installments (including accrued-on-sale-date, due later) stay with seller.
    for kept in ["cap-pre", "cap-pre-not-due"] {
        assert!(inner.dues.iter().any(|d| d.id == kept
            && d.liable_person_id == Some(11)
            && d.status != DebtStatus::Cancelled));
    }
    let buyer_cap = inner
        .dues
        .iter()
        .find(|d| {
            d.period == "Aralık 2026"
                && d.expense_type == ExpenseType::CapitalDues
                && d.liable_person_id == Some(33)
        })
        .unwrap();
    assert_eq!(buyer_cap.principal_amount, d("1500.00"));
}

// covers: SC-07-12-88
#[tokio::test]
async fn rc5_responsibility_transfer_refuses_when_current_month_is_also_closed() {
    let state = closed_nov_open_dec_fixture().await;
    {
        let mut inner = state.inner.write().await;
        inner
            .dues
            .push(nov_due("nov-1", DebtorType::Owner, 11, "0.00"));
        if let Some(dec) = inner.dues_periods.iter_mut().find(|p| p.id == "period-dec") {
            dec.status = DuesPeriodStatus::Closed;
        }
    }
    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            RequestCorrectionRequest {
                due_id: "nov-1".into(),
                kind: CORRECTION_RESPONSIBILITY_TRANSFER.into(),
                amount: None,
                due_date: None,
                debtor_type: None,
                replacement_shares: vec![CorrectionReplacementShare {
                    debtor_type: DebtorType::Tenant,
                    amount: d("750.00"),
                    liable_person_id: Some(22),
                    due_date: None,
                }],
                reason: "Back-dated tenant move-in".into(),
            },
        )
        .await
        .unwrap();

    let err = corrections
        .decide(
            &second_manager(),
            requested.id,
            DecideRequest {
                approve: true,
                note: None,
            },
        )
        .await
        .unwrap_err();
    assert!(err.to_string().contains("RC-5"));
}
