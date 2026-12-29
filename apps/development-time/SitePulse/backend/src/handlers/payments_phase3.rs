//! SPEC-009 handlers. Thin: extract, build the `Caller`, delegate, map errors.
//! The middleware has already authenticated the caller, checked the route's
//! permission, scoped `:unit_id` paths and pinned `site_id` to the caller's site.

use axum::{
    body::Bytes,
    extract::{Path, Query, State},
    http::{header, HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    Json,
};
use chrono::NaiveDate;
use serde::Deserialize;

use crate::authorization::AuthzContext;
use crate::models::*;
use crate::services::accounting_service::AccountingService;
use crate::services::advance_exit_settlement_service::AdvanceExitSettlementService;
use crate::services::analytics_service::AnalyticsService;
use crate::services::approval_views;
use crate::services::assembly_service::AssemblyService;
use crate::services::autopay_service::AutopayService;
use crate::services::bank_matching_service::BankMatchingService;
use crate::services::billing_period_service::BillingPeriodService;
use crate::services::budget_compliance_service::BudgetComplianceService;
use crate::services::collections_service::CollectionsService;
use crate::services::collections_workspace_service::{
    CollectionsWorkspaceService, WorkspaceFilter,
};
use crate::services::correction_service::CorrectionService;
use crate::services::dunning_service::DunningService;
use crate::services::finance_common::{Caller, FinanceError};
use crate::services::heat_share_service::HeatShareService;
use crate::services::kvkk_service::KvkkService;
use crate::services::late_fee_service::LateFeeService;
use crate::services::lease_service::LeaseService;
use crate::services::notification_service::NotificationService;
use crate::services::plan_service::PlanService;
use crate::services::portfolio_service::PortfolioService;
use crate::services::receipt_document::{render_text_document, TextDocument};
use crate::services::resident_request_service::ResidentRequestService;
use crate::services::resident_statement_pdf;
use crate::services::resident_year_statement;
use crate::services::sale_clearance_service::SaleClearanceService;
use crate::state::AppState;
use crate::tenancy::TenantScope;

pub(super) type ApiError = (StatusCode, Json<serde_json::Value>);
pub(super) type ApiResult<T> = Result<Json<T>, ApiError>;

pub(super) fn api_error(status: StatusCode, message: String) -> ApiError {
    (
        status,
        Json(serde_json::json!({ "status": "ERROR", "message": message })),
    )
}

pub(super) fn fail(e: FinanceError) -> ApiError {
    if let FinanceError::StepUp(msg) = e {
        return (
            StatusCode::FORBIDDEN,
            Json(serde_json::json!({
                "status": "ERROR",
                "code": "STEP_UP_REQUIRED",
                "message": msg,
                "error": {
                    "code": "STEP_UP_REQUIRED",
                    "message": msg,
                },
            })),
        );
    }
    let status = match e {
        FinanceError::NotFound(_) => StatusCode::NOT_FOUND,
        FinanceError::Invalid(_) => StatusCode::BAD_REQUEST,
        FinanceError::Conflict(_) => StatusCode::CONFLICT,
        FinanceError::Forbidden(_) | FinanceError::StepUp(_) => StatusCode::FORBIDDEN,
        FinanceError::Unavailable(_) => StatusCode::SERVICE_UNAVAILABLE,
    };
    if status == StatusCode::SERVICE_UNAVAILABLE {
        return api_error(
            status,
            crate::error::sanitized("Service temporarily unavailable", &e),
        );
    }
    api_error(status, e.to_string())
}

/// Management company refusals carry a stable code, so clients never have to
/// match the English message.
const COMPANY_TAX_ID_EXISTS: &str = "COMPANY_TAX_ID_EXISTS";
const COMPANY_HAS_INVOICES: &str = "COMPANY_HAS_INVOICES";

fn coded_company_fail(code: &'static str, e: FinanceError) -> ApiError {
    match e {
        FinanceError::Conflict(msg) => (
            StatusCode::CONFLICT,
            Json(serde_json::json!({
                "status": "ERROR",
                "code": code,
                "message": msg,
                "error": { "code": code, "message": msg },
            })),
        ),
        other => fail(other),
    }
}

pub(super) fn ok<T>(r: Result<T, FinanceError>) -> ApiResult<T> {
    r.map(Json).map_err(fail)
}

fn created<T>(r: Result<T, FinanceError>) -> Result<(StatusCode, Json<T>), ApiError> {
    r.map(|v| (StatusCode::CREATED, Json(v))).map_err(fail)
}

pub(super) fn caller(ctx: &AuthzContext) -> Caller {
    Caller::from_claims(&ctx.claims)
}

fn pdf(document: &TextDocument, filename: &str) -> Result<Response, ApiError> {
    let bytes = render_text_document(document).map_err(|e| {
        api_error(
            StatusCode::INTERNAL_SERVER_ERROR,
            crate::error::sanitized("Internal error", &e),
        )
    })?;
    Ok((
        [
            (header::CONTENT_TYPE, "application/pdf".to_string()),
            (
                header::CONTENT_DISPOSITION,
                format!("attachment; filename=\"{}.pdf\"", filename),
            ),
        ],
        bytes,
    )
        .into_response())
}

async fn log(
    state: &AppState,
    c: &Caller,
    action: &str,
    resource: &str,
    unit: Option<&str>,
) -> Result<(), ApiError> {
    KvkkService::new(state)
        .log_access(c, action, resource, unit, None)
        .await
        .map(|_| ())
        .map_err(fail)
}

#[derive(Debug, Deserialize, Default)]
pub struct RangeQuery {
    pub from: Option<NaiveDate>,
    pub to: Option<NaiveDate>,
    pub year: Option<i32>,
    pub format: Option<String>,
    pub months: Option<u32>,
    pub as_of: Option<NaiveDate>,
    pub limit: Option<usize>,
}

impl RangeQuery {
    fn wants_pdf(&self) -> bool {
        self.format
            .as_deref()
            .is_some_and(|f| f.eq_ignore_ascii_case("pdf"))
    }
    fn year_or_now(&self) -> i32 {
        use chrono::Datelike;
        self.year.unwrap_or_else(|| chrono::Utc::now().year())
    }
}

// ---------------------------------------------------------------------------
// R2: KVKK
// ---------------------------------------------------------------------------

pub async fn kvkk_status(State(state): State<AppState>, ctx: AuthzContext) -> Json<PrivacyStatus> {
    Json(KvkkService::new(&state).status(&caller(&ctx)).await)
}

pub async fn kvkk_acknowledge(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> ApiResult<PrivacyStatus> {
    ok(KvkkService::new(&state).acknowledge(&caller(&ctx)).await)
}

pub async fn kvkk_update_consents(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<UpdateConsentsRequest>,
) -> ApiResult<PrivacyStatus> {
    ok(KvkkService::new(&state)
        .update_consents(&caller(&ctx), req)
        .await)
}

pub async fn publish_privacy_notice(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<PublishPrivacyNoticeRequest>,
) -> Result<(StatusCode, Json<PrivacyNotice>), ApiError> {
    created(
        KvkkService::new(&state)
            .publish_notice(&caller(&ctx), req)
            .await,
    )
}

pub async fn debtor_export(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> ApiResult<DebtorExport> {
    ok(KvkkService::new(&state).debtor_export(&caller(&ctx)).await)
}

pub async fn financial_access_log(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(q): Query<RangeQuery>,
) -> Json<Vec<FinancialAccessLogEntry>> {
    Json(
        KvkkService::new(&state)
            .access_log(&caller(&ctx), q.limit.unwrap_or(200))
            .await,
    )
}

pub async fn retention_review(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> ApiResult<RetentionReview> {
    ok(KvkkService::new(&state)
        .retention_review(&caller(&ctx), false)
        .await)
}

pub async fn retention_purge(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> ApiResult<RetentionReview> {
    ok(KvkkService::new(&state)
        .retention_review(&caller(&ctx), true)
        .await)
}

pub async fn set_retention_policy(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<SetRetentionPolicyRequest>,
) -> ApiResult<RetentionPolicy> {
    ok(KvkkService::new(&state)
        .set_retention(&caller(&ctx), req)
        .await)
}

/// The SPEC-007 statement, with a KVKK access-log row.
pub async fn get_resident_statement_logged(
    State(state): State<AppState>,
    ctx: AuthzContext,
    claims: axum::Extension<crate::auth::Claims>,
    access: axum::Extension<crate::authorization::StatementAccess>,
    path: Path<String>,
) -> Result<Json<ResidentStatement>, ApiError> {
    let unit = path.0.clone();
    let statement = super::get_resident_statement(State(state.clone()), claims, access, path)
        .await
        .map_err(|(s, m)| api_error(s, m))?;
    log(&state, &caller(&ctx), ACCESS_VIEW, "STATEMENT", Some(&unit)).await?;
    Ok(statement)
}

fn own_year_statements(
    inner: &crate::state::AppStateInner,
    ctx: &AuthzContext,
    unit_id: &str,
) -> Vec<ResidentYearStatement> {
    let person_id =
        crate::auth::find_account(&inner.users, &ctx.claims.sub).and_then(|user| user.person_id);
    resident_year_statement::statements(inner, &ctx.claims.site_id, unit_id, person_id)
}

/// The caller's own year-end statements on a unit (#1813).
pub async fn get_resident_year_statements(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit): Path<String>,
) -> Result<Json<Vec<ResidentYearStatement>>, ApiError> {
    let statements = own_year_statements(&*state.inner.read().await, &ctx, &unit);
    log(&state, &caller(&ctx), ACCESS_VIEW, "STATEMENT", Some(&unit)).await?;
    Ok(Json(statements))
}

/// One year of [`get_resident_year_statements`] as a PDF.
pub async fn get_resident_year_statement_pdf(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path((unit, fiscal_year)): Path<(String, i32)>,
) -> Result<Response, ApiError> {
    let (rows, site_name) = {
        let inner = state.inner.read().await;
        let mut rows = own_year_statements(&inner, &ctx, &unit);
        rows.retain(|row| row.fiscal_year == fiscal_year);
        let site_name = inner
            .sites
            .iter()
            .find(|site| crate::auth::same_id(&site.id, &ctx.claims.site_id))
            .map(|site| site.name.clone());
        (rows, site_name)
    };
    let issuer = resident_statement_pdf::issuer_name(site_name, &ctx.claims.site_id);
    let document = resident_year_statement::document(&rows, issuer).ok_or_else(|| {
        api_error(
            StatusCode::NOT_FOUND,
            "Bu yıl için ekstre bulunamadı".to_string(),
        )
    })?;
    let bytes = render_text_document(&document).map_err(|e| {
        tracing::error!(error = %e, "year statement PDF rendering failed");
        api_error(
            StatusCode::INTERNAL_SERVER_ERROR,
            "Ekstre PDF oluşturulamadı".to_string(),
        )
    })?;
    log(
        &state,
        &caller(&ctx),
        ACCESS_EXPORT,
        "STATEMENT",
        Some(&unit),
    )
    .await?;
    let disposition = format!("attachment; filename=\"yillik-ekstre-{fiscal_year}.pdf\"");
    Ok((
        StatusCode::OK,
        [
            (header::CONTENT_TYPE, "application/pdf".to_string()),
            (header::CONTENT_DISPOSITION, disposition),
        ],
        bytes,
    )
        .into_response())
}

/// The same statement as a PDF, so a resident can keep or show it (#1772).
pub async fn get_resident_statement_pdf(
    State(state): State<AppState>,
    ctx: AuthzContext,
    claims: axum::Extension<crate::auth::Claims>,
    access: axum::Extension<crate::authorization::StatementAccess>,
    path: Path<String>,
) -> Result<Response, ApiError> {
    let unit = path.0.clone();
    let Json(statement) = super::get_resident_statement(State(state.clone()), claims, access, path)
        .await
        .map_err(|(s, m)| api_error(s, m))?;
    let site_name = {
        let inner = state.inner.read().await;
        inner
            .sites
            .iter()
            .find(|site| crate::auth::same_id(&site.id, &ctx.claims.site_id))
            .map(|site| site.name.clone())
    };
    let issuer = resident_statement_pdf::issuer_name(site_name, &ctx.claims.site_id);
    let bytes = render_text_document(&resident_statement_pdf::document(&statement, issuer))
        .map_err(|e| {
            tracing::error!(error = %e, "statement PDF rendering failed");
            api_error(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Ekstre PDF oluşturulamadı".to_string(),
            )
        })?;
    log(
        &state,
        &caller(&ctx),
        ACCESS_EXPORT,
        "STATEMENT",
        Some(&unit),
    )
    .await?;
    let disposition = format!(
        "attachment; filename=\"hesap-ekstresi-{}.pdf\"",
        statement.as_of.format("%Y-%m-%d")
    );
    Ok((
        StatusCode::OK,
        [
            (header::CONTENT_TYPE, "application/pdf".to_string()),
            (header::CONTENT_DISPOSITION, disposition),
        ],
        Bytes::from(bytes),
    )
        .into_response())
}

/// The open debts of one unit of the session's site, for picking the debt of a
/// waiver or write-off (CL-3), with a KVKK access-log row. Receipts, corrections
/// and timelines of the statement are not returned.
pub async fn get_unit_open_dues(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<String>,
) -> Result<Json<ResidentStatement>, ApiError> {
    let statement = {
        let inner = state.inner.read().await;
        let unit = inner
            .units
            .iter()
            .find(|u| {
                crate::auth::same_id(&u.id, &id)
                    && crate::authorization::same_site(&u.site_id, &ctx.claims.site_id)
            })
            .ok_or_else(|| api_error(StatusCode::NOT_FOUND, "Unit not found".to_string()))?;
        let today = crate::services::finance_common::site_today(&inner, &unit.site_id);
        let mut statement = crate::services::resident_statement::build_statement_for_person(
            &inner, unit, None, None, today,
        );
        statement.receipts.clear();
        statement.corrections.clear();
        statement.advance_payouts.clear();
        statement.debtors.retain(|d| !d.open_items.is_empty());
        for debtor in &mut statement.debtors {
            debtor.timeline.clear();
        }
        statement
    };
    // Own resource name so KVKK audit rows of open-dues picks are not mistaken for full statement reads.
    log(&state, &caller(&ctx), ACCESS_VIEW, "OPEN_DUES", Some(&id)).await?;
    Ok(Json(statement))
}

/// The SPEC-007 receipt PDF, with a KVKK access-log row.
pub async fn get_payment_receipt_pdf_logged(
    State(state): State<AppState>,
    ctx: AuthzContext,
    path: Path<String>,
    query: Query<super::SiteQuery>,
) -> Result<Response, ApiError> {
    let id = path.0.clone();
    let response = super::get_payment_receipt_pdf(State(state.clone()), ctx.clone(), path, query)
        .await
        .map_err(|(s, m)| api_error(s, m))?;
    KvkkService::new(&state)
        .log_access(&caller(&ctx), ACCESS_EXPORT, "RECEIPT_PDF", None, Some(id))
        .await
        .map_err(fail)?;
    Ok(response)
}

// ---------------------------------------------------------------------------
// R4: notifications and dunning
// ---------------------------------------------------------------------------

pub async fn list_notifications(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(q): Query<RangeQuery>,
) -> Json<Vec<Notification>> {
    Json(
        NotificationService::new(&state)
            .list(&caller(&ctx), q.limit.unwrap_or(100))
            .await,
    )
}

#[derive(Debug, Deserialize)]
pub struct BroadcastRequest {
    pub channel: String,
    pub category: String,
    pub subject: String,
    pub body: String,
}

pub async fn broadcast_notification(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<BroadcastRequest>,
) -> ApiResult<Notification> {
    ok(NotificationService::new(&state)
        .broadcast(
            &caller(&ctx),
            &req.channel,
            &req.category,
            &req.subject,
            &req.body,
        )
        .await)
}

pub async fn get_dunning_policy(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<DunningPolicy> {
    Json(
        DunningService::new(&state)
            .policy(&ctx.claims.site_id)
            .await,
    )
}

pub async fn set_dunning_policy(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<SetDunningPolicyRequest>,
) -> ApiResult<DunningPolicy> {
    ok(DunningService::new(&state)
        .set_policy(&caller(&ctx), req)
        .await)
}

pub async fn run_dunning(
    State(state): State<AppState>,
    ctx: AuthzContext,
    body: Option<Json<DunningRunRequest>>,
) -> ApiResult<DunningRunReport> {
    let request = body.map(|b| b.0).unwrap_or_default();
    let service = DunningService::new(&state);
    ok(if request.preview {
        service.preview(&ctx.claims.site_id, request.as_of).await
    } else {
        service.run(&ctx.claims.site_id, request.as_of).await
    })
}

pub async fn dunning_actions(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<DunningActionView>> {
    Json(
        DunningService::new(&state)
            .action_views(&ctx.claims.site_id)
            .await,
    )
}

/// STORY-07-13: sites whose stored late fee differs from the dashboard's evaluation.
pub async fn late_fee_reconciliation(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<LateFeeReconciliation> {
    Json(
        LateFeeService::new(&state)
            .reconcile(&ctx.claims.site_id)
            .await,
    )
}

pub async fn dunning_notice_letter(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(due_id): Path<String>,
) -> Result<Response, ApiError> {
    let doc = DunningService::new(&state)
        .notice_letter(&ctx.claims.site_id, &due_id)
        .await
        .map_err(fail)?;
    log(&state, &caller(&ctx), ACCESS_EXPORT, "IHTARNAME", None).await?;
    pdf(&doc, &format!("ihtarname-{}", due_id))
}

// ---------------------------------------------------------------------------
// R3: leases (KMK 22)
// ---------------------------------------------------------------------------

pub async fn list_leases(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<TenancyLease>> {
    Json(LeaseService::new(&state).list(&ctx.claims.site_id).await)
}

pub async fn upsert_lease(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<UpsertLeaseRequest>,
) -> Result<(StatusCode, Json<TenancyLease>), ApiError> {
    created(LeaseService::new(&state).upsert(&caller(&ctx), req).await)
}

pub async fn joint_exposure(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<JointExposureReport> {
    Json(
        LeaseService::new(&state)
            .joint_exposure(&ctx.claims.site_id)
            .await,
    )
}

pub async fn rent_deduction_certificate(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<String>,
) -> Result<Response, ApiError> {
    let doc = LeaseService::new(&state)
        .rent_deduction_certificate(&ctx.claims.site_id, &id)
        .await
        .map_err(fail)?;
    log(
        &state,
        &caller(&ctx),
        ACCESS_EXPORT,
        "RENT_CERTIFICATE",
        None,
    )
    .await?;
    pdf(&doc, &format!("kira-mahsup-{}", id))
}

// ---------------------------------------------------------------------------
// R5: resident requests
// ---------------------------------------------------------------------------

pub async fn create_advance_exit_settlement(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit_id): Path<String>,
    Json(req): Json<CreateAdvanceExitSettlementRequest>,
) -> Result<(StatusCode, Json<AdvanceExitSettlement>), ApiError> {
    created(
        AdvanceExitSettlementService::new(&state)
            .create(&caller(&ctx), &unit_id, req)
            .await,
    )
}

pub async fn list_advance_exit_settlements(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> ApiResult<Vec<AdvanceExitSettlement>> {
    let mut listed = AdvanceExitSettlementService::new(&state)
        .list(&caller(&ctx))
        .await;
    if let Ok(settlements) = &mut listed {
        let inner = state.inner.read().await;
        for settlement in settlements {
            settlement.unit_label =
                crate::services::finance_common::label_of(&inner, &settlement.unit_id);
            settlement.requested_by = crate::services::finance_common::actor_display_name(
                &inner,
                &settlement.requested_by,
            );
        }
    }
    ok(listed)
}

pub async fn decide_advance_exit_settlement(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<DecideAdvanceExitSettlementRequest>,
) -> ApiResult<AdvanceExitSettlement> {
    ok(AdvanceExitSettlementService::new(&state)
        .decide_with_step_up(&caller(&ctx), id, req, ctx.stepped_up)
        .await)
}

#[derive(Debug, Deserialize)]
pub struct SaleClearanceQuery {
    /// The sale's effective date (default: today in the site's time zone).
    #[serde(default)]
    pub effective_date: Option<NaiveDate>,
    /// `csv` downloads the statement; anything else returns JSON.
    #[serde(default)]
    pub format: Option<String>,
}

pub async fn get_sale_clearance(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit_id): Path<String>,
    Query(q): Query<SaleClearanceQuery>,
) -> Result<Response, ApiError> {
    let caller = caller(&ctx);
    let effective_date = match q.effective_date {
        Some(date) => date,
        None => {
            let inner = state.inner.read().await;
            crate::services::finance_common::site_today(&inner, &caller.site_id)
        }
    };
    let statement = SaleClearanceService::new(&state)
        .statement(&caller, &unit_id, effective_date)
        .await
        .map_err(fail)?;
    if q.format.as_deref() == Some("csv") {
        let body = SaleClearanceService::render_csv(&statement);
        return Ok((
            [
                (header::CONTENT_TYPE, "text/csv; charset=utf-8".to_string()),
                (
                    header::CONTENT_DISPOSITION,
                    format!(
                        "attachment; filename=\"sale-clearance-{}.csv\"",
                        statement.unit_id
                    ),
                ),
            ],
            body,
        )
            .into_response());
    }
    Ok(Json(statement).into_response())
}

pub async fn create_seller_pays_override(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit_id): Path<String>,
    Json(req): Json<RequestSellerPaysOverrideRequest>,
) -> Result<(StatusCode, Json<SellerPaysOverride>), ApiError> {
    created(
        SaleClearanceService::new(&state)
            .request(&caller(&ctx), &unit_id, req)
            .await,
    )
}

pub async fn list_seller_pays_overrides(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> ApiResult<Vec<SellerPaysOverrideView>> {
    let caller = caller(&ctx);
    let listed = SaleClearanceService::new(&state).list(&caller).await;
    ok(match listed {
        Ok(requests) => Ok(approval_views::seller_pays_views(&state, &caller, requests).await),
        Err(error) => Err(error),
    })
}

pub async fn decide_seller_pays_override(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<DecideSellerPaysOverrideRequest>,
) -> ApiResult<SellerPaysOverride> {
    ok(SaleClearanceService::new(&state)
        .decide(&caller(&ctx), id, req)
        .await)
}

pub async fn create_virman_request(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit_id): Path<String>,
    Json(req): Json<CreateVirmanRequest>,
) -> Result<(StatusCode, Json<VirmanRequest>), ApiError> {
    created(
        ResidentRequestService::new(&state)
            .create_virman_request(&caller(&ctx), &unit_id, req)
            .await,
    )
}

pub async fn unit_virman_requests(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit_id): Path<String>,
) -> Json<Vec<VirmanRequestView>> {
    Json(
        ResidentRequestService::new(&state)
            .virman_requests(&caller(&ctx), Some(&unit_id))
            .await,
    )
}

pub async fn site_virman_requests(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<VirmanRequestView>> {
    Json(
        ResidentRequestService::new(&state)
            .virman_requests(&caller(&ctx), None)
            .await,
    )
}

pub async fn decide_virman_request(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<DecideRequest>,
) -> ApiResult<VirmanRequest> {
    ok(ResidentRequestService::new(&state)
        .decide_virman(&caller(&ctx), id, req)
        .await)
}

pub async fn create_dispute(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit_id): Path<String>,
    Json(req): Json<CreateDisputeRequest>,
) -> Result<(StatusCode, Json<LedgerDispute>), ApiError> {
    created(
        ResidentRequestService::new(&state)
            .create_dispute(&caller(&ctx), &unit_id, req)
            .await,
    )
}

pub async fn unit_disputes(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit_id): Path<String>,
) -> Json<Vec<DisputeView>> {
    let disputes = ResidentRequestService::new(&state)
        .disputes(&caller(&ctx), Some(&unit_id))
        .await;
    Json(approval_views::dispute_views(&state, disputes).await)
}

pub async fn create_issue_report(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit_id): Path<String>,
    Json(req): Json<CreateIssueReportRequest>,
) -> Result<(StatusCode, Json<IssueReportReceipt>), ApiError> {
    created(
        ResidentRequestService::new(&state)
            .create_issue_report(&caller(&ctx), &unit_id, req)
            .await,
    )
}

pub async fn unit_issue_reports(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit_id): Path<String>,
) -> Json<Vec<ResidentIssueReport>> {
    Json(
        ResidentRequestService::new(&state)
            .issue_reports(&caller(&ctx), Some(&unit_id))
            .await,
    )
}

/// A report as the manager reads it: the flat is named, not just its id.
#[derive(Debug, serde::Serialize)]
pub struct SiteIssueReport {
    #[serde(flatten)]
    pub report: ResidentIssueReport,
    pub unit_label: String,
}

pub async fn site_issue_reports(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<SiteIssueReport>> {
    let reports = ResidentRequestService::new(&state)
        .issue_reports(&caller(&ctx), None)
        .await;
    let inner = state.inner.read().await;
    Json(
        reports
            .into_iter()
            .map(|report| SiteIssueReport {
                unit_label: crate::services::finance_common::label_of(&inner, &report.unit_id),
                report,
            })
            .collect(),
    )
}

pub async fn update_issue_report(
    State(state): State<AppState>,
    scope: TenantScope,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<UpdateIssueReportRequest>,
) -> Response {
    let actor = match super::announcements::acting_on(scope, &ctx, req.site_id.clone()) {
        Ok(actor) => actor,
        Err(denied) => return denied.json().into_response(),
    };
    ok(ResidentRequestService::new(&state)
        .update_issue_report(&actor, id, req)
        .await)
    .into_response()
}

pub async fn unit_announcements(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit_id): Path<String>,
) -> ApiResult<SiteAnnouncementList> {
    ok(
        crate::services::announcement_service::AnnouncementService::new(&state)
            .unit_announcements(&ctx.claims.site_id, &unit_id)
            .await,
    )
}

pub async fn site_disputes(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<DisputeView>> {
    let disputes = ResidentRequestService::new(&state)
        .disputes(&caller(&ctx), None)
        .await;
    Json(approval_views::dispute_views(&state, disputes).await)
}

pub async fn resolve_dispute(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<ResolveDisputeRequest>,
) -> ApiResult<LedgerDispute> {
    ok(ResidentRequestService::new(&state)
        .resolve_dispute(&caller(&ctx), id, req)
        .await)
}

// ---------------------------------------------------------------------------
// R6: autopay and card instalments
// ---------------------------------------------------------------------------

/// SPEC-007 request plus SPEC-009 R6 options.
#[derive(Debug, Deserialize)]
pub struct CreatePaymentIntentV2 {
    #[serde(flatten)]
    pub base: CreatePaymentIntentRequest,
    #[serde(default)]
    pub installments: Option<i32>,
    #[serde(default)]
    pub save_card: bool,
}

pub async fn create_payment_intent_v2(
    State(state): State<AppState>,
    claims: axum::Extension<crate::auth::Claims>,
    Path(unit_id): Path<String>,
    Json(req): Json<CreatePaymentIntentV2>,
) -> Result<(StatusCode, Json<PaymentIntent>), ApiError> {
    if req.installments.is_some_and(|n| n != 1) || req.save_card {
        // Validate the options before the provider page is opened.
        let charger = crate::services::autopay_service::configured_charger()
            .map_err(|e| api_error(StatusCode::SERVICE_UNAVAILABLE, e.0))?;
        let n = req.installments.unwrap_or(1);
        if !charger.installments().contains(&n) {
            return Err(api_error(
                StatusCode::BAD_REQUEST,
                format!("{} instalments are not offered", n),
            ));
        }
    }
    let (status, Json(intent)) =
        super::create_payment_intent(State(state.clone()), claims, Path(unit_id), Json(req.base))
            .await
            .map_err(|(s, m)| api_error(s, m))?;
    AutopayService::new(&state)
        .set_intent_options(&intent.id, req.installments, req.save_card)
        .await
        .map_err(fail)?;
    Ok((status, Json(intent)))
}

#[derive(Debug, Deserialize)]
struct TokenEnvelope {
    #[serde(default)]
    card_token: Option<ProviderCardToken>,
}

/// The provider webhook (SPEC-007) that also keeps a saved card's token (R6).
pub async fn provider_webhook_v2(
    State(state): State<AppState>,
    headers: HeaderMap,
    body: Bytes,
) -> Result<Json<PaymentIntent>, ApiError> {
    // Verify signature and process the base webhook before extracting optional v2 fields.
    let Json(intent) = super::provider_webhook(State(state.clone()), headers, body.clone())
        .await
        .map_err(|(s, m)| api_error(s, m))?;
    let token = serde_json::from_slice::<TokenEnvelope>(&body)
        .ok()
        .and_then(|t| t.card_token);
    if let Some(token) = token {
        crate::audit::CONTEXT
            .scope(
                crate::audit::AuditContext::service("payment-provider"),
                AutopayService::new(&state).after_capture(&intent, Some(token)),
            )
            .await
            .map_err(fail)?;
    }
    Ok(Json(intent))
}

pub async fn autopay_overview(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit_id): Path<String>,
) -> ApiResult<AutopayOverview> {
    ok(AutopayService::new(&state)
        .overview(&caller(&ctx), &unit_id)
        .await)
}

pub async fn create_mandate(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit_id): Path<String>,
    Json(req): Json<CreateMandateRequest>,
) -> Result<(StatusCode, Json<AutopayMandate>), ApiError> {
    created(
        AutopayService::new(&state)
            .create_mandate(&caller(&ctx), &unit_id, req)
            .await,
    )
}

pub async fn cancel_mandate(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path((unit_id, mandate_id)): Path<(String, i64)>,
) -> ApiResult<AutopayMandate> {
    ok(AutopayService::new(&state)
        .cancel_mandate(&caller(&ctx), &unit_id, mandate_id)
        .await)
}

pub async fn run_autopay(
    State(state): State<AppState>,
    ctx: AuthzContext,
    body: Option<Json<DunningRunRequest>>,
) -> ApiResult<AutopayRunReport> {
    let as_of = body.and_then(|b| b.0.as_of);
    ok(AutopayService::new(&state)
        .run(&ctx.claims.site_id, as_of)
        .await)
}

// ---------------------------------------------------------------------------
// R7: accounting
// ---------------------------------------------------------------------------

pub async fn list_vendors(State(state): State<AppState>, ctx: AuthzContext) -> Json<Vec<Vendor>> {
    Json(
        AccountingService::new(&state)
            .vendors(&ctx.claims.site_id)
            .await,
    )
}

pub async fn create_vendor(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<CreateVendorRequest>,
) -> Result<(StatusCode, Json<Vendor>), ApiError> {
    created(
        AccountingService::new(&state)
            .create_vendor(&caller(&ctx), req)
            .await,
    )
}

pub async fn get_approval_policy(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<serde_json::Value> {
    let limit = AccountingService::new(&state)
        .policy(&ctx.claims.site_id)
        .await;
    Json(serde_json::json!({ "site_id": ctx.claims.site_id, "manager_limit": limit }))
}

pub async fn set_approval_policy(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<SetApprovalPolicyRequest>,
) -> ApiResult<ExpenseApprovalPolicy> {
    ok(AccountingService::new(&state)
        .set_policy(&caller(&ctx), req)
        .await)
}

pub async fn list_expenses(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<ExpenseView>> {
    Json(AccountingService::new(&state).expenses(&caller(&ctx)).await)
}

pub async fn create_expense(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<CreateExpenseRequest>,
) -> Result<(StatusCode, Json<ExpenseView>), ApiError> {
    created(
        AccountingService::new(&state)
            .create_expense(&caller(&ctx), req)
            .await,
    )
}

pub async fn approve_expense(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
) -> ApiResult<ExpenseView> {
    ok(AccountingService::new(&state)
        .approve_expense_with_step_up(&caller(&ctx), id, ctx.stepped_up)
        .await)
}

pub async fn reject_expense(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<RejectExpenseRequest>,
) -> ApiResult<ExpenseView> {
    ok(AccountingService::new(&state)
        .reject_expense(&caller(&ctx), id, req)
        .await)
}

pub async fn pay_expense(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<PayExpenseRequest>,
) -> ApiResult<ExpenseView> {
    ok(AccountingService::new(&state)
        .pay_expense(&caller(&ctx), id, req)
        .await)
}

pub async fn journal(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(q): Query<RangeQuery>,
) -> Result<Json<Vec<JournalEntryView>>, ApiError> {
    let rows = AccountingService::new(&state)
        .journal(&ctx.claims.site_id, q.from, q.to)
        .await;
    log(&state, &caller(&ctx), ACCESS_VIEW, "GENERAL_LEDGER", None).await?;
    Ok(Json(rows))
}

pub async fn create_journal_entry(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<CreateJournalEntryRequest>,
) -> Result<(StatusCode, Json<JournalEntryView>), ApiError> {
    created(
        AccountingService::new(&state)
            .create_journal_entry(&caller(&ctx), req)
            .await,
    )
}

pub async fn trial_balance(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(q): Query<RangeQuery>,
) -> Json<TrialBalance> {
    Json(
        AccountingService::new(&state)
            .trial_balance(&ctx.claims.site_id, q.from, q.to)
            .await,
    )
}

pub async fn billing_period_summary(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(period_id): Path<String>,
) -> ApiResult<DuesPeriodSummary> {
    ok(BillingPeriodService::new(&state)
        .summary(&ctx.claims.site_id, &period_id)
        .await)
}

pub async fn billing_period_collection(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(period_id): Path<String>,
) -> ApiResult<DuesPeriodCollection> {
    ok(BillingPeriodService::new(&state)
        .collection(&ctx.claims.site_id, &period_id)
        .await)
}

pub async fn billing_period_snapshots(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(period_id): Path<String>,
) -> ApiResult<Vec<PeriodSnapshotHistory>> {
    ok(BillingPeriodService::new(&state)
        .snapshots(&ctx.claims.site_id, &period_id)
        .await)
}

#[derive(Debug, Deserialize)]
pub struct ClosingPackQuery {
    pub version: Option<i32>,
}

pub async fn billing_period_closing_pack(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(period_id): Path<String>,
    Query(query): Query<ClosingPackQuery>,
) -> Result<Response, ApiError> {
    let pack = BillingPeriodService::new(&state)
        .closing_pack(&ctx.claims.site_id, &period_id, query.version)
        .await
        .map_err(fail)?;
    log(&state, &caller(&ctx), ACCESS_EXPORT, "CLOSING_PACK", None).await?;
    pdf(&pack.document, &pack.filename)
}

pub async fn close_billing_period(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(period_id): Path<String>,
    body: Option<Json<ClosePeriodRequest>>,
) -> ApiResult<DuesPeriodSnapshot> {
    let request = body.map(|Json(value)| value).unwrap_or_default();
    let snapshot = BillingPeriodService::new(&state)
        .close_with_request(&caller(&ctx), &period_id, &ctx.request_id, &request)
        .await;
    ok(snapshot)
}

pub async fn billing_period_close_checks(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(query): Query<CloseChecksQuery>,
) -> ApiResult<CloseEvaluation> {
    ok(BillingPeriodService::new(&state)
        .evaluate_close_checks(
            &ctx.claims.site_id,
            query.period_id.as_deref(),
            query.fiscal_year,
        )
        .await)
}

#[derive(Debug, Deserialize)]
pub struct CloseChecksQuery {
    pub period_id: Option<String>,
    pub fiscal_year: Option<i32>,
}

pub async fn close_billing_periods_through(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(period_id): Path<String>,
    body: Option<Json<ClosePeriodRequest>>,
) -> ApiResult<Vec<DuesPeriodSnapshot>> {
    let request = body.map(|Json(value)| value).unwrap_or_default();
    ok(BillingPeriodService::new(&state)
        .close_through_with_request(&caller(&ctx), &period_id, &ctx.request_id, &request)
        .await)
}

pub async fn review_billing_period(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(period_id): Path<String>,
    Json(req): Json<ReviewDuesPeriodRequest>,
) -> ApiResult<DuesPeriod> {
    ok(crate::services::billing_period_review_service::review(
        &state,
        &caller(&ctx),
        &period_id,
        req,
        &ctx.request_id,
    )
    .await)
}

pub async fn request_billing_period_reopen(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(period_id): Path<String>,
    Json(req): Json<RequestPeriodReopen>,
) -> Result<(StatusCode, Json<DuesPeriodReopenRequest>), ApiError> {
    created(
        BillingPeriodService::new(&state)
            .request_reopen(&caller(&ctx), &period_id, req, &ctx.request_id)
            .await,
    )
}

/// RO-1 / RC-7: one request for the month and every later closed month.
pub async fn request_billing_period_reopen_with_later(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(period_id): Path<String>,
    Json(req): Json<RequestPeriodReopen>,
) -> Result<(StatusCode, Json<DuesPeriodReopenRequest>), ApiError> {
    created(
        BillingPeriodService::new(&state)
            .request_reopen_with_later_months(&caller(&ctx), &period_id, req, &ctx.request_id)
            .await,
    )
}

#[derive(Debug, Deserialize, Default)]
pub struct ReopenImpactQuery {
    #[serde(default)]
    pub include_later_months: bool,
}

/// RO-7: which units' already-sent statements a reopen could change.
pub async fn billing_period_reopen_impact(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(period_id): Path<String>,
    Query(q): Query<ReopenImpactQuery>,
) -> ApiResult<crate::models::ReopenImpactPreview> {
    ok(BillingPeriodService::new(&state)
        .reopen_impact(&caller(&ctx), &period_id, q.include_later_months)
        .await)
}

#[derive(Debug, Deserialize, Default)]
pub struct ReopenRequestListQuery {
    pub status: Option<String>,
}

pub async fn list_billing_period_reopen_requests(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(q): Query<ReopenRequestListQuery>,
) -> ApiResult<Vec<DuesPeriodReopenRequest>> {
    ok(BillingPeriodService::new(&state)
        .list_reopen_requests(&caller(&ctx), q.status.as_deref())
        .await)
}

pub async fn decide_billing_period_reopen(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(request_id): Path<String>,
    Json(req): Json<DecidePeriodReopen>,
) -> ApiResult<DuesPeriodReopenRequest> {
    ok(BillingPeriodService::new(&state)
        .decide_reopen(
            &caller(&ctx),
            &request_id,
            req,
            ctx.stepped_up,
            &ctx.request_id,
        )
        .await)
}

pub async fn withdraw_billing_period_reopen(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(request_id): Path<String>,
) -> ApiResult<DuesPeriodReopenRequest> {
    ok(
        crate::services::billing_period_review_service::withdraw_reopen(
            &state,
            &caller(&ctx),
            &request_id,
            &ctx.request_id,
        )
        .await,
    )
}

pub async fn chart_of_accounts() -> Json<Vec<serde_json::Value>> {
    Json(
        crate::domain::double_entry::CHART
            .iter()
            .map(|a| {
                serde_json::json!({
                    "code": a.code,
                    "name": a.name,
                    "normal_side": if a.side == crate::domain::double_entry::NormalSide::Debit { "DEBIT" } else { "CREDIT" },
                })
            })
            .collect(),
    )
}

pub async fn budget_vs_actual(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(q): Query<RangeQuery>,
) -> Json<BudgetVsActual> {
    Json(
        AccountingService::new(&state)
            .budget_vs_actual(&ctx.claims.site_id, q.year_or_now())
            .await,
    )
}

pub async fn reserve_fund(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(q): Query<RangeQuery>,
) -> Json<ReserveFundStatus> {
    Json(
        AccountingService::new(&state)
            .reserve_fund(&ctx.claims.site_id, q.year_or_now())
            .await,
    )
}

pub async fn account_report(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(q): Query<RangeQuery>,
) -> Result<Response, ApiError> {
    let report = AccountingService::new(&state)
        .account_report(&ctx.claims.site_id, q.year_or_now())
        .await
        .map_err(fail)?;
    log(&state, &caller(&ctx), ACCESS_EXPORT, "ACCOUNT_REPORT", None).await?;
    if q.wants_pdf() {
        return pdf(
            &AccountingService::account_report_document(&report),
            &format!("hesap-raporu-{}", report.fiscal_year),
        );
    }
    Ok(Json(report).into_response())
}

// ---------------------------------------------------------------------------
// R8: collections
// ---------------------------------------------------------------------------

pub async fn list_cases(State(state): State<AppState>, ctx: AuthzContext) -> Json<Vec<CaseView>> {
    Json(
        CollectionsService::new(&state)
            .cases(&ctx.claims.site_id)
            .await,
    )
}

pub async fn open_case(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<OpenCaseRequest>,
) -> Result<(StatusCode, Json<CaseView>), ApiError> {
    created(
        CollectionsService::new(&state)
            .open_case(&caller(&ctx), req)
            .await,
    )
}

pub async fn get_case(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
) -> ApiResult<CaseView> {
    ok(CollectionsService::new(&state)
        .case(&ctx.claims.site_id, id)
        .await)
}

pub async fn advance_case(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<AdvanceCaseRequest>,
) -> ApiResult<CaseView> {
    ok(CollectionsService::new(&state)
        .advance(&caller(&ctx), id, req)
        .await)
}

pub async fn evidence_pack(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Query(q): Query<RangeQuery>,
) -> Result<Response, ApiError> {
    let pack = CollectionsService::new(&state)
        .evidence_pack(&ctx.claims.site_id, id)
        .await
        .map_err(fail)?;
    log(&state, &caller(&ctx), ACCESS_EXPORT, "EVIDENCE_PACK", None).await?;
    if q.wants_pdf() {
        return pdf(
            &CollectionsService::evidence_document(&pack),
            &format!("delil-dosyasi-{}", id),
        );
    }
    Ok(Json(pack).into_response())
}

pub async fn grant_lawyer_access(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
) -> ApiResult<LawyerAccessGrant> {
    ok(CollectionsService::new(&state)
        .grant_lawyer_access(&caller(&ctx), id)
        .await)
}

#[derive(Debug, Deserialize)]
pub struct TokenQuery {
    pub token: String,
    #[serde(default)]
    pub format: Option<String>,
}

/// Public: the lawyer's read-only pack behind a one-time token.
pub async fn lawyer_pack(
    State(state): State<AppState>,
    Query(q): Query<TokenQuery>,
) -> Result<Response, ApiError> {
    let pack = CollectionsService::new(&state)
        .pack_by_token(&q.token)
        .await
        .map_err(fail)?;
    if q.format
        .as_deref()
        .is_some_and(|f| f.eq_ignore_ascii_case("pdf"))
    {
        return pdf(
            &CollectionsService::evidence_document(&pack),
            &format!("delil-dosyasi-{}", pack.case_id),
        );
    }
    Ok(Json(pack).into_response())
}

// ---------------------------------------------------------------------------
// R10: plans and adjustments
// ---------------------------------------------------------------------------

pub async fn list_plans(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<PaymentPlanView>> {
    Json(
        PlanService::new(&state)
            .plans_for(&caller(&ctx), None)
            .await,
    )
}

pub async fn unit_plans(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(unit_id): Path<String>,
) -> Json<Vec<PaymentPlanView>> {
    Json(
        PlanService::new(&state)
            .plans(&ctx.claims.site_id, Some(&unit_id))
            .await,
    )
}

pub async fn list_plan_approvers(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<PaymentPlanApprover>> {
    Json(
        PlanService::new(&state)
            .eligible_approvers(&caller(&ctx))
            .await,
    )
}

pub async fn decide_plan(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<DecideRequest>,
) -> ApiResult<PaymentPlan> {
    ok(PlanService::new(&state)
        .decide_plan(&caller(&ctx), id, req, ctx.stepped_up)
        .await)
}

pub async fn create_plan(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<CreatePaymentPlanRequest>,
) -> Result<(StatusCode, Json<PaymentPlanView>), ApiError> {
    created(
        PlanService::new(&state)
            .create_plan(&caller(&ctx), req)
            .await,
    )
}

pub async fn cancel_plan(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
) -> ApiResult<PaymentPlan> {
    ok(PlanService::new(&state)
        .cancel_plan(&caller(&ctx), id)
        .await)
}

pub async fn run_plans(
    State(state): State<AppState>,
    ctx: AuthzContext,
    body: Option<Json<DunningRunRequest>>,
) -> ApiResult<PlanRunReport> {
    let as_of = body.and_then(|b| b.0.as_of);
    ok(PlanService::new(&state)
        .run(&ctx.claims.site_id, as_of)
        .await)
}

pub async fn list_adjustments(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<AdjustmentView>> {
    let adjustments = PlanService::new(&state)
        .adjustments(&ctx.claims.site_id)
        .await;
    Json(approval_views::adjustment_views(&state, &caller(&ctx), adjustments).await)
}

pub async fn request_adjustment(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<RequestAdjustmentRequest>,
) -> Result<(StatusCode, Json<LedgerAdjustment>), ApiError> {
    created(
        PlanService::new(&state)
            .request_adjustment(&caller(&ctx), req, "MANUAL")
            .await,
    )
}

pub async fn decide_adjustment(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<DecideRequest>,
) -> ApiResult<LedgerAdjustment> {
    ok(PlanService::new(&state)
        .decide_adjustment_with_step_up(&caller(&ctx), id, req, ctx.stepped_up)
        .await)
}

// ---------------------------------------------------------------------------
// STORY-07-11: accrual corrections
// ---------------------------------------------------------------------------

pub async fn list_corrections(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<AccrualCorrectionView>> {
    let corrections = CorrectionService::new(&state)
        .list(&ctx.claims.site_id)
        .await;
    Json(approval_views::correction_views(&state, &caller(&ctx), corrections).await)
}

#[derive(Debug, Deserialize)]
pub struct CorrectionDebtsQuery {
    pub unit_id: String,
}

/// The debts of one flat of the caller's site, for picking the one to correct.
/// Receipts and corrections are left out: the accountant needs the debts only.
///
/// # Errors
/// Refuses a flat that is not in the caller's site.
pub async fn list_correction_debts(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(q): Query<CorrectionDebtsQuery>,
) -> Result<Json<ResidentStatement>, ApiError> {
    let statement = {
        let inner = state.inner.read().await;
        let unit = inner
            .units
            .iter()
            .find(|u| {
                crate::auth::same_id(&u.id, &q.unit_id)
                    && crate::auth::same_id(&u.site_id, &ctx.claims.site_id)
            })
            .ok_or_else(|| api_error(StatusCode::NOT_FOUND, "Unit not found".to_string()))?;
        let mut statement = crate::services::resident_statement::build_statement(
            &inner,
            unit,
            None,
            crate::services::finance_common::site_today(&inner, &unit.site_id),
        );
        statement.receipts.clear();
        statement.corrections.clear();
        statement.advance_payouts.clear();
        statement
    };
    log(
        &state,
        &caller(&ctx),
        ACCESS_VIEW,
        "STATEMENT",
        Some(&q.unit_id),
    )
    .await?;
    Ok(Json(statement))
}

pub async fn request_correction(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<RequestCorrectionRequest>,
) -> Result<(StatusCode, Json<AccrualCorrectionView>), ApiError> {
    let caller = caller(&ctx);
    let (status, Json(correction)) =
        created(CorrectionService::new(&state).request(&caller, req).await)?;
    let view = approval_views::correction_view(&state, &caller, correction).await;
    Ok((status, Json(view)))
}

pub async fn decide_correction(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<DecideRequest>,
) -> ApiResult<AccrualCorrectionView> {
    let caller = caller(&ctx);
    let Json(correction) = ok(CorrectionService::new(&state)
        .decide_with_step_up(&caller, id, req, ctx.stepped_up)
        .await)?;
    Ok(Json(
        approval_views::correction_view(&state, &caller, correction).await,
    ))
}

pub async fn request_bulk_tariff_correction(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(period_id): Path<String>,
    Json(req): Json<BulkTariffCorrectionRequest>,
) -> Result<(StatusCode, Json<BulkTariffCorrectionResult>), ApiError> {
    created(
        CorrectionService::new(&state)
            .request_bulk_tariff_correction(&caller(&ctx), &period_id, req)
            .await,
    )
}

// ---------------------------------------------------------------------------
// R9: bank matching
// ---------------------------------------------------------------------------

pub async fn suggest_matches(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<MatchRequest>,
) -> ApiResult<Vec<MatchSuggestion>> {
    ok(BankMatchingService::new(&state)
        .suggest(&ctx.claims.site_id, req)
        .await)
}

pub async fn list_bank_feeds(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<BankFeedConnection>> {
    Json(
        BankMatchingService::new(&state)
            .feeds(&ctx.claims.site_id)
            .await,
    )
}

pub async fn create_bank_feed(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<CreateBankFeedRequest>,
) -> Result<(StatusCode, Json<BankFeedConnection>), ApiError> {
    created(
        BankMatchingService::new(&state)
            .create_feed(&caller(&ctx), req)
            .await,
    )
}

pub async fn sync_bank_feed(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
) -> ApiResult<serde_json::Value> {
    ok(BankMatchingService::new(&state)
        .sync_feed(&caller(&ctx), id)
        .await
        .map(|(feed, fetched)| serde_json::json!({ "feed": feed, "fetched_lines": fetched })))
}

pub async fn daily_reconciliation(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<DailyReconciliationRequest>,
) -> Result<(StatusCode, Json<BankReconciliationRun>), ApiError> {
    created(
        BankMatchingService::new(&state)
            .daily_reconciliation(&caller(&ctx), req)
            .await,
    )
}

#[derive(Debug, Deserialize)]
pub struct StatementYearQuery {
    pub year: i32,
}

pub async fn year_end_statements(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(query): Query<StatementYearQuery>,
) -> ApiResult<YearEndStatementBalances> {
    ok(BankMatchingService::new(&state)
        .year_end_statements(&ctx.claims.site_id, query.year)
        .await)
}

pub async fn reconciliation_runs(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<BankReconciliationRun>> {
    Json(
        BankMatchingService::new(&state)
            .reconciliation_runs(&ctx.claims.site_id)
            .await,
    )
}

// ---------------------------------------------------------------------------
// R11: heat-share
// ---------------------------------------------------------------------------

pub async fn list_heat_periods(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> ApiResult<Vec<HeatPeriodView>> {
    ok(HeatShareService::new(&state)
        .periods(&ctx.claims.site_id)
        .await)
}

pub async fn preview_heat_period(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<PreviewHeatPeriodRequest>,
) -> ApiResult<HeatPreviewView> {
    ok(HeatShareService::new(&state)
        .preview_period(&caller(&ctx), req)
        .await)
}

pub async fn list_unit_floor_areas(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> ApiResult<Vec<UnitFloorAreaView>> {
    ok(HeatShareService::new(&state)
        .unit_areas(&ctx.claims.site_id)
        .await)
}

pub async fn set_unit_floor_area(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<SetUnitFloorAreaRequest>,
) -> ApiResult<Vec<UnitFloorAreaView>> {
    ok(HeatShareService::new(&state)
        .set_unit_area(&caller(&ctx), req)
        .await)
}

pub async fn create_heat_period(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<CreateHeatPeriodRequest>,
) -> Result<(StatusCode, Json<HeatPeriodView>), ApiError> {
    created(
        HeatShareService::new(&state)
            .create_period(&caller(&ctx), req)
            .await,
    )
}

pub async fn get_heat_period(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
) -> ApiResult<HeatPeriodView> {
    ok(HeatShareService::new(&state)
        .period(&ctx.claims.site_id, id)
        .await)
}

pub async fn record_heat_readings(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<RecordReadingsRequest>,
) -> ApiResult<HeatPeriodView> {
    ok(HeatShareService::new(&state)
        .record_readings(&caller(&ctx), id, req)
        .await)
}

pub async fn approve_heat_period(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
) -> ApiResult<HeatPeriodView> {
    ok(HeatShareService::new(&state)
        .approve(&caller(&ctx), id)
        .await)
}

// ---------------------------------------------------------------------------
// R12: assembly
// ---------------------------------------------------------------------------

pub async fn list_meetings(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<MeetingView>> {
    Json(
        AssemblyService::new(&state)
            .meetings(&ctx.claims.site_id)
            .await,
    )
}

pub async fn create_meeting(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<CreateMeetingRequest>,
) -> Result<(StatusCode, Json<MeetingView>), ApiError> {
    created(
        AssemblyService::new(&state)
            .create_meeting(&caller(&ctx), req)
            .await,
    )
}

pub async fn get_meeting(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
) -> ApiResult<MeetingView> {
    ok(AssemblyService::new(&state)
        .meeting(&ctx.claims.site_id, id)
        .await)
}

pub async fn record_attendance(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<RecordAttendanceRequest>,
) -> ApiResult<MeetingView> {
    ok(AssemblyService::new(&state)
        .record_attendance(&caller(&ctx), id, req)
        .await)
}

pub async fn cast_votes(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<CastVotesRequest>,
) -> ApiResult<Vec<AssemblyVote>> {
    ok(AssemblyService::new(&state)
        .cast_votes(&caller(&ctx), id, req)
        .await)
}

pub async fn close_agenda_item(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
    Json(req): Json<CloseAgendaItemRequest>,
) -> ApiResult<AssemblyDecision> {
    ok(AssemblyService::new(&state)
        .close_item(&caller(&ctx), id, req)
        .await)
}

pub async fn list_decisions(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<Vec<DecisionView>> {
    Json(
        AssemblyService::new(&state)
            .decisions(&ctx.claims.site_id)
            .await,
    )
}

pub async fn record_decision(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<RecordDecisionRequest>,
) -> Result<(StatusCode, Json<AssemblyDecision>), ApiError> {
    created(
        AssemblyService::new(&state)
            .record_decision(&caller(&ctx), req)
            .await,
    )
}

// ---------------------------------------------------------------------------
// R1: budget compliance
// ---------------------------------------------------------------------------

pub async fn budget_legal_basis(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> Json<LegalBasisReport> {
    Json(
        BudgetComplianceService::new(&state)
            .legal_basis(&ctx.claims.site_id)
            .await,
    )
}

pub async fn set_budget_transition(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<SetTransitionRequest>,
) -> ApiResult<LegalBasisReport> {
    ok(BudgetComplianceService::new(&state)
        .set_transition(&caller(&ctx), req)
        .await)
}

// ---------------------------------------------------------------------------
// R13: portfolio
// ---------------------------------------------------------------------------

pub async fn list_companies(State(state): State<AppState>) -> Json<Vec<ManagementCompany>> {
    Json(PortfolioService::new(&state).companies().await)
}

/// Active site managers (at most 500, by name) and the sites already bound.
pub async fn company_options(State(state): State<AppState>) -> ApiResult<CompanyOptions> {
    ok(PortfolioService::new(&state).options().await)
}

pub async fn create_company(
    State(state): State<AppState>,
    Json(req): Json<CreateCompanyRequest>,
) -> Result<(StatusCode, Json<ManagementCompany>), ApiError> {
    PortfolioService::new(&state)
        .create_company(req)
        .await
        .map(|v| (StatusCode::CREATED, Json(v)))
        .map_err(|e| coded_company_fail(COMPANY_TAX_ID_EXISTS, e))
}

pub async fn attach_company_site(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Path(id): Path<i64>,
    Json(req): Json<AttachSiteRequest>,
) -> Result<(StatusCode, Json<ManagementCompanySite>), ApiError> {
    // A platform (TenantManage) route: only the platform scope may name any site.
    scope
        .ensure(&req.site_id)
        .map_err(crate::tenancy::TenantDenied::json)?;
    created(PortfolioService::new(&state).attach_site(id, req).await)
}

pub async fn update_company(
    State(state): State<AppState>,
    Path(id): Path<i64>,
    Json(req): Json<CreateCompanyRequest>,
) -> ApiResult<ManagementCompany> {
    PortfolioService::new(&state)
        .update_company(id, req)
        .await
        .map(Json)
        .map_err(|e| coded_company_fail(COMPANY_TAX_ID_EXISTS, e))
}

pub async fn delete_company(
    State(state): State<AppState>,
    Path(id): Path<i64>,
) -> Result<StatusCode, ApiError> {
    PortfolioService::new(&state)
        .delete_company(id)
        .await
        .map_err(|e| coded_company_fail(COMPANY_HAS_INVOICES, e))?;
    Ok(StatusCode::NO_CONTENT)
}

pub async fn update_company_site(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Path((id, site_id)): Path<(i64, String)>,
    Json(req): Json<UpdateCompanySiteRequest>,
) -> ApiResult<ManagementCompanySite> {
    scope
        .ensure(&site_id)
        .map_err(crate::tenancy::TenantDenied::json)?;
    ok(PortfolioService::new(&state)
        .update_site(id, &site_id, req)
        .await)
}

pub async fn detach_company_site(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Path((id, site_id)): Path<(i64, String)>,
) -> Result<StatusCode, ApiError> {
    scope
        .ensure(&site_id)
        .map_err(crate::tenancy::TenantDenied::json)?;
    PortfolioService::new(&state)
        .detach_site(id, &site_id)
        .await
        .map_err(fail)?;
    Ok(StatusCode::NO_CONTENT)
}

pub async fn add_company_member(
    State(state): State<AppState>,
    Path(id): Path<i64>,
    Json(req): Json<AddMemberRequest>,
) -> Result<(StatusCode, Json<ManagementCompanyMember>), ApiError> {
    created(PortfolioService::new(&state).add_member(id, req).await)
}

pub async fn list_company_members(
    State(state): State<AppState>,
    Path(id): Path<i64>,
) -> ApiResult<Vec<CompanyMember>> {
    ok(PortfolioService::new(&state).members(id).await)
}

pub async fn remove_company_member(
    State(state): State<AppState>,
    Path((id, membership_id)): Path<(i64, i64)>,
) -> Result<StatusCode, ApiError> {
    PortfolioService::new(&state)
        .remove_member(id, membership_id)
        .await
        .map_err(fail)?;
    Ok(StatusCode::NO_CONTENT)
}

pub async fn portfolio_summary(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Path(id): Path<i64>,
) -> ApiResult<PortfolioSummary> {
    ok(PortfolioService::new(&state)
        .summary(&caller(&ctx), id)
        .await)
}

pub async fn issue_fee_invoices(
    State(state): State<AppState>,
    Path(id): Path<i64>,
    Json(req): Json<IssueFeeInvoicesRequest>,
) -> ApiResult<Vec<FeeInvoice>> {
    ok(PortfolioService::new(&state).issue_invoices(id, req).await)
}

pub async fn list_fee_invoices(
    State(state): State<AppState>,
    Path(id): Path<i64>,
) -> Json<Vec<FeeInvoice>> {
    Json(PortfolioService::new(&state).invoices(id).await)
}

// ---------------------------------------------------------------------------
// R14: analytics
// ---------------------------------------------------------------------------

pub async fn collection_analytics(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(q): Query<RangeQuery>,
) -> ApiResult<CollectionAnalytics> {
    Ok(Json(
        AnalyticsService::new(&state)
            .collections(&ctx.claims.site_id, q.months, q.as_of)
            .await
            .map_err(fail)?,
    ))
}

#[derive(Debug, Deserialize)]
pub struct WorkspaceQuery {
    pub period: Option<String>,
    pub block_id: Option<String>,
    pub bucket: Option<String>,
}

pub async fn collections_workspace(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Query(query): Query<WorkspaceQuery>,
) -> ApiResult<CollectionsWorkspace> {
    let blank = |v: Option<String>| v.filter(|s| !s.trim().is_empty());
    ok(CollectionsWorkspaceService::new(&state)
        .workspace(
            &ctx.claims.site_id,
            WorkspaceFilter {
                period: blank(query.period),
                block_id: blank(query.block_id),
                bucket: blank(query.bucket),
            },
        )
        .await)
}

pub async fn record_payment_promise(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<RecordPromiseRequest>,
) -> Result<(StatusCode, Json<PaymentPromise>), ApiError> {
    created(
        CollectionsWorkspaceService::new(&state)
            .record_promise(&caller(&ctx), req)
            .await,
    )
}

pub async fn send_collection_reminder(
    State(state): State<AppState>,
    ctx: AuthzContext,
    Json(req): Json<SendReminderRequest>,
) -> ApiResult<ReminderResult> {
    ok(CollectionsWorkspaceService::new(&state)
        .send_reminder(&caller(&ctx), req)
        .await)
}

/// Requests the caller can decide, counted per queue (#1863).
pub async fn waiting_approvals(
    State(state): State<AppState>,
    ctx: AuthzContext,
) -> ApiResult<Vec<WaitingApproval>> {
    ok(crate::services::approval_queue_service::waiting_approvals(&state, &caller(&ctx)).await)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn company_conflicts_carry_a_stable_code() {
        let (status, Json(body)) = coded_company_fail(
            COMPANY_TAX_ID_EXISTS,
            FinanceError::Conflict("duplicate".to_string()),
        );
        assert_eq!(status, StatusCode::CONFLICT);
        assert_eq!(body["error"]["code"], "COMPANY_TAX_ID_EXISTS");

        let (status, Json(body)) = coded_company_fail(
            COMPANY_HAS_INVOICES,
            FinanceError::NotFound("missing".to_string()),
        );
        assert_eq!(status, StatusCode::NOT_FOUND);
        assert!(body["error"]["code"].is_null());
    }
}
