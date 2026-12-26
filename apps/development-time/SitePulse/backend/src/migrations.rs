//! Versioned schema migrations.
//!
//! `backend/migrations/V<n>__<name>.sql` is the only schema source. Each file is
//! applied once, in version order, inside its own transaction, and recorded in
//! `schema_migrations` with a SHA-256 checksum. An applied migration whose file
//! later changes stops startup: released migrations are append-only.
//!
//! Databases created before this runner existed re-ran every schema file on each
//! boot, so all migrations are idempotent; on such a database the pending ones
//! are simply applied once and recorded.

use deadpool_postgres::Pool;
use sha2::{Digest, Sha256};

pub struct Migration {
    pub version: i32,
    pub name: &'static str,
    pub sql: &'static str,
}

macro_rules! migration {
    ($v:expr, $file:literal) => {
        Migration {
            version: $v,
            name: $file,
            sql: include_str!(concat!("../migrations/", $file)),
        }
    };
}

pub const MIGRATIONS: &[Migration] = &[
    migration!(1, "V1__init_schema.sql"),
    migration!(2, "V2__saas_multi_tenancy.sql"),
    migration!(3, "V3__auth_and_permission_providers.sql"),
    migration!(4, "V4__site_bank_account.sql"),
    migration!(5, "V5__payment_tracking_and_receipts.sql"),
    migration!(6, "V6__capital_expenditure_and_fixtures.sql"),
    migration!(7, "V7__viable_occupancy_ownership_and_identity.sql"),
    migration!(8, "V8__schema_integrity_fixes.sql"),
    migration!(9, "V9__referential_and_financial_integrity.sql"),
    migration!(10, "V10__ledger_and_referential_integrity.sql"),
    migration!(11, "V11__consolidate_household_members.sql"),
    migration!(12, "V12__financial_and_tenancy_remediation.sql"),
    migration!(13, "V13__security_hardening.sql"),
    migration!(14, "V14__referential_ledger_and_vocabulary_integrity.sql"),
    migration!(15, "V15__duplicated_facts_sync_and_pii.sql"),
    migration!(16, "V16__payment_ledger_integrity.sql"),
    migration!(17, "V17__payment_ledger_hardening.sql"),
    migration!(18, "V18__payments_phase2.sql"),
    migration!(19, "V19__authentication_authorization_audit.sql"),
    migration!(20, "V20__payments_phase3.sql"),
    migration!(21, "V21__person_tenant_scope_and_account_activation.sql"),
    migration!(22, "V22__household_relationship_codes.sql"),
    migration!(23, "V23__derived_person_roles.sql"),
    migration!(24, "V24__person_contact_preferences.sql"),
    migration!(25, "V25__tenant_row_level_security.sql"),
    migration!(26, "V26__saas_site_onboarding_scope.sql"),
    migration!(27, "V27__seed_initial_owner_occupancies.sql"),
    migration!(28, "V28__site_announcements.sql"),
    migration!(29, "V29__allow_reuse_of_deleted_site_slugs.sql"),
    migration!(
        30,
        "V30__release_identity_uniqueness_for_archived_records.sql"
    ),
    migration!(31, "V31__unit_state_model.sql"),
    migration!(32, "V32__unit_responsible_contact.sql"),
    migration!(33, "V33__person_schema_foundations.sql"),
    migration!(34, "V34__person_merge_canonical.sql"),
    migration!(35, "V35__role_free_person_cards.sql"),
    migration!(36, "V36__revoke_migration_helpers_from_public.sql"),
    migration!(37, "V37__canonical_billing_period_and_accrual_runs.sql"),
    migration!(38, "V38__accrual_corrections.sql"),
    migration!(39, "V39__advance_exit_settlements.sql"),
    migration!(40, "V40__late_fee_accruals.sql"),
    migration!(41, "V41__penalty_reevaluation_adjustments.sql"),
    migration!(42, "V42__accrual_schedule.sql"),
    migration!(43, "V43__billing_period_close_snapshots.sql"),
    migration!(44, "V44__occupancy_aware_dues_proration.sql"),
    migration!(45, "V45__effective_due_date.sql"),
    migration!(46, "V46__supplementary_charges.sql"),
    migration!(47, "V47__tenant_joint_liability_owners.sql"),
    migration!(48, "V48__seller_pays_overrides.sql"),
    migration!(49, "V49__reconciliation_match_assignments.sql"),
    migration!(50, "V50__dues_liabilities_liable_person_unique_index.sql"),
    migration!(51, "V51__unit_monthly_tariff_override.sql"),
    migration!(52, "V52__person_advance_holds.sql"),
    migration!(53, "V53__child_table_tenant_rls.sql"),
    migration!(54, "V54__tenant_rls_fail_closed.sql"),
    migration!(55, "V55__system_reference_tables.sql"),
    migration!(56, "V56__tenant_rls_platform_guard.sql"),
    migration!(57, "V57__invitation_token_site.sql"),
    migration!(58, "V58__dues_period_status_matches_enum.sql"),
    migration!(59, "V59__expense_booked_on.sql"),
    migration!(60, "V60__dues_period_reopen_self_approval.sql"),
    migration!(61, "V61__dues_period_reopen_stable_actor_ids.sql"),
    migration!(62, "V62__serialize_site_manager_roster.sql"),
    migration!(63, "V63__billing_period_close_policy.sql"),
    migration!(64, "V64__payment_promises.sql"),
    migration!(65, "V65__payment_promises_debtor_scope.sql"),
    migration!(66, "V66__dues_period_status_open_default.sql"),
    migration!(67, "V67__period_lifecycle_states.sql"),
    migration!(68, "V68__fiscal_year_lifecycle.sql"),
    migration!(69, "V69__period_close_accepted_warnings.sql"),
    migration!(70, "V70__responsibility_transfer_correction.sql"),
    migration!(71, "V71__payment_value_date.sql"),
    migration!(72, "V72__period_notification_categories.sql"),
    migration!(73, "V73__accountant_role_and_assignments.sql"),
    migration!(74, "V74__fiscal_year_snapshots.sql"),
    migration!(75, "V75__serialize_period_approver_roster.sql"),
    migration!(76, "V76__professional_accounts.sql"),
    migration!(77, "V77__site_mode.sql"),
    migration!(78, "V78__fiscal_year_audit_report.sql"),
    migration!(79, "V79__auditor_review_interval.sql"),
    migration!(80, "V80__fiscal_year_assembly_decisions.sql"),
    migration!(81, "V81__management_terms.sql"),
    migration!(82, "V82__assembly_manager_releases.sql"),
    migration!(83, "V83__assembly_schedule.sql"),
    migration!(84, "V84__assembly_adopted_budget.sql"),
    migration!(85, "V85__management_handovers.sql"),
    migration!(86, "V86__reopen_request_additional_periods.sql"),
    migration!(87, "V87__self_approved_corrections_and_adjustments.sql"),
    migration!(88, "V88__bank_reconciliation_run_account.sql"),
    migration!(89, "V89__period_close_change_note.sql"),
    migration!(90, "V90__dues_period_review_votes.sql"),
    migration!(91, "V91__audit_events_platform_read.sql"),
    migration!(92, "V92__password_recovery.sql"),
    migration!(93, "V93__audit_events_site_time_index.sql"),
    migration!(94, "V94__resident_issue_reports.sql"),
    migration!(95, "V95__registration_rejection_reason.sql"),
    migration!(96, "V96__capital_audit_actor_columns.sql"),
    migration!(97, "V97__site_invitation_revocation_usage.sql"),
    migration!(98, "V98__temporary_password_expiry.sql"),
    migration!(99, "V99__unit_floor_area_and_heat_allocation.sql"),
    migration!(100, "V100__widen_accrual_correction_kind.sql"),
    migration!(101, "V101__announcement_withdrawal.sql"),
    migration!(102, "V102__issue_report_follow_up.sql"),
    migration!(103, "V103__widen_accrual_correction_period.sql"),
    migration!(104, "V104__plan_approval_and_single_virman_request.sql"),
    migration!(105, "V105__payment_intent_refusal_detail.sql"),
    migration!(106, "V106__widen_dues_liability_period.sql"),
    migration!(107, "V107__announcement_edited_at.sql"),
    migration!(108, "V108__expense_rejection_actor.sql"),
    migration!(109, "V109__capital_project_lifecycle.sql"),
    migration!(110, "V110__registration_decision_history.sql"),
    migration!(111, "V111__payment_reassignments.sql"),
    migration!(112, "V112__opening_balances.sql"),
];

