//! Monthly closing pack (T2) and its revision after a re-close (T6).
//!
//! The pack is rendered from the immutable closing records, so every close has
//! one without a manual step, whichever path closed the month.

use std::collections::{BTreeMap, BTreeSet, HashMap};

use rust_decimal::Decimal;

use super::{find_period, not_found, BillingPeriodService, FinanceResult};
use crate::models::{
    DuesPeriodReopenRequest, DuesPeriodReviewRecord, DuesPeriodSnapshot, DuesPeriodUnitSnapshot,
    JournalEntryView,
};
use crate::services::finance_common::{actor_display_name, label_of, local_date, site_name};
use crate::services::receipt_document::{try_amount, DocSection, DocTable, TextDocument};
use crate::state::AppStateInner;

/// A closing pack ready to render and the file name to download it under.
pub struct ClosingPack {
    pub filename: String,
    pub document: TextDocument,
}

impl BillingPeriodService<'_> {
    /// The closing pack for one closing record; the latest when no version is given.
    pub async fn closing_pack(
        &self,
        site_id: &str,
        period_id: &str,
        version: Option<i32>,
    ) -> FinanceResult<ClosingPack> {
        let inner = self.state.inner.read().await;
        find_period(&inner, site_id, period_id)
            .ok_or_else(|| not_found("Billing period was not found"))?;
        let mut snapshots: Vec<&DuesPeriodSnapshot> = inner
            .dues_period_snapshots
            .iter()
            .filter(|snapshot| {
                crate::auth::same_id(&snapshot.site_id, site_id)
                    && crate::auth::same_id(&snapshot.period_id, period_id)
            })
            .collect();
        snapshots.sort_by_key(|snapshot| snapshot.snapshot_version);
        let index = match version {
            Some(version) => snapshots
                .iter()
                .position(|snapshot| snapshot.snapshot_version == version),
            None => snapshots.len().checked_sub(1),
        };
        let snapshot = index
            .and_then(|index| snapshots.get(index))
            .copied()
            .ok_or_else(|| not_found("No closing record was found for this billing period"))?;
        let previous = index
            .and_then(|index| index.checked_sub(1))
            .and_then(|index| snapshots.get(index))
            .copied();
        let reopen = previous.and_then(|previous| reopen_between(&inner, previous, snapshot));
        Ok(ClosingPack {
            filename: format!(
                "kapanis-paketi-{}-v{}",
                snapshot.period_key, snapshot.snapshot_version
            ),
            document: document(&inner, snapshot, previous, reopen),
        })
    }
}

/// The approved reopen request that led from `previous` to `current`.
fn reopen_between<'a>(
    inner: &'a AppStateInner,
    previous: &DuesPeriodSnapshot,
    current: &DuesPeriodSnapshot,
) -> Option<&'a DuesPeriodReopenRequest> {
    inner
        .dues_period_reopen_requests
        .iter()
        .filter(|request| {
            crate::auth::same_id(&request.site_id, &current.site_id)
                && crate::auth::same_id(&request.period_id, &current.period_id)
                && request.status == "APPROVED"
                && request.decided_at.is_some_and(|decided_at| {
                    decided_at >= previous.closed_at && decided_at <= current.closed_at
                })
        })
        .max_by_key(|request| request.decided_at)
}

