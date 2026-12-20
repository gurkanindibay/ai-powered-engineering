use rust_decimal::Decimal;
use tracing::info;

use crate::db::capital_project_repository as repo;
use crate::models::{
    AccrueInstallmentResponse, AllocationBasis, CapitalContractorDisbursement, CapitalProject,
    CapitalProjectCategory, CapitalProjectInstallment, CapitalProjectStatus,
    CreateCapitalProjectRequest, DebtStatus, DebtorType, DisbursementMethod, DuesLiability,
    ExpenseType, RecordDisbursementRequest, UnitCapitalShareSummary,
};
use crate::state::AppState;

/// Errors produced by capital project operations.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum CapitalProjectError {
    #[error("{0}")]
    Invalid(String),
    #[error("{0}")]
    NotFound(String),
    #[error("{0}")]
    Conflict(String),
    #[error("{0}")]
    Unavailable(String),
}

fn map_repo_err(err: repo::CapitalProjectDbError) -> CapitalProjectError {
    match err {
        repo::CapitalProjectDbError::Invalid(m) => CapitalProjectError::Invalid(m),
        repo::CapitalProjectDbError::NotFound(m) => CapitalProjectError::NotFound(m),
        repo::CapitalProjectDbError::Conflict(m) => CapitalProjectError::Conflict(m),
        repo::CapitalProjectDbError::Unavailable(m) => CapitalProjectError::Unavailable(m),
    }
}

#[derive(Clone)]
pub struct CapitalProjectService {
    state: AppState,
}

impl CapitalProjectService {
    pub fn new(state: AppState) -> Self {
        Self { state }
    }

    /// Creates a new Capital Project with optional installment scheduling.
    pub async fn create_project(
        &self,
        req: CreateCapitalProjectRequest,
    ) -> Result<CapitalProject, CapitalProjectError> {
        self.create_project_as(req, None).await
    }

