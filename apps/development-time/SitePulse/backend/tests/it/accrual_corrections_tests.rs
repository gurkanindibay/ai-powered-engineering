//! STORY-07-11 acceptance tests (in-memory): accrual corrections with cancel,
//! re-issue and credit note. Scenarios: `.specify/features/EPIC-07/STORY-07-11-*.feature`.

use chrono::{Days, NaiveDate, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::models::*;
use sitepulse_backend::services::accounting_service::AccountingService;
use sitepulse_backend::services::correction_service::{plan_correction, CorrectionService};
use sitepulse_backend::services::finance_common::{Caller, FinanceError};
use sitepulse_backend::services::occupancy_service::OccupancyService;
use sitepulse_backend::services::plan_service::PlanService;
use sitepulse_backend::services::resident_statement::build_statement;
use sitepulse_backend::services::PaymentTrackingService;
use sitepulse_backend::state::AppState;

const SITE: &str = "site-1";
const UNIT: &str = "d-14";

fn d(s: &str) -> Decimal {
    Decimal::from_str_exact(s).unwrap()
}

fn today() -> NaiveDate {
    sitepulse_backend::scheduler::site_local_date("Europe/Istanbul", Utc::now())
}

fn manager(user: &str) -> Caller {
    Caller {
        site_id: SITE.to_string(),
        user_id: user.to_string(),
        email: format!("{}@begonya.com", user),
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

fn liability(id: &str, amount: &str, due: NaiveDate) -> DuesLiability {
    DuesLiability {
        id: id.to_string(),
        unit_id: UNIT.to_string(),
        period: "2026-10".to_string(),
        principal_amount: d(amount),
        delay_penalty: Decimal::ZERO,
        total_amount: d(amount),
        due_date: due,
        status: DebtStatus::Pending,
        paid_principal: Decimal::ZERO,
        paid_penalty: Decimal::ZERO,
        debtor_type: DebtorType::Owner,
        expense_type: ExpenseType::OperationalDues,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: None,
    }
}

/// Site 1 with unit A-14 and no liabilities, advances or receipts.
async fn fixture() -> AppState {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.advance_balances.clear();
        inner.payment_receipts.clear();
        inner.payment_entries.clear();
        inner.payment_idempotency.clear();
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
        .find(|due| due.id == id)
        .cloned()
        .unwrap()
}

async fn pay(state: &AppState, amount: &str) {
    PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(RecordManualPaymentRequest {
            site_id: Some(SITE.into()),
            unit_id: UNIT.into(),
            amount: d(amount),
            payer_name: "Ahmet Yılmaz".into(),
            payer_role: DebtorType::Owner,
            payment_channel: PaymentChannel::VirtualIban,
            ..Default::default()
        })
        .await
        .unwrap();
}

fn request(
    due_id: &str,
    kind: &str,
    amount: Option<&str>,
    reason: &str,
) -> RequestCorrectionRequest {
    RequestCorrectionRequest {
        due_id: due_id.into(),
        kind: kind.into(),
        amount: amount.map(d),
        due_date: None,
        debtor_type: None,
        replacement_shares: Vec::new(),
        reason: reason.into(),
    }
}

fn approve() -> DecideRequest {
    DecideRequest {
        approve: true,
        note: None,
    }
}

async fn receivable_and_advance(state: &AppState) -> (Decimal, Decimal, bool) {
    let tb = AccountingService::new(state)
        .trial_balance(SITE, None, None)
        .await;
    let balance = |code: &str| {
        tb.rows
            .iter()
            .find(|r| r.account_code == code)
            .map(|r| r.balance)
            .unwrap_or_default()
    };
    (balance("120"), balance("340"), tb.balanced)
}

// covers: SC-07-11-01
#[tokio::test]
async fn when_a_liability_with_a_payment_is_cancelled_then_the_payment_moves_to_the_advance_balance(
) {
    let state = fixture().await;
    push_due(&state, liability("c-1", "1400.00", today())).await;
    pay(&state, "600.00").await;
    let receipts_before =
        serde_json::to_string(&state.inner.read().await.payment_receipts).unwrap();
    assert_eq!(due_of(&state, "c-1").await.paid_principal, d("600.00"));

    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            request("c-1", "CANCEL", None, "duplicate charge"),
        )
        .await
        .unwrap();
    assert_eq!(requested.status, REQUEST_PENDING);
    assert_eq!(due_of(&state, "c-1").await.status, DebtStatus::Pending);
    let approved = corrections
        .decide(&second_manager(), requested.id, approve())
        .await
        .unwrap();

    assert_eq!(approved.status, REQUEST_APPROVED);
    assert_eq!(approved.advance_credited, Some(d("600.00")));
    assert_eq!(approved.principal_before, Some(d("1400.00")));
    let cancelled = due_of(&state, "c-1").await;
    assert_eq!(cancelled.status, DebtStatus::Cancelled);
    assert_eq!(cancelled.principal_amount, d("1400.00"));
    assert_eq!(cancelled.total_amount, Decimal::ZERO);
    assert_eq!(
        state.inner.read().await.advance_of(UNIT, "OWNER"),
        d("600.00")
    );
    // The receipt is never altered.
    assert_eq!(
        serde_json::to_string(&state.inner.read().await.payment_receipts).unwrap(),
        receipts_before
    );
    // The ledger keeps the accrual and shows the reversing entry; it still balances.
    let journal = AccountingService::new(&state)
        .journal(SITE, None, None)
        .await;
    let reversal = journal
        .iter()
        .find(|e| e.source == "CANCELLATION")
        .expect("reversing entry");
    assert_eq!(
        reversal
            .lines
            .iter()
            .find(|l| l.account_code == "120")
            .unwrap()
            .credit,
        d("1400.00")
    );
    let (receivable, advance, balanced) = receivable_and_advance(&state).await;
    assert!(balanced);
    assert_eq!(receivable, Decimal::ZERO);
    assert_eq!(advance, d("600.00"));
}

#[tokio::test]
async fn when_the_cancelled_liability_is_gone_then_its_late_fee_is_still_posted_and_reversed() {
    let state = fixture().await;
    push_due(&state, liability("gone-1", "1400.00", today())).await;
    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            request("gone-1", "CANCEL", None, "duplicate charge"),
        )
        .await
        .unwrap();
    corrections
        .decide(&second_manager(), requested.id, approve())
        .await
        .unwrap();
    {
        let mut inner = state.inner.write().await;
        inner.dues.retain(|due| due.id != "gone-1");
        for c in &mut inner.finance.corrections {
            c.penalty_before = Some(d("25.00"));
        }
    }

    let journal = AccountingService::new(&state)
        .journal(SITE, None, None)
        .await;
    let fees: Vec<_> = journal
        .iter()
        .filter(|e| e.source == "PENALTY" && e.reference == "gone-1")
        .collect();
    let reversal = journal
        .iter()
        .find(|e| e.source == "CANCELLATION")
        .expect("reversing entry");
    assert_eq!(fees.len(), 1);
    assert_eq!(fees[0].date, reversal.date);
    let (receivable, _, balanced) = receivable_and_advance(&state).await;
    assert!(balanced);
    assert_eq!(receivable, Decimal::ZERO);
}

// covers: SC-07-11-02
#[tokio::test]
async fn when_a_liability_is_reissued_then_the_original_is_cancelled_and_the_new_one_refers_to_it()
{
    let state = fixture().await;
    let due_date = today() + Days::new(10);
    push_due(&state, liability("r-1", "1800.00", due_date)).await;
    // The original was accrued from operating budget 7 (its KMK 37 legal basis).
    state
        .inner
        .write()
        .await
        .dues_budget_basis
        .insert("r-1".to_string(), "7".to_string());

    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            request("r-1", "REISSUE", Some("1400.00"), "wrong house type"),
        )
        .await
        .unwrap();
    let approved = corrections
        .decide(&second_manager(), requested.id, approve())
        .await
        .unwrap();

    assert_eq!(due_of(&state, "r-1").await.status, DebtStatus::Cancelled);
    let new_id = approved.replacement_due_id.clone().expect("replacement");
    let replacement = due_of(&state, &new_id).await;
    assert_eq!(replacement.principal_amount, d("1400.00"));
    assert_eq!(replacement.period, "2026-10");
    assert_eq!(replacement.due_date, due_date);
    assert_eq!(replacement.status, DebtStatus::Pending);
    assert_eq!(
        state
            .inner
            .read()
            .await
            .dues_budget_basis
            .get(&new_id)
            .map(String::as_str),
        Some("7"),
        "the re-issued liability keeps the original's operating budget"
    );
    let listed = corrections.list(SITE).await;
    assert_eq!(listed.len(), 1);
    assert_eq!(listed[0].due_id, "r-1");
    assert_eq!(
        listed[0].replacement_due_id.as_deref(),
        Some(new_id.as_str())
    );
    let (receivable, _, balanced) = receivable_and_advance(&state).await;
    assert!(balanced);
    assert_eq!(receivable, d("1400.00"));
}

