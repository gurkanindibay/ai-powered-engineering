//! The collections workspace (STORY-11-15): who owes what today, by debt age.
//!
//! A period answers "what did we bill?"; collections answer "who still owes what, today?".
//! The list therefore does not depend on a period being open or closed. It is built from the
//! open liabilities, then enriched with the last reminder, the promise to pay, the payment
//! plan and the legal case the existing services already keep.

use std::collections::BTreeMap;

use chrono::NaiveDate;
use rust_decimal::Decimal;

use crate::domain::kvkk::DeliveryChannel;
use crate::finance_book::col;
use crate::models::*;
use crate::services::dues_ledger;
use crate::services::finance_common::*;
use crate::services::finance_store::FinanceStore;
use crate::services::notification_service::{Message, NotificationService, Recipient};
use crate::state::{AppState, AppStateInner};

pub const BUCKET_CURRENT: &str = "current";
pub const BUCKET_1_30: &str = "1_30";
pub const BUCKET_31_60: &str = "31_60";
pub const BUCKET_60_PLUS: &str = "60_plus";
const BUCKETS: [&str; 4] = [BUCKET_CURRENT, BUCKET_1_30, BUCKET_31_60, BUCKET_60_PLUS];
const MAX_NOTE_CHARS: usize = 500;

/// The aging bucket of a charge that is `days_overdue` days past its fee due date.
pub fn bucket_for(days_overdue: i64) -> &'static str {
    match days_overdue {
        d if d <= 0 => BUCKET_CURRENT,
        1..=30 => BUCKET_1_30,
        31..=60 => BUCKET_31_60,
        _ => BUCKET_60_PLUS,
    }
}

/// Optional filters of the debtor list.
#[derive(Debug, Clone, Default)]
pub struct WorkspaceFilter {
    pub period: Option<String>,
    pub block_id: Option<String>,
    pub bucket: Option<String>,
}

