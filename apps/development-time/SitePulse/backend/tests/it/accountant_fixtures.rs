//! Accountants in fixtures have signed their data processing agreement (RL-4).

use chrono::NaiveDate;
use sitepulse_backend::models::{AccountantDataAgreement, Role};
use sitepulse_backend::state::AppState;

/// Record the agreement for every accountant on every site they are assigned to.
pub async fn record_agreements(state: &AppState) {
    let mut inner = state.inner.write().await;
    let assigned: Vec<(String, String)> = inner
        .users
        .iter()
        .filter(|u| u.role == Role::Accountant)
        .map(|u| (u.id.clone(), u.site_id.clone()))
        .chain(
            inner
                .user_site_roles
                .iter()
                .filter(|r| r.role == Role::Accountant)
                .map(|r| (r.user_id.clone(), r.site_id.clone())),
        )
        .collect();
    for (user_id, site_id) in assigned {
        inner
            .accountant_data_agreements
            .push(AccountantDataAgreement {
                user_id,
                site_id,
                signed_on: NaiveDate::from_ymd_opt(2025, 1, 1).unwrap(),
                reference: "DPA-TEST".to_string(),
            });
    }
}