    /// Creates a project recording the authenticated `actor` (user id) as `created_by`.
    pub async fn create_project_as(
        &self,
        req: CreateCapitalProjectRequest,
        actor: Option<&str>,
    ) -> Result<CapitalProject, CapitalProjectError> {
        if req.title.trim().is_empty() {
            return Err(CapitalProjectError::Invalid(
                "Proje başlığı boş olamaz.".to_string(),
            ));
        }
        if req.total_budget <= Decimal::ZERO {
            return Err(CapitalProjectError::Invalid(
                "Toplam proje bütçesi sıfırdan büyük olmalıdır.".to_string(),
            ));
        }

        let site_id = req.site_id.clone().unwrap_or_default();
        let category = req.category.unwrap_or(CapitalProjectCategory::Elevator);
        let allocation_basis = req.allocation_basis.unwrap_or(AllocationBasis::ByLandShare);
        let target_start_date = match req.target_start_date {
            Some(date) => date,
            None => {
                crate::services::finance_common::site_today_in_state(&self.state, &site_id).await
            }
        };

        let project_id_str: String;
        let now = crate::e2e_clock::now_utc();

        // 1. Database persistence if pool is present
        let db_id = if let Some(pool) = &self.state.pool {
            let site_num =
                crate::db::require_id("entity", &site_id).map_err(CapitalProjectError::Invalid)?;
            repo::insert_project_in_db(
                pool,
                site_num,
                &req,
                category,
                allocation_basis,
                target_start_date,
                now,
                actor.and_then(crate::db::parse_id_to_i64),
            )
            .await
            .map_err(map_repo_err)?
        } else {
            None
        };
        if let Some(id) = db_id {
            project_id_str = id;
        } else {
            let inner = self.state.inner.read().await;
            let max_id = inner
                .capital_projects
                .iter()
                .filter_map(|p| crate::db::parse_id_to_i64(&p.id))
                .max()
                .unwrap_or(0);
            project_id_str = (max_id + 1).to_string();
        }

        let total_units_count: i64;
        {
            let inner = self.state.inner.read().await;
            total_units_count = inner.units.iter().filter(|u| u.site_id == site_id).count() as i64;
        }

        let mut installments_count = 0i64;
        let mut created_installments = Vec::new();

        if let Some(installment_items) = req.installments {
            installments_count = installment_items.len() as i64;
            let total_count = installments_count as i32;

            for item in installment_items {
                let pct = item.percentage.unwrap_or_else(|| {
                    if total_count > 0 {
                        Decimal::from(100) / Decimal::from(total_count)
                    } else {
                        Decimal::from(100)
                    }
                });

                let mut inst_id = if let Some(pool) = &self.state.pool {
                    repo::upsert_installment_in_db(
                        pool,
                        &site_id,
                        &project_id_str,
                        item.installment_number,
                        total_count,
                        item.due_date,
                        item.installment_budget,
                        pct,
                        now,
                    )
                    .await
                    .map_err(map_repo_err)?
                    .unwrap_or_default()
                } else {
                    String::new()
                };

                if inst_id.is_empty() {
                    let inner = self.state.inner.read().await;
                    let max_inst = inner
                        .capital_installments
                        .iter()
                        .filter_map(|i| crate::db::parse_id_to_i64(&i.id))
                        .max()
                        .unwrap_or(0);
                    inst_id = (max_inst + 1 + created_installments.len() as i64).to_string();
                }

                let installment = CapitalProjectInstallment {
                    id: inst_id,
                    project_id: project_id_str.clone(),
                    installment_number: item.installment_number,
                    total_installments: total_count,
                    due_date: item.due_date,
                    installment_budget: item.installment_budget,
                    percentage: pct,
                    is_accrued: false,
                    accrued_at: None,
                    created_at: Some(now),
                };

                created_installments.push(installment);
            }
        }

        let project = CapitalProject {
            id: project_id_str.clone(),
            site_id,
            title: req.title,
            category,
            description: req.description,
            total_budget: req.total_budget,
            allocation_basis,
            target_start_date,
            target_completion_date: req.target_completion_date,
            contractor_name: req.contractor_name,
            contractor_tax_no: req.contractor_tax_no,
            contractor_iban: req.contractor_iban,
            contract_amount: req.contract_amount,
            status: CapitalProjectStatus::Active,
            collected_amount: Decimal::ZERO,
            disbursed_amount: Decimal::ZERO,
            remaining_fund_balance: Decimal::ZERO,
            total_units_count: if total_units_count > 0 {
                total_units_count
            } else {
                12
            },
            installments_count,
            created_at: Some(now),
            created_by: actor.map(str::to_string),
        };

        // Update in-memory state
        {
            let mut inner = self.state.inner.write().await;
            inner.capital_projects.push(project.clone());
            for inst in created_installments {
                inner.capital_installments.push(inst);
            }
        }

        info!(
            "Created CapitalProject: {} (Budget: ₺{})",
            project.title, project.total_budget
        );
        Ok(project)
    }

    /// Lists all capital projects for a site with live collected & disbursed balances.
    pub async fn list_projects(&self, site_id: &str) -> Vec<CapitalProject> {
        // 1. Try DB query
        let mut projects = if let Some(pool) = &self.state.pool {
            repo::list_projects_in_db(pool, site_id).await
        } else {
            Vec::new()
        };

        // 2. If DB was empty or unavailable, pull from memory
        if projects.is_empty() {
            let inner = self.state.inner.read().await;
            for p in &inner.capital_projects {
                if site_id.is_empty() || p.site_id == site_id {
                    let mut proj_copy = p.clone();

                    // Calculate live collected from dues in memory
                    let collected: Decimal = inner
                        .dues
                        .iter()
                        .filter(|d| {
                            (d.status == DebtStatus::Paid)
                                && (d.period.contains(&p.title)
                                    || d.period.contains("Demirbaş")
                                    || d.period.contains("Asansör"))
                        })
                        .map(|d| d.principal_amount)
                        .sum();

                    let disbursed: Decimal = inner
                        .capital_disbursements
                        .iter()
                        .filter(|cd| cd.project_id == p.id)
                        .map(|cd| cd.amount)
                        .sum();

                    if collected > Decimal::ZERO {
                        proj_copy.collected_amount = collected;
                    }
                    if disbursed > Decimal::ZERO {
                        proj_copy.disbursed_amount = disbursed;
                    }
                    proj_copy.remaining_fund_balance =
                        proj_copy.collected_amount - proj_copy.disbursed_amount;
                    projects.push(proj_copy);
                }
            }
        }

        projects
    }