/// Builds the debtor list as of `today`.
pub fn build_workspace(
    inner: &AppStateInner,
    site_id: &str,
    today: NaiveDate,
    filter: &WorkspaceFilter,
) -> CollectionsWorkspace {
    let calc = crate::services::DuesCalculationService::new();
    let mut by_unit_debtor: BTreeMap<(String, DebtorType), Vec<DuesLiability>> = BTreeMap::new();
    for stored in site_dues(inner, site_id).filter(|d| d.status.is_collectable()) {
        let due = calc.calculate_delay_penalty(stored.clone(), today);
        if dues_ledger::outstanding(&due) > Decimal::ZERO {
            by_unit_debtor
                .entry((due.unit_id.clone(), due.debtor_type))
                .or_default()
                .push(due);
        }
    }
    let mut rows = Vec::new();
    for ((unit_id, debtor), dues) in by_unit_debtor {
        let Some(unit) = inner
            .units
            .iter()
            .find(|u| crate::auth::same_id(&u.id, &unit_id))
        else {
            continue;
        };
        let oldest_days = dues
            .iter()
            .map(|d| (today - d.fee_due_date()).num_days())
            .max()
            .unwrap_or(0);
        let bucket = bucket_for(oldest_days);
        if filter.bucket.as_deref().is_some_and(|b| b != bucket)
            || filter
                .block_id
                .as_deref()
                .is_some_and(|b| !crate::auth::same_id(b, &unit.block_id))
            || filter
                .period
                .as_deref()
                .is_some_and(|p| !dues.iter().any(|d| d.period == p))
        {
            continue;
        }
        let mut per_period: BTreeMap<String, Decimal> = BTreeMap::new();
        let mut per_person: BTreeMap<Option<i64>, Decimal> = BTreeMap::new();
        let mut principal = Decimal::ZERO;
        let mut penalty = Decimal::ZERO;
        for due in &dues {
            let outstanding = dues_ledger::outstanding(due);
            *per_period.entry(due.period.clone()).or_default() += outstanding;
            *per_person.entry(due.liable_person_id).or_default() += outstanding;
            principal += dues_ledger::outstanding_principal(due);
            penalty += dues_ledger::outstanding_penalty(due);
        }
        let due_ids: Vec<&String> = dues.iter().map(|d| &d.id).collect();
        let case = inner.finance.cases.iter().find(|c| {
            crate::auth::same_id(&c.unit_id, &unit_id)
                && c.debtor_type == debtor.as_str()
                && !matches!(c.status.as_str(), "COLLECTED" | "WRITTEN_OFF")
        });
        // The primary recipient is the person on the oldest due. The id breaks
        // ties independently of the order in which liabilities were loaded.
        let recipient_ref = dues
            .iter()
            .min_by_key(|due| (due.fee_due_date(), &due.id))
            .map(|due| {
                liability_user(inner, unit, due)
                    .map(|user| user.id.clone())
                    .or_else(|| due.liable_person_id.map(|id| format!("person-{id}")))
                    .unwrap_or_else(|| format!("unit:{}:{}", unit.id, debtor.as_str()))
            })
            .unwrap_or_else(|| format!("unit:{}:{}", unit.id, debtor.as_str()));
        let debtor_names: std::collections::BTreeSet<_> = dues
            .iter()
            .map(|due| liability_name(inner, unit, due))
            .collect();
        let missing_legal_basis_periods = {
            let mut missing: Vec<String> = dues
                .iter()
                .filter(|d| {
                    d.fee_due_date() < today
                        && crate::services::collections_service::legal_basis(inner, d).is_none()
                })
                .map(|d| d.period.clone())
                .collect();
            missing.sort_by_key(|p| crate::services::dues_periods::period_sort_key(p));
            missing.dedup();
            missing
        };
        rows.push(CollectionsWorkspaceRow {
            unit_label: unit_label(inner, unit),
            debtor_type: debtor.as_str().to_string(),
            block_id: unit.block_id.clone(),
            block_label: inner.block_label(&unit.block_id),
            resident_name: debtor_names.into_iter().collect::<Vec<_>>().join(" · "),
            periods: chronological(per_period)
                .into_iter()
                .map(|(period, outstanding)| WorkspacePeriodAmount {
                    period_status: period_status_of(inner, site_id, &period),
                    period,
                    outstanding,
                })
                .collect(),
            bucket: bucket.to_string(),
            oldest_days_overdue: oldest_days.max(0),
            principal_outstanding: principal,
            accrued_penalty: penalty,
            total_outstanding: principal + penalty,
            person_balances: per_person
                .into_iter()
                .map(|(person_id, total_outstanding)| WorkspacePersonBalance {
                    person_id,
                    total_outstanding,
                })
                .collect(),
            overdue_outstanding: dues
                .iter()
                .filter(|d| d.fee_due_date() < today)
                .map(dues_ledger::outstanding)
                .sum(),
            plan_outstanding: inner
                .dues
                .iter()
                .filter(|d| {
                    crate::auth::same_id(&d.unit_id, &unit_id)
                        && d.debtor_type == debtor
                        && is_open(d)
                })
                .map(dues_ledger::outstanding)
                .sum(),
            last_reminder_on: last_reminder(inner, site_id, &unit_id, &recipient_ref),
            promise: latest_promise(inner, site_id, &unit_id, debtor.as_str()),
            plan_id: inner
                .finance
                .plans
                .iter()
                .find(|p| {
                    p.status == PLAN_ACTIVE
                        && crate::auth::same_id(&p.unit_id, &unit_id)
                        && p.debtor_type == debtor.as_str()
                        && p.due_ids.iter().any(|id| due_ids.contains(&id))
                })
                .map(|p| p.id),
            case_id: case.map(|c| c.id),
            case_status: case.map(|c| c.status.clone()),
            missing_legal_basis_periods,
            unit_id,
        });
    }
    rows.sort_by_key(|row| std::cmp::Reverse(row.total_outstanding));
    let total_outstanding = rows.iter().map(|r| r.total_outstanding).sum();
    CollectionsWorkspace {
        as_of_date: today,
        rows,
        total_outstanding,
    }
}

fn last_reminder(
    inner: &AppStateInner,
    site_id: &str,
    unit_id: &str,
    recipient_ref: &str,
) -> Option<NaiveDate> {
    inner
        .finance
        .notifications
        .iter()
        .filter(|n| {
            matches!(n.category.as_str(), "DEBT_REMINDER" | "DEBT_NOTICE")
                && n.status == NOTIFY_SENT
                && crate::auth::same_id(&n.site_id, site_id)
                && crate::auth::same_id(&n.recipient_ref, recipient_ref)
                && n.unit_id
                    .as_deref()
                    .is_some_and(|u| crate::auth::same_id(u, unit_id))
        })
        .map(|n| {
            // The reminder history shows the run's business date; use it too.
            inner
                .finance
                .dunning_actions
                .iter()
                .find(|a| a.notification_id == Some(n.id))
                .map(|a| a.executed_on)
                .unwrap_or_else(|| local_date(inner, site_id, n.sent_at.unwrap_or(n.created_at)))
        })
        .max()
}

