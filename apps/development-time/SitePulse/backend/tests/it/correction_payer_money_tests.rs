//! Issue #2254: the excess a correction credits belongs to the person who paid,
//! never to whoever holds the role next (in-memory; the PostgreSQL round trip is in
//! `db_occupancy_transitions_tests`).

use chrono::NaiveDate;
use rust_decimal::Decimal;
use sitepulse_backend::authorization::AuthzContext;
use sitepulse_backend::models::*;
use sitepulse_backend::services::correction_service::CorrectionService;
use sitepulse_backend::services::finance_common::Caller;
use sitepulse_backend::services::PaymentTrackingService;
use sitepulse_backend::state::AppState;

const SITE: &str = "site-1";
const UNIT: &str = "d-14";
const LEAVER: i64 = 12;
const NEWCOMER: i64 = 22;

fn d(s: &str) -> Decimal {
    Decimal::from_str_exact(s).expect("decimal")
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

fn manager_context() -> AuthzContext {
    let token = sitepulse_backend::auth::issue_token(
        "usr-site-manager-1",
        "",
        Role::SiteManager,
        SITE,
        None,
    )
    .expect("token");
    let mut claims = sitepulse_backend::auth::verify_token(&token).expect("claims");
    claims.role = Role::SiteManager;
    claims.site_id = SITE.to_string();
    AuthzContext {
        claims,
        permissions: Permission::permissions_for_role(Role::SiteManager),
        request_id: "correction-payer-money-test".to_string(),
        stepped_up: false,
    }
}

/// Unit A-14 with no money on it, currently held in `role` by `current`.
async fn fixture(role: DebtorType, current: i64) -> AppState {
    let state = AppState::new_with_test_fixtures();
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.advance_balances.clear();
        inner.payment_receipts.clear();
        inner.payment_entries.clear();
        inner.unit_occupancies.remove(UNIT);
        let unit = inner
            .units
            .iter_mut()
            .find(|unit| unit.id == UNIT)
            .expect("fixture unit");
        match role {
            DebtorType::Owner => unit.owner_user_id = Some(format!("person-{current}")),
            _ => unit.tenant_user_id = Some(format!("person-{current}")),
        }
    }
    state
}

/// A monthly liability of `person`, of which `paid` has been paid.
async fn push_due(
    state: &AppState,
    id: &str,
    role: DebtorType,
    person: i64,
    amount: &str,
    paid: &str,
) {
    let due_date = NaiveDate::from_ymd_opt(2099, 1, 15).expect("fixture date");
    let status = if d(paid) == d(amount) {
        DebtStatus::Paid
    } else {
        DebtStatus::Pending
    };
    state.inner.write().await.dues.push(DuesLiability {
        id: id.to_string(),
        unit_id: UNIT.to_string(),
        period: "2026-10".to_string(),
        principal_amount: d(amount),
        delay_penalty: Decimal::ZERO,
        total_amount: d(amount) - d(paid),
        due_date,
        status,
        paid_principal: d(paid),
        paid_penalty: Decimal::ZERO,
        debtor_type: role,
        expense_type: ExpenseType::OperationalDues,
        penalty_accrued_through: None,
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: Some(person),
    });
}

/// Requests and four-eyes approves a correction of `due_id`.
async fn correct(
    state: &AppState,
    due_id: &str,
    kind: &str,
    amount: Option<&str>,
    shares: &[(DebtorType, i64, &str)],
) -> AccrualCorrection {
    let service = CorrectionService::new(state);
    let requested = service
        .request(
            &manager("usr-site-manager-1"),
            RequestCorrectionRequest {
                due_id: due_id.to_string(),
                kind: kind.to_string(),
                amount: amount.map(d),
                due_date: None,
                debtor_type: None,
                replacement_shares: shares
                    .iter()
                    .map(|(role, person, amount)| CorrectionReplacementShare {
                        debtor_type: *role,
                        amount: d(amount),
                        liable_person_id: Some(*person),
                        due_date: None,
                    })
                    .collect(),
                reason: "occupant changed".to_string(),
            },
        )
        .await
        .expect("request correction");
    service
        .decide(
            &manager("usr-site-manager-2"),
            requested.id,
            DecideRequest {
                approve: true,
                note: None,
            },
        )
        .await
        .expect("approve correction")
}

/// Outstanding amount of everything `person` still owes on the unit.
async fn owes(state: &AppState, person: i64) -> Decimal {
    state
        .inner
        .read()
        .await
        .dues
        .iter()
        .filter(|due| due.unit_id == UNIT && due.status.is_collectable())
        .filter(|due| due.liable_person_id == Some(person))
        .map(|due| due.principal_amount - due.paid_principal)
        .sum()
}

/// `(role bucket, leaver's hold, newcomer's hold)`.
async fn advances(state: &AppState, role: &str) -> (Decimal, Decimal, Decimal) {
    let inner = state.inner.read().await;
    (
        inner.advance_of(UNIT, role),
        inner.held_advance_of(UNIT, &LEAVER.to_string(), role),
        inner.held_advance_of(UNIT, &NEWCOMER.to_string(), role),
    )
}

