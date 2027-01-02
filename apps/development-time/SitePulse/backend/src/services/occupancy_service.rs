//! Guarded occupancy commands on a unit (EPIC-08 §3.3, STORY-08-06..08, 08-10).
//!
//! Move-in, move-out and the compound moves all come through
//! [`OccupancyService::transition`]: one transaction, the unit row locked, the
//! precondition checked by `domain::unit_state`, the sessions changed by
//! `db::occupancy_repository`. A move never changes ownership; an owner
//! move-in opens a session for an owner on record and accepts no new person.

use chrono::NaiveDate;
use deadpool_postgres::Transaction;

use crate::db::occupancy_repository::{
    self as repo, ClosedSession, OccupancyError, OpenedSession, TransitionInput, UnitSnapshot,
};
use crate::domain::billing_period::BillingPeriod;
use crate::domain::occupancy_proration::{self as proration, OccupancySpan, ResponsibleParty};
use crate::domain::unit_state::{self, Command, CommandKind, SessionRole};
use crate::models::{
    DebtorType, OccupancyHistoryItem, OccupancyTransitionRequest, OccupancyTransitionResponse,
    UnitOccupancyStateResponse, UnitOccupantDto, UnitOwnerDto,
};
use crate::services::correction_service::CorrectionService;
use crate::services::finance_common::{Caller, FinanceResult};
use crate::services::supplementary_charge_service::billed_period;
use crate::state::{AppState, AppStateInner};
use rust_decimal::Decimal;

fn is_period_closed(inner: &AppStateInner, site_id: &str, period: BillingPeriod) -> bool {
    inner.dues_periods.iter().any(|row| {
        crate::auth::same_id(&row.site_id, site_id)
            && BillingPeriod::parse(&row.period_name).ok() == Some(period)
            && matches!(
                row.status,
                crate::models::DuesPeriodStatus::Closed | crate::models::DuesPeriodStatus::Locked
            )
    })
}

/// Reasons of the corrections an occupancy change requests on its own. Display
/// text only: `occupancy_origin` is what identifies them.
const OPEN_PERIOD_REASON: &str = "Occupancy changed during open period";
const CLOSED_PERIOD_REASON: &str = "Responsibility transfer for closed period";

fn asks_for_the_same(
    pending: &crate::models::AccrualCorrection,
    request: &crate::models::RequestCorrectionRequest,
) -> bool {
    pending.kind == request.kind
        && request.amount.is_none_or(|amount| amount == pending.amount)
        && request
            .debtor_type
            .as_ref()
            .is_none_or(|role| pending.new_debtor_type.as_ref() == Some(role))
        && pending.replacement_shares.len() == request.replacement_shares.len()
        && pending
            .replacement_shares
            .iter()
            .zip(&request.replacement_shares)
            .all(|(a, b)| {
                (a.debtor_type, a.amount, a.liable_person_id)
                    == (b.debtor_type, b.amount, b.liable_person_id)
            })
}

pub struct OccupancyService {
    state: AppState,
}

/// The owner on record before a sale.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Seller {
    pub person_id: i64,
    /// The owner has an active session in the unit (the unit is owner-occupied).
    pub owner_occupied: bool,
}

/// Computes one monthly operational dues liability per responsible person, so
/// successive occupants of a unit carry their own debt. Invalid historical dates
/// are ignored conservatively; uncovered days remain the titled owner's.
pub fn accrual_shares(
    amount: Decimal,
    period: BillingPeriod,
    unit_created_on: Option<NaiveDate>,
    history: &[OccupancyHistoryItem],
    proration_enabled: bool,
    accrued_on: NaiveDate,
) -> Vec<(DebtorType, Decimal, Option<i64>)> {
    accrual_shares_with_days(
        amount,
        period,
        unit_created_on,
        history,
        proration_enabled,
        accrued_on,
    )
    .into_iter()
    .map(|(debtor, share_amount, person, _)| (debtor, share_amount, person))
    .collect()
}

/// Like [`accrual_shares`], also returning the day count computed by the proration engine.
pub fn accrual_shares_with_days(
    amount: Decimal,
    period: BillingPeriod,
    unit_created_on: Option<NaiveDate>,
    history: &[OccupancyHistoryItem],
    proration_enabled: bool,
    accrued_on: NaiveDate,
) -> Vec<(DebtorType, Decimal, Option<i64>, i64)> {
    let spans: Vec<OccupancySpan> = history
        .iter()
        .filter_map(|item| {
            let starts_on = NaiveDate::parse_from_str(&item.start_date, "%Y-%m-%d").ok()?;
            let ends_before = item
                .end_date
                .as_deref()
                .and_then(|end| NaiveDate::parse_from_str(end, "%Y-%m-%d").ok());
            Some(OccupancySpan {
                party: match item.role {
                    DebtorType::Owner => ResponsibleParty::Owner,
                    DebtorType::Tenant => ResponsibleParty::Tenant,
                },
                person_id: (item.person_id > 0).then_some(item.person_id),
                starts_on,
                ends_before,
            })
        })
        .collect();
    proration::split_monthly_dues_with_days(
        amount,
        period.first_day(),
        unit_created_on,
        &spans,
        proration_enabled,
        accrued_on,
    )
    .map(|shares| {
        shares
            .into_iter()
            .filter(|(share, _)| share.amount > Decimal::ZERO)
            .map(|(share, days)| {
                let debtor = match share.party {
                    ResponsibleParty::Owner => DebtorType::Owner,
                    ResponsibleParty::Tenant => DebtorType::Tenant,
                };
                (debtor, share.amount, share.person_id, days)
            })
            .collect()
    })
    .unwrap_or_default()
}

