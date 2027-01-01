//! Authentication and authorization primitives.
//!
//! * Signed HS256 JWTs (`issue_token` / `verify_token`) built from typed claims.
//! * Argon2id password hashing (`hash_password` / `verify_password`).
//! * `require_auth`: an Axum middleware that authenticates every non-public route,
//!   enforces the role policy per route family, and pins path/query `site_id` /
//!   `unit_id` parameters to the caller's tenant. Handlers enforce body/resource
//!   scoping explicitly via `TenantScope` and `AuthzContext`.

// Axum middleware helpers return `Response` as their error so it can be sent as-is.
#![allow(clippy::result_large_err)]

use std::sync::OnceLock;

use argon2::password_hash::{phc::PasswordHash, PasswordHasher, PasswordVerifier};
use argon2::Argon2;
use axum::{
    body::{to_bytes, Body},
    extract::{Request, State},
    http::{header, Method, StatusCode, Uri},
    middleware::Next,
    response::{IntoResponse, Response},
    Json,
};
use chrono::Utc;
use jsonwebtoken::{decode, encode, Algorithm, DecodingKey, EncodingKey, Header, Validation};
use serde::{Deserialize, Serialize};
use sha2::Sha256;

use crate::models::Role;
use crate::state::AppState;

/// Access tokens live for ten minutes; server-side sessions can revoke them immediately.
pub const TOKEN_TTL_SECONDS: i64 = 600;
/// Minimum password length, applied to registration, change and reset alike.
pub const MIN_PASSWORD_LENGTH: usize = 10;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Claims {
    pub sid: String,
    pub ver: i64,
    pub iss: String,
    pub aud: String,
    pub jti: String,
    pub sub: String,
    pub email: String,
    pub role: Role,
    pub site_id: String,
    #[serde(default)]
    pub unit_id: Option<String>,
    pub iat: i64,
    pub exp: i64,
}

impl Claims {
    pub fn is_saas_admin(&self) -> bool {
        self.role == Role::SaasAdmin
    }
    pub fn is_site_staff(&self) -> bool {
        self.role == Role::SiteManager
    }
}

// ---------------------------------------------------------------------------
// Secrets
// ---------------------------------------------------------------------------

fn jwt_secret() -> Result<&'static [u8], String> {
    static SECRET: OnceLock<Result<Vec<u8>, String>> = OnceLock::new();
    SECRET
        .get_or_init(|| match std::env::var("SITEPULSE_JWT_SECRET") {
            Ok(s) if s.len() >= 32 => Ok(s.into_bytes()),
            Ok(_) => Err("SITEPULSE_JWT_SECRET must be at least 32 bytes".to_string()),
            Err(_) if crate::config::is_production() => {
                Err("SITEPULSE_JWT_SECRET is required".to_string())
            }
            Err(_) => {
                use rand::RngExt;
                let mut bytes = vec![0u8; 48];
                rand::rng().fill(&mut bytes[..]);
                Ok(bytes)
            }
        })
        .as_deref()
        .map_err(Clone::clone)
}

/// Password for the bootstrap SaaS administrator: `SITEPULSE_BOOTSTRAP_ADMIN_PASSWORD`
/// when set, otherwise a random one-time password logged once at startup. The
/// account is always created with `must_change_password = true`.
pub fn bootstrap_admin_password() -> String {
    static PASSWORD: OnceLock<String> = OnceLock::new();
    PASSWORD
        .get_or_init(|| match std::env::var("SITEPULSE_BOOTSTRAP_ADMIN_PASSWORD") {
            Ok(p) if p.chars().count() >= MIN_PASSWORD_LENGTH => p,
            _ => {
                let p = generate_scoped_temporary_password(TemporaryPasswordScope::BootstrapAdmin);
                tracing::warn!("Bootstrap administrator requires a configured password for interactive sign-in");
                p
            }
        })
        .clone()
}

/// Validate secrets before accepting requests.
///
/// # Errors
/// Rejects missing production secrets or invalid configuration.
pub fn validate_configuration() -> Result<(), String> {
    crate::config::validate_mode()?;
    jwt_secret()?;
    if crate::config::is_production()
        && std::env::var("SITEPULSE_BANK_WEBHOOK_SECRET")
            .map(|s| s.is_empty())
            .unwrap_or(true)
    {
        return Err("SITEPULSE_BANK_WEBHOOK_SECRET is required in production".to_string());
    }
    Ok(())
}
fn issuer() -> String {
    std::env::var("SITEPULSE_JWT_ISSUER").unwrap_or_else(|_| "sitepulse".to_string())
}
fn audience() -> String {
    std::env::var("SITEPULSE_JWT_AUDIENCE").unwrap_or_else(|_| "sitepulse-api".to_string())
}

