//! Sale clearance statement and four-eyes seller-pays override (STORY-08-05).
//!
//! * The statement is read from the ledger: the seller's open debt (principal and late fee
//!   apart), the seller's advance, and the capital installments not yet accrued. It moves
//!   nothing.
//! * By default each capital installment is billed to the owner on record when it accrues.
//!   A seller-pays override changes that for one sale, and only after a different manager
//!   approves it (the same four-eyes rule as the advance exit settlements). A pending or
//!   rejected request leaves the default.

use chrono::NaiveDate;
use rust_decimal::Decimal;

pub use crate::db::sale_clearance_repository::approved_seller_for_unit;
use crate::domain::billing_period::BillingPeriod;
use crate::domain::sale_clearance::csv_cell;
use crate::models::{
    ClearanceDebtItem, ClearanceInstallment, DecideSellerPaysOverrideRequest, ExpenseType,
    RequestSellerPaysOverrideRequest, SaleClearanceStatement, SellerPaysOverride,
    TransferOwnershipRequest, TransferOwnershipResponse,
};
use crate::services::capital_project_service::CapitalProjectService;
use crate::services::finance_common::{
    find_unit, invalid, period_status_of, same_actor, unit_label, Caller, FinanceError,
    FinanceResult,
};
use crate::services::occupancy_service::OccupancyService;
use crate::services::{PaymentError, PaymentTrackingService};
use crate::state::AppState;

/// The sentence every clearance statement carries. User-facing Turkish lives in this
/// rendering layer, not in the domain crate; localization would select it here.
const CLEARANCE_NOTICE: &str = "Mevcut borç satıcıda kalır. Henüz tahakkuk etmemiş demirbaş \
taksitleri, tahakkuk tarihindeki kat malikine yazılır; ikinci bir yönetici \"satıcı öder\" talebini \
onaylamadıkça alıcı öder.";

/// Why a transfer with follow-up requests did not go through. Nothing was transferred.
#[derive(Debug)]
pub enum TransferFlowError {
    /// The seller-pays override request was rejected before the transfer.
    Override(FinanceError),
    /// The transfer itself failed.
    Transfer(PaymentError),
}

pub struct SaleClearanceService {
    state: AppState,
}

// Shown to the manager as they are; the cause stays in the server log.
const SPLIT_NOT_REQUESTED: &str = "Devir tamamlandı, ancak satış ayının aidat bölüşümü talebi KAYDEDİLEMEDİ. Aidat düzeltmelerinden yeniden oluşturun.";
const CAPITAL_TRANSFER_NOT_REQUESTED: &str = "Devir tamamlandı, ancak kalan demirbaş taksitlerinin sorumluluk devri talebi KAYDEDİLEMEDİ. Aidat düzeltmelerinden yeniden oluşturun.";

impl SaleClearanceService {
    pub fn new(state: &AppState) -> Self {
        Self {
            state: state.clone(),
        }
    }

