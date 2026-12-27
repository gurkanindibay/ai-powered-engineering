//! System maintenance, site purge, and dashboard lookup database operations.

use chrono::NaiveDate;
use deadpool_postgres::Pool;
use rust_decimal::Decimal;

use super::base::{parse_id_to_i64, DbResult};
use crate::models::{IndependentUnit, PlanType, SiteStatus};

/// Site row projection returned when resolving or provisioning a site in DB mode.
pub struct ProvisionedSiteRow {
    pub id: i64,
    pub name: String,
    pub slug: Option<String>,
    pub address: Option<String>,
    pub status: SiteStatus,
    pub plan_type: PlanType,
    pub license_end_date: Option<NaiveDate>,
}

/// Deletes every row of one site in a single transaction, child tables first.
/// The append-only ledger guard (V16) is lifted for this transaction only via
/// `sitepulse.allow_ledger_purge`; callers must be non-production test rollbacks.
pub async fn purge_site_rows(pool: &Pool, site_id: i64) -> DbResult<()> {
    const UNIT_SCOPED: &[&str] = &[
        "payment_allocations WHERE payment_entry_id IN (SELECT id FROM payment_entries WHERE site_id = $1)",
        "payment_allocations WHERE dues_liability_id IN (SELECT d.id FROM dues_liabilities d JOIN units u ON u.id = d.unit_id WHERE u.site_id = $1)",
        "processed_bank_webhooks WHERE site_id = $1 OR receipt_id IN (SELECT id FROM payment_receipts WHERE site_id = $1)
             OR site_bank_account_id IN (SELECT id FROM site_bank_accounts WHERE site_id = $1)",
        "payment_entries WHERE site_id = $1 AND reverses_entry_id IS NOT NULL",
        "payment_entries WHERE site_id = $1",
        "payment_idempotency_keys WHERE site_id = $1",
        "payment_intents WHERE site_id = $1",
        "payment_receipts WHERE site_id = $1 AND reverses_receipt_id IS NOT NULL",
        "payment_receipts WHERE site_id = $1",
        "receipt_counters WHERE site_id = $1",
        "advance_ledger_entries WHERE unit_id IN (SELECT id FROM units WHERE site_id = $1)",
        "advance_balances WHERE unit_id IN (SELECT id FROM units WHERE site_id = $1)",
        "person_advance_holds WHERE site_id = $1",
        "debt_aging_snapshots WHERE site_id = $1",
        "reconciliation_queue WHERE site_id = $1",
        "unit_sender_ibans WHERE unit_id IN (SELECT id FROM units WHERE site_id = $1)",
        "unit_payer_names WHERE unit_id IN (SELECT id FROM units WHERE site_id = $1)",
        "dues_liabilities WHERE unit_id IN (SELECT id FROM units WHERE site_id = $1)",
        "operating_budgets WHERE site_id = $1",
        "occupancy_transitions WHERE site_id = $1",
        "occupancy_members WHERE occupancy_id IN (SELECT o.id FROM unit_occupancies o JOIN units u ON u.id = o.unit_id WHERE u.site_id = $1)",
        "unit_occupancies WHERE unit_id IN (SELECT id FROM units WHERE site_id = $1)",
        "unit_ownerships WHERE unit_id IN (SELECT id FROM units WHERE site_id = $1)",
        "invitation_tokens WHERE site_id = $1",
        "pending_registrations WHERE site_id = $1",
        "capital_contractor_disbursements WHERE project_id IN (SELECT id FROM capital_projects WHERE site_id = $1)",
        "capital_project_installments WHERE project_id IN (SELECT id FROM capital_projects WHERE site_id = $1)",
        "capital_projects WHERE site_id = $1",
        "dues_periods WHERE site_id = $1",
        "user_site_roles WHERE site_id = $1",
        "account_activations WHERE site_id = $1",
        "users WHERE site_id = $1",
        "units WHERE site_id = $1",
        "persons WHERE site_id = $1",
        "blocks WHERE site_id = $1",
        "house_types WHERE site_id = $1",
        "site_bank_accounts WHERE site_id = $1",
        "sites WHERE id = $1",
    ];
    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    super::tx_bind_tenant(&tx, site_id).await?;
    tx.batch_execute("SET LOCAL sitepulse.allow_ledger_purge = 'on'")
        .await?;
    for target in UNIT_SCOPED {
        let table = target.split_whitespace().next().unwrap_or_default();
        let exists: bool = tx
            .query_one("SELECT to_regclass($1) IS NOT NULL", &[&table])
            .await?
            .get(0);
        if exists {
            tx.execute(&format!("DELETE FROM {}", target), &[&site_id])
                .await?;
        }
    }
    tx.commit().await?;
    Ok(())
}

