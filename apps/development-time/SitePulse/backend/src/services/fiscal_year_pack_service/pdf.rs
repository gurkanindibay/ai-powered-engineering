//! PDF rendering for the 8-part year-end pack (FY-3) and unit year statements (FY-4).

use std::collections::HashMap;

use crate::models::{
    FiscalYearSnapshot, FiscalYearSnapshotStatus, FiscalYearUnitStatementView,
    ADJUSTMENT_PENALTY_REEVALUATION, ADJUSTMENT_PENALTY_WAIVER, ADJUSTMENT_WRITE_OFF,
    BUDGET_APPROVED, BUDGET_DRAFT, BUDGET_FINAL, BUDGET_INTERIM, BUDGET_REJECTED,
    BUDGET_SUPERSEDED, CORRECTION_CANCEL, CORRECTION_CREDIT_NOTE, CORRECTION_REISSUE,
    CORRECTION_RESPONSIBILITY_TRANSFER, CORRECTION_SPLIT_REISSUE,
};
use crate::services::finance_common::{
    actor_display_name, local_date, not_found, site_name, FinanceResult,
};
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
        FiscalYearSnapshotStatus::Draft => " – Genel kurul kararına kadar taslak",
        FiscalYearSnapshotStatus::Final => " – Kesinleşmiş",
        FiscalYearSnapshotStatus::Voided => " – Geçersiz",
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

/// Renders one unit's year statement PDF solely from the stored `FiscalYearSnapshot` (Y4, FY-4).
pub async fn unit_year_statement_pdf(
    state: &AppState,
    site_id: &str,
    fiscal_year: i32,
    unit_id: &str,
) -> FinanceResult<YearEndPack> {
    let view = unit_year_statement(state, site_id, fiscal_year, unit_id).await?;
    let filename = format!(
        "yil-ekstresi-{}-{}-v{}",
        view.fiscal_year, view.statement.unit_id, view.snapshot_version
    );
    Ok(YearEndPack {
        filename,
        document: unit_statement_document(&view),
    })
}

