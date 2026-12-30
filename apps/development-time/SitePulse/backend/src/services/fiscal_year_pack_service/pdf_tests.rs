use super::*;
use crate::models::{
    AcceptedYearWarning, AuditBoardMemberSignature, AuditBoardVote, YearAuditFindingSnapshot,
    YearAuditReportSnapshot,
};
use chrono::{DateTime, NaiveDate};
use rust_decimal::Decimal;

fn sample_snapshot() -> FiscalYearSnapshot {
    FiscalYearSnapshot {
        site_id: "1".to_string(),
        fiscal_year_id: "fy-2026".to_string(),
        fiscal_year: 2026,
        snapshot_version: 1,
        start_date: NaiveDate::from_ymd_opt(2026, 1, 1).unwrap_or_else(|| panic!("valid date")),
        end_date: NaiveDate::from_ymd_opt(2026, 12, 31).unwrap_or_else(|| panic!("valid date")),
        total_income: Decimal::ZERO,
        total_expense: Decimal::ZERO,
        income: Vec::new(),
        expense: Vec::new(),
        units: Vec::new(),
        unassigned_receivables: Decimal::ZERO,
        opening_balances: None,
        debtors: Vec::new(),
        reserve_balance: Decimal::ZERO,
        projects: Vec::new(),
        months: Vec::new(),
        accepted_warnings: Vec::new(),
        closed_by: "manager@site.test".to_string(),
        closed_at: DateTime::UNIX_EPOCH,
        snapshot_status: FiscalYearSnapshotStatus::Draft,
        finalized_by: None,
        finalized_at: None,
        adjustments_and_reopens: Vec::new(),
        audit_report: None,
        next_year_budget: None,
        manager_figures: Vec::new(),
        person_balances: Vec::new(),
    }
}

#[test]
fn review_status_labels_are_turkish_and_never_raw_codes() {
    let all = [
        PeriodReviewStatus::AwaitingReview,
        PeriodReviewStatus::Reviewed,
        PeriodReviewStatus::FindingRaised,
        PeriodReviewStatus::FindingResolved,
    ];
    let labels: Vec<String> = all.iter().copied().map(review_status_label).collect();
    for (status, label) in all.iter().zip(&labels) {
        assert_ne!(label, &format!("{status:?}"));
        assert_ne!(label, status.as_str());
    }
    let mut unique = labels.clone();
    unique.sort();
    unique.dedup();
    assert_eq!(unique.len(), labels.len(), "every status has its own label");
    assert_eq!(labels[1], "İncelendi");
}