    /// Retrieves a single capital project by ID.
    pub async fn get_project(&self, project_id: &str) -> Option<CapitalProject> {
        let projects = self.list_projects("").await;
        projects.into_iter().find(|p| p.id == project_id)
    }

    /// Lists installments for a specific capital project.
    pub async fn list_installments(&self, project_id: &str) -> Vec<CapitalProjectInstallment> {
        let mut list = if let Some(pool) = &self.state.pool {
            repo::list_installments_in_db(pool, project_id).await
        } else {
            Vec::new()
        };

        if list.is_empty() {
            let inner = self.state.inner.read().await;
            list = inner
                .capital_installments
                .iter()
                .filter(|inst| inst.project_id == project_id)
                .cloned()
                .collect();
        }

        list
    }

    /// Accrues an installment, generating `dues_liabilities` records strictly for `OWNER`.
    /// Guarantees zero-cent drift ($\sum \text{shares} \equiv \text{budget}$).
    pub async fn accrue_installment(
        &self,
        project_id: &str,
        installment_number: i32,
    ) -> Result<AccrueInstallmentResponse, CapitalProjectError> {
        let project = self.get_project(project_id).await.ok_or_else(|| {
            CapitalProjectError::NotFound("Demirbaş projesi bulunamadı.".to_string())
        })?;

        let mut installments = self.list_installments(project_id).await;
        let installment = installments
            .iter_mut()
            .find(|inst| inst.installment_number == installment_number)
            .ok_or_else(|| {
                CapitalProjectError::NotFound(format!(
                    "{}. taksit planı bulunamadı.",
                    installment_number
                ))
            })?;

        if installment.is_accrued {
            return Err(CapitalProjectError::Conflict(format!(
                "{}. taksit daha önce tahakkuk ettirilmiş. Mükerrer tahakkuk engellendi.",
                installment_number
            )));
        }

        // Only the project's own site: `inner.units` holds every tenant's units.
        let site_units = self.site_units(&project.site_id).await;
        if site_units.is_empty() {
            return Err(CapitalProjectError::Invalid(
                "Sitede kayıtlı bağımsız bölüm (daire) bulunamadı.".to_string(),
            ));
        }

        let installment_budget = installment.installment_budget;
        // Shares sum exactly to the installment budget (largest remainder).
        let shares = Self::apportion_to_units(&project, installment_budget, &site_units)?;
        let unit_shares: Vec<(&crate::models::IndependentUnit, Decimal)> =
            site_units.iter().zip(shares).collect();

        let period_name = format!(
            "{}: Taksit {}/{}",
            project.title, installment.installment_number, installment.total_installments
        );
        let now = crate::e2e_clock::now_utc();
        let mut charged_units_count = unit_shares.len() as i64;
        let mut persisted_dues = Vec::new();

        // Persist the accrual under the project's tenant so row-level security
        // applies to both the project and its generated liabilities.
        if let Some(pool) = &self.state.pool {
            let p_id = crate::db::require_id("capital project", project_id)
                .map_err(CapitalProjectError::Invalid)?;
            let installment_id =
                crate::db::require_id("capital project installment", &installment.id)
                    .map_err(CapitalProjectError::Invalid)?;
            let site_num = crate::db::require_id("site", &project.site_id)
                .map_err(CapitalProjectError::Invalid)?;
            let (dues, count) = repo::accrue_installment_in_db(
                pool,
                site_num,
                p_id,
                installment_id,
                installment_number,
                installment.due_date,
                &period_name,
                now,
                |db_land_shares| {
                    Self::apportion_by_land_shares(&project, installment_budget, db_land_shares)
                        .map_err(|e| e.to_string())
                },
            )
            .await
            .map_err(map_repo_err)?;
            persisted_dues = dues;
            charged_units_count = count;
        }

        // Also update memory state
        {
            let mut inner = self.state.inner.write().await;
            if persisted_dues.is_empty() {
                let mut next_due = inner
                    .dues
                    .iter()
                    .filter_map(|d| crate::db::parse_id_to_i64(&d.id))
                    .max()
                    .unwrap_or(0);
                for (unit, share) in &unit_shares {
                    next_due += 1;
                    let due_id = next_due.to_string();
                    let liable_person_id = unit.owner_user_id.as_deref().and_then(|id| {
                        inner
                            .users
                            .iter()
                            .find(|u| u.id == id)
                            .and_then(|u| u.person_id)
                            .or_else(|| {
                                id.strip_prefix("person-")
                                    .and_then(|s| s.parse::<i64>().ok())
                            })
                    });
                    inner.dues.push(DuesLiability {
                        id: due_id,
                        unit_id: unit.id.clone(),
                        period: period_name.clone(),
                        principal_amount: *share,
                        delay_penalty: Decimal::ZERO,
                        total_amount: *share,
                        due_date: installment.due_date,
                        status: DebtStatus::Pending,
                        paid_principal: Decimal::ZERO,
                        paid_penalty: Decimal::ZERO,
                        debtor_type: DebtorType::Owner,
                        expense_type: ExpenseType::CapitalDues,
                        penalty_accrued_through: None,
                        grace_days: 0,
                        effective_due_date: None,
                        liable_person_id,
                    });
                }
            } else {
                inner.dues.extend(persisted_dues);
            }

            if let Some(inst) = inner
                .capital_installments
                .iter_mut()
                .find(|i| i.project_id == project_id && i.installment_number == installment_number)
            {
                inst.is_accrued = true;
                inst.accrued_at = Some(now);
            }
        }

        info!(
            "Accrued Installment {}/{} for Project '{}': ₺{} across {} units",
            installment_number,
            installment.total_installments,
            project.title,
            installment_budget,
            charged_units_count
        );
        // Owners' advances settle the new installment dues of this site only.
        if let Err(e) = crate::services::advance_offset_service::settle_advances(
            &self.state,
            crate::services::advance_offset_service::OffsetScope::Site(&project.site_id),
        )
        .await
        {
            tracing::error!("Advance offset after installment accrual: {}", e);
        }

        Ok(AccrueInstallmentResponse {
            success: true,
            message: format!(
                "₺{:.2} tutarındaki {}. taksit tüm kat maliklerine başarıyla tahakkuk ettirildi.",
                installment_budget, installment_number
            ),
            project_id: project_id.to_string(),
            installment_number,
            total_accrued_amount: installment_budget,
            charged_units_count,
            accrued_at: now,
        })
    }