/// Reads a unit id in any of the forms the API accepts (`14`, `d-14`, `unit-14`).
pub fn parse_unit_id(unit_id: &str) -> Option<i64> {
    crate::db::parse_id_to_i64(unit_id).or_else(|| {
        unit_id
            .strip_prefix("unit-")
            .or_else(|| unit_id.strip_prefix("d-"))
            .and_then(|s| s.parse::<i64>().ok())
    })
}

/// The occupancy commands this service runs; owner registration and title
/// transfer have their own entry points because they also change ownership.
fn occupancy_command(kind: CommandKind) -> Result<Command, OccupancyError> {
    match kind {
        CommandKind::TenantMoveIn => Ok(Command::TenantMoveIn),
        CommandKind::OwnerMoveIn => Ok(Command::OwnerMoveIn),
        CommandKind::MoveOut => Ok(Command::MoveOut),
        CommandKind::ReplaceTenant => Ok(Command::ReplaceTenant),
        CommandKind::OwnerRentsOut => Ok(Command::OwnerRentsOut),
        CommandKind::OwnerTakesBack => Ok(Command::OwnerTakesBack),
        CommandKind::RegisterOwner | CommandKind::TitleTransfer => {
            Err(OccupancyError::UnsupportedCommand(kind.as_str()))
        }
    }
}

impl OccupancyService {
    pub fn new(state: AppState) -> Self {
        Self { state }
    }

    /// Enables or disables occupancy-aware accrual for one site.
    pub async fn set_proration_policy(
        &self,
        site_id: &str,
        enabled: bool,
    ) -> Result<(), OccupancyError> {
        let exists = self
            .state
            .inner
            .read()
            .await
            .sites
            .iter()
            .any(|site| crate::auth::same_id(&site.id, site_id));
        if !exists {
            return Err(OccupancyError::UnitNotFound);
        }
        match self.state.db_pool() {
            Some(pool) => {
                crate::db::site_repository::set_proration_policy(pool, site_id, enabled)
                    .await
                    .map_err(|error| OccupancyError::Storage(error.to_string()))?;
            }
            None => tracing::debug!("Saving proration policy in memory without a database"),
        }
        let mut inner = self.state.inner.write().await;
        let site = inner
            .sites
            .iter_mut()
            .find(|site| crate::auth::same_id(&site.id, site_id))
            .ok_or(OccupancyError::UnitNotFound)?;
        site.proration_enabled = enabled;
        Ok(())
    }

