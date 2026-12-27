//! Hydrates `AppStateInner` from PostgreSQL boot snapshots and collects provisioned batches.

use deadpool_postgres::Pool;
use rust_decimal::Decimal;
use tracing::info;

use crate::db::{
    finance_store::load_finance_book, load_budget_snapshot, load_payment_intents,
    load_snapshot_from_db, DbResult, ProvisionedSiteBatch,
};
use crate::domain::same_id;
use crate::models::IndependentUnit;
use crate::state::AppStateInner;

pub async fn load_all_from_db(pool: &Pool, state: &mut AppStateInner) -> DbResult<()> {
    let snap = load_snapshot_from_db(pool).await?;

    let (professional_roles, agreements) =
        crate::db::professional_repository::load_all(pool).await?;
    state.user_site_roles = professional_roles;
    state.accountant_data_agreements = agreements;
    state.sites = snap.sites;
    state.site_accrual_schedules = snap.site_accrual_schedules;
    state.site_modes = snap.site_modes;
    state.users = snap.users;
    detach_removed_professionals(state);
    state.units = snap.units;
    state.unit_payer_names = snap.unit_payer_names;
    state.blocks = snap.blocks;
    state.dues = snap.dues;
    state.dues_created_at = snap.dues_created_at;
    state.dues_source_period = snap.dues_source_period;
    state.joint_liability_owners = snap.joint_liability_owners;
    state.dues_periods = snap.dues_periods;
    state.fiscal_years = snap.fiscal_years;
    state.openings = snap.openings;
    state.fiscal_year_snapshots = snap.fiscal_year_snapshots;
    state.fiscal_year_audit_reports = snap.fiscal_year_audit_reports;
    state.fiscal_year_assembly_decisions = snap.fiscal_year_assembly_decisions;
    state.management_terms = snap.management_terms;
    state.audit_board_unanimity_sites = snap.audit_board_unanimity_sites;
    state.dues_period_snapshots = snap.dues_period_snapshots;
    state.dues_period_reviews = snap.dues_period_reviews;
    state.dues_period_review_votes = snap.dues_period_review_votes;
    state.auditor_review_intervals = snap.auditor_review_intervals;
    state.dues_period_reopen_requests = snap.dues_period_reopen_requests;
    state.payment_entries = snap.payment_entries;
    state.homeowner_payments = snap.homeowner_payments;
    state.payment_receipts = snap.payment_receipts;
    state.capital_projects = snap.capital_projects;
    state.capital_due_links = snap.capital_due_links;
    state.capital_disbursements = snap.capital_disbursements;
    state.pending_registrations = snap.pending_registrations;
    state.unit_members = snap.unit_members;
    state.unit_occupancies = snap.unit_occupancies;
    state.site_invite_tokens = snap.site_invite_tokens;
    state.unit_invite_tokens = snap.unit_invite_tokens;

    state.advance_balances.clear();
    for (unit_id, debtor_type, balance) in snap.advance_balances {
        state.adjust_advance(&unit_id, &debtor_type, balance);
    }
    for (unit_id, person_id, debtor_type, balance) in snap.held_advances {
        if !balance.is_zero() {
            state.hold_advance(&unit_id, &person_id, &debtor_type, balance);
        }
    }

    state.pending_exit_advance_reservations = snap.pending_exit_advance_reservations;
    state.payment_idempotency = snap.payment_idempotency;
    state.remembered_sender_ibans.clear();
    state.sender_iban_metadata.clear();
    state.reconciliation_queue = snap.reconciliation_queue;

    // SPEC-007: operating budgets, revaluation rates, liabilities' legal basis, card payment intents.
    {
        let labels: std::collections::HashMap<i64, String> = state
            .units
            .iter()
            .filter_map(|u| {
                u.id.parse::<i64>()
                    .ok()
                    .map(|id| (id, state.unit_label(&u.block_id, u.unit_number)))
            })
            .collect();
        let snapshot = load_budget_snapshot(pool, |id| {
            labels.get(&id).cloned().unwrap_or_else(|| id.to_string())
        })
        .await?;
        state.operating_budgets = snapshot.budgets;
        for rate in snapshot.rates {
            state.revaluation_rates.insert(rate.year, rate);
        }
        state.budget_required_sites = snapshot.required_sites;
        state.dues_budget_basis = snapshot.due_basis.into_iter().collect();
        state.payment_intents = load_payment_intents(pool).await?;
        info!(
            "Loaded {} operating budgets and {} payment intents from PostgreSQL",
            state.operating_budgets.len(),
            state.payment_intents.len()
        );
    }

    // SPEC-009: every payments-phase-3 aggregate.
    state.finance = load_finance_book(pool).await?;
    info!(
        "Loaded {} expenses, {} collection cases and {} notifications from PostgreSQL",
        state.finance.expenses.len(),
        state.finance.cases.len(),
        state.finance.notifications.len()
    );
    Ok(())
}

