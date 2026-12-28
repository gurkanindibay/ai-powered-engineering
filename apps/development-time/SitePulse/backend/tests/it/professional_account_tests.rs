//! STORY-07-22 accountant and auditor account scenarios (RL-4, RL-7, RL-8, RL-9).

use std::sync::OnceLock;

use axum::body::{to_bytes, Body};
use axum::http::{Method, Request, StatusCode};
use chrono::NaiveDate;
use serde_json::{json, Value};
use sitepulse_backend::app::build_router;
use sitepulse_backend::auth;
use sitepulse_backend::models::*;
use sitepulse_backend::security;
use sitepulse_backend::state::AppState;
use tower::ServiceExt;

/// A fresh password per run, so no credential is written into the source.
fn password() -> &'static str {
    static PASSWORD: OnceLock<String> = OnceLock::new();
    PASSWORD.get_or_init(|| format!("Strong-Pass-{}", uuid::Uuid::new_v4()))
}

fn site(id: &str, name: &str) -> Site {
    Site {
        id: id.to_string(),
        name: name.to_string(),
        city: String::new(),
        address: String::new(),
        slug: format!("site-{id}"),
        status: SiteStatus::Active,
        plan_type: PlanType::Standard,
        license_end_date: NaiveDate::from_ymd_opt(2030, 1, 1).unwrap(),
        timezone: "Europe/Istanbul".to_string(),
        proration_enabled: false,
        auto_close_enabled: false,
        auto_close_day: 10,
        max_open_periods: 3,
        fiscal_year_start_month: 1,
        fiscal_year_start_effective_on: None,
        tax_id: None,
        tax_office: None,
    }
}

fn user(id: &str, role: Role, site_id: &str) -> User {
    User {
        id: id.to_string(),
        email: format!("user{id}@example.test"),
        password_hash: Some(auth::hash_password(password()).unwrap()),
        auth_provider: AuthProvider::default(),
        google_sub: None,
        avatar_url: None,
        full_name: format!("User {id}"),
        phone: "5550000000".to_string(),
        role,
        site_id: site_id.to_string(),
        must_change_password: false,
        created_at: chrono::DateTime::UNIX_EPOCH,
        person_id: None,
    }
}

/// Sites 81 and 82, each with a manager, and an owner on site 81.
struct World {
    state: AppState,
    app: axum::Router,
}

impl World {
    async fn new() -> Self {
        let state = AppState::new();
        {
            let mut inner = state.inner.write().await;
            inner.sites.push(site("81", "Akasya"));
            inner.sites.push(site("82", "Begonya"));
            inner.users.push(user("901", Role::SiteManager, "81"));
            inner.users.push(user("902", Role::SiteManager, "82"));
            inner.users.push(user("903", Role::HomeOwner, "81"));
        }
        let app = build_router(state.clone());
        Self { state, app }
    }

    async fn send(
        &self,
        method: Method,
        uri: &str,
        token: Option<&str>,
        body: Option<Value>,
    ) -> (StatusCode, Value) {
        let mut request = Request::builder()
            .method(method)
            .uri(uri)
            .header("content-type", "application/json");
        if let Some(token) = token {
            request = request.header("authorization", format!("Bearer {token}"));
        }
        let body = body.map_or_else(Body::empty, |v| Body::from(v.to_string()));
        let response = self
            .app
            .clone()
            .oneshot(request.body(body).unwrap())
            .await
            .unwrap();
        let status = response.status();
        let bytes = to_bytes(response.into_body(), 1024 * 1024).await.unwrap();
        (
            status,
            serde_json::from_slice(&bytes).unwrap_or(Value::Null),
        )
    }

    /// A signed-in manager who has just re-entered the password.
    async fn manager(&self, id: &str) -> String {
        let token = self.sign_in_by_id(id).await;
        let (status, _) = self
            .send(
                Method::POST,
                "/api/v1/auth/step-up",
                Some(&token),
                Some(json!({ "password": password() })),
            )
            .await;
        assert_eq!(status, StatusCode::OK);
        token
    }

    async fn sign_in_by_id(&self, id: &str) -> String {
        let account = self.account(id).await;
        security::create(&self.state, &account, None)
            .await
            .unwrap()
            .access_token
    }

    async fn account(&self, id: &str) -> User {
        self.state
            .inner
            .read()
            .await
            .users
            .iter()
            .find(|u| u.id == id)
            .cloned()
            .unwrap()
    }

    async fn id_of(&self, email: &str) -> String {
        self.state
            .inner
            .read()
            .await
            .users
            .iter()
            .find(|u| u.email == email)
            .map(|u| u.id.clone())
            .unwrap()
    }

    async fn login(&self, email: &str) -> (StatusCode, Value) {
        self.send(
            Method::POST,
            "/api/v1/auth/login",
            None,
            Some(json!({ "email": email, "password": password() })),
        )
        .await
    }

