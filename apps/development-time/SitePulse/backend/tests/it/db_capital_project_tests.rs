//! PostgreSQL coverage for the capital project figures YC4 compares.
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_capital_project_tests::/)' --run-ignored ignored-only`.

use rust_decimal::Decimal;
use sitepulse_backend::state::AppState;

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-07-12-75
async fn a_reload_loads_projects_and_payments_without_cancelled_dues() {
    let db = crate::test_db::create("capital_tieout").await;
    let client = db.owner.get().await.expect("test connection");
    let unit_row = client
        .query_one(
            "SELECT u.id, u.site_id FROM units u JOIN sites s ON s.id = u.site_id
             WHERE s.slug = 'begonya-sitesi' AND u.deleted_at IS NULL ORDER BY u.id LIMIT 1",
            &[],
        )
        .await
        .expect("seed unit");
    let (unit, site): (i64, i64) = (unit_row.get(0), unit_row.get(1));
    let project: i64 = client
        .query_one(
            "INSERT INTO capital_projects
                 (site_id, title, category, total_budget, target_start_date)
             VALUES ($1, 'Tie-out roof', 'OTHER', 200, '2000-01-01') RETURNING id",
            &[&site],
        )
        .await
        .expect("project")
        .get(0);
    for (number, status, paid) in [(1_i32, "PARTIALLY_PAID", 25_i64), (2, "CANCELLED", 40)] {
        client
            .execute(
                "INSERT INTO dues_liabilities
                     (unit_id, period, debtor_type, expense_type, principal_amount, due_date,
                      status, delay_penalty, paid_amount, paid_principal, capital_project_id,
                      installment_number)
                 VALUES ($1, $2, 'OWNER', 'CAPITAL_DUES', 100, '2000-01-15', $3, 0, $4, $4, $5, $6)",
                &[
                    &unit,
                    &format!("Tie-out roof: Taksit {number}/2"),
                    &status,
                    &Decimal::from(paid),
                    &project,
                    &number,
                ],
            )
            .await
            .expect("installment due");
    }
    client
        .execute(
            "INSERT INTO capital_contractor_disbursements
                 (project_id, milestone_name, amount, disbursement_date, recipient_name,
                  recipient_iban)
             VALUES ($1, 'Advance', 10, '2000-01-20', 'Contractor', 'TR00')",
            &[&project],
        )
        .await
        .expect("contractor payment");

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("reload");

    let inner = state.inner.read().await;
    let id = project.to_string();
    let loaded = inner
        .capital_projects
        .iter()
        .find(|item| item.id == id)
        .expect("project is loaded");
    assert_eq!(loaded.collected_amount, Decimal::from(25));
    assert_eq!(loaded.disbursed_amount, Decimal::from(10));
    assert!(inner
        .capital_disbursements
        .iter()
        .any(|item| item.project_id == id && item.amount == Decimal::from(10)));

    drop(inner);
    drop(client);
    drop(state);
    db.drop_db().await;
}
