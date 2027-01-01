//! Y3 audit report signature (`CLOSED -> AUDITED`), RL-5 three-person audit
//! board majority/unanimity voting with dissent notes, and RL-3 "no independent review".

use crate::db::billing_period_repository::lock_site_period_lifecycle;
use crate::db::fiscal_year_audit_repository::FiscalYearAuditRepository;
use crate::domain::finance_error::FinanceError;
use crate::domain::fiscal_year::{FiscalYearState, FiscalYearTransition};
use crate::models::{
    AuditBoardMemberSignature, AuditBoardSettings, AuditBoardVote, AuditReportFigures,
    FiscalYearAuditReport, FiscalYearAuditReportView, Role, SignAuditReportRequest,
    YearAuditFindingSnapshot, YearAuditReportSnapshot,
};
use crate::services::finance_common::{
    actor_display_name, conflict, invalid, not_found, user_display_name, Caller, FinanceResult,
};
use crate::services::fiscal_year_pack_service::{format_audit_finding, same_finding};
use crate::services::period_notification_service::{
    deliver_prepared_notifications, prepare_role_notifications, PeriodNotificationEvent,
    RoleNotificationPayload,
};
use crate::services::receipt_document::{try_amount, DocSection, DocTable, TextDocument};
use crate::state::{AppState, AppStateInner};
use rust_decimal::Decimal;

/// The public title of the signed audit report; no internal transition code.
fn audit_report_title(fiscal_year: i32) -> String {
    format!("{fiscal_year} DENETİM RAPORU")
}

/// Rendered Y3 audit report PDF ready to return from HTTP handlers.
pub struct AuditReportPdf {
    pub filename: String,
    pub document: TextDocument,
}

/// Returns the latest non-voided audit report for `(site_id, fiscal_year)`,
/// synthesizing a `PENDING` view if the year is `CLOSED` with no report row yet.
pub async fn get_audit_report(
    state: &AppState,
    site_id: &str,
    fiscal_year: i32,
) -> FinanceResult<FiscalYearAuditReport> {
    let inner = state.inner.read().await;
    if let Some(report) = latest_report(&inner, site_id, fiscal_year) {
        return Ok(report.clone());
    }
    let year = inner
        .fiscal_years
        .iter()
        .find(|y| crate::auth::same_id(&y.site_id, site_id) && y.year == fiscal_year)
        .ok_or_else(|| not_found("Fiscal year was not found"))?;
    let snapshot_version = latest_snapshot_version(&inner, site_id, fiscal_year).unwrap_or(1);
    Ok(FiscalYearAuditReport {
        id: format!("{site_id}:{fiscal_year}:v{snapshot_version}"),
        site_id: site_id.to_string(),
        fiscal_year_id: year.id.clone(),
        fiscal_year,
        snapshot_version,
        no_independent_review: false,
        status: "PENDING".to_string(),
        summary: None,
        findings: Vec::new(),
        signatures: Vec::new(),
        signed_by: None,
        signed_at: None,
    })
}

/// Adds the year-end figures, open findings and signer names to `report`.
pub async fn audit_report_view(
    state: &AppState,
    report: FiscalYearAuditReport,
) -> FiscalYearAuditReportView {
    let inner = state.inner.read().await;
    view_of(&inner, report)
}

fn view_of(inner: &AppStateInner, report: FiscalYearAuditReport) -> FiscalYearAuditReportView {
    let snapshot = inner.fiscal_year_snapshots.iter().find(|s| {
        crate::auth::same_id(&s.site_id, &report.site_id)
            && s.fiscal_year == report.fiscal_year
            && s.snapshot_version == report.snapshot_version
    });
    let figures = snapshot.map(|s| AuditReportFigures {
        total_income: s.total_income,
        total_expense: s.total_expense,
        net_result: s.total_income - s.total_expense,
        reserve_balance: s.reserve_balance,
        receivables: s
            .units
            .iter()
            .map(|u| u.closing_balance)
            .filter(|balance| *balance > Decimal::ZERO)
            .sum(),
        debtor_count: s.debtors.len(),
    });
    let open_findings = group_by_period(
        snapshot
            .and_then(|s| s.audit_report.as_ref())
            .iter()
            .flat_map(|a| &a.findings)
            .filter(|f| f.severity != "RESOLVED")
            .filter(|f| !report.findings.iter().any(|own| same_finding(f, own))),
    )
    .iter()
    .map(format_audit_finding)
    .collect();
    let signer_names = report
        .signatures
        .iter()
        .map(|s| {
            (
                s.user_id.clone(),
                user_display_name(inner, &s.user_id, &s.email),
            )
        })
        .collect();
    FiscalYearAuditReportView {
        report,
        figures,
        open_findings,
        signer_names,
    }
}

