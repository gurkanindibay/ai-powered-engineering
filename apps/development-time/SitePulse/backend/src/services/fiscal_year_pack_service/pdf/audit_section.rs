//! Part 6 of the year-end pack: the audit report, its votes and findings.

use crate::models::{
    AuditReportFinding, FiscalYearAuditReport, FiscalYearSnapshot, YearAuditFindingSnapshot,
    YearAuditReportSnapshot,
};
use crate::services::finance_common::user_display_name;
use crate::services::fiscal_year_audit_service::group_by_period;
use crate::services::receipt_document::{DocSection, DocTable};
use crate::state::AppStateInner;

/// The stored audit report of the snapshot's version, which may hold votes and a
/// summary the snapshot does not get until the report is signed.
pub(super) fn live_audit_report<'a>(
    inner: &'a AppStateInner,
    snapshot: &FiscalYearSnapshot,
) -> Option<&'a FiscalYearAuditReport> {
    inner.fiscal_year_audit_reports.iter().find(|r| {
        crate::auth::same_id(&r.site_id, &snapshot.site_id)
            && r.fiscal_year == snapshot.fiscal_year
            && r.snapshot_version == snapshot.snapshot_version
            && r.status != "VOIDED"
    })
}

pub(super) fn part6_audit_report(
    inner: &AppStateInner,
    snapshot: &FiscalYearSnapshot,
    live: Option<&FiscalYearAuditReport>,
) -> DocSection {
    let stored: Option<&YearAuditReportSnapshot> = snapshot.audit_report.as_ref();
    // "No independent review" is only true once the manager has recorded it (RL-3).
    // A snapshot taken at close carries the flag merely because nobody signed yet.
    let declared_none = live.map_or_else(
        || stored.is_some_and(|a| a.no_independent_review && a.signed_at.is_some()),
        |r| r.no_independent_review,
    );
    let signed = live.map_or_else(
        || stored.is_some_and(|a| a.signed_at.is_some()),
        |r| r.status == "SIGNED",
    );
    let mut paragraphs = vec![if declared_none {
        "Bağımsız denetim yok."
    } else if signed {
        "Denetim raporu imzalandı."
    } else {
        "Denetim raporu henüz imzalanmadı (imza bekliyor)."
    }
    .to_string()];

    let summary = live
        .and_then(|r| r.summary.as_ref())
        .or_else(|| stored.and_then(|a| a.summary.as_ref()));
    paragraphs.extend(summary.cloned());
    let signatures = live.map_or_else(
        || stored.map_or(&[][..], |a| &a.signatures),
        |r| &r.signatures,
    );
    // Same vote table as the audit report PDF. Only the stored (signed) findings
    // are grouped by period; unsigned live ones below stay one per period.
    let vote_rows: Vec<Vec<String>> = signatures
        .iter()
        .map(|sig| {
            let vote = match sig.vote {
                crate::models::AuditBoardVote::Approve => "Onay",
                crate::models::AuditBoardVote::Dissent => "Şerh",
            };
            vec![
                user_display_name(inner, &sig.user_id, &sig.email),
                vote.to_string(),
                sig.dissent_note.clone().unwrap_or_else(|| "—".to_string()),
            ]
        })
        .collect();
    for f in group_by_period(stored.iter().flat_map(|a| &a.findings)) {
        paragraphs.push(format_audit_finding(&f));
    }
    // Findings recorded on a still unsigned report are not in the snapshot yet.
    for f in live.iter().flat_map(|r| &r.findings) {
        if !stored.is_some_and(|a| a.findings.iter().any(|s| same_finding(s, f))) {
            paragraphs.push(format_audit_finding(
                &crate::models::YearAuditFindingSnapshot {
                    check_id: f.id.clone(),
                    period_key: f.period_key.clone(),
                    severity: f.severity.clone(),
                    message: f.message.clone(),
                    reason: None,
                },
            ));
        }
    }
    if stored.is_none() {
        for w in &snapshot.accepted_warnings {
            paragraphs.push(format!(
                "{} · Gerekçe: {}",
                accepted_warning_label(&w.check_id),
                w.reason
            ));
        }
    }
    DocSection {
        heading: Some("6. Denetim raporu ve bulgular".to_string()),
        rows: Vec::new(),
        paragraphs,
        table: (!vote_rows.is_empty()).then(|| DocTable {
            headers: vec!["Üye".to_string(), "Oy".to_string(), "Şerh notu".to_string()],
            rows: vote_rows,
        }),
    }
}

