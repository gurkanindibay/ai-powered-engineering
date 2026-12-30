//! PDF rendering for the 8-part year-end pack (FY-3) and unit year statements (FY-4).

use std::collections::HashMap;

use crate::models::{
    FiscalYearSnapshot, FiscalYearSnapshotStatus, BUDGET_APPROVED, BUDGET_DRAFT, BUDGET_FINAL,
    BUDGET_INTERIM, BUDGET_REJECTED, BUDGET_SUPERSEDED,
};
use crate::services::finance_common::{actor_display_name, local_date, site_name, FinanceResult};
use crate::services::receipt_document::{try_amount, DocSection, DocTable, TextDocument};
use crate::state::{AppState, AppStateInner};
use rust_decimal::Decimal;
use sitepulse_domain::domain::PeriodReviewStatus;

use super::{effective_snapshot_status, select_snapshot, unit_year_statement};

mod audit_section;
pub(crate) use audit_section::{format_audit_finding, same_finding};
use audit_section::{live_audit_report, part6_audit_report};

/// A year-end pack or unit year statement ready to render as PDF.
pub struct YearEndPack {
    pub filename: String,
    pub document: TextDocument,
}

/// Renders the 8-part year-end pack PDF solely from the stored `FiscalYearSnapshot` (FY-3).
pub async fn year_end_pack(
    state: &AppState,
    site_id: &str,
    fiscal_year: i32,
    version: Option<i32>,
) -> FinanceResult<YearEndPack> {
    let inner = state.inner.read().await;
    let snapshot = select_snapshot(&inner, site_id, fiscal_year, version)?;
    let local_closed = local_date(&inner, site_id, snapshot.closed_at).format("%d.%m.%Y");
    let suffix = match effective_snapshot_status(&inner, snapshot) {
        FiscalYearSnapshotStatus::Draft => " – Denetim için taslak",
        FiscalYearSnapshotStatus::Final => " – Kesinleşmiş",
        FiscalYearSnapshotStatus::Voided => " – Geçersiz (Y5)",
    };

    let mut sections = vec![
        part1_income_expense(snapshot),
        part2_unit_statements(snapshot),
        part3_debtors(snapshot),
        part4_reserve_and_projects(snapshot),
        part5_governance_events(&inner, snapshot),
        part6_audit_report(&inner, snapshot, live_audit_report(&inner, snapshot)),
        part7_next_year_budget(snapshot),
        part8_month_history(&inner, snapshot),
    ];
    // Only the first year of a site that joined mid-year has this block (OB-14).
    if let Some(block) = &snapshot.opening_balances {
        sections.insert(1, opening_block(block));
    }
    // Only a year in which management changed has a ninth part (TM-8).
    if !snapshot.manager_figures.is_empty() {
        sections.push(part9_manager_figures(snapshot));
    }

    Ok(YearEndPack {
        filename: format!(
            "yil-sonu-paketi-{}-v{}",
            snapshot.fiscal_year, snapshot.snapshot_version
        ),
        document: TextDocument {
            issuer: site_name(&inner, site_id),
            issuer_lines: vec![
                format!(
                    "Mali yıl: {} ({} – {})",
                    snapshot.fiscal_year,
                    snapshot.start_date.format("%d.%m.%Y"),
                    snapshot.end_date.format("%d.%m.%Y")
                ),
                format!(
                    "Kapanış: {} · Kapatan: {} · Sürüm: v{}",
                    local_closed,
                    actor_display_name(&inner, &snapshot.closed_by),
                    snapshot.snapshot_version
                ),
            ],
            title: format!(
                "{} YIL SONU GENEL KURUL DOSYASI{}",
                snapshot.fiscal_year, suffix
            ),
            sections,
            footer: "Bu dosya değişmez mali yıl anlık görüntüsünden (year snapshot) üretilmiştir."
                .to_string(),
        },
    })
}

