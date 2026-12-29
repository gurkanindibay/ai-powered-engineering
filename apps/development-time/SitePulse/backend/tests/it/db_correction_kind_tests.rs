//! PostgreSQL coverage for the stored accrual correction kinds (#1663).
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_correction_kind_tests::/)' --run-ignored ignored-only`.

// covers: SC-07-11-18
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn every_correction_kind_the_check_allows_fits_the_column() {
    let db = crate::test_db::create("correction_kind").await;
    let client = db.owner.get().await.expect("test connection");
    let seeded = client
        .execute(
            "INSERT INTO dues_liabilities
                 (unit_id, period, debtor_type, principal_amount, due_date, effective_due_date, status)
             SELECT id, 'Ocak 2000', 'OWNER', 100, '2000-01-15', '2000-01-15', 'PENDING'
             FROM units WHERE deleted_at IS NULL ORDER BY id LIMIT 1",
            &[],
        )
        .await
        .expect("seed liability");
    assert_eq!(seeded, 1, "the seed needs one unit");
    for kind in [
        "CANCEL",
        "REISSUE",
        "SPLIT_REISSUE",
        "CREDIT_NOTE",
        "RESPONSIBILITY_TRANSFER",
    ] {
        let inserted = client
            .execute(
                "INSERT INTO accrual_corrections
                     (site_id, unit_id, due_id, period, debtor_type, kind, amount, reason,
                      requested_by, requested_at, status)
                 SELECT u.site_id, u.id, d.id, d.period, 'OWNER', $1, 100, 'column width',
                        'user:1', now(), 'PENDING'
                 FROM dues_liabilities d JOIN units u ON u.id = d.unit_id
                 WHERE d.period = 'Ocak 2000'",
                &[&kind],
            )
            .await
            .unwrap_or_else(|error| panic!("{kind} cannot be stored: {error}"));
        assert_eq!(inserted, 1, "{kind} stored once");
    }
    drop(client);
}

// covers: SC-07-11-19
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn a_correction_keeps_the_long_period_of_a_capital_installment() {
    let db = crate::test_db::create("correction_period").await;
    let client = db.owner.get().await.expect("test connection");
    let period = "Exterior Facade Insulation: Taksit 1/3";
    let seeded = client
        .execute(
            "INSERT INTO dues_liabilities
                 (unit_id, period, debtor_type, principal_amount, due_date, effective_due_date, status)
             SELECT id, $1, 'OWNER', 5000, '2000-01-15', '2000-01-15', 'PENDING'
             FROM units WHERE deleted_at IS NULL ORDER BY id LIMIT 1",
            &[&period],
        )
        .await
        .expect("seed liability");
    assert_eq!(seeded, 1, "the seed needs one unit");

    let inserted = client
        .execute(
            "INSERT INTO accrual_corrections
                 (site_id, unit_id, due_id, period, debtor_type, kind, amount, reason,
                  requested_by, requested_at, status)
             SELECT u.site_id, u.id, d.id, d.period, 'OWNER', 'RESPONSIBILITY_TRANSFER', 5000,
                    'title transfer', 'user:1', now(), 'PENDING'
             FROM dues_liabilities d JOIN units u ON u.id = d.unit_id
             WHERE d.period = $1",
            &[&period],
        )
        .await
        .expect("a long period label must be stored");
    assert_eq!(inserted, 1);
    drop(client);
}

// covers: SC-07-09-12
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn the_occupancy_origin_backfill_survives_a_reload() {
    let db = crate::test_db::create("correction_origin").await;
    let client = db.owner.get().await.expect("test connection");
    client
        .execute(
            "INSERT INTO dues_liabilities
                 (unit_id, period, debtor_type, principal_amount, due_date, effective_due_date, status)
             SELECT id, 'Ocak 2000', 'OWNER', 100, '2000-01-15', '2000-01-15', 'PENDING'
             FROM units WHERE deleted_at IS NULL ORDER BY id LIMIT 1",
            &[],
        )
        .await
        .expect("seed liability");
    let reasons = [
        ("Occupancy changed during open period 2000-01", true),
        ("Responsibility transfer for closed period 2000-01", true),
        ("Entered by hand", false),
    ];
    for (reason, _) in reasons {
        client
            .execute(
                "INSERT INTO accrual_corrections
                     (site_id, unit_id, due_id, period, debtor_type, kind, amount, reason,
                      requested_by, requested_at, status)
                 SELECT u.site_id, u.id, d.id, d.period, 'OWNER', 'CANCEL', 100, $1,
                        'user:1', now(), 'PENDING'
                 FROM dues_liabilities d JOIN units u ON u.id = d.unit_id
                 WHERE d.period = 'Ocak 2000'",
                &[&reason],
            )
            .await
            .expect("seed correction");
    }
    client
        .batch_execute(include_str!(
            "../../migrations/V20261229120000__accrual_correction_occupancy_origin.sql"
        ))
        .await
        .expect("the migration is repeatable");
    drop(client);

    let state = sitepulse_backend::state::AppState::with_pool(Some(db.pool.clone()));
    let mut inner = state.inner.write().await;
    sitepulse_backend::services::state_sync::load_all_from_db(&db.pool, &mut inner)
        .await
        .expect("reload");
    for (reason, expected) in reasons {
        let loaded = inner
            .finance
            .corrections
            .iter()
            .find(|c| c.reason == reason)
            .expect("reloaded correction");
        assert_eq!(loaded.occupancy_origin, expected, "{reason}");
    }
}
