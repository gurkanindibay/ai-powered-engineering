//! Period and fiscal-year notifications and monthly per-unit statements (NT-1, NT-2, T2, T6).
//!
//! Covers every row of the Period Notifications table and the Fiscal Year
//! Y1-Y6 transitions table in `docs/payments/PERIOD_AND_YEAR_CLOSE_ANALYSIS.md`.
//!
//! All deliveries are routed through [`NotificationService::deliver`] so they
//! respect KVKK consent/opt-out rules and persist to PostgreSQL as well as the
//! in-memory cache.

use std::collections::{HashMap, HashSet};

use rust_decimal::Decimal;

use crate::domain::kvkk::DeliveryChannel;
use crate::models::{DebtStatus, DebtorType, DuesPeriodSnapshot, IndependentUnit, Role, User};
use crate::services::management_term_service::role_holders;
use crate::services::notification_service::{Message, NotificationService, Recipient};
use crate::state::{AppState, AppStateInner};

/// Complete list of period and fiscal-year notification events (NT-1).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum PeriodNotificationEvent {
    CloseDeadline,
    AutoCloseFailed,
    MonthClosed,
    MonthReclosed,
    FindingRaised,
    ReopenRequested,
    ReopenApproved,
    ReopenRejected,
    YearClosingStarted,
    YearClosed,
    YearAudited,
    YearLocked,
    YearReopened,
    YearAssemblyRejected,
}

/// Target roles listed in the NT-1 notification tables.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum PeriodNotificationRole {
    Closer,
    SiteManager,
    Auditor,
    Accountant,
    Requester,
    Owner,
    Tenant,
}

impl PeriodNotificationEvent {
    pub const ALL: [Self; 14] = [
        Self::CloseDeadline,
        Self::AutoCloseFailed,
        Self::MonthClosed,
        Self::MonthReclosed,
        Self::FindingRaised,
        Self::ReopenRequested,
        Self::ReopenApproved,
        Self::ReopenRejected,
        Self::YearClosingStarted,
        Self::YearClosed,
        Self::YearAudited,
        Self::YearLocked,
        Self::YearReopened,
        Self::YearAssemblyRejected,
    ];

    /// Exact roles notified for each row of both tables (NT-1).
    pub const fn expected_roles(self) -> &'static [PeriodNotificationRole] {
        use PeriodNotificationRole::*;
        match self {
            Self::CloseDeadline => &[Closer],
            Self::AutoCloseFailed => &[Closer, SiteManager],
            Self::MonthClosed => &[Auditor, Closer, Owner, Tenant],
            Self::MonthReclosed => &[Auditor, Closer, Owner, Tenant],
            Self::FindingRaised => &[Closer, SiteManager],
            Self::ReopenRequested => &[Auditor, SiteManager],
            Self::ReopenApproved => &[Requester, Closer],
            Self::ReopenRejected => &[Requester],
            Self::YearClosingStarted => &[Accountant, SiteManager],
            Self::YearClosed => &[Auditor, SiteManager],
            Self::YearAudited => &[SiteManager, Accountant],
            Self::YearLocked => &[Owner, Accountant, Auditor, SiteManager],
            Self::YearReopened => &[Auditor, Accountant],
            Self::YearAssemblyRejected => &[SiteManager, Accountant, Auditor],
        }
    }

    pub const fn category(self) -> &'static str {
        match self {
            Self::CloseDeadline => "PERIOD_CLOSE_DEADLINE",
            Self::AutoCloseFailed => "PERIOD_AUTO_CLOSE_FAILED",
            Self::MonthClosed => "PERIOD_CLOSED_STATEMENT",
            Self::MonthReclosed => "PERIOD_RECLOSED_REVISED_STATEMENT",
            Self::FindingRaised => "PERIOD_FINDING_RAISED",
            Self::ReopenRequested => "PERIOD_REOPEN_REQUESTED",
            Self::ReopenApproved => "PERIOD_REOPEN_APPROVED",
            Self::ReopenRejected => "PERIOD_REOPEN_REJECTED",
            Self::YearClosingStarted => "FISCAL_YEAR_CLOSING_STARTED",
            Self::YearClosed => "FISCAL_YEAR_CLOSED",
            Self::YearAudited => "FISCAL_YEAR_AUDITED",
            Self::YearLocked => "FISCAL_YEAR_LOCKED",
            Self::YearReopened => "FISCAL_YEAR_REOPENED",
            Self::YearAssemblyRejected => "FISCAL_YEAR_ASSEMBLY_REJECTED",
        }
    }
}

