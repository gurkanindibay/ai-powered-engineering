use super::*;
use crate::services::reconciliation_store::{reconciliation_store, ReconciliationStore};

pub async fn remember_sender_iban(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Json(mut payload): Json<RememberSenderIbanRequest>,
) -> Result<Json<RememberSenderIbanResponse>, (StatusCode, String)> {
    scope.pin(&mut payload.site_id)?;
    let clean = payload.sender_iban.replace(' ', "").to_uppercase();
    if clean.is_empty() {
        return Err((
            StatusCode::BAD_REQUEST,
            "Sender IBAN cannot be empty.".to_string(),
        ));
    }
    let in_site = {
        let inner = state.inner.read().await;
        inner.units.iter().any(|u| {
            crate::auth::same_id(&u.id, &payload.unit_id)
                && crate::auth::same_id(&u.site_id, &payload.site_id)
        })
    };
    if !in_site {
        return Err((
            StatusCode::NOT_FOUND,
            format!("Unit '{}' not found in this site.", payload.unit_id),
        ));
    }

    // Database first, without the global lock; memory follows on success.
    if let Some(ref pool) = state.pool {
        crate::services::ReconciliationService::save_remembered_sender_iban(
            pool,
            &clean,
            &payload.unit_id,
            payload.sender_name.as_deref(),
            None,
        )
        .await
        .map_err(|e| {
            (
                StatusCode::SERVICE_UNAVAILABLE,
                crate::error::sanitized("Database write failed", &e),
            )
        })?;
    }
    if state.db_pool().is_none() {
        let mut inner = state.inner.write().await;
        inner
            .remembered_sender_ibans
            .insert(clean.clone(), payload.unit_id.clone());
        if let Some(ref sender_name) = payload.sender_name {
            inner
                .sender_iban_metadata
                .insert(clean.clone(), (Some(sender_name.clone()), None));
        }
    }

    Ok(Json(RememberSenderIbanResponse {
        success: true,
        unit_id: payload.unit_id,
        sender_iban: clean,
        message: "Sender IBAN successfully mapped and remembered for automated future matching."
            .to_string(),
    }))
}

// 8b. Homeowner Payment Matching Criteria Handlers
pub async fn get_unit_matching_criteria(
    ctx: crate::authorization::AuthzContext,
    Path(unit_id): Path<String>,
    State(state): State<AppState>,
) -> Result<Json<UnitMatchingCriteriaDto>, (StatusCode, String)> {
    let mut criteria = load_unit_matching_criteria(&unit_id, &state).await?;
    if ctx.claims.role == crate::models::Role::HomeResident {
        // A resident may see their own identity, never the owner's payer data.
        let inner = state.inner.read().await;
        let name = inner
            .users
            .iter()
            .find(|user| {
                crate::auth::same_id(&user.id, &ctx.claims.sub)
                    && crate::auth::same_id(&user.site_id, &ctx.claims.site_id)
            })
            .map(|user| user.full_name.clone())
            .unwrap_or_default();
        criteria.0.resident_name = name.clone();
        let name_key = payer_name_key(&name);
        criteria
            .0
            .registered_payer_names
            .retain(|payer| !name_key.is_empty() && payer_name_key(payer) == name_key);
        criteria.0.remembered_ibans.clear();
    }
    Ok(criteria)
}

// Preserve accents while matching the case variants of Turkish names.
fn payer_name_key(name: &str) -> String {
    name.to_lowercase().replace("i\u{307}", "i")
}

async fn load_unit_matching_criteria(
    unit_id: &str,
    state: &AppState,
) -> Result<Json<UnitMatchingCriteriaDto>, (StatusCode, String)> {
    let (unit, site_id, owner_name, registered_payer_names, recommended_desc, block_name) = {
        let inner = state.inner.read().await;
        let unit = inner
            .units
            .iter()
            .find(|unit| crate::auth::same_id(&unit.id, unit_id))
            .cloned()
            .ok_or_else(|| {
                (
                    StatusCode::NOT_FOUND,
                    format!("Unit '{}' not found", unit_id),
                )
            })?;
        let owner_name = unit
            .owner_user_id
            .as_ref()
            .and_then(|uid| inner.users.iter().find(|user| &user.id == uid))
            .map(|user| user.full_name.clone())
            .unwrap_or_default();
        let payer_names = inner
            .unit_payer_names
            .get(unit_id)
            .cloned()
            .unwrap_or_else(|| vec![owner_name.clone()]);
        let recommended_desc = inner.unit_label(&unit.block_id, unit.unit_number);
        let block_name = inner.block_label(&unit.block_id);
        (
            unit.clone(),
            unit.site_id,
            owner_name,
            payer_names,
            recommended_desc,
            block_name,
        )
    };
    let remembered = reconciliation_store(state)
        .list_sender_ibans(&site_id, unit_id)
        .await
        .map_err(|error| {
            (
                StatusCode::SERVICE_UNAVAILABLE,
                crate::error::sanitized("Remembered sender IBANs could not be read", &error),
            )
        })?;

    Ok(Json(UnitMatchingCriteriaDto {
        unit_id: unit.id.clone(),
        block: block_name,
        unit_number: unit.unit_number,
        resident_name: owner_name,
        virtual_iban: unit.virtual_iban.clone(),
        remembered_ibans: remembered,
        registered_payer_names,
        recommended_description: recommended_desc,
    }))
}