#[tokio::test]
// covers: SC-07-09-03, SC-13-12-01
// Backend coverage: SC-13-05-18 late move-out split correction and four-eyes approval.
async fn when_a_paid_month_is_split_then_approval_reissues_both_roles_and_credits_the_excess() {
    let state = fixture().await;
    let mut paid_due = liability("split-1", "1400.00", today());
    paid_due.debtor_type = DebtorType::Tenant;
    paid_due.status = DebtStatus::Paid;
    paid_due.paid_principal = d("1400.00");
    paid_due.total_amount = Decimal::ZERO;
    paid_due.liable_person_id = Some(12);
    let effective_date = NaiveDate::from_ymd_opt(2026, 10, 21).expect("fixture date");
    {
        let mut inner = state.inner.write().await;
        inner.dues.push(paid_due);
        inner
            .dues_budget_basis
            .insert("split-1".to_string(), "budget-split".to_string());
        inner
            .sites
            .iter_mut()
            .find(|site| site.id == SITE)
            .expect("fixture site")
            .proration_enabled = true;
        inner.dues_periods.push(DuesPeriod {
            id: "period-split".to_string(),
            site_id: SITE.to_string(),
            period_name: "2026-10".to_string(),
            due_date: NaiveDate::from_ymd_opt(2026, 10, 15).expect("fixture date"),
            status: DuesPeriodStatus::Active,
            review_status: Default::default(),
            created_at: None,
        });
        inner.unit_occupancies.insert(
            UNIT.to_string(),
            vec![OccupancyHistoryItem {
                id: 80,
                unit_id: 14,
                person_id: 12,
                person_name: "Tenant fixture".to_string(),
                person_phone: None,
                person_email: None,
                role: DebtorType::Tenant,
                start_date: "2026-10-01".to_string(),
                end_date: Some("2026-10-21".to_string()),
                is_active: false,
                exit_balance: Decimal::ZERO,
                notes: None,
                created_at: chrono::DateTime::UNIX_EPOCH,
            }],
        );
    }

    let corrections = CorrectionService::new(&state);
    let requested = OccupancyService::new(state.clone())
        .request_open_period_split(&first_manager(), UNIT, effective_date)
        .await
        .unwrap()
        .expect("move-out requests a split correction");
    assert_eq!(requested.kind, CORRECTION_SPLIT_REISSUE);
    assert_eq!(requested.replacement_shares.len(), 2);
    assert!(requested
        .replacement_shares
        .iter()
        .any(|share| { share.debtor_type == DebtorType::Tenant && share.amount == d("903.23") }));
    assert!(requested
        .replacement_shares
        .iter()
        .any(|share| { share.debtor_type == DebtorType::Owner && share.amount == d("496.77") }));
    assert_eq!(due_of(&state, "split-1").await.status, DebtStatus::Paid);

    let approved = corrections
        .decide(&second_manager(), requested.id, approve())
        .await
        .unwrap();
    assert_eq!(approved.status, REQUEST_APPROVED);
    assert_eq!(approved.advance_credited, Some(d("1400.00")));
    assert_eq!(approved.replacement_due_ids.len(), 2);
    assert_eq!(
        due_of(&state, "split-1").await.status,
        DebtStatus::Cancelled
    );

    let mut replacements = Vec::new();
    for id in &approved.replacement_due_ids {
        replacements.push(due_of(&state, id).await);
    }
    assert_eq!(replacements.len(), 2);
    assert!(replacements.iter().any(|due| {
        due.debtor_type == DebtorType::Tenant && due.principal_amount == d("903.23")
    }));
    assert!(replacements.iter().any(|due| {
        due.debtor_type == DebtorType::Owner && due.principal_amount == d("496.77")
    }));
    {
        let inner = state.inner.read().await;
        assert!(approved.replacement_due_ids.iter().all(|id| {
            inner.dues_budget_basis.get(id).map(String::as_str) == Some("budget-split")
        }));
    }
    // The departed tenant's own share is settled by their payment; the rest is held
    // for them, out of reach of whoever rents the unit next.
    let inner = state.inner.read().await;
    assert_eq!(inner.held_advance_of(UNIT, "12", "TENANT"), d("496.77"));
    assert_eq!(inner.advance_of(UNIT, "TENANT"), Decimal::ZERO);
    assert!(inner.dues.iter().any(|due| {
        due.liable_person_id == Some(12)
            && due.principal_amount == d("903.23")
            && due.status == DebtStatus::Paid
    }));
}