    /// Requests four-eyes corrections when an occupancy transition changes accrued
    /// liabilities in open periods on or after `effective_date`.
    ///
    /// For the period containing `effective_date`, an accrued liability may be split
    /// between tenant and owner (SPLIT_REISSUE) or transferred if 100% owner.
    /// For later open periods already accrued (e.g. when a tenant moved out retrospectively),
    /// liabilities that no longer match the active occupancy are re-issued or split.
    pub async fn request_occupancy_corrections(
        &self,
        caller: &Caller,
        unit_id: &str,
        effective_date: NaiveDate,
    ) -> FinanceResult<Vec<crate::models::AccrualCorrection>> {
        let effective_period = BillingPeriod::of_date(effective_date);
        let unit_key = parse_unit_id(unit_id)
            .map(|id| id.to_string())
            .unwrap_or_else(|| unit_id.to_string());
        let candidate_periods = {
            let inner = self.state.inner.read().await;
            let enabled = inner
                .sites
                .iter()
                .find(|site| crate::auth::same_id(&site.id, &caller.site_id))
                .is_some_and(|site| site.proration_enabled);
            let Some(unit) = inner.units.iter().find(|unit| {
                crate::auth::same_id(&unit.id, &unit_key)
                    && crate::auth::same_id(&unit.site_id, &caller.site_id)
            }) else {
                return Ok(Vec::new());
            };
            if !enabled {
                return Ok(Vec::new());
            }
            let created_on = unit.created_on;
            let history = inner
                .unit_occupancies
                .get(&unit.id)
                .cloned()
                .unwrap_or_default();

            let mut periods: Vec<BillingPeriod> = inner
                .dues
                .iter()
                .filter(|due| {
                    crate::auth::same_id(&due.unit_id, &unit_key)
                        && due.expense_type == crate::models::ExpenseType::OperationalDues
                        && due.status != crate::models::DebtStatus::Cancelled
                })
                .filter_map(|due| billed_period(&inner, due))
                .filter(|p| *p >= effective_period)
                .collect();
            periods.sort();
            periods.dedup();

            let mut candidates = Vec::new();
            for p in periods {
                let is_closed = is_period_closed(&inner, &caller.site_id, p);
                let mut dues: Vec<_> = inner
                    .dues
                    .iter()
                    .filter(|due| {
                        crate::auth::same_id(&due.unit_id, &unit_key)
                            && billed_period(&inner, due) == Some(p)
                            && due.expense_type == crate::models::ExpenseType::OperationalDues
                            && due.status != crate::models::DebtStatus::Cancelled
                    })
                    .cloned()
                    .collect();
                if dues.is_empty() {
                    continue;
                }
                // Liabilities are created in day order, so the rows and the split line up.
                dues.sort_by_key(|due| crate::db::parse_id_to_i64(&due.id).unwrap_or(0));
                let accrued: Decimal = dues.iter().map(|due| due.principal_amount).sum();
                let targets = accrual_shares(accrued, p, created_on, &history, true, p.first_day());
                candidates.push((p, is_closed, dues, targets));
            }
            candidates
        };

        let mut results = Vec::new();
        let correction_service = CorrectionService::new(&self.state);
        for (period, is_closed, dues, targets) in candidate_periods {
            if is_closed {
                results.extend(
                    self.request_closed_period_transfers(
                        &correction_service,
                        caller,
                        period,
                        &dues,
                        &targets,
                    )
                    .await?,
                );
                continue;
            }
            let reason = format!("{OPEN_PERIOD_REASON} {}", period.key());
            // Accept the rows the month's split already describes, then reconcile the tail:
            // an occupancy change cuts the person of the last row, and every new share
            // follows theirs.
            let Some(first) = (0..dues.len()).find(|&i| {
                targets.get(i).is_none_or(|target| {
                    target.0 != dues[i].debtor_type
                        || target.2 != dues[i].liable_person_id
                        || target.1 != dues[i].principal_amount
                })
            }) else {
                // The rows already match who occupied the unit: nothing is left to move.
                for due in &dues {
                    self.withdraw_stale_corrections(&correction_service, caller, due, None)
                        .await?;
                }
                continue;
            };
            let last = dues.len() - 1;
            for (i, due) in dues
                .iter()
                .enumerate()
                .skip(first)
                .take(last.saturating_sub(first))
            {
                let shares: &[(DebtorType, Decimal, Option<i64>)] = match targets.get(i) {
                    Some(share) => std::slice::from_ref(share),
                    None => &[],
                };
                results.extend(
                    self.request_row_correction(&correction_service, caller, due, shares, &reason)
                        .await?,
                );
            }
            let anchor = &dues[last];
            let tail = targets.get(last..).unwrap_or_default();
            results.extend(
                self.request_row_correction(&correction_service, caller, anchor, tail, &reason)
                    .await?,
            );
        }
        Ok(results)
    }