/// Sign an access credential. A stored session is still required to authorize it.
///
/// # Errors
/// Returns a signing/configuration error.
pub fn issue_token(
    user_id: &str,
    email: &str,
    role: Role,
    site_id: &str,
    unit_id: Option<&str>,
) -> Result<String, String> {
    issue_token_for_session(
        user_id,
        email,
        role,
        site_id,
        unit_id,
        &uuid::Uuid::new_v4().to_string(),
        1,
    )
}
/// Sign credentials for an existing session.
///
/// # Errors
/// Returns a signing/configuration error.
pub fn issue_session_token(
    user: &crate::models::User,
    sid: &str,
    version: i64,
    unit_id: Option<&str>,
) -> Result<String, String> {
    issue_token_for_session(
        &user.id,
        &user.email,
        user.role,
        &user.site_id,
        unit_id,
        sid,
        version,
    )
}
#[derive(Serialize, Deserialize)]
struct AccessToken {
    sub: String,
    sid: String,
    ver: i64,
    iss: String,
    aud: String,
    iat: i64,
    exp: i64,
    jti: String,
}
/// Sign credentials containing identity/session references only.
///
/// # Errors
/// Returns a signing/configuration error.
pub fn issue_token_for_session(
    user_id: &str,
    _email: &str,
    _role: Role,
    _site_id: &str,
    _unit_id: Option<&str>,
    sid: &str,
    version: i64,
) -> Result<String, String> {
    let now = Utc::now().timestamp();
    let token = AccessToken {
        sub: user_id.to_string(),
        sid: sid.to_string(),
        ver: version,
        iss: issuer(),
        aud: audience(),
        iat: now,
        exp: now + TOKEN_TTL_SECONDS,
        jti: uuid::Uuid::new_v4().to_string(),
    };
    let key =
        EncodingKey::from_secret(jwt_secret()?).map_err(|_| "Token signing failed".to_string())?;
    encode(&Header::new(Algorithm::HS256), &token, &key)
        .map_err(|_| "Token signing failed".to_string())
}
/// Validate the credential, then resolve authority from server-side storage.
///
/// # Errors
/// Returns a generic error for invalid or expired credentials.
pub fn verify_token(token: &str) -> Result<Claims, String> {
    let mut validation = Validation::new(Algorithm::HS256);
    validation.leeway = 30;
    validation.set_issuer(&[issuer()]);
    validation.set_audience(&[audience()]);
    validation.set_required_spec_claims(&["exp", "iss", "aud", "sub"]);
    let key =
        DecodingKey::from_secret(jwt_secret()?).map_err(|_| "Invalid access token".to_string())?;
    let token = decode::<AccessToken>(token, &key, &validation)
        .map_err(|_| "Invalid access token".to_string())?
        .claims;
    if token.sid.is_empty()
        || token.sub.is_empty()
        || token.jti.is_empty()
        || token.ver < 1
        || token.iat > Utc::now().timestamp() + 30
        || !matches!(token.exp.checked_sub(token.iat),Some(ttl) if (1..=TOKEN_TTL_SECONDS).contains(&ttl))
    {
        return Err("Invalid access token".to_string());
    }
    Ok(Claims {
        sub: token.sub,
        sid: token.sid,
        ver: token.ver,
        iss: token.iss,
        aud: token.aud,
        iat: token.iat,
        exp: token.exp,
        jti: token.jti,
        email: String::new(),
        site_id: String::new(),
        role: Role::HomeResident,
        unit_id: None,
    })
}

// ---------------------------------------------------------------------------
// Passwords
// ---------------------------------------------------------------------------

pub fn hash_password(password: &str) -> Result<String, String> {
    Argon2::default()
        .hash_password(password.as_bytes())
        .map(|hash| hash.to_string())
        .map_err(|_| "Password hashing failed".to_string())
}

/// Verifies a password against a stored PHC-format argon2 hash. Any other stored
/// format (plaintext, placeholder prefixes, unsalted digests) never verifies.
pub fn verify_password(password: &str, stored_hash: &str) -> bool {
    match PasswordHash::new(stored_hash) {
        Ok(parsed) => Argon2::default()
            .verify_password(password.as_bytes(), &parsed)
            .is_ok(),
        Err(_) => false,
    }
}

pub fn is_argon2_hash(stored: &str) -> bool {
    stored.starts_with("$argon2")
}

/// Recovers the plaintext hidden in a legacy placeholder "hash" so the boot-time
/// upgrade can re-hash it with argon2id. Returns `None` for real hashes.
pub fn legacy_plaintext(stored: &str) -> Option<String> {
    if is_argon2_hash(stored) {
        return None;
    }
    for prefix in ["argon2id_hash_placeholder:", "ARGON2_HASH_", "HASH_"] {
        if let Some(rest) = stored.strip_prefix(prefix) {
            return Some(rest.to_string());
        }
    }
    // An unsalted SHA-256 digest cannot be reversed; the account must be reset.
    if stored.len() == 64 && stored.chars().all(|c| c.is_ascii_hexdigit()) {
        return None;
    }
    Some(stored.to_string())
}

pub fn validate_new_password(password: &str) -> Result<(), String> {
    if password.len() > 1024 {
        return Err("Şifre çok uzun.".to_string());
    }
    if password.chars().count() < MIN_PASSWORD_LENGTH {
        return Err(format!(
            "Şifre en az {} karakter olmalı.",
            MIN_PASSWORD_LENGTH
        ));
    }
    Ok(())
}

/// Passwords that are long enough for the length rule but appear in every breach list.
const COMMON_PASSWORDS: &[&str] = &[
    "1234567890",
    "12345678910",
    "0123456789",
    "1q2w3e4r5t",
    "qwertyuiop",
    "qwerty1234",
    "qwerty12345",
    "password12",
    "password123",
    "password1234",
    "passw0rd123",
    "1234567891",
    "abcdefghij",
    "abcd123456",
    "iloveyou12",
    "iloveyou123",
    "welcome123",
    "welcome1234",
    "administrator",
    "letmein1234",
    "changeme123",
    "sitepulse123",
    "sitepulse1234",
    "1111111111",
    "0000000000",
    "9876543210",
    "asdfghjkl1",
    "zxcvbnm123",
];

/// True for one repeated character, any unit repeated throughout, or one
/// ascending or descending run such as `abcdefghijkl`. Digits wrap (`9`, `0`).
fn is_predictable_pattern(password: &str) -> bool {
    let chars: Vec<char> = password.chars().collect();
    let repeats =
        (1..=chars.len() / 2).any(|unit| chars.iter().skip(unit).zip(&chars).all(|(a, b)| a == b));
    let run = |step: i64| {
        chars.windows(2).all(|pair| match pair {
            [a, b] if a.is_ascii_digit() && b.is_ascii_digit() => {
                (i64::from(u32::from(*b)) - i64::from(u32::from(*a)) - step).rem_euclid(10) == 0
            }
            [a, b] => i64::from(u32::from(*b)) - i64::from(u32::from(*a)) == step,
            _ => false,
        })
    };
    repeats || run(1) || run(-1)
}