// covers: SC-13-05-18
// Backend coverage: SC-13-05-18 late move-out split correction and later period transfer to owner.
#[tokio::test]
async fn when_tenant_leaves_without_notice_then_split_and_later_accrual_corrections_are_requested()
{
    let state = fixture().await;
    let nov_date = NaiveDate::from_ymd_opt(2026, 11, 10).expect("fixture date");
    let dec_date = NaiveDate::from_ymd_opt(2026, 12, 10).expect("fixture date");
    let mut nov_due = liability("due-nov", "1500.00", nov_date);
    nov_due.period = "2026-11".to_string();
    nov_due.debtor_type = DebtorType::Tenant;

    let mut dec_due = liability("due-dec", "1500.00", dec_date);
    dec_due.period = "2026-12".to_string();
    dec_due.debtor_type = DebtorType::Tenant;

    let effective_date = NaiveDate::from_ymd_opt(2026, 11, 25).expect("fixture date");
    {
        let mut inner = state.inner.write().await;
        inner.dues.push(nov_due);
        inner.dues.push(dec_due);
        inner
            .dues_budget_basis
            .insert("due-nov".to_string(), "b-1".to_string());
        inner
            .dues_budget_basis
            .insert("due-dec".to_string(), "b-1".to_string());
        inner
            .sites
            .iter_mut()
            .find(|site| site.id == SITE)
            .expect("fixture site")
            .proration_enabled = true;
        inner.dues_periods.push(DuesPeriod {
            id: "period-nov".to_string(),
            site_id: SITE.to_string(),
            period_name: "2026-11".to_string(),
            due_date: nov_date,
            status: DuesPeriodStatus::Active,
            review_status: Default::default(),
            created_at: None,
        });
        inner.dues_periods.push(DuesPeriod {
            id: "period-dec".to_string(),
            site_id: SITE.to_string(),
            period_name: "2026-12".to_string(),
            due_date: dec_date,
            status: DuesPeriodStatus::Active,
            review_status: Default::default(),
            created_at: None,
        });
        inner.unit_occupancies.insert(
            UNIT.to_string(),
            vec![OccupancyHistoryItem {
                id: 81,
                unit_id: 14,
                person_id: 12,
                person_name: "Departed Tenant".to_string(),
                person_phone: None,
                person_email: None,
                role: DebtorType::Tenant,
                start_date: "2026-11-01".to_string(),
                end_date: Some("2026-11-25".to_string()),
                is_active: false,
                exit_balance: Decimal::ZERO,
                notes: None,
                created_at: chrono::DateTime::UNIX_EPOCH,
            }],
        );
        let unit_obj = inner
            .units
            .iter_mut()
            .find(|u| u.id == UNIT)
            .expect("unit in fixture");
        unit_obj.owner_user_id = Some("person-42".to_string());
    }

    let corrections = OccupancyService::new(state.clone())
        .request_occupancy_corrections(&first_manager(), UNIT, effective_date)
        .await
        .unwrap();

    assert_eq!(corrections.len(), 2);
    let nov_corr = corrections.iter().find(|c| c.period == "2026-11").unwrap();
    assert_eq!(nov_corr.kind, CORRECTION_SPLIT_REISSUE);
    assert_eq!(nov_corr.replacement_shares.len(), 2);

    let dec_corr = corrections.iter().find(|c| c.period == "2026-12").unwrap();
    assert_eq!(dec_corr.kind, CORRECTION_REISSUE);
    assert_eq!(dec_corr.new_debtor_type.as_deref(), Some("OWNER"));
    assert_eq!(dec_corr.amount, d("1500.00"));

    let correction_service = CorrectionService::new(&state);
    let approved_dec = correction_service
        .decide(&second_manager(), dec_corr.id, approve())
        .await
        .unwrap();
    assert_eq!(approved_dec.status, REQUEST_APPROVED);
    let replacement = due_of(&state, &approved_dec.replacement_due_id.unwrap()).await;
    assert_eq!(replacement.debtor_type, DebtorType::Owner);
    assert_eq!(replacement.principal_amount, d("1500.00"));
    assert_eq!(replacement.liable_person_id, Some(42));
    assert_eq!(replacement.due_date, today());
    assert_eq!(replacement.effective_due_date, Some(today()));

    let approved_nov = correction_service
        .decide(&second_manager(), nov_corr.id, approve())
        .await
        .unwrap();
    assert_eq!(approved_nov.status, REQUEST_APPROVED);
    let mut nov_dues = Vec::new();
    for id in approved_nov.replacement_due_ids {
        nov_dues.push(due_of(&state, &id).await);
    }
    let owner_nov = nov_dues
        .iter()
        .find(|d| d.debtor_type == DebtorType::Owner)
        .unwrap();
    assert_eq!(owner_nov.liable_person_id, Some(42));
    assert_eq!(owner_nov.due_date, today());
    assert_eq!(owner_nov.effective_due_date, Some(today()));
}

// covers: SC-07-11-03
#[tokio::test]
async fn when_a_credit_note_is_approved_then_the_amount_and_the_late_fee_drop_in_proportion() {
    let state = fixture().await;
    let mut due = liability("n-1", "1400.00", today() - Days::new(10));
    due.delay_penalty = d("23.33");
    due.total_amount = d("1423.33");
    push_due(&state, due).await;

    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            request("n-1", "CREDIT_NOTE", Some("700.00"), "budget revision"),
        )
        .await
        .unwrap();
    let approved = corrections
        .decide(&second_manager(), requested.id, approve())
        .await
        .unwrap();

    let reduced = due_of(&state, "n-1").await;
    assert_eq!(reduced.principal_amount, d("700.00"));
    assert_eq!(reduced.delay_penalty, d("11.66"));
    assert_eq!(reduced.total_amount, d("711.66"));
    assert_eq!(approved.penalty_reversed, Some(d("11.67")));
    assert_eq!(approved.advance_credited, Some(Decimal::ZERO));
    let (receivable, _, balanced) = receivable_and_advance(&state).await;
    assert!(balanced);
    // The books value the reduced liability by the live evaluation (700.00 for 10 days =
    // 11.6667 -> 11.67), not by the stored 11.66 of the midpoint split above.
    assert_eq!(receivable, d("711.67"));
}

// covers: SC-07-11-04
#[tokio::test]
async fn when_the_requester_approves_their_own_correction_then_it_is_forbidden_and_nothing_changes()
{
    let state = fixture().await;
    {
        let mut inner = state.inner.write().await;
        inner.users.push(User {
            id: "usr-site-manager-2".to_string(),
            site_id: SITE.to_string(),
            full_name: "Second Manager".to_string(),
            email: "usr-site-manager-2@example.com".to_string(),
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
    push_due(&state, liability("f-1", "1400.00", today())).await;
    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            request("f-1", "CANCEL", None, "wrong unit"),
        )
        .await
        .unwrap();

    let refused = corrections
        .decide(&first_manager(), requested.id, approve())
        .await;
    assert!(matches!(refused, Err(FinanceError::Forbidden(_))));
    assert_eq!(due_of(&state, "f-1").await.status, DebtStatus::Pending);
    assert_eq!(corrections.list(SITE).await[0].status, REQUEST_PENDING);
}

// covers: SC-07-11-05
#[tokio::test]
async fn when_a_credit_note_is_approved_then_the_resident_statement_shows_it_with_the_reason() {
    let state = fixture().await;
    push_due(&state, liability("s-1", "1400.00", today() + Days::new(5))).await;
    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            request("s-1", "CREDIT_NOTE", Some("700.00"), "budget revision"),
        )
        .await
        .unwrap();
    corrections
        .decide(&second_manager(), requested.id, approve())
        .await
        .unwrap();

    let inner = state.inner.read().await;
    let unit = inner.units.iter().find(|u| u.id == UNIT).unwrap();
    let statement = build_statement(&inner, unit, None, today());
    assert_eq!(statement.corrections.len(), 1);
    let line = &statement.corrections[0];
    assert_eq!(line.kind, "CREDIT_NOTE");
    assert_eq!(line.period, "2026-10");
    assert_eq!(line.original_amount, d("1400.00"));
    assert_eq!(line.credited_amount, d("700.00"));
    assert_eq!(line.reason, "budget revision");
}

#[tokio::test]
async fn a_credit_note_beyond_what_was_paid_moves_the_excess_to_the_advance_balance() {
    let state = fixture().await;
    push_due(&state, liability("e-1", "1000.00", today() + Days::new(5))).await;
    pay(&state, "800.00").await;
    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            request("e-1", "CREDIT_NOTE", Some("500.00"), "budget revision"),
        )
        .await
        .unwrap();
    let approved = corrections
        .decide(&second_manager(), requested.id, approve())
        .await
        .unwrap();

    let reduced = due_of(&state, "e-1").await;
    assert_eq!(reduced.principal_amount, d("500.00"));
    assert_eq!(reduced.paid_principal, d("500.00"));
    assert_eq!(reduced.status, DebtStatus::Paid);
    assert_eq!(approved.advance_credited, Some(d("300.00")));
    assert_eq!(
        state.inner.read().await.advance_of(UNIT, "OWNER"),
        d("300.00")
    );
    let (receivable, advance, balanced) = receivable_and_advance(&state).await;
    assert!(balanced);
    assert_eq!(receivable, Decimal::ZERO);
    assert_eq!(advance, d("300.00"));
}

#[tokio::test]
async fn a_cancelled_payment_credit_is_offset_against_the_debtors_other_open_liabilities() {
    let state = fixture().await;
    push_due(&state, liability("o-1", "1400.00", today() + Days::new(5))).await;
    let mut other = liability("o-2", "900.00", today() + Days::new(20));
    other.period = "2026-11".into();
    push_due(&state, other).await;
    pay(&state, "600.00").await;

    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            request("o-1", "CANCEL", None, "duplicate charge"),
        )
        .await
        .unwrap();
    corrections
        .decide(&second_manager(), requested.id, approve())
        .await
        .unwrap();

    let other = due_of(&state, "o-2").await;
    assert_eq!(other.paid_principal, d("600.00"));
    assert_eq!(
        state.inner.read().await.advance_of(UNIT, "OWNER"),
        Decimal::ZERO
    );
}

