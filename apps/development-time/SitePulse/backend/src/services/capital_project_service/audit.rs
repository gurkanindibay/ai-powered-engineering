//! Scheduler accrual and audit report export for capital projects (EPIC-10).

use super::{CapitalProjectError, CapitalProjectService};
use crate::models::{CapitalProject, CapitalProjectStatus};
use crate::services::receipt_document::format_try;

/// Quotes one CSV cell, neutralising spreadsheet formula injection first
/// (leading `=`, `+`, `-`, `@`, tab or carriage return, per OWASP).
fn csv_cell(value: &str) -> String {
    let guarded = if value.starts_with(['=', '+', '-', '@', '\t', '\r']) {
        format!("'{value}")
    } else {
        value.to_string()
    };
    format!("\"{}\"", guarded.replace('"', "\"\""))
}

impl CapitalProjectService {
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
        let unit_shares = match self.get_unit_capital_shares(&project.id).await {
            Ok(shares) => shares,
            Err(e) => {
                tracing::warn!(project = %project.id, "Audit report without owner lines: {}", e);
                Vec::new()
            }
        };
        let (created_by_name, created_on) = {
            let inner = self.state.inner.read().await;
            let name = project.created_by.as_ref().and_then(|id| {
                inner
                    .users
                    .iter()
                    .find(|u| &u.id == id)
                    .map(|u| u.full_name.clone())
            });
            let day = project.created_at.map(|at| {
                crate::services::finance_common::local_date(&inner, &project.site_id, at)
            });
            (name, day)
        };
        crate::models::CapitalProjectAuditReport {
            project,
            installments,
            disbursements,
            unit_shares,
            created_by_name,
            created_on,
            generated_at: crate::e2e_clock::now_utc(),
        }
    }

    /// Renders the audit report as a Turkish CSV (one row per record).
    pub fn audit_report_csv(report: &crate::models::CapitalProjectAuditReport) -> String {
        let money = |v| csv_cell(&format_try(v));
        let day = |d: chrono::NaiveDate| d.format("%d.%m.%Y").to_string();
        let mut out =
            String::from("Bölüm,Referans,Açıklama,Tutar,Ödenen,Tarih,İşlemi yapan,Durum\n");
        let mut row = |cells: [String; 8]| {
            out.push_str(&cells.join(","));
            out.push('\n');
        };
        let p = &report.project;
        row([
            "Proje".into(),
            csv_cell(&p.title),
            csv_cell(p.description.as_deref().unwrap_or_default()),
            money(p.total_budget),
            money(p.collected_amount),
            report.created_on.map(day).unwrap_or_default(),
            csv_cell(report.created_by_name.as_deref().unwrap_or_default()),
            match p.status {
                CapitalProjectStatus::Active => "Aktif",
                CapitalProjectStatus::Completed => "Tamamlandı",
                CapitalProjectStatus::Cancelled => "İptal edildi",
                CapitalProjectStatus::Draft => "Taslak",
            }
            .into(),
        ]);
        for i in &report.installments {
            row([
                "Taksit".into(),
                csv_cell(&format!(
                    "Taksit {}/{}",
                    i.installment_number, i.total_installments
                )),
                String::new(),
                money(i.installment_budget),
                String::new(),
                day(i.due_date),
                String::new(),
                if i.is_accrued {
                    "Tahakkuk edildi"
                } else {
                    "Bekliyor"
                }
                .into(),
            ]);
        }
        for u in &report.unit_shares {
            let previous_share = u.previous_owner_share.min(u.total_accrued);
            let previous_paid = u.previous_owner_paid.min(u.total_paid);
            if previous_share > rust_decimal::Decimal::ZERO {
                row([
                    "Eski malik".into(),
                    csv_cell(&format!("{} D:{}", u.block, u.unit_number)),
                    csv_cell(
                        u.previous_owner_name
                            .as_deref()
                            .unwrap_or("Önceki malikler"),
                    ),
                    money(previous_share),
                    money(previous_paid),
                    String::new(),
                    String::new(),
                    String::new(),
                ]);
            }
            if u.total_accrued > previous_share || previous_share == rust_decimal::Decimal::ZERO {
                row([
                    "Kat maliki".into(),
                    csv_cell(&format!("{} D:{}", u.block, u.unit_number)),
                    csv_cell(&u.owner_name),
                    money(u.total_accrued - previous_share),
                    money(u.total_paid - previous_paid),
                    String::new(),
                    String::new(),
                    String::new(),
                ]);
            }
        }
        for d in &report.disbursements {
            row([
                "Ödeme".into(),
                csv_cell(&d.milestone_name),
                csv_cell(&d.recipient_name),
                money(d.amount),
                String::new(),
                day(d.disbursement_date),
                String::new(),
                String::new(),
            ]);
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::csv_cell;

    #[test]
    fn csv_cell_neutralises_every_owasp_formula_prefix() {
        for prefix in ["=", "+", "-", "@", "\t", "\r"] {
            let cell = csv_cell(&format!("{prefix}SUM(1,2)"));
            assert_eq!(cell, format!("\"'{prefix}SUM(1,2)\""));
        }
    }

    #[test]
    fn csv_cell_quotes_plain_text_and_escapes_quotes() {
        assert_eq!(csv_cell("Roof \"A\""), "\"Roof \"\"A\"\"\"");
    }
}
