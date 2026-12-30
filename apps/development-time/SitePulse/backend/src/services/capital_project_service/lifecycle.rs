//! Editing and cancelling a capital project (#1736).

use rust_decimal::Decimal;
use tracing::info;

use super::{map_repo_err, repo, CapitalProjectError, CapitalProjectService};
use crate::models::{
    CapitalProject, CapitalProjectInstallment, CapitalProjectStatus, DebtStatus, DebtorType,
    DuesLiability, ExpenseType, UpdateCapitalProjectRequest,
};
use crate::state::AppStateInner;

const MAX_DECISION_REFERENCE_CHARS: usize = 100;
const MAX_CANCEL_REASON_CHARS: usize = 500;

impl AppStateInner {
    /// The live (not cancelled) liabilities linked to a capital project.
    pub(crate) fn capital_dues<'a>(
        &'a self,
        project_id: &'a str,
    ) -> impl Iterator<Item = &'a DuesLiability> {
        self.dues.iter().filter(move |due| {
            due.status != DebtStatus::Cancelled
                && self.capital_due_links.get(&due.id).map(String::as_str) == Some(project_id)
        })
    }

    /// What was paid on a project's liabilities.
    pub(crate) fn capital_collected(&self, project_id: &str) -> Decimal {
        self.capital_dues(project_id)
            .map(|due| due.paid_principal + due.paid_penalty)
            .sum()
    }
}

fn invalid(message: &str) -> CapitalProjectError {
    CapitalProjectError::Invalid(message.to_string())
}

fn conflict(message: &str) -> CapitalProjectError {
    CapitalProjectError::Conflict(message.to_string())
}

fn percentage(part: Decimal, total: Decimal) -> Decimal {
    crate::domain::round_money(part * Decimal::from(100) / total)
        .clamp(Decimal::new(1, 2), Decimal::from(100))
}

/// The open installments after an edit. Their budgets always add up to the
/// budget left after the accrued ones.
fn plan_installments(
    req: &UpdateCapitalProjectRequest,
    current: &[CapitalProjectInstallment],
    budget: Decimal,
) -> Result<Vec<CapitalProjectInstallment>, CapitalProjectError> {
    let (accrued, mut open): (Vec<_>, Vec<_>) =
        current.iter().cloned().partition(|item| item.is_accrued);
    let billed: Decimal = accrued.iter().map(|item| item.installment_budget).sum();
    let left = budget - billed;
    if let Some(items) = &req.installments {
        if accrued.is_empty() {
            if items.iter().any(|i| i.installment_budget <= Decimal::ZERO)
                || items.iter().map(|i| i.installment_budget).sum::<Decimal>() != budget
            {
                return Err(invalid(
                    "Taksit tutarlarının toplamı bütçeye eşit olmalıdır.",
                ));
            }
            let mut numbers: Vec<i32> = items.iter().map(|i| i.installment_number).collect();
            numbers.sort_unstable();
            if numbers
                .iter()
                .zip(1..)
                .any(|(given, wanted)| *given != wanted)
            {
                return Err(invalid(
                    "Taksit numaraları 1'den başlayıp ardışık olmalıdır.",
                ));
            }
            let now = crate::e2e_clock::now_utc();
            return Ok(items
                .iter()
                .map(|item| CapitalProjectInstallment {
                    id: String::new(),
                    project_id: String::new(),
                    installment_number: item.installment_number,
                    total_installments: 0,
                    due_date: item.due_date,
                    installment_budget: item.installment_budget,
                    percentage: percentage(item.installment_budget, budget),
                    is_accrued: false,
                    accrued_at: None,
                    created_at: Some(now),
                })
                .collect());
        }
        for item in items {
            let target = open
                .iter_mut()
                .find(|i| i.installment_number == item.installment_number)
                .ok_or_else(|| {
                    conflict("Tahakkuktan sonra yalnızca açık taksitlerin vadesi değiştirilebilir.")
                })?;
            target.due_date = item.due_date;
        }
    }
    let planned: Decimal = open.iter().map(|item| item.installment_budget).sum();
    if planned == left {
        return Ok(open);
    }
    if open.is_empty() || left <= Decimal::ZERO {
        return Err(conflict(
            "Bütçe, tahakkuk etmiş taksitlerden sonra açık taksitlere pay bırakmalıdır.",
        ));
    }
    let weights: Vec<u64> = open
        .iter()
        .map(|item| {
            u64::try_from((item.installment_budget * Decimal::from(100)).trunc())
                .map_err(|_| invalid("Taksit tutarı geçersiz."))
        })
        .collect::<Result<_, _>>()?;
    let budgets = crate::domain::apportion(left, &weights)
        .map_err(|_| invalid("Taksit payları hesaplanamadı."))?;
    for (item, share) in open.iter_mut().zip(budgets) {
        if share <= Decimal::ZERO {
            return Err(invalid("Bütçe açık taksit sayısı için çok küçük."));
        }
        item.installment_budget = share;
        item.percentage = percentage(share, budget);
    }
    Ok(open)
}