/// Renders one unit's final year statement PDF solely from the stored `FiscalYearSnapshot` (Y4, FY-4).
pub async fn unit_year_statement_pdf(
    state: &AppState,
    site_id: &str,
    fiscal_year: i32,
    unit_id: &str,
) -> FinanceResult<YearEndPack> {
    let view = unit_year_statement(state, site_id, fiscal_year, unit_id).await?;
    let s = &view.statement;
    let status_label = if view.is_final {
        "Kesinleşmiş Yıl Sonu Ekstresi"
    } else {
        "Denetim İçin Taslak Ekstre"
    };
    let mut carried_rows = Vec::with_capacity(s.carried_forward_debts.len());
    for debt in &s.carried_forward_debts {
        carried_rows.push(vec![
            debt.period_key.clone(),
            debt.due_date.format("%d.%m.%Y").to_string(),
            try_amount(debt.original_amount),
            try_amount(debt.remaining_amount),
        ]);
    }
    let mut sections = vec![DocSection {
        heading: Some("Yıllık hesap özeti".to_string()),
        rows: vec![
            ("Daire".to_string(), s.unit_label.clone()),
            (
                "Açılış bakiyesi (önceki yıllar)".to_string(),
                try_amount(s.opening_balance),
            ),
            ("Yıl içi tahakkuk".to_string(), try_amount(s.accrued)),
            ("Gecikme tazminatı".to_string(), try_amount(s.late_fees)),
            ("Düzeltmeler".to_string(), try_amount(s.adjustments)),
            ("Ödenen".to_string(), try_amount(s.paid)),
            (
                "Kapanış bakiyesi".to_string(),
                try_amount(s.closing_balance),
            ),
        ],
        paragraphs: Vec::new(),
        table: None,
    }];
    if !view.advance_balance.is_zero() {
        sections[0].rows.push((
            "Avans bakiyesi".to_string(),
            try_amount(view.advance_balance),
        ));
    }
    if !s.opening_credit.is_zero() {
        // OB-15: the opening credit is its own line, after the opening debt.
        sections[0].rows.insert(
            2,
            (
                "Devir alacağı (avans)".to_string(),
                try_amount(s.opening_credit),
            ),
        );
    }
    if !carried_rows.is_empty() {
        sections.push(DocSection {
            heading: Some(
                "Önceki dönemlerden devreden ve kapanışta hâlâ ödenmemiş borçlar (orijinal vadesiyle)"
                    .to_string(),
            ),
            rows: Vec::new(),
            paragraphs: vec![
                "Kapanış itibarıyla hâlâ ödenmemiş olan önceki dönem borçlarıdır; yıl sonunda taşınmaz veya yeniden oluşturulmaz, orijinal dönemine bağlı kalır (FY-4)."
                    .to_string(),
            ],
            table: Some(DocTable {
                headers: vec![
                    "Dönem".to_string(),
                    "Vade".to_string(),
                    "Asıl tutar".to_string(),
                    "Kalan".to_string(),
                ],
                rows: carried_rows,
            }),
        });
    }
    Ok(YearEndPack {
        filename: format!(
            "yil-ekstresi-{}-{}-v{}",
            view.fiscal_year, s.unit_id, view.snapshot_version
        ),
        document: TextDocument {
            issuer: view.site_name,
            issuer_lines: vec![
                format!("Daire: {}", s.unit_label),
                format!(
                    "Mali yıl: {} ({} – {})",
                    view.fiscal_year,
                    view.period_start.format("%d.%m.%Y"),
                    view.period_end.format("%d.%m.%Y")
                ),
            ],
            title: format!(
                "{} DAİRE YIL SONU EKSTRESİ – {}",
                view.fiscal_year, status_label
            ),
            sections,
            footer: "Bu ekstre değişmez mali yıl anlık görüntüsünden üretilmiştir.".to_string(),
        },
    })
}

fn part1_income_expense(snapshot: &FiscalYearSnapshot) -> DocSection {
    let mut rows = vec![
        (
            "Toplam gelir (tahakkuk)".to_string(),
            try_amount(snapshot.total_income),
        ),
        (
            "Toplam gider".to_string(),
            try_amount(snapshot.total_expense),
        ),
        (
            "Net fark".to_string(),
            try_amount(snapshot.total_income - snapshot.total_expense),
        ),
    ];
    for line in &snapshot.income {
        rows.push((
            format!("Gelir · {} {}", line.account_code, line.account_name),
            try_amount(line.amount),
        ));
    }
    for line in &snapshot.expense {
        rows.push((
            format!("Gider · {} {}", line.account_code, line.account_name),
            try_amount(line.amount),
        ));
    }
    DocSection {
        heading: Some("1. Gelir ve gider raporu".to_string()),
        rows,
        paragraphs: Vec::new(),
        table: None,
    }
}