/// Merges findings that differ only in their period, listing the periods.
/// For display only: a merged `period_key` is a list, not a single period.
pub(crate) fn group_by_period<'a>(
    findings: impl Iterator<Item = &'a YearAuditFindingSnapshot>,
) -> Vec<YearAuditFindingSnapshot> {
    let mut grouped: Vec<YearAuditFindingSnapshot> = Vec::new();
    for finding in findings {
        let same = grouped.iter_mut().find(|g| {
            g.check_id == finding.check_id
                && g.severity == finding.severity
                && g.message == finding.message
                && g.reason == finding.reason
        });
        match (same, &finding.period_key) {
            (Some(group), Some(period)) => match &mut group.period_key {
                Some(periods) => {
                    periods.push_str(", ");
                    periods.push_str(period);
                }
                None => group.period_key = Some(period.clone()),
            },
            (Some(_), None) => {}
            (None, _) => grouped.push(finding.clone()),
        }
    }
    grouped
}

/// Updates the RL-5 site setting controlling whether all audit board members
/// must sign (`unanimity_required = true`) or a majority suffices (`false`).
pub async fn save_audit_board_settings(
    state: &AppState,
    caller: &Caller,
    settings: AuditBoardSettings,
    request_id: &str,
) -> FinanceResult<AuditBoardSettings> {
    let site_id = &caller.site_id;
    FiscalYearAuditRepository::for_pool(state.db_pool())
        .save_unanimity_setting(
            &caller.user_id,
            caller.role.as_str(),
            site_id,
            settings.unanimity_required,
            request_id,
        )
        .await?;
    let mut inner = state.inner.write().await;
    inner
        .audit_board_unanimity_sites
        .retain(|s| !crate::auth::same_id(s, site_id));
    if settings.unanimity_required {
        inner
            .audit_board_unanimity_sites
            .insert(site_id.to_string());
    }
    Ok(settings)
}