/// Rejects passwords that repeat the account's own identity or a well-known weak value.
///
/// # Errors
/// Returns a user-facing message when the password is unacceptable.
pub fn validate_password_for_account(
    password: &str,
    email: &str,
    full_name: &str,
) -> Result<(), String> {
    validate_new_password(password)?;
    let folded = crate::domain::fold_turkish(password.trim());
    let email =
        crate::domain::fold_turkish(&crate::domain::email::NormalizedEmail::normalize(email));
    let local = email.split('@').next().unwrap_or_default();
    let name = crate::domain::fold_turkish(full_name.trim());
    if folded == email
        || (!local.is_empty() && folded == local)
        || (!name.is_empty() && folded == name)
    {
        return Err("Şifre e-posta adresiniz veya adınızla aynı olamaz.".to_string());
    }
    if COMMON_PASSWORDS.contains(&folded.as_str()) {
        return Err("Şifre çok yaygın. Tahmin edilmesi daha zor bir şifre seçin.".to_string());
    }
    if is_predictable_pattern(&folded) {
        return Err(
            "Şifre çok kolay tahmin edilebilir. Tekrar eden veya sıralı karakterler kullanmayın."
                .to_string(),
        );
    }
    Ok(())
}

/// Account category selecting the display prefix of a generated one-time password.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TemporaryPasswordScope {
    SiteAdmin,
    HomeResident,
    BootstrapAdmin,
    ResidentUnitInvite,
    ResidentApproval,
}

fn random_token_part() -> String {
    use rand::RngExt;
    const ALPHABET: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    let mut rng = rand::rng();
    (0..5)
        .map(|_| ALPHABET[rng.random_range(0..ALPHABET.len())] as char)
        .collect()
}

/// Generates a random one-time password with a fixed scope prefix without passing
/// hardcoded string arguments through password-generating call sites.
pub fn generate_scoped_temporary_password(scope: TemporaryPasswordScope) -> String {
    let first = random_token_part();
    let second = random_token_part();
    match scope {
        TemporaryPasswordScope::SiteAdmin => format!("SP-{first}-{second}"),
        TemporaryPasswordScope::HomeResident => format!("SP-HANE-{first}-{second}"),
        TemporaryPasswordScope::BootstrapAdmin => format!("SP-ADMIN-{first}-{second}"),
        TemporaryPasswordScope::ResidentUnitInvite => format!("SP-SAKIN-{first}-{second}"),
        TemporaryPasswordScope::ResidentApproval => format!("SP-RESIDENT-{first}-{second}"),
    }
}

/// Hex SHA-256 digest used to store one-time tokens without keeping them in clear text.
pub fn token_digest(token: &str) -> String {
    use sha2::Digest;
    hex::encode(Sha256::digest(token.as_bytes()))
}

// ---------------------------------------------------------------------------
// Webhook signatures
// ---------------------------------------------------------------------------

/// Environment variable holding the shared bank webhook secret.
pub const BANK_WEBHOOK_SECRET_ENV: &str = "SITEPULSE_BANK_WEBHOOK_SECRET";

/// Verifies `hex(HMAC-SHA256(secret, raw_body))` in constant time against an
/// explicit `secret` slice. A missing or empty secret rejects every request.
pub fn verify_webhook_signature_with_secret(
    secret: Option<&str>,
    raw_body: &[u8],
    signature_hex: Option<&str>,
) -> bool {
    let Some(secret) = secret.filter(|s| !s.is_empty()) else {
        return false;
    };
    let Some(sig) = signature_hex else {
        return false;
    };
    crate::domain::fingerprint::verify_hmac_sha256_hex(secret.as_bytes(), raw_body, sig)
}

/// Verifies `hex(HMAC-SHA256(secret, raw_body))` in constant time against the
/// secret configured in [`BANK_WEBHOOK_SECRET_ENV`]. A missing or empty secret
/// rejects every request. The cryptography lives in
/// [`crate::domain::fingerprint::verify_hmac_sha256_hex`], which takes the
/// secret as a parameter; this wrapper only resolves configuration.
///
/// No timestamp or replay window is enforced: redeliveries are handled by the
/// payload-hash idempotency claim, not by the signature.
pub fn verify_webhook_signature(raw_body: &[u8], signature_hex: Option<&str>) -> bool {
    let secret = std::env::var(BANK_WEBHOOK_SECRET_ENV).ok();
    verify_webhook_signature_with_secret(secret.as_deref(), raw_body, signature_hex)
}

pub fn sign_webhook_body(secret: &str, raw_body: &[u8]) -> String {
    crate::domain::fingerprint::hmac_sha256_hex(secret.as_bytes(), raw_body)
}

// ---------------------------------------------------------------------------
// Route policy
// ---------------------------------------------------------------------------

pub use crate::domain::same_id;

/// The login account with `id`. The directory also holds every person as `person-<id>`,
/// numbered by its own sequence, so a number-only match must never reach one.
pub fn find_account<'a>(
    users: &'a [crate::models::User],
    id: &str,
) -> Option<&'a crate::models::User> {
    users.iter().find(|u| u.id == id).or_else(|| {
        let person = |id: &str| id.starts_with("person-");
        users
            .iter()
            .find(|u| person(&u.id) == person(id) && same_id(&u.id, id))
    })
}

fn error(status: StatusCode, message: &str) -> Response {
    (
        status,
        Json(serde_json::json!({ "status": "ERROR", "message": message })),
    )
        .into_response()
}

async fn check_unit_access(state: &AppState, claims: &Claims, id: &str) -> Result<(), Response> {
    crate::authorization::unit(state, claims, id)
        .await
        .map_err(IntoResponse::into_response)
}
fn check_site_access(claims: &Claims, site: &str) -> Result<(), Response> {
    crate::authorization::SiteId::parse(site).map_err(IntoResponse::into_response)?;
    if crate::authorization::same_site(&claims.site_id, site) {
        Ok(())
    } else {
        Err(crate::authorization::SecurityError::NotFound.into_response())
    }
}

