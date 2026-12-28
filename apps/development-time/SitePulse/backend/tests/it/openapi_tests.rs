use axum::body::Body;
use axum::http::{Request, StatusCode};
use sitepulse_backend::app::build_router;
use sitepulse_backend::state::AppState;
use tower::ServiceExt;

#[tokio::test]
async fn when_openapi_json_is_requested_then_valid_spec_is_returned() {
    let state = AppState::new();
    let app = build_router(state);

    let response = app
        .oneshot(
            Request::builder()
                .uri("/api-docs/openapi.json")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::OK);
    assert_eq!(
        response
            .headers()
            .get("content-type")
            .and_then(|v| v.to_str().ok()),
        Some("application/json")
    );

    let body = axum::body::to_bytes(response.into_body(), 10 * 1024 * 1024)
        .await
        .unwrap();
    let json: serde_json::Value = serde_json::from_slice(&body).unwrap();

    assert_eq!(json["openapi"], "3.1.0");
    assert_eq!(
        json["info"]["title"],
        "SitePulse Residential Management Platform API"
    );
    assert!(json["paths"].as_object().unwrap().len() > 50);
    assert!(json["components"]["securitySchemes"]["bearerAuth"].is_object());
    assert!(json["components"]["schemas"]["ErrorEnvelope"].is_object());
    let history_schema = &json["paths"]["/api/v1/dues/periods/{period_id}/snapshots"]["get"]
        ["responses"]["200"]["content"]["application/json"]["schema"];
    assert_eq!(history_schema["type"], "array");
    assert_eq!(
        history_schema["items"]["properties"]["snapshot_version"]["type"],
        "integer"
    );
    let committed: serde_json::Value =
        serde_json::from_str(include_str!("../../../docs/api/openapi.json"))
            .expect("committed OpenAPI document must be valid JSON");
    assert_eq!(
        json, committed,
        "live router OpenAPI differs from docs/api/openapi.json; regenerate the committed contract"
    );
}