fn latest_promise(
    inner: &AppStateInner,
    site_id: &str,
    unit_id: &str,
    debtor_type: &str,
) -> Option<PaymentPromise> {
    inner
        .finance
        .promises
        .iter()
        .filter(|p| {
            crate::auth::same_id(&p.site_id, site_id)
                && crate::auth::same_id(&p.unit_id, unit_id)
                && p.debtor_type == debtor_type
        })
        .max_by_key(|p| (p.created_at, p.id))
        .cloned()
}

pub struct CollectionsWorkspaceService {
    state: AppState,
    store: FinanceStore,
}

impl CollectionsWorkspaceService {
    pub fn new(state: &AppState) -> Self {
        Self {
            state: state.clone(),
            store: FinanceStore::new(state),
        }
    }

    /// The debtor list. An unknown bucket is rejected rather than ignored.
    pub async fn workspace(
        &self,
        site_id: &str,
        filter: WorkspaceFilter,
    ) -> FinanceResult<CollectionsWorkspace> {
        if let Some(bucket) = filter.bucket.as_deref() {
            if !BUCKETS.contains(&bucket) {
                return Err(invalid(format!(
                    "bucket must be one of {}",
                    BUCKETS.join(", ")
                )));
            }
        }
        Ok(self
            .store
            .read(|inner| build_workspace(inner, site_id, site_today(inner, site_id), &filter))
            .await)
    }

    /// Records a promise to pay for a unit that owes money.
    pub async fn record_promise(
        &self,
        caller: &Caller,
        req: RecordPromiseRequest,
    ) -> FinanceResult<PaymentPromise> {
        let debtor = parse_debtor(Some(&req.debtor_type))?;
        money(req.promised_amount, "promised_amount")?;
        let note = req
            .note
            .map(|n| n.trim().to_string())
            .filter(|n| !n.is_empty());
        if note
            .as_ref()
            .is_some_and(|n| n.chars().count() > MAX_NOTE_CHARS)
        {
            return Err(invalid(format!(
                "note must be at most {MAX_NOTE_CHARS} characters"
            )));
        }
        let (unit_id, today) = self
            .store
            .read(|inner| {
                let today = site_today(inner, &caller.site_id);
                let unit = find_unit(inner, &caller.site_id, &req.unit_id)?;
                let calc = crate::services::DuesCalculationService::new();
                let owes = site_dues(inner, &caller.site_id)
                    .filter(|d| {
                        crate::auth::same_id(&d.unit_id, &unit.id)
                            && d.debtor_type.as_str() == debtor
                            && is_open(d)
                    })
                    .any(|d| {
                        let current = calc.calculate_delay_penalty(d.clone(), today);
                        dues_ledger::outstanding(&current) > Decimal::ZERO
                    });
                if !owes {
                    return Err(invalid("The debtor has no open debt"));
                }
                Ok((unit.id, today))
            })
            .await?;
        if req.promised_on < today {
            return Err(invalid("promised_on cannot be in the past"));
        }
        let promise = PaymentPromise {
            id: 0,
            site_id: caller.site_id.clone(),
            unit_id,
            debtor_type: debtor.to_string(),
            promised_amount: req.promised_amount,
            promised_on: req.promised_on,
            note,
            created_by: caller.user_id.clone(),
            created_at: crate::e2e_clock::now_utc(),
        };
        Ok(self.store.insert(promise, col::promises).await?)
    }