    /// The statement for selling `unit_id` effective `effective_date`.
    pub async fn statement(
        &self,
        caller: &Caller,
        unit_id: &str,
        effective_date: NaiveDate,
    ) -> FinanceResult<SaleClearanceStatement> {
        let (unit, label, seller_name, debts, advance, sale_month_split) = {
            let inner = self.state.inner.read().await;
            let unit = find_unit(&inner, &caller.site_id, unit_id)?;
            let label = unit_label(&inner, &unit);
            let seller_name = unit
                .owner_user_id
                .as_deref()
                .and_then(|owner| inner.users.iter().find(|user| user.id == owner))
                .map(|user| user.full_name.clone());
            let seller_person = unit.owner_user_id.as_deref().and_then(|owner| {
                inner
                    .users
                    .iter()
                    .find(|user| user.id == owner)
                    .and_then(|user| user.person_id)
                    .or_else(|| owner.strip_prefix("person-").and_then(|n| n.parse().ok()))
            });
            let mut debts: Vec<ClearanceDebtItem> = inner
                .dues
                .iter()
                .filter(|due| {
                    crate::auth::same_id(&due.unit_id, &unit.id)
                        && due.debtor_type == crate::models::DebtorType::Owner
                        && due.status != crate::models::DebtStatus::Cancelled
                })
                .filter_map(|due| {
                    let principal = (due.principal_amount - due.paid_principal).max(Decimal::ZERO);
                    let fee = (due.delay_penalty - due.paid_penalty).max(Decimal::ZERO);
                    (principal + fee > Decimal::ZERO).then(|| ClearanceDebtItem {
                        due_id: due.id.clone(),
                        period: due.period.clone(),
                        period_status: period_status_of(&inner, &caller.site_id, &due.period),
                        expense_type: due.expense_type.as_str().to_string(),
                        due_date: due.due_date,
                        principal,
                        fee,
                        total: principal + fee,
                    })
                })
                .collect();
            debts.sort_by(|a, b| (a.due_date, &a.period).cmp(&(b.due_date, &b.period)));
            let mut advance = inner.advance_of(&unit.id, "OWNER");
            if let Some(person) = seller_person {
                advance += inner.held_advance_of(&unit.id, &person.to_string(), "OWNER");
            }
            let sale_month_split =
                preview_sale_month_split(&inner, &caller.site_id, &unit, effective_date);
            (unit, label, seller_name, debts, advance, sale_month_split)
        };
        let open_debt_principal: Decimal = debts.iter().map(|d| d.principal).sum();
        let open_debt_fee: Decimal = debts.iter().map(|d| d.fee).sum();
        let upcoming_installments = self
            .upcoming_installments(&caller.site_id, &unit.id)
            .await?;
        let upcoming_installments_total = upcoming_installments.iter().map(|i| i.amount).sum();
        let override_request = self.latest_override(&caller.site_id, &unit.id).await?;
        Ok(SaleClearanceStatement {
            site_id: caller.site_id.clone(),
            unit_id: unit.id,
            unit_label: label,
            seller_name,
            effective_date,
            open_debt_principal,
            open_debt_fee,
            open_debt_total: open_debt_principal + open_debt_fee,
            debts,
            advance,
            upcoming_installments,
            upcoming_installments_total,
            override_request,
            sale_month_split,
            notice: CLEARANCE_NOTICE.to_string(),
        })
    }

    /// The statement as a Turkish CSV document for the seller and the buyer, totals
    /// last. It starts with a byte-order mark so spreadsheets read the letters.
    pub fn render_csv(statement: &SaleClearanceStatement) -> String {
        let mut out =
            String::from("\u{feff}bölüm,açıklama,vade tarihi,anapara,gecikme bedeli,toplam\n");
        let mut row = |cells: [String; 6]| {
            out.push_str(&cells.map(|c| csv_cell(&c)).join(","));
            out.push('\n');
        };
        let text = |section: &str, value: String| {
            [
                section.to_string(),
                value,
                String::new(),
                String::new(),
                String::new(),
                String::new(),
            ]
        };
        row(text("Daire", statement.unit_label.clone()));
        row(text(
            "Satıcı",
            statement.seller_name.clone().unwrap_or_default(),
        ));
        row(text("Devir tarihi", csv_date(statement.effective_date)));
        for debt in &statement.debts {
            row([
                "Açık borç".to_string(),
                format!(
                    "{} ({})",
                    csv_period(&debt.period),
                    csv_expense_type(&debt.expense_type)
                ),
                csv_date(debt.due_date),
                debt.principal.to_string(),
                debt.fee.to_string(),
                debt.total.to_string(),
            ]);
        }
        row([
            "Açık borç toplamı".to_string(),
            "Satıcının açık borcu".to_string(),
            String::new(),
            statement.open_debt_principal.to_string(),
            statement.open_debt_fee.to_string(),
            statement.open_debt_total.to_string(),
        ]);
        row([
            "Avans".to_string(),
            "Satıcının avansı".to_string(),
            String::new(),
            String::new(),
            String::new(),
            statement.advance.to_string(),
        ]);
        for item in &statement.upcoming_installments {
            row([
                "Tahakkuk etmemiş".to_string(),
                format!(
                    "{} {}/{}. taksit",
                    item.project_title, item.installment_number, item.total_installments
                ),
                csv_date(item.due_date),
                item.amount.to_string(),
                String::new(),
                item.amount.to_string(),
            ]);
        }
        row([
            "Tahakkuk etmemiş toplamı".to_string(),
            "Henüz tahakkuk etmemiş demirbaş taksitleri".to_string(),
            String::new(),
            statement.upcoming_installments_total.to_string(),
            String::new(),
            statement.upcoming_installments_total.to_string(),
        ]);
        row(text("Not", statement.notice.clone()));
        out
    }

