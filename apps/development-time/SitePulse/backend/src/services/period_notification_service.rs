//! Period and fiscal-year notifications and monthly per-unit statements (NT-1, NT-2, T2, T6).
//!
//! Covers every row of the Period Notifications table and the Fiscal Year
//! Y1-Y6 transitions table in `docs/payments/PERIOD_AND_YEAR_CLOSE_ANALYSIS.md`.

use std::collections::{HashMap, HashSet};

use chrono::{DateTime, Utc};
use rust_decimal::Decimal;

use crate::domain::kvkk::DeliveryChannel;
use crate::models::{
    DebtStatus, DebtorType, DuesPeriodSnapshot, IndependentUnit, Notification, Role, User,
    NOTIFY_SENT,
};
use crate::state::AppStateInner;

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
    YearEndPackReady,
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
    pub const ALL: [Self; 15] = [
        Self::CloseDeadline,
        Self::AutoCloseFailed,
        Self::MonthClosed,
        Self::MonthReclosed,
        Self::FindingRaised,
        Self::ReopenRequested,
        Self::ReopenApproved,
        Self::ReopenRejected,
        Self::YearEndPackReady,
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
            Self::YearEndPackReady => &[Auditor, SiteManager],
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
            Self::YearEndPackReady => "YEAR_END_PACK_READY",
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

struct DedupedNotification<'a> {
    site_id: &'a str,
    unit_id: Option<String>,
    recipient_ref: &'a str,
    recipient_name: &'a str,
    category: &'a str,
    subject: &'a str,
    body: &'a str,
    dedupe_key: String,
    now: DateTime<Utc>,
}

fn push_deduped_notification(inner: &mut AppStateInner, draft: DedupedNotification<'_>) {
    if inner.finance.notifications.iter().any(|n| {
        crate::auth::same_id(&n.site_id, draft.site_id) && n.dedupe_key == draft.dedupe_key
    }) {
        return;
    }
    let next_id = inner
        .finance
        .notifications
        .iter()
        .map(|n| n.id)
        .max()
        .unwrap_or(0)
        + 1;
    let site_id = draft.site_id;
    let unit_id = draft.unit_id;
    let recipient_ref = draft.recipient_ref;
    let recipient_name = draft.recipient_name;
    let category = draft.category;
    let subject = draft.subject;
    let body = draft.body;
    let dedupe_key = draft.dedupe_key;
    let now = draft.now;
    inner.finance.notifications.push(Notification {
        id: next_id,
        site_id: site_id.to_string(),
        unit_id,
        recipient_ref: recipient_ref.to_string(),
        recipient_name: recipient_name.to_string(),
        channel: DeliveryChannel::Push.as_str().to_string(),
        category: category.to_string(),
        subject: subject.to_string(),
        body: body.to_string(),
        status: NOTIFY_SENT.to_string(),
        block_reason: None,
        provider_ref: Some("in-app-push".to_string()),
        dedupe_key,
        created_at: now,
        sent_at: Some(now),
    });
}

fn site_users_by_role(inner: &AppStateInner, site_id: &str, role: Role) -> Vec<User> {
    inner
        .users
        .iter()
        .filter(|u| crate::auth::same_id(&u.site_id, site_id) && u.role == role)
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
) -> (Decimal, bool) {
    let mut total = Decimal::ZERO;
    let mut has_overdue = false;
    for due in inner.dues.iter().filter(|d| {
        crate::auth::same_id(&d.unit_id, unit_id)
            && d.period == period_key
            && d.debtor_type == debtor_type
    }) {
        let outstanding = (due.principal_amount - due.paid_principal).max(Decimal::ZERO)
            + (due.delay_penalty - due.paid_penalty).max(Decimal::ZERO);
        total += outstanding;
        if due.status == DebtStatus::Overdue && outstanding > Decimal::ZERO {
            has_overdue = true;
        }
    }
    (total, has_overdue)
}