/// Arbitrary constant for `pg_advisory_lock`, so concurrent instances migrate one at a time.
const MIGRATION_LOCK_KEY: i64 = 0x5349_5445_5055_4C53; // "SITEPULS"

pub fn checksum(sql: &str) -> String {
    hex::encode(Sha256::digest(sql.as_bytes()))
}

/// Latest schema version known to this build.
pub fn latest_version() -> i32 {
    MIGRATIONS.last().map(|m| m.version).unwrap_or(0)
}

/// Applies pending migrations. Returns the versions applied by this call.
pub async fn run(pool: &Pool) -> crate::db::DbResult<Vec<i32>> {
    let mut client = pool.get().await?;
    // Only touch DDL when the registry is missing: a runtime identity cannot create
    // tables, and a migrated schema must let it start (it verifies instead).
    let registry: bool = client
        .query_one(
            "SELECT to_regclass('public.schema_migrations') IS NOT NULL",
            &[],
        )
        .await?
        .get(0);
    if !registry {
        client
            .batch_execute(
                "CREATE TABLE IF NOT EXISTS schema_migrations (
                 version    INT PRIMARY KEY,
                 name       TEXT NOT NULL,
                 checksum   TEXT NOT NULL,
                 applied_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
             )",
            )
            .await?;
    }
    client
        .execute("SELECT pg_advisory_lock($1)", &[&MIGRATION_LOCK_KEY])
        .await?;
    let result = apply_pending(&mut client).await;
    client
        .execute("SELECT pg_advisory_unlock($1)", &[&MIGRATION_LOCK_KEY])
        .await?;
    result
}