pub async fn add_unit_sender_iban(
    Path(unit_id): Path<String>,
    State(state): State<AppState>,
    Json(payload): Json<AddSenderIbanRequest>,
) -> Result<Json<UnitMatchingCriteriaDto>, (StatusCode, String)> {
    let clean = payload.sender_iban.replace(' ', "").to_uppercase();
    if clean.len() < 15 {
        return Err((
            StatusCode::BAD_REQUEST,
            "Geçersiz IBAN formatı (minimum 15 karakter).".to_string(),
        ));
    }

    let known = {
        let inner = state.inner.read().await;
        inner
            .units
            .iter()
            .any(|u| crate::auth::same_id(&u.id, &unit_id))
    };
    if !known {
        return Err((
            StatusCode::NOT_FOUND,
            format!("Unit '{}' not found", unit_id),
        ));
    }

    // Database first, without the global lock: (iban, unit_id) — the arguments
    // used to be swapped, so every database-backed save failed.
    if let Some(ref pool) = state.pool {
        crate::services::ReconciliationService::save_remembered_sender_iban(
            pool,
            &clean,
            &unit_id,
            payload.label.as_deref(),
            payload.bank_name.as_deref(),
        )
        .await
        .map_err(|e| {
            (
                StatusCode::SERVICE_UNAVAILABLE,
                crate::error::sanitized("Database write failed", &e),
            )
        })?;
    }
    if state.db_pool().is_none() {
        let mut inner = state.inner.write().await;
        inner
            .remembered_sender_ibans
            .insert(clean.clone(), unit_id.clone());
        inner.sender_iban_metadata.insert(
            clean.clone(),
            (payload.label.clone(), payload.bank_name.clone()),
        );
    }

    load_unit_matching_criteria(&unit_id, &state).await
}

pub async fn delete_unit_sender_iban(
    Path((unit_id, sender_iban)): Path<(String, String)>,
    State(state): State<AppState>,
) -> Result<Json<UnitMatchingCriteriaDto>, (StatusCode, String)> {
    let clean = sender_iban.replace(' ', "").to_uppercase();
    if let Some(ref pool) = state.pool {
        crate::services::ReconciliationService::delete_remembered_sender_iban(pool, &clean)
            .await
            .map_err(|e| {
                (
                    StatusCode::SERVICE_UNAVAILABLE,
                    crate::error::sanitized("Database write failed", &e),
                )
            })?;
    }

    if state.db_pool().is_none() {
        let mut inner = state.inner.write().await;
        if let Some(mapped_unit) = inner.remembered_sender_ibans.get(&clean) {
            if mapped_unit == &unit_id {
                inner.remembered_sender_ibans.remove(&clean);
                inner.sender_iban_metadata.remove(&clean);
            }
        }
    }

    load_unit_matching_criteria(&unit_id, &state).await
}

pub async fn update_unit_payer_names(
    Path(unit_id): Path<String>,
    State(state): State<AppState>,
    Json(payload): Json<UpdatePayerNamesRequest>,
) -> Result<Json<UnitMatchingCriteriaDto>, (StatusCode, String)> {
    let cleaned_names: Vec<String> = payload
        .payer_names
        .into_iter()
        .map(|n| n.trim().to_string())
        .filter(|n| !n.is_empty())
        .collect();

    {
        let mut inner = state.inner.write().await;
        if !inner.units.iter().any(|u| u.id == unit_id) {
            return Err((
                StatusCode::NOT_FOUND,
                format!("Unit '{}' not found", unit_id),
            ));
        }

        inner
            .unit_payer_names
            .insert(unit_id.clone(), cleaned_names.clone());
    }

    if let Some(ref pool) = state.pool {
        crate::services::ReconciliationService::save_unit_payer_names(
            pool,
            &unit_id,
            &cleaned_names,
        )
        .await
        .map_err(|e| {
            (
                StatusCode::SERVICE_UNAVAILABLE,
                crate::error::sanitized("Database write failed", &e),
            )
        })?;
    }

    load_unit_matching_criteria(&unit_id, &state).await
}

// 9. Site Bank Account Configuration Handlers (STORY-08-01)
pub async fn list_supported_banks() -> Json<Vec<SupportedBankEntry>> {
    Json(SiteBankAccountService::list_supported_banks())
}

pub async fn get_site_bank_account(
    Path(site_id): Path<String>,
    State(state): State<AppState>,
) -> Result<Json<Option<BankAccountConfigResponse>>, (StatusCode, String)> {
    // The account is optional, so a site without one answers `200 null` (#1563).
    SiteBankAccountService::new(state)
        .get_active_account(&site_id)
        .await
        .map(Json)
        .map_err(|error| {
            (
                StatusCode::SERVICE_UNAVAILABLE,
                crate::error::sanitized("Bank account could not be read", &error),
            )
        })
}

