//! PostgreSQL coverage for the stored site mode and its audit event (SM-1).
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_site_mode_tests::/)' --run-ignored ignored-only`.

use sitepulse_backend::{
    db::{self, site_mode_repository},
    models::{BillingPeriodClosePolicy, ModeActor, SiteMode, SiteModeState},
    services::site_mode_service,
    state::AppState,
};

// covers: SC-07-23-11
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn the_mode_is_stored_and_every_switch_is_audited() {
    let crate::test_db::TestDatabase {
        name,
        admin,
        owner,
        pool,
    } = crate::test_db::create("site_mode").await;
    let client = owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one(
            "SELECT id FROM sites WHERE deleted_at IS NULL ORDER BY id LIMIT 1",
            &[],
        )
        .await
        .expect("seeded site")
        .get(0);
    let actor = ModeActor::user("7", "SITE_MANAGER", "req-site-mode");
    let standard = SiteModeState {
        mode: SiteMode::Standard,
        accountant_present: false,
        auto_close_chosen: false,
    };
    for _ in 0..2 {
        site_mode_repository::save(&pool, site, standard, &actor)
            .await
            .expect("store the mode");
    }

    let audits = client
        .query(
            "SELECT actor_id, changes->>'from', changes->>'to' FROM audit_events \
             WHERE site_id = $1 AND action = 'SITE_MODE_CHANGED'",
            &[&site],
        )
        .await
        .expect("read the audit events");
    assert_eq!(audits.len(), 1, "an unchanged mode is not a switch");
    assert_eq!(audits[0].get::<_, String>(0), "7");
    assert_eq!(audits[0].get::<_, String>(1), "SIMPLE");
    assert_eq!(audits[0].get::<_, String>(2), "STANDARD");

    db::save_site_billing_period_close_policy(
        &pool,
        &site.to_string(),
        &BillingPeriodClosePolicy {
            auto_close_enabled: false,
            auto_close_day: 10,
            max_open_periods: 2,
            auditor_review_interval_months: None,
        },
    )
    .await
    .expect("save the close policy");
    let snapshot = db::load_snapshot_from_db(&pool).await.expect("reload");
    assert_eq!(
        snapshot.site_modes.get(&site.to_string()),
        Some(&SiteModeState {
            auto_close_chosen: true,
            ..standard
        })
    );

    // The site has no accountant, so a read applies that and signs it as the system.
    let state = AppState::with_pool(Some(pool.clone()));
    site_mode_service::describe(&state, &site.to_string(), "req-site-mode-read")
        .await
        .expect("read the mode");
    let by_read = client
        .query_one(
            "SELECT actor_kind, changes->>'to' FROM audit_events \
             WHERE request_id = 'req-site-mode-read' AND action = 'SITE_MODE_CHANGED'",
            &[],
        )
        .await
        .expect("read the audit event of the read");
    assert_eq!(by_read.get::<_, String>(0), "SERVICE");
    assert_eq!(by_read.get::<_, String>(1), "SIMPLE");

    drop(state);
    drop(client);
    drop(pool);
    drop(owner);
    admin
        .get()
        .await
        .expect("admin connection")
        .batch_execute(&format!("DROP DATABASE IF EXISTS {name} WITH (FORCE)"))
        .await
        .expect("drop test database");
}