    /// Requests four-eyes responsibility transfers (RT-1, CR-3) for a closed month
    /// whose occupancy changed after close, leaving the closed snapshot untouched.
    async fn request_closed_period_transfers(
        &self,
        service: &CorrectionService,
        caller: &Caller,
        period: BillingPeriod,
        dues: &[crate::models::DuesLiability],
        targets: &[(DebtorType, Decimal, Option<i64>)],
    ) -> FinanceResult<Vec<crate::models::AccrualCorrection>> {
        let mut target_remaining: Vec<(DebtorType, Decimal, Option<i64>)> = targets.to_vec();
        let mut reductions: Vec<(&crate::models::DuesLiability, Decimal)> = Vec::new();
        for due in dues {
            let matched = target_remaining.iter_mut().find(|(role, _, person)| {
                *role == due.debtor_type
                    && (due.liable_person_id.is_none()
                        || person.is_none()
                        || *person == due.liable_person_id)
            });
            let kept = match matched {
                Some((_, amount, _)) => {
                    let k = (*amount).min(due.principal_amount);
                    *amount -= k;
                    k
                }
                None => Decimal::ZERO,
            };
            let transfer_amount = due.principal_amount - kept;
            if transfer_amount > Decimal::ZERO {
                reductions.push((due, transfer_amount));
            }
        }
        let added_shares: Vec<crate::models::CorrectionReplacementShare> = target_remaining
            .into_iter()
            .filter(|(_, amount, _)| *amount > Decimal::ZERO)
            .map(|(debtor_type, amount, liable_person_id)| {
                crate::models::CorrectionReplacementShare {
                    debtor_type,
                    amount,
                    liable_person_id,
                    due_date: None,
                }
            })
            .collect();
        if reductions.is_empty() || added_shares.is_empty() {
            for due in dues {
                self.withdraw_stale_corrections(service, caller, due, None)
                    .await?;
            }
            return Ok(Vec::new());
        }
        let reason = format!("{CLOSED_PERIOD_REASON} {}", period.key());
        let mut results = Vec::new();
        let mut share_idx = 0;
        let mut share_rem = added_shares[0].amount;
        for (due, mut need) in reductions {
            let mut shares = Vec::new();
            while need > Decimal::ZERO && share_idx < added_shares.len() {
                let take = need.min(share_rem);
                if take > Decimal::ZERO {
                    let mut s = added_shares[share_idx].clone();
                    s.amount = take;
                    shares.push(s);
                    need -= take;
                    share_rem -= take;
                }
                if share_rem <= Decimal::ZERO {
                    share_idx += 1;
                    if share_idx < added_shares.len() {
                        share_rem = added_shares[share_idx].amount;
                    }
                }
            }
            if shares.is_empty() {
                continue;
            }
            let request = crate::models::RequestCorrectionRequest {
                due_id: due.id.clone(),
                kind: crate::models::CORRECTION_RESPONSIBILITY_TRANSFER.to_string(),
                amount: None,
                due_date: None,
                debtor_type: None,
                replacement_shares: shares,
                reason: reason.clone(),
            };
            self.withdraw_stale_corrections(service, caller, due, Some(&request))
                .await?;
            match service.request_for_occupancy(caller, request).await {
                Ok(correction) => results.push(correction),
                Err(error) => {
                    let inner = self.state.inner.read().await;
                    match inner
                        .finance
                        .corrections
                        .iter()
                        .find(|c| {
                            c.status == crate::models::REQUEST_PENDING
                                && crate::auth::same_id(&c.due_id, &due.id)
                        })
                        .cloned()
                    {
                        Some(existing) => results.push(existing),
                        None => return Err(error),
                    }
                }
            }
        }
        Ok(results)
    }

    /// Rejects a pending correction an earlier occupancy change requested for this
    /// liability when a later change asks for something else: a move-out followed
    /// by a move-in must not leave the move-out's split waiting (#2114). Corrections
    /// a person requested are left alone.
    ///
    /// Callers reject before requesting the replacement, because a liability takes only
    /// one pending correction. If that request then fails, its error reaches the caller
    /// and nothing is lost for good: the correction is derived from the liability rows
    /// and the occupancy history, so a later run requests it again.
    async fn withdraw_stale_corrections(
        &self,
        service: &CorrectionService,
        caller: &Caller,
        due: &crate::models::DuesLiability,
        wanted: Option<&crate::models::RequestCorrectionRequest>,
    ) -> FinanceResult<()> {
        let stale: Vec<i64> = {
            let inner = self.state.inner.read().await;
            inner
                .finance
                .corrections
                .iter()
                .filter(|c| {
                    c.status == crate::models::REQUEST_PENDING
                        && crate::auth::same_id(&c.site_id, &caller.site_id)
                        && crate::auth::same_id(&c.due_id, &due.id)
                        && c.occupancy_origin
                        && !wanted.is_some_and(|request| asks_for_the_same(c, request))
                })
                .map(|c| c.id)
                .collect()
        };
        for id in stale {
            service
                .decide(
                    caller,
                    id,
                    crate::models::DecideRequest {
                        approve: false,
                        note: Some(
                            "Sonraki doluluk değişikliği bu talebin yerini aldı".to_string(),
                        ),
                    },
                )
                .await?;
        }
        Ok(())
    }

