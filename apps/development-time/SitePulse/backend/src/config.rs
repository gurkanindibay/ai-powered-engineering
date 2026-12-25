//! Runtime environment mode detection and fixture-seeding configuration.
//!
//! Separated from [`crate::state`] so infrastructure modules such as `db` and
//! `auth` can inspect runtime mode without depending on `AppState`.

/// Parses a declared `APP_ENV` / `ENVIRONMENT` value: `Some(Some(true))`
/// production, `Some(Some(false))` development, `Some(None)` unrecognised,
/// `None` not declared.
pub fn parse_production_mode(raw: Option<&str>) -> Option<Option<bool>> {
    match raw.map(str::to_ascii_lowercase).as_deref() {
        Some("production" | "prod" | "live") => Some(Some(true)),
        Some("development" | "dev" | "local" | "test") => Some(Some(false)),
        Some(_) => Some(None),
        None => None,
    }
}

/// Declared runtime mode from process env.
fn declared_production_mode() -> Option<Option<bool>> {
    let raw = std::env::var("APP_ENV")
        .or_else(|_| std::env::var("ENVIRONMENT"))
        .ok();
    parse_production_mode(raw.as_deref())
}

/// Whether the background dues accrual and daily collections jobs do their work
/// (#1864): on in production, off elsewhere, and `SITEPULSE_AUTO_SCHEDULER`
/// (`true`/`false`) overrides either. An E2E backend drives the same jobs from
/// its test clock, so they are always on there.
pub fn auto_scheduler_enabled_from(e2e: bool, setting: Option<&str>, production: bool) -> bool {
    if e2e {
        return true;
    }
    match setting.map(str::trim) {
        Some(value) if value.eq_ignore_ascii_case("true") => true,
        Some(value) if value.eq_ignore_ascii_case("false") => false,
        _ => production,
    }
}

/// [`auto_scheduler_enabled_from`] read from the environment.
pub fn auto_scheduler_enabled() -> bool {
    auto_scheduler_enabled_from(
        std::env::var("SITEPULSE_E2E").is_ok_and(|v| v == "true"),
        std::env::var("SITEPULSE_AUTO_SCHEDULER").ok().as_deref(),
        is_production(),
    )
}

/// Fails closed: production unless development was explicitly requested.
/// Test binaries that run against seeded fixtures count as development
/// when no mode is declared.
pub fn is_production_from(raw: Option<&str>, is_test_ctx: bool) -> bool {
    match parse_production_mode(raw) {
        Some(Some(production)) => production,
        Some(None) => true,
        None => !is_test_ctx,
    }
}

/// Fails closed: production unless development was explicitly requested.
/// Test binaries that run against seeded fixtures count as development
/// when no mode is declared.
pub fn is_production() -> bool {
    let raw = std::env::var("APP_ENV")
        .or_else(|_| std::env::var("ENVIRONMENT"))
        .ok();
    is_production_from(
        raw.as_deref(),
        cfg!(test) || is_running_fixture_test_binary(),
    )
}

/// Validates a declared runtime mode without reading process env.
///
/// # Errors
/// Returns a message when `raw` is `None` (outside tests) or unknown.
pub fn validate_mode_from(raw: Option<&str>, is_test_ctx: bool) -> Result<(), String> {
    match parse_production_mode(raw) {
        Some(None) => Err("APP_ENV must be 'development' or 'production'".to_string()),
        None if !is_test_ctx => {
            Err("APP_ENV is not set; set it to 'development' or 'production'".to_string())
        }
        _ => Ok(()),
    }
}

/// Validates that the runtime mode is declared with a recognised value.
///
/// # Errors
/// Returns a message when `APP_ENV`/`ENVIRONMENT` is unset (outside tests) or unknown.
pub fn validate_mode() -> Result<(), String> {
    match declared_production_mode() {
        Some(None) => Err("APP_ENV must be 'development' or 'production'".to_string()),
        None if !cfg!(test) => {
            Err("APP_ENV is not set; set it to 'development' or 'production'".to_string())
        }
        _ => Ok(()),
    }
}

/// Determines whether test fixtures should be seeded into memory.
pub fn should_seed_test_fixtures() -> bool {
    // Strict guard: NEVER seed test fixtures in production under any circumstances
    if is_production() {
        return false;
    }
    // 1. Explicit environment variable
    if let Ok(val) = std::env::var("SITEPULSE_SEED_TEST_DATA") {
        return val == "true" || val == "1";
    }
    // 2. Active test runner detection (cargo test)
    is_running_fixture_test_binary() || cfg!(test)
}

/// Whether the current executable is a test binary that runs against the seeded fixtures.
pub fn is_running_fixture_test_binary() -> bool {
    // `cargo test` sets this for every test binary, whatever its name. The server
    // refuses to start without a declared mode (`validate_mode`), so this can only
    // relax behaviour inside tests.
    std::env::var_os("CARGO_MANIFEST_DIR").is_some()
        || std::env::current_exe()
            .ok()
            .and_then(|exe| exe.file_name().map(|n| n.to_string_lossy().into_owned()))
            .is_some_and(|name| is_fixture_test_binary(&name))
}

/// Whether a test binary file name belongs to a suite that runs against the seeded fixtures.
///
/// Matched on the file name, not the directory: Cargo names test binaries
/// `<target>-<hash>` both in the classic `target/debug/deps/` layout and in the
/// build-dir layout of Cargo 1.100+ (`target/debug/build/<pkg>/<hash>/out/`).
/// The server binary (`sitepulse-backend`, with a hyphen) never matches.
pub fn is_fixture_test_binary(file_name: &str) -> bool {
    file_name.starts_with("integration_tests-")
        || file_name.starts_with("sitepulse_backend-")
        || file_name.ends_with("test")
}

#[cfg(test)]
mod auto_scheduler_tests {
    use super::auto_scheduler_enabled_from;

    #[test]
    fn production_runs_the_jobs_unless_switched_off() {
        assert!(auto_scheduler_enabled_from(false, None, true));
        assert!(!auto_scheduler_enabled_from(false, Some("false"), true));
        assert!(!auto_scheduler_enabled_from(false, None, false));
        assert!(auto_scheduler_enabled_from(false, Some("true"), false));
        assert!(auto_scheduler_enabled_from(true, Some("false"), false));
    }
}