// covers: SC-07-09-03, SC-07-09-13, SC-08-03-05
#[tokio::test]
async fn when_a_paid_month_is_split_after_a_tenant_change_then_the_excess_stays_with_the_payer() {
    let state = fixture(DebtorType::Tenant, NEWCOMER).await;
    push_due(
        &state,
        "m",
        DebtorType::Tenant,
        LEAVER,
        "1522.50",
        "1522.50",
    )
    .await;

    let approved = correct(
        &state,
        "m",
        CORRECTION_SPLIT_REISSUE,
        None,
        &[
            (DebtorType::Tenant, LEAVER, "913.50"),
            (DebtorType::Tenant, NEWCOMER, "609.00"),
        ],
    )
    .await;

    assert_eq!(approved.advance_credited, Some(d("1522.50")));
    assert_eq!(owes(&state, LEAVER).await, Decimal::ZERO);
    assert_eq!(owes(&state, NEWCOMER).await, d("609.00"));
    assert_eq!(
        advances(&state, "TENANT").await,
        (Decimal::ZERO, d("609.00"), Decimal::ZERO)
    );

    // Reversing the automatic mahsup gives the money back to the person.
    let virman = state
        .inner
        .read()
        .await
        .payment_receipts
        .iter()
        .find(|r| r.payment_channel == PaymentChannel::InterLedger)
        .map(|r| r.receipt_number.clone())
        .expect("mahsup receipt");
    PaymentTrackingService::new(state.clone())
        .reverse_payment(
            ReversePaymentRequest {
                site_id: Some(SITE.to_string()),
                receipt: virman,
                reason: "test reversal".to_string(),
            },
            &manager_context(),
        )
        .await
        .expect("reverse");
    assert_eq!(owes(&state, LEAVER).await, d("913.50"));
    assert_eq!(
        advances(&state, "TENANT").await,
        (Decimal::ZERO, d("1522.50"), Decimal::ZERO)
    );
}

// covers: SC-07-09-13
#[tokio::test]
async fn when_a_sale_splits_the_sellers_paid_month_then_the_buyer_owes_their_own_share() {
    let state = fixture(DebtorType::Owner, NEWCOMER).await;
    push_due(&state, "m", DebtorType::Owner, LEAVER, "1500.00", "1500.00").await;

    correct(
        &state,
        "m",
        CORRECTION_SPLIT_REISSUE,
        None,
        &[
            (DebtorType::Owner, LEAVER, "500.00"),
            (DebtorType::Owner, NEWCOMER, "1000.00"),
        ],
    )
    .await;

    assert_eq!(owes(&state, LEAVER).await, Decimal::ZERO);
    assert_eq!(owes(&state, NEWCOMER).await, d("1000.00"));
    assert_eq!(
        advances(&state, "OWNER").await,
        (Decimal::ZERO, d("1000.00"), Decimal::ZERO)
    );
}

// covers: SC-07-09-13
#[tokio::test]
async fn when_a_departed_tenants_part_paid_charge_is_cancelled_then_the_newcomer_gets_nothing() {
    let state = fixture(DebtorType::Tenant, NEWCOMER).await;
    push_due(
        &state,
        "old",
        DebtorType::Tenant,
        LEAVER,
        "900.00",
        "400.00",
    )
    .await;
    push_due(
        &state,
        "new",
        DebtorType::Tenant,
        NEWCOMER,
        "700.00",
        "0.00",
    )
    .await;

    correct(&state, "old", CORRECTION_CANCEL, None, &[]).await;

    assert_eq!(owes(&state, LEAVER).await, Decimal::ZERO);
    assert_eq!(owes(&state, NEWCOMER).await, d("700.00"));
    assert_eq!(
        advances(&state, "TENANT").await,
        (Decimal::ZERO, d("400.00"), Decimal::ZERO)
    );
}

// covers: SC-07-09-13
#[tokio::test]
async fn when_a_departed_tenant_paid_less_than_their_share_then_all_of_it_counts_for_them() {
    let state = fixture(DebtorType::Tenant, NEWCOMER).await;
    push_due(&state, "m", DebtorType::Tenant, LEAVER, "1500.00", "600.00").await;

    correct(
        &state,
        "m",
        CORRECTION_SPLIT_REISSUE,
        None,
        &[
            (DebtorType::Tenant, LEAVER, "900.00"),
            (DebtorType::Tenant, NEWCOMER, "600.00"),
        ],
    )
    .await;

    assert_eq!(owes(&state, LEAVER).await, d("300.00"));
    assert_eq!(owes(&state, NEWCOMER).await, d("600.00"));
    assert_eq!(
        advances(&state, "TENANT").await,
        (Decimal::ZERO, Decimal::ZERO, Decimal::ZERO)
    );
}

// covers: SC-07-09-13
#[tokio::test]
async fn when_the_payer_still_rents_the_unit_then_the_excess_stays_their_role_advance() {
    let state = fixture(DebtorType::Tenant, LEAVER).await;
    push_due(&state, "m", DebtorType::Tenant, LEAVER, "900.00", "400.00").await;
    push_due(&state, "next", DebtorType::Tenant, LEAVER, "100.00", "0.00").await;

    correct(&state, "m", CORRECTION_CANCEL, None, &[]).await;

    assert_eq!(owes(&state, LEAVER).await, Decimal::ZERO);
    assert_eq!(
        advances(&state, "TENANT").await,
        (d("300.00"), Decimal::ZERO, Decimal::ZERO)
    );
}