fn opening_block(block: &crate::models::OpeningBlock) -> DocSection {
    DocSection {
        heading: Some(format!(
            "Açılış bakiyeleri (devir, {})",
            block.opening_date.format("%d.%m.%Y")
        )),
        rows: [
            ("Kasa", block.cash),
            ("Banka", block.bank),
            ("Alacaklar (devir borçları)", block.receivables),
            ("Daire alacakları (avans)", block.credits),
            ("Yedek akçe", block.reserve),
            ("Ödenmemiş faturalar", block.vendor_payables),
        ]
        .into_iter()
        .map(|(label, amount)| (label.to_string(), try_amount(amount)))
        .collect(),
        paragraphs: Vec::new(),
        table: None,
    }
}

fn part2_unit_statements(snapshot: &FiscalYearSnapshot) -> DocSection {
    let mut units: Vec<&crate::models::FiscalYearUnitBalance> = snapshot.units.iter().collect();
    units.sort_by(|a, b| {
        sitepulse_domain::domain::flat_key(&a.unit_label)
            .cmp(&sitepulse_domain::domain::flat_key(&b.unit_label))
    });
    let mut advance_by_unit: HashMap<&str, Decimal> = HashMap::with_capacity(units.len());
    for row in &snapshot.person_balances {
        *advance_by_unit
            .entry(row.unit_id.as_str())
            .or_insert(Decimal::ZERO) += row.advance_balance;
    }
    let unit_advance = |unit_id: &str| {
        advance_by_unit
            .get(unit_id)
            .copied()
            .unwrap_or(Decimal::ZERO)
    };
    let rows = units
        .iter()
        .map(|u| {
            vec![
                u.unit_label.clone(),
                try_amount(u.opening_balance),
                try_amount(u.accrued),
                try_amount(u.paid),
                try_amount(u.late_fees),
                try_amount(u.adjustments),
                try_amount(u.closing_balance),
                try_amount(unit_advance(&u.unit_id)),
            ]
        })
        .chain((!units.is_empty()).then(|| {
            let total = |figure: fn(&crate::models::FiscalYearUnitBalance) -> Decimal| {
                try_amount(units.iter().copied().map(figure).sum())
            };
            let total_advance: Decimal = units.iter().map(|u| unit_advance(&u.unit_id)).sum();
            vec![
                "Toplam".to_string(),
                total(|u| u.opening_balance),
                total(|u| u.accrued),
                total(|u| u.paid),
                total(|u| u.late_fees),
                total(|u| u.adjustments),
                total(|u| u.closing_balance),
                try_amount(total_advance),
            ]
        }))
        .collect();
    DocSection {
        heading: Some("2. Daire bazında yıl sonu hesap özeti".to_string()),
        rows: Vec::new(),
        paragraphs: Vec::new(),
        table: Some(DocTable {
            headers: vec![
                "Daire".to_string(),
                "Açılış".to_string(),
                "Tahakkuk".to_string(),
                "Ödenen".to_string(),
                "Gecikme".to_string(),
                "Düzeltme".to_string(),
                "Kapanış".to_string(),
                "Avans".to_string(),
            ],
            rows,
        }),
    }
}

fn part3_debtors(snapshot: &FiscalYearSnapshot) -> DocSection {
    let rows = snapshot
        .debtors
        .iter()
        .map(|d| {
            vec![
                d.unit_label.clone(),
                try_amount(d.balance),
                d.oldest_due_date
                    .map(|dt| dt.format("%d.%m.%Y").to_string())
                    .unwrap_or_else(|| "—".to_string()),
                format!("{} gün", d.days_overdue),
            ]
        })
        .collect::<Vec<_>>();
    let paragraphs = if rows.is_empty() {
        vec!["Vadesi geçmiş borçlu daire bulunmamaktadır.".to_string()]
    } else {
        Vec::new()
    };
    DocSection {
        heading: Some("3. Borçlu listesi ve yaşlandırma".to_string()),
        rows: Vec::new(),
        paragraphs,
        table: (!rows.is_empty()).then_some(DocTable {
            headers: vec![
                "Daire".to_string(),
                "Bakiye".to_string(),
                "En eski vade".to_string(),
                "Gecikme".to_string(),
            ],
            rows,
        }),
    }
}

