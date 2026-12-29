//! One line per missing auditor review in the year-end audit findings.

use crate::models::YearAuditFindingSnapshot;

/// The missing-review warning is listed once: when months name it, the
/// accepted year warning only contributes its reason to them (#2088).
pub(super) fn merge_review_warnings(findings: &mut Vec<YearAuditFindingSnapshot>) {
    let names_months = |f: &YearAuditFindingSnapshot| f.check_id == "YC5" && f.period_key.is_some();
    if !findings.iter().any(names_months) {
        return;
    }
    let reason = findings
        .iter()
        .find(|f| f.check_id == "YC5" && f.period_key.is_none())
        .and_then(|f| f.reason.clone());
    findings.retain(|f| f.check_id != "YC5" || f.period_key.is_some());
    for finding in findings.iter_mut().filter(|f| f.check_id == "YC5") {
        finding.reason = reason.clone();
    }
}

#[cfg(test)]
mod review_warning_tests {
    use super::{merge_review_warnings, YearAuditFindingSnapshot};

    fn warning(period: Option<&str>, reason: Option<&str>) -> YearAuditFindingSnapshot {
        YearAuditFindingSnapshot {
            check_id: "YC5".to_string(),
            period_key: period.map(str::to_string),
            severity: "WARNING".to_string(),
            message: String::new(),
            reason: reason.map(str::to_string),
        }
    }

    #[test]
    fn the_missing_review_warning_is_listed_once_with_its_reason() {
        let mut findings = vec![warning(None, Some("Kabul")), warning(Some("2026-06"), None)];

        merge_review_warnings(&mut findings);

        assert_eq!(findings, vec![warning(Some("2026-06"), Some("Kabul"))]);
    }
}