/// Copies the touched rows of `site_id` out of memory (call under the lock,
/// persist after releasing it). Rows of other sites are never included.
pub fn collect_provisioned_site_batch(
    state: &AppStateInner,
    site_id: &str,
    user_ids: &[String],
    unit_ids: &[String],
    sender_ibans: &[String],
    dues_period: &str,
) -> ProvisionedSiteBatch {
    let in_site = |s: &str| same_id(s, site_id);
    let units: Vec<IndependentUnit> = state
        .units
        .iter()
        .filter(|u| in_site(&u.site_id) && unit_ids.contains(&u.id))
        .cloned()
        .collect();
    ProvisionedSiteBatch {
        site: state.sites.iter().find(|s| in_site(&s.id)).cloned(),
        users: state
            .users
            .iter()
            .filter(|u| in_site(&u.site_id) && user_ids.contains(&u.id))
            .cloned()
            .collect(),
        new_dues: state
            .dues
            .iter()
            .filter(|d| {
                d.period == dues_period
                    && d.paid_principal + d.paid_penalty == Decimal::ZERO
                    && units.iter().any(|u| u.id == d.unit_id)
            })
            .cloned()
            .collect(),
        sender_ibans: sender_ibans
            .iter()
            .filter_map(|iban| {
                let unit = state.remembered_sender_ibans.get(iban)?;
                if !units.iter().any(|u| &u.id == unit) {
                    return None;
                }
                let meta = state.sender_iban_metadata.get(iban);
                Some((
                    iban.clone(),
                    unit.clone(),
                    meta.and_then(|m| m.0.clone()),
                    meta.and_then(|m| m.1.clone()),
                ))
            })
            .collect(),
        payer_names: units
            .iter()
            .filter_map(|u| {
                state
                    .unit_payer_names
                    .get(&u.id)
                    .map(|n| (u.id.clone(), n.clone()))
            })
            .collect(),
        units,
    }
}

/// A removed accountant or auditor keeps the stored role but no role row; the
/// read model drops the site, as removal does, so no site lookup counts them.
fn detach_removed_professionals(state: &mut AppStateInner) {
    use crate::models::Role;
    for user in &mut state.users {
        if matches!(user.role, Role::Accountant | Role::Auditor)
            && !state.user_site_roles.iter().any(|row| {
                row.role == user.role
                    && same_id(&row.user_id, &user.id)
                    && same_id(&row.site_id, &user.site_id)
            })
        {
            user.site_id = String::new();
        }
    }
}

#[cfg(test)]
mod detach_tests {
    use super::*;
    use crate::models::{Role, User, UserSiteRoleRecord};

    fn user(id: &str, role: Role) -> User {
        User {
            id: id.to_string(),
            site_id: "1".to_string(),
            full_name: String::new(),
            email: format!("{id}@example.test"),
            phone: String::new(),
            password_hash: None,
            role,
            must_change_password: false,
            auth_provider: crate::models::AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::DateTime::UNIX_EPOCH,
            person_id: None,
        }
    }

    #[test]
    fn a_removed_auditor_is_not_counted_on_the_site_after_a_reload() {
        let mut state = AppStateInner {
            temporary_password_expiry: Default::default(),
            users: vec![
                user("kept", Role::Auditor),
                user("removed", Role::Auditor),
                user("manager", Role::SiteManager),
            ],
            user_site_roles: vec![UserSiteRoleRecord {
                user_id: "kept".to_string(),
                site_id: "1".to_string(),
                role: Role::Auditor,
            }],
            ..AppStateInner::default()
        };

        detach_removed_professionals(&mut state);

        let sites: Vec<&str> = state.users.iter().map(|u| u.site_id.as_str()).collect();
        assert_eq!(sites, ["1", "", "1"]);
    }
}