/// Returns the URI with `site_id` pinned to the caller's site: an explicit
/// value for another site is rejected, a missing value is filled in.
fn pin_query_site(uri: &Uri, claims: &Claims) -> Result<Uri, Response> {
    let query = uri.query().unwrap_or("");
    let mut pairs: Vec<(String, String)> = url_pairs(query);
    let is_site_key = |k: &str| k == "site_id" || k == "siteId";
    let mut has_site = false;
    for (k, v) in &pairs {
        if is_site_key(k) && !v.is_empty() {
            has_site = true;
            check_site_access(claims, v)?;
        }
    }
    if has_site || claims.site_id.is_empty() {
        return Ok(uri.clone());
    }
    // An empty `site_id=` counts as missing and is replaced by the caller's site.
    pairs.retain(|(k, _)| !is_site_key(k));
    pairs.push(("site_id".to_string(), claims.site_id.clone()));
    let new_query: Vec<String> = pairs
        .iter()
        .map(|(k, v)| format!("{}={}", encode_component(k), encode_component(v)))
        .collect();
    let pq = format!("{}?{}", uri.path(), new_query.join("&"));
    let mut parts = uri.clone().into_parts();
    parts.path_and_query = Some(
        pq.parse()
            .map_err(|_| error(StatusCode::BAD_REQUEST, "Malformed query"))?,
    );
    Uri::from_parts(parts).map_err(|_| error(StatusCode::BAD_REQUEST, "Malformed query"))
}

fn url_pairs(query: &str) -> Vec<(String, String)> {
    query
        .split('&')
        .filter(|s| !s.is_empty())
        .map(|kv| {
            let mut it = kv.splitn(2, '=');
            let k = decode_component(it.next().unwrap_or(""));
            let v = decode_component(it.next().unwrap_or(""));
            (k, v)
        })
        .collect()
}

fn decode_component(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'+' => out.push(b' '),
            b'%' if i + 2 < bytes.len() => {
                if let Some(b) = s
                    .get(i + 1..i + 3)
                    .and_then(|h| u8::from_str_radix(h, 16).ok())
                {
                    out.push(b);
                    i += 3;
                    continue;
                }
                out.push(b'%');
            }
            b => out.push(b),
        }
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn encode_component(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{:02X}", b));
        }
    }
    out
}

pub fn bearer_token(req: &Request) -> Option<String> {
    let mut values = req.headers().get_all(header::AUTHORIZATION).iter();
    let value = values.next()?.to_str().ok()?;
    if values.next().is_some() {
        return None;
    }
    let mut words = value.split_ascii_whitespace();
    if !words.next()?.eq_ignore_ascii_case("Bearer") {
        return None;
    }
    let token = words.next()?;
    if words.next().is_some() || token.is_empty() {
        return None;
    }
    Some(token.to_string())
}

/// Limit expensive password operations independently of request concurrency.
///
/// # Errors
/// Returns an error if the worker semaphore is unavailable.
pub async fn password_permit() -> Result<tokio::sync::OwnedSemaphorePermit, String> {
    static LIMIT: OnceLock<std::sync::Arc<tokio::sync::Semaphore>> = OnceLock::new();
    LIMIT
        .get_or_init(|| std::sync::Arc::new(tokio::sync::Semaphore::new(4)))
        .clone()
        .acquire_owned()
        .await
        .map_err(|_| "Password workers unavailable".to_string())
}
/// Hash a password outside asynchronous reactor threads.
///
/// # Errors
/// Propagates hashing and worker errors.
pub async fn hash_password_async(password: String) -> Result<String, String> {
    let permit = password_permit().await?;
    tokio::task::spawn_blocking(move || {
        let _permit = permit;
        hash_password(&password)
    })
    .await
    .map_err(|_| "Password worker unavailable".to_string())?
}
/// Verify a password outside asynchronous reactor threads.
///
/// # Errors
/// Propagates worker errors.
pub async fn verify_password_async(password: String, hash: String) -> Result<bool, String> {
    if password.len() > 1024 {
        return Ok(false);
    }
    let permit = password_permit().await?;
    tokio::task::spawn_blocking(move || {
        let _permit = permit;
        verify_password(&password, &hash)
    })
    .await
    .map_err(|_| "Password worker unavailable".to_string())
}

/// Requests per minute from one client address to the public routes.
const PUBLIC_PER_ADDRESS_LIMIT: u32 = 120;
/// Attempts per minute from one client against one account.
const ACCOUNT_ATTEMPTS_PER_CLIENT: u32 = 10;
/// Attempts per minute against one account from all clients together.
const ACCOUNT_ATTEMPTS_TOTAL: u32 = 60;
/// Circuit breaker for all public traffic; far above legitimate use.
const PUBLIC_GLOBAL_LIMIT: u32 = 6000;

/// Counts one request against every key; false when any limit is exceeded.
/// Counters live in process memory and reset with the process.
async fn throttle_allows(state: &AppState, mut keys: Vec<(String, u32)>) -> bool {
    keys.push(("global".to_string(), PUBLIC_GLOBAL_LIMIT));
    let mut store = state.security.lock().await;
    store
        .login_attempts
        .retain(|_, (at, _)| at.elapsed().as_secs() < 60);
    if store.login_attempts.len() > 50_000 {
        return false;
    }
    let mut allowed = true;
    for (key, max) in keys {
        let attempt = store
            .login_attempts
            .entry(key)
            .or_insert((std::time::Instant::now(), 0));
        attempt.1 += 1;
        if attempt.1 > max {
            allowed = false;
        }
    }
    allowed
}