    /// Accrues every installment of an active project whose due date has arrived
    /// in the site's local calendar (SPEC EPIC-10 STORY-10-02). Idempotent: an
    /// installment already accrued (manually or by an earlier pass) is skipped,
    /// so the scheduler, a restart and the manual trigger never double-charge.
    /// Returns the number of installments accrued by this pass.
    pub async fn accrue_due_installments(&self) -> usize {
        let projects: Vec<CapitalProject> = {
            let inner = self.state.inner.read().await;
            inner
                .capital_projects
                .iter()
                .filter(|p| p.status == CapitalProjectStatus::Active)
                .cloned()
                .collect()
        };
        let mut accrued = 0;
        for project in projects {
            let today =
                crate::services::finance_common::site_today_in_state(&self.state, &project.site_id)
                    .await;
            for installment in self.list_installments(&project.id).await {
                if installment.is_accrued || installment.due_date > today {
                    continue;
                }
                match self
                    .accrue_installment(&project.id, installment.installment_number)
                    .await
                {
                    Ok(_) => accrued += 1,
                    // Accrued concurrently by the manual trigger: nothing to do.
                    Err(CapitalProjectError::Conflict(_)) => {}
                    Err(e) => tracing::warn!(
                        project = %project.id,
                        installment = installment.installment_number,
                        "[Scheduler] Capital installment accrual failed: {}",
                        e
                    ),
                }
            }
        }
        accrued
    }

