//! Accrual corrections: cancel, re-issue and credit note (STORY-07-11).
//!
//! * A manager requests a correction with a reason; a second person approves it
//!   (four-eyes), like the waivers and write-offs of `plan_service`.
//! * The original liability is never deleted or overwritten. A cancel (and the
//!   cancel half of a re-issue) sets it to `CANCELLED` and keeps its amounts; a
//!   credit note lowers what it owes and reverses the late fee in proportion.
//! * What the debtor had already paid on the cancelled or reduced amount moves to
//!   their advance balance and is then offset against their other open
//!   liabilities. Receipts are never touched.
//! * The general ledger posts the reversing entries from the approved records
//!   (`accounting_service`), and the resident statement lists them.

use chrono::Utc;
use rust_decimal::{Decimal, RoundingStrategy};

use crate::db::correction_repository::{
    apply_accrual_correction, reject_accrual_correction, Approval, CorrectionWrite,
};
use crate::finance_book::col;
use crate::models::*;
use crate::services::advance_offset_service::{settle_advances, OffsetScope};
use crate::services::dues_ledger;
use crate::services::finance_common::*;
use crate::services::finance_store::FinanceStore;
use crate::state::AppState;

/// What approving a correction does to one liability.
#[derive(Debug, Clone, PartialEq)]
pub struct CorrectionPlan {
    pub cancel: bool,
    pub principal: Decimal,
    pub penalty: Decimal,
    pub paid_principal: Decimal,
    pub paid_penalty: Decimal,
    /// Late fee taken off the liability.
    pub penalty_reversed: Decimal,
    /// Paid amount that moves to the debtor's advance balance.
    pub advance_credit: Decimal,
}

fn round2(value: Decimal) -> Decimal {
    value.round_dp_with_strategy(2, RoundingStrategy::MidpointAwayFromZero)
}

fn credit_note_plan(due: &DuesLiability, amount: Decimal) -> CorrectionPlan {
    let principal = due.principal_amount - amount;
    let penalty = round2(due.delay_penalty * principal / due.principal_amount);
    let paid_principal = due.paid_principal.min(principal);
    let paid_penalty = due.paid_penalty.min(penalty);
    CorrectionPlan {
        cancel: false,
        principal,
        penalty,
        paid_principal,
        paid_penalty,
        penalty_reversed: due.delay_penalty - penalty,
        advance_credit: (due.paid_principal - paid_principal) + (due.paid_penalty - paid_penalty),
    }
}

/// Computes the effect of a correction on `due` (pure, so it can be tested alone).
///
/// * Cancel and re-issue: the liability keeps its amounts, is marked cancelled,
///   its whole late fee is reversed and everything it had received moves to the
///   advance balance.
/// * Credit note of `amount`: the principal drops by `amount`, the late fee is
///   scaled to the new principal (rounded half away from zero), and whatever was
///   paid beyond the new amounts moves to the advance balance.
/// * Responsibility transfer of `amount`: credits `amount` off the original
///   liability (cancelling it when `amount == principal`, otherwise applying a
///   credit note) and moves any paid excess to the original debtor's advance.
pub fn plan_correction(
    due: &DuesLiability,
    kind: &str,
    amount: Decimal,
) -> FinanceResult<CorrectionPlan> {
    if due.status == DebtStatus::Cancelled {
        return Err(conflict("The liability is already CANCELLED"));
    }
    if due.status == DebtStatus::Paid
        && kind != CORRECTION_SPLIT_REISSUE
        && kind != CORRECTION_RESPONSIBILITY_TRANSFER
    {
        return Err(conflict("The liability is already PAID"));
    }
    if kind == CORRECTION_RESPONSIBILITY_TRANSFER {
        if amount <= Decimal::ZERO {
            return Err(invalid("Transfer amount must be positive"));
        }
        if amount > due.principal_amount {
            return Err(conflict(format!(
                "Transfer amount cannot exceed the principal of ₺{:.2}",
                due.principal_amount
            )));
        }
        if amount == due.principal_amount {
            return Ok(CorrectionPlan {
                cancel: true,
                principal: due.principal_amount,
                penalty: due.delay_penalty,
                paid_principal: due.paid_principal,
                paid_penalty: due.paid_penalty,
                penalty_reversed: due.delay_penalty,
                advance_credit: due.paid_principal + due.paid_penalty,
            });
        }
        return Ok(credit_note_plan(due, amount));
    }
    if kind != CORRECTION_CREDIT_NOTE {
        return Ok(CorrectionPlan {
            cancel: true,
            principal: due.principal_amount,
            penalty: due.delay_penalty,
            paid_principal: due.paid_principal,
            paid_penalty: due.paid_penalty,
            penalty_reversed: due.delay_penalty,
            advance_credit: due.paid_principal + due.paid_penalty,
        });
    }
    if amount >= due.principal_amount {
        return Err(conflict(format!(
            "A credit note must be below the principal of ₺{:.2}; cancel the liability instead",
            due.principal_amount
        )));
    }
    Ok(credit_note_plan(due, amount))
}