/// Dispatches T2 (initial close) or T6 (re-close) notifications:
/// - Auditor (review / re-review)
/// - Closer (confirmation)
/// - Owners and Tenants (NT-2: monthly statement to each debtor, and on T6
///   revised statements only for units whose snapshot figures changed; owner of
///   a rented unit receives only an overdue notice if the tenant's debt is overdue).
pub fn dispatch_period_close_notifications(
    inner: &mut AppStateInner,
    site_id: &str,
    prev_snapshot: Option<&DuesPeriodSnapshot>,
    current_snapshot: &DuesPeriodSnapshot,
    closer_ref: &str,
    now: DateTime<Utc>,
) {
    let is_reclose = current_snapshot.snapshot_version > 1;
    let event = if is_reclose {
        PeriodNotificationEvent::MonthReclosed
    } else {
        PeriodNotificationEvent::MonthClosed
    };
    let period_key = &current_snapshot.period_key;
    let version = current_snapshot.snapshot_version;

    // 1. Auditor(s)
    for auditor in site_users_by_role(inner, site_id, Role::Auditor) {
        let subject = if is_reclose {
            format!(
                "{} dönemini yeniden inceleyin (Revize v{})",
                period_key, version
            )
        } else {
            format!("{} dönemini inceleyin", period_key)
        };
        push_deduped_notification(
            inner,
            DedupedNotification {
                site_id,
                unit_id: None,
                recipient_ref: &auditor.id,
                recipient_name: &auditor.full_name,
                category: event.category(),
                subject: &subject,
                body: &subject,
                dedupe_key: format!(
                    "{}:{}:v{}:auditor:{}",
                    event.category(),
                    period_key,
                    version,
                    auditor.id
                ),
                now,
            },
        );
    }

    // 2. Closer confirmation
    let closer_name = inner
        .users
        .iter()
        .find(|u| u.id == closer_ref || u.email == closer_ref)
        .map(|u| u.full_name.clone())
        .unwrap_or_else(|| closer_ref.to_string());
    push_deduped_notification(
        inner,
        DedupedNotification {
            site_id,
            unit_id: None,
            recipient_ref: closer_ref,
            recipient_name: &closer_name,
            category: event.category(),
            subject: &format!("{} dönemi kapatıldı (v{})", period_key, version),
            body: &format!("{} dönem kapanışı tamamlandı.", period_key),
            dedupe_key: format!(
                "{}:{}:v{}:closer:{}",
                event.category(),
                period_key,
                version,
                closer_ref
            ),
            now,
        },
    );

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
        let (owner_outstanding, _) =
            unit_debt_totals(inner, &unit.id, period_key, DebtorType::Owner);
        let (tenant_outstanding, tenant_overdue) =
            unit_debt_totals(inner, &unit.id, period_key, DebtorType::Tenant);
        let has_tenant = unit.tenant_user_id.is_some();

        if let Some(owner) = unit_user(inner, unit.owner_user_id.as_ref()) {
            if owner_outstanding > Decimal::ZERO || !has_tenant {
                let subject = if is_reclose {
                    format!("{} dönemi revize hesap özeti (v{})", period_key, version)
                } else {
                    format!("{} dönemi aylık hesap özeti", period_key)
                };
                push_deduped_notification(
                    inner,
                    DedupedNotification {
                        site_id,
                        unit_id: Some(unit.id.clone()),
                        recipient_ref: &owner.id,
                        recipient_name: &owner.full_name,
                        category: event.category(),
                        subject: &subject,
                        body: &format!(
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
                        now,
                    },
                );
            } else if tenant_overdue {
                // NT-2: owner of a rented unit gets only a short overdue notice (KMK 22).
                push_deduped_notification(
                    inner,
                    DedupedNotification {
                        site_id,
                        unit_id: Some(unit.id.clone()),
                        recipient_ref: &owner.id,
                        recipient_name: &owner.full_name,
                        category: "KMK22_TENANT_OVERDUE_NOTICE",
                        subject: &format!("{} dönemi kiracı gecikmiş borç bildirimi", period_key),
                        body: &format!(
                            "Daire {} kiracı borcu gecikmededir (KMK 22).",
                            unit.unit_number
                        ),
                        dedupe_key: format!(
                            "KMK22_TENANT_OVERDUE_NOTICE:{}:v{}:owner:{}",
                            period_key, version, unit.id
                        ),
                        now,
                    },
                );
            }
        }

        if let Some(tenant) = unit_user(inner, unit.tenant_user_id.as_ref()) {
            if tenant_outstanding > Decimal::ZERO {
                let subject = if is_reclose {
                    format!("{} dönemi revize kiracı özeti (v{})", period_key, version)
                } else {
                    format!("{} dönemi kiracı aylık hesap özeti", period_key)
                };
                push_deduped_notification(
                    inner,
                    DedupedNotification {
                        site_id,
                        unit_id: Some(unit.id.clone()),
                        recipient_ref: &tenant.id,
                        recipient_name: &tenant.full_name,
                        category: event.category(),
                        subject: &subject,
                        body: &format!(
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
                        now,
                    },
                );
            }
        }
    }
}

/// Payload for role-targeted period or fiscal-year notifications.
pub struct RoleNotificationPayload<'a> {
    pub reference_key: &'a str,
    pub subject: &'a str,
    pub body: &'a str,
    pub actor_override: Option<&'a str>,
    pub now: DateTime<Utc>,
}

/// Dispatches role-targeted notifications for any period or fiscal-year event
/// in the NT-1 tables.
pub fn dispatch_role_notifications(
    inner: &mut AppStateInner,
    site_id: &str,
    event: PeriodNotificationEvent,
    payload: RoleNotificationPayload<'_>,
) {
    let mut notified: HashSet<String> = HashSet::new();
    for target_role in event.expected_roles() {
        let recipients: Vec<(String, String)> = match target_role {
            PeriodNotificationRole::Auditor => site_users_by_role(inner, site_id, Role::Auditor)
                .into_iter()
                .map(|u| (u.id, u.full_name))
                .collect(),
            PeriodNotificationRole::SiteManager
            | PeriodNotificationRole::Accountant
            | PeriodNotificationRole::Closer => {
                site_users_by_role(inner, site_id, Role::SiteManager)
                    .into_iter()
                    .map(|u| (u.id, u.full_name))
                    .collect()
            }
            PeriodNotificationRole::Owner => site_users_by_role(inner, site_id, Role::HomeOwner)
                .into_iter()
                .map(|u| (u.id, u.full_name))
                .collect(),
            PeriodNotificationRole::Tenant => {
                site_users_by_role(inner, site_id, Role::HomeResident)
                    .into_iter()
                    .map(|u| (u.id, u.full_name))
                    .collect()
            }
            PeriodNotificationRole::Requester => payload
                .actor_override
                .map(|actor| vec![(actor.to_string(), actor.to_string())])
                .unwrap_or_default(),
        };
        for (recipient_ref, recipient_name) in recipients {
            if !notified.insert(recipient_ref.clone()) {
                continue;
            }
            push_deduped_notification(
                inner,
                DedupedNotification {
                    site_id,
                    unit_id: None,
                    recipient_ref: &recipient_ref,
                    recipient_name: &recipient_name,
                    category: event.category(),
                    subject: payload.subject,
                    body: payload.body,
                    dedupe_key: format!(
                        "{}:{}:{}",
                        event.category(),
                        payload.reference_key,
                        recipient_ref
                    ),
                    now: payload.now,
                },
            );
        }
    }
}