    async fn invite(&self, manager: &str, email: &str, role: &str) -> (StatusCode, Value) {
        self.send(
            Method::POST,
            "/api/v1/site-admin/professionals",
            Some(manager),
            Some(json!({ "email": email, "full_name": "Deniz Kaya", "role": role })),
        )
        .await
    }

    /// Follow the activation link of `email`: the stored digest is swapped for a
    /// known token's, as only the digest is ever kept.
    async fn activate(&self, email: &str) {
        let id = self.id_of(email).await;
        let token = format!("known-token-{id}");
        {
            let mut inner = self.state.inner.write().await;
            let digest = inner
                .account_activations
                .iter()
                .find(|(_, a)| a.user_id == id && !a.used)
                .map(|(digest, _)| digest.clone())
                .unwrap();
            let entry = inner.account_activations.remove(&digest).unwrap();
            inner
                .account_activations
                .insert(auth::token_digest(&token), entry);
        }
        let (status, body) = self
            .send(
                Method::POST,
                "/api/v1/auth/activate",
                None,
                Some(json!({ "token": token, "new_password": password() })),
            )
            .await;
        assert_eq!(status, StatusCode::NO_CONTENT, "{body}");
    }
}

// covers: SC-07-22-10
#[tokio::test]
async fn when_step_up_password_is_wrong_then_session_remains_usable() {
    let world = World::new().await;
    let token = world.sign_in_by_id("901").await;
    for candidate in ["incorrect".to_string(), "x".repeat(1025)] {
        let (status, _) = world
            .send(
                Method::POST,
                "/api/v1/auth/step-up",
                Some(&token),
                Some(json!({"password": candidate})),
            )
            .await;
        assert_eq!(status, StatusCode::FORBIDDEN);
    }
    let (status, _) = world
        .send(
            Method::POST,
            "/api/v1/auth/step-up",
            Some(&token),
            Some(json!({"password": password()})),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    let (status, _) = world
        .send(
            Method::GET,
            "/api/v1/site-admin/professionals",
            Some(&token),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    let (status, _) = world
        .send(
            Method::POST,
            "/api/v1/auth/step-up",
            None,
            Some(json!({"password": password()})),
        )
        .await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
}

// covers: SC-07-22-01
#[tokio::test]
async fn a_manager_invites_an_auditor_who_activates_and_signs_in() {
    let world = World::new().await;
    let manager = world.manager("901").await;

    let (status, answer) = world
        .invite(&manager, "Audit@Example.test", "AUDITOR")
        .await;
    assert_eq!(status, StatusCode::OK, "{answer}");
    assert_eq!(answer["status"], "INVITED");
    assert!(answer.get("temporary_password").is_none());

    world.activate("audit@example.test").await;
    let (status, session) = world.login("audit@example.test").await;
    assert_eq!(status, StatusCode::OK, "{session}");
    assert_eq!(session["user"]["role"], "AUDITOR");
    assert_eq!(session["user"]["site_id"], "81");

    let (status, list) = world
        .send(
            Method::GET,
            "/api/v1/site-admin/professionals",
            Some(&manager),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(list.as_array().unwrap().len(), 1);
    assert_eq!(list[0]["activated"], true);
}

// covers: SC-07-22-02
#[tokio::test]
async fn an_accountant_reads_the_site_only_after_the_agreement_is_recorded() {
    let world = World::new().await;
    let manager = world.manager("901").await;
    world
        .invite(&manager, "acc@example.test", "ACCOUNTANT")
        .await;
    world.activate("acc@example.test").await;

    let (status, refused) = world.login("acc@example.test").await;
    assert_eq!(status, StatusCode::FORBIDDEN, "{refused}");

    let accountant = world.id_of("acc@example.test").await;
    let (status, body) = world
        .send(
            Method::PUT,
            &format!("/api/v1/site-admin/professionals/{accountant}/agreement"),
            Some(&manager),
            Some(json!({ "signed_on": "2026-01-05", "reference": "DPA-2026-1" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");

    let (status, session) = world.login("acc@example.test").await;
    assert_eq!(status, StatusCode::OK, "{session}");
    let token = session["access_token"].as_str().unwrap();
    let (status, _) = world
        .send(Method::GET, "/api/v1/dues/periods", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::OK);
}

// covers: SC-07-22-03
#[tokio::test]
async fn a_second_site_adds_to_the_same_account_without_saying_so() {
    let world = World::new().await;
    let first = world.manager("901").await;
    let second = world.manager("902").await;
    let agreement = json!({ "signed_on": "2026-01-05", "reference": "DPA-1" });
    let invite = |token: String| {
        let world = &world;
        let agreement = agreement.clone();
        async move {
            world
                .send(
                    Method::POST,
                    "/api/v1/site-admin/professionals",
                    Some(&token),
                    Some(json!({
                        "email": "acc@example.test",
                        "full_name": "Deniz Kaya",
                        "role": "ACCOUNTANT",
                        "agreement": agreement,
                    })),
                )
                .await
        }
    };
    let (_, for_new) = invite(first).await;
    world.activate("acc@example.test").await;

    let (status, for_existing) = invite(second).await;

    assert_eq!(status, StatusCode::OK, "{for_existing}");
    assert_eq!(for_new, for_existing);
    let (_, session) = world.login("acc@example.test").await;
    let token = session["access_token"].as_str().unwrap();
    let (status, board) = world
        .send(Method::GET, "/api/v1/accountant/board", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::OK, "{board}");
    assert_eq!(board.as_array().unwrap().len(), 2);
}

// covers: SC-07-22-04
#[tokio::test]
async fn an_owner_chosen_as_auditor_switches_between_the_two_roles() {
    let world = World::new().await;
    let manager = world.manager("901").await;
    let (status, _) = world
        .invite(&manager, "user903@example.test", "AUDITOR")
        .await;
    assert_eq!(status, StatusCode::OK);

    let (_, session) = world.login("user903@example.test").await;
    assert_eq!(session["user"]["role"], "HOME_OWNER");
    let token = session["access_token"].as_str().unwrap();
    let (_, profiles) = world
        .send(Method::GET, "/api/v1/auth/profiles", Some(token), None)
        .await;
    assert_eq!(profiles.as_array().unwrap().len(), 2);

    let (status, body) = world
        .send(
            Method::POST,
            "/api/v1/auth/switch-profile",
            Some(token),
            Some(json!({ "site_id": "81", "role": "AUDITOR" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let (_, me) = world
        .send(Method::GET, "/api/v1/auth/me", Some(token), None)
        .await;
    assert_eq!(me["role"], "AUDITOR");
    assert_eq!(me["id"], "903");

    let (status, _) = world
        .send(
            Method::POST,
            "/api/v1/auth/switch-profile",
            Some(token),
            Some(json!({ "site_id": "81", "role": "HOME_OWNER" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    let (status, _) = world
        .send(
            Method::POST,
            "/api/v1/auth/switch-profile",
            Some(token),
            Some(json!({ "site_id": "82", "role": "AUDITOR" })),
        )
        .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
}

// covers: SC-07-22-05
#[tokio::test]
async fn a_manager_cannot_be_the_auditor_of_the_same_site() {
    let world = World::new().await;
    {
        let mut inner = world.state.inner.write().await;
        inner.users.push(user("904", Role::SiteManager, "81"));
    }
    let manager = world.manager("901").await;

    let (status, body) = world
        .invite(&manager, "user904@example.test", "AUDITOR")
        .await;

    assert_eq!(status, StatusCode::CONFLICT, "{body}");
}

// covers: SC-07-22-06
#[tokio::test]
async fn a_removed_auditor_loses_the_site_at_once() {
    let world = World::new().await;
    let manager = world.manager("901").await;
    world
        .invite(&manager, "audit@example.test", "AUDITOR")
        .await;
    world.activate("audit@example.test").await;
    let (_, session) = world.login("audit@example.test").await;
    let token = session["access_token"].as_str().unwrap().to_string();
    let auditor = world.id_of("audit@example.test").await;

    let (status, body) = world
        .send(
            Method::DELETE,
            &format!("/api/v1/site-admin/professionals/{auditor}/AUDITOR"),
            Some(&manager),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{body}");

    let (status, _) = world
        .send(Method::GET, "/api/v1/dues/periods", Some(&token), None)
        .await;
    assert!(
        status == StatusCode::UNAUTHORIZED || status == StatusCode::FORBIDDEN,
        "{status}"
    );
    let (status, _) = world.login("audit@example.test").await;
    assert_eq!(status, StatusCode::FORBIDDEN);
}

// covers: SC-07-22-07
#[tokio::test]
async fn only_the_sites_manager_manages_these_accounts() {
    let world = World::new().await;
    let manager = world.manager("901").await;
    let other = world.manager("902").await;
    world
        .invite(&manager, "audit@example.test", "AUDITOR")
        .await;
    let auditor = world.id_of("audit@example.test").await;
    let owner = world.sign_in_by_id("903").await;

    let (status, _) = world.invite(&owner, "x@example.test", "AUDITOR").await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    let (status, _) = world
        .send(
            Method::DELETE,
            &format!("/api/v1/site-admin/professionals/{auditor}/AUDITOR"),
            Some(&other),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
    let (status, _) = world
        .invite(&manager, "x@example.test", "SITE_MANAGER")
        .await;
    assert!(status.is_client_error(), "{status}");
}