/// A validated edit and the revision of the rows it was planned from.
pub struct ProjectEdit {
    project: CapitalProject,
    open: Vec<CapitalProjectInstallment>,
    total_count: i32,
    planned_revision: String,
}

fn text(value: &Option<String>, current: &Option<String>) -> Option<String> {
    match value {
        Some(v) if v.trim().is_empty() => None,
        Some(v) => Some(v.trim().to_string()),
        None => current.clone(),
    }
}

impl CapitalProjectService {
    /// Edits a project. See [`UpdateCapitalProjectRequest`] for what an
    /// accrual locks.
    pub async fn update_project(
        &self,
        project_id: &str,
        req: UpdateCapitalProjectRequest,
    ) -> Result<CapitalProject, CapitalProjectError> {
        let edit = self.plan_update(project_id, req).await?;
        self.commit_update(edit).await
    }

    /// Validates an edit against the current project and schedule.
    pub async fn plan_update(
        &self,
        project_id: &str,
        req: UpdateCapitalProjectRequest,
    ) -> Result<ProjectEdit, CapitalProjectError> {
        let current = self.require_open_project(project_id).await?;
        let installments = self.list_installments(project_id).await;
        let accrued = installments.iter().filter(|i| i.is_accrued).count();
        let budget = req.total_budget.unwrap_or(current.total_budget);
        if budget <= Decimal::ZERO {
            return Err(invalid("Toplam proje bütçesi sıfırdan büyük olmalıdır."));
        }
        let title = req.title.clone().unwrap_or_else(|| current.title.clone());
        if title.trim().is_empty() {
            return Err(invalid("Proje başlığı boş olamaz."));
        }
        let basis = req.allocation_basis.unwrap_or(current.allocation_basis);
        let decision = text(&req.decision_reference, &None);
        if decision
            .as_ref()
            .is_some_and(|d| d.chars().count() > MAX_DECISION_REFERENCE_CHARS)
        {
            return Err(invalid("Karar numarası en fazla 100 karakter olabilir."));
        }
        if accrued > 0 {
            if basis != current.allocation_basis {
                return Err(conflict("Tahakkuktan sonra paylaşım esası değiştirilemez."));
            }
            if budget != current.total_budget && decision.is_none() {
                return Err(invalid(
                    "Tahakkuktan sonra bütçe değişikliği için karar numarası zorunludur.",
                ));
            }
        }
        let open = plan_installments(&req, &installments, budget)?;
        let total_count =
            i32::try_from(accrued + open.len()).map_err(|_| invalid("Taksit sayısı çok büyük."))?;
        let mut project = current.clone();
        project.title = title.trim().to_string();
        project.category = req.category.unwrap_or(current.category);
        project.description = text(&req.description, &current.description);
        project.total_budget = budget;
        project.allocation_basis = basis;
        project.target_start_date = req.target_start_date.unwrap_or(current.target_start_date);
        project.target_completion_date = req
            .target_completion_date
            .or(current.target_completion_date);
        project.contractor_name = text(&req.contractor_name, &current.contractor_name);
        project.contractor_tax_no = text(&req.contractor_tax_no, &current.contractor_tax_no);
        project.contractor_iban = text(&req.contractor_iban, &current.contractor_iban);
        project.installments_count = i64::from(total_count);
        project.decision_reference = decision.or(current.decision_reference.clone());
        Ok(ProjectEdit {
            planned_revision: repo::edit_revision(&current, &installments),
            project,
            open,
            total_count,
        })
    }

