//! PostgreSQL coverage for management terms (#1007).
//!
//! Run with `cargo nextest run --locked --profile db --test it -E 'test(/db_management_term_tests::/)' --run-ignored ignored-only`.

use chrono::{DateTime, NaiveDate, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::{
    db::{management_handover_repository as handover_repo, management_term_repository as repo},
    models::{
        AssemblyScheduleSettings, HandoverKind, HandoverParty, HandoverSide, HandoverSnapshot,
        ManagementHandover, ManagementTermRecord, Role,
    },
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

fn instant() -> DateTime<Utc> {
    "2020-06-01T09:30:00Z".parse().expect("fixed instant")
}

fn empty_snapshot(as_of: NaiveDate) -> HandoverSnapshot {
    HandoverSnapshot {
        as_of,
        captured_at: instant(),
        cash_balance: Decimal::ZERO,
        bank_balance: Decimal::new(125_050, 2),
        advances_total: Decimal::ZERO,
        open_debts: Vec::new(),
        advances: Vec::new(),
        pending_corrections: Vec::new(),
        disputes: Vec::new(),
        collection_cases: Vec::new(),
        payment_plans: Vec::new(),
        expenses_awaiting_approval: Vec::new(),
        documents: Vec::new(),
    }
}

// covers: SC-11-12-11
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn a_handover_is_stored_with_its_election_and_acknowledged_per_person() {
    let crate::test_db::TestDatabase {
        name,
        admin,
        owner,
        pool,
    } = crate::test_db::create("management_handovers").await;
    let client = owner.get().await.expect("test connection");
    let row = client
        .query_one(
            "SELECT a.id, a.site_id, b.id FROM users a JOIN users b
               ON a.site_id = b.site_id AND a.id < b.id
             WHERE a.is_active AND b.is_active
               AND a.role <> 'SAAS_ADMIN' AND b.role <> 'SAAS_ADMIN'
             ORDER BY a.id, b.id LIMIT 1",
            &[],
        )
        .await
        .expect("two accounts of one site");
    let (outgoing, site, incoming): (i64, i64, i64) = (row.get(0), row.get(1), row.get(2));
    let day = NaiveDate::from_ymd_opt(2020, 6, 1).expect("valid date");
    let terms = vec![ManagementTermRecord {
        site_id: site.to_string(),
        user_id: incoming.to_string(),
        role: Role::SiteManager,
        starts_on: day,
        ends_before: None,
        decision_ref: "Karar No 7".to_string(),
    }];
    let party = |user: i64, side| HandoverParty {
        user_id: user.to_string(),
        full_name: String::new(),
        side,
        acknowledged_at: None,
    };
    let record = ManagementHandover {
        id: 0,
        site_id: site.to_string(),
        kind: HandoverKind::Interim,
        fiscal_year: Some(2020),
        handover_date: day,
        decision_number: 7,
        snapshot: empty_snapshot(day),
        parties: vec![
            party(outgoing, HandoverSide::Outgoing),
            party(incoming, HandoverSide::Incoming),
        ],
        recorded_by: "chair".to_string(),
        recorded_at: instant(),
    };
    assert!(
        repo::save_election_with_handover(&pool, site, &[], &terms, "chair", Some(&record))
            .await
            .expect("election with handover")
    );

    let stored = handover_repo::site_handovers(&pool, site)
        .await
        .expect("handovers");
    assert_eq!(stored.len(), 1);
    assert_eq!(stored[0].kind, HandoverKind::Interim);
    assert_eq!(stored[0].fiscal_year, Some(2020));
    assert_eq!(stored[0].snapshot, record.snapshot);
    assert_eq!(stored[0].parties.len(), 2);
    assert!(stored[0]
        .parties
        .iter()
        .all(|p| p.acknowledged_at.is_none()));

    // An election worked out from terms that have changed stores no handover.
    let stale = repo::save_election_with_handover(
        &pool,
        site,
        &[],
        &terms,
        "chair",
        Some(&ManagementHandover {
            decision_number: 8,
            ..record.clone()
        }),
    )
    .await
    .expect("stale election");
    assert!(!stale);
    assert_eq!(
        handover_repo::site_handovers(&pool, site)
            .await
            .expect("handovers")
            .len(),
        1
    );

    let id = stored[0].id;
    let sites = handover_repo::pending_sites(&pool, outgoing)
        .await
        .expect("pending");
    assert_eq!(sites, [site.to_string()]);
    let now = instant();
    assert_eq!(
        handover_repo::acknowledge(&pool, site, id, outgoing, now)
            .await
            .expect("acknowledge"),
        1
    );
    assert_eq!(
        handover_repo::acknowledge(&pool, site, id, outgoing, now)
            .await
            .expect("repeat"),
        0
    );
    assert!(handover_repo::pending_sites(&pool, outgoing)
        .await
        .expect("pending")
        .is_empty());
    // The incoming manager is in office already: no access is kept for them.
    assert!(handover_repo::pending_sites(&pool, incoming)
        .await
        .expect("pending")
        .is_empty());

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