#[test]
fn part6_with_independent_review_prints_turkish_labels_and_no_codes() {
    let mut snapshot = sample_snapshot();
    snapshot.audit_report = Some(YearAuditReportSnapshot {
        no_independent_review: false,
        auditor_name: Some("auditor@site.test".to_string()),
        signed_at: Some(DateTime::UNIX_EPOCH),
        summary: Some("Denetim raporu onaylandı.".to_string()),
        signatures: vec![AuditBoardMemberSignature {
            user_id: "u1".to_string(),
            email: "board1@site.test".to_string(),
            vote: AuditBoardVote::Approve,
            dissent_note: None,
            signed_at: DateTime::UNIX_EPOCH,
        }],
        findings: vec![
            YearAuditFindingSnapshot {
                check_id: "YC6".to_string(),
                period_key: None,
                severity: "WARNING".to_string(),
                message: "YC6".to_string(),
                reason: Some("Bütçe toplantı sonrası onaylanacak.".to_string()),
            },
            YearAuditFindingSnapshot {
                check_id: "YC5".to_string(),
                period_key: Some("2026-06".to_string()),
                severity: "WARNING".to_string(),
                message: "Some future English wording".to_string(),
                reason: None,
            },
            YearAuditFindingSnapshot {
                check_id: "YC5".to_string(),
                period_key: Some("2026-12".to_string()),
                severity: "WARNING".to_string(),
                message: "Some future English wording".to_string(),
                reason: None,
            },
            YearAuditFindingSnapshot {
                check_id: "YC4".to_string(),
                period_key: None,
                severity: "WARNING".to_string(),
                message: "Reserve mismatch from producer".to_string(),
                reason: Some("Mutabakat bekleniyor.".to_string()),
            },
            YearAuditFindingSnapshot {
                check_id: "T3".to_string(),
                period_key: Some("2026-03".to_string()),
                severity: "RESOLVED".to_string(),
                message: "Fatura eksikti".to_string(),
                reason: Some("Fatura eklendi".to_string()),
            },
            YearAuditFindingSnapshot {
                check_id: "finding-uuid-42".to_string(),
                period_key: Some("2026-09".to_string()),
                severity: "BLOCKING".to_string(),
                message: "Kasa farkı var".to_string(),
                reason: None,
            },
        ],
    });

    let state = AppStateInner::default();
    let section = part6_audit_report(&state, &snapshot, None);
    assert_eq!(
        section.heading.as_deref(),
        Some("6. Denetim raporu ve bulgular")
    );
    assert_eq!(
        section.paragraphs,
        vec![
            "Denetim raporu imzalandı.",
            "Denetim raporu onaylandı.",
            "Gelecek yılın işletme projesi hazır olmalı. · Gerekçe: Bütçe toplantı sonrası onaylanacak.",
            "Her inceleme döneminin denetçi incelemesi tamamlanmalı. (Haziran 2026, Aralık 2026)",
            "Yedek akçe ve proje bakiyeleri defterle tutmalı. · Gerekçe: Mutabakat bekleniyor.",
            "Dönem inceleme bulgusu (Mart 2026) · Çözüldü: Fatura eksikti · Gerekçe: Fatura eklendi",
            "Denetim bulgusu (Eylül 2026) · Engelleyici: Kasa farkı var",
        ]
    );
    let votes = section.table.unwrap_or_else(|| panic!("board vote table"));
    assert_eq!(votes.headers, ["Üye", "Oy", "Şerh notu"]);
    assert_eq!(votes.rows, [["board1@site.test", "Onay", "—"]]);
}

#[test]
fn part8_month_column_is_turkish() {
    assert_eq!(turkish_month("2026-01"), "Ocak 2026");
    assert_eq!(turkish_month("2026-13"), "2026-13");
}

#[test]
fn part6_without_independent_review_prints_turkish_warning_labels_and_no_codes() {
    let mut snapshot = sample_snapshot();
    snapshot.audit_report = None;
    snapshot.accepted_warnings = vec![
        AcceptedYearWarning {
            check_id: "YC5".to_string(),
            reason: "Denetçi görevlendirilmedi.".to_string(),
        },
        AcceptedYearWarning {
            check_id: "YC6".to_string(),
            reason: "Genel kurul tarihini bekliyoruz.".to_string(),
        },
    ];

    let state = AppStateInner::default();
    let section = part6_audit_report(&state, &snapshot, None);
    assert_eq!(
        section.heading.as_deref(),
        Some("6. Denetim raporu ve bulgular")
    );
    assert_eq!(
        section.paragraphs,
        vec![
            "Denetim raporu henüz imzalanmadı (imza bekliyor).",
            "Her inceleme döneminin denetçi incelemesi tamamlanmalı. · Gerekçe: Denetçi görevlendirilmedi.",
            "Gelecek yılın işletme projesi hazır olmalı. · Gerekçe: Genel kurul tarihini bekliyoruz.",
        ]
    );
}