/// Authentication, explicit route policy, current resource scope and audit identity.
pub async fn require_auth(State(state): State<AppState>, mut req: Request, next: Next) -> Response {
    use crate::authorization::{AuthzContext, RoutePolicy, SecurityError};
    let template = req
        .extensions()
        .get::<axum::extract::MatchedPath>()
        .map(|p| p.as_str())
        .unwrap_or("")
        .to_string();
    let policy = crate::app::route_policy(req.method().as_str(), &template);
    let Some(policy) = policy else {
        return SecurityError::NotFound.into_response();
    };
    let mut audit = req
        .extensions()
        .get::<crate::audit::AuditContext>()
        .cloned()
        .unwrap_or(crate::audit::AuditContext {
            source_ip: None,
            user_agent: None,
            permissions: Vec::new(),
            support_grant_id: None,
            site_id: None,
            platform: false,
            development: false,
            request_id: uuid::Uuid::new_v4().to_string(),
            actor_kind: "ANONYMOUS".to_string(),
            actor_id: None,
            actor_role: None,
            session_id: None,
        });
    if matches!(policy, RoutePolicy::Public | RoutePolicy::DevPublic) {
        let client = audit
            .source_ip
            .clone()
            .unwrap_or_else(|| "unknown".to_string());
        let is_credential_route = template.starts_with("/api/v1/auth/")
            || template.contains("/register")
            || template.contains("/registration/submit/");
        let mut keys = vec![(format!("addr:{client}"), PUBLIC_PER_ADDRESS_LIMIT)];
        if is_credential_route {
            let (parts, body) = req.into_parts();
            let bytes = match to_bytes(body, 16384).await {
                Ok(b) => b,
                Err(_) => return SecurityError::BadRequest.into_response(),
            };
            let payload = serde_json::from_slice::<serde_json::Value>(&bytes).ok();
            let recovery = matches!(
                template.as_str(),
                "/api/v1/auth/forgot-password" | "/api/v1/auth/reset-password"
            );
            let account = payload
                .as_ref()
                .and_then(|v| {
                    if template == "/api/v1/auth/reset-password" {
                        v.get("token").and_then(|v| v.as_str()).map(token_digest)
                    } else {
                        v.get("email")
                            .and_then(|v| v.as_str())
                            .map(crate::domain::email::NormalizedEmail::normalize)
                            .or_else(|| {
                                v.get("refresh_token")
                                    .and_then(|v| v.as_str())
                                    .map(token_digest)
                            })
                    }
                })
                .unwrap_or_else(|| template.to_string());
            let namespace = if recovery {
                template.as_str()
            } else {
                "credential"
            };
            keys.push((
                format!("client-account:{namespace}:{client}:{account}"),
                ACCOUNT_ATTEMPTS_PER_CLIENT,
            ));
            keys.push((
                format!("account:{namespace}:{account}"),
                ACCOUNT_ATTEMPTS_TOTAL,
            ));
            if !throttle_allows(&state, keys).await {
                return SecurityError::RateLimited.into_response();
            }
            req = Request::from_parts(parts, Body::from(bytes));
        } else if !throttle_allows(&state, keys).await {
            return SecurityError::RateLimited.into_response();
        }
        return crate::audit::CONTEXT.scope(audit, next.run(req)).await;
    }
    let Some(token) = bearer_token(&req) else {
        return SecurityError::Unauthenticated.into_response();
    };
    let claims = match verify_token(&token) {
        Ok(c) => c,
        Err(_) => return SecurityError::Unauthenticated.into_response(),
    };
    let (mut claims, must_change, stepped_up, term_years) =
        match crate::security::validate(&state, claims).await {
            Ok(c) => c,
            Err(e) => return e.into_response(),
        };
    crate::audit::identify(
        &claims.sub,
        claims.role.as_str(),
        &claims.sid,
        &claims.site_id,
    );
    if must_change
        && !matches!(
            template.as_str(),
            "/api/v1/auth/change-password"
                | "/api/v1/auth/me"
                | "/api/v1/auth/logout"
                | "/api/v1/auth/logout-all"
        )
    {
        return SecurityError::PasswordChange.into_response();
    }
    if template == "/api/v1/auth/link-google" && !stepped_up {
        return SecurityError::StepUp.into_response();
    }
    let mut permissions = crate::models::Permission::permissions_for_role(claims.role);
    if let Some(grant) = req.headers().get("x-sitepulse-support-grant") {
        if !claims.is_saas_admin() {
            return SecurityError::Forbidden.into_response();
        }
        let Ok(grant) = grant.to_str() else {
            return SecurityError::Forbidden.into_response();
        };
        let Some(pool) = &state.pool else {
            return SecurityError::Unavailable.into_response();
        };
        // tenant-guard: platform — support_grants lookup by grant_id before site_id is resolved.
        let mut conn = match pool.get().await {
            Ok(c) => c,
            Err(_) => return SecurityError::Unavailable.into_response(),
        };
        let client = match crate::db::begin_platform_read(&mut conn).await {
            Ok(tx) => tx,
            Err(_) => return SecurityError::Unavailable.into_response(),
        };
        let user = match crate::db::require_id("user", &claims.sub) {
            Ok(id) => id,
            Err(_) => return SecurityError::Unauthenticated.into_response(),
        };
        // person-scope: identity — the grant is the authenticated user's own (claims.sub)
        let row=match client.query_opt("SELECT g.site_id,g.permissions FROM support_grants g JOIN users approver ON approver.id=g.approved_by JOIN sites site ON site.id=g.site_id WHERE g.id=$1 AND g.operator_user_id=$2 AND g.approved_by<>g.operator_user_id AND approver.role='SAAS_ADMIN' AND approver.is_active AND g.revoked_at IS NULL AND g.expires_at>now() AND site.status IN ('ACTIVE','TRIAL') AND site.deleted_at IS NULL",&[&grant,&user]).await{Ok(Some(row))=>row,Ok(None)=>return SecurityError::Forbidden.into_response(),Err(_)=>return SecurityError::Unavailable.into_response()};
        claims.site_id = row.get::<_, i64>(0).to_string();
        audit.support_grant_id = Some(grant.to_string());
        permissions = row
            .get::<_, Vec<String>>(1)
            .into_iter()
            .filter_map(|s| {
                serde_json::from_value::<crate::models::Permission>(serde_json::Value::String(s))
                    .ok()
            })
            .collect();
    }
    // Out of office but the year is not locked: that year only (TM-3, TM-4).
    if let Err(error) = crate::security::within_term(term_years.as_deref(), req.uri().path()) {
        return error.into_response();
    }
    let required = match policy {
        RoutePolicy::Require(permission) => Some(permission),
        RoutePolicy::RequireAny(options) => {
            let Some(permission) = options.iter().find(|p| permissions.contains(p)).copied() else {
                return SecurityError::Forbidden.into_response();
            };
            Some(permission)
        }
        _ => None,
    };
    if let Some(permission) = required {
        if !permissions.contains(&permission) {
            return SecurityError::Forbidden.into_response();
        }
        let sensitive = matches!(
            permission,
            crate::models::Permission::PaymentReverse
                | crate::models::Permission::PaymentReassignmentApprove
                | crate::models::Permission::SupportAccess
                | crate::models::Permission::RoleGrant
                | crate::models::Permission::PersonExport
                | crate::models::Permission::PersonIdentityManage
                | crate::models::Permission::AuditLogExport
        ) || matches!(
            permission,
            crate::models::Permission::BankAccountManage
                | crate::models::Permission::PlatformIntegrationConfigure
        ) && req.method() != Method::GET
            || template.ends_with("/persons/:person_id/merge")
            || template.ends_with("/persons/{person_id}/merge")
            || template.ends_with("/transfer-ownership")
            || template.ends_with("/reset-admin-password")
            || template.ends_with("/platform-roles");
        let read_only_preview = template.ends_with("/reassignments/preview");
        if sensitive && !stepped_up && !read_only_preview {
            return SecurityError::StepUp.into_response();
        }
    }
    if matches!(policy, RoutePolicy::Development) && !claims.is_saas_admin() {
        return SecurityError::Forbidden.into_response();
    }
    audit.site_id = crate::authorization::SiteId::parse(&claims.site_id)
        .ok()
        .and_then(|_| crate::domain::parse_id_to_i64(&claims.site_id).map(|s| s.to_string()));
    audit.permissions = permissions.clone();
    audit.platform = matches!(
        policy,
        RoutePolicy::Require(
            crate::models::Permission::TenantManage
                | crate::models::Permission::SupportAccess
                | crate::models::Permission::PlatformIntegrationConfigure
        )
    );
    audit.development = matches!(policy, RoutePolicy::Development);
    audit.actor_kind = "USER".to_string();
    audit.actor_id = Some(claims.sub.clone());
    audit.actor_role = Some(claims.role.as_str().to_string());
    audit.session_id = Some(claims.sid.clone());
    crate::audit::record_context(&audit);
    let context = AuthzContext {
        claims: claims.clone(),
        permissions,
        request_id: audit.request_id.clone(),
        stepped_up,
    };
    crate::audit::CONTEXT
        .scope(audit, async move {
            let result = scope_request(&state, &claims, &mut req, policy).await;
            if let Err(response) = result {
                return response;
            }
            req.extensions_mut().insert(claims);
            req.extensions_mut().insert(context);
            next.run(req).await
        })
        .await
}