    /// The unit's share of every installment of an active project that is not accrued yet.
    async fn upcoming_installments(
        &self,
        site_id: &str,
        unit_id: &str,
    ) -> FinanceResult<Vec<ClearanceInstallment>> {
        let capital = CapitalProjectService::new(self.state.clone());
        let units: Vec<crate::models::IndependentUnit> = {
            let inner = self.state.inner.read().await;
            crate::services::finance_common::site_units(&inner, site_id)
                .cloned()
                .collect()
        };
        let Some(position) = units
            .iter()
            .position(|u| crate::auth::same_id(&u.id, unit_id))
        else {
            return Ok(Vec::new());
        };
        let mut items = Vec::new();
        for project in capital.list_projects(site_id).await {
            if project.status != crate::models::CapitalProjectStatus::Active {
                continue;
            }
            for installment in capital.list_installments(&project.id).await {
                if installment.is_accrued {
                    continue;
                }
                let shares = CapitalProjectService::apportion_to_units(
                    &project,
                    installment.installment_budget,
                    &units,
                )
                .map_err(|e| invalid(e.to_string()))?;
                items.push(ClearanceInstallment {
                    project_id: project.id.clone(),
                    project_title: project.title.clone(),
                    installment_number: installment.installment_number,
                    total_installments: installment.total_installments,
                    due_date: installment.due_date,
                    amount: shares.get(position).copied().unwrap_or(Decimal::ZERO),
                });
            }
        }
        items.sort_by(|a, b| {
            (a.due_date, &a.project_id, a.installment_number).cmp(&(
                b.due_date,
                &b.project_id,
                b.installment_number,
            ))
        });
        Ok(items)
    }

    async fn latest_override(
        &self,
        site_id: &str,
        unit_id: &str,
    ) -> FinanceResult<Option<SellerPaysOverride>> {
        let Some(pool) = self.state.db_pool() else {
            return Ok(None);
        };
        let (Ok(site), Ok(unit)) = (
            crate::db::require_id("site", site_id),
            crate::db::require_id("unit", unit_id),
        ) else {
            return Ok(None);
        };
        crate::db::sale_clearance_repository::latest_override_for_unit(pool, site, unit).await
    }

    /// Requests that the seller (the owner on record) pays the installments accruing after the
    /// sale to `req.buyer_person_id`. Pending until a different manager approves it.
    pub async fn request(
        &self,
        caller: &Caller,
        unit_id: &str,
        req: RequestSellerPaysOverrideRequest,
    ) -> FinanceResult<SellerPaysOverride> {
        self.create(caller, unit_id, None, req).await
    }

    /// Like [`Self::request`] for a transfer that already ran, so the seller is named
    /// explicitly instead of read from the unit.
    pub async fn request_for_seller(
        &self,
        caller: &Caller,
        unit_id: &str,
        seller_person_id: i64,
        req: RequestSellerPaysOverrideRequest,
    ) -> FinanceResult<SellerPaysOverride> {
        self.create(caller, unit_id, Some(seller_person_id), req)
            .await
    }

    /// Removes a request that was only just created, when the sale it belongs to did not
    /// go through. Only a still-pending request is removed.
    pub async fn discard_pending(&self, caller: &Caller, id: i64) -> FinanceResult<()> {
        let site = parse_id("site", &caller.site_id)?;
        let pool = self
            .state
            .pool
            .as_ref()
            .ok_or_else(|| FinanceError::Unavailable("Database unavailable".into()))?;
        crate::db::sale_clearance_repository::discard_pending_override(pool, site, id).await
    }