#[test]
fn budget_status_labels_are_turkish_and_never_raw_codes() {
    let expected = [
        (BUDGET_DRAFT, "Taslak"),
        (BUDGET_INTERIM, "Geçici proje (yürürlükte)"),
        (BUDGET_APPROVED, "Genel kurul onaylı"),
        (BUDGET_FINAL, "Kesinleşti"),
        (BUDGET_REJECTED, "Reddedildi"),
        (BUDGET_SUPERSEDED, "Yerine yenisi geçti"),
    ];
    let mut unique = Vec::with_capacity(expected.len());
    for (status, turkish) in expected {
        let label = budget_status_label(status);
        assert_eq!(label, turkish);
        assert_ne!(label, status);
        assert_eq!(
            budget_status_label(&format!(" {} ", status.to_lowercase())),
            turkish
        );
        unique.push(label);

        let mut snapshot = sample_snapshot();
        snapshot.next_year_budget = Some(crate::models::YearBudgetDraftSnapshot {
            budget_id: "b-1".to_string(),
            fiscal_year: 2027,
            status: status.to_string(),
            total_annual_amount: Decimal::new(100000, 2),
            lines: Vec::new(),
        });
        let section = part7_next_year_budget(&snapshot);
        assert!(
            section
                .rows
                .contains(&("Durum".to_string(), turkish.to_string())),
            "part 7 must print {turkish} for {status}, got {:?}",
            section.rows
        );
    }
    unique.sort();
    unique.dedup();
    assert_eq!(
        unique.len(),
        expected.len(),
        "every status has its own label"
    );
    assert_eq!(budget_status_label("UNKNOWN_FUTURE"), "Bilinmiyor");
}

#[test]
fn year_pack_localizes_budget_categories_and_preserves_custom_descriptions() {
    let mut snapshot = sample_snapshot();
    snapshot.next_year_budget = Some(crate::models::YearBudgetDraftSnapshot {
        budget_id: "budget".to_string(),
        fiscal_year: 2027,
        status: BUDGET_DRAFT.to_string(),
        total_annual_amount: Decimal::new(84000, 0),
        lines: vec![
            crate::models::YearBudgetLineSnapshot {
                category: "CLEANING".to_string(),
                label: "CLEANING".to_string(),
                annual_amount: Decimal::new(84000, 0),
            },
            crate::models::YearBudgetLineSnapshot {
                category: "MAINTENANCE".to_string(),
                label: "Asansör bakımı".to_string(),
                annual_amount: Decimal::new(1000, 0),
            },
        ],
    });
    let table = part7_next_year_budget(&snapshot).table;
    assert!(table.is_some());
    let rows = table.map(|table| table.rows).unwrap_or_default();
    assert_eq!(&rows[0][..2], &["Temizlik", "Temizlik"]);
    assert_eq!(&rows[1][..2], &["Bakım-onarım", "Asansör bakımı"]);
    for category in crate::models::BUDGET_CATEGORIES {
        assert_ne!(budget_category_label(category), "Bilinmiyor");
    }
    assert_eq!(budget_category_label("UNKNOWN"), "Bilinmiyor");
    assert_eq!(budget_category_label("Özel gider"), "Özel gider");
}

#[test]
fn year_pack_localizes_governance_events_from_stored_snapshots() {
    let mut snapshot = sample_snapshot();
    snapshot
        .adjustments_and_reopens
        .push(crate::models::YearGovernanceEventSnapshot {
            event_kind: "CORRECTION (CANCEL)".to_string(),
            reference_id: "correction".to_string(),
            period_key: Some("Aralık 2026".to_string()),
            unit_id: None,
            amount: None,
            reason: "Reason".to_string(),
            requested_by: "requester".to_string(),
            decided_by: None,
            decided_at: None,
            self_approved: false,
        });
    let section = part5_governance_events(&AppStateInner::default(), &snapshot);
    assert!(section.paragraphs[0].starts_with("Düzeltme (İptal) (Aralık 2026):"));
    assert_eq!(governance_event_label("REOPEN"), "Yeniden açma");
    assert_eq!(
        governance_event_label("ADJUSTMENT (PRINCIPAL_WRITE_OFF)"),
        "Hesap düzeltmesi (Ana para silme)"
    );
    assert_eq!(
        governance_event_label("RESPONSIBILITY_TRANSFER (CANCEL)"),
        "Sorumluluk devri (İptal)"
    );
    assert_eq!(
        governance_event_label("Özel işlem (Açıklama)"),
        "Özel işlem (Açıklama)"
    );
    assert_eq!(
        governance_event_label("UNKNOWN (FUTURE)"),
        "Yönetim işlemi (Diğer)"
    );
}
