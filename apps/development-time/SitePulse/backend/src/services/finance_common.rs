//! Shared pieces of the SPEC-009 services: the typed error, the caller, and
//! tenant-scoped lookups over the in-memory state.

use chrono::{Datelike, NaiveDate, Utc};
use rust_decimal::Decimal;

use crate::db::unit_repository::InventoryUnit;
use crate::domain::billing_period::BillingPeriod;
use crate::models::{DuesLiability, DuesPeriodStatus, IndependentUnit, Role, User};
use crate::services::dues_ledger::{self, DEBTOR_OWNER, DEBTOR_TENANT};
use crate::state::AppStateInner;

pub use crate::domain::finance_error::{conflict, invalid, not_found, FinanceError, FinanceResult};

/// Rejects accrual in a frozen month or before a later frozen month.
pub fn ensure_open_for_accrual(
    inner: &AppStateInner,
    site_id: &str,
    period: BillingPeriod,
) -> FinanceResult<()> {
    let mut matching_closed = false;
    let mut later_closed = false;
    for existing in &inner.dues_periods {
        if !crate::auth::same_id(&existing.site_id, site_id)
            || !matches!(
                existing.status,
                DuesPeriodStatus::Closed | DuesPeriodStatus::Locked
            )
        {
            continue;
        }
        let Some(closed_period) = BillingPeriod::parse(&existing.period_name).ok() else {
            continue;
        };
        matching_closed |= closed_period == period;
        later_closed |= closed_period > period;
    }
    if matching_closed || later_closed {
        let reason = if matching_closed {
            format!("Billing period {} is closed", period.key())
        } else {
            format!(
                "An earlier billing period {} cannot be accrued after a later period is closed",
                period.key()
            )
        };
        return Err(conflict(format!(
            "RC-3 (CL-1): {reason}; add the missing liability as a supplementary charge in the open period."
        )));
    }
    Ok(())
}

fn period_is_closed_or_locked(
    inner: &AppStateInner,
    site_id: &str,
    period: crate::domain::billing_period::BillingPeriod,
) -> bool {
    inner.dues_periods.iter().any(|existing| {
        crate::auth::same_id(&existing.site_id, site_id)
            && crate::domain::billing_period::BillingPeriod::parse(&existing.period_name).ok()
                == Some(period)
            && matches!(
                existing.status,
                crate::models::DuesPeriodStatus::Closed | crate::models::DuesPeriodStatus::Locked
            )
    })
}

/// Refuses in-place editing or cancelling of a closed-month debt (RC-4, CL-1)
/// and offers the four-eyes correction request alternative (CR-1, CR-2).
/// Note: no in-place due edit/cancel endpoint exists yet; this guard will be
/// enforced when such an endpoint lands.
pub fn reject_closed_month_debt_edit(
    inner: &AppStateInner,
    site_id: &str,
    due_id: &str,
) -> FinanceResult<()> {
    let due = inner
        .dues
        .iter()
        .find(|d| crate::auth::same_id(&d.id, due_id))
        .ok_or_else(|| not_found(format!("Dues liability {} was not found", due_id)))?;
    let period = crate::domain::billing_period::BillingPeriod::parse(&due.period)
        .map_err(|_| invalid(format!("Invalid billing period '{}'", due.period)))?;
    if period_is_closed_or_locked(inner, site_id, period) {
        return Err(conflict(
            crate::domain::period_refusal::PeriodRefusalCode::Rc4.format_conflict(format!(
                "Debt {} belongs to closed billing period {}. Open a correction request; once approved, an adjustment posts to the open month. Alternative: correction_request (CR-1, CR-2) for due_id {}.",
                due_id, due.period, due_id
            )),
        ));
    }
    Ok(())
}

/// Refuses a move-out or sale dated in a closed month (RC-5, CL-1, RT-1) and
/// offers a prefilled responsibility transfer (CR-3).
pub fn reject_closed_month_occupancy_or_sale(
    inner: &AppStateInner,
    site_id: &str,
    effective_date: NaiveDate,
    unit_id: &str,
) -> FinanceResult<()> {
    let period = crate::domain::billing_period::BillingPeriod::of_date(effective_date);
    if period_is_closed_or_locked(inner, site_id, period) {
        return Err(conflict(
            crate::domain::period_refusal::PeriodRefusalCode::Rc5.format_conflict(format!(
                "Effective date {} falls in closed billing period {}. Use a responsibility transfer for unit {}. Alternative: responsibility_transfer (CR-3) for unit_id {}, effective_date {}.",
                effective_date, period.key(), unit_id, unit_id, effective_date
            )),
        ));
    }
    Ok(())
}

