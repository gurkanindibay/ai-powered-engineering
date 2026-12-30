//! The audit guard permits a former resident to start payment for their own open debts only.

use serde_json::json;

// covers: SC-08-03-08
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn historical_resident_can_insert_only_own_exact_designated_intent() {
    let db = crate::test_db::create("historical_intent").await;
    let mut client = db.owner.get().await.expect("owner connection");
    let unit = client
        .query_one(
            "SELECT u.id, u.site_id FROM units u JOIN sites s ON s.id=u.site_id
             WHERE s.slug='begonya-sitesi' AND s.status IN ('ACTIVE','TRIAL')
               AND u.deleted_at IS NULL ORDER BY u.id LIMIT 1",
            &[],
        )
        .await
        .expect("seed unit");
    let unit_id: i64 = unit.get(0);
    let site_id: i64 = unit.get(1);
    let person: i64 = client
        .query_one(
            "INSERT INTO persons (site_id, full_name, person_type)
             VALUES ($1, 'Former resident', 'HOME_RESIDENT') RETURNING id",
            &[&site_id],
        )
        .await
        .expect("former person")
        .get(0);
    let user: i64 = client
        .query_one(
            "INSERT INTO users (site_id, person_id, email, role, is_active)
             VALUES ($1, $2, 'former-intent@sitepulse.test', 'HOME_RESIDENT', TRUE)
             RETURNING id",
            &[&site_id, &person],
        )
        .await
        .expect("former account")
        .get(0);
    client
        .execute(
            "INSERT INTO auth_sessions (id, user_id, auth_version, site_id, expires_at)
             VALUES ('historical-intent-test', $1, 1, $2, now() + interval '1 hour')",
            &[&user, &site_id],
        )
        .await
        .expect("active session");
    let due: i64 = client
        .query_one(
            "INSERT INTO dues_liabilities
             (unit_id, period, debtor_type, expense_type, liable_person_id,
              principal_amount, due_date, status)
             VALUES ($1, 'Historical intent test', 'TENANT', 'OPERATIONAL_DUES',
                     $2, 1600.00, CURRENT_DATE - 1, 'PENDING') RETURNING id",
            &[&unit_id, &person],
        )
        .await
        .expect("former resident debt")
        .get(0);
    let other_person: i64 = client
        .query_one(
            "INSERT INTO persons (site_id, full_name, person_type)
             VALUES ($1, 'Other resident', 'HOME_RESIDENT') RETURNING id",
            &[&site_id],
        )
        .await
        .expect("other person")
        .get(0);
    let other_due: i64 = client
        .query_one(
            "INSERT INTO dues_liabilities
             (unit_id, period, debtor_type, expense_type, liable_person_id,
              principal_amount, due_date, status)
             VALUES ($1, 'Other historical intent test', 'TENANT', 'OPERATIONAL_DUES',
                     $2, 100.00, CURRENT_DATE - 1, 'PENDING') RETURNING id",
            &[&unit_id, &other_person],
        )
        .await
        .expect("other resident debt")
        .get(0);
    let context = json!({
        "actor_kind": "USER", "actor_id": user.to_string(), "actor_role": "HOME_RESIDENT",
        "session_id": "historical-intent-test", "site_id": site_id.to_string(),
        "request_id": "historical-intent-test"
    })
    .to_string();
    let actor = format!("user:{user} <former-intent@sitepulse.test>");
    let designation = json!({"due_ids": [due.to_string()], "exact": true}).to_string();
    let tx = client
        .transaction()
        .await
        .expect("begin allowed transaction");
    tx.execute(
        "SELECT set_config('sitepulse.audit_context', $1, true)",
        &[&context],
    )
    .await
    .expect("set audit context");
    let intent: i64 = tx
        .query_one(
            "INSERT INTO payment_intents
         (site_id, unit_id, debtor_type, payer_name, amount, provider, provider_ref,
          status, designation, created_by)
         VALUES ($1, $2, 'TENANT', 'Former resident', 1600.00, 'SANDBOX',
                 'historical-test', 'CREATED', $3::text::jsonb, $4) RETURNING id",
            &[&site_id, &unit_id, &designation, &actor],
        )
        .await
        .expect("own exact historical intent")
        .get(0);
    tx.commit().await.expect("commit intent");

    for (selected, debtor) in [
        (
            json!({"due_ids": [due.to_string(), other_due.to_string()], "exact": true}),
            "TENANT",
        ),
        (json!({"due_ids": [due.to_string()]}), "TENANT"),
        (json!({"due_ids": [], "exact": true}), "TENANT"),
        (
            json!({"due_ids": [due.to_string(), "999999999"], "exact": true}),
            "TENANT",
        ),
        (
            json!({"due_ids": [due.to_string()], "exact": true}),
            "OWNER",
        ),
    ] {
        let tx = client
            .transaction()
            .await
            .expect("begin denied transaction");
        tx.execute(
            "SELECT set_config('sitepulse.audit_context', $1, true)",
            &[&context],
        )
        .await
        .expect("set audit context");
        let selected = selected.to_string();
        let error = tx
            .execute(
                "INSERT INTO payment_intents
             (site_id, unit_id, debtor_type, payer_name, amount, provider, provider_ref,
              status, designation, created_by)
             VALUES ($1, $2, $3, 'Former resident', 1.00, 'SANDBOX',
                     'denied-test', 'CREATED', $4::text::jsonb, $5)",
                &[&site_id, &unit_id, &debtor, &selected, &actor],
            )
            .await
            .expect_err("invalid historical intent must be denied");
        assert_eq!(
            error.code(),
            Some(&tokio_postgres::error::SqlState::INSUFFICIENT_PRIVILEGE)
        );
        tx.rollback().await.expect("rollback denied insert");
    }
    let tx = client.transaction().await.expect("begin denied update");
    tx.execute(
        "SELECT set_config('sitepulse.audit_context', $1, true)",
        &[&context],
    )
    .await
    .expect("set audit context");
    let error = tx
        .execute(
            "UPDATE payment_intents SET payer_name='Changed' WHERE id=$1",
            &[&intent],
        )
        .await
        .expect_err("historical exception must not permit updates");
    assert_eq!(
        error.code(),
        Some(&tokio_postgres::error::SqlState::INSUFFICIENT_PRIVILEGE)
    );
    tx.rollback().await.expect("rollback denied update");
}
