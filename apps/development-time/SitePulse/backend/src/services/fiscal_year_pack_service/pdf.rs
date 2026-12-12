//! PDF rendering for the 8-part year-end pack (FY-3) and unit year statements (FY-4).

use crate::models::{FiscalYearSnapshot, FiscalYearSnapshotStatus};
use crate::services::finance_common::{local_date, site_name, FinanceResult};
use crate::services::receipt_document::{try_amount, DocSection, DocTable, TextDocument};
use crate::state::{AppState, AppStateInner};
use sitepulse_domain::domain::PeriodReviewStatus;

use super::{effective_snapshot_status, select_snapshot, unit_year_statement};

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
        part5_governance_events(snapshot),
        part6_audit_report(snapshot),
        part7_next_year_budget(snapshot),
        part8_month_history(&inner, snapshot),
    ];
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
                    local_closed, snapshot.closed_by, snapshot.snapshot_version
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
            "Toplam gelir".to_string(),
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

fn part2_unit_statements(snapshot: &FiscalYearSnapshot) -> DocSection {
    let rows = snapshot
        .units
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
            ]
        })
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

fn part5_governance_events(snapshot: &FiscalYearSnapshot) -> DocSection {
    let paragraphs = if snapshot.adjustments_and_reopens.is_empty() {
        vec!["Dönem içi düzeltme, sorumluluk devri veya yeniden açma kaydı yoktur.".to_string()]
    } else {
        snapshot
            .adjustments_and_reopens
            .iter()
            .map(|e| {
                let approver = e.decided_by.as_deref().unwrap_or("—");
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
                    e.event_kind, period_tag, e.reason, e.requested_by, approver, self_tag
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

fn part6_audit_report(snapshot: &FiscalYearSnapshot) -> DocSection {
    let mut paragraphs = Vec::new();
    match &snapshot.audit_report {
        Some(audit) => {
            if audit.no_independent_review {
                paragraphs.push("Bağımsız denetim yok (no independent review).".to_string());
            } else if let Some(summary) = &audit.summary {
                paragraphs.push(summary.clone());
            }
            for sig in &audit.signatures {
                let vote = match sig.vote {
                    crate::models::AuditBoardVote::Approve => "Onay",
                    crate::models::AuditBoardVote::Dissent => "Şerh",
                };
                let note = sig
                    .dissent_note
                    .as_deref()
                    .map(|n| format!(" · Şerh notu: {n}"))
                    .unwrap_or_default();
                paragraphs.push(format!("Kurul üyesi {} [{}]{}", sig.email, vote, note));
            }
            for f in &audit.findings {
                let reason = f
                    .reason
                    .as_deref()
                    .map(|r| format!(" · Gerekçe: {r}"))
                    .unwrap_or_default();
                paragraphs.push(format!(
                    "{} [{}]: {}{}",
                    f.check_id, f.severity, f.message, reason
                ));
            }
        }
        None => {
            paragraphs.push("Bağımsız denetim yok (no independent review).".to_string());
            for w in &snapshot.accepted_warnings {
                paragraphs.push(format!("{} [WARNING] · Gerekçe: {}", w.check_id, w.reason));
            }
        }
    }
    DocSection {
        heading: Some("6. Denetim raporu ve bulgular".to_string()),
        rows: Vec::new(),
        paragraphs,
        table: None,
    }
}

fn part7_next_year_budget(snapshot: &FiscalYearSnapshot) -> DocSection {
    match &snapshot.next_year_budget {
        Some(budget) => DocSection {
            heading: Some("7. Gelecek yıl işletme projesi taslağı".to_string()),
            rows: vec![
                ("Bütçe yılı".to_string(), budget.fiscal_year.to_string()),
                ("Durum".to_string(), budget.status.clone()),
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
            heading: Some("7. Gelecek yıl işletme projesi taslağı".to_string()),
            rows: Vec::new(),
            paragraphs: vec![
                "Gelecek yıl için işletme projesi taslağı bulunmamaktadır.".to_string()
            ],
            table: None,
        },
    }
}

/// Turkish label printed in the "Denetim" column of part 8, never the raw status code.
fn review_status_label(status: PeriodReviewStatus) -> String {
    match status {
        PeriodReviewStatus::AwaitingReview => "İnceleme bekliyor",
        PeriodReviewStatus::Reviewed => "İncelendi",
        PeriodReviewStatus::FindingRaised => "Bulgu var",
        PeriodReviewStatus::FindingResolved => "Bulgu giderildi",
    }
    .to_string()
}

fn part8_month_history(inner: &AppStateInner, snapshot: &FiscalYearSnapshot) -> DocSection {
    let rows = snapshot
        .months
        .iter()
        .map(|m| {
            let closed_at = m
                .closed_at
                .map(|dt| {
                    local_date(inner, &snapshot.site_id, dt)
                        .format("%d.%m.%Y")
                        .to_string()
                })
                .unwrap_or_else(|| "—".to_string());
            let closed_by = m.closed_by.as_deref().unwrap_or("—").to_string();
            let version = m
                .snapshot_version
                .map(|v| format!("v{v}"))
                .unwrap_or_else(|| "—".to_string());
            let review = m
                .review_status
                .map(review_status_label)
                .unwrap_or_else(|| "—".to_string());
            vec![m.period_key.clone(), closed_at, closed_by, version, review]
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
}