/// Refuses unit deletion or merge while open debts exist in any month that is
/// not LOCKED (EC-16).
/// Note: no unit delete/merge endpoint exists yet; this guard will be enforced
/// when such an endpoint lands.
pub fn guard_unit_delete_or_merge(
    inner: &AppStateInner,
    site_id: &str,
    unit_id: &str,
) -> FinanceResult<()> {
    let blocking_due = inner.dues.iter().find(|due| {
        if !crate::auth::same_id(&due.unit_id, unit_id) {
            return false;
        }
        if matches!(
            due.status,
            crate::models::DebtStatus::Paid | crate::models::DebtStatus::Cancelled
        ) || (dues_ledger::outstanding_principal(due) + dues_ledger::outstanding_penalty(due))
            <= Decimal::ZERO
        {
            return false;
        }
        let Ok(due_period) = crate::domain::billing_period::BillingPeriod::parse(&due.period)
        else {
            return true;
        };
        let is_locked = inner.dues_periods.iter().any(|p| {
            crate::auth::same_id(&p.site_id, site_id)
                && crate::domain::billing_period::BillingPeriod::parse(&p.period_name).ok()
                    == Some(due_period)
                && p.status == crate::models::DuesPeriodStatus::Locked
        });
        !is_locked
    });
    if let Some(due) = blocking_due {
        return Err(conflict(
            sitepulse_domain::domain::period_refusal::ec_16_unit_delete_or_merge(
                unit_id,
                &due.id,
                &due.period,
            ),
        ));
    }
    Ok(())
}

/// Returns the first date in an open period that can book an event dated in a
/// closed period. An open date is preserved; a closed month moves to the day
/// after its final day, repeating across consecutive closed periods.
pub fn open_period_booking_date(
    inner: &AppStateInner,
    site_id: &str,
    date: NaiveDate,
) -> NaiveDate {
    let mut booking_date = date;
    for _ in 0..=inner.dues_periods.len() {
        let closed_end = inner.dues_periods.iter().find_map(|period| {
            if !crate::auth::same_id(&period.site_id, site_id)
                || !matches!(
                    period.status,
                    crate::models::DuesPeriodStatus::Closed
                        | crate::models::DuesPeriodStatus::Locked
                )
            {
                return None;
            }
            let billing_period =
                crate::domain::billing_period::BillingPeriod::parse(&period.period_name).ok()?;
            (booking_date >= billing_period.first_day()
                && booking_date <= billing_period.last_day())
            .then_some(billing_period.last_day())
        });
        let Some(closed_end) = closed_end else {
            break;
        };
        let Some(next_date) = closed_end.succ_opt() else {
            break;
        };
        booking_date = next_date;
    }
    booking_date
}

/// Uses an open-period booking date for a payment whose bank value date falls
/// in a closed or locked month. Open-month value dates remain the payment date.
pub fn payment_arrival_date(
    inner: &AppStateInner,
    site_id: &str,
    value_date: NaiveDate,
) -> NaiveDate {
    if open_period_booking_date(inner, site_id, value_date) == value_date {
        value_date
    } else {
        let arrival_date = site_today(inner, site_id);
        open_period_booking_date(inner, site_id, arrival_date)
    }
}

/// Represents a site-local calendar date as a UTC instant at local noon.
pub fn site_local_noon_utc(
    inner: &AppStateInner,
    site_id: &str,
    date: NaiveDate,
) -> chrono::DateTime<Utc> {
    use chrono::TimeZone;

    let timezone = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, site_id))
        .map(|site| site.timezone.clone())
        .unwrap_or_else(crate::models::default_site_timezone)
        .parse::<chrono_tz::Tz>()
        .unwrap_or(crate::domain::clock::DEFAULT_TIMEZONE);
    timezone
        .with_ymd_and_hms(date.year(), date.month(), date.day(), 12, 0, 0)
        .earliest()
        .map(|instant| instant.with_timezone(&Utc))
        .unwrap_or_else(|| {
            chrono::DateTime::<Utc>::from_naive_utc_and_offset(
                date.and_time(chrono::NaiveTime::MIN),
                Utc,
            )
        })
}