#[tokio::test]
async fn a_correction_needs_a_reason_and_only_one_may_wait_per_liability() {
    let state = fixture().await;
    push_due(&state, liability("v-1", "1400.00", today())).await;
    let corrections = CorrectionService::new(&state);

    let short = corrections
        .request(&first_manager(), request("v-1", "CANCEL", None, "no"))
        .await;
    assert!(matches!(short, Err(FinanceError::Invalid(_))));
    let credit_without_amount = corrections
        .request(
            &first_manager(),
            request("v-1", "CREDIT_NOTE", None, "budget revision"),
        )
        .await;
    assert!(matches!(
        credit_without_amount,
        Err(FinanceError::Invalid(_))
    ));
    let whole = corrections
        .request(
            &first_manager(),
            request("v-1", "CREDIT_NOTE", Some("1400.00"), "budget revision"),
        )
        .await;
    assert!(matches!(whole, Err(FinanceError::Conflict(_))));

    corrections
        .request(
            &first_manager(),
            request("v-1", "CANCEL", None, "wrong unit"),
        )
        .await
        .unwrap();
    let second = corrections
        .request(
            &second_manager(),
            request("v-1", "CANCEL", None, "wrong unit"),
        )
        .await;
    assert!(matches!(second, Err(FinanceError::Conflict(_))));
}

#[tokio::test]
async fn a_rejected_correction_leaves_the_liability_as_it_was_and_a_cancelled_one_cannot_be_corrected_again(
) {
    let state = fixture().await;
    push_due(&state, liability("x-1", "1400.00", today())).await;
    let corrections = CorrectionService::new(&state);
    let first = corrections
        .request(
            &first_manager(),
            request("x-1", "CANCEL", None, "wrong unit"),
        )
        .await
        .unwrap();
    let rejected = corrections
        .decide(
            &second_manager(),
            first.id,
            DecideRequest {
                approve: false,
                note: Some("the charge is right".into()),
            },
        )
        .await
        .unwrap();
    assert_eq!(rejected.status, REQUEST_REJECTED);
    assert_eq!(due_of(&state, "x-1").await.status, DebtStatus::Pending);

    let again = corrections
        .request(
            &first_manager(),
            request("x-1", "CANCEL", None, "wrong unit"),
        )
        .await
        .unwrap();
    corrections
        .decide(&second_manager(), again.id, approve())
        .await
        .unwrap();
    let after = corrections
        .request(
            &first_manager(),
            request("x-1", "CANCEL", None, "wrong unit"),
        )
        .await;
    assert!(matches!(after, Err(FinanceError::Conflict(_))));
    assert_eq!(corrections.list(SITE).await.len(), 2);
}

#[test]
fn the_credit_note_plan_rounds_the_remaining_late_fee_half_to_even() {
    // 23.33 * 700 / 1400 = 11.665 is a midpoint: HALF_EVEN keeps 11.66 and the
    // reversed share is the remaining 11.67 (before: half away from zero, 11.67 / 11.66).
    let mut due = liability("p-1", "1400.00", today());
    due.delay_penalty = d("23.33");
    let plan = plan_correction(&due, "CREDIT_NOTE", d("700.00")).unwrap();
    assert_eq!(plan.penalty, d("11.66"));
    assert_eq!(plan.penalty_reversed, d("11.67"));
    assert!(!plan.cancel);
    let cancel = plan_correction(&due, "CANCEL", d("1400.00")).unwrap();
    assert!(cancel.cancel);
    assert_eq!(cancel.penalty_reversed, d("23.33"));
}

// covers: SC-05-02-01
#[tokio::test]
async fn approving_the_same_correction_twice_concurrently_applies_it_once() {
    let state = fixture().await;
    push_due(&state, liability("k-1", "1000.00", today() + Days::new(5))).await;
    pay(&state, "800.00").await;
    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            request("k-1", "CREDIT_NOTE", Some("500.00"), "budget revision"),
        )
        .await
        .unwrap();
    let other = manager("usr-site-manager-3");
    let approver = second_manager();
    let (a, b) = tokio::join!(
        corrections.decide(&approver, requested.id, approve()),
        corrections.decide(&other, requested.id, approve()),
    );
    assert_eq!(
        [a.is_ok(), b.is_ok()].iter().filter(|ok| **ok).count(),
        1,
        "exactly one approval wins"
    );
    assert!(matches!(
        a.err().or(b.err()),
        Some(FinanceError::Conflict(_))
    ));
    assert_eq!(due_of(&state, "k-1").await.principal_amount, d("500.00"));
    assert_eq!(
        state.inner.read().await.advance_of(UNIT, "OWNER"),
        d("300.00")
    );

    // A later approval, for example a retry after a failure, changes nothing.
    let again = corrections
        .decide(&second_manager(), requested.id, approve())
        .await;
    assert!(matches!(again, Err(FinanceError::Conflict(_))));
    assert_eq!(
        state.inner.read().await.advance_of(UNIT, "OWNER"),
        d("300.00")
    );
}