    /// Writes a planned edit; a conflict when the project changed since.
    pub async fn commit_update(
        &self,
        edit: ProjectEdit,
    ) -> Result<CapitalProject, CapitalProjectError> {
        let ProjectEdit {
            project,
            open,
            total_count,
            planned_revision,
        } = edit;
        let project_id = project.id.as_str();
        let stored_ids =
            repo::update_project_in_db(self.db(), &project, &open, &planned_revision, total_count)
                .await
                .map_err(map_repo_err)?;
        let mut inner = self.state.inner.write().await;
        if self.db().is_none() {
            let stored: Vec<_> = inner
                .capital_installments
                .iter()
                .filter(|i| i.project_id == project_id)
                .cloned()
                .collect();
            let revision = inner
                .capital_projects
                .iter()
                .find(|p| p.id == project_id)
                .map(|p| repo::edit_revision(p, &stored));
            if revision.as_deref() != Some(planned_revision.as_str()) {
                return Err(conflict(repo::STALE_EDIT_MESSAGE));
            }
        }
        let mut next_id = inner
            .capital_installments
            .iter()
            .filter_map(|i| crate::db::parse_id_to_i64(&i.id))
            .max()
            .unwrap_or(0);
        inner
            .capital_installments
            .retain(|i| i.project_id != project_id || i.is_accrued);
        // Keep the database ids; only the in-memory store numbers its own rows.
        let mut stored_ids = stored_ids.map(Vec::into_iter);
        for mut item in open {
            item.id = match stored_ids.as_mut().and_then(Iterator::next) {
                Some(id) => id,
                None => {
                    next_id += 1;
                    next_id.to_string()
                }
            };
            item.project_id = project_id.to_string();
            inner.capital_installments.push(item);
        }
        for item in inner
            .capital_installments
            .iter_mut()
            .filter(|i| i.project_id == project_id)
        {
            item.total_installments = total_count;
        }
        if let Some(slot) = inner
            .capital_projects
            .iter_mut()
            .find(|p| p.id == project_id)
        {
            *slot = project.clone();
        }
        info!("Updated capital project {}", project.id);
        Ok(project)
    }

    /// Cancels a project. Once money is billed, the liabilities must first be
    /// reversed through cancellation corrections; paid-out money blocks it.
    pub async fn cancel_project(
        &self,
        project_id: &str,
        reason: &str,
    ) -> Result<CapitalProject, CapitalProjectError> {
        let reason = reason.trim();
        if reason.is_empty() {
            return Err(invalid("İptal gerekçesi zorunludur."));
        }
        if reason.chars().count() > MAX_CANCEL_REASON_CHARS {
            return Err(invalid("İptal gerekçesi en fazla 500 karakter olabilir."));
        }
        let mut project = self.require_open_project(project_id).await?;
        let persisted =
            repo::cancel_project_in_db(self.db(), &project, reason, crate::e2e_clock::now_utc())
                .await
                .map_err(map_repo_err)?;
        let mut inner = self.state.inner.write().await;
        if !persisted {
            let billed = inner.capital_dues(project_id).next().is_some();
            let spent = inner
                .capital_disbursements
                .iter()
                .any(|d| d.project_id == project_id);
            if let Some(message) = repo::cancel_blocker(billed, spent) {
                return Err(conflict(message));
            }
        }
        project.status = CapitalProjectStatus::Cancelled;
        project.cancel_reason = Some(reason.to_string());
        if let Some(slot) = inner
            .capital_projects
            .iter_mut()
            .find(|p| p.id == project_id)
        {
            *slot = project.clone();
        }
        info!("Cancelled capital project {}", project_id);
        Ok(project)
    }

    async fn require_open_project(
        &self,
        project_id: &str,
    ) -> Result<CapitalProject, CapitalProjectError> {
        let project = self.get_project(project_id).await.ok_or_else(|| {
            CapitalProjectError::NotFound("Demirbaş projesi bulunamadı.".to_string())
        })?;
        if project.status == CapitalProjectStatus::Cancelled {
            return Err(conflict(repo::CANCELLED_MESSAGE));
        }
        Ok(project)
    }
}

/// Select only this project's collectable liabilities attributable to the current owner.
pub(super) fn current_owner_due_ids(
    project_dues: &[DuesLiability],
    unit_id: &str,
    owner_person_id: Option<i64>,
) -> Vec<String> {
    let Some(owner_person_id) = owner_person_id else {
        return Vec::new();
    };
    project_dues
        .iter()
        .filter(|due| {
            crate::domain::same_id(&due.unit_id, unit_id)
                && due.debtor_type == DebtorType::Owner
                && due.expense_type == ExpenseType::CapitalDues
                && due.liable_person_id == Some(owner_person_id)
                && due.status.is_collectable()
        })
        .map(|due| due.id.clone())
        .collect()
}

pub(super) fn owner_person_id(
    users: &[crate::models::User],
    owner_user_id: Option<&str>,
) -> Option<i64> {
    let id = owner_user_id?;
    users
        .iter()
        .find(|u| u.id == id)
        .and_then(|u| u.person_id)
        .or_else(|| id.strip_prefix("person-").and_then(|s| s.parse().ok()))
}

pub(super) fn format_insufficient_balance_message(available: Decimal) -> String {
    format!(
        "Hakediş tutarı projede tahsil edilmiş kullanılabilir bakiyeyi ({}) aşamaz.",
        crate::services::receipt_document::try_amount(available.max(Decimal::ZERO))
    )
}
