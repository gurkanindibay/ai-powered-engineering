//! Scheduler accrual and audit report export for capital projects (EPIC-10).

use super::{CapitalProjectError, CapitalProjectService};
use crate::models::{CapitalProject, CapitalProjectStatus};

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
        crate::models::CapitalProjectAuditReport {
            project,
            installments,
            disbursements,
            generated_at: crate::e2e_clock::now_utc(),
        }
    }

    /// Renders the audit report as CSV (one row per record, `section` column).
    pub fn audit_report_csv(report: &crate::models::CapitalProjectAuditReport) -> String {
        let opt = |v: &Option<String>| v.clone().unwrap_or_default();
        let mut out = String::from("section,reference,description,amount,date,actor,status\n");
        let p = &report.project;
        out.push_str(&format!(
            "project,{},{},{},{},{},{}\n",
            csv_cell(&p.id),
            csv_cell(&p.title),
            p.total_budget,
            p.created_at.map(|d| d.to_rfc3339()).unwrap_or_default(),
            csv_cell(&opt(&p.created_by)),
            p.status.as_str()
        ));
        for i in &report.installments {
            out.push_str(&format!(
                "installment,{},{},{},{},,{}\n",
                csv_cell(&i.installment_number.to_string()),
                csv_cell(&format!(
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
                csv_cell(&d.id),
                csv_cell(&format!("{} -> {}", d.milestone_name, d.recipient_name)),
                d.amount,
                d.disbursement_date,
                csv_cell(&opt(&d.authorized_by))
            ));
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