fn document(
    inner: &AppStateInner,
    snapshot: &DuesPeriodSnapshot,
    previous: Option<&DuesPeriodSnapshot>,
    reopen: Option<&DuesPeriodReopenRequest>,
) -> TextDocument {
    let version = snapshot.snapshot_version;
    let revision = if version > 1 {
        format!(" – Revize v{version}")
    } else {
        String::new()
    };
    let mut sections = vec![summary_section(snapshot)];
    if let Some(previous) = previous {
        if let Some(reopen) = reopen {
            sections.push(reopen_section(inner, reopen));
        }
        if let Some(note) = &snapshot.change_note {
            sections.push(paragraphs_section(
                "Ne değişti".into(),
                vec![note.clone()],
                "",
            ));
        }
        sections.extend(diff_sections(inner, previous, snapshot));
    }
    sections.push(warnings_section(snapshot));
    let next_close = inner
        .dues_period_snapshots
        .iter()
        .filter(|item| {
            crate::auth::same_id(&item.site_id, &snapshot.site_id)
                && crate::auth::same_id(&item.period_id, &snapshot.period_id)
                && item.snapshot_version > snapshot.snapshot_version
        })
        .map(|item| item.closed_at)
        .min();
    let findings = inner
        .dues_period_reviews
        .iter()
        .filter(|review| {
            crate::auth::same_id(&review.site_id, &snapshot.site_id)
                && crate::auth::same_id(&review.period_id, &snapshot.period_id)
                && review.status
                    == sitepulse_domain::domain::PeriodReviewStatus::FindingRaised.as_str()
                && review.reviewed_at >= snapshot.closed_at
                && next_close.is_none_or(|next| review.reviewed_at < next)
        })
        .filter_map(|review| finding_line(inner, review, next_close))
        .collect();
    sections.push(paragraphs_section(
        "Denetim bulguları".to_string(),
        findings,
        "Bulgu yok.",
    ));
    sections.push(units_section(inner, snapshot));
    sections.push(trial_balance_section(snapshot));
    sections.push(journal_section(snapshot));
    TextDocument {
        issuer: site_name(inner, &snapshot.site_id),
        issuer_lines: vec![
            format!("Dönem: {}", month_label(&snapshot.period_key)),
            format!(
                "Kapanış tarihi: {} · Kapatan: {}",
                local_date(inner, &snapshot.site_id, snapshot.closed_at).format("%d.%m.%Y"),
                person_label(inner, &snapshot.closed_by)
            ),
        ],
        title: format!(
            "{} AY KAPANIŞ PAKETİ{revision}",
            month_label(&snapshot.period_key)
        ),
        sections,
        footer: format!(
            "Bu paket v{version} kapanış kaydından üretilmiştir; kapanıştan sonraki işlemleri içermez."
        ),
    }
}

/// The person's name, never their e-mail address; automatic closes name the system.
fn person_label(inner: &AppStateInner, actor: &str) -> String {
    if actor == "system" {
        return "Sistem (otomatik kapanış)".to_string();
    }
    let name = actor_display_name(inner, actor);
    if name == actor || name.contains('@') {
        return "Adı kayıtlı olmayan kullanıcı".to_string();
    }
    name
}

/// One audit finding with who raised it, when, and whether it was resolved
/// before the next finding or the next close.
fn finding_line(
    inner: &AppStateInner,
    finding: &DuesPeriodReviewRecord,
    next_close: Option<chrono::DateTime<chrono::Utc>>,
) -> Option<String> {
    let comment = finding.comment.as_ref()?;
    let later = || {
        inner.dues_period_reviews.iter().filter(|review| {
            crate::auth::same_id(&review.site_id, &finding.site_id)
                && crate::auth::same_id(&review.period_id, &finding.period_id)
        })
    };
    let until = later()
        .filter(|review| {
            review.status == sitepulse_domain::domain::PeriodReviewStatus::FindingRaised.as_str()
                && review.reviewed_at > finding.reviewed_at
        })
        .map(|review| review.reviewed_at)
        .chain(next_close)
        .min();
    let resolved = later().any(|review| {
        review.status == sitepulse_domain::domain::PeriodReviewStatus::FindingResolved.as_str()
            && review.reviewed_at >= finding.reviewed_at
            && until.is_none_or(|until| review.reviewed_at < until)
    });
    Some(format!(
        "{comment} · Bildiren: {} · {} · Durum: {}",
        person_label(inner, &finding.reviewer_id),
        local_date(inner, &finding.site_id, finding.reviewed_at).format("%d.%m.%Y"),
        if resolved { "Çözüldü" } else { "Açık" }
    ))
}

