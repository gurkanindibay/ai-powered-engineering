use chrono::{DateTime, TimeZone, Utc};
use std::sync::Arc;

use sitepulse_backend::{
    auth,
    domain::clock::Clock,
    models::{AuthProvider, Role, User},
    security,
    state::AppState,
};

/// A clock stopped at one instant, for tests whose data names fixed months.
#[derive(Debug)]
pub struct FixedClock(pub DateTime<Utc>);

impl Clock for FixedClock {
    fn now(&self) -> DateTime<Utc> {
        self.0
    }
}

/// The process clock replaced by one stopped at noon UTC on the given date.
pub fn clock_at(year: i32, month: u32, day: u32) -> Arc<dyn Clock> {
    let instant = Utc.with_ymd_and_hms(year, month, day, 12, 0, 0);
    Arc::new(FixedClock(instant.single().expect("valid fixture date")))
}

/// Real sessions for HTTP tests. Credentials without a stored session are invalid.
pub async fn token(
    state: &AppState,
    id: &str,
    role: Role,
    site: &str,
    unit: Option<&str>,
) -> String {
    let mut inner = state.inner.write().await;
    let user = if let Some(user) = inner.users.iter_mut().find(|u| u.id == id) {
        user.role = role;
        user.site_id = if role == Role::SaasAdmin {
            String::new()
        } else {
            site.to_string()
        };
        user.must_change_password = false;
        user.clone()
    } else {
        let user = User {
            id: id.to_string(),
            site_id: if role == Role::SaasAdmin {
                String::new()
            } else {
                site.to_string()
            },
            full_name: "Security test user".to_string(),
            email: format!("{}@test.example", id),
            phone: String::new(),
            password_hash: None,
            role,
            must_change_password: false,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: chrono::Utc::now(),
            person_id: None,
        };
        inner.users.push(user.clone());
        user
    };
    if let Some(id) = unit {
        if let Some(u) = inner.units.iter_mut().find(|u| auth::same_id(&u.id, id)) {
            u.owner_user_id = Some(user.id.clone());
        }
    }
    drop(inner);
    security::create(state, &user, unit)
        .await
        .expect("session stored")
        .access_token
}

/// Today in the site's time zone, the date every service works with. The runner's UTC
/// calendar date is a day behind it between 21:00 and 24:00 UTC, so a date a test calls
/// "today" would already be overdue and would accrue an unexpected delay penalty.
pub fn site_today() -> chrono::NaiveDate {
    sitepulse_backend::scheduler::site_local_date(
        &sitepulse_backend::models::default_site_timezone(),
        chrono::Utc::now(),
    )
}

/// Stored enum codes that must never reach a Turkish reader.
const RAW_CODES: &[&str] = &[
    "OWNER",
    "TENANT",
    "OPERATIONAL_DUES",
    "CAPITAL_DUES",
    "PENDING",
    "PAID",
    "PARTIALLY_PAID",
    "OVERDUE",
    "CANCELLED",
    "APPROVED",
    "REJECTED",
    "DRAFT",
    "SITE_MANAGER",
    "HOME_OWNER",
    "HOME_RESIDENT",
    "BANK_TRANSFER",
    "CREDIT_CARD",
    "CASH",
    "COLLECTION",
    "REVERSAL",
    "PAYOUT",
];

/// What is wrong with a Turkish message or document line: a raw enum code, or an
/// amount written with a decimal point (`1400.00`) instead of a comma.
/// A day and month without a year (`10.10`) or a dotted time (`14.30`) is read
/// as a decimal point too; write those with a year or a colon.
pub fn turkish_defects(text: &str) -> Vec<String> {
    let mut found: Vec<String> = text
        .split(|c: char| !(c.is_ascii_alphanumeric() || c == '_'))
        .filter(|word| RAW_CODES.contains(word))
        .map(|word| format!("raw code {word} in {text:?}"))
        .collect();
    // A dot between digits followed by exactly one or two digits is a decimal
    // point; `1.500` groups thousands and `10.10.2026` is a date.
    let dotted = text
        .split(|c: char| !(c.is_ascii_digit() || c == '.'))
        .any(|token| {
            let parts: Vec<&str> = token.trim_matches('.').split('.').collect();
            parts.len() == 2 && !parts[0].is_empty() && (1..=2).contains(&parts[1].len())
        });
    if dotted {
        found.push(format!("decimal point in {text:?}"));
    }
    found
}
