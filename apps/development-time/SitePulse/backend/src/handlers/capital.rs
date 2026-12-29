//! Capital projects (demirbaş): projects, installments, disbursements, unit shares.

use super::*;

pub async fn list_capital_projects(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    ctx: crate::authorization::AuthzContext,
    Query(q): Query<SiteIdParam>,
) -> Result<Json<Vec<CapitalProject>>, crate::tenancy::TenantDenied> {
    let site_id = scope.pinned(q.site_id)?;
    let service = CapitalProjectService::new(state);
    let projects = service.list_projects(&site_id).await;
    Ok(Json(
        projects.into_iter().map(|p| visible_to(&ctx, p)).collect(),
    ))
}

/// Residents read these routes through `UnitRead`; only callers who manage the
/// site get the contractor's tax number and IBAN (#2152).
fn visible_to(ctx: &crate::authorization::AuthzContext, project: CapitalProject) -> CapitalProject {
    if ctx
        .permissions
        .contains(&crate::models::Permission::SiteManage)
    {
        project
    } else {
        project.without_contractor_identifiers()
    }
}

pub async fn create_capital_project(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    ctx: crate::authorization::AuthzContext,
    Json(mut payload): Json<CreateCapitalProjectRequest>,
) -> Result<(StatusCode, Json<CapitalProject>), crate::error::AppError> {
    scope.pin_opt(&mut payload.site_id)?;
    let service = CapitalProjectService::new(state);
    let project = service
        .create_project_as(payload, Some(&ctx.claims.sub))
        .await?;
    Ok((StatusCode::CREATED, Json(project)))
}

/// Loads a capital project and checks it belongs to the caller's tenant. A
/// foreign project is reported as not found (no cross-tenant existence oracle).
/// The middleware cannot check these routes: their path id is a project id.
pub(crate) async fn scoped_capital_project(
    state: &AppState,
    scope: &crate::tenancy::TenantScope,
    id: &str,
) -> Result<CapitalProject, crate::error::AppError> {
    let not_found = || crate::error::AppError::not_found("Demirbaş projesi bulunamadı.");
    let project = CapitalProjectService::new(state.clone())
        .get_project(id)
        .await
        .ok_or_else(not_found)?;
    if !scope.allows(&project.site_id) {
        return Err(not_found());
    }
    Ok(project)
}

pub async fn get_capital_project(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    ctx: crate::authorization::AuthzContext,
    Path(id): Path<String>,
) -> Result<Json<CapitalProject>, crate::error::AppError> {
    let project = scoped_capital_project(&state, &scope, &id).await?;
    Ok(Json(visible_to(&ctx, project)))
}

pub async fn update_capital_project(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Path(id): Path<String>,
    Json(payload): Json<UpdateCapitalProjectRequest>,
) -> Result<Json<CapitalProject>, crate::error::AppError> {
    scoped_capital_project(&state, &scope, &id).await?;
    let service = CapitalProjectService::new(state);
    Ok(Json(service.update_project(&id, payload).await?))
}

pub async fn cancel_capital_project(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Path(id): Path<String>,
    Json(payload): Json<CancelCapitalProjectRequest>,
) -> Result<Json<CapitalProject>, crate::error::AppError> {
    scoped_capital_project(&state, &scope, &id).await?;
    let service = CapitalProjectService::new(state);
    Ok(Json(service.cancel_project(&id, &payload.reason).await?))
}

pub async fn list_capital_installments(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Path(id): Path<String>,
) -> Result<Json<Vec<CapitalProjectInstallment>>, crate::error::AppError> {
    scoped_capital_project(&state, &scope, &id).await?;
    let service = CapitalProjectService::new(state);
    Ok(Json(service.list_installments(&id).await))
}

pub async fn accrue_capital_installment(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Path(id): Path<String>,
    Json(payload): Json<AccrueInstallmentRequest>,
) -> Result<Json<AccrueInstallmentResponse>, crate::error::AppError> {
    scoped_capital_project(&state, &scope, &id).await?;
    let service = CapitalProjectService::new(state);
    let res = service
        .accrue_installment(&id, payload.installment_number)
        .await?;
    Ok(Json(res))
}

pub async fn record_capital_disbursement(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    ctx: crate::authorization::AuthzContext,
    Path(id): Path<String>,
    Json(payload): Json<RecordDisbursementRequest>,
) -> Result<(StatusCode, Json<CapitalContractorDisbursement>), crate::error::AppError> {
    let project = scoped_capital_project(&state, &scope, &id).await?;
    let service = CapitalProjectService::new(state);
    let disbursement = service
        .record_disbursement_as(&id, &project.site_id, payload, Some(&ctx.claims.sub))
        .await?;
    Ok((StatusCode::CREATED, Json(disbursement)))
}

pub async fn list_capital_disbursements(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Path(id): Path<String>,
) -> Result<Json<Vec<CapitalContractorDisbursement>>, crate::error::AppError> {
    scoped_capital_project(&state, &scope, &id).await?;
    let service = CapitalProjectService::new(state);
    Ok(Json(service.list_disbursements(&id).await))
}

pub async fn get_unit_capital_shares(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    ctx: crate::authorization::AuthzContext,
    Path(id): Path<String>,
) -> Result<Json<Vec<UnitCapitalShareSummary>>, crate::error::AppError> {
    // The aggregate contains every owner's contact details and balances.
    // UnitRead alone also grants residents access to their own units.
    ctx.require(crate::models::Permission::SiteManage, &ctx.claims.site_id)?;
    scoped_capital_project(&state, &scope, &id).await?;
    let service = CapitalProjectService::new(state);
    let shares = service.get_unit_capital_shares(&id).await?;
    Ok(Json(shares))
}

#[derive(Debug, Deserialize)]
pub struct CapitalAuditExportQuery {
    /// `json` (default) or `csv`.
    pub format: Option<String>,
}

/// Tenant-scoped audit report export of one capital project (STORY-10-07).
pub async fn export_capital_project_audit(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Path(id): Path<String>,
    Query(q): Query<CapitalAuditExportQuery>,
) -> Result<axum::response::Response, crate::error::AppError> {
    use axum::response::IntoResponse;
    let format = q.format.as_deref().unwrap_or("json").to_ascii_lowercase();
    if format != "json" && format != "csv" {
        return Err(crate::error::AppError::validation(
            "Unsupported export format; use json or csv.",
        ));
    }
    let project = scoped_capital_project(&state, &scope, &id).await?;
    let report = CapitalProjectService::new(state)
        .audit_report(project)
        .await;
    if format == "csv" {
        return Ok((
            [
                (
                    axum::http::header::CONTENT_TYPE,
                    "text/csv; charset=utf-8".to_string(),
                ),
                (
                    axum::http::header::CONTENT_DISPOSITION,
                    format!("attachment; filename=\"capital-project-{id}-audit.csv\""),
                ),
            ],
            CapitalProjectService::audit_report_csv(&report),
        )
            .into_response());
    }
    Ok(Json(report).into_response())
}