    /// Transfers the unit and runs the follow-up requests of the sale (the mid-month split
    /// and the seller-pays override).
    ///
    /// The override request is validated and stored first. It is inert while pending, so
    /// a rejected request (a duplicate, a short reason) stops the sale before the owner
    /// changes, and a failed transfer discards the request again. After the transfer the
    /// split is best effort: its failure is reported in `warnings` and never turns the
    /// completed transfer into an error.
    pub async fn transfer_with_follow_ups(
        &self,
        caller: &Caller,
        payload: TransferOwnershipRequest,
        override_reason: Option<String>,
    ) -> Result<TransferOwnershipResponse, TransferFlowError> {
        let occupancy = OccupancyService::new(self.state.clone());
        // Who sells, and whether the seller lives in the unit, is known only before the transfer.
        let seller = occupancy
            .seller_before_transfer(&caller.site_id, &payload.unit_id)
            .await;
        let transfer_date = match payload.transfer_date {
            Some(date) => date,
            None => occupancy.site_today(&caller.site_id).await,
        };
        let buyer = payload.new_owner_person_id;
        let moves_in = payload.new_owner_moves_in;
        let unit_ref = payload.unit_id.clone();

        if override_reason.is_some() && seller.is_none() {
            return Err(TransferFlowError::Override(invalid(
                "A seller-pays override needs an existing seller on the unit",
            )));
        }
        let mut requested = None;
        if let (Some(seller), Some(buyer), Some(reason)) = (seller, buyer, override_reason) {
            requested = Some(
                self.request_for_seller(
                    caller,
                    &unit_ref,
                    seller.person_id,
                    RequestSellerPaysOverrideRequest {
                        buyer_person_id: buyer,
                        transfer_date,
                        reason,
                    },
                )
                .await
                .map_err(TransferFlowError::Override)?,
            );
        }

        let transferred = PaymentTrackingService::new(self.state.clone())
            .transfer_ownership(payload)
            .await;
        let mut response = match transferred {
            Ok(response) => response,
            Err(message) => {
                if let Some(request) = &requested {
                    if let Err(error) = self.discard_pending(caller, request.id).await {
                        tracing::warn!(
                            override_id = request.id,
                            %error,
                            "could not discard the seller-pays override of a failed transfer"
                        );
                    }
                }
                return Err(TransferFlowError::Transfer(message));
            }
        };
        response.seller_pays_override = requested;

        if let (Some(seller), Some(buyer)) = (seller, buyer) {
            if seller.owner_occupied && moves_in {
                match occupancy
                    .request_sale_split(caller, &unit_ref, seller.person_id, buyer, transfer_date)
                    .await
                {
                    Ok(Some(correction)) => response.correction_requests.push(correction),
                    Ok(None) => {}
                    Err(error) => {
                        tracing::warn!(%error, "the sale split request failed after the transfer");
                        response.warnings.push(SPLIT_NOT_REQUESTED.to_string());
                    }
                }
            }
            match self
                .request_capital_transfer_after_sale(
                    caller,
                    &unit_ref,
                    seller.person_id,
                    buyer,
                    transfer_date,
                )
                .await
            {
                Ok(transfers) => response.correction_requests.extend(transfers),
                Err(error) => {
                    tracing::warn!(%error, "capital installment responsibility transfer failed after the sale");
                    response
                        .warnings
                        .push(CAPITAL_TRANSFER_NOT_REQUESTED.to_string());
                }
            }
        }
        Ok(response)
    }

    /// EC-8 / RS-2: capital installments accrued after `transfer_date` and billed to the seller
    /// move to the buyer by responsibility transfer, unless a seller-pays override was approved.
    pub async fn request_capital_transfer_after_sale(
        &self,
        caller: &Caller,
        unit_id: &str,
        seller_person_id: i64,
        buyer_person_id: i64,
        transfer_date: NaiveDate,
    ) -> FinanceResult<Vec<crate::models::AccrualCorrection>> {
        if let (Some(pool), Some(unit_num)) = (
            self.state.db_pool(),
            crate::services::occupancy_service::parse_unit_id(unit_id),
        ) {
            if let Ok(client) = pool.get().await {
                if let Ok(Some(approved_seller)) = approved_seller_for_unit(&client, unit_num).await
                {
                    if approved_seller == seller_person_id {
                        return Ok(Vec::new());
                    }
                }
            }
        }
        let unit_key = crate::services::occupancy_service::parse_unit_id(unit_id)
            .map(|id| id.to_string())
            .unwrap_or_else(|| unit_id.to_string());
        let dues: Vec<crate::models::DuesLiability> = {
            let inner = self.state.inner.read().await;
            inner
                .dues
                .iter()
                .filter(|due| {
                    let accrued_after_transfer = inner.dues_created_at.get(&due.id).map_or(
                        due.due_date > transfer_date,
                        |created_at| {
                            crate::services::finance_common::local_date(
                                &inner,
                                &caller.site_id,
                                *created_at,
                            ) > transfer_date
                        },
                    );
                    crate::auth::same_id(&due.unit_id, &unit_key)
                        && due.expense_type == crate::models::ExpenseType::CapitalDues
                        && due.debtor_type == crate::models::DebtorType::Owner
                        && due.status != crate::models::DebtStatus::Cancelled
                        && accrued_after_transfer
                        && due
                            .liable_person_id
                            .is_none_or(|person| person == seller_person_id)
                })
                .cloned()
                .collect()
        };
        if dues.is_empty() {
            return Ok(Vec::new());
        }
        let correction_service =
            crate::services::correction_service::CorrectionService::new(&self.state);
        let reason = format!(
            "Capital installment responsibility transfer after sale effective {}",
            transfer_date
        );
        let mut results = Vec::new();
        for due in dues {
            let request = crate::models::RequestCorrectionRequest {
                due_id: due.id.clone(),
                kind: crate::models::CORRECTION_RESPONSIBILITY_TRANSFER.to_string(),
                amount: None,
                due_date: None,
                debtor_type: None,
                replacement_shares: vec![crate::models::CorrectionReplacementShare {
                    debtor_type: crate::models::DebtorType::Owner,
                    amount: due.principal_amount,
                    liable_person_id: Some(buyer_person_id),
                    due_date: Some(due.due_date),
                }],
                reason: reason.clone(),
            };
            match correction_service.request(caller, request).await {
                Ok(correction) => results.push(correction),
                Err(error) => {
                    let inner = self.state.inner.read().await;
                    if let Some(existing) = inner
                        .finance
                        .corrections
                        .iter()
                        .find(|c| {
                            c.status == crate::models::REQUEST_PENDING
                                && crate::auth::same_id(&c.due_id, &due.id)
                        })
                        .cloned()
                    {
                        results.push(existing);
                    } else {
                        return Err(error);
                    }
                }
            }
        }
        Ok(results)
    }