/// Applies a plan to the in-memory liability.
fn apply_plan(due: &mut DuesLiability, plan: &CorrectionPlan, today: chrono::NaiveDate) {
    if plan.cancel {
        due.status = DebtStatus::Cancelled;
    } else {
        due.principal_amount = plan.principal;
        due.delay_penalty = plan.penalty;
        due.paid_principal = plan.paid_principal;
        due.paid_penalty = plan.paid_penalty;
        due.total_amount = dues_ledger::outstanding(due);
        due.status = if due.total_amount <= Decimal::ZERO {
            DebtStatus::Paid
        } else if due.due_date < today {
            DebtStatus::Overdue
        } else {
            DebtStatus::Pending
        };
    }
    dues_ledger::refresh(due);
}

pub struct CorrectionService {
    state: AppState,
    store: FinanceStore,
}

impl CorrectionService {
    pub fn new(state: &AppState) -> Self {
        Self {
            state: state.clone(),
            store: FinanceStore::new(state),
        }
    }

    /// Every correction of the site, newest last: the audit list.
    pub async fn list(&self, site_id: &str) -> Vec<AccrualCorrection> {
        self.store
            .read(|inner| {
                inner
                    .finance
                    .corrections
                    .iter()
                    .filter(|c| crate::auth::same_id(&c.site_id, site_id))
                    .cloned()
                    .collect()
            })
            .await
    }