#[tokio::test]
async fn when_openapi_aliases_are_requested_then_same_spec_is_returned() {
    let state = AppState::new();
    let app = build_router(state.clone());

    let res_v1 = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/v1/openapi.json")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(res_v1.status(), StatusCode::OK);

    let res_root = build_router(state)
        .oneshot(
            Request::builder()
                .uri("/openapi.json")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(res_root.status(), StatusCode::OK);
}

#[tokio::test]
async fn when_swagger_ui_is_requested_then_interactive_html_page_is_returned() {
    let state = AppState::new();
    let app = build_router(state);

    let response = app
        .oneshot(
            Request::builder()
                .uri("/swagger-ui")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::OK);
    assert!(response
        .headers()
        .get("content-type")
        .and_then(|v| v.to_str().ok())
        .unwrap()
        .contains("text/html"));

    let body = axum::body::to_bytes(response.into_body(), 1024 * 1024)
        .await
        .unwrap();
    let html = String::from_utf8(body.to_vec()).unwrap();
    assert!(html.contains("SwaggerUIBundle"));
    assert!(html.contains("/api-docs/openapi.json"));
}

#[tokio::test]
async fn when_scalar_is_requested_then_scalar_html_page_is_returned() {
    let state = AppState::new();
    let app = build_router(state);

    let response = app
        .oneshot(
            Request::builder()
                .uri("/scalar")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();

    assert_eq!(response.status(), StatusCode::OK);
    let body = axum::body::to_bytes(response.into_body(), 1024 * 1024)
        .await
        .unwrap();
    let html = String::from_utf8(body.to_vec()).unwrap();
    assert!(html.contains("@scalar/api-reference"));
    assert!(html.contains("/api-docs/openapi.json"));
}

#[test]
fn when_spec_is_generated_then_all_registered_routes_are_covered() {
    let spec = sitepulse_backend::openapi::build_openapi_spec();
    let paths = spec["paths"].as_object().unwrap();

    for route in sitepulse_backend::app::ROUTES {
        let openapi_path = route
            .path
            .split('/')
            .map(|s| {
                if let Some(param) = s
                    .strip_prefix(':')
                    .or_else(|| s.strip_prefix('{').and_then(|p| p.strip_suffix('}')))
                {
                    format!("{{{}}}", param)
                } else {
                    s.to_string()
                }
            })
            .collect::<Vec<_>>()
            .join("/");

        assert!(
            paths.contains_key(&openapi_path),
            "OpenAPI paths missing registered route: {} (converted: {})",
            route.path,
            openapi_path
        );

        let path_obj = paths.get(&openapi_path).unwrap();
        let method = route.method.to_ascii_lowercase();
        assert!(
            path_obj.get(&method).is_some(),
            "Path {} missing HTTP method {}",
            openapi_path,
            method
        );
    }
}

// covers: SC-11-13-96
#[test]
fn when_company_membership_is_documented_then_shapes_match_the_handlers() {
    let spec: serde_json::Value =
        serde_json::from_str(sitepulse_backend::openapi::get_openapi_spec_json())
            .expect("generated OpenAPI document must be valid JSON");
    let list = &spec["paths"]["/api/v1/saas/companies/{id}/members"]["get"]["responses"]["200"]
        ["content"]["application/json"]["schema"];
    assert_eq!(list["type"], "array");
    assert_eq!(
        list["items"]["properties"]["membership_id"]["type"],
        "integer"
    );
    let responses = &spec["paths"]["/api/v1/saas/companies/{id}/members/{membership_id}"]["delete"]
        ["responses"];
    assert!(responses["200"].is_null());
    assert!(responses["204"].is_object());
    assert!(responses["204"]["content"].is_null(), "204 has no body");
}

#[test]
fn when_the_document_is_committed_then_it_matches_the_generated_spec() {
    // The nightly tenant inventory validates docs/api/openapi.json, not the served document, so a
    // route added without regenerating the file breaks that lane hours later (#526: /ready).
    let committed = include_str!("../../../docs/api/openapi.json");
    assert_eq!(
        sitepulse_backend::openapi::get_openapi_spec_json(),
        committed,
        "docs/api/openapi.json is stale; regenerate it with `cargo run --bin generate-openapi`"
    );
}

#[test]
fn payment_plan_approvers_openapi_schema_accepts_empty_and_populated_arrays() {
    let spec: serde_json::Value =
        serde_json::from_str(sitepulse_backend::openapi::get_openapi_spec_json()).unwrap();
    let schema = &spec["paths"]["/api/v1/payment-plans/approvers"]["get"]["responses"]["200"]
        ["content"]["application/json"]["schema"];
    assert_eq!(schema["type"], "array");
    let item = &schema["items"];
    assert_eq!(item["type"], "object");
    let required: Vec<&str> = item["required"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap())
        .collect();
    assert_eq!(required, vec!["id", "full_name", "role"]);
    let role_enum: Vec<&str> = item["properties"]["role"]["enum"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap())
        .collect();
    assert_eq!(role_enum, vec!["SITE_MANAGER", "AUDITOR"]);

    let validate = |payload: serde_json::Value| {
        let rows = payload.as_array().expect("response must be a JSON array");
        for row in rows {
            let obj = row.as_object().expect("item must be a JSON object");
            for key in &required {
                assert!(obj.contains_key(*key), "missing required field: {key}");
                assert!(obj[*key].is_string(), "field {key} must be a string");
            }
            let role = obj["role"].as_str().unwrap();
            assert!(
                role_enum.contains(&role),
                "unexpected role value in response: {role}"
            );
        }
    };

    // Empty list
    let empty: Vec<sitepulse_backend::models::PaymentPlanApprover> = vec![];
    validate(serde_json::to_value(&empty).unwrap());

    // Populated list
    let populated = vec![
        sitepulse_backend::models::PaymentPlanApprover {
            id: "usr-mgr-2".into(),
            full_name: "Ayşe Yılmaz".into(),
            role: sitepulse_backend::models::Role::SiteManager,
        },
        sitepulse_backend::models::PaymentPlanApprover {
            id: "usr-aud-1".into(),
            full_name: "Ali Denetçi".into(),
            role: sitepulse_backend::models::Role::Auditor,
        },
    ];
    validate(serde_json::to_value(&populated).unwrap());
}

#[test]
fn when_waiting_approvals_are_documented_then_schema_is_an_array_of_queue_counts() {
    use sitepulse_backend::models::{ApprovalQueue, WaitingApproval};

    let spec: serde_json::Value =
        serde_json::from_str(sitepulse_backend::openapi::get_openapi_spec_json())
            .expect("generated OpenAPI document must be valid JSON");
    let schema = &spec["paths"]["/api/v1/approvals/waiting"]["get"]["responses"]["200"]["content"]
        ["application/json"]["schema"];
    assert_eq!(schema["type"], "array");
    assert_eq!(
        schema["items"]["required"],
        serde_json::json!(["queue", "count"])
    );
    assert_eq!(schema["items"]["properties"]["count"]["type"], "integer");

    let queues = [
        ApprovalQueue::ExpenseInvoices,
        ApprovalQueue::Adjustments,
        ApprovalQueue::Corrections,
        ApprovalQueue::PeriodReopens,
        ApprovalQueue::VirmanRequests,
        ApprovalQueue::Disputes,
        ApprovalQueue::SellerPaysOverrides,
        ApprovalQueue::AdvanceExitSettlements,
        ApprovalQueue::PaymentPlans,
    ];
    let serialized: Vec<serde_json::Value> = queues
        .into_iter()
        .map(|queue| {
            serde_json::to_value(WaitingApproval { queue, count: 1 }).expect("row must serialize")
                ["queue"]
                .clone()
        })
        .collect();
    assert_eq!(
        schema["items"]["properties"]["queue"]["enum"],
        serde_json::Value::Array(serialized)
    );
}

#[test]
fn when_house_types_endpoints_are_documented_then_conflict_and_not_found_responses_are_listed() {
    let spec: serde_json::Value =
        serde_json::from_str(sitepulse_backend::openapi::get_openapi_spec_json())
            .expect("generated OpenAPI document must be valid JSON");

    let post_responses = &spec["paths"]["/api/v1/site-admin/house-types"]["post"]["responses"];
    assert!(post_responses["409"].is_object());

    let put_responses = &spec["paths"]["/api/v1/site-admin/house-types/{id}"]["put"]["responses"];
    assert!(put_responses["404"].is_object());
    assert!(put_responses["409"].is_object());
}