    async fn create(
        &self,
        caller: &Caller,
        unit_id: &str,
        seller: Option<i64>,
        req: RequestSellerPaysOverrideRequest,
    ) -> FinanceResult<SellerPaysOverride> {
        let reason = req.reason.trim().to_string();
        if reason.chars().count() < 5 {
            return Err(invalid("A reason of at least 5 characters is required"));
        }
        let site = parse_id("site", &caller.site_id)?;
        let unit = parse_id("unit", unit_id)?;
        let pool = self
            .state
            .pool
            .as_ref()
            .ok_or_else(|| FinanceError::Unavailable("Database unavailable".into()))?;
        crate::db::sale_clearance_repository::create_override(
            pool,
            site,
            unit,
            seller,
            req.buyer_person_id,
            req.transfer_date,
            &reason,
            &caller.actor(),
        )
        .await
    }

    /// Every override request of the caller's site, newest first.
    pub async fn list(&self, caller: &Caller) -> FinanceResult<Vec<SellerPaysOverride>> {
        let site = parse_id("site", &caller.site_id)?;
        let pool = self
            .state
            .pool
            .as_ref()
            .ok_or_else(|| FinanceError::Unavailable("Database unavailable".into()))?;
        crate::db::sale_clearance_repository::list_overrides(pool, site).await
    }

    /// Approves or rejects a pending request. The approver must differ from the requester.
    pub async fn decide(
        &self,
        caller: &Caller,
        override_id: i64,
        decision: DecideSellerPaysOverrideRequest,
    ) -> FinanceResult<SellerPaysOverride> {
        if override_id <= 0 {
            return Err(invalid("override id must be positive"));
        }
        let note = decision
            .note
            .as_deref()
            .map(str::trim)
            .filter(|n| !n.is_empty())
            .map(str::to_string);
        let site = parse_id("site", &caller.site_id)?;
        let pool = self
            .state
            .pool
            .as_ref()
            .ok_or_else(|| FinanceError::Unavailable("Database unavailable".into()))?;
        crate::db::sale_clearance_repository::decide_override(
            pool,
            site,
            override_id,
            decision.approve,
            &caller.actor(),
            note.as_deref(),
            same_actor,
        )
        .await
    }
}

fn csv_date(date: NaiveDate) -> String {
    date.format("%d.%m.%Y").to_string()
}

/// "Kasım 2026" for a period key; other period texts are kept as they are.
fn csv_period(period: &str) -> String {
    BillingPeriod::parse(period).map_or_else(|_| period.to_string(), |p| p.label())
}

fn csv_expense_type(expense_type: &str) -> &'static str {
    match ExpenseType::from_str_loose(expense_type) {
        ExpenseType::OperationalDues => "Aidat",
        ExpenseType::CapitalDues => "Demirbaş",
    }
}