    pub async fn request(
        &self,
        caller: &Caller,
        req: RequestCorrectionRequest,
    ) -> FinanceResult<AccrualCorrection> {
        let reason = non_empty(&req.reason, 5, "reason")?;
        let kind = match req.kind.trim().to_ascii_uppercase().as_str() {
            CORRECTION_CANCEL => CORRECTION_CANCEL,
            CORRECTION_REISSUE => CORRECTION_REISSUE,
            CORRECTION_SPLIT_REISSUE => CORRECTION_SPLIT_REISSUE,
            CORRECTION_CREDIT_NOTE => CORRECTION_CREDIT_NOTE,
            CORRECTION_RESPONSIBILITY_TRANSFER => CORRECTION_RESPONSIBILITY_TRANSFER,
            other => return Err(invalid(format!("Unknown correction kind '{}'", other))),
        };
        let (due, pending_exists) = self
            .store
            .read(|inner| {
                let due = find_due(inner, &caller.site_id, &req.due_id).cloned();
                let pending = due.as_ref().is_ok_and(|d| {
                    inner.finance.corrections.iter().any(|c| {
                        c.status == REQUEST_PENDING && crate::auth::same_id(&c.due_id, &d.id)
                    })
                });
                (due, pending)
            })
            .await;
        let due = due?;
        if due.status == DebtStatus::Cancelled {
            return Err(conflict("The liability is already CANCELLED"));
        }
        if due.status == DebtStatus::Paid
            && (kind == CORRECTION_CREDIT_NOTE || kind == CORRECTION_CANCEL)
        {
            return Err(conflict("The liability is already PAID"));
        }
        if kind == CORRECTION_SPLIT_REISSUE || kind == CORRECTION_RESPONSIBILITY_TRANSFER {
            if kind == CORRECTION_SPLIT_REISSUE && due.expense_type != ExpenseType::OperationalDues
            {
                return Err(conflict(
                    "Only an operational dues liability can be split and re-issued",
                ));
            }
            let min_shares = if kind == CORRECTION_SPLIT_REISSUE {
                2
            } else {
                1
            };
            if req.replacement_shares.len() < min_shares {
                return Err(invalid(if kind == CORRECTION_SPLIT_REISSUE {
                    "A split re-issue must include at least two replacement shares"
                } else {
                    "A responsibility transfer must include at least one replacement share"
                }));
            }
            // A share is told apart by its role and, when multiple persons share a role, by person.
            let mut keys = std::collections::HashSet::new();
            let mut total = Decimal::ZERO;
            let mut role_counts = std::collections::HashMap::new();
            for share in &req.replacement_shares {
                *role_counts.entry(share.debtor_type).or_insert(0) += 1;
            }
            for share in &req.replacement_shares {
                if share.amount <= Decimal::ZERO || share.amount.normalize().scale() > 2 {
                    return Err(invalid(
                        "Each replacement share must be a positive amount with at most two decimal places",
                    ));
                }
                if role_counts.get(&share.debtor_type).copied().unwrap_or(0) > 1
                    && share.liable_person_id.is_none()
                {
                    return Err(invalid(
                        "Shares of the same role must each name the liable person",
                    ));
                }
                if !keys.insert((share.debtor_type, share.liable_person_id)) {
                    return Err(invalid(
                        "Replacement shares must be distinct: distinct roles or distinct persons of the same role",
                    ));
                }
                total += share.amount;
            }
            if total > due.principal_amount {
                return Err(conflict(
                    "Replacement shares cannot exceed the original principal",
                ));
            }
        } else if !req.replacement_shares.is_empty() {
            return Err(invalid(
                "replacement_shares is only allowed for a split re-issue or responsibility transfer",
            ));
        }
        if pending_exists {
            return Err(conflict(
                "A correction of this liability is already waiting for approval",
            ));
        }
        let (amount, new_due_date, new_debtor_type) = match kind {
            CORRECTION_CANCEL => (due.principal_amount, None, None),
            CORRECTION_SPLIT_REISSUE | CORRECTION_RESPONSIBILITY_TRANSFER => (
                req.replacement_shares
                    .iter()
                    .map(|share| share.amount)
                    .sum(),
                req.due_date,
                None,
            ),
            CORRECTION_CREDIT_NOTE => {
                let amount = money(
                    req.amount
                        .ok_or_else(|| invalid("amount is required for a credit note"))?,
                    "amount",
                )?;
                plan_correction(&due, kind, amount)?;
                (amount, None, None)
            }
            _ => {
                let amount = money(
                    req.amount
                        .ok_or_else(|| invalid("amount is required for a re-issue"))?,
                    "amount",
                )?;
                if due.expense_type != ExpenseType::OperationalDues {
                    return Err(conflict(
                        "Only an operational dues liability can be re-issued; cancel the capital liability instead",
                    ));
                }
                let debtor = req
                    .debtor_type
                    .as_deref()
                    .map(|d| parse_debtor(Some(d)))
                    .transpose()?
                    .map(str::to_string);
                (amount, req.due_date, debtor)
            }
        };
        let correction = AccrualCorrection {
            id: 0,
            site_id: caller.site_id.clone(),
            unit_id: due.unit_id.clone(),
            due_id: due.id.clone(),
            period: due.period.clone(),
            debtor_type: due.debtor_type.as_str().to_string(),
            kind: kind.to_string(),
            amount,
            new_due_date,
            new_debtor_type,
            reason,
            requested_by: caller.actor(),
            requested_at: Utc::now(),
            status: REQUEST_PENDING.to_string(),
            decided_by: None,
            decided_at: None,
            decision_note: None,
            principal_before: None,
            penalty_before: None,
            paid_before: None,
            penalty_reversed: None,
            advance_credited: None,
            replacement_due_id: None,
            replacement_shares: req.replacement_shares,
            replacement_due_ids: Vec::new(),
        };
        Ok(self.store.insert(correction, col::corrections).await?)
    }