/// Records an auditor signature (RL-5) or a manager's "no independent review"
/// declaration (RL-3), transitioning `CLOSED -> AUDITED` (Y3) once satisfied.
pub async fn sign_audit_report(
    state: &AppState,
    caller: &Caller,
    fiscal_year: i32,
    req: SignAuditReportRequest,
    request_id: &str,
) -> FinanceResult<FiscalYearAuditReport> {
    let site_id = &caller.site_id;
    let now = state.now();

    if req.no_independent_review {
        if !matches!(caller.role, Role::SiteManager | Role::SaasAdmin) {
            return Err(FinanceError::Forbidden(
                "Only a site manager can record no independent review when no auditor is assigned"
                    .to_string(),
            ));
        }
        if !req.findings.is_empty() {
            return Err(FinanceError::Forbidden(
                "Findings can only be recorded by an auditor".to_string(),
            ));
        }
    } else if caller.role != Role::Auditor {
        return Err(FinanceError::Forbidden(
            "Only an auditor can sign the audit report".to_string(),
        ));
    }

    let vote = req.vote.unwrap_or(AuditBoardVote::Approve);
    if vote == AuditBoardVote::Dissent
        && req
            .dissent_note
            .as_deref()
            .is_none_or(|n| n.trim().is_empty())
    {
        return Err(invalid(
            "A dissenting audit board vote requires a dissent note",
        ));
    }

    let mut client = match state.db_pool() {
        Some(pool) => Some(
            pool.get()
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?,
        ),
        // Memory-only mode (used in unit/in-memory integration tests without PostgreSQL)
        // skips the DB lifecycle lock and does not serialize concurrent signatures.
        None => None,
    };
    let tx = match client.as_mut() {
        Some(client) => {
            let tx = client
                .transaction()
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            let site =
                crate::db::base::require_id("site", site_id).map_err(|e| invalid(e.to_string()))?;
            crate::db::tenant_guard::tx_bind_tenant(&tx, site)
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            lock_site_period_lifecycle(&tx, site)
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            state
                .reload_from_db()
                .await
                .map_err(FinanceError::Unavailable)?;
            Some(tx)
        }
        // Memory-only mode (used in unit/in-memory integration tests without PostgreSQL)
        // skips the DB lifecycle lock and does not serialize concurrent signatures.
        None => None,
    };

    let year_auditors =
        crate::services::management_term_service::auditors_of_year(state, site_id, fiscal_year)
            .await?;
    if let Some(ids) = &year_auditors {
        if !req.no_independent_review
            && !ids
                .iter()
                .any(|id| crate::auth::same_id(id, &caller.user_id))
        {
            return Err(FinanceError::Forbidden(
                "Only the auditor in office for this year can sign its report".to_string(),
            ));
        }
    }

    let (mut report, finalized, has_open_blocking, updated_snapshot, planned_notifications) = {
        let inner = state.inner.read().await;
        let active_auditors = year_auditors.as_ref().map_or_else(
            || crate::services::profile_service::auditor_accounts(&inner, site_id).len(),
            Vec::len,
        );
        if req.no_independent_review && active_auditors > 0 {
            return Err(conflict(
                "A site with an active auditor cannot record no independent review",
            ));
        }
        let unanimity_required = inner
            .audit_board_unanimity_sites
            .iter()
            .any(|s| crate::auth::same_id(s, site_id));

        let year = inner
            .fiscal_years
            .iter()
            .find(|y| crate::auth::same_id(&y.site_id, site_id) && y.year == fiscal_year)
            .ok_or_else(|| not_found("Fiscal year was not found"))?;
        if year.state != FiscalYearState::Closed {
            return Err(conflict(
                "Only a CLOSED fiscal year can be signed off for audit (Y3)",
            ));
        }
        let fiscal_year_id = year.id.clone();
        let snapshot_version = latest_snapshot_version(&inner, site_id, fiscal_year).unwrap_or(1);

        let mut report = latest_report(&inner, site_id, fiscal_year)
            .cloned()
            .unwrap_or_else(|| FiscalYearAuditReport {
                id: format!("{site_id}:{fiscal_year}:v{snapshot_version}"),
                site_id: site_id.to_string(),
                fiscal_year_id: fiscal_year_id.clone(),
                fiscal_year,
                snapshot_version,
                no_independent_review: false,
                status: "PENDING".to_string(),
                summary: None,
                findings: Vec::new(),
                signatures: Vec::new(),
                signed_by: None,
                signed_at: None,
            });

        // Merge findings by id so subsequent sign calls cannot silently drop
        // previously recorded open blocking findings. Any active Role::Auditor on
        // the site may record or resolve a finding by id.
        for incoming in &req.findings {
            if let Some(existing) = report.findings.iter_mut().find(|f| f.id == incoming.id) {
                *existing = incoming.clone();
            } else {
                report.findings.push(incoming.clone());
            }
        }
        if let Some(summary) = req.summary.clone() {
            report.summary = Some(summary);
        }

        // Y3 guard: no open finding marked blocking by the auditor.
        // Findings are still persisted below so a subsequent call with empty
        // findings cannot bypass the guard.
        let has_open_blocking = report.findings.iter().any(|f| f.blocking && !f.resolved);

        let finalized = if has_open_blocking {
            false
        } else if req.no_independent_review {
            report.no_independent_review = true;
            report.status = "SIGNED".to_string();
            report.signed_by = Some(caller.actor());
            report.signed_at = Some(now);
            true
        } else {
            let member_sig = AuditBoardMemberSignature {
                user_id: caller.user_id.clone(),
                email: caller.email.clone(),
                vote,
                dissent_note: req.dissent_note.clone(),
                signed_at: now,
            };
            if let Some(existing) = report
                .signatures
                .iter_mut()
                .find(|s| crate::auth::same_id(&s.user_id, &caller.user_id))
            {
                *existing = member_sig;
            } else {
                report.signatures.push(member_sig);
            }

            let approve_count = report
                .signatures
                .iter()
                .filter(|s| s.vote == AuditBoardVote::Approve)
                .count();
            let dissent_count = report
                .signatures
                .iter()
                .filter(|s| s.vote == AuditBoardVote::Dissent)
                .count();
            // RL-5: board size is derived from the site's active Role::Auditor roster
            // (supporting 1-auditor sites as well as 3+ person audit boards).
            let total_board = active_auditors.max(1);
            let reached = if unanimity_required {
                dissent_count == 0 && approve_count >= total_board
            } else {
                approve_count * 2 > total_board
            };
            if reached {
                report.no_independent_review = false;
                report.status = "SIGNED".to_string();
                report.signed_by = Some(caller.actor());
                report.signed_at = Some(now);
            }
            reached
        };

        let mut updated_snapshot = None;
        let mut planned_notifications = Vec::new();
        if finalized {
            year.state
                .transition(FiscalYearTransition::Y3Audit)
                .map_err(|_| conflict("The fiscal year cannot transition to AUDITED"))?;

            if let Some(snap) = inner
                .fiscal_year_snapshots
                .iter()
                .filter(|s| {
                    crate::auth::same_id(&s.site_id, site_id)
                        && s.fiscal_year == fiscal_year
                        && s.snapshot_version == report.snapshot_version
                })
                .max_by_key(|s| s.snapshot_version)
            {
                let mut next_snap = snap.clone();
                next_snap.audit_report = Some(to_snapshot_audit_report(
                    &report,
                    snap.audit_report.as_ref(),
                ));
                updated_snapshot = Some(next_snap);
            }

            let ref_key = format!("{fiscal_year}:v{}", report.snapshot_version);
            planned_notifications.extend(prepare_role_notifications(
                &inner,
                site_id,
                PeriodNotificationEvent::YearAudited,
                RoleNotificationPayload {
                    today: crate::services::management_term_service::today_for(
                        state, &inner, site_id,
                    ),
                    reference_key: &ref_key,
                    subject: &format!("{fiscal_year} denetim raporu imzalandı"),
                    body: "Denetim raporu imzalandı; genel kurul daveti hazırlanabilir.",
                    requester_ref: None,
                    closer_ref: None,
                },
            ));
        }

        (
            report,
            finalized,
            has_open_blocking,
            updated_snapshot,
            planned_notifications,
        )
    };

    if let Some(tx) = tx {
        let persisted_id = FiscalYearAuditRepository::save_audit_report_in_tx(
            &tx,
            &caller.user_id,
            caller.role.as_str(),
            &report,
            finalized,
            updated_snapshot.as_ref(),
            request_id,
        )
        .await?;
        report.id = persisted_id;
        tx.commit()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
    }

    {
        let mut inner = state.inner.write().await;
        if let Some(existing) = inner.fiscal_year_audit_reports.iter_mut().find(|r| {
            crate::auth::same_id(&r.site_id, site_id)
                && r.fiscal_year == fiscal_year
                && r.snapshot_version == report.snapshot_version
                && r.status != "VOIDED"
        }) {
            *existing = report.clone();
        } else {
            inner.fiscal_year_audit_reports.push(report.clone());
        }

        if finalized {
            if let Some(year) = inner
                .fiscal_years
                .iter_mut()
                .find(|y| crate::auth::same_id(&y.site_id, site_id) && y.year == fiscal_year)
            {
                year.state = FiscalYearState::Audited;
                year.audit_signature_voided = false;
            }
            if let Some(next_snap) = updated_snapshot {
                if let Some(snap) = inner
                    .fiscal_year_snapshots
                    .iter_mut()
                    .filter(|s| {
                        crate::auth::same_id(&s.site_id, site_id)
                            && s.fiscal_year == fiscal_year
                            && s.snapshot_version == report.snapshot_version
                    })
                    .max_by_key(|s| s.snapshot_version)
                {
                    *snap = next_snap;
                }
            }
        }
    }

    if !planned_notifications.is_empty() {
        deliver_prepared_notifications(state, planned_notifications).await;
    }

    if has_open_blocking {
        return Err(conflict(
            "The audit report cannot be signed while a blocking finding remains open",
        ));
    }

    Ok(report)
}

