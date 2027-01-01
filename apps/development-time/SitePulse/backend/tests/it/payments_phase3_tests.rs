//! SPEC-009 acceptance tests (in-memory). One or more scenarios per requirement
//! (R1–R15), including two-site isolation. PostgreSQL round trips of every
//! record are in `finance_store_pg_tests.rs` (opt-in).

use chrono::{Datelike, Days, NaiveDate, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::domain::TrIban;
use sitepulse_backend::models::*;
use sitepulse_backend::services::accounting_service::AccountingService;
use sitepulse_backend::services::analytics_service::AnalyticsService;
use sitepulse_backend::services::announcement_service::AnnouncementService;
use sitepulse_backend::services::approval_queue_service::waiting_approvals;
use sitepulse_backend::services::approval_views;
use sitepulse_backend::services::assembly_service::AssemblyService;
use sitepulse_backend::services::autopay_service::AutopayService;
use sitepulse_backend::services::bank_matching_service::BankMatchingService;
use sitepulse_backend::services::budget_compliance_service::BudgetComplianceService;
use sitepulse_backend::services::collections_service::CollectionsService;
use sitepulse_backend::services::collections_workspace_service::{
    CollectionsWorkspaceService, WorkspaceFilter,
};
use sitepulse_backend::services::dunning_service::DunningService;
use sitepulse_backend::services::finance_common::{Caller, FinanceError};
use sitepulse_backend::services::heat_share_service::HeatShareService;
use sitepulse_backend::services::kvkk_service::KvkkService;
use sitepulse_backend::services::lease_service::LeaseService;
use sitepulse_backend::services::notification_service::NotificationService;
use sitepulse_backend::services::plan_service::PlanService;
use sitepulse_backend::services::portfolio_service::{PortfolioService, MAX_COMPANY_OPTION_USERS};
use sitepulse_backend::services::receipt_document::render_text_document;
use sitepulse_backend::services::resident_request_service::{
    ResidentRequestService, ISSUE_REPORT_CATEGORIES,
};
use sitepulse_backend::services::{
    CardPaymentService, OperatingBudgetService, PaymentTrackingService,
};
use sitepulse_backend::state::AppState;

const SITE: &str = "site-1";

fn d(s: &str) -> Decimal {
    Decimal::from_str_exact(s).unwrap()
}

/// Today in the site's time zone, the date every SPEC-009 service works with.
fn today() -> NaiveDate {
    crate::support::site_today()
}

fn days_ago(n: u64) -> NaiveDate {
    today() - Days::new(n)
}

fn caller(user: &str, role: Role) -> Caller {
    Caller {
        site_id: SITE.to_string(),
        user_id: user.to_string(),
        email: format!("{}@begonya.com", user),
        role,
        unit_id: None,
    }
}

fn manager() -> Caller {
    caller("usr-site-manager-1", Role::SiteManager)
}
fn manager2() -> Caller {
    caller("usr-site-manager-2", Role::SiteManager)
}
fn auditor() -> Caller {
    caller("usr-auditor-1", Role::Auditor)
}
fn owner() -> Caller {
    Caller {
        unit_id: Some("d-14".into()),
        ..caller("usr-home-owner-1", Role::HomeOwner)
    }
}
fn tenant() -> Caller {
    Caller {
        unit_id: Some("d-15".into()),
        ..caller("usr-tenant-15", Role::HomeResident)
    }
}

fn liability(
    id: &str,
    unit: &str,
    period: &str,
    amount: &str,
    due: NaiveDate,
    debtor: DebtorType,
    kind: ExpenseType,
) -> DuesLiability {
    DuesLiability {
        id: id.to_string(),
        unit_id: unit.to_string(),
        period: period.to_string(),
        principal_amount: d(amount),
        delay_penalty: Decimal::ZERO,
        total_amount: d(amount),
        due_date: due,
        status: DebtStatus::Pending,
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        debtor_type: debtor,
        expense_type: kind,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    }
}

/// Site 1 with A-14 (owner Ahmet, land share 24, 3+1) and A-15 (owner Ahmet,
/// tenant Zeynep, land share 12, 2+1), a second manager and an auditor; no dues.
async fn fixture() -> AppState {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.advance_balances.clear();
        inner.payment_receipts.clear();
        inner.payment_entries.clear();
        inner.payment_idempotency.clear();
        let mut second = inner
            .units
            .iter()
            .find(|u| u.id == "d-14")
            .cloned()
            .unwrap();
        second.id = "d-15".into();
        second.unit_number = 15;
        second.land_share = 12;
        second.house_type = Some("2+1".into());
        second.virtual_iban = None;
        second.tenant_user_id = Some("usr-tenant-15".into());
        inner.units.push(second);
        let base = inner
            .users
            .iter()
            .find(|u| u.id == "usr-site-manager-1")
            .cloned()
            .unwrap();
        for (id, name, role, phone) in [
            (
                "usr-site-manager-2",
                "Selin Ak",
                Role::SiteManager,
                "+90 533 000 00 01",
            ),
            (
                "usr-auditor-1",
                "Kemal Denetçi",
                Role::Auditor,
                "+90 533 000 00 02",
            ),
            (
                "usr-tenant-15",
                "Zeynep Kaya",
                Role::HomeResident,
                "+90 542 333 44 55",
            ),
        ] {
            let mut u = base.clone();
            u.id = id.into();
            u.full_name = name.into();
            u.email = format!("{}@begonya.com", id);
            u.role = role;
            u.phone = phone.into();
            inner.users.push(u);
        }
    }
    state
}

async fn push_due(state: &AppState, due: DuesLiability) {
    state.inner.write().await.dues.push(due);
}

async fn due_of(state: &AppState, id: &str) -> DuesLiability {
    state
        .inner
        .read()
        .await
        .dues
        .iter()
        .find(|d| d.id == id)
        .cloned()
        .unwrap()
}

/// An approved budget for this year, in force, covering both units.
async fn approved_budget(state: &AppState) -> OperatingBudget {
    let svc = OperatingBudgetService::new(state.clone());
    let draft = svc
        .create_draft(
            SITE,
            CreateOperatingBudgetRequest {
                fiscal_year: today().year(),
                lines: vec![
                    BudgetLineInput {
                        category: "CLEANING".into(),
                        description: None,
                        annual_amount: d("36000.00"),
                        allocation_key: Some("LAND_SHARE".into()),
                        unit_weights: Vec::new(),
                    },
                    BudgetLineInput {
                        category: "RESERVE".into(),
                        description: None,
                        annual_amount: d("12000.00"),
                        allocation_key: Some("EQUAL".into()),
                        unit_weights: Vec::new(),
                    },
                ],
                ..CreateOperatingBudgetRequest::default()
            },
            "user:usr-site-manager-1 <m@x>",
        )
        .await
        .unwrap();
    svc.approve(
        SITE,
        &draft.id,
        ApproveBudgetRequest {
            assembly_decision_ref: "KD-2026/1".into(),
            assembly_decision_date: today(),
        },
    )
    .await
    .unwrap()
}

// ---------------------------------------------------------------------------
// R1: allocation keys, transition, legal basis
// ---------------------------------------------------------------------------

#[tokio::test]
// covers: SC-11-01-01
async fn when_a_budget_line_uses_house_type_or_meter_keys_then_shares_follow_the_weights() {
    let state = fixture().await;
    let svc = OperatingBudgetService::new(state.clone());
    let line = |key: &str, weights: Vec<UnitWeight>| BudgetLineInput {
        category: "ENERGY".into(),
        description: None,
        annual_amount: d("3200.00"),
        allocation_key: Some(key.into()),
        unit_weights: weights,
    };
    // HOUSE_TYPE: 1800 vs 1400 tariffs -> 1800/3200 and 1400/3200.
    let b = svc
        .create_draft(
            SITE,
            CreateOperatingBudgetRequest {
                fiscal_year: 2031,
                lines: vec![line("HOUSE_TYPE", vec![])],
                ..Default::default()
            },
            "a",
        )
        .await
        .unwrap();
    let share = |id: &str| {
        b.unit_shares
            .iter()
            .find(|s| s.unit_id == id)
            .unwrap()
            .annual_amount
    };
    assert_eq!(share("d-14"), d("1800.00"));
    assert_eq!(share("d-15"), d("1400.00"));
    // METER needs a weight for every unit.
    let missing = svc
        .create_draft(
            SITE,
            CreateOperatingBudgetRequest {
                fiscal_year: 2032,
                lines: vec![line(
                    "METER",
                    vec![UnitWeight {
                        unit_id: "d-14".into(),
                        weight: 3,
                    }],
                )],
                ..Default::default()
            },
            "a",
        )
        .await;
    assert!(missing.is_err());
    let metered = svc
        .create_draft(
            SITE,
            CreateOperatingBudgetRequest {
                fiscal_year: 2033,
                lines: vec![line(
                    "CUSTOM",
                    vec![
                        UnitWeight {
                            unit_id: "d-14".into(),
                            weight: 3,
                        },
                        UnitWeight {
                            unit_id: "d-15".into(),
                            weight: 1,
                        },
                    ],
                )],
                ..Default::default()
            },
            "a",
        )
        .await
        .unwrap();
    assert_eq!(
        metered
            .unit_shares
            .iter()
            .find(|s| s.unit_id == "d-14")
            .unwrap()
            .annual_amount,
        d("2400.00")
    );
    assert_eq!(metered.lines[0].unit_weights.len(), 2);
}

#[tokio::test]
// covers: SC-11-01-02
async fn when_a_site_requiring_a_budget_is_in_transition_then_the_tariff_accrues_and_is_reported_without_basis(
) {
    let state = fixture().await;
    state
        .inner
        .write()
        .await
        .budget_required_sites
        .push(SITE.into());
    let unit = state
        .inner
        .read()
        .await
        .units
        .iter()
        .find(|u| u.id == "d-14")
        .cloned()
        .unwrap();
    {
        let inner = state.inner.read().await;
        assert!(
            sitepulse_backend::services::operating_budget_service::operational_dues_basis_memory_fallback(
                &inner,
                &unit,
                today()
            )
            .is_err()
        );
    }
    let report = BudgetComplianceService::new(&state)
        .set_transition(
            &manager(),
            SetTransitionRequest {
                transition_days: 30,
            },
        )
        .await
        .unwrap();
    assert!(report.in_transition);
    assert!(BudgetComplianceService::new(&state)
        .set_transition(
            &manager(),
            SetTransitionRequest {
                transition_days: 91
            }
        )
        .await
        .is_err());
    {
        let inner = state.inner.read().await;
        let basis = sitepulse_backend::services::operating_budget_service::operational_dues_basis_memory_fallback(
            &inner,
            &unit,
            today(),
        )
        .unwrap();
        assert_eq!(basis.operating_budget_id, None);
    }
    push_due(
        &state,
        liability(
            "t-1",
            "d-14",
            "Bu ay",
            "1800.00",
            today(),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let report = BudgetComplianceService::new(&state).legal_basis(SITE).await;
    assert_eq!(report.operational_liabilities, 1);
    assert_eq!(report.with_legal_basis, 0);
    assert_eq!(report.without_basis[0].due_id, "t-1");
}

// ---------------------------------------------------------------------------
// R2: KVKK
// ---------------------------------------------------------------------------

#[tokio::test]
// covers: SC-11-02-01
async fn when_a_privacy_notice_is_published_then_residents_acknowledge_it_and_set_channel_consents()
{
    let state = fixture().await;
    let kvkk = KvkkService::new(&state);
    assert!(
        kvkk.acknowledge(&owner()).await.is_err(),
        "nothing to acknowledge yet"
    );
    let notice = kvkk
        .publish_notice(
            &manager(),
            PublishPrivacyNoticeRequest {
                title: "Aydınlatma Metni".into(),
                body: "Kişisel verileriniz aidat tahsilatı amacıyla işlenir.".into(),
            },
        )
        .await
        .unwrap();
    assert_eq!(notice.version, 1);
    let status = kvkk.acknowledge(&owner()).await.unwrap();
    assert!(status.acknowledged);
    let status = kvkk
        .update_consents(
            &owner(),
            UpdateConsentsRequest {
                consents: vec![ConsentUpdate {
                    channel: "SMS".into(),
                    granted: false,
                }],
            },
        )
        .await
        .unwrap();
    assert!(
        !status
            .consents
            .iter()
            .find(|c| c.channel == "SMS")
            .unwrap()
            .granted
    );
    assert!(
        status
            .consents
            .iter()
            .find(|c| c.channel == "EMAIL")
            .unwrap()
            .granted
    );
    assert!(kvkk
        .update_consents(
            &owner(),
            UpdateConsentsRequest {
                consents: vec![ConsentUpdate {
                    channel: "LETTER".into(),
                    granted: false
                }]
            }
        )
        .await
        .is_err());
}

#[tokio::test]
// covers: SC-11-02-02
async fn when_a_non_staff_role_exports_debtors_then_names_are_masked_and_every_export_is_logged() {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "x-1",
            "d-14",
            "Ekim",
            "1800.00",
            days_ago(20),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let kvkk = KvkkService::new(&state);
    let staff = kvkk.debtor_export(&manager()).await.unwrap();
    assert!(!staff.masked);
    assert_eq!(staff.rows[0].debtor_name, "Ahmet Yılmaz");
    assert_eq!(staff.rows[0].overdue_amount, d("1800.00"));
    let masked = kvkk.debtor_export(&auditor()).await.unwrap();
    assert!(masked.masked);
    assert_eq!(masked.rows[0].debtor_name, "A*** Y***");
    let resident = kvkk.debtor_export(&owner()).await.unwrap();
    assert!(resident.masked);
    let log = kvkk.access_log(&manager(), 50).await;
    assert_eq!(
        log.iter()
            .filter(|e| e.resource == "DEBTOR_EXPORT" && e.action == ACCESS_EXPORT)
            .count(),
        3
    );
}

#[tokio::test]
// covers: SC-11-02-03
async fn when_retention_is_reviewed_then_ledger_records_keep_ten_years_and_old_logs_are_purged() {
    let state = fixture().await;
    let kvkk = KvkkService::new(&state);
    assert!(matches!(
        kvkk.set_retention(
            &manager(),
            SetRetentionPolicyRequest {
                category: "FINANCIAL_RECORDS".into(),
                retention_months: 24
            }
        )
        .await,
        Err(FinanceError::Conflict(_))
    ));
    kvkk.set_retention(
        &manager(),
        SetRetentionPolicyRequest {
            category: "ACCESS_LOG".into(),
            retention_months: 1,
        },
    )
    .await
    .unwrap();
    let mut old = kvkk
        .log_access(&manager(), ACCESS_VIEW, "STATEMENT", None, None)
        .await
        .unwrap();
    old.occurred_at = Utc::now() - chrono::Duration::days(60);
    state.inner.write().await.finance.access_log[0] = old;
    let review = kvkk.retention_review(&manager(), false).await.unwrap();
    assert_eq!(
        review
            .rows
            .iter()
            .find(|r| r.category == "ACCESS_LOG")
            .unwrap()
            .records_past_retention,
        1
    );
    let purged = kvkk.retention_review(&manager(), true).await.unwrap();
    assert_eq!(purged.purged, 1);
    assert!(state.inner.read().await.finance.access_log.is_empty());
}

// ---------------------------------------------------------------------------
// R3: KMK 22
// ---------------------------------------------------------------------------

#[tokio::test]
// covers: SC-11-03-01
async fn when_a_tenant_has_a_lease_then_owner_operational_debts_are_claimable_up_to_the_unpaid_rent(
) {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "o-1",
            "d-15",
            "Ekim",
            "20000.00",
            days_ago(30),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    push_due(
        &state,
        liability(
            "c-1",
            "d-15",
            "Çatı",
            "50000.00",
            days_ago(30),
            DebtorType::Owner,
            ExpenseType::CapitalDues,
        ),
    )
    .await;
    let leases = LeaseService::new(&state);
    leases
        .upsert(
            &manager(),
            UpsertLeaseRequest {
                unit_id: "d-15".into(),
                tenant_name: "Zeynep Kaya".into(),
                tenant_user_ref: None,
                monthly_rent: d("15000.00"),
                lease_start: today() - Days::new(10),
                lease_end: None,
                rent_paid_through: Some(today() + Days::new(5)),
            },
        )
        .await
        .unwrap();
    let report = leases.joint_exposure(SITE).await;
    let row = &report.rows[0];
    assert_eq!(
        row.owner_open_operational,
        d("20000.00"),
        "capital dues are not common expenses"
    );
    assert_eq!(row.rent_cap, d("15000.00"), "the next rent instalment only");
    assert_eq!(row.claimable_from_tenant, d("15000.00"));
    assert!(report.legal_note.contains("KMK 22"));
}

#[tokio::test]
// covers: SC-11-03-02
async fn when_a_tenant_pays_owner_capital_dues_then_the_receipt_cites_kmk22_and_a_rent_certificate_is_issued(
) {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "c-2",
            "d-15",
            "Çatı 1/2",
            "2500.00",
            days_ago(5),
            DebtorType::Owner,
            ExpenseType::CapitalDues,
        ),
    )
    .await;
    let receipt = PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.into()),
            unit_id: "d-15".into(),
            amount: d("2500.00"),
            payer_name: "Zeynep Kaya".into(),
            payer_role: DebtorType::Tenant,
            payment_channel: PaymentChannel::BankTransfer,
            description: Some("DEMİRBAŞ çatı katılımı".into()),
            settles_owner_capital_dues: true,
            settles_tenant_joint_liability: false,
            ..Default::default()
        })
        .await
        .unwrap();
    assert!(receipt.is_rent_offset_eligible);
    assert!(receipt
        .legal_statutory_note
        .as_deref()
        .unwrap()
        .contains("KMK Madde 22"));
    // R15: the v2 hash covers the payer and allocation lines.
    assert_eq!(
        receipt.verification_hash,
        PaymentTrackingService::compute_verification_hash_v2(&receipt)
    );
    let doc = LeaseService::new(&state)
        .rent_deduction_certificate(SITE, &receipt.receipt_number)
        .await
        .unwrap();
    assert_eq!(doc.title, "KİRA BEDELİNDEN MAHSUP BELGESİ");
    let bytes = render_text_document(&doc).unwrap();
    assert!(bytes.starts_with(b"%PDF"));
}