/// PostgreSQL round trip (scratch database; see `finance_store_pg_tests`):
/// the three corrections are stored, survive a reload and credit the advance in the database.
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn corrections_round_trip_through_postgresql() {
    let test_db = crate::test_db::create("accrual_corrections").await;
    let pool = test_db.pool.clone();
    // Fixture SQL writes run as the schema owner; the app keeps the runtime pool.
    let owner = test_db.owner.clone();
    let state = AppState::with_pool(Some(pool.clone()));
    {
        let mut inner = state.inner.write().await;
        sitepulse_backend::services::state_sync::load_all_from_db(&pool, &mut inner)
            .await
            .unwrap();
    }
    let (site, unit) = {
        let inner = state.inner.read().await;
        let unit = inner
            .units
            .iter()
            .find(|u| !u.site_id.is_empty())
            .cloned()
            .expect("seeded unit");
        (unit.site_id.clone(), unit.id.clone())
    };
    let first = Caller {
        site_id: site.clone(),
        user_id: "1".into(),
        email: "m@pg".into(),
        role: Role::SiteManager,
        unit_id: None,
    };
    let second = Caller {
        user_id: "990001".into(),
        email: "m2@pg".into(),
        ..first.clone()
    };
    let store = sitepulse_backend::services::finance_store::FinanceStore::new(&state);
    let period = format!("PG-{}", &uuid::Uuid::new_v4().simple().to_string()[..8]);
    let make = |amount: &str, expense: ExpenseType| {
        let mut due = liability("pending", amount, today() + Days::new(20));
        due.unit_id = unit.clone();
        due.period = period.clone();
        due.expense_type = expense;
        due
    };
    let to_cancel = store
        .insert_due(make("1400.00", ExpenseType::OperationalDues))
        .await
        .unwrap()
        .unwrap();
    // Give the original a canonical period key (STORY-07-08) so the re-issue can be
    // checked to carry it over. The scratch label is unique per run, so is the key.
    owner
        .get()
        .await
        .unwrap()
        .execute(
            "UPDATE dues_liabilities SET period_key = period WHERE id = $1",
            &[&to_cancel.id.parse::<i64>().unwrap()],
        )
        .await
        .unwrap();
    // ...and an operating budget as its legal basis (KMK 37).
    let budget: i64 = owner
        .get()
        .await
        .unwrap()
        .query_one(
            "INSERT INTO operating_budgets (site_id, fiscal_year, period_start, period_end, created_by)
             VALUES ($1, 2026, DATE '2026-01-01', DATE '2026-12-31', 'pg-test') RETURNING id",
            &[&site.parse::<i64>().unwrap()],
        )
        .await
        .unwrap()
        .get(0);
    let original_created_at = chrono::DateTime::parse_from_rfc3339("2026-08-15T10:20:00Z")
        .unwrap()
        .to_utc();
    owner
        .get()
        .await
        .unwrap()
        .execute(
            "UPDATE dues_liabilities SET operating_budget_id = $2, created_at = $3 WHERE id = $1",
            &[
                &to_cancel.id.parse::<i64>().unwrap(),
                &budget,
                &original_created_at,
            ],
        )
        .await
        .unwrap();
    {
        let mut inner = state.inner.write().await;
        inner
            .dues_budget_basis
            .insert(to_cancel.id.clone(), budget.to_string());
        inner
            .dues_created_at
            .insert(to_cancel.id.clone(), original_created_at);
    }
    // A cancelled period can be re-issued: the duplicate guard ignores cancelled rows.
    let corrections = CorrectionService::new(&state);
    let mut split_request = request(
        &to_cancel.id,
        "SPLIT_REISSUE",
        None,
        "correct occupancy shares",
    );
    split_request.replacement_shares = vec![
        CorrectionReplacementShare {
            debtor_type: DebtorType::Owner,
            amount: d("600.00"),
            ..Default::default()
        },
        CorrectionReplacementShare {
            debtor_type: DebtorType::Tenant,
            amount: d("600.00"),
            ..Default::default()
        },
    ];
    let requested = corrections.request(&first, split_request).await.unwrap();
    let approved = corrections
        .decide(&second, requested.id, approve())
        .await
        .unwrap();
    assert_eq!(approved.replacement_due_ids.len(), 2);
    for replacement_id in &approved.replacement_due_ids {
        let row = owner
            .get()
            .await
            .unwrap()
            .query_one(
                "SELECT period_key, operating_budget_id, created_at FROM dues_liabilities WHERE id = $1",
                &[&replacement_id.parse::<i64>().unwrap()],
            )
            .await
            .unwrap();
        let carried_key: Option<String> = row.get(0);
        let carried_budget: Option<i64> = row.get(1);
        let carried_created_at: Option<chrono::DateTime<chrono::Utc>> = row.get(2);
        assert_eq!(carried_key.as_deref(), Some(period.as_str()));
        assert_eq!(carried_budget, Some(budget));
        assert_eq!(carried_created_at, Some(original_created_at));
        let inner = state.inner.read().await;
        assert_eq!(
            inner.dues_budget_basis.get(replacement_id),
            Some(&budget.to_string())
        );
        assert_eq!(
            inner.dues_created_at.get(replacement_id),
            Some(&original_created_at)
        );
    }
    let replacement_id = approved.replacement_due_ids[0].clone();
    let surviving_replacement_id = approved.replacement_due_ids[1].clone();

    let credited = corrections
        .request(
            &first,
            request(
                &replacement_id,
                "CREDIT_NOTE",
                Some("200.00"),
                "budget revision",
            ),
        )
        .await
        .unwrap();
    corrections
        .decide(&second, credited.id, approve())
        .await
        .unwrap();

    // Two approvers at once: the correction is claimed in the same transaction as
    // the change, so the advance is credited once.
    let mut paid_due = make("900.00", ExpenseType::OperationalDues);
    paid_due.period = format!("{}b", &period[..9]);
    let paid_due = store.insert_due(paid_due).await.unwrap().unwrap();
    let note = corrections
        .request(
            &first,
            request(&paid_due.id, "CANCEL", None, "duplicate charge"),
        )
        .await
        .unwrap();
    let third = Caller {
        user_id: "990002".into(),
        email: "m3@pg".into(),
        ..first.clone()
    };
    let (x, y) = tokio::join!(
        corrections.decide(&second, note.id, approve()),
        corrections.decide(&third, note.id, approve()),
    );
    assert_eq!([x.is_ok(), y.is_ok()].iter().filter(|ok| **ok).count(), 1);
    let approvals: i64 = owner
        .get()
        .await
        .unwrap()
        .query_one(
            "SELECT count(*) FROM accrual_corrections WHERE id = $1 AND status = 'APPROVED'",
            &[&note.id],
        )
        .await
        .unwrap()
        .get(0);
    assert_eq!(approvals, 1);

    let stored: (String, rust_decimal::Decimal) = {
        let client = owner.get().await.unwrap();
        let row = client
            .query_one(
                "SELECT status, principal_amount FROM dues_liabilities WHERE id = $1::text::bigint",
                &[&replacement_id],
            )
            .await
            .unwrap();
        (row.get(0), row.get(1))
    };
    assert_eq!(stored.1, d("400.00"));
    let cancelled: String = owner
        .get()
        .await
        .unwrap()
        .query_one(
            "SELECT status FROM dues_liabilities WHERE id = $1::text::bigint",
            &[&to_cancel.id],
        )
        .await
        .unwrap()
        .get(0);
    assert_eq!(cancelled, "CANCELLED");

    let mut split_due = make("1400.00", ExpenseType::OperationalDues);
    split_due.debtor_type = DebtorType::Tenant;
    split_due.period = format!("{}s", &period[..9]);
    let split_due = store.insert_due(split_due).await.unwrap().unwrap();
    owner.get()
        .await
        .unwrap()
        .execute(
            "UPDATE dues_liabilities SET period_key = period, paid_amount = 1400, paid_principal = 1400, status = 'PAID' WHERE id = $1::text::bigint",
            &[&split_due.id],
        )
        .await
        .unwrap();
    if let Some(due) = state
        .inner
        .write()
        .await
        .dues
        .iter_mut()
        .find(|due| due.id == split_due.id)
    {
        due.status = DebtStatus::Paid;
        due.paid_principal = d("1400.00");
        due.total_amount = Decimal::ZERO;
    }
    let split = corrections
        .request(
            &first,
            RequestCorrectionRequest {
                due_id: split_due.id.clone(),
                kind: CORRECTION_SPLIT_REISSUE.to_string(),
                amount: None,
                due_date: None,
                debtor_type: None,
                replacement_shares: vec![
                    CorrectionReplacementShare {
                        debtor_type: DebtorType::Tenant,
                        amount: d("903.23"),
                        ..Default::default()
                    },
                    CorrectionReplacementShare {
                        debtor_type: DebtorType::Owner,
                        amount: d("496.77"),
                        ..Default::default()
                    },
                ],
                reason: "Move-out changed the responsible days".to_string(),
            },
        )
        .await
        .unwrap();
    let split_approved = corrections
        .decide(&second, split.id, approve())
        .await
        .unwrap();
    assert_eq!(split_approved.replacement_due_ids.len(), 2);
    assert_eq!(split_approved.advance_credited, Some(d("1400.00")));
    let replacements: i64 = owner
        .get()
        .await
        .unwrap()
        .query_one(
            "SELECT count(*) FROM dues_liabilities WHERE id = ANY($1::bigint[])",
            &[&split_approved
                .replacement_due_ids
                .iter()
                .filter_map(|id| id.parse::<i64>().ok())
                .collect::<Vec<_>>()],
        )
        .await
        .unwrap()
        .get(0);
    assert_eq!(replacements, 2);

    // A reload brings back both the corrections and the cancelled liability,
    // so closed-year books keep its original accrual date and late fees (#2172).
    let reloaded = AppState::with_pool(Some(pool.clone()));
    {
        let mut inner = reloaded.inner.write().await;
        sitepulse_backend::services::state_sync::load_all_from_db(&pool, &mut inner)
            .await
            .unwrap();
    }
    let listed = CorrectionService::new(&reloaded).list(&site).await;
    assert!(listed
        .iter()
        .any(|c| c.id == approved.id && c.status == REQUEST_APPROVED));
    assert!(listed
        .iter()
        .any(|c| c.id == credited.id && c.penalty_reversed == Some(Decimal::ZERO)));
    let reloaded_cancelled = reloaded
        .inner
        .read()
        .await
        .dues
        .iter()
        .find(|due| due.id == to_cancel.id)
        .cloned()
        .expect("a cancelled liability must be preserved on reload");
    assert_eq!(reloaded_cancelled.status, DebtStatus::Cancelled);
    assert_eq!(reloaded_cancelled.total_amount, Decimal::ZERO);
    let expected_accrual_date = match sitepulse_domain::domain::billing_period::BillingPeriod::parse(
        &reloaded_cancelled.period,
    ) {
        Ok(period) => reloaded_cancelled
            .due_date
            .clamp(period.first_day(), period.last_day()),
        Err(_) => reloaded_cancelled.due_date,
    };
    let reloaded_journal = AccountingService::new(&reloaded)
        .journal(&site, None, None)
        .await;
    let accrual_entry = reloaded_journal
        .iter()
        .find(|entry| entry.source == "ACCRUAL" && entry.reference == to_cancel.id)
        .expect("cancelled liability retains its original ACCRUAL journal entry");
    assert_eq!(accrual_entry.date, expected_accrual_date);
    assert_eq!(
        reloaded
            .inner
            .read()
            .await
            .dues_created_at
            .get(&surviving_replacement_id)
            .copied(),
        Some(original_created_at)
    );
    let tb = AccountingService::new(&reloaded)
        .trial_balance(&site, None, None)
        .await;
    assert!(tb.balanced);
    test_db.drop_db().await;
}