/// Renders the Y3 audit report PDF (with findings and RL-5 board signatures/dissents).
pub async fn audit_report_pdf(
    state: &AppState,
    site_id: &str,
    fiscal_year: i32,
) -> FinanceResult<AuditReportPdf> {
    let report = get_audit_report(state, site_id, fiscal_year).await?;
    let inner = state.inner.read().await;
    let site_name = crate::services::finance_common::site_name(&inner, site_id);
    let FiscalYearAuditReportView {
        report,
        figures,
        open_findings,
        signer_names,
    } = view_of(&inner, report);

    let status = match report.status.as_str() {
        "SIGNED" => "İmzalandı",
        "VOIDED" => "Geçersiz",
        _ => "İmza bekliyor",
    };
    let mut summary_rows = vec![
        ("Mali yıl".to_string(), fiscal_year.to_string()),
        ("Durum".to_string(), status.to_string()),
        (
            "Bağımsız denetim".to_string(),
            if report.no_independent_review {
                "Bağımsız denetim yok".to_string()
            } else {
                "Denetçi / Denetim Kurulu".to_string()
            },
        ),
    ];
    if let Some(signed_by) = &report.signed_by {
        summary_rows.push((
            "İmzalayan".to_string(),
            actor_display_name(&inner, signed_by),
        ));
    }
    if let Some(f) = figures {
        summary_rows.extend([
            ("Toplam gelir".to_string(), try_amount(f.total_income)),
            ("Toplam gider".to_string(), try_amount(f.total_expense)),
            ("Net fark".to_string(), try_amount(f.net_result)),
            (
                "Yedek akçe bakiyesi".to_string(),
                try_amount(f.reserve_balance),
            ),
            ("Daire borçları".to_string(), try_amount(f.receivables)),
            (
                "Borçlu daire sayısı".to_string(),
                f.debtor_count.to_string(),
            ),
        ]);
    }
    let mut paragraphs = Vec::new();
    if let Some(summary) = &report.summary {
        paragraphs.push(summary.clone());
    }

    let sig_rows = report
        .signatures
        .iter()
        .map(|s| {
            let vote = match s.vote {
                AuditBoardVote::Approve => "Onay",
                AuditBoardVote::Dissent => "Şerh",
            };
            vec![
                signer_names
                    .get(&s.user_id)
                    .cloned()
                    .unwrap_or_else(|| s.email.clone()),
                vote.to_string(),
                s.dissent_note.clone().unwrap_or_else(|| "—".to_string()),
            ]
        })
        .collect::<Vec<_>>();

    let finding_rows = report
        .findings
        .iter()
        .map(|f| {
            vec![
                f.id.clone(),
                f.severity.clone(),
                if f.blocking { "Engelleyici" } else { "Bilgi" }.to_string(),
                if f.resolved { "Çözüldü" } else { "Açık" }.to_string(),
                f.message.clone(),
            ]
        })
        .collect::<Vec<_>>();

    let mut sections = vec![DocSection {
        heading: Some("Denetim raporu özeti".to_string()),
        rows: summary_rows,
        paragraphs,
        table: None,
    }];
    if !open_findings.is_empty() {
        sections.push(DocSection {
            heading: Some("Kabul edilen uyarılar".to_string()),
            rows: Vec::new(),
            paragraphs: open_findings,
            table: None,
        });
    }
    if !sig_rows.is_empty() {
        sections.push(DocSection {
            heading: Some("Denetim kurulu imzaları ve şerh notları".to_string()),
            rows: Vec::new(),
            paragraphs: Vec::new(),
            table: Some(DocTable {
                headers: vec!["Üye".to_string(), "Oy".to_string(), "Şerh notu".to_string()],
                rows: sig_rows,
            }),
        });
    }
    if !finding_rows.is_empty() {
        sections.push(DocSection {
            heading: Some("Denetim bulguları".to_string()),
            rows: Vec::new(),
            paragraphs: Vec::new(),
            table: Some(DocTable {
                headers: vec![
                    "No".to_string(),
                    "Önem".to_string(),
                    "Tür".to_string(),
                    "Durum".to_string(),
                    "Açıklama".to_string(),
                ],
                rows: finding_rows,
            }),
        });
    }

    Ok(AuditReportPdf {
        filename: format!(
            "denetim-raporu-{}-v{}",
            fiscal_year, report.snapshot_version
        ),
        document: TextDocument {
            issuer: site_name,
            issuer_lines: vec![format!("Mali yıl: {}", fiscal_year)],
            title: audit_report_title(fiscal_year),
            sections,
            footer: "634 sayılı KMK m. 41 uyarınca düzenlenmiştir.".to_string(),
        },
    })
}