async fn scope_request(
    state: &AppState,
    claims: &Claims,
    req: &mut Request,
    policy: crate::authorization::RoutePolicy,
) -> Result<(), Response> {
    use crate::authorization::{self, RoutePolicy};
    use crate::models::Permission;
    if matches!(
        policy,
        RoutePolicy::SelfOnly
            | RoutePolicy::Development
            | RoutePolicy::Require(
                Permission::TenantManage
                    | Permission::SupportAccess
                    | Permission::PlatformIntegrationConfigure
            )
    ) {
        return Ok(());
    }
    // Platform audit access is deliberately restricted to NULL-site events.
    if claims.is_saas_admin() && claims.site_id.is_empty() {
        if matches!(policy, RoutePolicy::Require(Permission::AuditLogRead)) {
            return Ok(());
        }
        // A platform-wide integration status that site staff may read too. Matched
        // by route, so no other route skips site scoping by listing the permission.
        if req
            .extensions()
            .get::<axum::extract::MatchedPath>()
            .is_some_and(|path| path.as_str() == "/api/v1/bank/kuveyt-turk/status")
        {
            return Ok(());
        }
        return Err(authorization::SecurityError::Forbidden.into_response());
    }
    let path = req.uri().path().to_string();
    let parts: Vec<&str> = path.trim_matches('/').split('/').collect();
    let template = req
        .extensions()
        .get::<axum::extract::MatchedPath>()
        .map(|p| p.as_str().to_string())
        .unwrap_or_default();
    // Finance-only annual snapshots are already scoped to the caller's site.
    let finance_year_statement = matches!(
        template.as_str(),
        "/api/v1/fiscal-years/:fiscal_year/units/:unit_id/statement"
            | "/api/v1/fiscal-years/{fiscal_year}/units/{unit_id}/statement"
            | "/api/v1/fiscal-years/:fiscal_year/units/:unit_id/statement/pdf"
            | "/api/v1/fiscal-years/{fiscal_year}/units/{unit_id}/statement/pdf"
    );
    if !finance_year_statement
        && (template.contains(":unit_id")
            || template.contains("{unit_id}")
            || template.starts_with("/api/v1/units/:id")
            || template.starts_with("/api/v1/units/{id}")
            || template.starts_with("/api/v1/site-admin/units/:id")
            || template.starts_with("/api/v1/site-admin/units/{id}")
            || template.starts_with("/api/v1/site-admin/home-owners/:id")
            || template.starts_with("/api/v1/site-admin/home-owners/{id}"))
    {
        let idx = if matches!(parts.get(2), Some(&"fiscal-years")) {
            5
        } else if matches!(parts.get(2), Some(&"site-admin" | &"home-residents")) {
            4
        } else {
            3
        };
        if let Some(id) = parts.get(idx) {
            // The statement is a historical record: a former owner or tenant with
            // an outstanding charge keeps read access to their own liabilities.
            // Every other unit route keeps the current-relationship rule. The
            // template is compared exactly so a future `/statement/...` subroute
            // can never inherit the historical rule.
            if template == "/api/v1/residents/:unit_id/statement"
                || template == "/api/v1/residents/{unit_id}/statement"
                || template == "/api/v1/residents/:unit_id/statement/pdf"
                || template == "/api/v1/residents/{unit_id}/statement/pdf"
                || template == "/api/v1/residents/:unit_id/year-statements"
                || template == "/api/v1/residents/{unit_id}/year-statements"
                || template == "/api/v1/residents/:unit_id/year-statements/:fiscal_year/pdf"
                || template == "/api/v1/residents/{unit_id}/year-statements/{fiscal_year}/pdf"
                || (req.method() == axum::http::Method::GET
                    && (template == "/api/v1/residents/:unit_id/virman-requests"
                        || template == "/api/v1/residents/{unit_id}/virman-requests"
                        || template == "/api/v1/residents/:unit_id/disputes"
                        || template == "/api/v1/residents/{unit_id}/disputes"))
            {
                let access = authorization::statement_unit(state, claims, id)
                    .await
                    .map_err(IntoResponse::into_response)?;
                // The handler builds the statement from a separate state read:
                // hand it the decision so a historical grant never falls back
                // to a current holder's section.
                req.extensions_mut().insert(access);
            } else if template == "/api/v1/residents/:unit_id/payment-intents"
                || template == "/api/v1/residents/{unit_id}/payment-intents"
                || template == "/api/v1/residents/:unit_id/payment-intents/:intent_id"
                || template == "/api/v1/residents/{unit_id}/payment-intents/{intent_id}"
                || (req.method() == axum::http::Method::POST
                    && (template == "/api/v1/residents/:unit_id/disputes"
                        || template == "/api/v1/residents/{unit_id}/disputes"))
            {
                let access = authorization::payable_unit(state, claims, id)
                    .await
                    .map_err(IntoResponse::into_response)?;
                req.extensions_mut().insert(access);
            } else if
            // Household and payment-profile changes by residents need the unit's owner;
            // managers are scoped to their site by `check_unit_access`.
            matches!(
                policy,
                RoutePolicy::Require(
                    Permission::UnitInviteCoResident | Permission::UnitManageHousehold
                )
            ) || matches!(
                policy,
                RoutePolicy::RequireAny(_)
                    | RoutePolicy::Require(Permission::UnitPaymentProfileManage)
            ) && matches!(claims.role, Role::HomeOwner | Role::HomeResident)
            {
                authorization::owned_unit(state, claims, id)
                    .await
                    .map_err(IntoResponse::into_response)?;
            } else {
                check_unit_access(state, claims, id).await?;
            }
        }
    }
    for (prefix, kind) in [
        ("/api/v1/registration/approve/", "registration"),
        ("/api/v1/registration/reject/", "registration"),
        ("/api/v1/capital-projects/", "project"),
        ("/api/v1/payments/receipts/", "receipt"),
        ("/api/v1/site-admin/house-types/", "house_type"),
    ] {
        if let Some(id) = path.strip_prefix(prefix).and_then(|p| p.split('/').next()) {
            authorization::resource(state, claims, kind, id)
                .await
                .map_err(IntoResponse::into_response)?;
        }
    }
    if let Some(site) = path.strip_prefix("/api/v1/site-admin/bank-account/") {
        check_site_access(claims, site)?;
    }
    for (key, value) in url_pairs(req.uri().query().unwrap_or("")) {
        if matches!(key.as_str(), "unit_id" | "unitId") && !value.is_empty() {
            // Accountants select any flat in their assigned site on this read-only
            // correction route. Other unit queries retain the relationship check.
            if req.method() == axum::http::Method::GET
                && template == "/api/v1/accrual-corrections/debts"
                && claims.role == Role::Accountant
            {
                authorization::site_unit(state, claims, &value)
                    .await
                    .map_err(IntoResponse::into_response)?;
            } else {
                check_unit_access(state, claims, &value).await?;
            }
        }
    }
    *req.uri_mut() = pin_query_site(req.uri(), claims)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn token_round_trip_and_tamper_detection() {
        let t = issue_token(
            "usr-1",
            "a\"b@x.io",
            Role::HomeOwner,
            "site-1",
            Some("d-14"),
        )
        .expect("signed");
        let c = verify_token(&t).expect("valid");
        assert_eq!(c.sub, "usr-1");
        assert!(!c.sid.is_empty());
        let mut parts: Vec<&str> = t.split('.').collect();
        let forged = base64::Engine::encode(
            &base64::engine::general_purpose::URL_SAFE_NO_PAD,
            r#"{"sub":"x","email":"x","role":"SAAS_ADMIN","site_id":"1","iat":0,"exp":9999999999}"#,
        );
        parts[1] = &forged;
        assert!(verify_token(&parts.join(".")).is_err());
    }

    #[test]
    fn passwords_only_verify_against_argon2() {
        let pass = format!("Pass-{}", uuid::Uuid::new_v4());
        let wrong = format!("Wrong-{}", uuid::Uuid::new_v4());
        let h = hash_password(&pass).expect("hashed");
        assert!(verify_password(&pass, &h));
        assert!(!verify_password(&wrong, &h));
        assert!(!verify_password("admin123", "ARGON2_HASH_admin123"));
        assert!(!verify_password("admin123", "admin123"));
        assert_eq!(
            legacy_plaintext("ARGON2_HASH_admin123").as_deref(),
            Some("admin123")
        );
        assert_eq!(legacy_plaintext(&h), None);
    }

    #[test]
    fn webhook_signature() {
        let secret = uuid::Uuid::new_v4().to_string();
        let body = br#"{"amount":"10.00"}"#;
        let sig = sign_webhook_body(&secret, body);
        assert!(verify_webhook_signature_with_secret(
            Some(&secret),
            body,
            Some(&sig)
        ));
        assert!(!verify_webhook_signature_with_secret(
            Some(&secret),
            b"tampered",
            Some(&sig)
        ));
        assert!(!verify_webhook_signature_with_secret(
            Some(&secret),
            body,
            None
        ));
        assert!(!verify_webhook_signature_with_secret(
            None,
            body,
            Some(&sig)
        ));
    }

    fn token_with_lifetime(seconds: i64) -> String {
        let now = Utc::now().timestamp();
        let token = AccessToken {
            sub: "usr-1".to_string(),
            sid: "sid-1".to_string(),
            ver: 1,
            iss: issuer(),
            aud: audience(),
            iat: now,
            exp: now + seconds,
            jti: "jti-1".to_string(),
        };
        encode(
            &Header::new(Algorithm::HS256),
            &token,
            &EncodingKey::from_secret(jwt_secret().expect("test secret")).expect("encoding key"),
        )
        .expect("signed")
    }

    #[test]
    fn access_tokens_live_at_most_the_ttl() {
        assert!(verify_token(&token_with_lifetime(TOKEN_TTL_SECONDS)).is_ok());
        assert!(verify_token(&token_with_lifetime(TOKEN_TTL_SECONDS + 1)).is_err());
        assert!(verify_token(&token_with_lifetime(86_400)).is_err());
    }

    #[test]
    fn an_unsalted_sha256_digest_is_not_a_usable_plaintext_password() {
        assert_eq!(legacy_plaintext(&"a".repeat(64)), None);
        assert_eq!(legacy_plaintext(&"0123456789abcdef".repeat(4)), None);
        // Anything else of that length is an ordinary legacy plaintext.
        assert_eq!(legacy_plaintext(&"g".repeat(64)), Some("g".repeat(64)));
    }

    #[test]
    fn a_password_of_exactly_the_minimum_length_is_accepted() {
        assert!(validate_new_password(&"x".repeat(MIN_PASSWORD_LENGTH)).is_ok());
        assert!(validate_new_password(&"x".repeat(MIN_PASSWORD_LENGTH - 1)).is_err());
        assert!(validate_new_password(&"x".repeat(1025)).is_err());
    }

    #[test]
    fn query_decoding() {
        assert_eq!(decode_component("a%20b+c"), "a b c");
        assert_eq!(decode_component("100%"), "100%");
    }
}