fn totals(snapshot: &DuesPeriodSnapshot) -> [(&'static str, Decimal); 4] {
    [
        ("Tahakkuk", snapshot.accrued),
        ("Tahsilat", snapshot.collected),
        ("Açık", snapshot.outstanding),
        ("Düzeltme", snapshot.corrections),
    ]
}

fn paragraphs_section(heading: String, mut paragraphs: Vec<String>, empty: &str) -> DocSection {
    if paragraphs.is_empty() {
        paragraphs.push(empty.to_string());
    }
    DocSection {
        heading: Some(heading),
        paragraphs,
        ..DocSection::default()
    }
}

fn summary_section(snapshot: &DuesPeriodSnapshot) -> DocSection {
    let mut rows: Vec<(String, String)> = totals(snapshot)
        .into_iter()
        .map(|(label, amount)| (label.to_string(), try_amount(amount)))
        .collect();
    let late_fees: Decimal = snapshot.per_unit.iter().map(|unit| unit.late_fees).sum();
    let mut paragraphs = Vec::new();
    if late_fees > Decimal::ZERO {
        rows.insert(
            1,
            (
                "Tahakkuk içindeki aidat".into(),
                try_amount(snapshot.accrued - late_fees),
            ),
        );
        rows.insert(
            2,
            (
                "Tahakkuk içindeki gecikme bedeli".into(),
                try_amount(late_fees),
            ),
        );
        paragraphs.push(
            "Gecikme bedeli deftere oluştuğu günün tarihiyle işlenir; ay bittikten sonra oluşan bedel bu ayın mizanında yer almaz."
                .to_string(),
        );
    }
    DocSection {
        heading: Some("Kapanış özeti".into()),
        rows,
        paragraphs,
        ..DocSection::default()
    }
}

fn reopen_section(inner: &AppStateInner, reopen: &DuesPeriodReopenRequest) -> DocSection {
    let mut paragraphs = vec![
        format!("Gerekçe: {}", reopen.reason),
        format!("Talep eden: {}", person_label(inner, &reopen.requested_by)),
    ];
    if let Some(decided_by) = &reopen.decided_by {
        paragraphs.push(format!("Onaylayan: {}", person_label(inner, decided_by)));
    }
    paragraphs_section("Yeniden açma gerekçesi".into(), paragraphs, "")
}

/// What changed between the previous closing record and this one.
fn diff_sections(
    inner: &AppStateInner,
    previous: &DuesPeriodSnapshot,
    current: &DuesPeriodSnapshot,
) -> Vec<DocSection> {
    let old = format!("v{}", previous.snapshot_version);
    let new = format!("v{}", current.snapshot_version);
    let span = format!("{old} → {new}");
    let table = |first: &str, rows: Vec<Vec<String>>| DocTable {
        headers: vec![
            first.to_string(),
            "Kalem".to_string(),
            old.clone(),
            new.clone(),
            "Fark".to_string(),
        ],
        rows,
    };

    let total_rows = totals(previous)
        .into_iter()
        .zip(totals(current))
        .map(|((label, before), (_, after))| diff_row("Toplam", label, before, after))
        .collect();
    let totals_diff = DocSection {
        heading: Some(format!("Toplam farkları ({span})")),
        table: Some(table("Kapsam", total_rows)),
        ..DocSection::default()
    };

    let unit_rows = unit_changes(inner, previous, current);
    let units_diff = DocSection {
        heading: Some(format!("Daire farkları ({span})")),
        paragraphs: if unit_rows.is_empty() {
            vec!["Daire tutarlarında değişiklik yok.".into()]
        } else {
            Vec::new()
        },
        table: (!unit_rows.is_empty()).then(|| table("Daire", unit_rows)),
        ..DocSection::default()
    };

    let (added, removed) = journal_changes(previous, current);
    let journal = removed
        .into_iter()
        .map(|entry| format!("Çıkarıldı · {}", journal_line(entry)))
        .chain(
            added
                .into_iter()
                .map(|entry| format!("Eklendi · {}", journal_line(entry))),
        )
        .collect();
    let journal_diff = paragraphs_section(
        format!("Yevmiye farkları ({span})"),
        journal,
        "Yevmiye kayıtlarında değişiklik yok.",
    );

    vec![totals_diff, units_diff, journal_diff]
}

fn diff_row(scope: &str, item: &str, before: Decimal, after: Decimal) -> Vec<String> {
    vec![
        scope.to_string(),
        item.to_string(),
        try_amount(before),
        try_amount(after),
        try_amount(after - before),
    ]
}

/// One row per unit figure that differs, including units only one record has.
fn unit_changes(
    inner: &AppStateInner,
    previous: &DuesPeriodSnapshot,
    current: &DuesPeriodSnapshot,
) -> Vec<Vec<String>> {
    fn by_unit(snapshot: &DuesPeriodSnapshot) -> BTreeMap<&str, &DuesPeriodUnitSnapshot> {
        snapshot
            .per_unit
            .iter()
            .map(|unit| (unit.unit_id.as_str(), unit))
            .collect()
    }
    fn figures(unit: Option<&&DuesPeriodUnitSnapshot>) -> [Decimal; 3] {
        unit.map_or([Decimal::ZERO; 3], |unit| {
            [unit.accrued, unit.collected, unit.outstanding]
        })
    }
    let before = by_unit(previous);
    let after = by_unit(current);
    let unit_ids: BTreeSet<&str> = before.keys().chain(after.keys()).copied().collect();
    let mut labeled: Vec<(String, &str)> = unit_ids
        .into_iter()
        .map(|unit_id| (label_of(inner, unit_id), unit_id))
        .collect();
    labeled.sort_by(|(a, _), (b, _)| {
        sitepulse_domain::domain::flat_key(a).cmp(&sitepulse_domain::domain::flat_key(b))
    });
    labeled
        .into_iter()
        .flat_map(|(label, unit_id)| {
            ["Tahakkuk", "Tahsilat", "Açık"]
                .into_iter()
                .zip(figures(before.get(unit_id)))
                .zip(figures(after.get(unit_id)))
                .filter(|((_, old), new)| old != new)
                .map(|((item, old), new)| diff_row(&label, item, old, new))
                .collect::<Vec<_>>()
        })
        .collect()
}

/// Entries only the current record has, and entries only the previous one has.
fn journal_changes<'a>(
    previous: &'a DuesPeriodSnapshot,
    current: &'a DuesPeriodSnapshot,
) -> (Vec<&'a JournalEntryView>, Vec<&'a JournalEntryView>) {
    // Identical lines are matched one to one, so each side keeps its surplus copies.
    let mut unmatched: HashMap<String, usize> = HashMap::new();
    for entry in &previous.journal_entries {
        *unmatched.entry(journal_line(entry)).or_default() += 1;
    }
    let added = current
        .journal_entries
        .iter()
        .filter(|entry| !take_one(&mut unmatched, &journal_line(entry)))
        .collect();
    let removed = previous
        .journal_entries
        .iter()
        .filter(|entry| take_one(&mut unmatched, &journal_line(entry)))
        .collect();
    (added, removed)
}