fn latest_report<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
    fiscal_year: i32,
) -> Option<&'a FiscalYearAuditReport> {
    inner
        .fiscal_year_audit_reports
        .iter()
        .filter(|r| {
            crate::auth::same_id(&r.site_id, site_id)
                && r.fiscal_year == fiscal_year
                && r.status != "VOIDED"
        })
        .max_by_key(|r| r.snapshot_version)
}

fn latest_snapshot_version(inner: &AppStateInner, site_id: &str, fiscal_year: i32) -> Option<i32> {
    inner
        .fiscal_year_snapshots
        .iter()
        .filter(|s| crate::auth::same_id(&s.site_id, site_id) && s.fiscal_year == fiscal_year)
        .map(|s| s.snapshot_version)
        .max()
}

fn to_snapshot_audit_report(
    report: &FiscalYearAuditReport,
    previous: Option<&YearAuditReportSnapshot>,
) -> YearAuditReportSnapshot {
    let mut findings: Vec<YearAuditFindingSnapshot> =
        previous.map_or_else(Vec::new, |prev| prev.findings.clone());
    for f in &report.findings {
        if let Some(existing) = findings.iter_mut().find(|s| same_finding(s, f)) {
            if f.resolved {
                existing.severity = "RESOLVED".to_string();
            }
            // Report findings currently carry no `reason`, so existing snapshot
            // reasons are preserved without copying from new report findings.
        } else {
            findings.push(YearAuditFindingSnapshot {
                check_id: f.id.clone(),
                period_key: f.period_key.clone(),
                severity: f.severity.clone(),
                message: f.message.clone(),
                reason: None,
            });
        }
    }
    YearAuditReportSnapshot {
        no_independent_review: report.no_independent_review,
        auditor_name: report.signed_by.clone(),
        signed_at: report.signed_at,
        summary: report.summary.clone(),
        findings,
        signatures: report.signatures.clone(),
    }
}

#[cfg(test)]
mod grouping_tests {
    use super::*;

    fn finding(period: &str) -> YearAuditFindingSnapshot {
        YearAuditFindingSnapshot {
            check_id: "T3".to_string(),
            period_key: Some(period.to_string()),
            severity: "WARNING".to_string(),
            message: "Review is missing".to_string(),
            reason: None,
        }
    }

    #[test]
    fn audit_report_title_has_no_internal_state_code() {
        let title = audit_report_title(2026);
        assert_eq!(title, "2026 DENETİM RAPORU");
        assert!(!title
            .as_bytes()
            .windows(2)
            .any(|w| w[0] == b'Y' && w[1].is_ascii_digit()));
    }

    #[test]
    fn findings_differing_only_by_period_are_one_line() {
        let findings = [finding("2026-01"), finding("2026-02")];
        let grouped = group_by_period(findings.iter());
        assert_eq!(grouped.len(), 1);
        assert_eq!(grouped[0].period_key.as_deref(), Some("2026-01, 2026-02"));
    }
}
