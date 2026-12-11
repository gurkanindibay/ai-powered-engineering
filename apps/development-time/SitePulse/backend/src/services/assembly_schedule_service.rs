//! Management-plan assembly schedule settings (TM-13).

use crate::{
    db::management_term_repository as repo, models::AssemblyScheduleSettings,
    services::finance_common::FinanceResult, state::AppState,
};
use sitepulse_domain::domain::FinanceError;

fn unavailable(error: impl std::fmt::Display) -> FinanceError {
    FinanceError::Unavailable(error.to_string())
}

pub async fn assembly_schedule(
    state: &AppState,
    site_id: &str,
) -> FinanceResult<AssemblyScheduleSettings> {
    let stored = repo::AssemblyScheduleRepository::for_pool(state.db_pool())
        .load(site_id)
        .await
        .map_err(unavailable)?;
    if let Some(settings) = stored {
        return Ok(settings);
    }
    Ok(state
        .inner
        .read()
        .await
        .assembly_schedule_settings
        .get(site_id)
        .cloned()
        .unwrap_or_default())
}

pub async fn set_assembly_schedule(
    state: &AppState,
    site_id: &str,
    input: AssemblyScheduleSettings,
) -> FinanceResult<()> {
    let article = input.plan_article.map(|value| value.trim().to_string());
    let valid = match (input.plan_month, article.as_deref()) {
        (None, None) => true,
        (Some(month), Some(value)) => (1..=12).contains(&month) && !value.is_empty(),
        _ => false,
    };
    if !valid {
        return Err(FinanceError::Invalid(
            "A plan month from 1 to 12 and its plan article are required together".into(),
        ));
    }
    let settings = AssemblyScheduleSettings {
        plan_month: input.plan_month,
        plan_article: article,
    };
    repo::AssemblyScheduleRepository::for_pool(state.db_pool())
        .save(site_id, &settings)
        .await
        .map_err(unavailable)?;
    state
        .inner
        .write()
        .await
        .assembly_schedule_settings
        .insert(site_id.to_string(), settings);
    tracing::info!(site_id = %site_id, "ASSEMBLY_SCHEDULE_CHANGED");
    Ok(())
}