    /// Requests the four-eyes correction that turns one liability into `shares`: a split when
    /// several people owe the days, a re-issue when one does, a cancellation when nobody does.
    /// A pending correction of the same liability is returned instead of a second request.
    async fn request_row_correction(
        &self,
        service: &CorrectionService,
        caller: &Caller,
        due: &crate::models::DuesLiability,
        shares: &[(DebtorType, Decimal, Option<i64>)],
        reason: &str,
    ) -> FinanceResult<Vec<crate::models::AccrualCorrection>> {
        let unchanged = shares.len() == 1
            && shares[0].0 == due.debtor_type
            && shares[0].1 == due.principal_amount
            && (shares[0].2.is_none() || shares[0].2 == due.liable_person_id);
        if unchanged {
            self.withdraw_stale_corrections(service, caller, due, None)
                .await?;
            return Ok(Vec::new());
        }
        let request = match shares {
            [] => crate::models::RequestCorrectionRequest {
                due_id: due.id.clone(),
                kind: crate::models::CORRECTION_CANCEL.to_string(),
                amount: None,
                due_date: None,
                debtor_type: None,
                replacement_shares: Vec::new(),
                reason: reason.to_string(),
            },
            [(debtor_type, amount, _)] => crate::models::RequestCorrectionRequest {
                due_id: due.id.clone(),
                kind: crate::models::CORRECTION_REISSUE.to_string(),
                amount: Some(*amount),
                due_date: None,
                debtor_type: Some(debtor_type.as_str().to_string()),
                replacement_shares: Vec::new(),
                reason: reason.to_string(),
            },
            shares => {
                let total: Decimal = shares.iter().map(|share| share.1).sum();
                if total > due.principal_amount {
                    tracing::warn!(
                        due = %due.id,
                        %total,
                        principal = %due.principal_amount,
                        "Skipping an occupancy correction whose shares exceed the liability"
                    );
                    return Ok(Vec::new());
                }
                crate::models::RequestCorrectionRequest {
                    due_id: due.id.clone(),
                    kind: crate::models::CORRECTION_SPLIT_REISSUE.to_string(),
                    amount: None,
                    due_date: None,
                    debtor_type: None,
                    replacement_shares: shares
                        .iter()
                        .map(|(debtor_type, amount, liable_person_id)| {
                            crate::models::CorrectionReplacementShare {
                                debtor_type: *debtor_type,
                                amount: *amount,
                                liable_person_id: *liable_person_id,
                                due_date: None,
                            }
                        })
                        .collect(),
                    reason: reason.to_string(),
                }
            }
        };
        self.withdraw_stale_corrections(service, caller, due, Some(&request))
            .await?;
        match service.request_for_occupancy(caller, request).await {
            Ok(correction) => Ok(vec![correction]),
            Err(error) => {
                let inner = self.state.inner.read().await;
                match inner
                    .finance
                    .corrections
                    .iter()
                    .find(|c| {
                        c.status == crate::models::REQUEST_PENDING
                            && crate::auth::same_id(&c.due_id, &due.id)
                    })
                    .cloned()
                {
                    Some(existing) => Ok(vec![existing]),
                    None => Err(error),
                }
            }
        }
    }

    /// Requests a four-eyes split correction when a transition changes one
    /// accrued liability into owner and tenant shares in an open period.
    pub async fn request_open_period_split(
        &self,
        caller: &Caller,
        unit_id: &str,
        effective_date: NaiveDate,
    ) -> FinanceResult<Option<crate::models::AccrualCorrection>> {
        let period = BillingPeriod::of_date(effective_date);
        let corrections = self
            .request_occupancy_corrections(caller, unit_id, effective_date)
            .await?;
        Ok(corrections
            .into_iter()
            .find(|c| BillingPeriod::parse(&c.period).ok() == Some(period)))
    }

    /// Requests the four-eyes split of the sale month's operational dues of an owner-occupied
    /// unit between seller and buyer, by calendar days (STORY-08-05). The seller keeps the days
    /// before `transfer_date` and the original due date; the buyer owes the rest from
    /// `transfer_date` (or the original due date, if later). Returns `None` when the month has
    /// no single open operational liability to split, is closed, or the transfer is on its
    /// first day.
    pub async fn request_sale_split(
        &self,
        caller: &Caller,
        unit_id: &str,
        seller_person_id: i64,
        buyer_person_id: i64,
        transfer_date: NaiveDate,
    ) -> FinanceResult<Option<crate::models::AccrualCorrection>> {
        let period = BillingPeriod::of_date(transfer_date);
        let unit_key = parse_unit_id(unit_id)
            .map(|id| id.to_string())
            .unwrap_or_else(|| unit_id.to_string());
        let due = {
            let inner = self.state.inner.read().await;
            let closed = is_period_closed(&inner, &caller.site_id, period);
            let mut dues = inner.dues.iter().filter(|due| {
                crate::auth::same_id(&due.unit_id, &unit_key)
                    && BillingPeriod::parse(&due.period).ok() == Some(period)
                    && due.expense_type == crate::models::ExpenseType::OperationalDues
                    && due.debtor_type == DebtorType::Owner
                    && due.status != crate::models::DebtStatus::Cancelled
            });
            match (closed, dues.next(), dues.next()) {
                (false, Some(only), None) => Some(only.clone()),
                _ => None,
            }
        };
        let Some(due) = due else {
            return Ok(None);
        };
        let Some((seller_share, buyer_share)) = crate::domain::sale_clearance::split_month_by_days(
            due.principal_amount,
            period.first_day(),
            transfer_date,
        ) else {
            return Ok(None);
        };
        let request = crate::models::RequestCorrectionRequest {
            due_id: due.id.clone(),
            kind: crate::models::CORRECTION_SPLIT_REISSUE.to_string(),
            amount: None,
            due_date: None,
            debtor_type: None,
            replacement_shares: vec![
                crate::models::CorrectionReplacementShare {
                    debtor_type: DebtorType::Owner,
                    amount: seller_share,
                    liable_person_id: Some(seller_person_id),
                    due_date: None,
                },
                crate::models::CorrectionReplacementShare {
                    debtor_type: DebtorType::Owner,
                    amount: buyer_share,
                    liable_person_id: Some(buyer_person_id),
                    due_date: Some(due.due_date.max(transfer_date)),
                },
            ],
            reason: format!(
                "Title transfer effective {} splits period {}",
                transfer_date,
                period.key()
            ),
        };
        CorrectionService::new(&self.state)
            .request(caller, request)
            .await
            .map(Some)
    }

