//! PostgreSQL coverage for the startup audit loader (issue #1158).
//!
//! The startup load runs through `begin_platform_read` (`app.platform = 'on'`).
//! `audit_events` used to have a hand-written select policy without an
//! `sp_platform()` branch, so under the non-owner runtime role the load read no
//! audit events and every audit-derived state item started empty after a restart.

use sitepulse_backend::models::FiscalYearSnapshotStatus;
use sitepulse_backend::services::fiscal_year_pack_service::{capture_year_snapshot, year_end_pack};
use sitepulse_backend::state::AppState;

// covers: SC-07-25-03
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn a_finding_survives_a_platform_reload_and_reaches_the_year_end_pack() {
    let crate::test_db::TestDatabase {
        name,
        admin,
        owner,
        pool,
    } = crate::test_db::create("audit_loader").await;
    let client = owner.get().await.expect("test connection");
    let site: i64 = client
        .query_one("SELECT id FROM sites WHERE slug = 'begonya-sitesi'", &[])
        .await
        .expect("seed site")
        .get(0);
    client
        .batch_execute(&format!(
            "DELETE FROM dues_periods WHERE site_id = {site};
             DELETE FROM fiscal_years WHERE site_id = {site};
             INSERT INTO dues_periods (site_id, period_name, period_key, due_date, status)
             VALUES ({site}, '2026-03', '2026-03', '2026-03-25', 'CLOSED');
             INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status)
             VALUES ({site}, 2026, 1, '2026-01-01', '2026-12-31', 'CLOSING');"
        ))
        .await
        .expect("a closed month in a closing year");
    let period: i64 = client
        .query_one(
            "SELECT id FROM dues_periods WHERE site_id = $1 AND period_key = '2026-03'",
            &[&site],
        )
        .await
        .expect("the closed month")
        .get(0);
    for (request, status, comment, reviewed_at) in [
        (
            "review-finding",
            "FINDING_RAISED",
            "March invoice missing",
            "2026-06-01T10:00:00Z",
        ),
        (
            "review-resolved",
            "FINDING_RESOLVED",
            "Invoice found and posted",
            "2026-07-01T10:00:00Z",
        ),
    ] {
        client
            .execute(
                "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
                 VALUES ($1,'USER','auditor-1','AUDITOR',$2,'DUES_PERIOD_REVIEWED','dues_period',$3,'SUCCESS', \
                 jsonb_build_object('review_status',$4::text,'comment',$5::text,'reviewed_at',$6::text::timestamptz))",
                &[&request, &site, &period.to_string(), &status, &comment, &reviewed_at],
            )
            .await
            .expect("the review audit event");
    }

    let state = AppState::with_pool(Some(pool.clone()));
    state
        .reload_from_db()
        .await
        .expect("the platform load reads the audit trail under the runtime role");

    {
        let inner = state.inner.read().await;
        assert_eq!(
            inner.dues_period_reviews.len(),
            2,
            "the startup load reads the review events"
        );
        assert!(inner.dues_period_reviews.iter().any(|review| {
            review.status == "FINDING_RAISED"
                && review.comment.as_deref() == Some("March invoice missing")
        }));
    }

    // The platform read must not widen ordinary tenant reads: a tenant-bound
    // request without audit permissions still sees no audit events.
    {
        let mut conn = pool.get().await.expect("runtime connection");
        let tx = sitepulse_backend::db::begin_tenant_read(&mut conn, site)
            .await
            .expect("tenant-bound read");
        let visible: i64 = tx
            .query_one("SELECT COUNT(*) FROM audit_events", &[])
            .await
            .expect("count audit events as a tenant request")
            .get(0);
        assert_eq!(
            visible, 0,
            "an ordinary tenant request must not read the audit trail without AUDIT_LOG_READ"
        );
        tx.commit().await.expect("close the read");
    }

    let site_id = site.to_string();
    capture_year_snapshot(
        &state,
        &site_id,
        2026,
        "tester",
        chrono::DateTime::parse_from_rfc3339("2027-01-05T10:00:00Z")
            .expect("valid instant")
            .to_utc(),
        FiscalYearSnapshotStatus::Draft,
    )
    .await
    .expect("draft year snapshot");
    let pack = year_end_pack(&state, &site_id, 2026, None)
        .await
        .expect("year-end pack");
    let audit = pack
        .document
        .sections
        .iter()
        .find(|section| {
            section
                .heading
                .as_deref()
                .is_some_and(|heading| heading.starts_with("6. "))
        })
        .expect("the audit report section");
    assert!(
        audit.paragraphs.iter().any(|paragraph| {
            paragraph
                == "Dönem inceleme bulgusu (Mart 2026) · Çözüldü: March invoice missing · Gerekçe: Invoice found and posted"
        }),
        "the finding and its resolution reach the year-end pack: {:?}",
        audit.paragraphs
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
