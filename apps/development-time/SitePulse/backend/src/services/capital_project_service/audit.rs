//! Scheduler accrual and audit report export for capital projects (EPIC-10).

use super::{CapitalProjectError, CapitalProjectService};
use crate::models::{CapitalProject, CapitalProjectStatus};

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
}