/// Who is calling, already authenticated and pinned to a site by the middleware.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CallerKind {
    User,
    System,
}

#[derive(Debug, Clone)]
pub struct Caller {
    pub site_id: String,
    pub user_id: String,
    pub email: String,
    pub role: Role,
    pub unit_id: Option<String>,
}

impl Caller {
    pub fn from_claims(claims: &crate::auth::Claims) -> Self {
        Caller {
            site_id: claims.site_id.clone(),
            user_id: claims.sub.clone(),
            email: claims.email.clone(),
            role: claims.role,
            unit_id: claims.unit_id.clone(),
        }
    }

    /// A background job acting for a site.
    pub fn system(site_id: &str, name: &str) -> Self {
        Caller {
            site_id: site_id.to_string(),
            user_id: name.to_string(),
            email: format!("{}@system", name),
            role: Role::SiteManager,
            unit_id: None,
        }
    }

    /// Returns the audit identity class without making services inspect user IDs.
    pub fn kind(&self) -> CallerKind {
        if self.email.ends_with("@system") {
            CallerKind::System
        } else {
            CallerKind::User
        }
    }

    /// The audit form used in `created_by` / `decided_by` columns.
    pub fn actor(&self) -> String {
        format!("user:{} <{}>", self.user_id, self.email)
    }

    pub fn is_staff(&self) -> bool {
        matches!(self.role, Role::SiteManager | Role::SaasAdmin)
    }

    pub fn is_auditor(&self) -> bool {
        self.role == Role::Auditor
    }
}

/// The person's display name for a stored `user:<id> <email>` actor string;
/// the string itself when no such user exists.
pub fn actor_display_name(inner: &AppStateInner, actor: &str) -> String {
    let id = actor
        .strip_prefix("user:")
        .unwrap_or(actor)
        .split_whitespace()
        .next()
        .unwrap_or_default();
    crate::auth::find_account(&inner.users, id)
        .map(|user| user.full_name.trim())
        .filter(|name| !name.is_empty())
        .map_or_else(|| actor.to_string(), ToString::to_string)
}

/// The person's display name for `user_id`; `fallback` when no named account exists.
pub fn user_display_name(inner: &AppStateInner, user_id: &str, fallback: &str) -> String {
    crate::auth::find_account(&inner.users, user_id)
        .map(|user| user.full_name.trim())
        .filter(|name| !name.is_empty())
        .map_or_else(|| fallback.to_string(), ToString::to_string)
}

/// Two actor strings name the same person (`user:<id> <email>`).
pub use sitepulse_domain::domain::self_approval::same_actor;

/// Active manager user IDs for `site_id` on `today` (from management terms once
/// recorded, otherwise from the site's login manager accounts).
pub(crate) fn active_site_managers(
    inner: &AppStateInner,
    site_id: &str,
    today: NaiveDate,
) -> Vec<String> {
    let terms: Vec<_> = inner
        .management_terms
        .iter()
        .filter(|t| crate::authorization::same_site(&t.site_id, site_id))
        .cloned()
        .collect();
    crate::services::management_term_service::holders_on(&terms, Role::SiteManager, today)
        .unwrap_or_else(|| {
            inner
                .users
                .iter()
                .filter(|user| {
                    !user.is_person_card()
                        && user.role == Role::SiteManager
                        && crate::auth::same_id(&user.site_id, site_id)
                })
                .map(|user| user.id.clone())
                .collect()
        })
}

/// Evaluates four-eyes and SM-5 sole-manager self-approval for corrections,
/// waivers/write-offs, and payment reassignments.
pub(crate) fn authorize_four_eyes_decision(
    inner: &AppStateInner,
    site_id: &str,
    actor_user_id: &str,
    actor_role: Role,
    is_requester: bool,
    approve: bool,
    stepped_up: bool,
) -> Result<bool, sitepulse_domain::domain::self_approval::FourEyesApprovalError> {
    use sitepulse_domain::domain::self_approval::{
        authorize_four_eyes_approval, FourEyesApprovalContext, FourEyesApprovalError,
        FourEyesApprover,
    };

    if !is_requester || !approve {
        return Ok(false);
    }
    let today = site_today(inner, site_id);
    let managers = active_site_managers(inner, site_id, today);
    if !managers
        .iter()
        .any(|id| crate::auth::same_id(id, actor_user_id))
    {
        return Err(FourEyesApprovalError::FourEyesRequired);
    }
    let has_accountant =
        crate::services::accountant_service::site_has_accountant_in_memory(inner, site_id);
    let approver = if actor_role == Role::SiteManager {
        FourEyesApprover::Manager
    } else {
        FourEyesApprover::OtherAuthorized
    };
    authorize_four_eyes_approval(FourEyesApprovalContext {
        approver,
        has_accountant,
        active_managers: managers.len(),
        is_requester,
        approve,
        stepped_up,
    })
}

