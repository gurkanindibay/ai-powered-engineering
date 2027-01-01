//! PostgreSQL regression coverage for SaaS site identity and audit updates.

use sitepulse_backend::{
    models::{ChangePasswordRequest, PasswordLoginRequest, RegisterSiteRequest, UpdateSiteRequest},
    services::{AuthService, SaasTenantService},
    state::AppState,
};

fn edit(email: &str, address: &str) -> UpdateSiteRequest {
    UpdateSiteRequest {
        site_name: None,
        city: None,
        address: Some(address.into()),
        status: None,
        plan_type: None,
        site_admin_full_name: Some("New Manager".into()),
        site_admin_email: Some(email.into()),
        site_admin_phone: None,
        blocks: None,
        tax_id: None,
        tax_office: None,
    }
}

// covers: SC-03-02-98, SC-03-02-99
#[tokio::test]
#[ignore = "requires PostgreSQL and DB_PASS"]
async fn manager_email_and_site_audit_survive_reload_and_failed_update() {
    let crate::test_db::TestDatabase {
        name,
        admin,
        owner,
        pool,
    } = crate::test_db::create("saas_site_update").await;
    let state = AppState::with_pool(Some(pool.clone()));
    let service = SaasTenantService::new(state.clone());
    let registered = service
        .register_site(RegisterSiteRequest {
            site_name: "Regression Site".into(),
            city: Some("Istanbul".into()),
            address: "Old address".into(),
            site_admin_full_name: "Old Manager".into(),
            site_admin_email: "old.manager@example.com".into(),
            site_admin_phone: String::new(),
            plan_type: None,
            blocks: Some(vec!["A".into()]),
        })
        .await
        .expect("register site");
    service
        .update_site(
            &registered.site_id,
            edit(" NEW.Manager@example.com ", "New address"),
        )
        .await
        .expect("update manager and site");

    let site_id: i64 = registered.site_id.parse().expect("numeric site id");
    let client = owner.get().await.expect("owner connection");
    let row = client.query_one(
        "SELECT u.id, u.email, p.email, count(*) OVER () FROM users u JOIN persons p ON p.id=u.person_id WHERE u.site_id=$1 AND u.role='SITE_MANAGER' AND u.is_active",
        &[&site_id],
    ).await.expect("manager identity");
    assert_eq!(row.get::<_, i64>(0).to_string(), registered.admin_user_id);
    assert_eq!(row.get::<_, String>(1), "new.manager@example.com");
    assert_eq!(row.get::<_, String>(2), "new.manager@example.com");
    assert_eq!(row.get::<_, i64>(3), 1);
    let changed: serde_json::Value = client
        .query_one(
            "SELECT changes FROM audit_events WHERE action = 'SITE_MANAGER_EMAIL_CHANGED' AND resource_id = $1",
            &[&registered.admin_user_id],
        )
        .await
        .expect("manager e-mail audit entry")
        .get(0);
    assert_eq!(changed["before"]["email"], "o***r@example.com");
    assert_eq!(changed["after"]["email"], "n***r@example.com");

    let audit = client.query_one(
        "SELECT changes->'before'->>'address', changes->'after'->>'address' FROM audit_events WHERE resource_type='sites' AND resource_id=$1 AND changes->'after'->>'address'='New address' ORDER BY event_id DESC LIMIT 1",
        &[&registered.site_id],
    ).await.expect("site address audit");
    assert_eq!(audit.get::<_, String>(0), "Old address");
    assert_eq!(audit.get::<_, String>(1), "New address");
    let redacted: bool = client
        .query_one(
            "SELECT NOT (sp_audit_projection('{\"address\":\"private\"}'::jsonb) ? 'address')",
            &[],
        )
        .await
        .expect("private address projection")
        .get(0);
    assert!(redacted);

    client.batch_execute("ALTER TABLE users ADD CONSTRAINT test_reject_manager_email CHECK (email <> 'blocked@example.com') NOT VALID")
        .await.expect("inject storage failure");
    assert!(matches!(
        service
            .update_site(
                &registered.site_id,
                edit("blocked@example.com", "Rejected address")
            )
            .await,
        Err(sitepulse_backend::services::saas_tenant_service::SaasTenantError::Unavailable(_))
    ));
    let live = service
        .get_all_sites()
        .await
        .into_iter()
        .find(|s| s.site_id == registered.site_id)
        .expect("live site");
    assert_eq!(live.address, "New address");
    assert_eq!(live.primary_manager_email, "new.manager@example.com");
    let stored_address: String = client
        .query_one("SELECT address FROM sites WHERE id=$1", &[&site_id])
        .await
        .expect("stored address")
        .get(0);
    assert_eq!(stored_address, "New address");

    let reloaded = AppState::with_pool(Some(pool.clone()));
    reloaded.reload_from_db().await.expect("reload");
    let auth = AuthService::new(reloaded);
    assert!(matches!(
        auth.authenticate_with_password(PasswordLoginRequest {
            email: "old.manager@example.com".into(),
            password: registered.temporary_password.clone(),
        })
        .await,
        Err(sitepulse_backend::services::auth_service::IdentityError::Unauthorized(_))
    ));
    auth.authenticate_with_password(PasswordLoginRequest {
        email: "new.manager@example.com".into(),
        password: registered.temporary_password.clone(),
    })
    .await
    .expect("new login after reload");
    auth.change_password(ChangePasswordRequest {
        email: "new.manager@example.com".into(),
        current_password: registered.temporary_password,
        new_password: "A-Strong-Manager-Password-2026!".into(),
    })
    .await
    .expect("change password with new identity");

    drop(client);
    drop(auth);
    drop(service);
    drop(state);
    drop(pool);
    drop(owner);
    admin
        .get()
        .await
        .expect("admin connection")
        .batch_execute(&format!("DROP DATABASE IF EXISTS {name} WITH (FORCE)"))
        .await
        .expect("drop disposable database");
}

// covers: SC-01-01-90
#[test]
fn audit_addresses_keep_only_the_first_and_last_letters_and_domain() {
    use sitepulse_backend::domain::email::mask_email;
    assert_eq!(mask_email(" ayse@ornek.com "), "a***e@ornek.com");
    assert_eq!(mask_email("jo@ornek.com"), "j***@ornek.com");
    assert_eq!(mask_email("a@ornek.com"), "a***@ornek.com");
    assert_eq!(mask_email("broken"), "***");
    assert_ne!(
        mask_email("platform.one@sitepulse.test"),
        mask_email("platform.two@sitepulse.test")
    );
}