fn part4_reserve_and_projects(snapshot: &FiscalYearSnapshot) -> DocSection {
    let project_rows = snapshot
        .projects
        .iter()
        .map(|p| {
            vec![
                p.name.clone(),
                try_amount(p.collected),
                try_amount(p.disbursed),
                try_amount(p.remaining),
            ]
        })
        .collect::<Vec<_>>();
    DocSection {
        heading: Some("4. Yedek akçe ve sermaye projeleri".to_string()),
        rows: vec![(
            "Yedek akçe bakiyesi".to_string(),
            try_amount(snapshot.reserve_balance),
        )],
        paragraphs: Vec::new(),
        table: (!project_rows.is_empty()).then_some(DocTable {
            headers: vec![
                "Proje".to_string(),
                "Toplanan".to_string(),
                "Harcanan".to_string(),
                "Bakiye".to_string(),
            ],
            rows: project_rows,
        }),
    }
}

fn part5_governance_events(inner: &AppStateInner, snapshot: &FiscalYearSnapshot) -> DocSection {
    let paragraphs = if snapshot.adjustments_and_reopens.is_empty() {
        vec!["Dönem içi düzeltme, sorumluluk devri veya yeniden açma kaydı yoktur.".to_string()]
    } else {
        snapshot
            .adjustments_and_reopens
            .iter()
            .map(|e| {
                let approver = e
                    .decided_by
                    .as_deref()
                    .map_or_else(|| "—".to_string(), |a| actor_display_name(inner, a));
                let self_tag = if e.self_approved {
                    " [kendi onayı]"
                } else {
                    ""
                };
                let period_tag = e
                    .period_key
                    .as_deref()
                    .map(|p| format!(" ({p})"))
                    .unwrap_or_default();
                format!(
                    "{}{}: {} · Talep: {} · Onay: {}{}",
                    e.event_kind,
                    period_tag,
                    e.reason,
                    actor_display_name(inner, &e.requested_by),
                    approver,
                    self_tag
                )
            })
            .collect()
    };
    DocSection {
        heading: Some(
            "5. Geçmiş dönem düzeltmeleri, sorumluluk devirleri ve yeniden açmalar".to_string(),
        ),
        rows: Vec::new(),
        paragraphs,
        table: None,
    }
}

/// Turkish label printed in the "Durum" row of part 7, never the raw status code.
fn budget_status_label(status: &str) -> &'static str {
    match status.trim().to_ascii_uppercase().as_str() {
        BUDGET_DRAFT => "Taslak",
        BUDGET_INTERIM => "Geçici proje (yürürlükte)",
        BUDGET_APPROVED => "Genel kurul onaylı",
        BUDGET_FINAL => "Kesinleşti",
        BUDGET_REJECTED => "Reddedildi",
        BUDGET_SUPERSEDED => "Yerine yenisi geçti",
        _ => "Bilinmiyor",
    }
}

fn part7_next_year_budget(snapshot: &FiscalYearSnapshot) -> DocSection {
    match &snapshot.next_year_budget {
        Some(budget) => DocSection {
            heading: Some("7. Gelecek yıl işletme projesi".to_string()),
            rows: vec![
                ("Bütçe yılı".to_string(), budget.fiscal_year.to_string()),
                (
                    "Durum".to_string(),
                    budget_status_label(&budget.status).to_string(),
                ),
                ("Toplam".to_string(), try_amount(budget.total_annual_amount)),
            ],
            paragraphs: Vec::new(),
            table: Some(DocTable {
                headers: vec![
                    "Kategori".to_string(),
                    "Kalem".to_string(),
                    "Yıllık tutar".to_string(),
                ],
                rows: budget
                    .lines
                    .iter()
                    .map(|l| {
                        vec![
                            l.category.clone(),
                            l.label.clone(),
                            try_amount(l.annual_amount),
                        ]
                    })
                    .collect(),
            }),
        },
        None => DocSection {
            heading: Some("7. Gelecek yıl işletme projesi".to_string()),
            rows: Vec::new(),
            paragraphs: vec!["Gelecek yıl için işletme projesi bulunmamaktadır.".to_string()],
            table: None,
        },
    }
}