/// Returns unit IDs whose snapshot figures (`accrued`, `collected`, or
/// `outstanding`) changed between `prev` and `current` (T6).
/// When `prev` is `None` (T2 initial close), returns every unit in `current`.
pub fn changed_unit_ids(
    prev: Option<&DuesPeriodSnapshot>,
    current: &DuesPeriodSnapshot,
) -> Vec<String> {
    let Some(prev) = prev else {
        return current.per_unit.iter().map(|u| u.unit_id.clone()).collect();
    };
    let prev_map: HashMap<&str, (Decimal, Decimal, Decimal)> = prev
        .per_unit
        .iter()
        .map(|u| (u.unit_id.as_str(), (u.accrued, u.collected, u.outstanding)))
        .collect();
    let curr_map: HashMap<&str, (Decimal, Decimal, Decimal)> = current
        .per_unit
        .iter()
        .map(|u| (u.unit_id.as_str(), (u.accrued, u.collected, u.outstanding)))
        .collect();
    let mut changed = HashSet::new();
    for (unit_id, figures) in &curr_map {
        if prev_map.get(unit_id) != Some(figures) {
            changed.insert((*unit_id).to_string());
        }
    }
    for unit_id in prev_map.keys() {
        if !curr_map.contains_key(unit_id) {
            changed.insert((*unit_id).to_string());
        }
    }
    let mut out: Vec<String> = changed.into_iter().collect();
    out.sort();
    out
}

fn user_to_recipient(user: &User) -> Recipient {
    Recipient {
        reference: user.id.clone(),
        name: user.full_name.clone(),
        email: Some(user.email.clone()),
        phone: Some(user.phone.clone()).filter(|p| !p.is_empty()),
        has_app: true,
    }
}

fn find_user<'a>(inner: &'a AppStateInner, site_id: &str, user_ref: &str) -> Option<&'a User> {
    inner.users.iter().find(|u| {
        crate::auth::same_id(&u.site_id, site_id) && (u.id == user_ref || u.email == user_ref)
    })
}

fn site_users_by_role(inner: &AppStateInner, site_id: &str, role: Role) -> Vec<User> {
    inner
        .users
        .iter()
        .filter(|u| crate::services::profile_service::holds_site_role(inner, u, site_id, role))
        .cloned()
        .collect()
}

fn unit_user(inner: &AppStateInner, user_id: Option<&String>) -> Option<User> {
    let uid = user_id?;
    inner.users.iter().find(|u| &u.id == uid).cloned()
}

fn unit_debt_totals(
    inner: &AppStateInner,
    unit_id: &str,
    period_key: &str,
    debtor_type: DebtorType,
) -> (Decimal, bool, bool) {
    let mut total = Decimal::ZERO;
    let mut has_overdue = false;
    let mut has_dues = false;
    for due in inner.dues.iter().filter(|d| {
        crate::auth::same_id(&d.unit_id, unit_id)
            && d.period == period_key
            && d.debtor_type == debtor_type
    }) {
        has_dues = true;
        let outstanding = (due.principal_amount - due.paid_principal).max(Decimal::ZERO)
            + (due.delay_penalty - due.paid_penalty).max(Decimal::ZERO);
        total += outstanding;
        if due.status == DebtStatus::Overdue && outstanding > Decimal::ZERO {
            has_overdue = true;
        }
    }
    (total, has_overdue, has_dues)
}