fn take_one(counts: &mut HashMap<String, usize>, line: &str) -> bool {
    match counts.get_mut(line) {
        Some(count) if *count > 0 => {
            *count -= 1;
            true
        }
        _ => false,
    }
}

fn journal_line(entry: &JournalEntryView) -> String {
    let amount: Decimal = entry.lines.iter().map(|line| line.debit).sum();
    // Accruals carry the debt's database id as reference; it means nothing to
    // the reader, so only document numbers are printed.
    let reference = Some(entry.reference.as_str())
        .filter(|r| !r.chars().all(|c| c.is_ascii_digit()))
        .map(|r| format!(" · {r}"))
        .unwrap_or_default();
    format!(
        "{} · {}{reference} · {} · {}",
        entry.date.format("%d.%m.%Y"),
        source_label(&entry.source),
        try_amount(amount),
        entry.description
    )
}

/// `2026-09` as `Eylül 2026`; other text is returned unchanged.
fn month_label(period_key: &str) -> String {
    chrono::NaiveDate::parse_from_str(&format!("{period_key}-01"), "%Y-%m-%d")
        .map(crate::scheduler::format_turkish_month_year)
        .unwrap_or_else(|_| period_key.to_string())
}

fn source_label(source: &str) -> &'static str {
    match source {
        "ACCRUAL" => "Tahakkuk",
        "PENALTY" => "Gecikme tazminatı",
        "PENALTY_REVERSAL" => "Tazminat iptali",
        "RECEIPT" => "Tahsilat",
        "REVERSAL" => "Ters kayıt",
        "ADVANCE_USE" => "Avans mahsubu",
        "EXIT_PAYOUT" => "Avans iadesi",
        "WAIVER" => "Af",
        "WRITE_OFF" => "Alacak silme",
        "EXPENSE" => "Gider",
        "EXPENSE_PAYMENT" => "Gider ödemesi",
        "CAPITAL_DISBURSEMENT" => "Yatırım ödemesi",
        "CANCELLATION" => "İptal",
        "CREDIT_NOTE" => "Alacak dekontu",
        "OPENING" => "Açılış",
        "OPENING_CORRECTION" => "Devir düzeltmesi",
        "RESERVE_ALLOCATION" => "Yedek akçe ayırma",
        "RESERVE_USE" => "Yedek akçe kullanımı",
        "BANK_FEE" => "Banka masrafı",
        "MANUAL" => "Elle kayıt",
        _ => "Diğer kayıt",
    }
}