#[cfg(test)]
mod password_policy_tests {
    use super::validate_password_for_account;

    #[test]
    fn rejects_identity_and_common_passwords() {
        assert!(
            validate_password_for_account("ayse.demir@x.com", "ayse.demir@x.com", "A").is_err()
        );
        assert!(
            validate_password_for_account("Ayse Demir Kaya", "a@x.com", "ayse demir kaya").is_err()
        );
        assert!(validate_password_for_account("Password123", "a@x.com", "A").is_err());
        assert!(validate_password_for_account("short", "a@x.com", "A").is_err());
        let strong = format!("Valid-{}", uuid::Uuid::new_v4());
        assert!(validate_password_for_account(&strong, "a@x.com", "A").is_ok());
    }

    #[test]
    fn rejects_turkish_and_ascii_folded_account_names() {
        let cases = [
            (
                "Ece Yıldız",
                &[
                    "Ece Yıldız",
                    "Ece Yildiz",
                    "ece yildiz",
                    "ECE YİLDİZ",
                    "ECE YILDIZ",
                ][..],
            ),
            ("Ece Yildiz", &["Ece Yıldız", "ece yıldız"][..]),
            (
                "Çağrı Şahin",
                &["Çağrı Şahin", "Cagri Sahin", "cagri sahin", "ÇAĞRI ŞAHİN"][..],
            ),
            (
                "Özgür Ünal",
                &["Özgür Ünal", "Ozgur Unal", "ozgur unal", "ÖZGÜR ÜNAL"][..],
            ),
            (
                "İsmail Işık",
                &[
                    "İsmail Işık",
                    "Ismail Isik",
                    "ismail ısık",
                    "İSMAİL IŞIK",
                    "ISMAIL ISIK",
                    "I\u{0307}smail Is\u{0327}ik",
                ][..],
            ),
            (
                "Işık İpekci",
                &["Işık İpekci", "isik ipekci", "İSİK İPEKCİ", "ISIK İPEKCİ"][..],
            ),
        ];
        for (full_name, passwords) in cases {
            for password in passwords {
                let result = validate_password_for_account(password, "a@x.com", full_name);
                assert!(
                    matches!(&result, Err(msg) if msg.contains("adınızla")),
                    "expected refusal for name={full_name:?} password={password:?}, got {result:?}"
                );
            }
        }
        assert!(
            validate_password_for_account("Ece Yildiz 2026!", "a@x.com", "Ece Yıldız").is_ok(),
            "strong password containing folded name with extra entropy must still be allowed"
        );
    }