/// Plans T2 (initial close) or T6 (re-close) notifications without holding
/// any lock during delivery:
/// - Auditor (review / re-review)
/// - Closer confirmation (only when `closer_ref` resolves to a real user; skipped for system auto-close)
/// - Owners and Tenants (NT-2: monthly statement to each debtor, and on T6
///   revised statements only for units whose snapshot figures changed; owner of
///   a rented unit receives only an overdue notice if the tenant's debt is overdue).
pub fn prepare_period_close_notifications(
    inner: &AppStateInner,
    site_id: &str,
    prev_snapshot: Option<&DuesPeriodSnapshot>,
    current_snapshot: &DuesPeriodSnapshot,
    closer_ref: &str,
    today: chrono::NaiveDate,
) -> Vec<(Recipient, Message)> {
    let mut out = Vec::new();
    let is_reclose = current_snapshot.snapshot_version > 1;
    let event = if is_reclose {
        PeriodNotificationEvent::MonthReclosed
    } else {
        PeriodNotificationEvent::MonthClosed
    };
    let period_key = &current_snapshot.period_key;
    let version = current_snapshot.snapshot_version;

    // 1. Auditor(s)
    for auditor in role_holders(inner, site_id, Role::Auditor, today) {
        let subject = if is_reclose {
            format!(
                "{} dönemi yeniden kapatıldı (v{}) — yeniden inceleme gerekli",
                period_key, version
            )
        } else {
            format!("{} dönemini inceleyin", period_key)
        };
        out.push((
            user_to_recipient(auditor),
            Message {
                site_id: site_id.to_string(),
                unit_id: None,
                channel: DeliveryChannel::Push,
                category: event.category(),
                subject: subject.clone(),
                body: subject,
                dedupe_key: format!(
                    "{}:{}:v{}:auditor:{}",
                    event.category(),
                    period_key,
                    version,
                    auditor.id
                ),
                mandatory: true,
            },
        ));
    }

    // 2. Closer confirmation (only for real user actors, not system auto-close)
    if let Some(closer) = find_user(inner, site_id, closer_ref) {
        out.push((
            user_to_recipient(closer),
            Message {
                site_id: site_id.to_string(),
                unit_id: None,
                channel: DeliveryChannel::Push,
                category: event.category(),
                subject: format!("{} dönemi kapatıldı (v{})", period_key, version),
                body: format!("{} dönem kapanışı tamamlandı.", period_key),
                dedupe_key: format!(
                    "{}:{}:v{}:closer:{}",
                    event.category(),
                    period_key,
                    version,
                    closer.id
                ),
                mandatory: true,
            },
        ));
    }

    // 3. Monthly per-unit statements (NT-2, T2, T6)
    let target_units = changed_unit_ids(prev_snapshot, current_snapshot);
    let units: Vec<IndependentUnit> = inner
        .units
        .iter()
        .filter(|u| {
            crate::auth::same_id(&u.site_id, site_id)
                && target_units
                    .iter()
                    .any(|id| crate::auth::same_id(id, &u.id))
        })
        .cloned()
        .collect();

    for unit in units {
        let (owner_outstanding, _, owner_has_dues) =
            unit_debt_totals(inner, &unit.id, period_key, DebtorType::Owner);
        let (tenant_outstanding, tenant_overdue, tenant_has_dues) =
            unit_debt_totals(inner, &unit.id, period_key, DebtorType::Tenant);

        if let Some(owner) = unit_user(inner, unit.owner_user_id.as_ref()) {
            if owner_outstanding > Decimal::ZERO || (is_reclose && owner_has_dues) {
                let subject = if is_reclose {
                    format!("{} dönemi revize hesap özeti (v{})", period_key, version)
                } else {
                    format!("{} dönemi aylık hesap özeti", period_key)
                };
                out.push((
                    user_to_recipient(&owner),
                    Message {
                        site_id: site_id.to_string(),
                        unit_id: Some(unit.id.clone()),
                        channel: DeliveryChannel::Push,
                        category: event.category(),
                        subject,
                        body: format!(
                            "Daire {} için açık bakiye: ₺{:.2}",
                            unit.unit_number, owner_outstanding
                        ),
                        dedupe_key: format!(
                            "{}:{}:v{}:owner:{}",
                            event.category(),
                            period_key,
                            version,
                            unit.id
                        ),
                        mandatory: false,
                    },
                ));
            } else if tenant_overdue {
                // NT-2: owner of a rented unit gets only a short overdue notice (KMK 22).
                out.push((
                    user_to_recipient(&owner),
                    Message {
                        site_id: site_id.to_string(),
                        unit_id: Some(unit.id.clone()),
                        channel: DeliveryChannel::Push,
                        category: "KMK22_TENANT_OVERDUE_NOTICE",
                        subject: format!("{} dönemi kiracı gecikmiş borç bildirimi", period_key),
                        body: format!(
                            "Daire {} kiracı borcu gecikmededir (KMK 22).",
                            unit.unit_number
                        ),
                        dedupe_key: format!(
                            "KMK22_TENANT_OVERDUE_NOTICE:{}:v{}:owner:{}",
                            period_key, version, unit.id
                        ),
                        mandatory: false,
                    },
                ));
            }
        }

        if let Some(tenant) = unit_user(inner, unit.tenant_user_id.as_ref()) {
            if tenant_outstanding > Decimal::ZERO || (is_reclose && tenant_has_dues) {
                let subject = if is_reclose {
                    format!("{} dönemi revize kiracı özeti (v{})", period_key, version)
                } else {
                    format!("{} dönemi kiracı aylık hesap özeti", period_key)
                };
                out.push((
                    user_to_recipient(&tenant),
                    Message {
                        site_id: site_id.to_string(),
                        unit_id: Some(unit.id.clone()),
                        channel: DeliveryChannel::Push,
                        category: event.category(),
                        subject,
                        body: format!(
                            "Daire {} için kiracı açık bakiye: ₺{:.2}",
                            unit.unit_number, tenant_outstanding
                        ),
                        dedupe_key: format!(
                            "{}:{}:v{}:tenant:{}",
                            event.category(),
                            period_key,
                            version,
                            unit.id
                        ),
                        mandatory: false,
                    },
                ));
            }
        }
    }

    out
}

/// Payload for role-targeted period or fiscal-year notifications.
pub struct RoleNotificationPayload<'a> {
    pub reference_key: &'a str,
    pub subject: &'a str,
    pub body: &'a str,
    pub requester_ref: Option<&'a str>,
    pub closer_ref: Option<&'a str>,
    /// The site's local date: managers and auditors are those in office on it.
    pub today: chrono::NaiveDate,
}