    /// Sends a debt reminder for the unit's open overdue charges now, outside the dunning
    /// schedule. Consent rules still apply: a blocked message is returned as blocked.
    /// One reminder per unit, debtor and site day: a repeat returns the logged one and,
    /// if that one had been sent, flags it `already_sent`.
    pub async fn send_reminder(
        &self,
        caller: &Caller,
        req: SendReminderRequest,
    ) -> FinanceResult<ReminderResult> {
        let debtor = parse_debtor(Some(&req.debtor_type))?;
        let (unit, label, recipients, today) = self
            .store
            .read(|inner| {
                let today = site_today(inner, &caller.site_id);
                let unit = find_unit(inner, &caller.site_id, &req.unit_id)?;
                let calc = crate::services::DuesCalculationService::new();
                let mut recipients: BTreeMap<String, (Recipient, Decimal, NaiveDate, String)> =
                    BTreeMap::new();
                for due in site_dues(inner, &caller.site_id)
                    .filter(|d| {
                        crate::auth::same_id(&d.unit_id, &unit.id)
                            && is_open(d)
                            && d.debtor_type.as_str() == debtor
                    })
                    .map(|d| calc.calculate_delay_penalty(d.clone(), today))
                    .filter(|d| {
                        d.fee_due_date() < today && dues_ledger::outstanding(d) > Decimal::ZERO
                    })
                {
                    let recipient = if let Some(user) = liability_user(inner, &unit, &due) {
                        Recipient {
                            reference: user.id.clone(),
                            name: user.full_name.clone(),
                            email: Some(user.email.clone()).filter(|v| !v.trim().is_empty()),
                            phone: Some(user.phone.clone()).filter(|v| !v.trim().is_empty()),
                            has_app: !user.is_person_card(),
                        }
                    } else {
                        let person = due.liable_person_id;
                        let history = person.and_then(|id| {
                            inner
                                .unit_occupancies
                                .get(&unit.id)?
                                .iter()
                                .find(|entry| entry.person_id == id)
                        });
                        Recipient {
                            reference: person
                                .map(|id| format!("person-{id}"))
                                .unwrap_or_else(|| format!("unit:{}:{debtor}", unit.id)),
                            name: liability_name(inner, &unit, &due),
                            email: history.and_then(|entry| entry.person_email.clone()),
                            phone: history.and_then(|entry| entry.person_phone.clone()),
                            has_app: false,
                        }
                    };
                    let entry = recipients.entry(recipient.reference.clone()).or_insert((
                        recipient,
                        Decimal::ZERO,
                        due.fee_due_date(),
                        due.period.clone(),
                    ));
                    entry.1 += dues_ledger::outstanding(&due);
                    if due.fee_due_date() < entry.2 {
                        entry.2 = due.fee_due_date();
                        entry.3 = due.period.clone();
                    }
                }
                if recipients.is_empty() {
                    return Err(invalid("The debtor has no overdue debt"));
                }
                let label = unit_label(inner, &unit);
                Ok((unit, label, recipients, today))
            })
            .await?;
        let notifier = NotificationService::new(&self.state);
        let mut result = None;
        let mut all_already_sent = true;
        let mut failed_recipients = 0;
        let mut first_error = None;
        for (recipient, total, _, oldest_period) in recipients.into_values() {
            let delivery = notifier.deliver_once(
                Message {
                    site_id: caller.site_id.clone(),
                    unit_id: Some(unit.id.clone()),
                    channel: DeliveryChannel::Email,
                    category: "DEBT_REMINDER",
                    subject: format!("Ödeme hatırlatması: {oldest_period}"),
                    body: format!(
                        "{} için en eski {} dönemi dahil ₺{} tutarında ödenmemiş borcunuz bulunmaktadır. Ödemenizi uygulamadan veya sanal IBAN'ınıza havale ile yapabilirsiniz.",
                        label, oldest_period, crate::services::receipt_document::format_try(total)
                    ),
                    dedupe_key: format!("manual-reminder:{}:{}:{}:{}", unit.id, debtor, recipient.reference, today),
                    mandatory: false,
                },
                &recipient,
            ).await;
            let (notification, is_new) = match delivery {
                Ok(outcome) => outcome,
                Err(error) => {
                    failed_recipients += 1;
                    first_error.get_or_insert(error);
                    all_already_sent = false;
                    continue;
                }
            };
            let sent = notification.status == NOTIFY_SENT;
            failed_recipients += usize::from(!sent);
            all_already_sent &= !is_new && sent;
            // Keep a sent notification as the representative of a partial result.
            if result
                .as_ref()
                .is_none_or(|previous: &Notification| previous.status != NOTIFY_SENT && sent)
            {
                result = Some(notification);
            }
        }
        let notification = match result {
            Some(notification) => notification,
            None => {
                return Err(first_error.unwrap_or_else(|| invalid("The debtor has no overdue debt")))
            }
        };
        Ok(ReminderResult {
            notification,
            already_sent: all_already_sent,
            failed_recipients,
        })
    }
}

/// Period labels in calendar order; the map alone sorts them alphabetically.
fn chronological(per_period: BTreeMap<String, Decimal>) -> Vec<(String, Decimal)> {
    let mut periods: Vec<_> = per_period.into_iter().collect();
    periods.sort_by_key(|(period, _)| crate::services::dues_periods::period_sort_key(period));
    periods
}
