//! PostgreSQL coverage for the closing record the month close writes.
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_period_snapshot_tests::/)' --run-ignored ignored-only`.

use chrono::{TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::db::billing_period_repository::{BillingActor, BillingPeriodRepository};
use sitepulse_backend::db::tenant_guard::tx_bind_tenant;
use sitepulse_backend::models::*;
use sitepulse_backend::state::AppState;

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
// covers: SC-07-14-05
async fn accepted_warning_reasons_survive_a_reload_after_close() {
    let db = crate::test_db::create("period_snapshot").await;
    let client = db.owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("seed site")
        .get(0);
    // Earlier than every seeded month, so no open period blocks the close.
    let period: i64 = client
        .query_one(
            "INSERT INTO dues_periods (site_id, period_name, period_key, due_date, status)
             VALUES ($1, '2000-01', '2000-01', '2000-01-15', 'OPEN') RETURNING id",
            &[&site],
        )
        .await
        .expect("open period")
        .get(0);

    let accepted = vec![AcceptedCloseWarning {
        period_id: period.to_string(),
        check_id: "C9".to_string(),
        reason: "Reviewed with the resident".to_string(),
    }];
    let snapshot = DuesPeriodSnapshot {
        site_id: site.to_string(),
        period_id: period.to_string(),
        period_key: "2000-01".to_string(),
        accrued: Decimal::ZERO,
        collected: Decimal::ZERO,
        outstanding: Decimal::ZERO,
        corrections: Decimal::ZERO,
        per_unit: Vec::new(),
        trial_balance: TrialBalance {
            site_id: site.to_string(),
            from: None,
            to: None,
            rows: Vec::new(),
            total_debit: Decimal::ZERO,
            total_credit: Decimal::ZERO,
            balanced: true,
        },
        account_report: DuesPeriodSummary {
            period_id: period.to_string(),
            period_key: "2000-01".to_string(),
            status: DuesPeriodStatus::Closed,
            review_status: Default::default(),
            accrued: Decimal::ZERO,
            collected: Decimal::ZERO,
            outstanding: Decimal::ZERO,
            corrections: Decimal::ZERO,
            uncharged_units: None,
            per_unit: Vec::new(),
        },
        journal_entries: Vec::new(),
        snapshot_version: 1,
        closed_by: "system".to_string(),
        closed_at: Utc.with_ymd_and_hms(2000, 2, 10, 12, 0, 0).unwrap(),
        accepted_warnings: accepted.clone(),
        change_note: Some("Late supplier invoice added".to_string()),
    };

    let mut writer = db.pool.get().await.expect("application connection");
    let tx = writer.transaction().await.expect("transaction");
    tx_bind_tenant(&tx, site).await.expect("bind tenant");
    let site_id = site.to_string();
    BillingPeriodRepository::close_in_transaction(
        &tx,
        BillingActor {
            actor_kind: "SERVICE",
            site_id: &site_id,
            user_id: "system",
            role_str: "SYSTEM",
            actor_display: "system",
        },
        &snapshot,
        "period-snapshot-test",
    )
    .await
    .expect("close the period");
    tx.commit().await.expect("commit");
    drop(writer);

    let state = AppState::with_pool(Some(db.pool.clone()));
    state.reload_from_db().await.expect("load the read model");
    let stored = state
        .inner
        .read()
        .await
        .dues_period_snapshots
        .iter()
        .find(|stored| stored.period_id == period.to_string())
        .map(|stored| (stored.accepted_warnings.clone(), stored.change_note.clone()));
    assert_eq!(
        stored,
        Some((accepted, Some("Late supplier invoice added".to_string())))
    );

    drop(client);
    drop(state);
    db.drop_db().await;
}