/// `OWNER` or `TENANT` from user input (default `OWNER`).
pub fn parse_debtor(raw: Option<&str>) -> FinanceResult<&'static str> {
    match raw.map(|s| s.trim().to_ascii_uppercase()).as_deref() {
        None | Some("") | Some("OWNER") => Ok(DEBTOR_OWNER),
        Some("TENANT") => Ok(DEBTOR_TENANT),
        Some(other) => Err(invalid(format!(
            "debtor_type must be OWNER or TENANT, got '{}'",
            other
        ))),
    }
}

pub fn site_exists(inner: &AppStateInner, site_id: &str) -> bool {
    inner
        .sites
        .iter()
        .any(|s| crate::auth::same_id(&s.id, site_id))
}

pub fn site_name(inner: &AppStateInner, site_id: &str) -> String {
    inner
        .sites
        .iter()
        .find(|s| crate::auth::same_id(&s.id, site_id))
        .map(|s| s.name.clone())
        .unwrap_or_else(|| format!("Site {}", site_id))
}

/// The state of the billing month `period` names, however it is written.
pub fn period_status_of(
    inner: &AppStateInner,
    site_id: &str,
    period: &str,
) -> Option<DuesPeriodStatus> {
    let month = BillingPeriod::parse(period).ok()?;
    inner
        .dues_periods
        .iter()
        .find(|existing| {
            crate::auth::same_id(&existing.site_id, site_id)
                && BillingPeriod::parse(&existing.period_name).ok() == Some(month)
        })
        .map(|existing| existing.status)
}

/// Today in the site's time zone.
pub fn site_today(inner: &AppStateInner, site_id: &str) -> NaiveDate {
    use crate::domain::clock::Clock;
    site_today_at(inner, site_id, crate::e2e_clock::PROCESS_CLOCK.now())
}

/// Today's site-local date for a service that holds the shared state; takes
/// the read lock only for the time-zone lookup.
pub async fn site_today_in_state(state: &crate::state::AppState, site_id: &str) -> NaiveDate {
    let inner = state.inner.read().await;
    site_today(&inner, site_id)
}

/// Today's site-local date as of a supplied instant.
pub fn site_today_at(
    inner: &AppStateInner,
    site_id: &str,
    now: chrono::DateTime<Utc>,
) -> NaiveDate {
    crate::scheduler::site_local_date(&site_timezone(inner, site_id), now)
}

/// The site's time zone name, or the default one.
pub fn site_timezone(inner: &AppStateInner, site_id: &str) -> String {
    inner
        .sites
        .iter()
        .find(|s| crate::auth::same_id(&s.id, site_id))
        .map(|s| s.timezone.clone())
        .unwrap_or_else(crate::models::default_site_timezone)
}

/// A timestamp's calendar date in the site's time zone (receipts are stored in
/// UTC; an Istanbul evening is already the next day there).
pub fn local_date(inner: &AppStateInner, site_id: &str, at: chrono::DateTime<Utc>) -> NaiveDate {
    let tz = inner
        .sites
        .iter()
        .find(|s| crate::auth::same_id(&s.id, site_id))
        .map(|s| s.timezone.clone())
        .unwrap_or_else(crate::models::default_site_timezone);
    crate::scheduler::site_local_date(&tz, at)
}

pub fn site_units<'a>(
    inner: &'a AppStateInner,
    site_id: &'a str,
) -> impl Iterator<Item = &'a IndependentUnit> + 'a {
    inner
        .units
        .iter()
        .filter(move |u| crate::auth::same_id(&u.site_id, site_id))
}