    /// Audit report of one project: schedule, disbursements and recorded actors.
    pub async fn audit_report(
        &self,
        project: CapitalProject,
    ) -> crate::models::CapitalProjectAuditReport {
        let installments = self.list_installments(&project.id).await;
        let disbursements = self.list_disbursements(&project.id).await;
        crate::models::CapitalProjectAuditReport {
            project,
            installments,
            disbursements,
            generated_at: crate::e2e_clock::now_utc(),
        }
    }

    /// Renders the audit report as CSV (one row per record, `section` column).
    pub fn audit_report_csv(report: &crate::models::CapitalProjectAuditReport) -> String {
        fn cell(value: &str) -> String {
            // Neutralise spreadsheet formula injection, then quote.
            let guarded = if value.starts_with(['=', '+', '-', '@']) {
                format!("'{value}")
            } else {
                value.to_string()
            };
            format!("\"{}\"", guarded.replace('"', "\"\""))
        }
        let opt = |v: &Option<String>| v.clone().unwrap_or_default();
        let mut out = String::from("section,reference,description,amount,date,actor,status\n");
        let p = &report.project;
        out.push_str(&format!(
            "project,{},{},{},{},{},{:?}\n",
            cell(&p.id),
            cell(&p.title),
            p.total_budget,
            p.created_at.map(|d| d.to_rfc3339()).unwrap_or_default(),
            cell(&opt(&p.created_by)),
            p.status
        ));
        for i in &report.installments {
            out.push_str(&format!(
                "installment,{},{},{},{},,{}\n",
                cell(&i.installment_number.to_string()),
                cell(&format!(
                    "Installment {}/{}",
                    i.installment_number, i.total_installments
                )),
                i.installment_budget,
                i.due_date,
                if i.is_accrued { "ACCRUED" } else { "PENDING" }
            ));
        }
        for d in &report.disbursements {
            out.push_str(&format!(
                "disbursement,{},{},{},{},{},\n",
                cell(&d.id),
                cell(&format!("{} -> {}", d.milestone_name, d.recipient_name)),
                d.amount,
                d.disbursement_date,
                cell(&opt(&d.authorized_by))
            ));
        }
        out
    }

    /// Units belonging to `site_id`.
    async fn site_units(&self, site_id: &str) -> Vec<crate::models::IndependentUnit> {
        let inner = self.state.inner.read().await;
        inner
            .units
            .iter()
            .filter(|u| u.site_id == site_id)
            .cloned()
            .collect()
    }

    /// Splits `amount` across `units` per the project's allocation basis
    /// (equal per unit, or KMK 20/a land share). Shares always sum exactly to
    /// `amount`; when no unit has a land share the split is equal.
    pub fn apportion_to_units(
        project: &CapitalProject,
        amount: Decimal,
        units: &[crate::models::IndependentUnit],
    ) -> Result<Vec<Decimal>, CapitalProjectError> {
        let land_shares: Vec<i32> = units.iter().map(|unit| unit.land_share).collect();
        Self::apportion_by_land_shares(project, amount, &land_shares)
            .map_err(|e| CapitalProjectError::Invalid(e.to_string()))
    }

