//! Authentication route handlers.

use axum::{
    extract::State,
    http::{HeaderMap, StatusCode},
    Json,
};

use crate::error::AppError;
use crate::models::{
    AuthResponse, ChangePasswordRequest, GoogleLoginRequest, PasswordLoginRequest,
    RegisterUserRequest, UserProfileResponse,
};
use crate::services::AuthService;
use crate::state::AppState;

pub async fn login_password(
    State(state): State<AppState>,
    request_headers: HeaderMap,
    Json(payload): Json<PasswordLoginRequest>,
) -> Result<(HeaderMap, Json<AuthResponse>), AppError> {
    let service = AuthService::new(state.clone());
    let res = service
        .authenticate_with_password(payload)
        .await
        .map_err(AppError::from)?;
    let headers =
        crate::security::set_refresh_cookie_headers(&state, &request_headers, &res.refresh_token);
    Ok((headers, Json(res)))
}

pub async fn login_google(
    State(state): State<AppState>,
    request_headers: HeaderMap,
    Json(payload): Json<GoogleLoginRequest>,
) -> Result<(HeaderMap, Json<AuthResponse>), AppError> {
    let service = AuthService::new(state.clone());
    let res = service
        .authenticate_with_google(payload)
        .await
        .map_err(AppError::from)?;
    let headers =
        crate::security::set_refresh_cookie_headers(&state, &request_headers, &res.refresh_token);
    Ok((headers, Json(res)))
}

pub async fn register_password(
    State(state): State<AppState>,
    request_headers: HeaderMap,
    Json(payload): Json<RegisterUserRequest>,
) -> Result<(StatusCode, HeaderMap, Json<AuthResponse>), AppError> {
    let service = AuthService::new(state.clone());
    let res = service.register_with_password(payload).await?;
    let headers =
        crate::security::set_refresh_cookie_headers(&state, &request_headers, &res.refresh_token);
    Ok((StatusCode::CREATED, headers, Json(res)))
}

pub async fn change_password(
    State(state): State<AppState>,
    request_headers: HeaderMap,
    axum::Extension(claims): axum::Extension<crate::auth::Claims>,
    Json(payload): Json<ChangePasswordRequest>,
) -> Result<(HeaderMap, Json<AuthResponse>), AppError> {
    if !payload.email.trim().eq_ignore_ascii_case(&claims.email) {
        return Err(AppError::forbidden("You can only change your own password"));
    }
    let service = AuthService::new(state.clone());
    let res = service
        .change_password(payload)
        .await
        .map_err(AppError::from)?;
    let headers =
        crate::security::set_refresh_cookie_headers(&state, &request_headers, &res.refresh_token);
    Ok((headers, Json(res)))
}

/// Returns the profile of the authenticated caller (identity comes from the token).
pub async fn get_profile(
    State(state): State<AppState>,
    axum::Extension(claims): axum::Extension<crate::auth::Claims>,
) -> Result<Json<UserProfileResponse>, AppError> {
    let service = AuthService::new(state);
    service
        .get_current_profile(&claims)
        .await
        .map(Json)
        .map_err(AppError::from)
}

/// Set the first password of an account with the single-use link the person received (S2/S3).
pub async fn activate_account(
    State(state): State<AppState>,
    Json(payload): Json<crate::services::account_activation_service::ActivateAccountRequest>,
) -> Result<StatusCode, crate::error::AppError> {
    crate::services::AccountActivationService::new(state)
        .activate(payload)
        .await
        .map(|_| StatusCode::NO_CONTENT)
        .map_err(super::site_admin::activation_error)
}

/// Apply a login email change once the new address confirms it (S5).
pub async fn confirm_email_change(
    State(state): State<AppState>,
    Json(payload): Json<crate::services::account_activation_service::ConfirmEmailRequest>,
) -> Result<StatusCode, crate::error::AppError> {
    crate::services::AccountActivationService::new(state)
        .confirm_email(payload)
        .await
        .map(|_| StatusCode::NO_CONTENT)
        .map_err(super::site_admin::activation_error)
}

#[derive(serde::Deserialize)]
pub struct PasswordResetRequest {
    email: String,
}

pub async fn request_password_reset(
    State(state): State<AppState>,
    Json(payload): Json<PasswordResetRequest>,
) -> StatusCode {
    // Do not let delivery latency reveal whether the address is registered.
    tokio::spawn(async move {
        if let Err(error) = crate::services::AccountActivationService::new(state)
            .request_password_reset(&payload.email)
            .await
        {
            tracing::error!(error = %error, "Password recovery request failed");
        }
    });
    StatusCode::NO_CONTENT
}

pub async fn reset_password(
    State(state): State<AppState>,
    Json(payload): Json<crate::services::account_activation_service::ActivateAccountRequest>,
) -> Result<StatusCode, AppError> {
    crate::services::AccountActivationService::new(state)
        .reset_password(payload)
        .await
        .map_err(super::site_admin::activation_error)?;
    Ok(StatusCode::NO_CONTENT)
}