// ---------------------------------------------------------------------------
// R4: notifications and dunning
// ---------------------------------------------------------------------------

#[tokio::test]
// covers: SC-11-04-01
// covers: SC-11-04-05
async fn when_dunning_runs_then_the_due_step_is_sent_once_and_disputed_items_are_paused() {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "dn-1",
            "d-14",
            "Ekim",
            "1800.00",
            days_ago(12),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    push_due(
        &state,
        liability(
            "dn-2",
            "d-14",
            "Kasım",
            "1800.00",
            days_ago(12),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    ResidentRequestService::new(&state)
        .create_dispute(
            &owner(),
            "d-14",
            CreateDisputeRequest {
                due_id: "dn-2".into(),
                reason: "Bu dönemi nakit ödedim".into(),
            },
        )
        .await
        .unwrap();
    let dunning = DunningService::new(&state);
    let preview = dunning.preview(SITE, None).await.unwrap();
    assert_eq!(preview.planned.len(), 1);
    assert_eq!(preview.planned[0].period, "Ekim");
    assert_eq!(preview.sent, 0);
    assert!(
        dunning.action_views(SITE).await.is_empty(),
        "a preview sends and records nothing"
    );
    let report = dunning.run(SITE, None).await.unwrap();
    let history = dunning.action_views(SITE).await;
    assert_eq!(history[0].period, "Ekim");
    assert!(!history[0].unit_label.is_empty());
    assert!(!history[0].debtor_name.is_empty());
    assert_eq!(report.examined, 2);
    assert_eq!(report.paused, 1);
    assert_eq!(report.actions.len(), 1);
    assert_eq!(report.actions[0].channel, "SMS", "D+10 step");
    assert_eq!(report.sent, 1);
    let again = dunning.run(SITE, None).await.unwrap();
    assert!(again.actions.is_empty(), "a step runs once per liability");
    let later = dunning
        .run(SITE, Some(today() + Days::new(20)))
        .await
        .unwrap();
    assert_eq!(later.actions[0].kind, "WRITTEN_WARNING");
    let letter = dunning.notice_letter(SITE, "dn-1").await.unwrap();
    assert!(render_text_document(&letter).unwrap().starts_with(b"%PDF"));
}

#[tokio::test]
// covers: SC-11-04-02
async fn when_a_resident_opts_out_of_sms_then_reminders_are_blocked_but_legal_notices_go_out() {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "dn-3",
            "d-14",
            "Ekim",
            "1800.00",
            days_ago(12),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    KvkkService::new(&state)
        .update_consents(
            &owner(),
            UpdateConsentsRequest {
                consents: vec![ConsentUpdate {
                    channel: "SMS".into(),
                    granted: false,
                }],
            },
        )
        .await
        .unwrap();
    let report = DunningService::new(&state).run(SITE, None).await.unwrap();
    assert_eq!(report.blocked, 1);
    let log = state.inner.read().await.finance.notifications.clone();
    assert!(log[0]
        .block_reason
        .as_deref()
        .unwrap()
        .contains("opted out"));
    let later = DunningService::new(&state)
        .run(SITE, Some(today() + Days::new(20)))
        .await
        .unwrap();
    assert_eq!(
        later.sent, 1,
        "the written warning does not depend on consent"
    );
}

#[tokio::test]
// covers: SC-11-04-03
async fn when_a_debt_notice_targets_a_group_channel_then_it_is_blocked_and_logged() {
    let state = fixture().await;
    let n = NotificationService::new(&state);
    let blocked = n
        .broadcast(
            &manager(),
            "WHATSAPP_GROUP",
            "DEBT_REMINDER",
            "Borçlu listesi",
            "...",
        )
        .await
        .unwrap();
    assert_eq!(blocked.status, NOTIFY_BLOCKED);
    assert!(blocked.block_reason.unwrap().contains("KVKK"));
    let ok = n
        .broadcast(
            &manager(),
            "NOTICE_BOARD",
            "SYSTEM",
            "Asansör bakımı",
            "Yarın 10:00",
        )
        .await
        .unwrap();
    assert_eq!(ok.status, NOTIFY_SENT);
    assert_eq!(n.list(&manager(), 10).await.len(), 2);
    assert!(
        n.list(&owner(), 10).await.is_empty(),
        "residents see only their own messages"
    );
}

#[tokio::test]
async fn when_a_site_announcement_is_published_then_residents_can_read_it() {
    let state = fixture().await;
    let service = NotificationService::new(&state);
    let announcement = service
        .broadcast(
            &manager(),
            "NOTICE_BOARD",
            "ANNOUNCEMENT",
            "Planlı Su Kesintisi",
            "Salı 10:00-14:00",
        )
        .await
        .unwrap();

    assert_eq!(announcement.status, NOTIFY_SENT);
    let resident_notices = service.list(&owner(), 10).await;
    assert_eq!(resident_notices.len(), 1);
    assert_eq!(resident_notices[0].subject, "Planlı Su Kesintisi");
    assert_eq!(resident_notices[0].body, "Salı 10:00-14:00");
}

// covers: SC-02-05-07
#[tokio::test]
async fn when_an_announcement_is_saved_unchanged_then_it_carries_no_edit_time() {
    let state = fixture().await;
    let made = NotificationService::new(&state)
        .broadcast(&manager(), "NOTICE_BOARD", "ANNOUNCEMENT", "Su", "Salı")
        .await
        .unwrap();
    let service = AnnouncementService::new(&state);

    service
        .edit(&manager(), made.id, " Su ", "Salı\n")
        .await
        .unwrap();
    let list = service.site_announcements(SITE).await;
    assert!(list.items[0].edited_at.is_none());

    service
        .edit(&manager(), made.id, "Su", "Çarşamba")
        .await
        .unwrap();
    let list = service.site_announcements(SITE).await;
    assert!(list.items[0].edited_at.is_some());
}

#[tokio::test]
async fn when_no_announcement_exists_then_the_site_list_is_empty_and_not_fabricated() {
    let state = fixture().await;
    let list = AnnouncementService::new(&state)
        .site_announcements(SITE)
        .await;
    assert_eq!(list.count, 0);
    assert!(list.items.is_empty());
}

#[tokio::test]
async fn when_announcements_are_published_then_the_list_is_tenant_scoped_and_newest_first() {
    let state = fixture().await;
    let service = NotificationService::new(&state);
    for title in ["Birinci", "İkinci"] {
        service
            .broadcast(&manager(), "NOTICE_BOARD", "ANNOUNCEMENT", title, "Gövde")
            .await
            .unwrap();
    }
    // A debt notice is not an announcement and must not be listed.
    service
        .broadcast(&manager(), "NOTICE_BOARD", "SYSTEM", "Sistem", "Gövde")
        .await
        .unwrap();

    let list = AnnouncementService::new(&state)
        .site_announcements(SITE)
        .await;
    assert_eq!(list.count, 2);
    assert_eq!(list.items[0].title, "İkinci");
    assert_eq!(list.items[1].title, "Birinci");
    // Another tenant sees none of them.
    assert_eq!(
        AnnouncementService::new(&state)
            .site_announcements("site-other")
            .await
            .count,
        0
    );
}

#[tokio::test]
async fn when_a_resident_files_an_issue_report_then_it_is_stored_with_a_reference_and_listed() {
    let state = fixture().await;
    let svc = ResidentRequestService::new(&state);
    assert!(matches!(
        svc.create_issue_report(
            &owner(),
            "d-14",
            CreateIssueReportRequest {
                category: "Asansör".into(),
                description: "abc".into(),
            },
        )
        .await,
        Err(FinanceError::Invalid(_))
    ));
    let receipt = svc
        .create_issue_report(
            &owner(),
            "d-14",
            CreateIssueReportRequest {
                category: "Asansör".into(),
                description: "  Asansör 3. katta takılıyor  ".into(),
            },
        )
        .await
        .unwrap();
    assert_eq!(receipt.reference, format!("TLP-{}", receipt.report.id));
    assert_ne!(receipt.reference, "TLP-842");
    assert_eq!(receipt.report.status, "OPEN");
    assert_eq!(receipt.report.description, "Asansör 3. katta takılıyor");
    assert_eq!(receipt.report.reported_by, owner().actor());

    // The unit sees it; the manager sees it in the site queue; another unit does not.
    assert_eq!(svc.issue_reports(&owner(), Some("d-14")).await.len(), 1);
    assert_eq!(svc.issue_reports(&manager(), None).await.len(), 1);
    assert!(svc.issue_reports(&tenant(), Some("d-15")).await.is_empty());
}

#[tokio::test]
async fn when_an_issue_report_category_is_not_offered_then_it_is_refused() {
    let state = fixture().await;
    let svc = ResidentRequestService::new(&state);
    let too_long = "x".repeat(40);
    for category in ["Başka", "asansör ", too_long.as_str()] {
        let result = svc
            .create_issue_report(
                &owner(),
                "d-14",
                CreateIssueReportRequest {
                    category: category.into(),
                    description: "Bir sorun var".into(),
                },
            )
            .await;
        assert!(
            matches!(result, Err(FinanceError::Invalid(_))),
            "category {category:?} must be refused"
        );
    }
    for category in ISSUE_REPORT_CATEGORIES {
        svc.create_issue_report(
            &owner(),
            "d-14",
            CreateIssueReportRequest {
                category: category.into(),
                description: "Bir sorun var".into(),
            },
        )
        .await
        .unwrap();
    }
}

#[tokio::test]
async fn when_unit_announcements_are_requested_then_the_unit_resolves_the_site() {
    let state = fixture().await;
    NotificationService::new(&state)
        .broadcast(
            &manager(),
            "NOTICE_BOARD",
            "ANNOUNCEMENT",
            "Duyuru",
            "Gövde",
        )
        .await
        .unwrap();
    let svc = AnnouncementService::new(&state);
    assert_eq!(svc.unit_announcements(SITE, "d-14").await.unwrap().count, 1);
    // A unit that is not in the caller's site is refused, never read across tenants.
    assert!(matches!(
        svc.unit_announcements("site-other", "d-14").await,
        Err(FinanceError::NotFound(_))
    ));
    assert!(matches!(
        svc.unit_announcements(SITE, "no-such-unit").await,
        Err(FinanceError::NotFound(_))
    ));
}

#[tokio::test]
async fn when_an_issue_report_targets_an_unknown_unit_then_it_is_refused() {
    let state = fixture().await;
    let result = ResidentRequestService::new(&state)
        .create_issue_report(
            &owner(),
            "no-such-unit",
            CreateIssueReportRequest {
                category: "Diğer".into(),
                description: "Bir sorun var".into(),
            },
        )
        .await;
    assert!(matches!(result, Err(FinanceError::NotFound(_))));
}

// ---------------------------------------------------------------------------
// R5: virman requests and disputes
// ---------------------------------------------------------------------------

#[tokio::test]
// covers: SC-11-05-01
// covers: SC-11-05-95
async fn when_a_tenant_requests_a_virman_and_staff_approve_then_the_owner_debt_is_settled_from_the_tenant_advance(
) {
    let state = fixture().await;
    // Due today: no KMK 20 penalty has accrued, so 400 settles it exactly.
    push_due(
        &state,
        liability(
            "vc-1",
            "d-15",
            "Çatı",
            "400.00",
            today(),
            DebtorType::Owner,
            ExpenseType::CapitalDues,
        ),
    )
    .await;
    state.inner.write().await.advance_balances.insert(
        "d-15".into(),
        UnitAdvance {
            owner: Decimal::ZERO,
            tenant: d("500.00"),
        },
    );
    let svc = ResidentRequestService::new(&state);
    assert!(matches!(
        svc.create_virman_request(
            &tenant(),
            "d-15",
            CreateVirmanRequest {
                amount: d("100.00"),
                source_debtor: Some("OWNER".into()),
                note: None
            }
        )
        .await,
        Err(FinanceError::Forbidden(_))
    ));
    assert!(matches!(
        svc.create_virman_request(
            &tenant(),
            "d-15",
            CreateVirmanRequest {
                amount: d("900.00"),
                source_debtor: None,
                note: None
            }
        )
        .await,
        Err(FinanceError::Conflict(_))
    ));
    let req = svc
        .create_virman_request(
            &tenant(),
            "d-15",
            CreateVirmanRequest {
                amount: d("400.00"),
                source_debtor: None,
                note: Some("Kira mahsubu".into()),
            },
        )
        .await
        .unwrap();
    assert_eq!(req.source_debtor, "TENANT");
    // #1861: one waiting request per account.
    assert!(matches!(
        svc.create_virman_request(
            &tenant(),
            "d-15",
            CreateVirmanRequest {
                amount: d("50.00"),
                source_debtor: None,
                note: None
            }
        )
        .await,
        Err(FinanceError::Conflict(_))
    ));
    // A rejection tells the resident why.
    assert!(matches!(
        svc.decide_virman(
            &manager(),
            req.id,
            DecideRequest {
                approve: false,
                note: None
            }
        )
        .await,
        Err(FinanceError::Invalid(_))
    ));
    let decided = svc
        .decide_virman(
            &manager(),
            req.id,
            DecideRequest {
                approve: true,
                note: None,
            },
        )
        .await
        .unwrap();
    assert_eq!(decided.status, REQUEST_APPROVED);
    assert!(decided.receipt_number.is_some());
    assert_eq!(due_of(&state, "vc-1").await.status, DebtStatus::Paid);
    assert!(svc
        .decide_virman(
            &manager(),
            req.id,
            DecideRequest {
                approve: true,
                note: None
            }
        )
        .await
        .is_err());
}

#[tokio::test]
// covers: SC-11-05-02
async fn when_a_dispute_is_resolved_then_dunning_resumes() {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "ds-1",
            "d-15",
            "Ekim",
            "900.00",
            days_ago(4),
            DebtorType::Tenant,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let svc = ResidentRequestService::new(&state);
    assert!(matches!(
        svc.create_dispute(
            &owner(),
            "d-15",
            CreateDisputeRequest {
                due_id: "ds-1".into(),
                reason: "Kiracının borcu bana yazılmış".into()
            }
        )
        .await,
        Err(FinanceError::Forbidden(_))
    ));
    let dispute = svc
        .create_dispute(
            &tenant(),
            "d-15",
            CreateDisputeRequest {
                due_id: "ds-1".into(),
                reason: "Tutar yanlış hesaplanmış".into(),
            },
        )
        .await
        .unwrap();
    assert_eq!(
        DunningService::new(&state)
            .run(SITE, None)
            .await
            .unwrap()
            .paused,
        1
    );
    svc.resolve_dispute(
        &manager(),
        dispute.id,
        ResolveDisputeRequest {
            accept: false,
            note: "Tutar doğru".into(),
        },
    )
    .await
    .unwrap();
    assert_eq!(
        DunningService::new(&state)
            .run(SITE, None)
            .await
            .unwrap()
            .actions
            .len(),
        1
    );
}

// ---------------------------------------------------------------------------
// R6: autopay
// ---------------------------------------------------------------------------

async fn saved_card(state: &AppState) -> SavedPaymentMethod {
    push_due(
        state,
        liability(
            "ap-0",
            "d-14",
            "Önceki",
            "100.00",
            today() + Days::new(10),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let cards = CardPaymentService::new(state.clone());
    let intent = cards
        .create_intent(
            "d-14",
            CreatePaymentIntentRequest {
                amount: d("100.00"),
                debtor_type: None,
                pays_tenant_liability: false,
                payer_name: None,
                designation: None,
            },
            Some("OWNER"),
            "user:usr-home-owner-1 <a@b>",
        )
        .await
        .unwrap();
    AutopayService::new(state)
        .set_intent_options(&intent.id, Some(3), true)
        .await
        .unwrap();
    assert!(
        AutopayService::new(state)
            .set_intent_options(&intent.id, Some(5), false)
            .await
            .is_err(),
        "5 instalments are not offered"
    );
    cards
        .apply_provider_event(ProviderWebhookEvent {
            provider: intent.provider.clone(),
            provider_ref: intent.provider_ref.clone(),
            status: INTENT_CAPTURED.into(),
            amount: intent.amount,
            fee_amount: None,
            three_ds_status: Some("Y".into()),
            failure_reason: None,
        })
        .await
        .unwrap();
    let methods = state.inner.read().await.finance.payment_methods.clone();
    assert_eq!(methods.len(), 1, "the sandbox saved the card's token");
    assert_eq!(methods[0].last4, "4242");
    methods[0].clone()
}

#[tokio::test]
// covers: SC-11-06-01
async fn when_autopay_runs_then_due_items_are_charged_once_through_the_ingestion_path() {
    let state = fixture().await;
    let card = saved_card(&state).await;
    push_due(
        &state,
        liability(
            "ap-1",
            "d-14",
            "Bu ay",
            "1800.00",
            today(),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let autopay = AutopayService::new(&state);
    let mandate = autopay
        .create_mandate(
            &owner(),
            "d-14",
            CreateMandateRequest {
                payment_method_id: card.id,
                debtor_type: None,
                max_amount: None,
            },
        )
        .await
        .unwrap();
    assert!(autopay
        .create_mandate(
            &owner(),
            "d-14",
            CreateMandateRequest {
                payment_method_id: card.id,
                debtor_type: None,
                max_amount: None
            }
        )
        .await
        .is_err());
    let report = autopay.run(SITE, None).await.unwrap();
    assert_eq!(report.charged, 1);
    assert!(report.attempts[0].receipt_number.is_some());
    assert_eq!(due_of(&state, "ap-1").await.status, DebtStatus::Paid);
    assert_eq!(
        autopay.run(SITE, None).await.unwrap().attempts.len(),
        0,
        "charged once"
    );
    let overview = autopay.overview(&owner(), "d-14").await.unwrap();
    assert_eq!(overview.mandates[0].id, mandate.id);
    let json = serde_json::to_string(&overview.payment_methods[0]).unwrap();
    assert!(
        !json.contains("tok_"),
        "the provider token never leaves the backend"
    );
}

#[tokio::test]
// covers: SC-11-06-02
async fn when_a_card_is_declined_then_the_due_stays_open_and_is_retried_and_an_expired_card_suspends_the_mandate(
) {
    let state = fixture().await;
    let card = saved_card(&state).await;
    {
        let mut inner = state.inner.write().await;
        inner.finance.payment_methods[0].token_ref = "tok_decline_1".into();
    }
    push_due(
        &state,
        liability(
            "ap-2",
            "d-14",
            "Bu ay",
            "1800.00",
            today(),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let autopay = AutopayService::new(&state);
    autopay
        .create_mandate(
            &owner(),
            "d-14",
            CreateMandateRequest {
                payment_method_id: card.id,
                debtor_type: None,
                max_amount: None,
            },
        )
        .await
        .unwrap();
    let first = autopay.run(SITE, None).await.unwrap();
    assert_eq!(first.declined, 1);
    assert_eq!(
        first.attempts[0].next_retry_on,
        Some(today() + Days::new(2))
    );
    assert!(first.attempts[0].receipt_number.is_none());
    assert_ne!(due_of(&state, "ap-2").await.status, DebtStatus::Paid);
    let log = state.inner.read().await.finance.notifications.clone();
    assert!(
        log.iter()
            .any(|n| n.body.contains("kartınızdan ₺1.800,00 tahsil edilemedi")),
        "Turkish money format in the decline message: {log:?}"
    );
    assert!(
        autopay.run(SITE, None).await.unwrap().attempts.is_empty(),
        "not before the retry date"
    );
    let retry = autopay
        .run(SITE, Some(today() + Days::new(2)))
        .await
        .unwrap();
    assert_eq!(retry.attempts[0].attempt_no, 2);
    assert_eq!(
        retry.attempts[0].next_retry_on,
        Some(today() + Days::new(5))
    );
    {
        let mut inner = state.inner.write().await;
        inner.finance.payment_methods[0].token_ref = "tok_expired".into();
    }
    let expired = autopay
        .run(SITE, Some(today() + Days::new(5)))
        .await
        .unwrap();
    assert_eq!(expired.suspended, 1);
    assert_eq!(
        state.inner.read().await.finance.mandates[0].status,
        MANDATE_SUSPENDED
    );
}

// ---------------------------------------------------------------------------
// R7: expenses, ledger, account report, reserve fund
// ---------------------------------------------------------------------------

fn iban() -> String {
    TrIban::from_bban("0006200000000000000001")
        .unwrap()
        .into_string()
}

async fn vendor(state: &AppState) -> Vendor {
    AccountingService::new(state)
        .create_vendor(
            &manager(),
            CreateVendorRequest {
                name: "Temiz A.Ş.".into(),
                tax_id: "0010180009".into(),
                iban: Some(iban()),
                email: None,
                phone: None,
            },
        )
        .await
        .unwrap()
}

fn expense(vendor: i64, number: &str, net: &str, category: &str) -> CreateExpenseRequest {
    CreateExpenseRequest {
        vendor_id: vendor,
        invoice_number: number.into(),
        invoice_date: today(),
        due_date: None,
        category: category.into(),
        description: None,
        net_amount: d(net),
        vat_amount: Decimal::ZERO,
        document_ref: None,
        post_in_open_month: false,
    }
}

#[tokio::test]
// covers: SC-11-07-01
async fn when_an_expense_is_approved_then_four_eyes_and_the_auditor_threshold_apply() {
    let state = fixture().await;
    let acc = AccountingService::new(&state);
    assert!(
        acc.create_vendor(
            &manager(),
            CreateVendorRequest {
                name: "X".into(),
                tax_id: "0010180006".into(),
                iban: None,
                email: None,
                phone: None
            }
        )
        .await
        .is_err(),
        "VKN checksum"
    );
    let v = vendor(&state).await;
    let small = acc
        .create_expense(&manager(), expense(v.id, "F-1", "10000.00", "CLEANING"))
        .await
        .unwrap();
    assert!(matches!(
        acc.approve_expense(&manager(), small.invoice.id).await,
        Err(FinanceError::Forbidden(_))
    ));
    assert!(!small.auditor_may_approve);
    assert!(matches!(
        acc.approve_expense(&auditor(), small.invoice.id).await,
        Err(FinanceError::Forbidden(_))
    ));
    let approved = acc
        .approve_expense(&manager2(), small.invoice.id)
        .await
        .unwrap();
    assert_eq!(approved.invoice.status, EXPENSE_APPROVED);
    let paid = acc
        .pay_expense(
            &manager(),
            small.invoice.id,
            PayExpenseRequest {
                amount: d("4000.00"),
                paid_on: None,
                method: None,
                reference: None,
            },
        )
        .await
        .unwrap();
    assert_eq!(paid.invoice.status, EXPENSE_PARTIALLY_PAID);
    assert!(acc
        .pay_expense(
            &manager(),
            small.invoice.id,
            PayExpenseRequest {
                amount: d("7000.00"),
                paid_on: None,
                method: None,
                reference: None
            }
        )
        .await
        .is_err());

    let large = acc
        .create_expense(&manager(), expense(v.id, "F-2", "30000.00", "MAINTENANCE"))
        .await
        .unwrap();
    let after_manager = acc
        .approve_expense(&manager2(), large.invoice.id)
        .await
        .unwrap();
    assert_eq!(after_manager.invoice.status, EXPENSE_PENDING);
    assert!(after_manager.needs_auditor);
    assert!(after_manager.auditor_may_approve);
    let after_auditor = acc
        .approve_expense(&auditor(), large.invoice.id)
        .await
        .unwrap();
    assert_eq!(after_auditor.invoice.status, EXPENSE_APPROVED);
    let auditor_first = acc
        .create_expense(&manager(), expense(v.id, "F-3", "30000.00", "MAINTENANCE"))
        .await
        .unwrap();
    let signed = acc
        .approve_expense(&auditor(), auditor_first.invoice.id)
        .await
        .unwrap();
    assert_eq!(signed.invoice.status, EXPENSE_PENDING);
    assert!(!signed.auditor_may_approve);
    assert!(
        acc.create_expense(&manager(), expense(v.id, "F-2", "1.00", "OTHER"))
            .await
            .is_err(),
        "duplicate invoice"
    );
}

#[tokio::test]
// covers: SC-11-07-02
async fn when_the_ledger_is_derived_then_the_trial_balance_balances_and_receivables_equal_open_dues(
) {
    let state = fixture().await;
    approved_budget(&state).await;
    push_due(
        &state,
        liability(
            "gl-1",
            "d-14",
            "Ekim",
            "1800.00",
            days_ago(40),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    push_due(
        &state,
        liability(
            "gl-2",
            "d-15",
            "Kasım",
            "1400.00",
            today(),
            DebtorType::Tenant,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    {
        let mut inner = state.inner.write().await;
        let due = inner.dues.iter_mut().find(|d| d.id == "gl-1").unwrap();
        due.delay_penalty = d("90.00");
        due.total_amount = d("1890.00");
    }
    PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.into()),
            unit_id: "d-15".into(),
            amount: d("1500.00"),
            payer_name: "Zeynep Kaya".into(),
            payer_role: DebtorType::Tenant,
            payment_channel: PaymentChannel::VirtualIban,
            ..Default::default()
        })
        .await
        .unwrap();
    let acc = AccountingService::new(&state);
    let v = vendor(&state).await;
    let e = acc
        .create_expense(&manager(), expense(v.id, "F-9", "2000.00", "CLEANING"))
        .await
        .unwrap();
    acc.approve_expense(&manager2(), e.invoice.id)
        .await
        .unwrap();
    acc.pay_expense(
        &manager(),
        e.invoice.id,
        PayExpenseRequest {
            amount: d("2000.00"),
            paid_on: None,
            method: None,
            reference: None,
        },
    )
    .await
    .unwrap();
    assert!(
        acc.create_journal_entry(
            &manager(),
            CreateJournalEntryRequest {
                entry_date: None,
                kind: Some("RESERVE_ALLOCATION".into()),
                description: "Yedek akçe".into(),
                lines: vec![
                    JournalLineInput {
                        account_code: "690".into(),
                        debit: d("500.00"),
                        credit: Decimal::ZERO
                    },
                    JournalLineInput {
                        account_code: "549".into(),
                        debit: Decimal::ZERO,
                        credit: d("400.00")
                    }
                ]
            }
        )
        .await
        .is_err(),
        "unbalanced"
    );
    acc.create_journal_entry(
        &manager(),
        CreateJournalEntryRequest {
            entry_date: None,
            kind: Some("RESERVE_ALLOCATION".into()),
            description: "Yedek akçe ayrıldı".into(),
            lines: vec![
                JournalLineInput {
                    account_code: "690".into(),
                    debit: d("500.00"),
                    credit: Decimal::ZERO,
                },
                JournalLineInput {
                    account_code: "549".into(),
                    debit: Decimal::ZERO,
                    credit: d("500.00"),
                },
            ],
        },
    )
    .await
    .unwrap();

    let tb = acc.trial_balance(SITE, None, None).await;
    assert!(tb.balanced);
    let receivable = tb
        .rows
        .iter()
        .find(|r| r.account_code == "120")
        .unwrap()
        .balance;
    let open: Decimal = state
        .inner
        .read()
        .await
        .dues
        .iter()
        .map(|due| {
            // The ledger books the late fee accrued up to today, like the dashboard.
            let live = sitepulse_backend::services::DuesCalculationService::new()
                .calculate_delay_penalty(due.clone(), today());
            sitepulse_backend::services::dues_ledger::outstanding(&live)
        })
        .sum();
    assert_eq!(receivable, open);
    assert_eq!(
        tb.rows
            .iter()
            .find(|r| r.account_code == "340")
            .unwrap()
            .balance,
        d("100.00"),
        "the tenant's surplus is an advance"
    );
    assert_eq!(
        tb.rows
            .iter()
            .find(|r| r.account_code == "320")
            .unwrap()
            .balance,
        Decimal::ZERO
    );

    let bva = acc.budget_vs_actual(SITE, today().year()).await;
    let cleaning = bva.rows.iter().find(|r| r.category == "CLEANING").unwrap();
    assert_eq!(cleaning.budgeted, d("36000.00"));
    assert_eq!(cleaning.actual, d("2000.00"));
    let reserve = acc.reserve_fund(SITE, today().year()).await;
    assert_eq!(reserve.target, d("12000.00"));
    assert_eq!(reserve.balance, d("500.00"));
    let report = acc.account_report(SITE, today().year()).await.unwrap();
    assert!(report.trial_balance_balanced);
    assert_eq!(report.receivables_outstanding, open);
    assert!(
        render_text_document(&AccountingService::account_report_document(&report))
            .unwrap()
            .starts_with(b"%PDF")
    );
}

// ---------------------------------------------------------------------------
// R8: collections
// ---------------------------------------------------------------------------

#[tokio::test]
// covers: SC-11-08-01
async fn when_a_case_reaches_enforcement_then_it_needs_a_legal_basis_and_the_lawyer_reads_the_pack_by_token(
) {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "cl-1",
            "d-14",
            "Ağustos",
            "1800.00",
            days_ago(70),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let col = CollectionsService::new(&state);
    let case = col
        .open_case(
            &manager(),
            OpenCaseRequest {
                unit_id: "d-14".into(),
                debtor_type: None,
                due_ids: vec![],
                note: None,
            },
        )
        .await
        .unwrap();
    assert_eq!(case.case.status, "REMINDED");
    assert!(!case.evidence_ready);
    assert!(
        col.open_case(
            &manager(),
            OpenCaseRequest {
                unit_id: "d-14".into(),
                debtor_type: None,
                due_ids: vec![],
                note: None
            }
        )
        .await
        .is_err(),
        "already in a case"
    );
    let id = case.case.id;
    col.advance(
        &manager(),
        id,
        AdvanceCaseRequest {
            to_status: "NOTICE_SENT".into(),
            note: None,
            occurred_on: None,
            lawyer_name: None,
            lawyer_contact: None,
        },
    )
    .await
    .unwrap();
    assert!(
        col.advance(
            &manager(),
            id,
            AdvanceCaseRequest {
                to_status: "REMINDED".into(),
                note: None,
                occurred_on: None,
                lawyer_name: None,
                lawyer_contact: None
            }
        )
        .await
        .is_err(),
        "cases move forward"
    );
    assert!(
        col.advance(
            &manager(),
            id,
            AdvanceCaseRequest {
                to_status: "LAWYER_ASSIGNED".into(),
                note: None,
                occurred_on: None,
                lawyer_name: None,
                lawyer_contact: None
            }
        )
        .await
        .is_err(),
        "a lawyer is named"
    );
    col.advance(
        &manager(),
        id,
        AdvanceCaseRequest {
            to_status: "LAWYER_ASSIGNED".into(),
            note: None,
            occurred_on: None,
            lawyer_name: Some("Av. Deniz Ak".into()),
            lawyer_contact: Some("deniz@hukuk.example".into()),
        },
    )
    .await
    .unwrap();
    assert!(matches!(
        col.advance(
            &manager(),
            id,
            AdvanceCaseRequest {
                to_status: "ICRA_FILED".into(),
                note: None,
                occurred_on: None,
                lawyer_name: None,
                lawyer_contact: None
            }
        )
        .await,
        Err(FinanceError::Conflict(_))
    ));
    assert!(col.evidence_pack(SITE, id).await.is_err());
    // Give the liability its legal basis.
    let budget = approved_budget(&state).await;
    state
        .inner
        .write()
        .await
        .dues_budget_basis
        .insert("cl-1".into(), budget.id.clone());
    let filed = col
        .advance(
            &manager(),
            id,
            AdvanceCaseRequest {
                to_status: "ICRA_FILED".into(),
                note: None,
                occurred_on: None,
                lawyer_name: None,
                lawyer_contact: None,
            },
        )
        .await
        .unwrap();
    assert!(filed.evidence_ready);
    let pack = col.evidence_pack(SITE, id).await.unwrap();
    assert!(pack.items[0].legal_basis.contains("KD-2026/1"));
    assert!(pack.items[0].penalty_accrued > Decimal::ZERO);
    assert!(
        render_text_document(&CollectionsService::evidence_document(&pack))
            .unwrap()
            .starts_with(b"%PDF")
    );
    let grant = col.grant_lawyer_access(&manager(), id).await.unwrap();
    assert!(col.pack_by_token("wrong").await.is_err());
    assert_eq!(col.pack_by_token(&grant.token).await.unwrap().case_id, id);
    let stored = state.inner.read().await.finance.cases[0]
        .lawyer_token_digest
        .clone()
        .unwrap();
    assert_ne!(stored, grant.token, "only the digest is stored");
    assert!(KvkkService::new(&state)
        .access_log(&manager(), 10)
        .await
        .iter()
        .any(|e| e.resource == "EVIDENCE_PACK"));
}

#[tokio::test]
// covers: SC-11-08-02
async fn when_an_owner_was_enforced_three_times_in_two_years_then_the_kmk25_flag_is_raised() {
    let state = fixture().await;
    let budget = approved_budget(&state).await;
    let col = CollectionsService::new(&state);
    let mut last = None;
    for i in 0..3 {
        let id = format!("k25-{}", i);
        push_due(
            &state,
            liability(
                &id,
                "d-14",
                &format!("Dönem {}", i),
                "1000.00",
                days_ago(60),
                DebtorType::Owner,
                ExpenseType::OperationalDues,
            ),
        )
        .await;
        state
            .inner
            .write()
            .await
            .dues_budget_basis
            .insert(id.clone(), budget.id.clone());
        let case = col
            .open_case(
                &manager(),
                OpenCaseRequest {
                    unit_id: "d-14".into(),
                    debtor_type: None,
                    due_ids: vec![id],
                    note: None,
                },
            )
            .await
            .unwrap();
        let v = col
            .advance(
                &manager(),
                case.case.id,
                AdvanceCaseRequest {
                    to_status: "ICRA_FILED".into(),
                    note: None,
                    occurred_on: None,
                    lawyer_name: None,
                    lawyer_contact: None,
                },
            )
            .await
            .unwrap();
        last = Some(v);
    }
    let last = last.unwrap();
    assert_eq!(last.kmk25_enforcements_in_two_years, 3);
    assert!(last.kmk25_threshold_reached);
}

// ---------------------------------------------------------------------------
// R9: bank matching
// ---------------------------------------------------------------------------

#[tokio::test]
// covers: SC-11-09-01
async fn when_a_transfer_bypasses_the_virtual_iban_then_phone_and_block_unit_hints_rank_the_units()
{
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "bm-1",
            "d-15",
            "Ekim",
            "1400.00",
            days_ago(3),
            DebtorType::Tenant,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let svc = BankMatchingService::new(&state);
    let out = svc
        .suggest(
            SITE,
            MatchRequest {
                transfers: vec![
                    TransferToMatch {
                        reference: Some("T1".into()),
                        amount: d("1400.00"),
                        description: "AIDAT 0542 333 44 55".into(),
                        sender_name: None,
                    },
                    TransferToMatch {
                        reference: Some("T2".into()),
                        amount: d("100.00"),
                        description: "A BLOK D:14 EKIM".into(),
                        sender_name: Some("Ahmet Yılmaz".into()),
                    },
                ],
            },
        )
        .await
        .unwrap();
    assert_eq!(out[0].candidates[0].unit_id, "d-15");
    assert_eq!(
        out[0].candidates[0].confidence, 95,
        "phone 85 + exact open amount 10"
    );
    assert_eq!(out[1].candidates[0].unit_id, "d-14");
    assert!(out[1].candidates[0]
        .reasons
        .iter()
        .any(|r| r == "blok/daire"));
}

#[tokio::test]
// covers: SC-11-09-02
async fn when_the_daily_reconciliation_runs_then_differences_and_unmatched_lines_are_stored() {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "br-1",
            "d-14",
            "Ekim",
            "1000.00",
            days_ago(3),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let receipt = PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.into()),
            unit_id: "d-14".into(),
            amount: d("1000.00"),
            payer_name: "Ahmet Yılmaz".into(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            ..Default::default()
        })
        .await
        .unwrap();
    let svc = BankMatchingService::new(&state);
    let run = svc
        .daily_reconciliation(
            &manager(),
            DailyReconciliationRequest {
                business_date: today(),
                bank_closing_balance: Some(d("51050.00")),
                site_bank_account_id: None,
                balance_only: false,
                lines: vec![
                    BankLine {
                        reference: Some(receipt.receipt_number.clone()),
                        amount: d("1000.00"),
                        description: None,
                    },
                    BankLine {
                        reference: None,
                        amount: d("50.00"),
                        description: Some("faiz".into()),
                    },
                ],
            },
        )
        .await
        .unwrap();
    assert_eq!(run.difference, d("50.00"));
    assert_eq!(run.details["matched"], 1);
    assert_eq!(
        run.details["unmatched_bank_lines"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
    let feed = svc
        .create_feed(
            &manager(),
            CreateBankFeedRequest {
                provider: "SANDBOX".into(),
                account_iban: iban(),
                credential_ref: Some("vault:site-1/bank".into()),
            },
        )
        .await
        .unwrap();
    assert!(svc
        .create_feed(
            &manager(),
            CreateBankFeedRequest {
                provider: "SANDBOX".into(),
                account_iban: iban(),
                credential_ref: Some("my secret password".into())
            }
        )
        .await
        .is_err());
    let (synced, fetched) = svc.sync_feed(&manager(), feed.id).await.unwrap();
    assert_eq!(fetched, 0);
    assert!(synced.last_synced_at.is_some());
}

// ---------------------------------------------------------------------------
// R10: plans, waivers, write-offs
// ---------------------------------------------------------------------------

#[tokio::test]
// covers: SC-11-10-01
async fn when_a_waiver_is_approved_by_a_second_person_then_what_is_owed_drops_and_the_ledger_still_balances(
) {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "wv-1",
            "d-14",
            "Temmuz",
            "1000.00",
            days_ago(90),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    {
        let mut inner = state.inner.write().await;
        let due = inner.dues.iter_mut().find(|d| d.id == "wv-1").unwrap();
        due.delay_penalty = d("150.00");
        due.total_amount = d("1150.00");
    }
    let plans = PlanService::new(&state);
    assert!(plans
        .request_adjustment(
            &manager(),
            RequestAdjustmentRequest {
                due_id: "wv-1".into(),
                kind: "PENALTY_WAIVER".into(),
                amount: Some(d("200.00")),
                reason: "Hastalık nedeniyle".into()
            },
            "MANUAL"
        )
        .await
        .is_err());
    let adj = plans
        .request_adjustment(
            &manager(),
            RequestAdjustmentRequest {
                due_id: "wv-1".into(),
                kind: "PENALTY_WAIVER".into(),
                amount: None,
                reason: "Hastalık nedeniyle".into(),
            },
            "MANUAL",
        )
        .await
        .unwrap();
    assert_eq!(adj.amount, d("150.00"));
    assert!(matches!(
        plans
            .decide_adjustment(
                &manager(),
                adj.id,
                DecideRequest {
                    approve: true,
                    note: None
                }
            )
            .await,
        Err(FinanceError::Forbidden(_))
    ));
    let approved = plans
        .decide_adjustment(
            &manager2(),
            adj.id,
            DecideRequest {
                approve: true,
                note: None,
            },
        )
        .await
        .unwrap();
    assert_eq!(approved.penalty_before, Some(d("150.00")));
    let due = due_of(&state, "wv-1").await;
    assert_eq!(due.delay_penalty, Decimal::ZERO);
    assert_eq!(due.total_amount, d("1000.00"));
    let write_off = plans
        .request_adjustment(
            &manager(),
            RequestAdjustmentRequest {
                due_id: "wv-1".into(),
                kind: "PRINCIPAL_WRITE_OFF".into(),
                amount: None,
                reason: "Zamanaşımı riski, tahsil edilemez".into(),
            },
            "MANUAL",
        )
        .await
        .unwrap();
    plans
        .decide_adjustment(
            &auditor(),
            write_off.id,
            DecideRequest {
                approve: true,
                note: Some("Denetçi onayı".into()),
            },
        )
        .await
        .unwrap();
    assert_eq!(due_of(&state, "wv-1").await.status, DebtStatus::Paid);
    let tb = AccountingService::new(&state)
        .trial_balance(SITE, None, None)
        .await;
    assert!(tb.balanced);
    assert_eq!(
        tb.rows
            .iter()
            .find(|r| r.account_code == "120")
            .unwrap()
            .balance,
        Decimal::ZERO
    );
    assert_eq!(
        tb.rows
            .iter()
            .find(|r| r.account_code == "689")
            .unwrap()
            .balance,
        d("1000.00")
    );
}

#[tokio::test]
// covers: SC-11-10-31
async fn a_pending_plan_flags_the_debt_when_the_underlying_liability_changes() {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "pl-chg",
            "d-14",
            "Mayıs",
            "600.00",
            days_ago(60),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let plans = PlanService::new(&state);
    let created = plans
        .create_plan(
            &manager(),
            CreatePaymentPlanRequest {
                unit_id: "d-14".into(),
                debtor_type: None,
                due_ids: vec![],
                installment_count: 3,
                first_due_date: today(),
                grace_days: Some(5),
                waive_penalty_on_completion: false,
                note: None,
            },
        )
        .await
        .unwrap();
    assert_eq!(created.current_debt, None);

    {
        let mut inner = state.inner.write().await;
        let due = inner
            .dues
            .iter_mut()
            .find(|due| due.id == "pl-chg")
            .unwrap();
        due.principal_amount = d("500.00");
        due.total_amount = d("500.00");
    }
    let views = plans.plans_for(&manager(), Some("d-14")).await;
    let view = views
        .iter()
        .find(|view| view.plan.id == created.plan.id)
        .unwrap();
    assert_eq!(view.current_debt, Some(d("500.00")));
}

#[tokio::test]
// covers: SC-11-10-02
// covers: SC-11-10-91
async fn when_a_plan_is_kept_it_completes_and_waives_the_penalty_and_when_late_it_breaks() {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "pl-1",
            "d-14",
            "Mayıs",
            "600.00",
            days_ago(120),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    push_due(
        &state,
        liability(
            "pl-2",
            "d-14",
            "Haziran",
            "300.00",
            days_ago(90),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let plans = PlanService::new(&state);
    let approvers = plans.eligible_approvers(&manager()).await;
    assert!(
        !approvers.iter().any(|a| a.id == "usr-site-manager-1"),
        "caller must not appear as an eligible approver"
    );
    assert!(
        approvers.iter().any(|a| a.id == "usr-site-manager-2"),
        "second site manager must appear as an eligible approver"
    );
    let req = || CreatePaymentPlanRequest {
        unit_id: "d-14".into(),
        debtor_type: None,
        due_ids: vec![],
        installment_count: 3,
        first_due_date: today(),
        grace_days: Some(5),
        waive_penalty_on_completion: true,
        note: None,
    };
    let plan = plans.create_plan(&manager(), req()).await.unwrap();
    // #1853: nothing is in force until a second person decides.
    assert_eq!(plan.plan.status, "PENDING");
    assert_eq!(plan.plan.approved_by, None);
    assert!(matches!(
        plans.create_plan(&manager(), req()).await,
        Err(FinanceError::Conflict(_))
    ));
    let approve = || DecideRequest {
        approve: true,
        note: None,
    };
    assert!(matches!(
        plans
            .decide_plan(&manager(), plan.plan.id, approve(), true)
            .await,
        Err(FinanceError::Forbidden(_))
    ));
    assert!(matches!(
        plans
            .decide_plan(&auditor(), plan.plan.id, approve(), false)
            .await,
        Err(FinanceError::StepUp(_))
    ));
    let active = plans
        .decide_plan(&auditor(), plan.plan.id, approve(), true)
        .await
        .unwrap();
    assert_eq!(active.status, "ACTIVE");
    assert!(active.approved_by.is_some());
    assert_eq!(
        plan.installments.iter().map(|i| i.amount).sum::<Decimal>(),
        d("900.00")
    );
    assert!(
        DunningService::new(&state)
            .run(SITE, None)
            .await
            .unwrap()
            .paused
            == 2,
        "plan items are paused"
    );
    // Late: nothing paid 40 days after the first instalment.
    let broken = plans
        .run(SITE, Some(today() + Days::new(40)))
        .await
        .unwrap();
    assert_eq!(broken.broken, vec![plan.plan.id]);

    // A second plan that is paid in full completes and waives the accrued penalty.
    {
        let mut inner = state.inner.write().await;
        let due = inner.dues.iter_mut().find(|d| d.id == "pl-1").unwrap();
        due.delay_penalty = d("40.00");
        due.total_amount = d("640.00");
    }
    let second = plans.create_plan(&manager(), req()).await.unwrap();
    plans
        .decide_plan(
            &auditor(),
            second.plan.id,
            DecideRequest {
                approve: true,
                note: None,
            },
            true,
        )
        .await
        .unwrap();
    PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.into()),
            unit_id: "d-14".into(),
            amount: second.plan.total_amount,
            payer_name: "Ahmet Yılmaz".into(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::BankTransfer,
            ..Default::default()
        })
        .await
        .unwrap();
    let done = plans.run(SITE, None).await.unwrap();
    assert_eq!(done.completed, vec![second.plan.id]);
}

#[tokio::test]
async fn eligible_approvers_uses_site_role_and_excludes_other_sites() {
    let state = fixture().await;
    let site_b = "site-2";
    {
        let mut inner = state.inner.write().await;
        // Clone site A metadata to create site B.
        let mut b = inner.sites.iter().find(|s| s.id == SITE).unwrap().clone();
        b.id = site_b.into();
        b.name = "Site B".into();
        inner.sites.push(b);

        // Manager calling from site B.
        inner.users.push(User {
            id: "usr-site-b-mgr".into(),
            site_id: site_b.into(),
            full_name: "Site B Manager".into(),
            email: "mgr-b@test.local".into(),
            phone: String::new(),
            password_hash: None,
            role: Role::SiteManager,
            must_change_password: false,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::from_timestamp(1_767_225_600, 0).expect("fixed ts"),
            person_id: None,
        });

        // HomeOwner at site A who holds Role::Auditor at site B via user_site_roles.
        inner.users.push(User {
            id: "usr-owner-a-auditor-b".into(),
            site_id: SITE.into(),
            full_name: "Owner A Auditor B".into(),
            email: "oaab@test.local".into(),
            phone: String::new(),
            password_hash: None,
            role: Role::HomeOwner,
            must_change_password: false,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::from_timestamp(1_767_225_600, 0).expect("fixed ts"),
            person_id: None,
        });
        inner.user_site_roles.push(UserSiteRoleRecord {
            user_id: "usr-owner-a-auditor-b".into(),
            site_id: site_b.into(),
            role: Role::Auditor,
        });
    }

    let caller_b = Caller {
        site_id: site_b.into(),
        ..caller("usr-site-b-mgr", Role::SiteManager)
    };
    let approvers = PlanService::new(&state).eligible_approvers(&caller_b).await;

    let cross_site = approvers
        .iter()
        .find(|a| a.id == "usr-owner-a-auditor-b")
        .expect("owner at A with AUDITOR role at B must be eligible at B");
    assert_eq!(cross_site.role, Role::Auditor);

    assert!(
        !approvers.iter().any(|a| a.id == "usr-site-manager-1"),
        "site A manager must not be eligible at site B"
    );
    assert!(
        !approvers.iter().any(|a| a.id == "usr-site-manager-2"),
        "second site A manager must not be eligible at site B"
    );
    assert!(
        !approvers.iter().any(|a| a.id == "usr-site-b-mgr"),
        "caller must not be eligible as their own approver"
    );
}

// ---------------------------------------------------------------------------
// R11: heat-share
// ---------------------------------------------------------------------------

#[tokio::test]
// covers: SC-11-11-01
// covers: SC-11-11-90
// covers: SC-11-11-11
async fn when_a_heating_period_is_approved_then_shares_add_up_and_the_occupant_is_billed() {
    assert!(!sitepulse_backend::services::heat_share_service::HEAT_NOTE.contains("(verify)"));
    let state = fixture().await;
    let heat = HeatShareService::new(&state);
    let period = heat
        .create_period(
            &manager(),
            CreateHeatPeriodRequest {
                label: "Ocak isinma".into(),
                period_start: days_ago(40),
                period_end: days_ago(10),
                total_cost: d("10000.00"),
                consumption_share_percent: None,
                allocation_key: Some("LAND_SHARE".into()),
                due_date: today() + Days::new(15),
            },
        )
        .await
        .unwrap();
    let id = period.period.id;
    heat.record_readings(
        &manager(),
        id,
        RecordReadingsRequest {
            readings: vec![MeterReadingInput {
                unit_id: "d-14".into(),
                area_weight: Some(100),
                previous_reading: d("10"),
                current_reading: d("40"),
            }],
        },
    )
    .await
    .unwrap();
    assert!(
        matches!(
            heat.approve(&manager(), id).await,
            Err(FinanceError::Conflict(_))
        ),
        "a reading is missing"
    );
    let partial = heat.period(&manager().site_id, id).await.unwrap();
    let unread = partial.shares.iter().find(|s| s.unit_id == "d-15").unwrap();
    assert!(unread.reading_missing);
    assert_eq!(unread.consumption_amount, Decimal::ZERO);
    assert!(
        unread.fixed_amount > Decimal::ZERO,
        "the unread flat shows its fixed share"
    );
    let view = heat
        .record_readings(
            &manager(),
            id,
            RecordReadingsRequest {
                readings: vec![MeterReadingInput {
                    unit_id: "d-15".into(),
                    area_weight: Some(100),
                    previous_reading: d("5"),
                    current_reading: d("15"),
                }],
            },
        )
        .await
        .unwrap();
    assert_eq!(
        view.shares.iter().map(|s| s.total_amount).sum::<Decimal>(),
        d("10000.00")
    );
    let approved = heat.approve(&manager(), id).await.unwrap();
    let a15 = approved
        .shares
        .iter()
        .find(|s| s.unit_id == "d-15")
        .unwrap();
    assert_eq!(a15.consumption_amount, d("1750.00"));
    assert_eq!(a15.fixed_amount, d("1500.00"));
    let due = due_of(&state, a15.due_id.as_deref().unwrap()).await;
    assert_eq!(
        due.debtor_type,
        DebtorType::Tenant,
        "the occupant pays heating"
    );
    assert_eq!(due.principal_amount, d("3250.00"));
    assert_eq!(due.period, "Ocak isinma");
    assert!(heat
        .record_readings(&manager(), id, RecordReadingsRequest { readings: vec![] })
        .await
        .is_err());
}

#[tokio::test]
// covers: SC-11-11-04
async fn when_units_lack_floor_area_then_the_m2_split_names_them_and_otherwise_sums_exactly() {
    let state = fixture().await;
    let heat = HeatShareService::new(&state);
    let request = || PreviewHeatPeriodRequest {
        total_cost: d("100.01"),
        consumption_share_percent: None,
        allocation_key: None,
    };
    let units = heat.unit_areas(&manager().site_id).await.unwrap();
    assert!(units.len() > 1);
    let refused = heat.preview_period(&manager(), request()).await;
    assert!(matches!(&refused, Err(FinanceError::Conflict(m)) if m.contains(&units[0].unit_label)));
    for unit in &units {
        heat.set_unit_area(
            &manager(),
            SetUnitFloorAreaRequest {
                unit_id: unit.unit_id.clone(),
                floor_area_m2: d("87.50"),
            },
        )
        .await
        .unwrap();
    }
    let preview = heat.preview_period(&manager(), request()).await.unwrap();
    assert_eq!(preview.total_amount, d("100.01"));
    assert_eq!(
        preview
            .shares
            .iter()
            .map(|s| s.total_amount)
            .sum::<Decimal>(),
        d("100.01")
    );
}

// ---------------------------------------------------------------------------
// R12: assembly and decisions book
// ---------------------------------------------------------------------------

#[tokio::test]
// covers: SC-11-12-01
async fn when_the_assembly_accepts_a_budget_item_then_a_numbered_decision_approves_the_budget() {
    let state = fixture().await;
    let draft = OperatingBudgetService::new(state.clone())
        .create_draft(
            SITE,
            CreateOperatingBudgetRequest {
                fiscal_year: 2034,
                lines: vec![BudgetLineInput {
                    category: "CLEANING".into(),
                    description: None,
                    annual_amount: d("12000.00"),
                    allocation_key: None,
                    unit_weights: vec![],
                }],
                ..Default::default()
            },
            "a",
        )
        .await
        .unwrap();
    let asm = AssemblyService::new(&state);
    let meeting = asm
        .create_meeting(
            &manager(),
            CreateMeetingRequest {
                kind: None,
                call_number: None,
                scheduled_at: Utc::now() - chrono::Duration::days(1),
                location: "Site toplantı salonu".into(),
                agenda: vec![AgendaItemInput {
                    title: "2034 işletme projesi".into(),
                    description: None,
                    rule: Some("SIMPLE".into()),
                    linked_budget_id: Some(draft.id.clone()),
                }],
            },
        )
        .await
        .unwrap();
    let item = meeting.agenda[0].id;
    assert!(
        asm.cast_votes(
            &manager(),
            item,
            CastVotesRequest {
                votes: vec![VoteInput {
                    unit_id: "d-14".into(),
                    vote: "YES".into()
                }]
            }
        )
        .await
        .is_err(),
        "not held yet"
    );
    let held = asm
        .record_attendance(
            &manager(),
            meeting.meeting.id,
            RecordAttendanceRequest {
                attendance: vec![
                    AttendanceInput {
                        unit_id: "d-14".into(),
                        attendee_name: "Ahmet Yılmaz".into(),
                        is_proxy: false,
                    },
                    AttendanceInput {
                        unit_id: "d-15".into(),
                        attendee_name: "Vekil".into(),
                        is_proxy: true,
                    },
                ],
                held_on: None,
            },
        )
        .await
        .unwrap();
    assert!(held.quorum.has_quorum);
    asm.cast_votes(
        &manager(),
        item,
        CastVotesRequest {
            votes: vec![
                VoteInput {
                    unit_id: "d-14".into(),
                    vote: "YES".into(),
                },
                VoteInput {
                    unit_id: "d-15".into(),
                    vote: "kabul".into(),
                },
            ],
        },
    )
    .await
    .unwrap();
    let decision = asm
        .close_item(
            &manager(),
            item,
            CloseAgendaItemRequest {
                decision_text: "İşletme projesi oybirliği ile kabul edildi.".into(),
                attachment_ref: None,
            },
        )
        .await
        .unwrap();
    assert_eq!(decision.outcome, "ACCEPTED");
    assert_eq!(decision.decision_number, 1);
    assert_eq!(decision.yes_land_share, 36);
    let budget = state
        .inner
        .read()
        .await
        .operating_budgets
        .iter()
        .find(|b| b.id == draft.id)
        .cloned()
        .unwrap();
    assert_eq!(budget.status, BUDGET_APPROVED);
    assert!(budget
        .assembly_decision_ref
        .unwrap()
        .starts_with("Karar No 1"));
    assert_eq!(
        state
            .inner
            .read()
            .await
            .finance
            .budget_decisions
            .get(&draft.id),
        Some(&decision.id)
    );
    let recorded = asm
        .record_decision(
            &manager(),
            RecordDecisionRequest {
                decided_on: today(),
                title: "Kapı değişimi".into(),
                text: "Bina giriş kapısı değiştirilecek".into(),
                outcome: None,
                linked_budget_id: None,
                attachment_ref: None,
            },
        )
        .await
        .unwrap();
    assert_eq!(recorded.decision_number, 2);
}

// ---------------------------------------------------------------------------
// R13: portfolio
// ---------------------------------------------------------------------------

#[tokio::test]
async fn when_a_company_is_edited_unbound_and_deleted_then_invoiced_ones_are_kept() {
    let state = fixture().await;
    let p = PortfolioService::new(&state);
    let request = |name: &str| CreateCompanyRequest {
        name: name.into(),
        tax_id: "0010180009".into(),
        tax_office: "Kadıköy".into(),
        address: None,
    };
    let company = p.create_company(request("Eski Ad")).await.unwrap();
    let renamed = p
        .update_company(company.id, request("Yeni Ad"))
        .await
        .unwrap();
    assert_eq!(renamed.name, "Yeni Ad");
    p.attach_site(
        company.id,
        AttachSiteRequest {
            site_id: SITE.into(),
            monthly_fee: d("10.00"),
            vat_rate: None,
        },
    )
    .await
    .unwrap();
    let change = |fee: &str| UpdateCompanySiteRequest {
        monthly_fee: d(fee),
        vat_rate: None,
    };
    assert!(matches!(
        p.update_site(company.id, SITE, change("-1.00")).await,
        Err(FinanceError::Invalid(_))
    ));
    let link = p
        .update_site(company.id, SITE, change("25.50"))
        .await
        .unwrap();
    assert_eq!(link.monthly_fee, d("25.50"));
    p.detach_site(company.id, SITE).await.unwrap();
    assert!(matches!(
        p.detach_site(company.id, SITE).await,
        Err(FinanceError::NotFound(_))
    ));
    p.delete_company(company.id).await.unwrap();
    assert!(p.companies().await.is_empty());
}

#[tokio::test]
async fn when_company_options_are_listed_then_only_usable_accounts_appear_up_to_the_cap() {
    let state = fixture().await;
    {
        let mut inner = state.inner.write().await;
        let base = inner
            .users
            .iter()
            .find(|u| u.id == "usr-site-manager-1")
            .cloned()
            .unwrap();
        let mut orphan = base.clone();
        orphan.id = "usr-gone".into();
        orphan.site_id = "site-gone".into();
        let mut shadow = base.clone();
        shadow.id = "person-999".into();
        inner.users.extend([orphan, shadow]);
        for n in 0..MAX_COMPANY_OPTION_USERS {
            let mut extra = base.clone();
            extra.id = format!("usr-extra-{n}");
            inner.users.push(extra);
        }
    }
    let users = PortfolioService::new(&state).options().await.unwrap().users;
    assert_eq!(
        i64::try_from(users.len()).unwrap(),
        MAX_COMPANY_OPTION_USERS
    );
    assert!(users
        .iter()
        .all(|u| u.id != "usr-gone" && u.id != "person-999"));
}

#[tokio::test]
// covers: SC-11-13-01
async fn when_a_management_company_invoices_its_sites_then_each_period_is_invoiced_once_and_only_members_see_the_portfolio(
) {
    let state = fixture().await;
    let p = PortfolioService::new(&state);
    let company = p
        .create_company(CreateCompanyRequest {
            name: "Begonya Yönetim Ltd.".into(),
            tax_id: "0010180009".into(),
            tax_office: "Kadıköy".into(),
            address: None,
        })
        .await
        .unwrap();
    p.attach_site(
        company.id,
        AttachSiteRequest {
            site_id: SITE.into(),
            monthly_fee: d("5000.00"),
            vat_rate: None,
        },
    )
    .await
    .unwrap();
    assert!(p
        .attach_site(
            company.id,
            AttachSiteRequest {
                site_id: SITE.into(),
                monthly_fee: d("1.00"),
                vat_rate: None
            }
        )
        .await
        .is_err());
    p.add_member(
        company.id,
        AddMemberRequest {
            user_ref: "usr-site-manager-1".into(),
        },
    )
    .await
    .unwrap();
    let summary = p.summary(&manager(), company.id).await.unwrap();
    assert_eq!(summary.sites.len(), 1);
    assert_eq!(summary.total_monthly_fees, d("5000.00"));
    assert!(matches!(
        p.summary(&owner(), company.id).await,
        Err(FinanceError::Forbidden(_))
    ));
    let previewed = p
        .issue_invoices(
            company.id,
            IssueFeeInvoicesRequest {
                preview: true,
                period: "2027-01".into(),
            },
        )
        .await
        .unwrap();
    assert_eq!(previewed.len(), 1);
    assert_eq!(previewed[0].total_amount, d("6000.00"));
    assert_eq!(previewed[0].status, "PREVIEW");
    assert!(p.invoices(company.id).await.is_empty());
    let invoices = p
        .issue_invoices(
            company.id,
            IssueFeeInvoicesRequest {
                preview: false,
                period: "2027-01".into(),
            },
        )
        .await
        .unwrap();
    assert_eq!(invoices.len(), 1);
    assert_eq!(invoices[0].vat_amount, d("1000.00"));
    assert_eq!(invoices[0].document_type, "E_ARSIV");
    assert_eq!(invoices[0].integrator_uuid.len(), 36);
    assert!(p
        .issue_invoices(
            company.id,
            IssueFeeInvoicesRequest {
                preview: false,
                period: "2027-01".into()
            }
        )
        .await
        .unwrap()
        .is_empty());
    assert!(p
        .issue_invoices(
            company.id,
            IssueFeeInvoicesRequest {
                preview: false,
                period: "2027-13".into()
            }
        )
        .await
        .is_err());
}

// ---------------------------------------------------------------------------
// R14: analytics
// ---------------------------------------------------------------------------

#[tokio::test]
// covers: SC-11-14-01
async fn when_analytics_are_computed_then_rates_channels_forecast_and_risky_units_are_reported() {
    let state = fixture().await;
    approved_budget(&state).await;
    push_due(
        &state,
        liability(
            "an-1",
            "d-14",
            "Önceki",
            "1800.00",
            days_ago(95),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    push_due(
        &state,
        liability(
            "an-2",
            "d-15",
            "Bu ay",
            "1400.00",
            today(),
            DebtorType::Tenant,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.into()),
            unit_id: "d-15".into(),
            amount: d("1400.00"),
            payer_name: "Zeynep Kaya".into(),
            payer_role: DebtorType::Tenant,
            payment_channel: PaymentChannel::VirtualIban,
            ..Default::default()
        })
        .await
        .unwrap();
    let a = AnalyticsService::new(&state)
        .collections(SITE, Some(6), None)
        .await
        .expect("compute in-memory collection analytics");
    let this_month = a.months.last().unwrap();
    assert_eq!(this_month.on_time_rate, Some(d("100.00")));
    assert_eq!(a.zero_touch_share_percent, Some(d("100.00")));
    assert_eq!(a.cash_flow_forecast.len(), 6);
    assert_eq!(a.at_risk_units[0].unit_id, "d-14");
}

// ---------------------------------------------------------------------------
// Tenant isolation and the daily job
// ---------------------------------------------------------------------------

#[tokio::test]
async fn when_another_site_acts_then_it_never_sees_or_changes_this_sites_records() {
    let state = fixture().await;
    let v = vendor(&state).await;
    let acc = AccountingService::new(&state);
    let e = acc
        .create_expense(&manager(), expense(v.id, "F-iso", "100.00", "OTHER"))
        .await
        .unwrap();
    let other = Caller {
        site_id: "site-2".into(),
        ..manager2()
    };
    assert!(acc.expenses(&other).await.is_empty());
    assert!(matches!(
        acc.approve_expense(&other, e.invoice.id).await,
        Err(FinanceError::NotFound(_))
    ));
    assert!(acc.vendors("site-2").await.is_empty());
    push_due(
        &state,
        liability(
            "iso-1",
            "d-14",
            "Ekim",
            "100.00",
            days_ago(40),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    assert!(CollectionsService::new(&state)
        .open_case(
            &other,
            OpenCaseRequest {
                unit_id: "d-14".into(),
                debtor_type: None,
                due_ids: vec![],
                note: None
            }
        )
        .await
        .is_err());
    assert_eq!(
        DunningService::new(&state)
            .run("site-2", None)
            .await
            .unwrap()
            .examined,
        0
    );
    assert!(KvkkService::new(&state)
        .debtor_export(&other)
        .await
        .unwrap()
        .rows
        .is_empty());
}

#[tokio::test]
async fn when_the_daily_collections_job_runs_then_every_step_completes_without_error() {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "job-1",
            "d-14",
            "Ekim",
            "1800.00",
            days_ago(4),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let (_, _, dunning, _) = sitepulse_backend::scheduler::run_daily_collections(&state).await;
    assert_eq!(dunning, 1);
    let (_, _, again, _) = sitepulse_backend::scheduler::run_daily_collections(&state).await;
    assert_eq!(again, 0);
}

#[test]
fn when_a_run_is_just_after_local_midnight_then_the_site_day_is_the_new_local_day() {
    use chrono::{NaiveDate, TimeZone, Utc};
    use std::collections::HashMap;
    // 21:30 UTC on 16 Nov is 00:30 on 17 Nov in Istanbul (UTC+3) but still 16 Nov in UTC.
    let now = Utc.with_ymd_and_hms(2026, 11, 16, 21, 30, 0).unwrap();
    let sites = vec![
        ("istanbul".to_string(), "Europe/Istanbul".to_string()),
        ("utc".to_string(), "UTC".to_string()),
    ];
    let mut last_run: HashMap<String, NaiveDate> = HashMap::new();
    let due = sitepulse_backend::scheduler::sites_due_today(&sites, now, &last_run);
    let day = |id: &str| due.iter().find(|(s, _)| s == id).map(|(_, d)| *d);
    assert_eq!(day("istanbul"), NaiveDate::from_ymd_opt(2026, 11, 17));
    assert_eq!(day("utc"), NaiveDate::from_ymd_opt(2026, 11, 16));

    // Once each site ran for its day, none is due again at the same instant.
    last_run.insert(
        "istanbul".into(),
        NaiveDate::from_ymd_opt(2026, 11, 17).unwrap(),
    );
    last_run.insert("utc".into(), NaiveDate::from_ymd_opt(2026, 11, 16).unwrap());
    assert!(sitepulse_backend::scheduler::sites_due_today(&sites, now, &last_run).is_empty());
    // Three hours later UTC rolls over, Istanbul does not.
    let later = now + chrono::Duration::hours(3);
    let due = sitepulse_backend::scheduler::sites_due_today(&sites, later, &last_run);
    assert_eq!(due.len(), 1);
    assert_eq!(due[0].0, "utc");
}

#[tokio::test]
async fn when_match_batch_exceeds_limit_then_suggest_rejects_it() {
    let state = fixture().await;
    let svc = BankMatchingService::new(&state);
    let transfers = (0
        ..=sitepulse_backend::services::bank_matching_service::MAX_MATCH_TRANSFERS_BATCH)
        .map(|i| TransferToMatch {
            reference: Some(format!("T{i}")),
            amount: d("100.00"),
            description: "AIDAT".into(),
            sender_name: None,
        })
        .collect();
    let err = svc
        .suggest(SITE, MatchRequest { transfers })
        .await
        .unwrap_err();
    assert!(matches!(err, FinanceError::Invalid(_)), "got: {err:?}");
}

#[tokio::test]
async fn when_provider_webhook_v2_signature_is_invalid_then_body_is_not_parsed_or_applied() {
    let state = fixture().await;
    let resp = sitepulse_backend::handlers::provider_webhook_v2(
        axum::extract::State(state),
        axum::http::HeaderMap::new(),
        axum::body::Bytes::from_static(b"not-valid-json"),
    )
    .await;
    let (status, _) = resp.unwrap_err();
    assert_eq!(status, axum::http::StatusCode::UNAUTHORIZED);
}

fn paid(mut due: DuesLiability) -> DuesLiability {
    due.status = DebtStatus::Paid;
    due.paid_principal = due.principal_amount;
    due.total_amount = Decimal::ZERO;
    due
}

async fn workspace(state: &AppState, filter: WorkspaceFilter) -> CollectionsWorkspace {
    CollectionsWorkspaceService::new(state)
        .workspace(SITE, filter)
        .await
        .unwrap()
}

fn oper(id: &str, unit: &str, period: &str, amount: &str, due: NaiveDate) -> DuesLiability {
    liability(
        id,
        unit,
        period,
        amount,
        due,
        DebtorType::Owner,
        ExpenseType::OperationalDues,
    )
}

#[tokio::test]
// covers: SC-11-15-01
async fn when_the_workspace_is_opened_then_debtors_show_periods_bucket_and_filter() {
    let state = fixture().await;
    push_due(
        &state,
        oper("ws-1", "d-14", "Ekim", "1800.00", days_ago(45)),
    )
    .await;
    push_due(
        &state,
        oper("ws-2", "d-14", "Kasım", "1800.00", days_ago(12)),
    )
    .await;
    push_due(&state, oper("ws-3", "d-15", "Kasım", "900.00", days_ago(5))).await;
    push_due(
        &state,
        paid(oper("ws-4", "d-15", "Ekim", "900.00", days_ago(40))),
    )
    .await;
    let all = workspace(&state, WorkspaceFilter::default()).await;
    assert_eq!(all.rows.len(), 2);
    let first = &all.rows[0];
    assert_eq!(first.unit_id, "d-14", "the largest debt comes first");
    assert_eq!(first.bucket, "31_60");
    assert!(!first.block_label.is_empty());
    assert_eq!(first.oldest_days_overdue, 45);
    let periods: Vec<&str> = first.periods.iter().map(|p| p.period.as_str()).collect();
    assert_eq!(periods, ["Ekim", "Kasım"]);
    assert_eq!(first.principal_outstanding, d("3600.00"));
    assert!(first.accrued_penalty > Decimal::ZERO, "late fee accrues");
    assert_eq!(
        first.total_outstanding,
        first.principal_outstanding + first.accrued_penalty
    );
    assert_eq!(
        first.missing_legal_basis_periods,
        vec!["Ekim".to_string(), "Kasım".to_string()],
        "overdue liabilities without a legal basis are flagged before opening a case"
    );
    assert_eq!(all.rows[1].bucket, "1_30");
    assert_eq!(all.rows[1].periods.len(), 1, "a paid period is not a debt");
    assert_eq!(
        all.total_outstanding,
        all.rows
            .iter()
            .map(|r| r.total_outstanding)
            .sum::<Decimal>()
    );
    let by_bucket = workspace(
        &state,
        WorkspaceFilter {
            bucket: Some("1_30".into()),
            ..WorkspaceFilter::default()
        },
    )
    .await;
    assert_eq!(by_bucket.rows.len(), 1);
    assert_eq!(by_bucket.rows[0].unit_id, "d-15");
    let by_period = workspace(
        &state,
        WorkspaceFilter {
            period: Some("Ekim".into()),
            ..WorkspaceFilter::default()
        },
    )
    .await;
    assert_eq!(by_period.rows.len(), 1);
    assert_eq!(by_period.rows[0].unit_id, "d-14");
    let by_block = workspace(
        &state,
        WorkspaceFilter {
            block_id: Some("no-such-block".into()),
            ..WorkspaceFilter::default()
        },
    )
    .await;
    assert!(by_block.rows.is_empty());
    let unknown = CollectionsWorkspaceService::new(&state)
        .workspace(
            SITE,
            WorkspaceFilter {
                bucket: Some("ancient".into()),
                ..WorkspaceFilter::default()
            },
        )
        .await;
    assert!(matches!(unknown, Err(FinanceError::Invalid(_))));
}

#[tokio::test]
// covers: SC-11-15-01, SC-11-15-02
async fn when_a_mixed_debtor_reminder_is_sent_then_only_that_debts_total_is_sent() {
    let state = fixture().await;
    let owner_due = oper("wr-owner", "d-15", "Ekim", "1800.00", days_ago(12));
    let mut tenant_due = oper("wr-tenant", "d-15", "Kasım", "900.00", days_ago(12));
    tenant_due.debtor_type = DebtorType::Tenant;
    push_due(&state, owner_due).await;
    push_due(&state, tenant_due.clone()).await;
    let mut tenant_current = oper("wr-2", "d-15", "Kasım", "900.00", today() + Days::new(10));
    tenant_current.debtor_type = DebtorType::Tenant;
    push_due(&state, tenant_current).await;
    let service = CollectionsWorkspaceService::new(&state);
    let first = service
        .send_reminder(
            &manager(),
            SendReminderRequest {
                unit_id: "d-15".into(),
                debtor_type: "TENANT".into(),
            },
        )
        .await
        .unwrap();
    assert!(!first.already_sent, "the first request sends the reminder");
    let note = first.notification;
    assert_eq!(note.status, "SENT");
    assert_eq!(note.category, "DEBT_REMINDER");
    assert_eq!(note.unit_id.as_deref(), Some("d-15"));
    assert_eq!(note.recipient_ref, "usr-tenant-15");
    let notification_count = state.inner.read().await.finance.notifications.len();
    let repeated = service
        .send_reminder(
            &manager(),
            SendReminderRequest {
                unit_id: "d-15".into(),
                debtor_type: "TENANT".into(),
            },
        )
        .await
        .unwrap();
    assert!(
        repeated.already_sent,
        "a same-day retry says nothing new went out"
    );
    assert_eq!(
        repeated.notification.id, note.id,
        "same-day retries return the existing reminder"
    );
    assert_eq!(
        state.inner.read().await.finance.notifications.len(),
        notification_count,
        "same-day retries do not create or deliver another reminder"
    );
    let workspace = workspace(&state, WorkspaceFilter::default()).await;
    let tenant_row = workspace
        .rows
        .iter()
        .find(|row| row.unit_id == "d-15" && row.debtor_type == "TENANT")
        .unwrap();
    assert!(note
        .body
        .contains(&sitepulse_backend::services::receipt_document::format_try(
            tenant_row.overdue_outstanding
        )));
    assert_ne!(tenant_row.total_outstanding, tenant_row.overdue_outstanding);
    let owner_row = workspace
        .rows
        .iter()
        .find(|row| row.unit_id == "d-15" && row.debtor_type == "OWNER")
        .unwrap();
    assert_ne!(tenant_row.total_outstanding, owner_row.total_outstanding);
    let row = workspace
        .rows
        .iter()
        .find(|r| r.unit_id == "d-15" && r.debtor_type == "TENANT")
        .unwrap();
    assert_eq!(
        row.last_reminder_on.is_some(),
        note.status == "SENT",
        "only a delivered reminder counts as the last reminder"
    );
    let not_overdue = service
        .send_reminder(
            &manager(),
            SendReminderRequest {
                unit_id: "d-14".into(),
                debtor_type: "OWNER".into(),
            },
        )
        .await;
    assert!(matches!(not_overdue, Err(FinanceError::Invalid(_))));
}

#[tokio::test]
// covers: SC-11-15-03
async fn when_a_promise_is_recorded_then_the_newest_one_shows_and_bad_input_is_rejected() {
    let state = fixture().await;
    push_due(
        &state,
        oper("wp-owner", "d-15", "Ekim", "1800.00", days_ago(12)),
    )
    .await;
    let mut tenant_due = oper("wp-tenant", "d-15", "Kasım", "900.00", days_ago(12));
    tenant_due.debtor_type = DebtorType::Tenant;
    push_due(&state, tenant_due).await;
    let service = CollectionsWorkspaceService::new(&state);
    let promise = |unit: &str, debtor: &str, amount: &str, on: NaiveDate| RecordPromiseRequest {
        unit_id: unit.into(),
        debtor_type: debtor.into(),
        promised_amount: d(amount),
        promised_on: on,
        note: Some("Maaş yatınca".into()),
    };
    service
        .record_promise(
            &manager(),
            promise("d-15", "OWNER", "500.00", today() + Days::new(3)),
        )
        .await
        .unwrap();
    let newer = service
        .record_promise(
            &manager(),
            promise("d-15", "OWNER", "1800.00", today() + Days::new(9)),
        )
        .await
        .unwrap();
    let tenant_promise = service
        .record_promise(
            &manager(),
            promise("d-15", "TENANT", "700.00", today() + Days::new(5)),
        )
        .await
        .unwrap();
    let rows = workspace(&state, WorkspaceFilter::default()).await;
    let owner_row = rows
        .rows
        .iter()
        .find(|row| row.unit_id == "d-15" && row.debtor_type == "OWNER")
        .unwrap();
    let tenant_row = rows
        .rows
        .iter()
        .find(|row| row.unit_id == "d-15" && row.debtor_type == "TENANT")
        .unwrap();
    let owner_shown = owner_row.promise.as_ref().unwrap();
    let tenant_shown = tenant_row.promise.as_ref().unwrap();
    assert_eq!(owner_shown.id, newer.id);
    assert_eq!(owner_shown.debtor_type, "OWNER");
    assert_eq!(owner_shown.promised_amount, d("1800.00"));
    assert_eq!(tenant_shown.id, tenant_promise.id);
    assert_eq!(tenant_shown.debtor_type, "TENANT");
    assert_eq!(tenant_shown.promised_amount, d("700.00"));
    push_due(
        &state,
        oper(
            "wp-zero-open",
            "d-14",
            "Aralık",
            "0.00",
            today() + Days::new(10),
        ),
    )
    .await;
    let zero_balance_promise = service
        .record_promise(&manager(), promise("d-14", "OWNER", "100.00", today()))
        .await;
    assert!(matches!(
        zero_balance_promise,
        Err(FinanceError::Invalid(_))
    ));
    for bad in [
        promise("d-15", "OWNER", "100.00", days_ago(1)),
        promise("d-15", "OWNER", "0.00", today()),
        promise("d-15", "OWNER", "1.001", today()),
        promise("d-14", "TENANT", "100.00", today()),
    ] {
        let result = service.record_promise(&manager(), bad).await;
        assert!(
            matches!(result, Err(FinanceError::Invalid(_))),
            "{result:?}"
        );
    }
}

#[tokio::test]
// covers: SC-11-15-01
async fn when_a_tenant_has_no_linked_user_then_the_tenant_row_does_not_show_the_owner_name() {
    let state = fixture().await;
    let mut due = oper(
        "tenant-without-user",
        "d-14",
        "Kasım",
        "900.00",
        days_ago(12),
    );
    due.debtor_type = DebtorType::Tenant;
    push_due(&state, due).await;

    let rows = workspace(&state, WorkspaceFilter::default()).await;
    let tenant_row = rows
        .rows
        .iter()
        .find(|row| row.unit_id == "d-14" && row.debtor_type == "TENANT")
        .unwrap();
    assert_eq!(tenant_row.resident_name, "Kiracı");
}

#[tokio::test]
async fn when_a_historical_liable_person_is_unknown_then_the_current_owner_is_not_substituted() {
    let state = fixture().await;
    let mut due = oper(
        "unknown-former-owner",
        "d-14",
        "Kasım",
        "900.00",
        days_ago(12),
    );
    due.liable_person_id = Some(9_999_999);
    push_due(&state, due).await;

    let rows = workspace(&state, WorkspaceFilter::default()).await;
    let owner_row = rows
        .rows
        .iter()
        .find(|row| row.unit_id == "d-14" && row.debtor_type == "OWNER")
        .unwrap();
    assert_eq!(owner_row.resident_name, "Borçlu bilgisi yok");
}

// covers: SC-09-03-09
#[tokio::test]
async fn when_a_plan_is_pending_then_the_debtor_row_names_the_pending_status() {
    let state = fixture().await;
    push_due(
        &state,
        oper("wl-pending", "d-15", "Ekim", "900.00", days_ago(20)),
    )
    .await;
    let plan = PlanService::new(&state)
        .create_plan(
            &manager(),
            CreatePaymentPlanRequest {
                unit_id: "d-15".into(),
                debtor_type: None,
                due_ids: vec![],
                installment_count: 3,
                first_due_date: today() + Days::new(5),
                grace_days: Some(5),
                waive_penalty_on_completion: false,
                note: None,
            },
        )
        .await
        .unwrap();
    let rows = workspace(&state, WorkspaceFilter::default()).await;
    let planned = rows.rows.iter().find(|r| r.unit_id == "d-15").unwrap();
    assert_eq!(planned.plan_id, Some(plan.plan.id));
    assert_eq!(planned.plan_status.as_deref(), Some("PENDING"));
}

#[tokio::test]
// covers: SC-11-15-04, SC-11-15-06
async fn when_a_unit_has_a_plan_or_a_case_then_the_debtor_row_shows_it() {
    let state = fixture().await;
    push_due(
        &state,
        oper("wl-1", "d-14", "Ağustos", "1800.00", days_ago(70)),
    )
    .await;
    push_due(
        &state,
        oper(
            "wl-1-current",
            "d-14",
            "Haziran",
            "900.00",
            today() + Days::new(12),
        ),
    )
    .await;
    push_due(&state, oper("wl-2", "d-15", "Ekim", "900.00", days_ago(20))).await;
    let plan = PlanService::new(&state)
        .create_plan(
            &manager(),
            CreatePaymentPlanRequest {
                unit_id: "d-15".into(),
                debtor_type: None,
                due_ids: vec![],
                installment_count: 3,
                first_due_date: today() + Days::new(5),
                grace_days: Some(5),
                waive_penalty_on_completion: false,
                note: None,
            },
        )
        .await
        .unwrap();
    PlanService::new(&state)
        .decide_plan(
            &manager2(),
            plan.plan.id,
            DecideRequest {
                approve: true,
                note: None,
            },
            true,
        )
        .await
        .unwrap();
    let collections = CollectionsService::new(&state);
    let case = collections
        .open_case(
            &manager(),
            OpenCaseRequest {
                unit_id: "d-14".into(),
                debtor_type: None,
                due_ids: vec![],
                note: None,
            },
        )
        .await
        .unwrap();
    let notice = collections
        .advance(
            &manager(),
            case.case.id,
            AdvanceCaseRequest {
                to_status: "NOTICE_SENT".into(),
                note: Some("Formal notice sent".into()),
                occurred_on: None,
                lawyer_name: None,
                lawyer_contact: None,
            },
        )
        .await
        .unwrap();
    assert_eq!(notice.case.status, "NOTICE_SENT");
    let rows = workspace(&state, WorkspaceFilter::default()).await;
    let legal = rows.rows.iter().find(|r| r.unit_id == "d-14").unwrap();
    assert_eq!(legal.case_id, Some(case.case.id));
    assert_eq!(legal.case_status.as_deref(), Some("NOTICE_SENT"));
    assert_eq!(notice.case.opened_amount, legal.overdue_outstanding);
    assert!(legal.total_outstanding > legal.overdue_outstanding);
    assert_eq!(legal.plan_id, None);
    let planned = rows.rows.iter().find(|r| r.unit_id == "d-15").unwrap();
    assert_eq!(planned.plan_id, Some(plan.plan.id));
    assert_eq!(planned.plan_status.as_deref(), Some("ACTIVE"));
    assert_eq!(planned.plan_outstanding, plan.plan.total_amount);
    assert!(planned.total_outstanding > planned.plan_outstanding);
    assert_eq!(planned.case_id, None);
}

// covers: SC-07-11-10
// covers: SC-07-11-12
#[tokio::test]
async fn sole_manager_self_approves_waiver_with_step_up_and_blocked_by_accountant() {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "sm5-wv-1",
            "d-14",
            "Temmuz",
            "1000.00",
            days_ago(90),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    {
        let mut inner = state.inner.write().await;
        let due = inner.dues.iter_mut().find(|d| d.id == "sm5-wv-1").unwrap();
        due.delay_penalty = d("150.00");
        due.total_amount = d("1150.00");
        inner
            .users
            .retain(|u| u.role != Role::SiteManager && u.role != Role::Accountant);
        inner.users.push(User {
            id: "solo-mgr".to_string(),
            site_id: SITE.to_string(),
            full_name: "Solo Manager".to_string(),
            email: "solo-mgr@example.com".to_string(),
            phone: String::new(),
            password_hash: Some("h".to_string()),
            role: Role::SiteManager,
            must_change_password: false,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: None,
        });
    }
    let solo = Caller {
        site_id: SITE.into(),
        user_id: "solo-mgr".into(),
        email: "solo-mgr@example.com".into(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let plans = PlanService::new(&state);
    let adj = plans
        .request_adjustment(
            &solo,
            RequestAdjustmentRequest {
                due_id: "sm5-wv-1".into(),
                kind: "PENALTY_WAIVER".into(),
                amount: None,
                reason: "Board approved late fee waiver".into(),
            },
            "MANUAL",
        )
        .await
        .unwrap();

    // Without step-up, self-approval is refused with StepUp (and HTTP STEP_UP_REQUIRED).
    assert!(matches!(
        plans
            .decide_adjustment_with_step_up(
                &solo,
                adj.id,
                DecideRequest {
                    approve: true,
                    note: None,
                },
                false,
            )
            .await,
        Err(FinanceError::StepUp(_))
    ));
    let token = sitepulse_backend::auth::issue_token(
        &solo.user_id,
        &solo.email,
        Role::SiteManager,
        SITE,
        None,
    )
    .unwrap();
    let mut claims = sitepulse_backend::auth::verify_token(&token).unwrap();
    claims.site_id = SITE.to_string();
    claims.role = Role::SiteManager;
    let auth_ctx = sitepulse_backend::authorization::AuthzContext {
        claims,
        permissions: Permission::permissions_for_role(Role::SiteManager),
        request_id: "sm5-adj-step-up-http".to_string(),
        stepped_up: false,
    };
    let (status, axum::Json(body)) = sitepulse_backend::handlers::decide_adjustment(
        axum::extract::State(state.clone()),
        auth_ctx,
        axum::extract::Path(adj.id),
        axum::Json(DecideRequest {
            approve: true,
            note: None,
        }),
    )
    .await
    .unwrap_err();
    assert_eq!(status, axum::http::StatusCode::FORBIDDEN);
    assert_eq!(body["error"]["code"], "STEP_UP_REQUIRED");

    // With step-up, sole manager self-approves and records self_approved = true.
    let approved = plans
        .decide_adjustment_with_step_up(
            &solo,
            adj.id,
            DecideRequest {
                approve: true,
                note: Some("SM-5 step-up".into()),
            },
            true,
        )
        .await
        .unwrap();
    assert!(approved.self_approved);
    assert_eq!(approved.status, REQUEST_APPROVED);

    // Assigning an accountant blocks self-approval of a subsequent waiver even with step-up.
    push_due(
        &state,
        liability(
            "sm5-wv-2",
            "d-14",
            "Ağustos",
            "1000.00",
            days_ago(60),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    {
        let mut inner = state.inner.write().await;
        let due = inner.dues.iter_mut().find(|d| d.id == "sm5-wv-2").unwrap();
        due.delay_penalty = d("100.00");
        due.total_amount = d("1100.00");
    }
    let adj2 = plans
        .request_adjustment(
            &solo,
            RequestAdjustmentRequest {
                due_id: "sm5-wv-2".into(),
                kind: "PENALTY_WAIVER".into(),
                amount: None,
                reason: "Second waiver request".into(),
            },
            "MANUAL",
        )
        .await
        .unwrap();
    {
        let mut inner = state.inner.write().await;
        inner.users.push(User {
            id: "site-acc".to_string(),
            site_id: SITE.to_string(),
            full_name: "Site Accountant".to_string(),
            email: "acc@example.com".to_string(),
            phone: String::new(),
            password_hash: Some("h".to_string()),
            role: Role::Accountant,
            must_change_password: false,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: None,
        });
        inner
            .accountant_data_agreements
            .push(AccountantDataAgreement {
                user_id: "site-acc".to_string(),
                site_id: SITE.to_string(),
                signed_on: NaiveDate::from_ymd_opt(2025, 1, 1).unwrap(),
                reference: "DPA-TEST".to_string(),
            });
    }
    assert!(matches!(
        plans
            .decide_adjustment_with_step_up(
                &solo,
                adj2.id,
                DecideRequest {
                    approve: true,
                    note: None,
                },
                true,
            )
            .await,
        Err(FinanceError::Forbidden(_))
    ));
}

#[tokio::test]
// covers: SC-11-11-08
async fn when_a_flat_has_nobody_registered_then_heating_approval_charges_no_one() {
    let state = fixture().await;
    {
        let mut inner = state.inner.write().await;
        let unit = inner.units.iter_mut().find(|u| u.id == "d-15").unwrap();
        unit.owner_user_id = None;
        unit.tenant_user_id = None;
    }
    let heat = HeatShareService::new(&state);
    let period = heat
        .create_period(
            &manager(),
            CreateHeatPeriodRequest {
                label: "Ocak isinma".into(),
                period_start: days_ago(40),
                period_end: days_ago(10),
                total_cost: d("7000.00"),
                consumption_share_percent: None,
                allocation_key: Some("EQUAL".into()),
                due_date: today() + Days::new(15),
            },
        )
        .await
        .unwrap();
    let id = period.period.id;
    let reading = |unit: &str| MeterReadingInput {
        unit_id: unit.into(),
        area_weight: Some(100),
        previous_reading: d("10"),
        current_reading: d("20"),
    };
    heat.record_readings(
        &manager(),
        id,
        RecordReadingsRequest {
            readings: vec![reading("d-14"), reading("d-15")],
        },
    )
    .await
    .unwrap();

    let shown = heat.period(&manager().site_id, id).await.unwrap();
    assert!(
        shown.warning.as_deref().is_some_and(|w| w.contains("15")),
        "the flat is flagged before approval is tried"
    );
    assert_eq!(shown.ownerless_unit_ids, vec!["d-15".to_string()]);

    let refused = heat.approve(&manager(), id).await;

    assert!(
        matches!(&refused, Err(FinanceError::Conflict(m)) if m.contains("15")),
        "the refusal names the flat"
    );
    assert!(
        state.inner.read().await.dues.is_empty(),
        "nothing is posted"
    );
}

#[tokio::test]
// covers: SC-11-07-08, SC-11-07-11
async fn when_the_recorder_is_the_only_manager_then_the_auditor_may_approve_below_the_limit() {
    let state = fixture().await;
    state
        .inner
        .write()
        .await
        .users
        .retain(|u| u.id != "usr-site-manager-2");
    let acc = AccountingService::new(&state);
    let v = vendor(&state).await;
    let small = acc
        .create_expense(&manager(), expense(v.id, "F-9", "400.00", "CLEANING"))
        .await
        .unwrap();
    assert!(small.auditor_may_approve);
    let approved = acc
        .approve_expense(&auditor(), small.invoice.id)
        .await
        .unwrap();
    assert_eq!(approved.invoice.status, EXPENSE_APPROVED);
}

#[tokio::test]
// covers: SC-11-07-08
async fn when_the_site_has_no_active_manager_then_the_auditor_may_approve_below_the_limit() {
    let state = fixture().await;
    let acc = AccountingService::new(&state);
    let v = vendor(&state).await;
    let small = acc
        .create_expense(&manager(), expense(v.id, "F-10", "400.00", "CLEANING"))
        .await
        .unwrap();
    state
        .inner
        .write()
        .await
        .users
        .retain(|u| u.role != Role::SiteManager);
    let approved = acc
        .approve_expense(&auditor(), small.invoice.id)
        .await
        .unwrap();
    assert_eq!(approved.invoice.status, EXPENSE_APPROVED);
}

#[tokio::test]
// covers: SC-11-07-11
async fn when_the_recorder_is_the_sole_manager_then_self_approval_requires_step_up_and_records_flag(
) {
    let state = fixture().await;
    state
        .inner
        .write()
        .await
        .users
        .retain(|u| u.id != "usr-site-manager-2");
    let acc = AccountingService::new(&state);
    let v = vendor(&state).await;
    let small = acc
        .create_expense(&manager(), expense(v.id, "F-sm5-1", "400.00", "CLEANING"))
        .await
        .unwrap();
    assert!(
        small.may_approve,
        "sole manager should see approve button for SM-5 self-approval"
    );
    assert!(
        small.auditor_may_approve,
        "auditor fallback stays available for below-limit invoices on sole-manager sites"
    );
    let inbox =
        sitepulse_backend::services::approval_queue_service::waiting_approvals(&state, &manager())
            .await
            .unwrap();
    assert!(
        inbox
            .iter()
            .any(|q| q.queue == ApprovalQueue::ExpenseInvoices && q.count == 1),
        "sole-manager recorder should see their pending invoice in the approval inbox"
    );
    assert!(matches!(
        acc.approve_expense_with_step_up(&manager(), small.invoice.id, false)
            .await,
        Err(FinanceError::StepUp(_))
    ));
    let approved = acc
        .approve_expense_with_step_up(&manager(), small.invoice.id, true)
        .await
        .unwrap();
    assert_eq!(approved.invoice.status, EXPENSE_APPROVED);
    assert!(approved.invoice.approvals[0].self_approved);
    assert!(approved.signatures[0].self_approved);
}

#[tokio::test]
// covers: SC-11-07-11
async fn when_two_managers_exist_then_the_recorder_cannot_self_approve_even_with_step_up() {
    let state = fixture().await;
    let acc = AccountingService::new(&state);
    let v = vendor(&state).await;
    let small = acc
        .create_expense(&manager(), expense(v.id, "F-sm5-2", "400.00", "CLEANING"))
        .await
        .unwrap();
    assert!(!small.may_approve);
    let inbox =
        sitepulse_backend::services::approval_queue_service::waiting_approvals(&state, &manager())
            .await
            .unwrap();
    assert!(
        !inbox
            .iter()
            .any(|q| q.queue == ApprovalQueue::ExpenseInvoices),
        "recorder on a multi-manager site should not see their own invoice in the approval inbox"
    );
    assert!(matches!(
        acc.approve_expense_with_step_up(&manager(), small.invoice.id, true)
            .await,
        Err(FinanceError::Forbidden(_))
    ));
}

#[tokio::test]
// covers: SC-11-07-11
async fn when_an_accountant_exists_then_the_sole_manager_cannot_self_approve() {
    let state = fixture().await;
    {
        let mut inner = state.inner.write().await;
        inner.users.retain(|u| u.id != "usr-site-manager-2");
        inner.users.push(User {
            id: "site-acc-sm5".to_string(),
            site_id: SITE.to_string(),
            full_name: "Site Accountant".to_string(),
            email: "acc-sm5@example.com".to_string(),
            phone: String::new(),
            password_hash: Some("h".to_string()),
            role: Role::Accountant,
            must_change_password: false,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: None,
        });
        inner
            .accountant_data_agreements
            .push(AccountantDataAgreement {
                user_id: "site-acc-sm5".to_string(),
                site_id: SITE.to_string(),
                signed_on: NaiveDate::from_ymd_opt(2025, 1, 1).unwrap(),
                reference: "DPA-SM5".to_string(),
            });
    }
    let acc = AccountingService::new(&state);
    let v = vendor(&state).await;
    let small = acc
        .create_expense(&manager(), expense(v.id, "F-sm5-acc", "400.00", "CLEANING"))
        .await
        .unwrap();
    assert!(!small.may_approve);
    let inbox =
        sitepulse_backend::services::approval_queue_service::waiting_approvals(&state, &manager())
            .await
            .unwrap();
    assert!(
        !inbox
            .iter()
            .any(|q| q.queue == ApprovalQueue::ExpenseInvoices),
        "sole manager on a site with an accountant should not see their own invoice in the inbox"
    );
    assert!(matches!(
        acc.approve_expense_with_step_up(&manager(), small.invoice.id, true)
            .await,
        Err(FinanceError::Forbidden(_))
    ));
}

#[tokio::test]
// covers: SC-11-07-11
async fn when_the_sole_manager_self_approves_above_limit_then_the_auditor_must_still_sign() {
    let state = fixture().await;
    state
        .inner
        .write()
        .await
        .users
        .retain(|u| u.id != "usr-site-manager-2");
    let acc = AccountingService::new(&state);
    let v = vendor(&state).await;
    let large = acc
        .create_expense(&manager(), expense(v.id, "F-sm5-3", "90000.00", "OTHER"))
        .await
        .unwrap();
    assert!(large.may_approve);
    let signed = acc
        .approve_expense_with_step_up(&manager(), large.invoice.id, true)
        .await
        .unwrap();
    assert_eq!(signed.invoice.status, EXPENSE_PENDING);
    assert!(signed.needs_auditor && !signed.needs_manager);
    assert!(signed.invoice.approvals[0].self_approved);
    assert!(signed.signatures[0].self_approved);
    assert!(
        matches!(
            acc.approve_expense_with_step_up(&manager(), large.invoice.id, false)
                .await,
            Err(FinanceError::Conflict(_))
        ),
        "re-submitting after already signing should return 409 conflict rather than step-up"
    );
    let approved = acc
        .approve_expense(&auditor(), large.invoice.id)
        .await
        .unwrap();
    assert_eq!(approved.invoice.status, EXPENSE_APPROVED);
}

#[tokio::test]
// covers: SC-11-11-09
async fn when_the_due_date_precedes_the_period_end_then_the_heating_period_is_refused() {
    let state = fixture().await;
    let result = HeatShareService::new(&state)
        .create_period(
            &manager(),
            CreateHeatPeriodRequest {
                label: "Erken vade".into(),
                period_start: days_ago(40),
                period_end: days_ago(10),
                total_cost: d("10000.00"),
                consumption_share_percent: None,
                allocation_key: Some("LAND_SHARE".into()),
                due_date: days_ago(11),
            },
        )
        .await;
    assert!(matches!(result, Err(FinanceError::Invalid(_))));
}

#[tokio::test]
// covers: SC-11-05-20
async fn when_a_dispute_is_listed_then_it_names_the_flat_person_month_and_amount_to_its_own_side() {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "dv-1",
            "d-15",
            "Ekim",
            "1800.00",
            today(),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let service = ResidentRequestService::new(&state);
    service
        .create_dispute(
            &owner(),
            "d-15",
            CreateDisputeRequest {
                due_id: "dv-1".into(),
                reason: "Bu dönemi nakit ödedim".into(),
            },
        )
        .await
        .unwrap();
    let disputes = service.disputes(&manager(), None).await;
    let views = approval_views::dispute_views(&state, disputes).await;
    assert_eq!(views.len(), 1);
    assert_eq!(views[0].period, "Ekim");
    assert_eq!(views[0].open_amount, Some(d("1800.00")));
    assert!(!views[0].unit_label.is_empty());
    assert!(!views[0].debtor_name.is_empty());
    assert_eq!(service.disputes(&owner(), Some("d-15")).await.len(), 1);
    assert!(
        service.disputes(&tenant(), Some("d-15")).await.is_empty(),
        "the tenant does not see the owner's dispute"
    );
}

#[tokio::test]
// covers: SC-11-05-21
async fn when_requests_wait_then_each_approver_counts_only_the_queues_and_requests_they_can_decide()
{
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "wa-1",
            "d-14",
            "Ekim",
            "1800.00",
            today(),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    PlanService::new(&state)
        .create_plan(
            &manager(),
            CreatePaymentPlanRequest {
                unit_id: "d-14".into(),
                debtor_type: None,
                due_ids: vec![],
                installment_count: 3,
                first_due_date: today(),
                grace_days: Some(5),
                waive_penalty_on_completion: false,
                note: None,
            },
        )
        .await
        .unwrap();
    PlanService::new(&state)
        .request_adjustment(
            &manager(),
            RequestAdjustmentRequest {
                due_id: "wa-1".into(),
                kind: ADJUSTMENT_WRITE_OFF.into(),
                amount: Some(d("100.00")),
                reason: "Yanlış tahakkuk edildi".into(),
            },
            "MANUAL",
        )
        .await
        .unwrap();
    ResidentRequestService::new(&state)
        .create_dispute(
            &owner(),
            "d-14",
            CreateDisputeRequest {
                due_id: "wa-1".into(),
                reason: "Bu dönemi nakit ödedim".into(),
            },
        )
        .await
        .unwrap();
    let count = |rows: &[WaitingApproval], queue: ApprovalQueue| {
        rows.iter().find(|r| r.queue == queue).map(|r| r.count)
    };
    let requester = waiting_approvals(&state, &manager()).await.unwrap();
    assert_eq!(count(&requester, ApprovalQueue::Adjustments), None);
    assert_eq!(count(&requester, ApprovalQueue::Disputes), Some(1));
    let second = waiting_approvals(&state, &manager2()).await.unwrap();
    assert_eq!(count(&second, ApprovalQueue::Adjustments), Some(1));
    assert_eq!(count(&requester, ApprovalQueue::PaymentPlans), None);
    assert_eq!(count(&second, ApprovalQueue::PaymentPlans), Some(1));
    let audit = waiting_approvals(&state, &auditor()).await.unwrap();
    assert_eq!(count(&audit, ApprovalQueue::Adjustments), None);
    assert_eq!(count(&audit, ApprovalQueue::Disputes), None);
    assert_eq!(count(&audit, ApprovalQueue::PaymentPlans), Some(1));
    assert!(waiting_approvals(&state, &owner())
        .await
        .unwrap()
        .is_empty());
}

// covers: SC-07-18-20
#[test]
fn when_flats_go_past_nine_then_they_sort_by_number() {
    use sitepulse_domain::domain::flat_key;
    let mut labels = vec!["A D:10", "B D:1", "A D:3", "A D:1"];
    labels.sort_by(|a, b| flat_key(a).cmp(&flat_key(b)));
    assert_eq!(labels, ["A D:1", "A D:3", "A D:10", "B D:1"]);
}

#[tokio::test]
async fn when_an_ihtarname_was_sent_then_workspace_shows_its_date_and_new_case_starts_at_notice_sent(
) {
    let state = fixture().await;
    let due_id = "d-14-ihtar".to_string();
    push_due(
        &state,
        liability(
            &due_id,
            "d-14",
            "Eylül 2026",
            "1675.00",
            days_ago(90),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    let sent_on = days_ago(2);
    let now = sitepulse_backend::e2e_clock::now_utc();
    let unit = state
        .inner
        .read()
        .await
        .units
        .iter()
        .find(|u| u.id == "d-14")
        .unwrap()
        .clone();
    let recipient = NotificationService::new(&state)
        .debtor_recipient(&unit, "OWNER")
        .await;
    {
        let mut inner = state.inner.write().await;
        inner.finance.notifications.push(Notification {
            id: 9901,
            site_id: unit.site_id.clone(),
            unit_id: Some("d-14".into()),
            recipient_ref: recipient.reference,
            recipient_name: recipient.name,
            channel: "LETTER".into(),
            category: "DEBT_NOTICE".into(),
            subject: "İhtarname: Eylül 2026 borcu".into(),
            body: "İhtarname taslağı".into(),
            status: NOTIFY_SENT.into(),
            block_reason: None,
            provider_ref: None,
            dedupe_key: "dunning:d-14-ihtar:2".into(),
            created_at: now,
            sent_at: Some(now),
            withdrawn_at: None,
            withdrawn_by: None,
            edited_at: None,
        });
        inner.finance.dunning_actions.push(DunningAction {
            id: 9902,
            site_id: unit.site_id.clone(),
            due_id: due_id.clone(),
            step_index: 2,
            kind: "IHTARNAME".into(),
            channel: "LETTER".into(),
            notification_id: Some(9901),
            executed_on: sent_on,
            outcome: NOTIFY_SENT.into(),
        });
    }

    let ws = workspace(&state, WorkspaceFilter::default()).await;
    let row = ws
        .rows
        .iter()
        .find(|r| r.unit_id == "d-14" && r.debtor_type == "OWNER")
        .unwrap();
    assert_eq!(row.last_reminder_on, Some(sent_on));

    let case = CollectionsService::new(&state)
        .open_case(
            &manager(),
            OpenCaseRequest {
                unit_id: "d-14".into(),
                debtor_type: Some("OWNER".into()),
                due_ids: vec![due_id],
                note: None,
            },
        )
        .await
        .unwrap();
    assert_eq!(case.case.status, "NOTICE_SENT");
    assert_eq!(case.events.len(), 1);
    assert_eq!(case.events[0].to_status, "NOTICE_SENT");
}

// covers: SC-10-05-05
#[tokio::test]
async fn expense_view_lists_signatures_and_who_may_sign() {
    let state = fixture().await;
    let v = vendor(&state).await;
    let acc = AccountingService::new(&state);
    let created = acc
        .create_expense(&manager(), expense(v.id, "F-sig", "90000.00", "OTHER"))
        .await
        .unwrap();
    assert!(!created.may_approve, "the recorder cannot sign");
    let signed = acc
        .approve_expense(&manager2(), created.invoice.id)
        .await
        .unwrap();
    assert!(!signed.may_approve, "already signed");
    assert_eq!(signed.signatures.len(), 1);
    assert!(signed.needs_auditor && !signed.needs_manager);
    assert!(acc.expenses(&auditor()).await[0].may_approve);

    let rejected = acc
        .reject_expense(
            &manager2(),
            created.invoice.id,
            RejectExpenseRequest {
                reason: "Wrong amount".into(),
            },
        )
        .await
        .unwrap();
    assert!(rejected.rejected_by_name.is_some());
    assert!(rejected.invoice.rejected_at.is_some());
    assert!(!rejected.may_approve);
}

// covers: SC-11-12-30
#[tokio::test]
async fn nothing_is_recorded_before_the_meeting_starts() {
    let state = fixture().await;
    let asm = AssemblyService::new(&state);
    let meeting = asm
        .create_meeting(
            &manager(),
            CreateMeetingRequest {
                kind: None,
                call_number: None,
                scheduled_at: "2099-01-01T16:00:00Z".parse().unwrap(),
                location: "Toplantı salonu".into(),
                agenda: vec![AgendaItemInput {
                    title: "Bahçe düzenlemesi".into(),
                    description: None,
                    rule: None,
                    linked_budget_id: None,
                }],
            },
        )
        .await
        .unwrap();
    let attendance = asm
        .record_attendance(
            &manager(),
            meeting.meeting.id,
            RecordAttendanceRequest {
                attendance: Vec::new(),
                held_on: None,
            },
        )
        .await;
    assert!(matches!(attendance, Err(FinanceError::Conflict(_))));
    let item = meeting.agenda[0].id;
    let votes = asm
        .cast_votes(&manager(), item, CastVotesRequest { votes: Vec::new() })
        .await;
    assert!(matches!(votes, Err(FinanceError::Conflict(_))));
    let closed = asm
        .close_item(
            &manager(),
            item,
            CloseAgendaItemRequest {
                decision_text: "Bahçe düzenlenecektir".into(),
                attachment_ref: None,
            },
        )
        .await;
    assert!(matches!(closed, Err(FinanceError::Conflict(_))));
    assert!(asm.decisions("site-1").await.is_empty());
}

#[tokio::test]
// covers: SC-11-07-11
async fn when_sole_manager_also_has_a_person_card_then_expense_and_waiver_self_approve_but_plan_stays_four_eyes(
) {
    let state = fixture().await;
    push_due(
        &state,
        liability(
            "sm5-person-card-due",
            "d-14",
            "Eylül",
            "1000.00",
            days_ago(90),
            DebtorType::Owner,
            ExpenseType::OperationalDues,
        ),
    )
    .await;
    {
        let mut inner = state.inner.write().await;
        let due = inner
            .dues
            .iter_mut()
            .find(|d| d.id == "sm5-person-card-due")
            .unwrap();
        due.delay_penalty = d("120.00");
        due.total_amount = d("1120.00");
        // Keep only manager() plus their person-<id> card (as DB sync_loaders_core loads it).
        inner.users.retain(|u| u.id != "usr-site-manager-2");
        if let Some(mgr) = inner
            .users
            .iter_mut()
            .find(|u| u.id == "usr-site-manager-1")
        {
            mgr.person_id = Some(99);
        }
        inner.users.push(User {
            id: "person-99".to_string(),
            site_id: SITE.to_string(),
            full_name: "Manager Person Card".to_string(),
            email: "mgr-person@example.com".to_string(),
            phone: String::new(),
            password_hash: None,
            role: Role::SiteManager,
            must_change_password: false,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: Some(99),
        });
    }

    let acc = AccountingService::new(&state);
    let v = vendor(&state).await;
    let inv = acc
        .create_expense(
            &manager(),
            expense(v.id, "F-person-card", "1200.00", "CLEANING"),
        )
        .await
        .unwrap();
    assert!(
        inv.may_approve,
        "person-<id> card must not be counted as a second site manager"
    );
    assert!(matches!(
        acc.approve_expense_with_step_up(&manager(), inv.invoice.id, false)
            .await,
        Err(FinanceError::StepUp(_))
    ));
    let approved_exp = acc
        .approve_expense_with_step_up(&manager(), inv.invoice.id, true)
        .await
        .unwrap();
    assert_eq!(approved_exp.invoice.status, EXPENSE_APPROVED);
    assert!(approved_exp.invoice.approvals[0].self_approved);

    let plans = PlanService::new(&state);
    let adj = plans
        .request_adjustment(
            &manager(),
            RequestAdjustmentRequest {
                due_id: "sm5-person-card-due".into(),
                kind: "PENALTY_WAIVER".into(),
                amount: None,
                reason: "Sole manager waiver with person card".into(),
            },
            "MANUAL",
        )
        .await
        .unwrap();
    let views = sitepulse_backend::services::approval_views::adjustment_views(
        &state,
        &manager(),
        vec![adj.clone()],
    )
    .await;
    assert!(views[0].caller_can_approve);
    assert!(matches!(
        plans
            .decide_adjustment_with_step_up(
                &manager(),
                adj.id,
                DecideRequest {
                    approve: true,
                    note: None,
                },
                false,
            )
            .await,
        Err(FinanceError::StepUp(_))
    ));
    let approved_adj = plans
        .decide_adjustment_with_step_up(
            &manager(),
            adj.id,
            DecideRequest {
                approve: true,
                note: None,
            },
            true,
        )
        .await
        .unwrap();
    assert_eq!(approved_adj.status, REQUEST_APPROVED);
    assert!(approved_adj.self_approved);

    let approvers = plans.eligible_approvers(&manager()).await;
    assert!(
        !approvers.iter().any(|a| a.id.starts_with("person-")),
        "person-<id> card must never appear as an eligible payment plan approver"
    );
    let created_plan = plans
        .create_plan(
            &manager(),
            CreatePaymentPlanRequest {
                unit_id: "d-14".into(),
                debtor_type: None,
                due_ids: vec!["sm5-person-card-due".into()],
                installment_count: 2,
                first_due_date: today(),
                grace_days: Some(5),
                waive_penalty_on_completion: false,
                note: None,
            },
        )
        .await
        .unwrap();
    assert!(!created_plan.can_decide);
    assert!(matches!(
        plans
            .decide_plan(
                &manager(),
                created_plan.plan.id,
                DecideRequest {
                    approve: true,
                    note: None,
                },
                true,
            )
            .await,
        Err(FinanceError::Forbidden(_))
    ));
}

#[tokio::test]
// covers: SC-11-15-21
async fn when_owners_change_then_workspace_splits_open_debt_by_liable_person() {
    let state = fixture().await;
    let mut former = oper("split-former", "d-14", "Ekim 2026", "1250.25", days_ago(12));
    former.liable_person_id = Some(9001);
    let mut current = oper("split-current", "d-14", "Kasım 2026", "300.50", days_ago(5));
    current.liable_person_id = Some(9002);
    let calc = sitepulse_backend::services::DuesCalculationService::new();
    let seller_total = sitepulse_backend::services::dues_ledger::outstanding(
        &calc.calculate_delay_penalty(former.clone(), today()),
    );
    let buyer_total = sitepulse_backend::services::dues_ledger::outstanding(
        &calc.calculate_delay_penalty(current.clone(), today()),
    );
    {
        let mut inner = state.inner.write().await;
        inner.dues.extend([former, current]);
    }
    let rows = workspace(&state, WorkspaceFilter::default()).await;
    let row = rows
        .rows
        .iter()
        .find(|r| r.unit_id == "d-14" && r.debtor_type == "OWNER")
        .unwrap();
    let seller = row
        .person_balances
        .iter()
        .find(|b| b.person_id == Some(9001))
        .expect("former owner's share is listed");
    let buyer = row
        .person_balances
        .iter()
        .find(|b| b.person_id == Some(9002))
        .expect("current owner's share is listed");
    assert_eq!(seller.total_outstanding, seller_total);
    assert_eq!(buyer.total_outstanding, buyer_total);
    assert_eq!(seller_total + buyer_total, row.total_outstanding);
    assert!(seller.total_outstanding > buyer.total_outstanding);
}

#[tokio::test]
// covers: SC-11-15-15
async fn when_ownership_changes_then_reminders_address_each_liable_person() {
    let state = fixture().await;
    let mut former = oper("former-owner", "d-14", "Ekim 2026", "1250.25", days_ago(12));
    former.liable_person_id = Some(9001);
    let mut current = oper("current-owner", "d-14", "Kasım 2026", "300.50", days_ago(5));
    current.liable_person_id = Some(9002);
    let calc = sitepulse_backend::services::DuesCalculationService::new();
    let seller_total = sitepulse_backend::services::dues_ledger::outstanding(
        &calc.calculate_delay_penalty(former.clone(), today()),
    );
    let buyer_total = sitepulse_backend::services::dues_ledger::outstanding(
        &calc.calculate_delay_penalty(current.clone(), today()),
    );
    {
        let mut inner = state.inner.write().await;
        let mut seller = inner.users.first().unwrap().clone();
        seller.id = "person-9001".into();
        seller.person_id = Some(9001);
        seller.full_name = "Former Owner".into();
        seller.email = "seller@example.test".into();
        let mut buyer = seller.clone();
        buyer.id = "person-9002".into();
        buyer.person_id = Some(9002);
        buyer.full_name = "Current Owner".into();
        buyer.email = "buyer@example.test".into();
        inner.users.extend([seller, buyer]);
        inner.dues.extend([former, current]);
    }
    let rows = workspace(&state, WorkspaceFilter::default()).await;
    let row = rows
        .rows
        .iter()
        .find(|r| r.unit_id == "d-14" && r.debtor_type == "OWNER")
        .unwrap();
    assert!(row.resident_name.contains("Former Owner"));
    assert!(row.resident_name.contains("Current Owner"));
    let service = CollectionsWorkspaceService::new(&state);
    let request = || SendReminderRequest {
        unit_id: "d-14".into(),
        debtor_type: "OWNER".into(),
    };
    let sent = service.send_reminder(&manager(), request()).await.unwrap();
    assert!(!sent.already_sent);
    let repeated = service.send_reminder(&manager(), request()).await.unwrap();
    assert!(repeated.already_sent);
    let inner = state.inner.read().await;
    let notes: Vec<_> = inner
        .finance
        .notifications
        .iter()
        .filter(|n| n.category == "DEBT_REMINDER" && n.unit_id.as_deref() == Some("d-14"))
        .collect();
    assert_eq!(notes.len(), 2);
    assert!(notes.iter().any(|n| n.recipient_name == "Former Owner"
        && n.body
            .contains(&sitepulse_backend::services::receipt_document::format_try(
                seller_total
            ))));
    assert!(notes.iter().any(|n| n.recipient_name == "Current Owner"
        && n.body
            .contains(&sitepulse_backend::services::receipt_document::format_try(
                buyer_total
            ))));
}

#[tokio::test]
// covers: SC-11-15-15
async fn when_one_liable_person_cannot_be_reached_then_the_reminder_reports_partial_delivery() {
    let state = fixture().await;
    let mut older = oper("partial-older", "d-14", "Ekim 2026", "100.00", days_ago(40));
    older.liable_person_id = Some(9001);
    let mut newer = oper(
        "partial-newer",
        "d-14",
        "Kasım 2026",
        "100.00",
        days_ago(10),
    );
    newer.liable_person_id = Some(9002);
    {
        let mut inner = state.inner.write().await;
        let mut seller = inner.users.first().unwrap().clone();
        seller.id = "person-9001".into();
        seller.person_id = Some(9001);
        seller.full_name = "Former Owner".into();
        seller.email = "seller@example.test".into();
        let mut buyer = seller.clone();
        buyer.id = "person-9002".into();
        buyer.person_id = Some(9002);
        buyer.full_name = "Current Owner".into();
        buyer.email.clear();
        inner.users.extend([seller, buyer]);
        // Load the newer due first to exercise the primary-recipient ordering.
        inner.dues.extend([newer, older]);
    }
    let service = CollectionsWorkspaceService::new(&state);
    let request = || SendReminderRequest {
        unit_id: "d-14".into(),
        debtor_type: "OWNER".into(),
    };
    let result = service.send_reminder(&manager(), request()).await.unwrap();
    assert_eq!(result.notification.status, NOTIFY_SENT);
    assert_eq!(result.notification.recipient_ref, "person-9001");
    assert_eq!(result.failed_recipients, 1);
    assert!(!result.already_sent);
    let repeat = service.send_reminder(&manager(), request()).await.unwrap();
    assert_eq!(repeat.failed_recipients, 1);
    assert!(!repeat.already_sent);
    let rows = workspace(&state, WorkspaceFilter::default()).await;
    let row = rows
        .rows
        .iter()
        .find(|r| r.unit_id == "d-14" && r.debtor_type == "OWNER")
        .unwrap();
    assert!(row.last_reminder_on.is_some());
}

#[tokio::test]
async fn when_a_reminder_spans_periods_then_it_names_the_earliest_due_date() {
    let state = fixture().await;
    let mut older = oper("reminder-older", "d-14", "Kasım", "100.00", days_ago(40));
    let mut newer = oper("reminder-newer", "d-14", "Ağustos", "100.00", days_ago(10));
    older.liable_person_id = Some(9001);
    newer.liable_person_id = Some(9001);
    {
        let mut inner = state.inner.write().await;
        let mut seller = inner.users.first().unwrap().clone();
        seller.id = "person-9001".into();
        seller.person_id = Some(9001);
        seller.full_name = "Former Owner".into();
        seller.email = "seller@example.test".into();
        inner.users.push(seller);
        inner.dues.extend([older, newer]);
    }
    let result = CollectionsWorkspaceService::new(&state)
        .send_reminder(
            &manager(),
            SendReminderRequest {
                unit_id: "d-14".into(),
                debtor_type: "OWNER".into(),
            },
        )
        .await
        .unwrap();
    assert!(result.notification.subject.contains("Kasım"));
}

#[tokio::test]
// covers: SC-11-15-16
async fn when_a_flat_has_multiple_periods_then_overview_and_collection_include_them_all() {
    use axum::body::{to_bytes, Body};
    use axum::http::{Request, StatusCode};
    use tower::ServiceExt;

    let state = fixture().await;
    let mut older = oper(
        "old-flat",
        "d-14",
        "Ekim 2026",
        "1675.00",
        today() + Days::new(10),
    );
    let mut newer = oper(
        "new-flat",
        "d-14",
        "Kasım 2026",
        "522.50",
        today() + Days::new(20),
    );
    older.liable_person_id = Some(9001);
    newer.liable_person_id = Some(9001);
    {
        let mut inner = state.inner.write().await;
        let mut seller = inner.users.first().unwrap().clone();
        seller.id = "person-9001".into();
        seller.person_id = Some(9001);
        seller.full_name = "Former Owner".into();
        inner.users.push(seller);
        inner.dues.extend([older, newer]);
    }
    let token =
        crate::support::token(&state, "manager-flat-test", Role::SiteManager, SITE, None).await;
    let request = Request::builder()
        .uri("/api/v1/site-admin/overview?period=Eyl%C3%BCl%202026")
        .header("authorization", format!("Bearer {token}"))
        .body(Body::empty())
        .unwrap();
    let response = sitepulse_backend::app::build_router(state.clone())
        .oneshot(request)
        .await
        .unwrap();
    assert_eq!(response.status(), StatusCode::OK);
    let bytes = to_bytes(response.into_body(), 1 << 20).await.unwrap();
    let overview: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
    let flat = overview["flats"]
        .as_array()
        .unwrap()
        .iter()
        .find(|f| f["id"] == "d-14")
        .unwrap();
    assert_eq!(
        flat["is_paid"], true,
        "selected period has no unpaid charges"
    );
    let debtor = &flat["open_debtors"][0];
    assert_eq!(debtor["name"], "Former Owner");
    assert_eq!(debtor["amount"], "2197.50");
    assert_eq!(debtor["due_ids"].as_array().unwrap().len(), 2);

    let receipt = PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.into()),
            unit_id: "d-14".into(),
            amount: d("2000.00"),
            payer_name: "Former Owner".into(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::ManualCash,
            designation: Some(PaymentDesignation {
                due_ids: vec!["old-flat".into(), "new-flat".into()],
                exact: true,
                ..Default::default()
            }),
            ..Default::default()
        })
        .await
        .unwrap();
    assert_eq!(receipt.allocated_principal, d("2000.00"));
    assert_eq!(due_of(&state, "old-flat").await.status, DebtStatus::Paid);
    assert_eq!(due_of(&state, "new-flat").await.paid_principal, d("325.00"));
}

#[tokio::test]
// covers: SC-11-15-20
async fn missing_legal_basis_periods_are_listed_in_date_order() {
    let state = fixture().await;
    for (id, period, age) in [
        ("lb-1", "Ekim 2026", 45),
        ("lb-2", "Eylül 2026", 75),
        ("lb-3", "Kasım 2026", 12),
    ] {
        push_due(&state, oper(id, "d-14", period, "100.00", days_ago(age))).await;
    }
    let all = workspace(&state, WorkspaceFilter::default()).await;
    assert_eq!(
        all.rows[0].missing_legal_basis_periods,
        ["Eylül 2026", "Ekim 2026", "Kasım 2026"]
    );
}