// covers: SC-07-11-10
// covers: SC-07-11-11
// covers: SC-07-11-12
#[tokio::test]
async fn sole_manager_self_approves_correction_with_step_up_even_with_auditor_but_not_with_accountant_or_second_manager(
) {
    let state = fixture().await;
    {
        let mut inner = state.inner.write().await;
        // Keep a single active manager on the site and remove any accountant.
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
        // Add an auditor: auditors do not have AdjustmentApprove, so SM-5 still applies.
        inner.users.push(User {
            id: "site-auditor".to_string(),
            site_id: SITE.to_string(),
            full_name: "Site Auditor".to_string(),
            email: "auditor@example.com".to_string(),
            phone: String::new(),
            password_hash: Some("h".to_string()),
            role: Role::Auditor,
            must_change_password: false,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: None,
        });
    }
    push_due(&state, liability("sm5-1", "1400.00", today())).await;
    let solo = manager("solo-mgr");
    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(&solo, request("sm5-1", "CANCEL", None, "duplicate accrual"))
        .await
        .unwrap();

    // Without step-up, self-approval is refused with StepUp (and HTTP STEP_UP_REQUIRED).
    let without_step_up = corrections
        .decide_with_step_up(&solo, requested.id, approve(), false)
        .await;
    assert!(matches!(without_step_up, Err(FinanceError::StepUp(_))));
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
        request_id: "sm5-step-up-http".to_string(),
        stepped_up: false,
    };
    let (status, axum::Json(body)) = sitepulse_backend::handlers::decide_correction(
        axum::extract::State(state.clone()),
        auth_ctx,
        axum::extract::Path(requested.id),
        axum::Json(approve()),
    )
    .await
    .unwrap_err();
    assert_eq!(status, axum::http::StatusCode::FORBIDDEN);
    assert_eq!(body["error"]["code"], "STEP_UP_REQUIRED");

    // With step-up, sole manager self-approves even when an auditor is present.
    let approved = corrections
        .decide_with_step_up(&solo, requested.id, approve(), true)
        .await
        .unwrap();
    assert_eq!(approved.status, REQUEST_APPROVED);
    assert!(approved.self_approved);

    // Part 5 of the year-end pack lists the self-approved correction.
    {
        let year = chrono::Datelike::year(&today());
        let mut inner = state.inner.write().await;
        inner.fiscal_years.push(FiscalYearRecord {
            id: format!("fy-{year}"),
            site_id: SITE.to_string(),
            year,
            start_month: 1,
            start_date: NaiveDate::from_ymd_opt(year, 1, 1).unwrap(),
            end_date: NaiveDate::from_ymd_opt(year, 12, 31).unwrap(),
            state: sitepulse_backend::domain::fiscal_year::FiscalYearState::Closing,
            snapshot_voided: false,
            audit_signature_voided: false,
            rejection_flag: false,
        });
    }
    let snapshot = sitepulse_backend::services::fiscal_year_pack_service::capture_year_snapshot(
        &state,
        SITE,
        chrono::Datelike::year(&today()),
        &solo.actor(),
        state.now(),
        FiscalYearSnapshotStatus::Draft,
    )
    .await
    .unwrap();
    let corr_event = snapshot
        .adjustments_and_reopens
        .iter()
        .find(|e| e.reference_id == approved.id.to_string())
        .expect("self-approved correction in Part 5");
    assert!(corr_event.self_approved);

    // Adding a second active manager blocks self-approval even with step-up.
    push_due(&state, liability("sm5-2", "1400.00", today())).await;
    let req2 = corrections
        .request(&solo, request("sm5-2", "CANCEL", None, "another error"))
        .await
        .unwrap();
    {
        let mut inner = state.inner.write().await;
        inner.users.push(User {
            id: "second-mgr".to_string(),
            site_id: SITE.to_string(),
            full_name: "Second Manager".to_string(),
            email: "second-mgr@example.com".to_string(),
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
    let blocked_by_second = corrections
        .decide_with_step_up(&solo, req2.id, approve(), true)
        .await;
    assert!(matches!(blocked_by_second, Err(FinanceError::Forbidden(_))));

    // Removing the second manager but adding an accountant also blocks self-approval.
    {
        let mut inner = state.inner.write().await;
        inner.users.retain(|u| u.id != "second-mgr");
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
    let blocked_by_acc = corrections
        .decide_with_step_up(&solo, req2.id, approve(), true)
        .await;
    assert!(matches!(blocked_by_acc, Err(FinanceError::Forbidden(_))));
}

#[tokio::test]
async fn when_sole_manager_also_has_a_person_card_then_correction_self_approves_with_step_up() {
    let state = fixture().await;
    {
        let mut inner = state.inner.write().await;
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
            person_id: Some(77),
        });
        inner.users.push(User {
            id: "person-77".to_string(),
            site_id: SITE.to_string(),
            full_name: "Solo Manager".to_string(),
            email: "solo-mgr@example.com".to_string(),
            phone: String::new(),
            password_hash: None,
            role: Role::SiteManager,
            must_change_password: false,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: Some(77),
        });
    }
    push_due(&state, liability("sm5-pc-1", "1400.00", today())).await;
    let solo = manager("solo-mgr");
    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &solo,
            request("sm5-pc-1", "CANCEL", None, "duplicate accrual"),
        )
        .await
        .unwrap();

    let views = sitepulse_backend::services::approval_views::correction_views(
        &state,
        &solo,
        vec![requested.clone()],
    )
    .await;
    assert!(views[0].caller_can_approve);
    assert!(matches!(
        corrections
            .decide_with_step_up(&solo, requested.id, approve(), false)
            .await,
        Err(FinanceError::StepUp(_))
    ));
    let approved = corrections
        .decide_with_step_up(&solo, requested.id, approve(), true)
        .await
        .unwrap();
    assert_eq!(approved.status, REQUEST_APPROVED);
    assert!(approved.self_approved);
}

fn tenant_span(id: i64, person_id: i64, start: &str, end: Option<&str>) -> OccupancyHistoryItem {
    OccupancyHistoryItem {
        id,
        unit_id: 14,
        person_id,
        person_name: format!("Tenant {person_id}"),
        person_phone: None,
        person_email: None,
        role: DebtorType::Tenant,
        start_date: start.to_string(),
        end_date: end.map(str::to_string),
        is_active: end.is_none(),
        exit_balance: Decimal::ZERO,
        notes: None,
        created_at: chrono::DateTime::UNIX_EPOCH,
    }
}