    /// The owner on record and whether they live in the unit, read before a title transfer
    /// replaces them. `None` without a database or an owner on record.
    pub async fn seller_before_transfer(&self, site_id: &str, unit_id: &str) -> Option<Seller> {
        let pool = self.state.db_pool()?;
        let site = crate::db::require_id("site", site_id).ok()?;
        let unit = parse_unit_id(unit_id)?;
        crate::db::occupancy_repository::find_unit_seller(pool, site, unit)
            .await
            .inspect_err(|error| tracing::warn!(%error, "seller lookup failed"))
            .ok()
            .flatten()
            .map(|(person_id, owner_occupied)| Seller {
                person_id,
                owner_occupied,
            })
    }

    /// Today's date in the site's time zone.
    pub async fn site_today(&self, site_id: &str) -> NaiveDate {
        self.today(site_id).await
    }

    async fn today(&self, site_id: &str) -> NaiveDate {
        let inner = self.state.inner.read().await;
        crate::services::finance_common::site_today_at(&inner, site_id, self.state.now())
    }

    /// Runs one occupancy command atomically. Closed-month effective dates
    /// never rewrite closed snapshots; callers route them through
    /// `request_occupancy_corrections` (RC-5 / CR-3 responsibility transfer).
    pub async fn transition(
        &self,
        site_id: &str,
        unit_id: &str,
        req: OccupancyTransitionRequest,
    ) -> Result<OccupancyTransitionResponse, OccupancyError> {
        let site =
            crate::db::require_id("site", site_id).map_err(|_| OccupancyError::UnitNotFound)?;
        let unit = parse_unit_id(unit_id).ok_or(OccupancyError::UnitNotFound)?;
        let command = occupancy_command(req.command)?;
        let today = self.today(site_id).await;
        let pool = self.state.db_pool().ok_or_else(|| {
            OccupancyError::Storage("Database connection unavailable".to_string())
        })?;
        let mut client = pool
            .get()
            .await
            .map_err(|e| OccupancyError::Storage(e.to_string()))?;
        let tx = client.transaction().await?;
        crate::db::tx_bind_tenant(&tx, site)
            .await
            .map_err(|e| OccupancyError::Storage(e.to_string()))?;

        let opens_tenant = matches!(
            command,
            Command::TenantMoveIn | Command::ReplaceTenant | Command::OwnerRentsOut
        );
        let opens_owner = matches!(command, Command::OwnerMoveIn | Command::OwnerTakesBack);
        let tenant_person_id = if opens_tenant {
            Some(resolve_tenant(&tx, site, &req).await?)
        } else {
            None
        };
        let owner_person_id = if opens_owner {
            resolve_owner_choice(&tx, site, &req).await?
        } else {
            None
        };
        let input = TransitionInput {
            effective_date: req.effective_date.unwrap_or(today),
            today,
            tenant_person_id,
            owner_person_id,
            new_owner_person_id: None,
            notes: req.notes.clone().filter(|n| !n.trim().is_empty()),
        };
        let outcome = repo::apply_occupancy_command(&tx, site, unit, command, &input).await?;
        let closed = match outcome.closed.as_ref() {
            Some(c) => Some(closed_item(&tx, unit, c, input.notes.clone()).await?),
            None => None,
        };
        let opened = match outcome.opened.as_ref() {
            Some(o) => Some(opened_item(&tx, unit, o, input.notes.clone()).await?),
            None => None,
        };
        tx.commit().await?;
        // The unit's people, so a person created by this move is named right away.
        // The move is committed: a failed read is logged, not returned.
        let persons = crate::db::unit_mirror::load_unit_mirror(pool, site, unit)
            .await
            .inspect_err(
                |error| tracing::error!(%error, unit_id = unit, "Unit people re-read failed"),
            )
            .ok()
            .flatten()
            .map(|mirror| mirror.persons)
            .unwrap_or_default();
        {
            let mut inner = self.state.inner.write().await;
            for person in persons {
                match inner.users.iter().position(|u| u.id == person.id) {
                    Some(pos) => inner.users[pos] = person,
                    None => inner.users.push(person),
                }
            }
            if let Some(leaver) = closed
                .as_ref()
                .filter(|item| item.role == DebtorType::Tenant)
            {
                inner.hold_role_advance(
                    &unit.to_string(),
                    &leaver.person_id.to_string(),
                    DebtorType::Tenant.as_str(),
                );
            }
            let history = inner.unit_occupancies.entry(unit.to_string()).or_default();
            if let Some(closed_item) = closed.as_ref() {
                if let Some(existing) = history.iter_mut().find(|item| item.id == closed_item.id) {
                    *existing = closed_item.clone();
                } else {
                    history.push(closed_item.clone());
                }
            }
            if let Some(opened_item) = opened.as_ref() {
                if !history.iter().any(|item| item.id == opened_item.id) {
                    history.push(opened_item.clone());
                }
            }
            if let Some(unit_obj) = inner
                .units
                .iter_mut()
                .find(|u| crate::auth::same_id(&u.id, &unit.to_string()))
            {
                match outcome.plan.to.occupancy {
                    crate::domain::unit_state::Occupancy::Vacant
                    | crate::domain::unit_state::Occupancy::OwnerOccupied => {
                        unit_obj.tenant_user_id = None;
                    }
                    crate::domain::unit_state::Occupancy::TenantOccupied => {
                        if let Some(opened_item) = opened.as_ref() {
                            unit_obj.tenant_user_id =
                                Some(format!("person-{}", opened_item.person_id));
                        }
                    }
                }
            }
        }
        tracing::info!(
            unit_id = unit,
            command = outcome.plan.command.as_str(),
            from = %outcome.plan.from.label(),
            to = %outcome.plan.to.label(),
            "Unit occupancy transition applied"
        );
        if outcome.closed.is_some() {
            self.forget_household(unit_id, unit).await;
        }
        Ok(OccupancyTransitionResponse {
            unit_id: unit,
            command: outcome.plan.command,
            from_state: outcome.plan.from,
            to_state: outcome.plan.to,
            closed,
            opened,
            correction_requests: Vec::new(),
            supplementary_charges: Vec::new(),
        })
    }

