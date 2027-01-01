//! Regression tests for issue #2143: scheduled accrual must apply existing advances
//! under the `dues-scheduler` service identity without hitting the audit trigger guard.
//!
//! Note on `V20261229161812__allow_dues_scheduler_advance_offset.sql` (`sp_audit_domain_change()`):
//! The `payment_allocations` branch checks `pe.site_id = tenant` inside its `EXISTS` subquery.
//! That check relies on `tenant` having already been resolved earlier in `sp_audit_domain_change()`
//! from `value->>'site_id'` or from the referenced `payment_entries` row (`value->>'payment_entry_id'`)
//! before the `dues-scheduler` guard executes. Keep that ordering intact in any future revisions
//! (the merged migration file itself is immutable).

use chrono::{TimeZone, Utc};
use rust_decimal::Decimal;
use sitepulse_backend::{
    audit::{AuditContext, CONTEXT},
    models::{DebtStatus, DebtorType},
    scheduler::run_accrual_with_report,
    state::AppState,
};

fn dec(value: &str) -> Decimal {
    Decimal::from_str_exact(value).expect("valid decimal")
}

// covers: SC-07-07-14
#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn scheduled_accrual_under_dues_scheduler_applies_existing_advance() {
    let crate::test_db::TestDatabase {
        name,
        admin,
        owner,
        pool,
    } = crate::test_db::create("sched_adv_offset").await;

    let client = owner.get().await.expect("owner connection");
    let row = client
        .query_one(
            "SELECT u.id, u.site_id
               FROM units u
               JOIN sites s ON s.id = u.site_id
              WHERE s.slug = 'begonya-sitesi'
                AND u.owner_person_id IS NOT NULL
                AND u.deleted_at IS NULL
              ORDER BY u.id
              LIMIT 1",
            &[],
        )
        .await
        .expect("seed unit");
    let unit_id: i64 = row.get(0);
    let site_id: i64 = row.get(1);
    let advance = dec("249.50");

    // Ensure the unit is vacant so the newly accrued liability belongs to OWNER,
    // and clear any pre-existing open OWNER liabilities on the unit so the offset
    // targets the newly accrued period.
    client
        .execute(
            "UPDATE unit_occupancies
                SET is_active = FALSE, end_date = GREATEST(start_date, CURRENT_DATE)
              WHERE unit_id = $1 AND is_active = TRUE AND occupancy_type = 'TENANT'",
            &[&unit_id],
        )
        .await
        .expect("vacate unit tenant occupancies");
    client
        .execute(
            "UPDATE units SET tenant_person_id = NULL WHERE id = $1",
            &[&unit_id],
        )
        .await
        .expect("clear tenant");
    client
        .execute(
            "UPDATE dues_liabilities
                SET status = 'CANCELLED'
              WHERE unit_id = $1 AND debtor_type = 'OWNER' AND status NOT IN ('PAID', 'CANCELLED')",
            &[&unit_id],
        )
        .await
        .expect("cancel existing open owner dues");
    client
        .execute(
            "INSERT INTO advance_balances (unit_id, debtor_type, balance, updated_at)
             VALUES ($1, 'OWNER', $2, CURRENT_TIMESTAMP)
             ON CONFLICT (unit_id, debtor_type)
             DO UPDATE SET balance = EXCLUDED.balance, updated_at = CURRENT_TIMESTAMP",
            &[&unit_id, &advance],
        )
        .await
        .expect("seed owner advance balance");
    client
        .execute(
            "INSERT INTO advance_ledger_entries
                (unit_id, debtor_type, entry_type, amount, reference_id, description, created_at)
             VALUES ($1, 'OWNER', 'PAYMENT_SURPLUS', $2, 'SEED-2143', 'Issue 2143 test credit', CURRENT_TIMESTAMP)",
            &[&unit_id, &advance],
        )
        .await
        .expect("seed owner advance ledger entry");

    let state = AppState::with_pool(Some(pool.clone()));
    state.reload_from_db().await.expect("load read model");

    let accrued_at = Utc
        .with_ymd_and_hms(2031, 1, 2, 9, 0, 0)
        .single()
        .expect("valid timestamp");
    CONTEXT
        .scope(
            AuditContext::service("dues-scheduler"),
            run_accrual_with_report(&state, accrued_at),
        )
        .await;

    let due_row = client
        .query_opt(
            "SELECT id, principal_amount, paid_principal, status
               FROM dues_liabilities
              WHERE unit_id = $1
                AND debtor_type = 'OWNER'
                AND due_date >= DATE '2031-01-01'
                AND status <> 'CANCELLED'
              ORDER BY due_date ASC, id ASC
              LIMIT 1",
            &[&unit_id],
        )
        .await
        .expect("query accrued due");
    let remaining_advance: Decimal = client
        .query_one(
            "SELECT balance FROM advance_balances WHERE unit_id = $1 AND debtor_type = 'OWNER'",
            &[&unit_id],
        )
        .await
        .expect("query advance balance")
        .get(0);
    let receipt_row = client
        .query_opt(
            "SELECT id, total_amount, receipt_type
               FROM payment_receipts
              WHERE site_id = $1 AND unit_id = $2 AND payment_channel = 'INTER_LEDGER'
              ORDER BY id DESC
              LIMIT 1",
            &[&site_id, &unit_id],
        )
        .await
        .expect("query offset receipt");
    let entry_row = client
        .query_opt(
            "SELECT id, amount, entry_type
               FROM payment_entries
              WHERE site_id = $1 AND unit_id = $2 AND payment_channel = 'INTER_LEDGER'
              ORDER BY id DESC
              LIMIT 1",
            &[&site_id, &unit_id],
        )
        .await
        .expect("query offset entry");
    let allocation_principal: Option<Decimal> = match (&due_row, &entry_row) {
        (Some(d), Some(e)) => {
            let due_id: i64 = d.get(0);
            let entry_id: i64 = e.get(0);
            client
                .query_opt(
                    "SELECT principal_amount
                       FROM payment_allocations
                      WHERE payment_entry_id = $1 AND dues_liability_id = $2",
                    &[&entry_id, &due_id],
                )
                .await
                .expect("query offset allocation")
                .map(|r| r.get(0))
        }
        _ => None,
    };
    let audit_row = receipt_row.as_ref().map(|r| r.get::<_, i64>(0).to_string());
    let audit_actor: Option<(String, Option<String>)> = match audit_row {
        Some(ref resource_id) => client
            .query_opt(
                "SELECT actor_kind, actor_id
                   FROM audit_events
                  WHERE site_id = $1
                    AND action = 'LEDGER_TRANSFER'
                    AND resource_type = 'payment_receipts'
                    AND resource_id = $2
                  ORDER BY event_id DESC
                  LIMIT 1",
                &[&site_id, resource_id],
            )
            .await
            .expect("query audit event")
            .map(|r| (r.get(0), r.get(1))),
        None => None,
    };
    let integrity_violations: i64 = client
        .query_one("SELECT COUNT(*) FROM v_integrity_violations", &[])
        .await
        .expect("query integrity violations")
        .get(0);

    let (mem_advance, mem_paid_principal) = {
        let inner = state.inner.read().await;
        let unit_key = unit_id.to_string();
        let adv = inner.advance_of(&unit_key, "OWNER");
        let paid = due_row.as_ref().and_then(|d| {
            let id = d.get::<_, i64>(0).to_string();
            inner
                .dues
                .iter()
                .find(|item| item.id == id)
                .map(|item| item.paid_principal)
        });
        (adv, paid)
    };

    drop(client);
    drop(state);
    drop(pool);
    if let Ok(admin_client) = admin.get().await {
        let _ = admin_client
            .batch_execute(&format!("DROP DATABASE IF EXISTS {name} WITH (FORCE)"))
            .await;
    }

    let due_row = due_row.expect("new owner liability should be accrued");
    let principal: Decimal = due_row.get(1);
    let paid_principal: Decimal = due_row.get(2);
    let status: String = due_row.get(3);
    assert!(
        principal > advance,
        "seed monthly dues ({principal}) should exceed advance ({advance}) for partial offset check"
    );
    assert_eq!(
        paid_principal, advance,
        "advance must be applied to accrued due"
    );
    assert_eq!(status, "PARTIALLY_PAID");
    assert_eq!(remaining_advance, Decimal::ZERO);
    assert_eq!(mem_advance, Decimal::ZERO);
    assert_eq!(mem_paid_principal, Some(advance));

    let receipt_row = receipt_row.expect("INTER_LEDGER receipt must be written");
    assert_eq!(receipt_row.get::<_, Decimal>(1), advance);
    assert_eq!(receipt_row.get::<_, String>(2), "COLLECTION");

    let entry_row = entry_row.expect("INTER_LEDGER entry must be written");
    assert_eq!(entry_row.get::<_, Decimal>(1), advance);
    assert_eq!(entry_row.get::<_, String>(2), "COLLECTION");

    assert_eq!(allocation_principal, Some(advance));
    assert_eq!(
        audit_actor,
        Some(("SERVICE".to_string(), Some("dues-scheduler".to_string())))
    );
    assert_eq!(integrity_violations, 0);
}