/// November billed to tenant 12, who has moved out on the returned day.
async fn moved_out_tenant() -> (AppState, NaiveDate) {
    let state = fixture().await;
    let mut due = liability("nov", "1500.00", today());
    due.period = "2026-11".to_string();
    due.debtor_type = DebtorType::Tenant;
    due.liable_person_id = Some(12);
    let moved_on = NaiveDate::from_ymd_opt(2026, 11, 19).expect("fixture date");
    {
        let mut inner = state.inner.write().await;
        inner.dues.push(due);
        inner
            .sites
            .iter_mut()
            .find(|site| site.id == SITE)
            .expect("fixture site")
            .proration_enabled = true;
        inner.dues_periods.push(DuesPeriod {
            id: "period-nov".to_string(),
            site_id: SITE.to_string(),
            period_name: "2026-11".to_string(),
            due_date: today(),
            status: DuesPeriodStatus::Active,
            review_status: Default::default(),
            created_at: None,
        });
        inner.unit_occupancies.insert(
            UNIT.to_string(),
            vec![tenant_span(1, 12, "2026-01-01", Some("2026-11-19"))],
        );
    }
    (state, moved_on)
}

// covers: SC-07-09-12
#[tokio::test]
async fn a_same_day_move_in_replaces_the_move_outs_pending_split_with_the_new_tenants_share() {
    let (state, moved_on) = moved_out_tenant().await;
    let occupancy = OccupancyService::new(state.clone());
    let after_move_out = occupancy
        .request_occupancy_corrections(&first_manager(), UNIT, moved_on)
        .await
        .unwrap();
    assert_eq!(after_move_out.len(), 1);

    state
        .inner
        .write()
        .await
        .unit_occupancies
        .get_mut(UNIT)
        .expect("history")
        .push(tenant_span(2, 33, "2026-11-19", None));
    let after_move_in = occupancy
        .request_occupancy_corrections(&first_manager(), UNIT, moved_on)
        .await
        .unwrap();

    let shares: Vec<_> = after_move_in[0]
        .replacement_shares
        .iter()
        .map(|share| (share.debtor_type, share.liable_person_id, share.amount))
        .collect();
    assert_eq!(
        shares,
        vec![
            (DebtorType::Tenant, Some(12), d("900.00")),
            (DebtorType::Tenant, Some(33), d("600.00")),
        ]
    );
    let listed = CorrectionService::new(&state).list(SITE).await;
    let pending: Vec<_> = listed.iter().filter(|c| c.status == "PENDING").collect();
    assert_eq!(pending.len(), 1);
    assert_eq!(pending[0].id, after_move_in[0].id);
    assert!(listed.iter().all(|c| c.occupancy_origin));
}

// covers: SC-07-09-12
#[tokio::test]
async fn a_persons_correction_worded_like_an_occupancy_one_is_not_withdrawn() {
    let (state, moved_on) = moved_out_tenant().await;
    let service = CorrectionService::new(&state);
    let by_hand = service
        .request(
            &first_manager(),
            request(
                "nov",
                "CANCEL",
                None,
                "Occupancy changed during open period 2026-11",
            ),
        )
        .await
        .unwrap();
    assert!(!by_hand.occupancy_origin);

    OccupancyService::new(state.clone())
        .request_occupancy_corrections(&first_manager(), UNIT, moved_on)
        .await
        .unwrap();

    let listed = service.list(SITE).await;
    assert_eq!(listed.len(), 1);
    assert_eq!(listed[0].status, "PENDING");
}

fn person(id: i64, name: &str) -> User {
    User {
        id: format!("person-{id}"),
        site_id: SITE.to_string(),
        full_name: name.to_string(),
        email: format!("person-{id}@example.com"),
        phone: String::new(),
        password_hash: None,
        role: Role::HomeResident,
        must_change_password: false,
        auth_provider: AuthProvider::Local,
        google_sub: None,
        avatar_url: None,
        created_at: chrono::DateTime::UNIX_EPOCH,
        person_id: Some(id),
    }
}

// An approved card keeps the names, the Turkish reason and shows debts, not ids (#2115).
// covers: SC-07-11-98
#[tokio::test]
async fn an_approved_split_card_names_the_people_and_its_new_debts() {
    let state = fixture().await;
    {
        let mut inner = state.inner.write().await;
        inner.users.push(person(501, "Eski Malik"));
        inner.users.push(person(502, "Yeni Kiraci"));
        let unit = inner.units.iter_mut().find(|u| u.id == UNIT).unwrap();
        unit.tenant_user_id = Some("person-502".to_string());
    }
    push_due(&state, liability("card-1", "1000.00", today())).await;
    let mut split = request(
        "card-1",
        CORRECTION_SPLIT_REISSUE,
        None,
        "Title transfer effective 2026-11-19 splits period 2026-11",
    );
    split.replacement_shares = vec![
        CorrectionReplacementShare {
            debtor_type: DebtorType::Owner,
            amount: d("400.00"),
            liable_person_id: Some(501),
            due_date: None,
        },
        CorrectionReplacementShare {
            debtor_type: DebtorType::Tenant,
            amount: d("600.00"),
            liable_person_id: None,
            due_date: None,
        },
    ];
    let service = CorrectionService::new(&state);
    let requested = service.request(&first_manager(), split).await.unwrap();
    let pending = sitepulse_backend::services::approval_views::correction_view(
        &state,
        &first_manager(),
        requested.clone(),
    )
    .await;
    assert_eq!(pending.share_names, ["Eski Malik", "Yeni Kiraci"]);

    let approved = service
        .decide(&second_manager(), requested.id, approve())
        .await
        .unwrap();
    let card = sitepulse_backend::services::approval_views::correction_view(
        &state,
        &second_manager(),
        approved,
    )
    .await;

    assert!(card.correction.reason.starts_with("Tapu devri"));
    assert!(card.correction.reason.contains("19.11.2026"));
    assert_ne!(card.correction.requested_by, first_manager().actor());
    assert_eq!(card.share_names[0], "Eski Malik");
    let debts: Vec<(DebtorType, Decimal)> = card
        .new_debts
        .iter()
        .map(|debt| (debt.debtor_type, debt.amount))
        .collect();
    assert_eq!(
        debts,
        [
            (DebtorType::Owner, d("400.00")),
            (DebtorType::Tenant, d("600.00"))
        ]
    );
    assert_eq!(card.new_debts[0].debtor_name, "Eski Malik");
}

// A split card states what each owner will owe, including the late fee the seller keeps.
// covers: SC-07-11-96
#[tokio::test]
async fn a_split_card_shows_each_owners_debt_including_the_late_fee() {
    let state = fixture().await;
    {
        let mut inner = state.inner.write().await;
        inner.users.push(person(501, "Eski Malik"));
        inner.users.push(person(502, "Yeni Malik"));
    }
    let mut due = liability("card-fee", "1500.00", today());
    due.delay_penalty = d("22.50");
    due.total_amount = d("1522.50");
    due.liable_person_id = Some(501);
    push_due(&state, due).await;
    let mut split = request(
        "card-fee",
        CORRECTION_SPLIT_REISSUE,
        None,
        "Title transfer effective 2026-11-19 splits period 2026-11",
    );
    split.replacement_shares = vec![
        CorrectionReplacementShare {
            debtor_type: DebtorType::Owner,
            amount: d("900.00"),
            liable_person_id: Some(501),
            due_date: None,
        },
        CorrectionReplacementShare {
            debtor_type: DebtorType::Owner,
            amount: d("600.00"),
            liable_person_id: Some(502),
            due_date: None,
        },
    ];
    let service = CorrectionService::new(&state);
    let requested = service.request(&first_manager(), split).await.unwrap();
    assert_eq!(requested.principal_before, Some(d("1500.00")));
    assert_eq!(requested.penalty_before, Some(d("22.50")));
    let closed = service
        .decide(&second_manager(), requested.id, approve())
        .await
        .unwrap();
    let card = sitepulse_backend::services::approval_views::correction_view(
        &state,
        &second_manager(),
        closed,
    )
    .await;

    assert_eq!(card.new_debts.len(), 2);
    assert_eq!(card.new_debts[0].debtor_name, "Eski Malik");
    assert_eq!(card.new_debts[0].amount, d("900.00"));
    assert_eq!(card.new_debts[0].late_fee, d("13.50"));
    assert_eq!(card.new_debts[1].debtor_name, "Yeni Malik");
    assert_eq!(card.new_debts[1].amount, d("600.00"));
    assert_eq!(card.new_debts[1].late_fee, Decimal::ZERO);
}