/// CL-8: every accepted warning is printed with its written reason.
fn warnings_section(snapshot: &DuesPeriodSnapshot) -> DocSection {
    let paragraphs = snapshot
        .accepted_warnings
        .iter()
        .map(|warning| {
            format!(
                "{} Gerekçe: {}",
                warning_label(&warning.check_id),
                warning.reason
            )
        })
        .collect();
    paragraphs_section(
        "Kabul edilen uyarılar".into(),
        paragraphs,
        // Older records lost their reasons, so only the record's content is stated.
        "Bu kapanış kaydında yazılı uyarı gerekçesi bulunmuyor.",
    )
}

fn warning_label(check_id: &str) -> &'static str {
    match check_id {
        "C7" => "Bekleyen düzeltme veya feragat işlemi var.",
        "C8" => "Onay bekleyen gider var.",
        "C9" => "Açık itiraz var.",
        _ => "Kontrol uyarısı.",
    }
}

fn units_section(inner: &AppStateInner, snapshot: &DuesPeriodSnapshot) -> DocSection {
    let mut rows: Vec<Vec<String>> = snapshot
        .per_unit
        .iter()
        .map(|unit| {
            vec![
                label_of(inner, &unit.unit_id),
                try_amount(unit.accrued),
                try_amount(unit.collected),
                try_amount(unit.outstanding),
            ]
        })
        .chain(
            snapshot
                .account_report
                .uncharged_units
                .iter()
                .flatten()
                .map(|label| {
                    vec![
                        label.clone(),
                        "Tahakkuk yok".to_string(),
                        "-".to_string(),
                        "-".to_string(),
                    ]
                }),
        )
        .collect();
    rows.sort_by(|a, b| {
        sitepulse_domain::domain::flat_key(&a[0]).cmp(&sitepulse_domain::domain::flat_key(&b[0]))
    });
    DocSection {
        heading: Some("Daire bazında".into()),
        table: Some(DocTable {
            headers: ["Daire", "Tahakkuk", "Tahsilat", "Açık"]
                .map(String::from)
                .to_vec(),
            rows,
        }),
        ..DocSection::default()
    }
}