#[tokio::test]
#[ignore = "needs PostgreSQL (DB_PASS); run by the rust-db-test gate"]
async fn dues_scheduler_trigger_still_rejects_non_offset_writes() {
    let crate::test_db::TestDatabase {
        name,
        admin,
        owner,
        pool,
    } = crate::test_db::create("sched_trigger_guard").await;

    let mut client = owner.get().await.expect("owner connection");
    let row = client
        .query_one(
            "SELECT u.id, u.site_id
               FROM units u
               JOIN sites s ON s.id = u.site_id
              WHERE s.slug = 'begonya-sitesi' AND u.deleted_at IS NULL
              ORDER BY u.id
              LIMIT 1",
            &[],
        )
        .await
        .expect("seed unit");
    let unit_id: i64 = row.get(0);
    let site_id: i64 = row.get(1);
    let due_id: i64 = client
        .query_one(
            "INSERT INTO dues_liabilities
                (unit_id, period, principal_amount, delay_penalty,
                 due_date, status, paid_principal, paid_penalty, paid_amount,
                 debtor_type, expense_type)
             VALUES ($1, '2032-01', 100.00, 0.00,
                     DATE '2032-01-15', 'PENDING', 0.00, 0.00, 0.00,
                     'OWNER', 'OPERATIONAL_DUES')
             RETURNING id",
            &[&unit_id],
        )
        .await
        .expect("seed liability")
        .get(0);

    // Seed baseline records outside `dues-scheduler` so we can verify UPDATE/DELETE
    // and non-INTER_LEDGER allocation inserts hit the trigger rather than FK/CHECK errors.
    let bank_receipt_id: i64 = client
        .query_one(
            "INSERT INTO payment_receipts
                (site_id, unit_id, receipt_number, sequence_number, payer_name, payer_role,
                 total_amount, payment_channel, allocated_principal, allocated_penalty,
                 allocated_advance, allocation_breakdown, is_rent_offset_eligible,
                 verification_hash, issued_at, receipt_type)
             VALUES ($1, $2, 'TAH-2032-900001', 900001, 'Seed Owner', 'OWNER',
                     10.00, 'BANK_TRANSFER', 10.00, 0.00, 0.00, '[]'::jsonb, FALSE,
                     'hash-bank-1', CURRENT_TIMESTAMP, 'COLLECTION')
             RETURNING id",
            &[&site_id, &unit_id],
        )
        .await
        .expect("seed bank receipt")
        .get(0);
    let bank_entry_id: i64 = client
        .query_one(
            "INSERT INTO payment_entries
                (site_id, unit_id, payer_name, payer_role, receipt_id, amount,
                 payment_channel, settlement_status, payment_date, created_at, entry_type)
             VALUES ($1, $2, 'Seed Owner', 'OWNER', $3, 10.00,
                     'BANK_TRANSFER', 'SETTLED', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 'COLLECTION')
             RETURNING id",
            &[&site_id, &unit_id, &bank_receipt_id],
        )
        .await
        .expect("seed bank entry")
        .get(0);
    let virman_receipt_id: i64 = client
        .query_one(
            "INSERT INTO payment_receipts
                (site_id, unit_id, receipt_number, sequence_number, payer_name, payer_role,
                 total_amount, payment_channel, allocated_principal, allocated_penalty,
                 allocated_advance, allocation_breakdown, is_rent_offset_eligible,
                 verification_hash, issued_at, receipt_type)
             VALUES ($1, $2, 'TAH-2032-900002', 900002, 'Seed Owner', 'OWNER',
                     10.00, 'INTER_LEDGER', 10.00, 0.00, 0.00, '[]'::jsonb, FALSE,
                     'hash-virman-1', CURRENT_TIMESTAMP, 'COLLECTION')
             RETURNING id",
            &[&site_id, &unit_id],
        )
        .await
        .expect("seed virman receipt")
        .get(0);
    let virman_entry_id: i64 = client
        .query_one(
            "INSERT INTO payment_entries
                (site_id, unit_id, payer_name, payer_role, receipt_id, amount,
                 payment_channel, settlement_status, payment_date, created_at, entry_type)
             VALUES ($1, $2, 'Seed Owner', 'OWNER', $3, 10.00,
                     'INTER_LEDGER', 'SETTLED', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 'COLLECTION')
             RETURNING id",
            &[&site_id, &unit_id, &virman_receipt_id],
        )
        .await
        .expect("seed virman entry")
        .get(0);
    let virman_alloc_id: i64 = client
        .query_one(
            "INSERT INTO payment_allocations
                (payment_entry_id, dues_liability_id, principal_amount, penalty_amount, created_at)
             VALUES ($1, $2, 10.00, 0.00, CURRENT_TIMESTAMP)
             RETURNING id",
            &[&virman_entry_id, &due_id],
        )
        .await
        .expect("seed virman allocation")
        .get(0);

    let unused_bank_receipt_id: i64 = client
        .query_one(
            "INSERT INTO payment_receipts
                (site_id, unit_id, receipt_number, sequence_number, payer_name, payer_role,
                 total_amount, payment_channel, allocated_principal, allocated_penalty,
                 allocated_advance, allocation_breakdown, is_rent_offset_eligible,
                 verification_hash, issued_at, receipt_type)
             VALUES ($1, $2, 'TAH-2032-900003', 900003, 'Seed Owner', 'OWNER',
                     10.00, 'BANK_TRANSFER', 10.00, 0.00, 0.00, '[]'::jsonb, FALSE,
                     'hash-bank-2', CURRENT_TIMESTAMP, 'COLLECTION')
             RETURNING id",
            &[&site_id, &unit_id],
        )
        .await
        .expect("seed unused bank receipt")
        .get(0);
    let unused_reversal_receipt_id: i64 = client
        .query_one(
            "INSERT INTO payment_receipts
                (site_id, unit_id, receipt_number, sequence_number, payer_name, payer_role,
                 total_amount, payment_channel, allocated_principal, allocated_penalty,
                 allocated_advance, allocation_breakdown, is_rent_offset_eligible,
                 verification_hash, issued_at, receipt_type, reverses_receipt_id)
             VALUES ($1, $2, 'IAD-2032-900004', 900004, 'Seed Owner', 'OWNER',
                     10.00, 'INTER_LEDGER', 10.00, 0.00, 0.00, '[]'::jsonb, FALSE,
                     'hash-rev-2', CURRENT_TIMESTAMP, 'REVERSAL', $3)
             RETURNING id",
            &[&site_id, &unit_id, &virman_receipt_id],
        )
        .await
        .expect("seed unused reversal receipt")
        .get(0);

    let tx = client.transaction().await.expect("begin guard tx");
    tx.execute(
        "SELECT set_config('sitepulse.audit_context', $1, true)",
        &[&r#"{"actor_kind":"SERVICE","actor_id":"dues-scheduler","request_id":"test-2143"}"#],
    )
    .await
    .expect("set dues-scheduler audit context");

    let cases: Vec<(&str, &str, &str, String)> = vec![
        (
            "manual_cash_receipt_insert",
            "42501",
            "Scheduler identity cannot perform this action",
            format!(
                "INSERT INTO payment_receipts
                    (site_id, unit_id, receipt_number, sequence_number, payer_name, payer_role,
                     total_amount, payment_channel, allocated_principal, allocated_penalty,
                     allocated_advance, allocation_breakdown, is_rent_offset_eligible,
                     verification_hash, issued_at, receipt_type)
                 VALUES ({site_id}, {unit_id}, 'TAH-2032-910001', 910001, 'Owner', 'OWNER',
                         10.00, 'MANUAL_CASH', 10.00, 0.00, 0.00, '[]'::jsonb, FALSE,
                         'hash-cash', CURRENT_TIMESTAMP, 'COLLECTION')"
            ),
        ),
        (
            "reversal_inter_ledger_receipt_insert",
            "42501",
            "Scheduler identity cannot perform this action",
            format!(
                "INSERT INTO payment_receipts
                    (site_id, unit_id, receipt_number, sequence_number, payer_name, payer_role,
                     total_amount, payment_channel, allocated_principal, allocated_penalty,
                     allocated_advance, allocation_breakdown, is_rent_offset_eligible,
                     verification_hash, issued_at, receipt_type, reverses_receipt_id)
                 VALUES ({site_id}, {unit_id}, 'IAD-2032-910002', 910002, 'Owner', 'OWNER',
                         10.00, 'INTER_LEDGER', 10.00, 0.00, 0.00, '[]'::jsonb, FALSE,
                         'hash-rev-r', CURRENT_TIMESTAMP, 'REVERSAL', {bank_receipt_id})"
            ),
        ),
        (
            "bank_transfer_entry_insert",
            "42501",
            "Scheduler identity cannot perform this action",
            format!(
                "INSERT INTO payment_entries
                    (site_id, unit_id, payer_name, payer_role, receipt_id, amount,
                     payment_channel, settlement_status, payment_date, created_at, entry_type)
                 VALUES ({site_id}, {unit_id}, 'Owner', 'OWNER', {unused_bank_receipt_id}, 10.00,
                         'BANK_TRANSFER', 'SETTLED', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, 'COLLECTION')"
            ),
        ),
        (
            "reversal_inter_ledger_entry_insert",
            "42501",
            "Scheduler identity cannot perform this action",
            format!(
                "INSERT INTO payment_entries
                    (site_id, unit_id, payer_name, payer_role, receipt_id, amount,
                     payment_channel, settlement_status, payment_date, created_at,
                     entry_type, reverses_entry_id, reversal_reason, recorded_by)
                 VALUES ({site_id}, {unit_id}, 'Owner', 'OWNER', {unused_reversal_receipt_id}, 10.00,
                         'INTER_LEDGER', 'REVERSED', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP,
                         'REVERSAL', {virman_entry_id}, 'test reversal', 'seed')"
            ),
        ),
        (
            "allocation_for_bank_entry_insert",
            "42501",
            "Scheduler identity cannot perform this action",
            format!(
                "INSERT INTO payment_allocations
                    (payment_entry_id, dues_liability_id, principal_amount, penalty_amount, created_at)
                 VALUES ({bank_entry_id}, {due_id}, 10.00, 0.00, CURRENT_TIMESTAMP)"
            ),
        ),
        (
            "receipt_update",
            "23000",
            "append-only",
            format!("UPDATE payment_receipts SET payer_name = 'Changed' WHERE id = {virman_receipt_id}"),
        ),
        (
            "entry_update",
            "42501",
            "Scheduler identity cannot perform this action",
            format!("UPDATE payment_entries SET payer_name = 'Changed' WHERE id = {virman_entry_id}"),
        ),
        (
            "allocation_update",
            "23000",
            "append-only",
            format!("UPDATE payment_allocations SET principal_amount = 9.00 WHERE id = {virman_alloc_id}"),
        ),
        (
            "allocation_delete",
            "23000",
            "append-only",
            format!("DELETE FROM payment_allocations WHERE id = {virman_alloc_id}"),
        ),
        (
            "site_update",
            "42501",
            "Scheduler identity cannot perform this action",
            format!("UPDATE sites SET name = 'Changed' WHERE id = {site_id}"),
        ),
    ];

    let mut failures = Vec::new();
    for (label, expected_code, expected_msg, sql) in cases {
        tx.batch_execute("SAVEPOINT sp_guard_case")
            .await
            .expect("savepoint");
        match tx.batch_execute(&sql).await {
            Ok(()) => failures.push(format!("{label}: unexpectedly succeeded")),
            Err(err) => {
                let code = err.code().map(|c| c.code());
                let msg = err
                    .as_db_error()
                    .map(|d| d.message().to_string())
                    .unwrap_or_else(|| err.to_string());
                if code != Some(expected_code) || !msg.contains(expected_msg) {
                    failures.push(format!(
                        "{label}: expected {expected_code} ({expected_msg}), got {code:?}: {msg}"
                    ));
                }
            }
        }
        tx.batch_execute("ROLLBACK TO SAVEPOINT sp_guard_case")
            .await
            .expect("rollback savepoint");
    }

    tx.rollback().await.expect("rollback guard tx");
    drop(client);
    drop(pool);
    if let Ok(admin_client) = admin.get().await {
        let _ = admin_client
            .batch_execute(&format!("DROP DATABASE IF EXISTS {name} WITH (FORCE)"))
            .await;
    }

    assert!(
        failures.is_empty(),
        "guard failures:\n{}",
        failures.join("\n")
    );
}

#[tokio::test]
async fn when_scheduled_accrual_runs_under_dues_scheduler_then_owner_advance_is_applied() {
    // The advance is offset as of "today", which is the day of the scheduled run.
    let state = AppState::new_with_test_fixtures().with_clock(crate::support::clock_at(2031, 1, 2));
    {
        let mut inner = state.inner.write().await;
        inner.dues.clear();
        inner.dues_periods.clear();
        inner.payment_receipts.clear();
        inner.payment_entries.clear();
        inner.advance_balances.clear();
        inner
            .units
            .retain(|u| u.site_id != "site-1" || u.id == "d-14");
        if let Some(unit) = inner.units.iter_mut().find(|u| u.id == "d-14") {
            unit.tenant_user_id = None;
        }
        inner.site_accrual_schedules.insert(
            "site-1".to_string(),
            sitepulse_backend::domain::accrual_schedule::AccrualSchedule {
                catch_up_limit_months: 1,
                go_live_date: chrono::NaiveDate::from_ymd_opt(2031, 1, 1),
                ..sitepulse_backend::domain::accrual_schedule::AccrualSchedule::default()
            },
        );
        inner.adjust_advance("d-14", "OWNER", dec("249.50"));
    }

    let accrued_at = Utc
        .with_ymd_and_hms(2031, 1, 2, 9, 0, 0)
        .single()
        .expect("valid timestamp");
    CONTEXT
        .scope(
            AuditContext::service("dues-scheduler"),
            run_accrual_with_report(&state, accrued_at),
        )
        .await;

    let inner = state.inner.read().await;
    let due = inner
        .dues
        .iter()
        .filter(|d| d.unit_id == "d-14")
        .min_by_key(|d| d.due_date)
        .expect("accrued due for d-14");
    assert_eq!(due.debtor_type, DebtorType::Owner);
    assert!(due.principal_amount > dec("249.50"));
    assert_eq!(due.paid_principal, dec("249.50"));
    assert!(due.status.is_collectable());
    assert_ne!(due.status, DebtStatus::Paid);
    assert_eq!(inner.advance_of("d-14", "OWNER"), Decimal::ZERO);
}