pub async fn configure_site_bank_account(
    Path(site_id): Path<String>,
    State(state): State<AppState>,
    Json(payload): Json<ConfigureBankAccountRequest>,
) -> Result<(StatusCode, Json<BankAccountConfigResponse>), crate::error::AppError> {
    let service = SiteBankAccountService::new(state);
    let res = service.configure_account(&site_id, payload).await?;
    Ok((StatusCode::OK, Json(res)))
}

// 10. Kuveyt Türk Sandbox & Flat Virtual IBAN Allocation Handlers (STORY-07-01 & STORY-07-06)
pub async fn get_or_allocate_virtual_iban(
    Path(unit_id): Path<String>,
    State(state): State<AppState>,
) -> Result<Json<serde_json::Value>, (StatusCode, String)> {
    let mut inner = state.inner.write().await;
    let unit = inner
        .units
        .iter_mut()
        .find(|u| u.id == unit_id)
        .ok_or_else(|| {
            (
                StatusCode::NOT_FOUND,
                format!("Unit '{}' not found", unit_id),
            )
        })?;

    if let Some(existing) = &unit.virtual_iban {
        return Ok(Json(json!({
            "unit_id": unit.id,
            "virtual_iban": existing,
            "formatted": VirtualIbanService::format_for_display(existing),
            "bank_code": VirtualIbanService::KUVEYT_TURK_BANK_CODE,
            "bank_name": "Kuveyt Türk Katılım Bankası",
            "status": "ALLOCATED"
        })));
    }

    let generated = VirtualIbanService::generate_virtual_iban(
        VirtualIbanService::KUVEYT_TURK_BANK_CODE,
        &unit.site_id,
        &unit.block_id,
        unit.unit_number,
    )
    .map_err(|e| (StatusCode::UNPROCESSABLE_ENTITY, e.to_string()))?;
    unit.virtual_iban = Some(generated.clone());

    Ok(Json(json!({
        "unit_id": unit.id,
        "virtual_iban": generated,
        "formatted": VirtualIbanService::format_for_display(&generated),
        "bank_code": VirtualIbanService::KUVEYT_TURK_BANK_CODE,
        "bank_name": "Kuveyt Türk Katılım Bankası",
        "status": "NEWLY_ALLOCATED"
    })))
}

pub async fn get_kuveyt_turk_status(
    State(state): State<AppState>,
) -> Json<crate::services::KuveytTurkSandboxConfig> {
    let inner = state.inner.read().await;
    let service = KuveytTurkSandboxService::new();
    let config = service.get_config_status(inner.kuveyt_turk_client_id.as_deref());
    Json(config)
}

pub async fn configure_kuveyt_turk(
    State(state): State<AppState>,
    Json(payload): Json<crate::services::ConfigureKuveytTurkRequest>,
) -> (StatusCode, Json<crate::services::KuveytTurkSandboxConfig>) {
    let mut inner = state.inner.write().await;
    inner.kuveyt_turk_client_id = Some(payload.client_id.trim().to_string());
    inner.kuveyt_turk_client_secret = Some(payload.client_secret.trim().to_string());

    let service = KuveytTurkSandboxService::new();
    let config = service.get_config_status(inner.kuveyt_turk_client_id.as_deref());
    (StatusCode::OK, Json(config))
}

pub async fn test_kuveyt_turk_connection(
    State(state): State<AppState>,
    Json(payload): Json<Option<crate::services::ConfigureKuveytTurkRequest>>,
) -> Result<Json<crate::services::KuveytTurkProbeResult>, (StatusCode, String)> {
    let (client_id, client_secret) = {
        let inner = state.inner.read().await;
        if let Some(req) = payload {
            (req.client_id, req.client_secret)
        } else {
            let id = inner
                .kuveyt_turk_client_id
                .clone()
                .or_else(|| std::env::var("KT_CLIENT_ID").ok())
                .unwrap_or_default();
            let secret = inner
                .kuveyt_turk_client_secret
                .clone()
                .or_else(|| std::env::var("KT_CLIENT_SECRET").ok())
                .unwrap_or_default();
            (id, secret)
        }
    };

    if client_id.trim().is_empty() || client_secret.trim().is_empty() {
        return Err((
            StatusCode::BAD_REQUEST,
            "Client ID and Client Secret are required to test connection with Kuveyt Türk Sandbox."
                .to_string(),
        ));
    }

    let service = KuveytTurkSandboxService::new();
    let probe = service
        .test_connection(&client_id, &client_secret)
        .await
        .map_err(|e| {
            (
                StatusCode::INTERNAL_SERVER_ERROR,
                crate::error::sanitized("Internal error", &e),
            )
        })?;

    Ok(Json(probe))
}

// 11. Bank Incoming Webhook & Real-Time Virtual IBAN Settlement (STORY-07-03)
/// Header carrying `hex(HMAC-SHA256(SITEPULSE_BANK_WEBHOOK_SECRET, raw_body))`.
pub const BANK_WEBHOOK_SIGNATURE_HEADER: &str = "x-sitepulse-signature";