async fn apply_pending(client: &mut deadpool_postgres::Object) -> crate::db::DbResult<Vec<i32>> {
    let applied: std::collections::HashMap<i32, String> = client
        .query("SELECT version, checksum FROM schema_migrations", &[])
        .await?
        .into_iter()
        .map(|r| (r.get(0), r.get(1)))
        .collect();
    let mut newly = Vec::new();
    for m in MIGRATIONS {
        let sum = checksum(m.sql);
        if let Some(existing) = applied.get(&m.version) {
            if existing != &sum {
                return Err(format!(
                    "Migration {} was modified after it was applied (checksum mismatch). Add a new migration instead.",
                    m.name
                )
                .into());
            }
            continue;
        }
        // tenant-guard: platform — DDL migration runner.
        let tx = client.transaction().await?;
        // Data migrations touch tenant tables whose policies also apply to the owner
        // (FORCE ROW LEVEL SECURITY), so the run is an explicit platform transaction.
        // The GUC only takes effect once `sp_is_platform()` exists (V54); before that
        // the policies are still permissive, so binding early is harmless.
        crate::db::tenant_guard::tx_bind_platform(&tx).await?;
        tx.batch_execute(m.sql).await.map_err(|e| {
            let detail = e
                .as_db_error()
                .map(|d| format!("{} ({:?})", d.message(), d.where_()))
                .unwrap_or_else(|| e.to_string());
            format!("Migration {} failed: {}", m.name, detail)
        })?;
        tx.execute(
            "INSERT INTO schema_migrations (version, name, checksum) VALUES ($1, $2, $3)",
            &[&m.version, &m.name, &sum],
        )
        .await?;
        tx.commit().await?;
        tracing::info!("Applied migration {}", m.name);
        newly.push(m.version);
    }
    Ok(newly)
}

/// Verify production schema history without running owner-only startup maintenance.
///
/// # Errors
/// Rejects a missing, changed or unapplied migration and unavailable storage.
pub async fn verify_current(pool: &Pool) -> crate::db::DbResult<()> {
    let client = pool.get().await?;
    let rows = client
        .query(
            "SELECT version,checksum FROM schema_migrations ORDER BY version",
            &[],
        )
        .await?;
    if rows.len() != MIGRATIONS.len() {
        return Err(
            "Database migrations must be applied by the migration owner before starting production"
                .into(),
        );
    }
    for (row, migration) in rows.iter().zip(MIGRATIONS) {
        if row.get::<_, i32>(0) != migration.version
            || row.get::<_, String>(1) != checksum(migration.sql)
        {
            return Err("Database migration history does not match this application build".into());
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_migration_file_is_registered_in_order() {
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("migrations");
        let mut files: Vec<(i32, String)> = std::fs::read_dir(dir)
            .unwrap()
            .filter_map(|e| e.ok())
            .map(|e| e.file_name().to_string_lossy().into_owned())
            .filter(|n| n.starts_with('V') && n.ends_with(".sql"))
            .map(|n| (n[1..n.find("__").unwrap()].parse().unwrap(), n))
            .collect();
        files.sort();
        let registered: Vec<(i32, String)> = MIGRATIONS
            .iter()
            .map(|m| (m.version, m.name.to_string()))
            .collect();
        assert_eq!(
            registered, files,
            "MIGRATIONS must list every file in migrations/, in version order"
        );
        for w in MIGRATIONS.windows(2) {
            assert_eq!(
                w[1].version,
                w[0].version + 1,
                "versions must be contiguous"
            );
        }
    }
}