fn trial_balance_section(snapshot: &DuesPeriodSnapshot) -> DocSection {
    let balance = &snapshot.trial_balance;
    let rows = balance
        .rows
        .iter()
        .map(|row| {
            vec![
                format!("{} {}", row.account_code, row.account_name),
                try_amount(row.debit),
                try_amount(row.credit),
                try_amount(row.balance),
            ]
        })
        .collect();
    let mut totals = vec![
        ("Toplam borç".into(), try_amount(balance.total_debit)),
        ("Toplam alacak".into(), try_amount(balance.total_credit)),
    ];
    let mut paragraphs = Vec::new();
    // Ties the receivables account to the open amount of the flats table.
    if let Some(receivable) = balance.rows.iter().find(|row| row.account_code == "120") {
        totals.extend([
            ("120 hesabı bakiyesi".into(), try_amount(receivable.balance)),
            (
                "Ayın açık tutarı (daire bazında)".into(),
                try_amount(snapshot.outstanding),
            ),
            (
                "Mutabakat farkı".into(),
                try_amount(snapshot.outstanding - receivable.balance),
            ),
        ]);
        if snapshot.outstanding != receivable.balance {
            paragraphs.push(format!(
                "Hesap: {} - ({}) = {}",
                try_amount(snapshot.outstanding),
                try_amount(receivable.balance),
                try_amount(snapshot.outstanding - receivable.balance),
            ));
            paragraphs.push(
            "Mutabakat farkı: mizan yalnızca bu ay tarihli kayıtları gösterir. Tahakkuktan önce alınan ödemeler (avans), sonradan işlenen gecikme bedelleri ve başka aya tarihlenen kayıtlar farkı oluşturur."
                .to_string(),
            );
            totals.extend(super::closing_pack_breakdown::receivable_breakdown(
                snapshot,
                receivable.balance,
            ));
        }
    }
    DocSection {
        heading: Some("Mizan".into()),
        rows: totals,
        paragraphs,
        table: Some(DocTable {
            headers: ["Hesap", "Borç", "Alacak", "Bakiye"]
                .map(String::from)
                .to_vec(),
            rows,
        }),
    }
}