/// Whether a snapshot finding and a report finding are the same one. A close
/// finding's `check_id` is a rule code (`T3`, `YC5`) while a report finding's `id`
/// is chosen by the auditor, so they are matched on period and message; the ids
/// only decide when there is no message.
pub(crate) fn same_finding(stored: &YearAuditFindingSnapshot, own: &AuditReportFinding) -> bool {
    let message = own.message.trim();
    stored.period_key == own.period_key
        && if message.is_empty() {
            stored.message.trim().is_empty() && stored.check_id == own.id
        } else {
            stored.message.trim() == message
        }
}

/// Turkish label for a year-close check id printed in part 6, never the raw code.
fn accepted_warning_label(check_id: &str) -> &'static str {
    match check_id {
        "YC1" => "Yılın bütün ayları kapalı olmalı.",
        "YC2" => "Bekleyen yeniden açma isteği olmamalı.",
        "YC3" => "Yıl sonu banka bakiyeleri ekstre ile tutmalı.",
        "YC4" => "Yedek akçe ve proje bakiyeleri defterle tutmalı.",
        "YC5" => "Her inceleme döneminin denetçi incelemesi tamamlanmalı.",
        "YC6" => "Gelecek yılın işletme projesi hazır olmalı.",
        _ => "Kontrol uyarısı.",
    }
}

fn is_year_check_id(check_id: &str) -> bool {
    matches!(check_id, "YC1" | "YC2" | "YC3" | "YC4" | "YC5" | "YC6")
}

/// Turkish word for a finding severity printed in part 6, never the raw code.
fn finding_severity_label(severity: &str) -> &'static str {
    match severity.to_ascii_uppercase().as_str() {
        "WARNING" => "Uyarı",
        "FINDING" => "Bulgu",
        "RESOLVED" => "Çözüldü",
        "BLOCKING" => "Engelleyici",
        "INFO" => "Bilgi",
        _ => "Bulgu",
    }
}

pub(crate) fn format_audit_finding(finding: &crate::models::YearAuditFindingSnapshot) -> String {
    let severity_tag = if finding.severity.eq_ignore_ascii_case("WARNING") {
        String::new()
    } else {
        format!(" · {}", finding_severity_label(&finding.severity))
    };
    let reason = finding
        .reason
        .as_deref()
        .map(|r| format!(" · Gerekçe: {r}"))
        .unwrap_or_default();
    let period = finding
        .period_key
        .as_deref()
        .map(|p| {
            let months: Vec<String> = p.split(", ").map(super::turkish_month).collect();
            format!(" ({})", months.join(", "))
        })
        .unwrap_or_default();

    if is_year_check_id(&finding.check_id) {
        let label = accepted_warning_label(&finding.check_id);
        return format!("{label}{period}{severity_tag}{reason}");
    }

    let message = finding.message.trim();
    let label = if finding.check_id == "T3" {
        "Dönem inceleme bulgusu"
    } else {
        "Denetim bulgusu"
    };
    if message.is_empty() {
        format!("{label}{period}{severity_tag}{reason}")
    } else {
        format!("{label}{period}{severity_tag}: {message}{reason}")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn stored(check_id: &str, period: &str, message: &str) -> YearAuditFindingSnapshot {
        YearAuditFindingSnapshot {
            check_id: check_id.to_string(),
            period_key: Some(period.to_string()),
            severity: "FINDING".to_string(),
            message: message.to_string(),
            reason: None,
        }
    }

    #[test]
    fn a_grouped_finding_names_its_months() {
        let finding = stored("T3", "2026-09, 2026-12", "Fark var");

        let line = format_audit_finding(&finding);

        assert!(line.contains("(Eylül 2026, Aralık 2026)"), "{line}");
    }

    #[test]
    fn findings_match_on_period_and_message_across_id_spaces() {
        let own = AuditReportFinding {
            id: "f-1".to_string(),
            period_key: Some("2026-03".to_string()),
            severity: "FINDING".to_string(),
            message: "Fatura eksik".to_string(),
            blocking: false,
            resolved: false,
        };
        assert!(same_finding(
            &stored("T3", "2026-03", "Fatura eksik "),
            &own
        ));
        assert!(!same_finding(
            &stored("T3", "2026-04", "Fatura eksik"),
            &own
        ));
        assert!(!same_finding(
            &stored("f-1", "2026-03", "Makbuz eksik"),
            &own
        ));
    }
}