/// The site's units keyed by the ids the database knows them by.
///
/// Without a database (`inventory` is `None`) these are the in-memory units. With
/// one, every inventory unit is returned once, with its database id and land share;
/// the other attributes come from the in-memory unit of the same block and number,
/// whose id can differ.
pub fn canonical_site_units(
    inner: &AppStateInner,
    site_id: &str,
    inventory: Option<&[InventoryUnit]>,
) -> Vec<IndependentUnit> {
    let Some(inventory) = inventory else {
        return site_units(inner, site_id).cloned().collect();
    };
    let block_key = |name: &str| {
        let name = name.trim().to_lowercase();
        name.trim_end_matches(" blok").trim().to_string()
    };
    let memory: Vec<(&IndependentUnit, String)> = site_units(inner, site_id)
        .map(|u| (u, block_key(&inner.block_label(&u.block_id))))
        .collect();
    inventory
        .iter()
        .map(|row| {
            let key = block_key(&row.block_name);
            let same_flat = || {
                memory
                    .iter()
                    .filter(|(u, k)| u.unit_number == row.unit_number && *k == key)
            };
            let found = same_flat()
                .find(|(u, _)| crate::auth::same_id(&u.id, &row.id))
                .or_else(|| same_flat().next())
                .map(|(u, _)| (*u).clone());
            let mut unit = found.unwrap_or_else(|| IndependentUnit {
                id: String::new(),
                site_id: site_id.to_string(),
                block_id: row.block_id.clone(),
                unit_number: row.unit_number,
                floor: row.floor,
                land_share: row.land_share,
                owner_user_id: None,
                tenant_user_id: None,
                virtual_iban: None,
                house_type: None,
                monthly_tariff_override: None,
                created_on: None,
            });
            unit.id = row.id.clone();
            unit.land_share = row.land_share;
            unit
        })
        .collect()
}

/// The unit, if it belongs to the site.
pub fn find_unit(
    inner: &AppStateInner,
    site_id: &str,
    unit_id: &str,
) -> FinanceResult<IndependentUnit> {
    site_units(inner, site_id)
        .find(|u| crate::auth::same_id(&u.id, unit_id))
        .cloned()
        .ok_or_else(|| not_found(format!("Unit {} not found in this site", unit_id)))
}

pub fn unit_label(inner: &AppStateInner, unit: &IndependentUnit) -> String {
    inner.unit_label(&unit.block_id, unit.unit_number)
}

pub fn label_of(inner: &AppStateInner, unit_id: &str) -> String {
    inner
        .units
        .iter()
        .find(|u| crate::auth::same_id(&u.id, unit_id))
        .map(|u| unit_label(inner, u))
        .unwrap_or_else(|| unit_id.to_string())
}

/// The user holding the debtor role on a unit. A unit names a person (`person-<id>`);
/// that person's login account is returned when there is one, else the person's entry.
pub fn debtor_user<'a>(
    inner: &'a AppStateInner,
    unit: &IndependentUnit,
    debtor: &str,
) -> Option<&'a User> {
    let id = if debtor == DEBTOR_TENANT {
        unit.tenant_user_id.as_ref()
    } else {
        unit.owner_user_id.as_ref()
    }?;
    let party = crate::auth::find_account(&inner.users, id)?;
    let Some(person) = party.id.strip_prefix("person-") else {
        return Some(party);
    };
    let person = person.parse::<i64>().ok();
    // A person with several logins is addressed through the first one, on purpose.
    let account = inner
        .users
        .iter()
        .find(|u| !u.id.starts_with("person-") && u.person_id.is_some() && u.person_id == person);
    Some(account.unwrap_or(party))
}

/// Resolve the person recorded on a charge before considering current occupancy.
pub fn liability_user<'a>(
    inner: &'a AppStateInner,
    unit: &IndependentUnit,
    due: &DuesLiability,
) -> Option<&'a User> {
    match due.liable_person_id {
        Some(person_id) => inner
            .users
            .iter()
            .filter(|user| user.person_id == Some(person_id))
            .min_by_key(|user| user.is_person_card()),
        None => debtor_user(inner, unit, due.debtor_type.as_str()),
    }
}

/// A historical occupant may have no login in the current user list.
pub fn liability_name(
    inner: &AppStateInner,
    unit: &IndependentUnit,
    due: &DuesLiability,
) -> String {
    liability_user(inner, unit, due)
        .map(|user| user.full_name.clone())
        .or_else(|| {
            let person = due.liable_person_id?;
            inner
                .unit_occupancies
                .get(&unit.id)?
                .iter()
                .find(|entry| entry.person_id == person)
                .map(|entry| entry.person_name.clone())
        })
        .unwrap_or_else(|| {
            if due.liable_person_id.is_none() {
                debtor_name(inner, unit, due.debtor_type.as_str())
            } else {
                "Borçlu bilgisi yok".to_string()
            }
        })
}