fn unit_statement_document(view: &FiscalYearUnitStatementView) -> TextDocument {
    let s = &view.statement;
    let status_label = if view.is_final {
        "Kesinleşmiş Yıl Sonu Ekstresi"
    } else {
        "Genel kurul kararına kadar taslak"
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
    TextDocument {
        issuer: view.site_name.clone(),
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
    }
}

/// Renders every flat's year statement (draft or final) as one PDF (FY-4, UX11-7).
pub async fn all_unit_statements_pdf(
    state: &AppState,
    site_id: &str,
    fiscal_year: i32,
) -> FinanceResult<YearEndPack> {
    let inner = state.inner.read().await;
    let snapshot = select_snapshot(&inner, site_id, fiscal_year, None)?;
    let status = effective_snapshot_status(&inner, snapshot);
    let sname = site_name(&inner, site_id);
    let decision = super::year_decision_number(&inner, site_id, fiscal_year);
    let statements: Vec<FiscalYearUnitStatementView> = snapshot
        .units
        .iter()
        .cloned()
        .map(|statement| {
            let mut view = super::to_statement_view(&sname, snapshot, status, statement);
            view.decision_number = decision;
            super::add_party_names(&inner, &mut view);
            view
        })
        .collect();
    if statements.is_empty() {
        return Err(not_found(
            "No unit statements were found in this year snapshot",
        ));
    }
    let status_suffix = if statements.iter().all(|statement| statement.is_final) {
        " – Kesinleşmiş"
    } else {
        " – Genel kurul kararına kadar taslak"
    };
    let mut sections = Vec::new();
    for statement in &statements {
        let document = unit_statement_document(statement);
        sections.extend(document.sections.into_iter().map(|mut section| {
            section.heading = section
                .heading
                .map(|heading| format!("{} · {heading}", statement.statement.unit_label));
            section
        }));
    }
    Ok(YearEndPack {
        filename: format!("yil-sonu-daire-ekstreleri-{fiscal_year}"),
        document: TextDocument {
            issuer: site_name(&inner, site_id),
            issuer_lines: vec![
                format!("Mali yıl: {fiscal_year}"),
                format!("{} daire ekstresi", statements.len()),
            ],
            title: format!("{fiscal_year} YILLIK DAİRE EKSTRELERİ{status_suffix}"),
            sections,
            footer: "Bu ekstreler değişmez mali yıl anlık görüntüsünden üretilmiştir.".to_string(),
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

/// Stored legacy values may contain human-readable labels as well as codes.
fn is_snapshot_code(value: &str) -> bool {
    !value.is_empty()
        && value.bytes().any(|c| c.is_ascii_uppercase())
        && value
            .bytes()
            .all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || c == b'_')
}

/// Localize the persisted event kind at rendering time, including older snapshots.
fn governance_event_label(kind: &str) -> String {
    let (family, detail) = kind
        .split_once(" (")
        .and_then(|(family, detail)| {
            detail
                .strip_suffix(')')
                .map(|detail| (family, Some(detail)))
        })
        .unwrap_or((kind, None));
    let family_label = match family {
        "CORRECTION" => "Düzeltme",
        CORRECTION_RESPONSIBILITY_TRANSFER => "Sorumluluk devri",
        "ADJUSTMENT" => "Hesap düzeltmesi",
        "REOPEN" => "Yeniden açma",
        "PAYMENT_REASSIGNMENT" => "Ödeme aktarımı",
        _ if !is_snapshot_code(family) => family,
        _ => "Yönetim işlemi",
    };
    let Some(detail) = detail else {
        return family_label.to_string();
    };
    let detail_label = match detail {
        CORRECTION_CANCEL => "İptal",
        CORRECTION_REISSUE => "Yeniden düzenleme",
        CORRECTION_SPLIT_REISSUE => "Günlere bölerek yeniden düzenleme",
        CORRECTION_CREDIT_NOTE => "Alacak notu",
        CORRECTION_RESPONSIBILITY_TRANSFER => "Sorumluluk devri",
        "WAIVER" => "Muafiyet",
        ADJUSTMENT_PENALTY_WAIVER => "Gecikme cezası muafiyeti",
        ADJUSTMENT_WRITE_OFF => "Ana para silme",
        ADJUSTMENT_PENALTY_REEVALUATION => "Gecikme cezası yeniden değerlendirmesi",
        _ if !is_snapshot_code(detail) => detail,
        _ => "Diğer",
    };
    format!("{family_label} ({detail_label})")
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
                    governance_event_label(&e.event_kind),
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

/// Match the Flutter budgetCategories labels for immutable year snapshots.
fn budget_category_label(category: &str) -> &str {
    match category.trim().to_ascii_uppercase().as_str() {
        "PERSONNEL" => "Personel",
        "CLEANING" => "Temizlik",
        "ENERGY" => "Enerji (ortak alan)",
        "HEATING" => "Isınma/Yakıt",
        "WATER" => "Su",
        "MAINTENANCE" => "Bakım-onarım",
        "INSURANCE" => "Sigorta",
        "MANAGEMENT_FEE" => "Yönetim ücreti",
        "SECURITY" => "Güvenlik",
        "GARDENING" => "Bahçe",
        "RESERVE" => "Yedek akçe",
        "OTHER" => "Diğer",
        _ if !category.trim().is_empty() && !is_snapshot_code(category.trim()) => category.trim(),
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
                            budget_category_label(&l.category).to_string(),
                            if l.label.trim().eq_ignore_ascii_case(l.category.trim()) {
                                budget_category_label(&l.category).to_string()
                            } else {
                                l.label.clone()
                            },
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
#[path = "pdf_tests.rs"]
mod pdf_tests;