fn journal_section(snapshot: &DuesPeriodSnapshot) -> DocSection {
    paragraphs_section(
        "Yevmiye kayıtları".into(),
        snapshot.journal_entries.iter().map(journal_line).collect(),
        "Bu ay yevmiye kaydı yok.",
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::{
        DuesPeriodStatus, DuesPeriodSummary, JournalLineView, TrialBalance, TrialBalanceRowView,
    };

    fn entry(reference: &str) -> JournalEntryView {
        JournalEntryView {
            id: String::new(),
            unit_id: None,
            unit_label: None,
            date: chrono::NaiveDate::default(),
            source: "ACCRUAL".to_string(),
            reference: reference.to_string(),
            description: "Monthly due".to_string(),
            lines: Vec::new(),
        }
    }

    fn snapshot(references: &[&str]) -> DuesPeriodSnapshot {
        DuesPeriodSnapshot {
            site_id: "site-1".to_string(),
            period_id: "period-1".to_string(),
            period_key: "2026-10".to_string(),
            accrued: Decimal::ZERO,
            collected: Decimal::ZERO,
            outstanding: Decimal::ZERO,
            corrections: Decimal::ZERO,
            per_unit: Vec::new(),
            trial_balance: TrialBalance {
                site_id: "site-1".to_string(),
                from: None,
                to: None,
                rows: Vec::new(),
                total_debit: Decimal::ZERO,
                total_credit: Decimal::ZERO,
                balanced: true,
            },
            account_report: DuesPeriodSummary {
                period_id: "period-1".to_string(),
                period_key: "2026-10".to_string(),
                status: DuesPeriodStatus::Closed,
                review_status: Default::default(),
                accrued: Decimal::ZERO,
                collected: Decimal::ZERO,
                outstanding: Decimal::ZERO,
                corrections: Decimal::ZERO,
                per_unit: Vec::new(),
                uncharged_units: None,
            },
            journal_entries: references.iter().map(|value| entry(value)).collect(),
            snapshot_version: 1,
            closed_by: "system".to_string(),
            closed_at: Default::default(),
            accepted_warnings: Vec::new(),
            change_note: None,
        }
    }

    #[test]
    // covers: SC-07-14-17
    fn reconciliation_explanation_is_shown_only_for_a_difference() {
        let mut snapshot = snapshot(&[]);
        snapshot.trial_balance.rows.push(TrialBalanceRowView {
            account_code: "120".into(),
            account_name: "Receivables".into(),
            debit: Decimal::from(100),
            credit: Decimal::ZERO,
            balance: Decimal::from(100),
        });
        snapshot.outstanding = Decimal::from(100);
        let balanced = trial_balance_section(&snapshot);
        assert!(balanced
            .rows
            .contains(&("Mutabakat farkı".into(), "₺0,00".into())));
        assert!(balanced.paragraphs.is_empty());

        snapshot.outstanding = Decimal::from(110);
        let different = trial_balance_section(&snapshot);
        assert!(different
            .rows
            .contains(&("Mutabakat farkı".into(), "₺10,00".into())));
        assert_eq!(different.paragraphs.len(), 2);
        assert_eq!(
            different.paragraphs[0],
            "Hesap: ₺110,00 - (₺100,00) = ₺10,00"
        );
        snapshot.trial_balance.rows[0].balance = Decimal::from(-100);
        let credit_balance = trial_balance_section(&snapshot);
        assert_eq!(
            credit_balance.paragraphs[0],
            "Hesap: ₺110,00 - (-₺100,00) = ₺210,00"
        );
    }

    #[test]
    // covers: SC-07-14-93
    fn reconciliation_breakdown_splits_the_receivable_balance_by_source() {
        let mut snapshot = snapshot(&[]);
        snapshot.trial_balance.rows.push(TrialBalanceRowView {
            account_code: "120".into(),
            account_name: "Receivables".into(),
            debit: Decimal::from(150),
            credit: Decimal::from(60),
            balance: Decimal::from(90),
        });
        snapshot.outstanding = Decimal::from(110);
        snapshot.journal_entries = vec![
            JournalEntryView {
                source: "ACCRUAL".into(),
                lines: vec![JournalLineView {
                    account_code: "120".into(),
                    account_name: "Receivables".into(),
                    debit: Decimal::from(150),
                    credit: Decimal::ZERO,
                }],
                ..entry("accrual")
            },
            JournalEntryView {
                source: "RECEIPT".into(),
                lines: vec![JournalLineView {
                    account_code: "120".into(),
                    account_name: "Receivables".into(),
                    debit: Decimal::ZERO,
                    credit: Decimal::from(60),
                }],
                ..entry("receipt")
            },
        ];

        let section = trial_balance_section(&snapshot);

        assert!(section
            .rows
            .contains(&("120 açılış (önceki dönemler)".into(), "₺0,00".into())));
        assert!(section
            .rows
            .contains(&("Bu ay 120 tahakkuku".into(), "₺150,00".into())));
        assert!(section
            .rows
            .contains(&("Bu ay 120 tahsilatı".into(), "-₺60,00".into())));
        assert!(section
            .rows
            .contains(&("Mutabakat farkı".into(), "₺20,00".into())));
    }

    #[test]
    fn journal_lines_and_months_read_as_turkish_without_row_ids() {
        let line = journal_line(&entry("42"));
        assert!(line.contains(" · Tahakkuk · ₺0,00"), "{line}");
        assert!(!line.contains("ACCRUAL") && !line.contains("42"), "{line}");
        assert_eq!(month_label("2026-09"), "Eylül 2026");
        assert_eq!(try_amount(Decimal::from(-1500)), "-₺1.500,00");
    }

    #[test]
    fn repeated_journal_lines_are_matched_one_to_one() {
        let previous = snapshot(&["a", "a", "b"]);
        let current = snapshot(&["a", "c", "c"]);

        let (added, removed) = journal_changes(&previous, &current);

        let references = |entries: Vec<&JournalEntryView>| {
            entries
                .into_iter()
                .map(|entry| entry.reference.clone())
                .collect::<Vec<_>>()
        };
        assert_eq!(references(added), ["c", "c"]);
        assert_eq!(references(removed), ["a", "b"]);
    }
}