pub fn debtor_name(inner: &AppStateInner, unit: &IndependentUnit, debtor: &str) -> String {
    debtor_user(inner, unit, debtor)
        .map(|u| u.full_name.clone())
        .unwrap_or_else(|| {
            if debtor == DEBTOR_TENANT {
                "Kiracı"
            } else {
                "Kat Maliki"
            }
            .to_string()
        })
}

/// The debtor role of a signed-in resident on a unit; `None` for staff.
pub fn resident_debtor(caller: &Caller, unit: &IndependentUnit) -> Option<&'static str> {
    if caller.is_staff() {
        return None;
    }
    if unit
        .tenant_user_id
        .as_deref()
        .is_some_and(|t| crate::auth::same_id(t, &caller.user_id))
    {
        return Some(DEBTOR_TENANT);
    }
    if unit
        .owner_user_id
        .as_deref()
        .is_some_and(|o| crate::auth::same_id(o, &caller.user_id))
    {
        return Some(DEBTOR_OWNER);
    }
    match caller.role {
        Role::HomeResident if unit.tenant_user_id.is_some() => Some(DEBTOR_TENANT),
        _ => Some(DEBTOR_OWNER),
    }
}

/// Every liability of the site's units.
pub fn site_dues<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
) -> impl Iterator<Item = &'a DuesLiability> + 'a {
    let units: Vec<&'a str> = inner
        .units
        .iter()
        .filter(|u| crate::auth::same_id(&u.site_id, site_id))
        .map(|u| u.id.as_str())
        .collect();
    inner
        .dues
        .iter()
        .filter(move |d| units.iter().any(|u| crate::auth::same_id(u, &d.unit_id)))
}

pub fn is_open(d: &DuesLiability) -> bool {
    d.status.is_collectable() && dues_ledger::outstanding(d) > Decimal::ZERO
}

pub fn find_due<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
    due_id: &str,
) -> FinanceResult<&'a DuesLiability> {
    site_dues(inner, site_id)
        .find(|d| d.id == due_id || crate::auth::same_id(&d.id, due_id))
        .ok_or_else(|| not_found(format!("Liability {} not found in this site", due_id)))
}

/// Validates a positive money amount with at most two decimals.
pub fn money(amount: Decimal, field: &str) -> FinanceResult<Decimal> {
    if amount <= Decimal::ZERO || amount.scale() > 2 {
        return Err(invalid(format!(
            "{} must be positive with at most 2 decimals",
            field
        )));
    }
    Ok(amount)
}

pub fn non_empty(value: &str, min: usize, field: &str) -> FinanceResult<String> {
    let v = value.trim();
    if v.chars().count() < min {
        return Err(invalid(format!(
            "{} needs at least {} characters",
            field, min
        )));
    }
    Ok(v.to_string())
}

pub fn opt_text(value: &Option<String>) -> Option<String> {
    value
        .as_deref()
        .map(str::trim)
        .filter(|v| !v.is_empty())
        .map(str::to_string)
}

#[cfg(test)]
mod caller_kind_tests {
    use super::{open_period_booking_date, Caller, CallerKind};
    use chrono::NaiveDate;

    #[test]
    fn system_callers_have_a_service_audit_kind() {
        assert_eq!(
            Caller::system("site-1", "dues-scheduler").kind(),
            CallerKind::System
        );
        assert_eq!(
            Caller::system("site-1", "nightly-job").kind(),
            CallerKind::System
        );
    }

    #[test]
    fn locked_periods_also_advance_booking_dates_to_an_open_day() {
        let mut inner = crate::state::AppStateInner::blank();
        inner.dues_periods.push(crate::models::DuesPeriod {
            id: "locked-october".to_string(),
            site_id: "site-1".to_string(),
            period_name: "2026-10".to_string(),
            due_date: NaiveDate::from_ymd_opt(2026, 10, 15).unwrap_or(NaiveDate::MIN),
            status: crate::models::DuesPeriodStatus::Locked,
            review_status: Default::default(),
            created_at: None,
        });

        assert_eq!(
            open_period_booking_date(
                &inner,
                "site-1",
                NaiveDate::from_ymd_opt(2026, 10, 20).unwrap_or(NaiveDate::MIN)
            ),
            NaiveDate::from_ymd_opt(2026, 11, 1).unwrap_or(NaiveDate::MIN)
        );
    }
}
