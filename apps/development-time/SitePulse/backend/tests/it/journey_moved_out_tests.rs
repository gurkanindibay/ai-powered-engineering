//! Journey bug class: a moved-out resident reads the same debt everywhere (#2173).

use axum::body::{to_bytes, Body};
use axum::http::{Request, StatusCode};
use rust_decimal::Decimal;
use sitepulse_backend::app::build_router;
use sitepulse_backend::models::Role;
use tower::ServiceExt;

use crate::support::{pending, same};

#[tokio::test]
async fn a_moved_out_tenant_reads_the_same_debt_on_home_as_on_the_statement() {
    let state = crate::statement_access_tests::state_after_move_out().await;
    let token =
        crate::support::token(&state, "person-201", Role::HomeResident, "site-1", None).await;
    let app = build_router(state);
    let get = |path: &'static str| {
        let app = app.clone();
        let request = Request::get(path)
            .header("authorization", format!("Bearer {token}"))
            .body(Body::empty())
            .expect("request");
        async move {
            let response = app.oneshot(request).await.expect("response");
            let status = response.status();
            let body = to_bytes(response.into_body(), usize::MAX)
                .await
                .expect("body");
            let body: serde_json::Value = serde_json::from_slice(&body).unwrap_or_default();
            (status, body)
        }
    };

    let (status, statement) = get("/api/v1/residents/d-14/statement").await;
    assert_eq!(status, StatusCode::OK, "{statement}");
    let owed: Decimal = statement["debtors"]
        .as_array()
        .expect("debtors")
        .iter()
        .map(|debtor| {
            Decimal::from_str_exact(debtor["total_outstanding"].as_str().expect("amount"))
                .expect("decimal")
        })
        .sum();
    // The October charge plus its late fee to today: never nothing.
    assert!(owed >= Decimal::new(101_613, 2), "{owed}");

    let (status, dashboard) = get("/api/v1/residents/d-14/dashboard").await;
    let home = dashboard["total_debt"]
        .as_str()
        .map(|value| Decimal::from_str_exact(value).expect("decimal"));
    pending(
        "#2173",
        same(
            "home screen's status and debt",
            (status, home),
            (StatusCode::OK, Some(owed)),
        ),
    );
}