/// Turkish label printed in the "Denetim" column of part 8, never the raw status code.
fn review_status_label(status: PeriodReviewStatus) -> String {
    match status {
        PeriodReviewStatus::AwaitingReview => "İnceleme bekliyor",
        PeriodReviewStatus::Reviewed => "İncelendi",
        PeriodReviewStatus::FindingRaised => "Bulgu bildirildi",
        PeriodReviewStatus::FindingResolved => "Bulgu çözüldü",
    }
    .to_string()
}

/// `2026-01` as `Ocak 2026`; anything else is returned unchanged.
pub(super) fn turkish_month(period_key: &str) -> String {
    const MONTHS: [&str; 12] = [
        "Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim",
        "Kasım", "Aralık",
    ];
    period_key
        .split_once('-')
        .and_then(|(year, month)| {
            let name = MONTHS.get(month.parse::<usize>().ok()?.checked_sub(1)?)?;
            Some(format!("{name} {year}"))
        })
        .unwrap_or_else(|| period_key.to_string())
}

fn part8_month_history(inner: &AppStateInner, snapshot: &FiscalYearSnapshot) -> DocSection {
    let rows = snapshot
        .months
        .iter()
        .filter(|m| !m.before_start)
        .map(|m| {
            let closed_at = m
                .closed_at
                .map(|dt| {
                    local_date(inner, &snapshot.site_id, dt)
                        .format("%d.%m.%Y")
                        .to_string()
                })
                .unwrap_or_else(|| "—".to_string());
            let closed_by = m
                .closed_by
                .as_deref()
                .map_or_else(|| "—".to_string(), |a| actor_display_name(inner, a));
            let version = m
                .snapshot_version
                .map(|v| format!("v{v}"))
                .unwrap_or_else(|| "—".to_string());
            let review = m
                .review_status
                .map(review_status_label)
                .unwrap_or_else(|| "—".to_string());
            vec![
                turkish_month(&m.period_key),
                closed_at,
                closed_by,
                version,
                review,
            ]
        })
        .collect();
    DocSection {
        heading: Some("8. Aylık kapanış geçmişi".to_string()),
        rows: Vec::new(),
        paragraphs: Vec::new(),
        table: Some(DocTable {
            headers: vec![
                "Dönem".to_string(),
                "Kapanış".to_string(),
                "Kapatan".to_string(),
                "Sürüm".to_string(),
                "Denetim".to_string(),
            ],
            rows,
        }),
    }
}

fn part9_manager_figures(snapshot: &FiscalYearSnapshot) -> DocSection {
    DocSection {
        heading: Some("9. Yönetici bazında rakamlar".to_string()),
        rows: Vec::new(),
        paragraphs: vec![
            "Yıl içinde yönetim değiştiği için gelir ve gider görev süresine göre ayrılmıştır."
                .to_string(),
        ],
        table: Some(DocTable {
            headers: vec![
                "Yönetici".to_string(),
                "Başlangıç".to_string(),
                "Bitiş".to_string(),
                "Gelir".to_string(),
                "Gider".to_string(),
            ],
            rows: snapshot
                .manager_figures
                .iter()
                .map(|m| {
                    vec![
                        m.full_names.join(", "),
                        m.from.format("%d.%m.%Y").to_string(),
                        m.to.format("%d.%m.%Y").to_string(),
                        try_amount(m.total_income),
                        try_amount(m.total_expense),
                    ]
                })
                .collect(),
        }),
    }
}

#[cfg(test)]
mod tests {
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
            start_date: NaiveDate::from_ymd_opt(2026, 1, 1).expect("valid date"),
            end_date: NaiveDate::from_ymd_opt(2026, 12, 31).expect("valid date"),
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
        let votes = section.table.expect("board vote table");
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
}
