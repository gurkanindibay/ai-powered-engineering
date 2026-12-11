//! PostgreSQL coverage for management terms (#1007).
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_management_term_tests::/)' --run-ignored ignored-only`.

use chrono::NaiveDate;
use sitepulse_backend::{
    db::management_term_repository as repo,
    models::{AssemblyScheduleSettings, ManagementTermRecord, Role},
};

// covers: SC-11-12-03
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn an_election_is_stored_and_closed_terms_keep_their_end_date() {
    let crate::test_db::TestDatabase {
        name,
        admin,
        owner,
        pool,
    } = crate::test_db::create("management_terms").await;
    let client = owner.get().await.expect("test connection");
    let row = client
        .query_one(
            // Not a stored manager, so only the term can make them the contact.
            "SELECT id, site_id FROM users WHERE site_id IS NOT NULL AND is_active
             AND role NOT IN ('SITE_MANAGER', 'SAAS_ADMIN') ORDER BY id LIMIT 1",
            &[],
        )
        .await
        .expect("seeded user");
    let (user, site): (i64, i64) = (row.get(0), row.get(1));
    let day = |month| NaiveDate::from_ymd_opt(2020, month, 1).expect("valid date");
    let mut terms = vec![ManagementTermRecord {
        site_id: site.to_string(),
        user_id: user.to_string(),
        role: Role::SiteManager,
        starts_on: day(1),
        ends_before: None,
        decision_ref: "Karar No 1".to_string(),
    }];
    assert!(repo::save_election(&pool, site, &[], &terms, "chair")
        .await
        .expect("first election"));
    let seen = terms.clone();
    terms[0].ends_before = Some(day(3));
    terms.push(ManagementTermRecord {
        starts_on: day(3),
        ends_before: None,
        decision_ref: "Karar No 2".to_string(),
        ..terms[0].clone()
    });
    assert!(repo::save_election(&pool, site, &seen, &terms, "chair")
        .await
        .expect("second election"));
    // Worked out from terms that have changed since: nothing is stored.
    assert!(!repo::save_election(&pool, site, &seen, &seen, "chair")
        .await
        .expect("stale election"));

    assert_eq!(repo::site_terms(&pool, site).await.expect("terms"), terms);
    assert_eq!(
        repo::terms_around_user(&pool, user).await.expect("terms"),
        terms
    );
    // The read model and the platform's site list follow the elected manager.
    let manager_email: String = client
        .query_one("SELECT email FROM users WHERE id = $1", &[&user])
        .await
        .expect("elected account")
        .get(0);
    let summaries = sitepulse_backend::db::fetch_all_saas_site_summaries(&pool)
        .await
        .expect("site summaries");
    let summary = summaries
        .iter()
        .find(|s| s.site_id == site.to_string())
        .expect("the site");
    assert_eq!(summary.primary_manager_email, manager_email);
    assert_eq!(repo::term_years(&pool, site).await.expect("default"), 1);
    repo::save_term_years(&pool, site, 2)
        .await
        .expect("setting");
    assert_eq!(repo::term_years(&pool, site).await.expect("stored"), 2);
    let schedule = AssemblyScheduleSettings {
        plan_month: Some(3),
        plan_article: Some("Article 12".into()),
    };
    repo::save_assembly_schedule(&pool, site, &schedule)
        .await
        .expect("save assembly schedule");
    assert_eq!(
        repo::assembly_schedule(&pool, site)
            .await
            .expect("reload schedule"),
        schedule
    );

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
