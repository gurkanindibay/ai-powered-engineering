//! HttpOnly refresh cookie formatting and extraction helpers.

use axum::http::{header, HeaderMap, HeaderValue};

use crate::state::AppState;

pub const REFRESH_COOKIE_NAME: &str = "sitepulse_refresh_token";
const REFRESH_COOKIE_PATH: &str = "/api/v1/auth";
const REFRESH_COOKIE_MAX_AGE_SECONDS: i64 = 7 * 24 * 3600;

fn is_secure_request(state: &AppState, headers: &HeaderMap) -> bool {
    if state.settings.production {
        return true;
    }
    headers
        .get("x-forwarded-proto")
        .and_then(|v| v.to_str().ok())
        .is_some_and(|proto| {
            proto
                .split(',')
                .next()
                .is_some_and(|first| first.trim().eq_ignore_ascii_case("https"))
        })
}

/// Formats the `Set-Cookie` value for the HttpOnly refresh cookie.
#[must_use]
pub fn build_refresh_cookie(token: &str, secure: bool, max_age_seconds: i64) -> String {
    let secure_attr = if secure { "; Secure" } else { "" };
    format!(
        "{REFRESH_COOKIE_NAME}={token}; Path={REFRESH_COOKIE_PATH}; HttpOnly; SameSite=Lax; Max-Age={max_age_seconds}{secure_attr}"
    )
}

/// Builds response headers that set the HttpOnly refresh cookie.
#[must_use]
pub fn set_refresh_cookie_headers(
    state: &AppState,
    request_headers: &HeaderMap,
    token: &str,
) -> HeaderMap {
    let mut out = HeaderMap::new();
    let value = build_refresh_cookie(
        token,
        is_secure_request(state, request_headers),
        REFRESH_COOKIE_MAX_AGE_SECONDS,
    );
    if let Ok(hv) = HeaderValue::from_str(&value) {
        out.insert(header::SET_COOKIE, hv);
    }
    out
}

/// Builds response headers that expire the HttpOnly refresh cookie immediately.
#[must_use]
pub fn clear_refresh_cookie_headers(state: &AppState, request_headers: &HeaderMap) -> HeaderMap {
    let mut out = HeaderMap::new();
    let value = build_refresh_cookie("", is_secure_request(state, request_headers), 0);
    if let Ok(hv) = HeaderValue::from_str(&value) {
        out.insert(header::SET_COOKIE, hv);
    }
    out
}

/// Extracts the refresh token from incoming `Cookie` headers if present.
#[must_use]
pub fn extract_refresh_cookie(headers: &HeaderMap) -> Option<String> {
    for header_value in headers.get_all(header::COOKIE) {
        let Ok(raw) = header_value.to_str() else {
            continue;
        };
        for part in raw.split(';') {
            let trimmed = part.trim();
            if let Some((name, val)) = trimmed.split_once('=') {
                if name.trim() == REFRESH_COOKIE_NAME {
                    let token = val.trim();
                    if !token.is_empty() {
                        return Some(token.to_string());
                    }
                }
            }
        }
    }
    None
}