    /// Requests an EC-6 bulk tariff correction for every non-cancelled
    /// operational dues liability in a closed billing period whose amount
    /// differs from the target tariff. Creates pending four-eyes
    /// `AccrualCorrection` requests (`CORRECTION_CREDIT_NOTE` or
    /// `CORRECTION_REISSUE`) without reopening the closed period.
    pub async fn request_bulk_tariff_correction(
        &self,
        caller: &Caller,
        period_id: &str,
        req: BulkTariffCorrectionRequest,
    ) -> FinanceResult<BulkTariffCorrectionResult> {
        let reason = non_empty(&req.reason, 5, "reason")?;
        if let Some(amount) = req.new_amount {
            money(amount, "new_amount")?;
        }
        let house_type_filter = req
            .house_type
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_ascii_lowercase);

        let (period_key, candidates) = self
            .store
            .read(|inner| {
                let period = inner
                    .dues_periods
                    .iter()
                    .find(|p| {
                        crate::auth::same_id(&p.site_id, &caller.site_id)
                            && (crate::auth::same_id(&p.id, period_id)
                                || p.period_name == period_id)
                    })
                    .cloned()
                    .ok_or_else(|| not_found("Billing period was not found"))?;
                if !matches!(
                    period.status,
                    DuesPeriodStatus::Closed | DuesPeriodStatus::Locked
                ) {
                    return Err(conflict(
                        "Bulk tariff correction (EC-6) applies only to closed billing periods",
                    ));
                }
                let has_open_period = inner.dues_periods.iter().any(|p| {
                    crate::auth::same_id(&p.site_id, &caller.site_id) && p.status.is_open()
                });
                if !has_open_period {
                    return Err(conflict(
                        sitepulse_domain::domain::PeriodRefusalCode::Rc3.format_conflict(
                            "An open billing period is required to post bulk tariff corrections",
                        ),
                    ));
                }
                let items: Vec<(DuesLiability, Decimal)> = inner
                    .dues
                    .iter()
                    .filter(|d| {
                        d.period == period.period_name
                            && d.expense_type == ExpenseType::OperationalDues
                            && d.status != DebtStatus::Cancelled
                    })
                    .filter_map(|d| {
                        let unit = inner.units.iter().find(|u| {
                            crate::auth::same_id(&u.site_id, &caller.site_id)
                                && crate::auth::same_id(&u.id, &d.unit_id)
                        })?;
                        if let Some(ref filter) = house_type_filter {
                            let matches_type = unit
                                .house_type
                                .as_deref()
                                .is_some_and(|ht| ht.trim().to_ascii_lowercase() == *filter);
                            if !matches_type {
                                return None;
                            }
                        }
                        let target_amount = req.new_amount.or_else(|| {
                            crate::scheduler::tariff_for_with_house_types(unit, &inner.house_types)
                        })?;
                        if target_amount == d.principal_amount {
                            return None;
                        }
                        Some((d.clone(), target_amount))
                    })
                    .collect();
                Ok((period.period_name, items))
            })
            .await?;

        if candidates.is_empty() {
            return Err(conflict(
                "No eligible closed-period dues liabilities differ from the target tariff",
            ));
        }

        let mut created = Vec::with_capacity(candidates.len());
        for (due, target_amount) in candidates {
            let req_item = if target_amount < due.principal_amount && due.status != DebtStatus::Paid
            {
                RequestCorrectionRequest {
                    due_id: due.id,
                    kind: CORRECTION_CREDIT_NOTE.to_string(),
                    amount: Some(due.principal_amount - target_amount),
                    due_date: None,
                    debtor_type: None,
                    replacement_shares: Vec::new(),
                    reason: reason.clone(),
                }
            } else {
                RequestCorrectionRequest {
                    due_id: due.id,
                    kind: CORRECTION_REISSUE.to_string(),
                    amount: Some(target_amount),
                    due_date: None,
                    debtor_type: None,
                    replacement_shares: Vec::new(),
                    reason: reason.clone(),
                }
            };
            created.push(self.request(caller, req_item).await?);
        }