pub async fn find_site_by_id_for_provision(
    pool: &Pool,
    site_id: i64,
) -> DbResult<Option<ProvisionedSiteRow>> {
    let mut conn = pool.get().await?;
    let client = super::begin_tenant_read(&mut conn, site_id).await?;
    let row = client
        .query_opt(
            "SELECT id, name, slug, address, status, plan_type, license_end_date FROM sites WHERE id = $1",
            &[&site_id],
        )
        .await?;
    Ok(row.map(|r| ProvisionedSiteRow {
        id: r.get(0),
        name: r.get(1),
        slug: r.get(2),
        address: r.get(3),
        status: r.get(4),
        plan_type: r.get(5),
        license_end_date: r.get(6),
    }))
}

pub async fn find_or_create_site_for_provision(
    pool: &Pool,
    site_name: &str,
    slug: &str,
    license_end: NaiveDate,
) -> DbResult<(Option<ProvisionedSiteRow>, i64)> {
    // tenant-guard: platform — lookup by slug/name before creating a site on provisioning.
    let mut conn = pool.get().await?;
    let client = super::begin_platform_read(&mut conn).await?;
    let row = client
        .query_opt(
            "SELECT id, name, slug, address, status, plan_type, license_end_date FROM sites WHERE slug = $1 OR LOWER(name) = LOWER($2)",
            &[&slug, &site_name],
        )
        .await?;
    if let Some(r) = row {
        let id: i64 = r.get(0);
        return Ok((
            Some(ProvisionedSiteRow {
                id,
                name: r.get(1),
                slug: r.get(2),
                address: r.get(3),
                status: r.get(4),
                plan_type: r.get(5),
                license_end_date: r.get(6),
            }),
            id,
        ));
    }
    drop(client);
    // tenant-guard: platform — the read above is finished; the insert is its own transaction.
    let wtx = super::begin_platform_tx(&mut conn).await?;
    let ins_row = wtx
        .query_one(
            r#"
            INSERT INTO sites (name, address, slug, status, plan_type, license_end_date)
            VALUES ($1, $2, $3, 'ACTIVE', 'PREMIUM', $4)
            ON CONFLICT (slug) WHERE deleted_at IS NULL DO UPDATE SET name = EXCLUDED.name
            RETURNING id
            "#,
            &[&site_name, &"Kadıköy, İstanbul", &slug, &license_end],
        )
        .await?;
    wtx.commit().await?;
    let new_id: i64 = ins_row.get(0);
    Ok((None, new_id))
}

pub async fn find_unit_by_id_for_dashboard(pool: &Pool, unit_id: &str) -> Option<IndependentUnit> {
    // tenant-guard: platform — unit lookup by unit_id (caller middleware already scoped access).
    let mut conn = pool.get().await.ok()?;
    let num_id = parse_id_to_i64(unit_id).unwrap_or(0);
    let client = super::begin_platform_read(&mut conn).await.ok()?;
    let row = client
        .query_opt(
            "SELECT u.id, u.site_id, COALESCE(b.block_name, 'A Blok'), u.unit_number, u.floor, u.land_share, u.owner_person_id, u.tenant_person_id, u.virtual_iban, u.house_type, u.monthly_tariff_override FROM units u LEFT JOIN blocks b ON u.block_id = b.id WHERE u.id = $1 OR u.id::text = $2",
            &[&num_id, &unit_id],
        )
        .await
        .ok()??;
    let u_id: i64 = row.get(0);
    let s_id: Option<i64> = row.get(1);
    let b_name: String = row.get(2);
    let u_num: i32 = row.get(3);
    let floor: i32 = row.get(4);
    let land_share: i32 = row.get(5);
    let o_pid: Option<i64> = row.get(6);
    let t_pid: Option<i64> = row.get(7);
    let v_iban: Option<String> = row.get(8);
    let h_type: Option<String> = row.get(9);
    let m_override: Option<Decimal> = row.get(10);
    Some(IndependentUnit {
        id: u_id.to_string(),
        site_id: s_id.map(|s| s.to_string()).unwrap_or_default(),
        block_id: b_name,
        unit_number: u_num,
        floor,
        land_share,
        owner_user_id: o_pid.map(|p| format!("person-{p}")),
        tenant_user_id: t_pid.map(|p| format!("person-{p}")),
        virtual_iban: v_iban,
        house_type: h_type,
        monthly_tariff_override: m_override,
        created_on: None,
    })
}