    /// Whether the unit has a current occupancy session. Ownership alone does
    /// not establish a household, and an empty member list does not exclude one.
    pub async fn has_active_household(
        &self,
        site_id: &str,
        unit_id: &str,
    ) -> Result<bool, OccupancyError> {
        if self.state.db_pool().is_some() {
            return self
                .unit_state(site_id, unit_id)
                .await
                .map(|state| state.occupant.is_some());
        }
        let inner = self.state.inner.read().await;
        let unit = inner
            .units
            .iter()
            .find(|item| {
                crate::auth::same_id(&item.id, unit_id)
                    && crate::auth::same_id(&item.site_id, site_id)
            })
            .ok_or(OccupancyError::UnitNotFound)?;
        Ok(inner.unit_occupancies.get(&unit.id).is_some_and(|history| {
            history
                .iter()
                .any(|entry| entry.is_active && entry.end_date.is_none())
        }))
    }

    /// The unit's ownership and occupancy and the commands legal from there.
    pub async fn unit_state(
        &self,
        site_id: &str,
        unit_id: &str,
    ) -> Result<UnitOccupancyStateResponse, OccupancyError> {
        let site =
            crate::db::require_id("site", site_id).map_err(|_| OccupancyError::UnitNotFound)?;
        let unit = parse_unit_id(unit_id).ok_or(OccupancyError::UnitNotFound)?;
        let today = self.today(site_id).await;
        let pool = self.state.db_pool().ok_or_else(|| {
            OccupancyError::Storage("Database connection unavailable".to_string())
        })?;
        let mut client = pool
            .get()
            .await
            .map_err(|e| OccupancyError::Storage(e.to_string()))?;
        let tx = crate::db::begin_tenant_read(&mut client, site)
            .await
            .map_err(|e| OccupancyError::Storage(e.to_string()))?;
        let snapshot = repo::read_unit_snapshot(&tx, site, unit, today).await?;
        tx.commit().await?;
        Ok(state_response(&snapshot, today))
    }

    /// Active household members are those of an active session; the cache
    /// of the closed one is dropped.
    async fn forget_household(&self, unit_id: &str, unit: i64) {
        let mut inner = self.state.inner.write().await;
        for key in [
            unit.to_string(),
            format!("d-{unit}"),
            format!("unit-{unit}"),
            unit_id.to_string(),
        ] {
            inner.unit_members.remove(&key);
        }
    }
}

/// Builds the state response from a snapshot (shared with the UI contract).
pub fn state_response(snapshot: &UnitSnapshot, today: NaiveDate) -> UnitOccupancyStateResponse {
    UnitOccupancyStateResponse {
        today,
        unit_id: snapshot.unit_id,
        ownership: snapshot.state.ownership,
        occupancy: snapshot.state.occupancy,
        owners: snapshot
            .owners
            .iter()
            .map(|o| UnitOwnerDto {
                person_id: o.person_id,
                full_name: o.full_name.clone(),
                share_percentage: o.share_percentage,
            })
            .collect(),
        occupant: snapshot.session.as_ref().map(|s| UnitOccupantDto {
            occupancy_id: s.occupancy_id,
            person_id: s.person_id,
            full_name: s.full_name.clone(),
            role: debtor_type(s.role),
            start_date: s.start_date,
        }),
        allowed_commands: unit_state::allowed_commands(snapshot.state),
    }
}