fn preview_sale_month_split(
    inner: &crate::state::AppStateInner,
    site_id: &str,
    unit: &crate::models::IndependentUnit,
    effective_date: NaiveDate,
) -> Option<crate::models::SaleMonthSplitPreview> {
    use crate::models::{DebtStatus, DebtorType, OccupancyHistoryItem};
    use crate::services::occupancy_service::accrual_shares;
    use crate::services::supplementary_charge_service::billed_period;
    use chrono::{Datelike, Months};

    if effective_date.day() <= 1 {
        return None;
    }
    let proration_enabled = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, site_id))
        .is_some_and(|site| site.proration_enabled);
    if !proration_enabled {
        return None;
    }
    let history = inner.unit_occupancies.get(&unit.id)?;
    let has_active_tenant = history
        .iter()
        .any(|h| h.role == DebtorType::Tenant && h.is_active && h.end_date.is_none());
    if has_active_tenant {
        return None;
    }
    let effective_str = effective_date.format("%Y-%m-%d").to_string();
    let seller_idx = history.iter().position(|h| {
        h.role == DebtorType::Owner
            && h.is_active
            && h.end_date.is_none()
            && NaiveDate::parse_from_str(&h.start_date, "%Y-%m-%d")
                .is_ok_and(|start| start < effective_date)
    })?;
    let period = BillingPeriod::of_date(effective_date);
    let accrued: Decimal = inner
        .dues
        .iter()
        .filter(|due| {
            crate::auth::same_id(&due.unit_id, &unit.id)
                && billed_period(inner, due) == Some(period)
                && due.expense_type == ExpenseType::OperationalDues
                && due.status != DebtStatus::Cancelled
        })
        .map(|due| due.principal_amount)
        .sum();
    if accrued <= Decimal::ZERO {
        return None;
    }
    let seller_person_id = history[seller_idx].person_id;
    let seller_person_opt = (seller_person_id > 0).then_some(seller_person_id);
    let buyer_sentinel = if seller_person_id == i64::MAX {
        i64::MAX - 1
    } else {
        i64::MAX
    };
    let mut simulated = history.clone();
    simulated[seller_idx].end_date = Some(effective_str.clone());
    let mut buyer = simulated[seller_idx].clone();
    buyer.id = 0;
    buyer.person_id = buyer_sentinel;
    buyer.start_date = effective_str;
    buyer.end_date = None;
    simulated.push(buyer);

    let shares = accrual_shares(
        accrued,
        period,
        unit.created_on,
        &simulated,
        true,
        period.first_day(),
    );
    let old_owner_amount = shares
        .iter()
        .find(|(role, _, person)| *role == DebtorType::Owner && *person == seller_person_opt)
        .map(|(_, amount, _)| *amount)?;
    let new_owner_amount = shares
        .iter()
        .find(|(role, _, person)| *role == DebtorType::Owner && *person == Some(buyer_sentinel))
        .map(|(_, amount, _)| *amount)?;
    if old_owner_amount <= Decimal::ZERO || new_owner_amount <= Decimal::ZERO {
        return None;
    }
    let period_start = period.first_day();
    let period_end = period_start
        .checked_add_months(Months::new(1))?
        .pred_opt()?;
    let mut charge_start = unit.created_on.unwrap_or(period_start).max(period_start);
    let parsed_starts: Vec<(DebtorType, NaiveDate)> = simulated
        .iter()
        .filter_map(|item: &OccupancyHistoryItem| {
            let start = NaiveDate::parse_from_str(&item.start_date, "%Y-%m-%d").ok()?;
            Some((item.role, start))
        })
        .collect();
    if let Some(earliest) = parsed_starts.iter().map(|(_, s)| *s).min() {
        let owner_opens = parsed_starts
            .iter()
            .any(|(role, s)| *s == earliest && *role == DebtorType::Owner);
        if owner_opens {
            charge_start = charge_start.max(earliest);
        }
    }
    let old_owner_days = (effective_date - charge_start).num_days().max(0);
    let new_owner_days = (period_end - effective_date).num_days() + 1;
    if old_owner_days <= 0 || new_owner_days <= 0 {
        return None;
    }
    Some(crate::models::SaleMonthSplitPreview {
        period: period.key(),
        total_amount: old_owner_amount + new_owner_amount,
        old_owner_amount,
        new_owner_amount,
        old_owner_days,
        new_owner_days,
    })
}

fn parse_id(kind: &str, raw: &str) -> FinanceResult<i64> {
    crate::db::require_id(kind, raw).map_err(invalid)
}