/// Plans role-targeted notifications for any period or fiscal-year event in the
/// NT-1 tables.
///
/// `Closer` resolves to `closer_ref` when a specific actor is known; otherwise
/// it targets the site's assigned accountant(s) (CL-3), or the site manager(s)
/// when no accountant is assigned. `Accountant` targets assigned accountants and
/// falls back to the site manager(s) when no accountant is assigned.
/// `ReopenRequested` excludes `requester_ref` so only the Auditor or the other
/// manager receives the alert.
pub fn prepare_role_notifications(
    inner: &AppStateInner,
    site_id: &str,
    event: PeriodNotificationEvent,
    payload: RoleNotificationPayload<'_>,
) -> Vec<(Recipient, Message)> {
    let mut out = Vec::new();
    let mut notified: HashSet<String> = HashSet::new();
    let exclude_requester = event == PeriodNotificationEvent::ReopenRequested;

    for target_role in event.expected_roles() {
        let recipients: Vec<Recipient> = match target_role {
            PeriodNotificationRole::Auditor => {
                role_holders(inner, site_id, Role::Auditor, payload.today)
                    .into_iter()
                    .map(user_to_recipient)
                    .collect()
            }
            PeriodNotificationRole::Closer => {
                if let Some(user) = payload
                    .closer_ref
                    .and_then(|c| find_user(inner, site_id, c))
                {
                    vec![user_to_recipient(user)]
                } else {
                    let accountants = site_users_by_role(inner, site_id, Role::Accountant);
                    if accountants.is_empty() {
                        role_holders(inner, site_id, Role::SiteManager, payload.today)
                            .into_iter()
                            .map(user_to_recipient)
                            .collect()
                    } else {
                        accountants.iter().map(user_to_recipient).collect()
                    }
                }
            }
            PeriodNotificationRole::SiteManager => {
                role_holders(inner, site_id, Role::SiteManager, payload.today)
                    .into_iter()
                    .map(user_to_recipient)
                    .collect()
            }
            PeriodNotificationRole::Accountant => {
                let accountants = site_users_by_role(inner, site_id, Role::Accountant);
                if accountants.is_empty() {
                    role_holders(inner, site_id, Role::SiteManager, payload.today)
                        .into_iter()
                        .map(user_to_recipient)
                        .collect()
                } else {
                    accountants.iter().map(user_to_recipient).collect()
                }
            }
            PeriodNotificationRole::Owner => site_users_by_role(inner, site_id, Role::HomeOwner)
                .into_iter()
                .map(|u| user_to_recipient(&u))
                .collect(),
            PeriodNotificationRole::Tenant => {
                site_users_by_role(inner, site_id, Role::HomeResident)
                    .into_iter()
                    .map(|u| user_to_recipient(&u))
                    .collect()
            }
            PeriodNotificationRole::Requester => payload
                .requester_ref
                .map(|actor| {
                    find_user(inner, site_id, actor)
                        .map(user_to_recipient)
                        .unwrap_or_else(|| Recipient {
                            reference: actor.to_string(),
                            name: actor.to_string(),
                            email: None,
                            phone: None,
                            has_app: true,
                        })
                })
                .into_iter()
                .collect(),
        };

        for recipient in recipients {
            if exclude_requester
                && payload
                    .requester_ref
                    .is_some_and(|req| req == recipient.reference)
            {
                continue;
            }
            if !notified.insert(recipient.reference.clone()) {
                continue;
            }
            let dedupe_key = format!(
                "{}:{}:{}",
                event.category(),
                payload.reference_key,
                recipient.reference
            );
            out.push((
                recipient,
                Message {
                    site_id: site_id.to_string(),
                    unit_id: None,
                    channel: DeliveryChannel::Push,
                    category: event.category(),
                    subject: payload.subject.to_string(),
                    body: payload.body.to_string(),
                    dedupe_key,
                    mandatory: true,
                },
            ));
        }
    }
    out
}

/// Delivers prepared notifications through [`NotificationService::deliver`]
/// so they are persisted to PostgreSQL (when configured) and checked against
/// KVKK consent rules.
pub async fn deliver_prepared_notifications(state: &AppState, items: Vec<(Recipient, Message)>) {
    if items.is_empty() {
        return;
    }
    let service = NotificationService::new(state);
    for (recipient, message) in items {
        let dedupe_key = message.dedupe_key.clone();
        if let Err(error) = service.deliver(message, &recipient).await {
            tracing::warn!(
                dedupe_key = %dedupe_key,
                recipient = %recipient.reference,
                error = %error,
                "Period notification delivery failed"
            );
        }
    }
}