fn debtor_type(role: SessionRole) -> DebtorType {
    match role {
        SessionRole::Owner => DebtorType::Owner,
        SessionRole::Tenant => DebtorType::Tenant,
    }
}

/// The incoming tenant: an existing person of this site, or a new one.
async fn resolve_tenant(
    tx: &Transaction<'_>,
    site: i64,
    req: &OccupancyTransitionRequest,
) -> Result<i64, OccupancyError> {
    if let Some(person) = &req.person {
        return Ok(crate::services::person_service::resolve_person_ref(tx, site, person).await?);
    }
    if let Some(person_id) = req.person_id {
        return crate::db::occupancy_repository::find_active_person_in_site_by_id(
            tx, site, person_id,
        )
        .await?
        .ok_or(OccupancyError::PersonNotFound);
    }
    let email = req
        .email
        .as_deref()
        .map(crate::domain::email::NormalizedEmail::normalize)
        .filter(|e| !e.is_empty());
    if let Some(ref email) = email {
        crate::services::site_admin_service::validate_email(email)
            .map_err(|e| OccupancyError::InvalidEmail(e.to_string()))?;
        if let Some(id) =
            crate::db::occupancy_repository::find_active_person_in_site_by_email(tx, site, email)
                .await?
        {
            return Ok(id);
        }
    }
    let full_name = req
        .full_name
        .as_deref()
        .map(str::trim)
        .filter(|n| !n.is_empty())
        .ok_or(OccupancyError::TenantRequired)?;
    let phone = req.phone.clone().unwrap_or_default();
    crate::db::person_repository::resolve_new_site_person(
        tx,
        full_name,
        Some(&phone),
        email.as_deref(),
        "HOME_RESIDENT",
        site,
        true,
    )
    .await
    .map_err(|error| OccupancyError::Storage(error.to_string()))
}

/// Which owner moves in. Person data never creates an owner: an email is only
/// used to find an existing person, who must then be an owner on record.
async fn resolve_owner_choice(
    tx: &Transaction<'_>,
    site: i64,
    req: &OccupancyTransitionRequest,
) -> Result<Option<i64>, OccupancyError> {
    let referenced = match &req.person {
        Some(crate::models::PersonRef::Existing { person_id }) => Some(*person_id),
        Some(crate::models::PersonRef::New { .. }) => return Err(OccupancyError::NotAnOwner),
        None => None,
    };
    if let Some(person_id) = req.owner_person_id.or(referenced).or(req.person_id) {
        return Ok(Some(person_id));
    }
    let email = req
        .email
        .as_deref()
        .map(crate::domain::email::NormalizedEmail::normalize)
        .filter(|e| !e.is_empty());
    if let Some(email) = email {
        return crate::db::occupancy_repository::find_active_person_in_site_by_email(
            tx, site, &email,
        )
        .await?
        .map(Some)
        .ok_or(OccupancyError::NotAnOwner);
    }
    if req
        .full_name
        .as_deref()
        .is_some_and(|name| !name.trim().is_empty())
    {
        return Err(OccupancyError::NotAnOwner);
    }
    Ok(None)
}

async fn person_contact(
    tx: &Transaction<'_>,
    person_id: i64,
) -> Result<(String, Option<String>, Option<String>), OccupancyError> {
    Ok(crate::db::occupancy_repository::fetch_person_contact(tx, person_id).await?)
}

async fn closed_item(
    tx: &Transaction<'_>,
    unit: i64,
    closed: &ClosedSession,
    notes: Option<String>,
) -> Result<OccupancyHistoryItem, OccupancyError> {
    let (name, phone, email) = person_contact(tx, closed.person_id).await?;
    Ok(OccupancyHistoryItem {
        id: closed.occupancy_id,
        unit_id: unit,
        person_id: closed.person_id,
        person_name: name,
        person_phone: phone,
        person_email: email,
        role: debtor_type(closed.role),
        start_date: closed.start_date.to_string(),
        end_date: Some(closed.end_date.to_string()),
        is_active: false,
        exit_balance: closed.exit_balance,
        notes,
        created_at: chrono::Utc::now(),
    })
}

async fn opened_item(
    tx: &Transaction<'_>,
    unit: i64,
    opened: &OpenedSession,
    notes: Option<String>,
) -> Result<OccupancyHistoryItem, OccupancyError> {
    let (name, phone, email) = person_contact(tx, opened.person_id).await?;
    Ok(OccupancyHistoryItem {
        id: opened.occupancy_id,
        unit_id: unit,
        person_id: opened.person_id,
        person_name: name,
        person_phone: phone,
        person_email: email,
        role: debtor_type(opened.role),
        start_date: opened.start_date.to_string(),
        end_date: None,
        is_active: true,
        exit_balance: rust_decimal::Decimal::ZERO,
        notes,
        created_at: chrono::Utc::now(),
    })
}