        Ok(BulkTariffCorrectionResult {
            period_key,
            created_count: created.len(),
            corrections: created,
        })
    }

    /// Approves (applying the correction) or rejects a pending correction.
    pub async fn decide(
        &self,
        caller: &Caller,
        correction_id: i64,
        decision: DecideRequest,
    ) -> FinanceResult<AccrualCorrection> {
        let mut correction = self
            .store
            .read(|inner| {
                inner
                    .finance
                    .corrections
                    .iter()
                    .find(|c| {
                        c.id == correction_id && crate::auth::same_id(&c.site_id, &caller.site_id)
                    })
                    .cloned()
            })
            .await
            .ok_or_else(|| not_found(format!("Correction {} not found", correction_id)))?;
        if correction.status != REQUEST_PENDING {
            return Err(conflict(format!(
                "Correction {} is already {}",
                correction.id, correction.status
            )));
        }
        if same_actor(&correction.requested_by, &caller.actor()) {
            return Err(FinanceError::Forbidden(
                "The approver must be a different person from the requester (four-eyes)".into(),
            ));
        }
        correction.decided_by = Some(caller.actor());
        correction.decided_at = Some(Utc::now());
        correction.decision_note = opt_text(&decision.note);
        if !decision.approve {
            correction.status = REQUEST_REJECTED.to_string();
            if let Some(pool) = self.state.db_pool() {
                if !reject_accrual_correction(pool, &correction).await? {
                    return Err(already_decided(correction.id));
                }
            }
            let mut inner = self.state.inner.write().await;
            return match inner
                .finance
                .corrections
                .iter_mut()
                .find(|c| c.id == correction.id)
            {
                Some(slot) if slot.status == REQUEST_PENDING => {
                    *slot = correction.clone();
                    Ok(correction)
                }
                _ => Err(already_decided(correction.id)),
            };
        }
        correction.status = REQUEST_APPROVED.to_string();
        self.apply(&mut correction).await?;
        self.offset_advance(&correction.site_id, &correction.unit_id)
            .await;
        Ok(correction)
    }

    /// Offsets the advance the correction created against the debtor's other
    /// open liabilities (STORY-07-05). The correction stands even if this fails.
    async fn offset_advance(&self, site_id: &str, unit_id: &str) {
        if let Err(error) =
            settle_advances(&self.state, OffsetScope::Unit { site_id, unit_id }).await
        {
            tracing::warn!(site_id, unit_id, %error, "advance offset after a correction failed");
        }
    }

    /// Applies an approval. The correction leaves `PENDING` in the same database
    /// transaction (or, without a database, in the same critical section) as the
    /// liability and advance changes, so it can never be applied twice.
    async fn apply(&self, correction: &mut AccrualCorrection) -> FinanceResult<()> {
        let due = self
            .store
            .read(|inner| find_due(inner, &correction.site_id, &correction.due_id).cloned())
            .await?;
        let plan = plan_correction(&due, &correction.kind, correction.amount)?;
        let (approved_on, owner_id, posting_period_key, source_period_key, posting_label) = {
            let inner = self.state.inner.read().await;
            let approved_on = site_today(&inner, &correction.site_id);
            let owner_id = inner
                .units
                .iter()
                .find(|u| crate::auth::same_id(&u.id, &due.unit_id))
                .and_then(|u| u.owner_user_id.as_deref())
                .and_then(|s| s.strip_prefix("person-").unwrap_or(s).parse::<i64>().ok());
            if correction.kind == CORRECTION_RESPONSIBILITY_TRANSFER
                || correction.kind == CORRECTION_REISSUE
            {
                let source = inner
                    .dues_source_period
                    .get(&due.id)
                    .and_then(|s| crate::domain::billing_period::BillingPeriod::parse(s).ok())
                    .or_else(|| {
                        crate::domain::billing_period::BillingPeriod::parse(&due.period).ok()
                    })
                    .ok_or_else(|| invalid("The liability does not have a valid billing period"))?;
                let is_closed = |period: crate::domain::billing_period::BillingPeriod| {
                    inner.dues_periods.iter().any(|row| {
                        crate::auth::same_id(&row.site_id, &correction.site_id)
                            && crate::domain::billing_period::BillingPeriod::parse(&row.period_name)
                                .ok()
                                == Some(period)
                            && matches!(
                                row.status,
                                DuesPeriodStatus::Closed | DuesPeriodStatus::Locked
                            )
                    })
                };
                if is_closed(source) {
                    let current =
                        crate::domain::billing_period::BillingPeriod::of_date(approved_on);
                    if is_closed(current) {
                        return Err(conflict(format!(
                            "RC-5: Billing period {} is closed; open a period before posting the responsibility transfer for {}",
                            current.key(),
                            source.key()
                        )));
                    }
                    (
                        approved_on,
                        owner_id,
                        Some(current.key()),
                        Some(source.key()),
                        Some(current.label()),
                    )
                } else {
                    (approved_on, owner_id, None, None, Some(source.label()))
                }
            } else {
                (approved_on, owner_id, None, None, None)
            }
        };
        let replacements: Vec<DuesLiability> = if correction.kind == CORRECTION_SPLIT_REISSUE
            || correction.kind == CORRECTION_RESPONSIBILITY_TRANSFER
        {
            correction
                .replacement_shares
                .iter()
                .map(|share| {
                    let mut next = due.clone();
                    next.id.clear();
                    next.principal_amount = share.amount;
                    next.total_amount = share.amount;
                    next.delay_penalty = Decimal::ZERO;
                    next.paid_principal = Decimal::ZERO;
                    next.paid_penalty = Decimal::ZERO;
                    next.status = DebtStatus::Pending;
                    let due_date = if due.debtor_type != share.debtor_type
                        && share.debtor_type == DebtorType::Owner
                        && share.due_date.is_none()
                        && correction.new_due_date.is_none()
                    {
                        approved_on
                    } else {
                        share
                            .due_date
                            .or(correction.new_due_date)
                            .unwrap_or(due.due_date)
                    };
                    next.due_date = due_date;
                    next.debtor_type = share.debtor_type;
                    next.penalty_accrued_through = None;
                    next.effective_due_date = Some(DuesLiability::effective_due_date_for(
                        next.due_date,
                        approved_on,
                    ));
                    if share.debtor_type == DebtorType::Owner {
                        next.liable_person_id = share.liable_person_id.or(owner_id);
                    } else if share.debtor_type == DebtorType::Tenant {
                        next.liable_person_id = share.liable_person_id.or(due.liable_person_id);
                    } else {
                        next.liable_person_id = share.liable_person_id;
                    }
                    if let Some(label) = posting_label.as_ref() {
                        next.period = label.clone();
                    }
                    if correction.kind == CORRECTION_SPLIT_REISSUE
                        && share.debtor_type == due.debtor_type
                        && share.amount < due.principal_amount
                        && correction.new_due_date.is_none()
                        && share.due_date.is_none()
                    {
                        // A reduced share keeps its effective due date; its late fee is the
                        // original's, recalculated on the reduced principal.
                        next.effective_due_date = Some(due.fee_due_date());
                        next.delay_penalty =
                            round2(due.delay_penalty * share.amount / due.principal_amount);
                        next.penalty_accrued_through = due.penalty_accrued_through;
                    }
                    next
                })
                .collect()
        } else if correction.kind == CORRECTION_REISSUE {
            let debtor = correction
                .new_debtor_type
                .as_deref()
                .map(DebtorType::from_str_loose)
                .unwrap_or(due.debtor_type);
            let due_date = if due.debtor_type != debtor && correction.new_due_date.is_none() {
                approved_on
            } else {
                correction.new_due_date.unwrap_or(due.due_date)
            };
            let mut next = due.clone();
            next.id.clear();
            next.principal_amount = correction.amount;
            next.total_amount = correction.amount;
            next.delay_penalty = Decimal::ZERO;
            next.paid_principal = Decimal::ZERO;
            next.paid_penalty = Decimal::ZERO;
            next.status = DebtStatus::Pending;
            next.due_date = due_date;
            next.debtor_type = debtor;
            next.penalty_accrued_through = None;
            next.effective_due_date = Some(DuesLiability::effective_due_date_for(
                next.due_date,
                approved_on,
            ));
            if debtor == DebtorType::Owner {
                next.liable_person_id = owner_id;
            }
            if let Some(label) = posting_label.as_ref() {
                next.period = label.clone();
            }
            vec![next]
        } else {
            Vec::new()
        };
        let reference = format!("KOR-{}", correction.id);
        let description = format!(
            "Accrual correction {}: {}",
            correction.id, correction.reason
        );
        correction.principal_before = Some(due.principal_amount);
        correction.penalty_before = Some(due.delay_penalty);
        correction.paid_before = Some(due.paid_principal + due.paid_penalty);
        correction.penalty_reversed = Some(plan.penalty_reversed);
        correction.advance_credited = Some(plan.advance_credit);
        let mut replacement_ids = Vec::new();
        if let Some(pool) = self.state.db_pool() {
            let write = CorrectionWrite {
                site_id: &correction.site_id,
                due_id: &due.id,
                unit_id: &due.unit_id,
                debtor_type: due.debtor_type.as_str(),
                cancel: plan.cancel,
                principal: plan.principal,
                penalty: plan.penalty,
                paid_principal: plan.paid_principal,
                paid_penalty: plan.paid_penalty,
                advance_credit: plan.advance_credit,
                reference: &reference,
                description: &description,
                replacements: &replacements,
                posting_period_key: posting_period_key.as_deref(),
                source_period_key: source_period_key.as_deref(),
                correction,
            };
            replacement_ids = match apply_accrual_correction(pool, &write).await? {
                Approval::Applied(ids) => ids.into_iter().map(|id| id.to_string()).collect(),
                Approval::AlreadyDecided => return Err(already_decided(correction.id)),
            };
        } else if !replacements.is_empty() {
            replacement_ids = replacements
                .iter()
                .map(|_| format!("due-{}", uuid::Uuid::new_v4().simple()))
                .collect();
        }
        let mut inner = self.state.inner.write().await;
        if !inner
            .finance
            .corrections
            .iter()
            .any(|c| c.id == correction.id && c.status == REQUEST_PENDING)
        {
            return Err(already_decided(correction.id));
        }
        let today = site_today(&inner, &correction.site_id);
        if let Some(stored) = inner.dues.iter_mut().find(|d| d.id == due.id) {
            apply_plan(stored, &plan, today);
        }
        if plan.advance_credit > Decimal::ZERO {
            inner.adjust_advance(&due.unit_id, due.debtor_type.as_str(), plan.advance_credit);
        }
        for (mut next, id) in replacements
            .into_iter()
            .zip(replacement_ids.iter().cloned())
        {
            next.id = id;
            // The re-issued liability keeps the original's legal basis (KMK 37).
            if let Some(basis) = inner.dues_budget_basis.get(&due.id).cloned() {
                inner.dues_budget_basis.insert(next.id.clone(), basis);
            }
            if next.debtor_type == DebtorType::Tenant {
                if let Some(joint) = inner.joint_liability_owners.get(&due.id).cloned() {
                    let joint: Vec<_> = joint
                        .into_iter()
                        .map(|mut j| {
                            j.tenant_person_id = next.liable_person_id.or(j.tenant_person_id);
                            j
                        })
                        .collect();
                    inner.joint_liability_owners.insert(next.id.clone(), joint);
                }
            }
            if let Some(src) = source_period_key.as_ref() {
                inner
                    .dues_source_period
                    .insert(next.id.clone(), src.clone());
            }
            inner.dues.push(next.clone());
        }
        correction.replacement_due_id = replacement_ids.first().cloned();
        correction.replacement_due_ids = replacement_ids;
        if let Some(slot) = inner
            .finance
            .corrections
            .iter_mut()
            .find(|c| c.id == correction.id)
        {
            *slot = correction.clone();
        }
        Ok(())
    }
}

fn already_decided(id: i64) -> FinanceError {
    conflict(format!("Correction {} was already decided", id))
}