// covers: SC-07-11-20
#[tokio::test]
async fn when_a_credit_noted_liability_is_cancelled_then_the_books_take_the_credit_note_off_once() {
    let state = fixture().await;
    let mut due = liability("n-c", "1400.00", today() - Days::new(10));
    due.delay_penalty = d("23.33");
    due.total_amount = d("1423.33");
    push_due(&state, due).await;
    let corrections = CorrectionService::new(&state);
    for (kind, amount) in [("CREDIT_NOTE", Some("700.00")), ("CANCEL", None)] {
        let requested = corrections
            .request(
                &first_manager(),
                request("n-c", kind, amount, "budget revision"),
            )
            .await
            .unwrap();
        corrections
            .decide(&second_manager(), requested.id, approve())
            .await
            .unwrap();
    }

    let tb = AccountingService::new(&state)
        .trial_balance(SITE, None, None)
        .await;
    assert!(tb.balanced);
    for code in ["120", "600", "642"] {
        let balance: Decimal = tb
            .rows
            .iter()
            .filter(|r| r.account_code == code)
            .map(|r| r.balance)
            .sum();
        assert_eq!(balance, Decimal::ZERO, "account {code}");
    }
}

// covers: SC-07-11-21
#[tokio::test]
async fn when_a_written_off_and_waived_liability_is_cancelled_then_the_books_keep_only_the_expense()
{
    let state = fixture().await;
    let mut due = liability("n-w", "1400.00", today() - Days::new(10));
    due.delay_penalty = d("23.33");
    due.total_amount = d("1423.33");
    push_due(&state, due).await;
    let plans = PlanService::new(&state);
    for (kind, amount) in [
        ("PRINCIPAL_WRITE_OFF", "500.00"),
        ("PENALTY_WAIVER", "10.00"),
    ] {
        let requested = plans
            .request_adjustment(
                &first_manager(),
                RequestAdjustmentRequest {
                    due_id: "n-w".into(),
                    kind: kind.into(),
                    amount: Some(d(amount)),
                    reason: "board decision".into(),
                },
                "MANUAL",
            )
            .await
            .unwrap();
        plans
            .decide_adjustment(&second_manager(), requested.id, approve())
            .await
            .unwrap();
    }
    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            request("n-w", "CANCEL", None, "duplicate charge"),
        )
        .await
        .unwrap();
    corrections
        .decide(&second_manager(), requested.id, approve())
        .await
        .unwrap();

    let tb = AccountingService::new(&state)
        .trial_balance(SITE, None, None)
        .await;
    assert!(tb.balanced);
    // The write-off and the waiver stay as expenses, matched by the revenue
    // they forgave; the receivable is closed.
    for (code, expected) in [
        ("120", "0"),
        ("600", "500.00"),
        ("642", "10.00"),
        ("653", "10.00"),
        ("689", "500.00"),
    ] {
        let balance: Decimal = tb
            .rows
            .iter()
            .filter(|r| r.account_code == code)
            .map(|r| r.balance)
            .sum();
        assert_eq!(balance, d(expected), "account {code}");
    }
}

#[tokio::test]
// covers: SC-07-11-02
async fn when_a_tenant_change_is_split_then_the_new_share_starts_at_approval_without_late_fee() {
    let state = fixture().await;
    let due_date = today() - Days::new(10);
    let mut due = liability("split-tenant", "1500.00", due_date);
    due.debtor_type = DebtorType::Tenant;
    due.liable_person_id = Some(2);
    due.delay_penalty = d("22.50");
    due.total_amount = d("1522.50");
    push_due(&state, due).await;

    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            RequestCorrectionRequest {
                due_id: "split-tenant".into(),
                kind: CORRECTION_SPLIT_REISSUE.into(),
                amount: None,
                due_date: None,
                debtor_type: None,
                replacement_shares: vec![
                    CorrectionReplacementShare {
                        debtor_type: DebtorType::Tenant,
                        amount: d("900.00"),
                        liable_person_id: Some(2),
                        due_date: None,
                    },
                    CorrectionReplacementShare {
                        debtor_type: DebtorType::Tenant,
                        amount: d("600.00"),
                        liable_person_id: Some(3),
                        due_date: None,
                    },
                ],
                reason: "Tenant changed mid-month".into(),
            },
        )
        .await
        .unwrap();
    let approved = corrections
        .decide(&second_manager(), requested.id, approve())
        .await
        .unwrap();
    assert_eq!(approved.replacement_due_ids.len(), 2);
    let mut old_share = None;
    let mut new_share = None;
    for id in &approved.replacement_due_ids {
        let share = due_of(&state, id).await;
        if share.liable_person_id == Some(2) {
            old_share = Some(share);
        } else if share.liable_person_id == Some(3) {
            new_share = Some(share);
        }
    }
    let old_share = old_share.expect("old tenant share");
    let new_share = new_share.expect("new tenant share");
    assert_eq!(old_share.principal_amount, d("900.00"));
    assert_eq!(old_share.due_date, due_date);
    assert_eq!(old_share.effective_due_date, Some(due_date));
    assert_eq!(old_share.delay_penalty, d("13.50"));
    assert_eq!(new_share.principal_amount, d("600.00"));
    assert_eq!(new_share.due_date, due_date);
    assert_eq!(new_share.effective_due_date, Some(today()));
    assert_eq!(new_share.delay_penalty, Decimal::ZERO);
    assert_eq!(new_share.status, DebtStatus::Pending);
}

#[tokio::test]
// covers: SC-07-11-01
async fn when_a_paid_charge_is_cancelled_then_statement_keeps_it_and_shows_the_advance_credit() {
    let state = fixture().await;
    push_due(
        &state,
        liability("cancel-stmt", "1250.50", today() - Days::new(20)),
    )
    .await;
    pay(&state, "500.00").await;
    let corrections = CorrectionService::new(&state);
    let requested = corrections
        .request(
            &first_manager(),
            request("cancel-stmt", "CANCEL", None, "charge cancelled"),
        )
        .await
        .unwrap();
    corrections
        .decide(&second_manager(), requested.id, approve())
        .await
        .unwrap();
    let inner = state.inner.read().await;
    let unit = inner
        .units
        .iter()
        .find(|u| u.id == UNIT)
        .expect("fixture unit")
        .clone();
    let statement = build_statement(&inner, &unit, None, today());
    let entry = statement.debtors[0]
        .timeline
        .iter()
        .find(|entry| entry.due_id == "cancel-stmt")
        .expect("cancelled charge stays in the timeline");
    assert!(entry.cancelled);
    assert_eq!(entry.outstanding, Decimal::ZERO);
    assert_eq!(entry.paid, d("500.00"));
    assert!(
        statement
            .advance_credits
            .iter()
            .any(|credit| credit.amount == d("500.00") && credit.reference.starts_with("KOR-")),
        "{:?}",
        statement.advance_credits
    );
}