    #[test]
    fn rejects_turkish_folded_email_local_and_common_passwords() {
        assert!(
            validate_password_for_account("Ece.Yıldız", "ece.yildiz@x.com", "Other").is_err(),
            "folded password matching email local part must be rejected"
        );
        assert!(
            validate_password_for_account("ADMİNİSTRATOR", "a@x.com", "Other").is_err(),
            "common password spelled with Turkish dotted İ must be rejected"
        );
    }
}

#[cfg(test)]
mod throttle_tests {
    use super::*;

    fn keys(client: &str, account: &str) -> Vec<(String, u32)> {
        vec![
            (format!("addr:{client}"), PUBLIC_PER_ADDRESS_LIMIT),
            (
                format!("client-account:{client}:{account}"),
                ACCOUNT_ATTEMPTS_PER_CLIENT,
            ),
            (format!("account:{account}"), ACCOUNT_ATTEMPTS_TOTAL),
        ]
    }

    #[tokio::test]
    async fn one_client_cannot_lock_out_another_clients_account() {
        let state = AppState::new_empty();
        for _ in 0..ACCOUNT_ATTEMPTS_PER_CLIENT {
            assert!(throttle_allows(&state, keys("203.0.113.1", "victim@x.com")).await);
        }
        assert!(!throttle_allows(&state, keys("203.0.113.1", "victim@x.com")).await);
        assert!(throttle_allows(&state, keys("198.51.100.2", "victim@x.com")).await);
    }

    #[tokio::test]
    async fn varying_the_account_does_not_evade_the_address_limit() {
        let state = AppState::new_empty();
        for i in 0..PUBLIC_PER_ADDRESS_LIMIT {
            assert!(throttle_allows(&state, keys("203.0.113.1", &format!("u{i}@x.com"))).await);
        }
        assert!(!throttle_allows(&state, keys("203.0.113.1", "another@x.com")).await);
    }
}