    fn apportion_by_land_shares(
        project: &CapitalProject,
        amount: Decimal,
        land_shares: &[i32],
    ) -> Result<Vec<Decimal>, &'static str> {
        let weights: Vec<u64> = match project.allocation_basis {
            AllocationBasis::EqualPerUnit => vec![1; land_shares.len()],
            AllocationBasis::ByLandShare => land_shares
                .iter()
                .map(|land_share| {
                    u64::try_from(*land_share)
                        .map_err(|_| "Bağımsız bölüm için arsa payı negatif olamaz.")
                })
                .collect::<Result<_, _>>()?,
        };
        crate::domain::apportion(amount, &weights).map_err(|_| "Taksit payları hesaplanamadı.")
    }

    /// Records a contractor progress payment (hakediş).
    pub async fn record_disbursement(
        &self,
        project_id: &str,
        site_id: &str,
        req: RecordDisbursementRequest,
    ) -> Result<CapitalContractorDisbursement, CapitalProjectError> {
        self.record_disbursement_as(project_id, site_id, req, None)
            .await
    }

    /// Records a disbursement with the authenticated `actor` (user id) as `authorized_by`.
    pub async fn record_disbursement_as(
        &self,
        project_id: &str,
        site_id: &str,
        req: RecordDisbursementRequest,
        actor: Option<&str>,
    ) -> Result<CapitalContractorDisbursement, CapitalProjectError> {
        if req.amount <= Decimal::ZERO {
            return Err(CapitalProjectError::Invalid(
                "Hakediş tutarı sıfırdan büyük olmalıdır.".to_string(),
            ));
        }
        if req.recipient_name.trim().is_empty() {
            return Err(CapitalProjectError::Invalid(
                "Alıcı/Müteahhit unvanı boş olamaz.".to_string(),
            ));
        }
        if req.recipient_iban.trim().is_empty() {
            return Err(CapitalProjectError::Invalid(
                "Alıcı IBAN bilgisi boş olamaz.".to_string(),
            ));
        }

        let disbursement_date = match req.disbursement_date {
            Some(date) => date,
            None => {
                crate::services::finance_common::site_today_in_state(&self.state, site_id).await
            }
        };
        let disbursement_method = req
            .disbursement_method
            .unwrap_or(DisbursementMethod::BankTransfer);
        let now = crate::e2e_clock::now_utc();
        // Serialize disbursements per project and compare the requested amount
        // with collected principal before writing the contractor ledger row.
        let mut dis_id = if let Some(pool) = &self.state.pool {
            let p_id = crate::db::require_id("capital project", project_id)
                .map_err(CapitalProjectError::Invalid)?;
            let site_num =
                crate::db::require_id("site", site_id).map_err(CapitalProjectError::Invalid)?;
            repo::record_disbursement_in_db(
                pool,
                site_num,
                p_id,
                &req,
                disbursement_date,
                disbursement_method,
                now,
                actor.and_then(crate::db::parse_id_to_i64),
            )
            .await
            .map_err(map_repo_err)?
        } else {
            String::new()
        };

        if dis_id.is_empty() {
            let inner = self.state.inner.read().await;
            let max_id = inner
                .capital_disbursements
                .iter()
                .filter_map(|d| crate::db::parse_id_to_i64(&d.id))
                .max()
                .unwrap_or(0);
            dis_id = (max_id + 1).to_string();
        }

        let disbursement = CapitalContractorDisbursement {
            id: dis_id,
            project_id: project_id.to_string(),
            milestone_name: req.milestone_name,
            invoice_number: req.invoice_number,
            amount: req.amount,
            disbursement_date,
            recipient_name: req.recipient_name,
            recipient_iban: req.recipient_iban,
            payment_reference: req.payment_reference,
            disbursement_method,
            notes: req.notes,
            created_at: Some(now),
            authorized_by: actor.map(str::to_string),
        };

        // Update memory state
        {
            let mut inner = self.state.inner.write().await;
            if self.state.pool.is_none() {
                let project = inner
                    .capital_projects
                    .iter()
                    .find(|project| project.id == project_id)
                    .ok_or_else(|| {
                        CapitalProjectError::NotFound("Demirbaş projesi bulunamadı.".to_string())
                    })?;
                let project_period_prefix = format!("{}: Taksit", project.title);
                let collected: Decimal = inner
                    .dues
                    .iter()
                    .filter(|due| {
                        due.status != DebtStatus::Cancelled
                            && due.paid_principal > Decimal::ZERO
                            && due.period.starts_with(&project_period_prefix)
                    })
                    .map(|due| due.paid_principal + due.paid_penalty)
                    .sum();
                let disbursed: Decimal = inner
                    .capital_disbursements
                    .iter()
                    .filter(|entry| entry.project_id == project_id)
                    .map(|entry| entry.amount)
                    .sum();
                if disbursed + req.amount > collected.max(project.collected_amount) {
                    return Err(CapitalProjectError::Conflict(
                        "Hakediş tutarı projede tahsil edilmiş kullanılabilir bakiyeyi aşamaz."
                            .to_string(),
                    ));
                }
            }
            inner.capital_disbursements.push(disbursement.clone());

            if let Some(p) = inner
                .capital_projects
                .iter_mut()
                .find(|p| p.id == project_id)
            {
                p.disbursed_amount += req.amount;
                p.remaining_fund_balance = p.collected_amount - p.disbursed_amount;
            }
        }

        info!(
            "Recorded Contractor Disbursement for Project {}: ₺{} to {}",
            project_id, disbursement.amount, disbursement.recipient_name
        );

        Ok(disbursement)
    }

    /// Lists disbursements for a specific project.
    pub async fn list_disbursements(&self, project_id: &str) -> Vec<CapitalContractorDisbursement> {
        let mut list = if let Some(pool) = &self.state.pool {
            repo::list_disbursements_in_db(pool, project_id).await
        } else {
            Vec::new()
        };

        if list.is_empty() {
            let inner = self.state.inner.read().await;
            list = inner
                .capital_disbursements
                .iter()
                .filter(|d| d.project_id == project_id)
                .cloned()
                .collect();
        }

        list
    }

    /// Computes unit-by-unit capital share and payment breakdown.
    pub async fn get_unit_capital_shares(
        &self,
        project_id: &str,
    ) -> Result<Vec<UnitCapitalShareSummary>, CapitalProjectError> {
        let project = self.get_project(project_id).await.ok_or_else(|| {
            CapitalProjectError::NotFound("Demirbaş projesi bulunamadı.".to_string())
        })?;

        let (site_units, dues, users, labels) = {
            let inner = self.state.inner.read().await;
            let units: Vec<crate::models::IndependentUnit> = inner
                .units
                .iter()
                .filter(|u| crate::authorization::same_site(&u.site_id, &project.site_id))
                .cloned()
                .collect();
            (
                units.clone(),
                inner.dues.clone(),
                inner
                    .users
                    .iter()
                    .filter(|u| crate::authorization::same_site(&u.site_id, &project.site_id))
                    .cloned()
                    .collect::<Vec<_>>(),
                units
                    .iter()
                    .map(|u| (u.id.clone(), inner.block_label(&u.block_id)))
                    .collect::<std::collections::HashMap<_, _>>(),
            )
        };
        if site_units.is_empty() {
            return Ok(Vec::new());
        }

        // Same apportionment as accrual, so the summary matches what is charged.
        let shares = Self::apportion_to_units(&project, project.total_budget, &site_units)?;
        let period_prefix = format!("{}: ", project.title);
        let mut summaries = Vec::new();

        for (unit, total_share) in site_units.iter().zip(shares) {
            // Find accrued dues for this unit belonging to this project
            let unit_project_dues: Vec<&DuesLiability> = dues
                .iter()
                .filter(|d| {
                    // Accrual names capital dues "<project title>: Taksit n/m".
                    d.unit_id == unit.id
                        && d.expense_type == ExpenseType::CapitalDues
                        && d.period.starts_with(&period_prefix)
                })
                .collect();

            let total_accrued: Decimal = unit_project_dues.iter().map(|d| d.principal_amount).sum();
            let total_paid: Decimal = unit_project_dues
                .iter()
                .filter(|d| d.status == DebtStatus::Paid)
                .map(|d| d.principal_amount)
                .sum();

            let remaining_debt = if total_share > total_paid {
                total_share - total_paid
            } else {
                Decimal::ZERO
            };

            let owner = unit
                .owner_user_id
                .as_ref()
                .and_then(|id| users.iter().find(|u| &u.id == id));
            summaries.push(UnitCapitalShareSummary {
                unit_id: unit.id.clone(),
                block: labels
                    .get(&unit.id)
                    .cloned()
                    .unwrap_or_else(|| unit.block_id.clone()),
                unit_number: unit.unit_number,
                owner_name: owner
                    .map(|u| u.full_name.clone())
                    .unwrap_or_else(|| "Kat Maliki".to_string()),
                owner_phone: owner.and_then(|u| (!u.phone.is_empty()).then(|| u.phone.clone())),
                land_share: unit.land_share,
                total_project_share: total_share,
                total_accrued,
                total_paid,
                remaining_debt,
                is_settled: remaining_debt == Decimal::ZERO,
            });
        }

        Ok(summaries)
    }
}
