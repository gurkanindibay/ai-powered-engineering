//! Expenses, the general ledger and the yearly account report, SPEC-009 R7
//! (with the reserve fund, F-16).
//!
//! The ledger is *derived* from the source documents every time it is read
//! (liabilities, waivers, receipts, reversals, invoices, invoice payments,
//! capital disbursements and manual entries), so it can never drift from them.
//! Every generated entry balances, so the trial balance always balances; the
//! receivables account equals the open dues to the kuruş.

use std::collections::HashMap;

use chrono::{Datelike, NaiveDate, Utc};
use rust_decimal::{Decimal, RoundingStrategy};

use crate::domain::double_entry::{self as de, Posting};
use crate::domain::tax_id::TaxId;
use crate::domain::TrIban;
use crate::finance_book::col;
use crate::models::*;
use crate::services::dues_calculation_service::DuesCalculationService;
use crate::services::finance_common::*;
use crate::services::finance_store::FinanceStore;
use crate::services::opening_balance_service::confirmed_opening;
use crate::services::receipt_document::{try_amount, DocSection, DocTable, TextDocument};
use crate::state::{AppState, AppStateInner};

/// Without a stored policy, invoices up to this total need one approval.
pub const DEFAULT_MANAGER_LIMIT: i64 = 25_000;
pub const EXPENSE_METHODS: [&str; 2] = ["BANK_TRANSFER", "CASH"];

#[derive(Clone)]
struct Entry {
    date: NaiveDate,
    source: &'static str,
    reference: String,
    description: String,
    lines: Vec<Posting>,
}

fn cash_account(channel: PaymentChannel) -> &'static str {
    match channel {
        PaymentChannel::Cash | PaymentChannel::ManualCash => de::CASH,
        _ => de::BANK,
    }
}

fn adjusted_total(inner: &AppStateInner, due_id: &str, kind: &str) -> Decimal {
    inner
        .finance
        .adjustments
        .iter()
        .filter(|a| a.due_id == due_id && a.kind == kind && a.status == REQUEST_APPROVED)
        .map(|a| a.amount)
        .sum()
}

fn is_partial_credit_correction(c: &AccrualCorrection) -> bool {
    c.kind == CORRECTION_CREDIT_NOTE
        || (c.kind == CORRECTION_RESPONSIBILITY_TRANSFER
            && c.amount < c.principal_before.unwrap_or_default())
}

/// Principal and late fee taken off a liability by approved credit notes and partial transfers.
fn credited_total(inner: &AppStateInner, due_id: &str) -> (Decimal, Decimal) {
    inner
        .finance
        .corrections
        .iter()
        .filter(|c| {
            c.status == REQUEST_APPROVED
                && is_partial_credit_correction(c)
                && crate::auth::same_id(&c.due_id, due_id)
        })
        .fold((Decimal::ZERO, Decimal::ZERO), |(p, f), c| {
            (p + c.amount, f + c.penalty_reversed.unwrap_or_default())
        })
}

fn penalty_entry(due_id: &str, period: &str, date: NaiveDate, amount: Decimal) -> Entry {
    Entry {
        date,
        source: "PENALTY",
        reference: due_id.to_string(),
        description: format!("Yasal gecikme tazminatı (KMK m.20) · {period}"),
        lines: vec![
            Posting::debit(de::DUES_RECEIVABLE, amount),
            Posting::credit(de::PENALTY_REVENUE, amount),
        ],
    }
}

/// Which unit each derived entry belongs to, looked up by its reference.
struct EntryUnits<'a> {
    dues: HashMap<&'a str, &'a str>,
    receipts: HashMap<&'a str, &'a str>,
    adjustments: HashMap<String, &'a str>,
    corrections: HashMap<String, &'a str>,
    exit_payouts: HashMap<String, &'a str>,
}

impl<'a> EntryUnits<'a> {
    fn new(inner: &'a AppStateInner, site_id: &str) -> Self {
        let dues: HashMap<&str, &str> = site_dues(inner, site_id)
            .map(|d| (d.id.as_str(), d.unit_id.as_str()))
            .collect();
        let receipts: HashMap<&str, &str> = inner
            .payment_receipts
            .iter()
            .filter(|r| crate::auth::same_id(&r.site_id, site_id))
            .map(|r| (r.receipt_number.as_str(), r.unit_id.as_str()))
            .collect();
        let adjustments: HashMap<String, &str> = inner
            .finance
            .adjustments
            .iter()
            .filter_map(|a| {
                let unit = dues.get(a.due_id.as_str())?;
                Some((format!("ADJ-{}", a.id), *unit))
            })
            .collect();
        let corrections: HashMap<String, &str> = inner
            .finance
            .corrections
            .iter()
            .map(|c| (format!("KOR-{}", c.id), c.unit_id.as_str()))
            .collect();
        let exit_payouts: HashMap<String, &str> = inner
            .finance
            .exit_payouts
            .iter()
            .filter(|p| {
                crate::auth::same_id(&p.site_id, site_id)
                    && p.status == REQUEST_APPROVED
                    && p.kind == "PAYOUT"
                    && p.amount > Decimal::ZERO
            })
            .map(|p| (format!("EXIT-SETTLEMENT-{}", p.id), p.unit_id.as_str()))
            .collect();
        Self {
            dues,
            receipts,
            adjustments,
            corrections,
            exit_payouts,
        }
    }

    fn of(&self, entry: &Entry) -> Option<&'a str> {
        let reference = entry.reference.as_str();
        match entry.source {
            "ACCRUAL" | "PENALTY" | "OPENING" | "OPENING_CORRECTION" => self.dues.get(reference),
            "RECEIPT" | "REVERSAL" => self.receipts.get(reference),
            "WAIVER" | "WRITE_OFF" | "PENALTY_REVERSAL" => self.adjustments.get(reference),
            "CANCELLATION" | "CREDIT_NOTE" => self.corrections.get(reference),
            "EXIT_PAYOUT" => self.exit_payouts.get(reference),
            _ => None,
        }
        .copied()
    }
}

/// One posted line of the site's books, with the unit whose receivable it moves.
pub(crate) struct BookLine {
    pub date: NaiveDate,
    pub source: &'static str,
    pub account: String,
    pub debit: Decimal,
    pub credit: Decimal,
    /// Set on receivable lines that belong to one unit.
    pub unit_id: Option<String>,
}

/// The site's books line by line, as the account report reads them.
pub(crate) fn book_lines(inner: &AppStateInner, site_id: &str) -> Vec<BookLine> {
    let units = EntryUnits::new(inner, site_id);
    derive_entries(inner, site_id)
        .into_iter()
        .flat_map(|entry| {
            let unit = units.of(&entry).map(str::to_string);
            let (date, source) = (entry.date, entry.source);
            entry.lines.into_iter().map(move |line| BookLine {
                date,
                source,
                unit_id: unit.clone().filter(|_| line.account == de::DUES_RECEIVABLE),
                account: line.account,
                debit: line.debit,
                credit: line.credit,
            })
        })
        .collect()
}

/// The ledger side of the year-end reserve and capital project tie-out.
pub(crate) struct TieOutBalances {
    pub reserve_ledger: Decimal,
    /// What the reserve allocation, use and opening entries alone add up to.
    pub reserve_register: Decimal,
    pub capital_expenditure: Decimal,
    /// Reference and amount of each contractor payment the ledger holds.
    pub disbursement_postings: Vec<(String, Decimal)>,
}

/// The accounting date of an accrual: a periodic due belongs to its billing
/// month even when its due date falls in the 30-day grace window after month end.
pub(crate) fn accrual_date(due: &DuesLiability) -> NaiveDate {
    match crate::domain::billing_period::BillingPeriod::parse(&due.period) {
        Ok(period) => due.due_date.clamp(period.first_day(), period.last_day()),
        Err(_) => due.due_date,
    }
}

/// Booking date for the part of a liability's stored late fee that is not
/// explained by daily accrual rows. Pinning it to the earliest accrual row
/// keeps posted rows on their original date as later daily runs advance
/// `penalty_accrued_through`. Any payment-day segment added between daily runs
/// is also attributed here until the next daily accrual row records it.
pub(crate) fn penalty_rest_date(
    due: &DuesLiability,
    first_booked: Option<NaiveDate>,
    fallback_today: impl FnOnce() -> NaiveDate,
) -> NaiveDate {
    first_booked
        .or(due.penalty_accrued_through)
        .unwrap_or_else(fallback_today)
        .max(due.due_date)
}

/// Every journal entry of the site, in date order.
fn derive_entries(inner: &AppStateInner, site_id: &str) -> Vec<Entry> {
    let mut out = Vec::new();
    let today = site_today(inner, site_id);
    let dues: Vec<&DuesLiability> = site_dues(inner, site_id).collect();
    let mut paid_on_dues = Decimal::ZERO;
    // SPEC-010: an opening debt is posted from its opening line, not as an accrual.
    let opening = confirmed_opening(inner, site_id);
    let opening_fees: HashMap<&str, Decimal> = opening
        .iter()
        .flat_map(|o| o.debts())
        .map(|(due, (_, late_fee))| (due, late_fee))
        .collect();
    for d in &dues {
        // A cancelled liability is posted from its correction record below: the
        // original accrual and the reversing entry, so the ledger shows both.
        if d.status == DebtStatus::Cancelled {
            continue;
        }
        let written_off = adjusted_total(inner, &d.id, ADJUSTMENT_WRITE_OFF);
        let waived = adjusted_total(inner, &d.id, ADJUSTMENT_PENALTY_WAIVER);
        let (credited, fee_reversed) = credited_total(inner, &d.id);
        let principal = d.principal_amount + written_off + credited;
        let revenue = if d.expense_type == ExpenseType::CapitalDues {
            de::CAPITAL_DUES_REVENUE
        } else {
            de::OPERATING_DUES_REVENUE
        };
        let opening_fee = opening_fees.get(d.id.as_str()).copied();
        if principal > Decimal::ZERO && opening_fee.is_none() {
            out.push(Entry {
                date: accrual_date(d),
                source: "ACCRUAL",
                reference: d.id.clone(),
                description: format!("{} · {}", d.period, label_of(inner, &d.unit_id)),
                lines: vec![
                    Posting::debit(de::DUES_RECEIVABLE, principal),
                    Posting::credit(revenue, principal),
                ],
            });
        }
        // STORY-07-13: each day's accrued late fee is booked on that day (the daily
        // job's rows); what is stored beyond them (fees from before the first daily
        // row, payment-day segments) stays pinned to the first accrual row's booking
        // date (or `penalty_accrued_through` when no daily rows exist yet), and what
        // the evaluation for today adds beyond the stored fee is booked today, so the
        // receivable agrees with the dashboard before the day's job has run.
        let reevaluated = adjusted_total(inner, &d.id, ADJUSTMENT_PENALTY_REEVALUATION);
        // One row per day: separate parts of one day's fee are not explained.
        let mut fees: std::collections::BTreeMap<NaiveDate, Decimal> = Default::default();
        let mut booked = Decimal::ZERO;
        let mut first_booked: Option<NaiveDate> = None;
        for a in inner
            .finance
            .late_fee_accruals
            .iter()
            .filter(|a| a.due_id == d.id)
        {
            let day = a.booked_on.unwrap_or(a.accrual_date);
            first_booked = Some(first_booked.map_or(day, |first| first.min(day)));
            if a.daily_amount > Decimal::ZERO {
                booked += a.daily_amount;
                *fees.entry(day).or_default() += a.daily_amount;
            }
        }
        let stored_rest = d.delay_penalty + waived + fee_reversed + reevaluated
            - booked
            - opening_fee.unwrap_or_default();
        if stored_rest > Decimal::ZERO {
            let date = penalty_rest_date(d, first_booked, || today);
            *fees.entry(date).or_default() += stored_rest;
        }
        let live_rest = DuesCalculationService::new()
            .calculate_delay_penalty((*d).clone(), today)
            .delay_penalty
            - d.delay_penalty;
        if live_rest > Decimal::ZERO {
            *fees.entry(today.max(d.due_date)).or_default() += live_rest;
        }
        out.extend(
            fees.into_iter()
                .map(|(date, amount)| penalty_entry(&d.id, &d.period, date, amount)),
        );
        paid_on_dues += d.paid_principal + d.paid_penalty;
    }
    for a in inner
        .finance
        .adjustments
        .iter()
        .filter(|a| a.status == REQUEST_APPROVED && crate::auth::same_id(&a.site_id, site_id))
    {
        // A re-evaluation reverses the penalty revenue itself (it was never
        // owed); a waiver forgives penalty that was owed.
        let (source, account) = if a.kind == ADJUSTMENT_PENALTY_REEVALUATION {
            ("PENALTY_REVERSAL", de::PENALTY_REVENUE)
        } else if a.kind == ADJUSTMENT_PENALTY_WAIVER {
            ("WAIVER", de::PENALTY_WAIVED)
        } else {
            ("WRITE_OFF", de::WRITE_OFF_EXPENSE)
        };
        out.push(Entry {
            date: a.booked_on.unwrap_or_else(|| {
                a.decided_at
                    .map(|t| local_date(inner, site_id, t))
                    .unwrap_or(today)
            }),
            source,
            reference: format!("ADJ-{}", a.id),
            description: a.reason.clone(),
            lines: vec![
                Posting::debit(account, a.amount),
                Posting::credit(de::DUES_RECEIVABLE, a.amount),
            ],
        });
    }
    push_correction_entries(inner, site_id, &mut out);
    let mut receipt_allocations = Decimal::ZERO;
    for r in inner
        .payment_receipts
        .iter()
        .filter(|r| crate::auth::same_id(&r.site_id, site_id))
    {
        let allocated = r.allocated_principal + r.allocated_penalty;
        let reversal = r.receipt_type == LEDGER_KIND_REVERSAL;
        let virman = r.payment_channel == PaymentChannel::InterLedger;
        let date = local_date(inner, site_id, r.issued_at);
        let mut lines = if virman {
            vec![
                Posting::debit(de::ADVANCES_RECEIVED, allocated),
                Posting::credit(de::DUES_RECEIVABLE, allocated),
            ]
        } else {
            vec![
                Posting::debit(cash_account(r.payment_channel), r.total_amount),
                Posting::credit(de::DUES_RECEIVABLE, allocated),
                Posting::credit(de::ADVANCES_RECEIVED, r.allocated_advance),
            ]
        };
        if reversal {
            for l in lines.iter_mut() {
                std::mem::swap(&mut l.debit, &mut l.credit);
            }
            receipt_allocations -= allocated;
        } else {
            receipt_allocations += allocated;
        }
        lines.retain(|l| l.debit > Decimal::ZERO || l.credit > Decimal::ZERO);
        out.push(Entry {
            date,
            source: if reversal { "REVERSAL" } else { "RECEIPT" },
            reference: r.receipt_number.clone(),
            description: format!("{} · {}", r.payer_name, label_of(inner, &r.unit_id)),
            lines,
        });
    }
    // Advances applied to dues without a receipt (automatic offsets).
    let advance_use = paid_on_dues - receipt_allocations;
    if !advance_use.is_zero() {
        let amount = advance_use.abs();
        let (dr, cr) = if advance_use > Decimal::ZERO {
            (de::ADVANCES_RECEIVED, de::DUES_RECEIVABLE)
        } else {
            (de::DUES_RECEIVABLE, de::ADVANCES_RECEIVED)
        };
        out.push(Entry {
            date: today,
            source: "ADVANCE_USE",
            reference: "AVANS-MAHSUP".into(),
            description: "Avans bakiyesinden otomatik mahsup".into(),
            lines: vec![Posting::debit(dr, amount), Posting::credit(cr, amount)],
        });
    }
    for p in inner.finance.exit_payouts.iter().filter(|p| {
        crate::auth::same_id(&p.site_id, site_id)
            && p.status == REQUEST_APPROVED
            && p.kind == "PAYOUT"
            && p.amount > Decimal::ZERO
    }) {
        let date = local_date(inner, site_id, p.decided_at.unwrap_or(p.created_at));
        let description = match p
            .payment_reference
            .as_deref()
            .map(str::trim)
            .filter(|r| !r.is_empty())
        {
            Some(reference) => format!(
                "Avans iadesi · {} · {} · {}",
                p.beneficiary_name,
                label_of(inner, &p.unit_id),
                reference
            ),
            None => format!(
                "Avans iadesi · {} · {}",
                p.beneficiary_name,
                label_of(inner, &p.unit_id)
            ),
        };
        out.push(Entry {
            date,
            source: "EXIT_PAYOUT",
            reference: format!("EXIT-SETTLEMENT-{}", p.id),
            description,
            lines: vec![
                Posting::debit(de::ADVANCES_RECEIVED, p.amount),
                Posting::credit(de::BANK, p.amount),
            ],
        });
    }
    let vendor_name = |id: i64| {
        inner
            .finance
            .vendors
            .iter()
            .find(|v| v.id == id)
            .map(|v| v.name.clone())
            .unwrap_or_default()
    };
    for e in inner.finance.expenses.iter().filter(|e| {
        crate::auth::same_id(&e.site_id, site_id)
            && matches!(
                e.status.as_str(),
                EXPENSE_APPROVED | EXPENSE_PARTIALLY_PAID | EXPENSE_PAID
            )
    }) {
        out.push(Entry {
            date: e.booked_on.unwrap_or(e.invoice_date),
            source: "EXPENSE",
            reference: e.invoice_number.clone(),
            description: format!("{} · {}", vendor_name(e.vendor_id), e.category),
            lines: vec![
                Posting::debit(de::expense_account(&e.category), e.total_amount),
                Posting::credit(de::VENDORS_PAYABLE, e.total_amount),
            ],
        });
    }
    for p in inner
        .finance
        .expense_payments
        .iter()
        .filter(|p| crate::auth::same_id(&p.site_id, site_id))
    {
        let account = if p.method == "CASH" {
            de::CASH
        } else {
            de::BANK
        };
        out.push(Entry {
            date: p.booked_on.unwrap_or(p.paid_on),
            source: "EXPENSE_PAYMENT",
            reference: format!("ODEME-{}", p.id),
            description: p
                .reference
                .clone()
                .unwrap_or_else(|| format!("Fatura #{}", p.invoice_id)),
            lines: vec![
                Posting::debit(de::VENDORS_PAYABLE, p.amount),
                Posting::credit(account, p.amount),
            ],
        });
    }
    let projects: Vec<&CapitalProject> = inner
        .capital_projects
        .iter()
        .filter(|p| crate::auth::same_id(&p.site_id, site_id))
        .collect();
    for d in inner
        .capital_disbursements
        .iter()
        .filter(|d| projects.iter().any(|p| p.id == d.project_id))
    {
        out.push(Entry {
            date: d.disbursement_date,
            source: "CAPITAL_DISBURSEMENT",
            reference: d.invoice_number.clone().unwrap_or_else(|| d.id.clone()),
            description: format!("{} · {}", d.recipient_name, d.milestone_name),
            lines: vec![
                Posting::debit(de::CAPITAL_EXPENDITURE, d.amount),
                Posting::credit(de::BANK, d.amount),
            ],
        });
    }
    for m in inner
        .finance
        .journal_entries
        .iter()
        .filter(|m| crate::auth::same_id(&m.site_id, site_id))
    {
        out.push(Entry {
            date: m.entry_date,
            source: match m.kind.as_str() {
                "OPENING" => "OPENING",
                "RESERVE_ALLOCATION" => "RESERVE_ALLOCATION",
                "RESERVE_USE" => "RESERVE_USE",
                "BANK_FEE" => "BANK_FEE",
                _ => "GENERAL",
            },
            reference: format!("YEV-{}", m.id),
            description: m.description.clone(),
            lines: inner
                .finance
                .journal_lines
                .iter()
                .filter(|l| l.entry_id == m.id)
                .map(|l| Posting {
                    account: l.account_code.clone(),
                    debit: l.debit,
                    credit: l.credit,
                })
                .collect(),
        });
    }
    if let Some(opening) = opening {
        push_opening_entries(inner, opening, &mut out);
        push_opening_corrections(opening, &mut out);
    }
    // A closed month is reported from the journal captured at close. Payments
    // received later and approved corrections therefore cannot rewrite its books.
    for period in inner.dues_periods.iter().filter(|period| {
        crate::auth::same_id(&period.site_id, site_id) && period.status == DuesPeriodStatus::Closed
    }) {
        let Ok(billing_period) =
            crate::domain::billing_period::BillingPeriod::parse(&period.period_name)
        else {
            continue;
        };
        let Some(snapshot) = inner
            .dues_period_snapshots
            .iter()
            .filter(|snapshot| {
                crate::auth::same_id(&snapshot.site_id, site_id)
                    && crate::auth::same_id(&snapshot.period_id, &period.id)
            })
            .max_by_key(|snapshot| snapshot.snapshot_version)
        else {
            continue;
        };
        out.retain(|entry| {
            entry.date < billing_period.first_day() || entry.date > billing_period.last_day()
        });
        out.extend(snapshot.journal_entries.iter().map(|entry| {
            Entry {
                date: entry.date,
                source: source_kind(&entry.source),
                reference: entry.reference.clone(),
                description: entry.description.clone(),
                lines: entry
                    .lines
                    .iter()
                    .map(|line| Posting {
                        account: line.account_code.clone(),
                        debit: line.debit,
                        credit: line.credit,
                    })
                    .collect(),
            }
        }));
    }
    out.sort_by(|a, b| a.date.cmp(&b.date).then(a.reference.cmp(&b.reference)));
    out
}

/// OB-12: each correction reverses the old figure and posts the new one. On the
/// opening date it is part of the opening balances, later a prior-period adjustment.
fn push_opening_corrections(opening: &SiteOpening, out: &mut Vec<Entry>) {
    for c in &opening.corrections {
        let (debit, credit) = match c.target {
            OpeningTarget::Cash => (de::CASH, de::OPENING_BALANCE),
            OpeningTarget::Bank => (de::BANK, de::OPENING_BALANCE),
            OpeningTarget::Reserve => (de::OPENING_BALANCE, de::RESERVE_FUND),
            OpeningTarget::VendorPayables => (de::OPENING_BALANCE, de::VENDORS_PAYABLE),
            OpeningTarget::Debt => (de::DUES_RECEIVABLE, de::OPENING_BALANCE),
            OpeningTarget::Credit => (de::OPENING_BALANCE, de::ADVANCES_RECEIVED),
        };
        for (label, debit, credit, amount) in [
            ("iptal", credit, debit, c.old_amount + c.old_late_fee),
            ("düzeltme", debit, credit, c.new_amount + c.new_late_fee),
        ] {
            if amount > Decimal::ZERO {
                out.push(Entry {
                    date: c.effective_date,
                    source: if c.effective_date == opening.opening_date {
                        "OPENING"
                    } else {
                        "OPENING_CORRECTION"
                    },
                    reference: c
                        .due_id
                        .clone()
                        .unwrap_or_else(|| format!("DEVIR-DUZ-{}", c.id)),
                    description: format!("Devir {label} · {}", c.reason),
                    lines: vec![
                        Posting::debit(debit, amount),
                        Posting::credit(credit, amount),
                    ],
                });
            }
        }
    }
}

/// OB-5: every opening amount is posted against account 500 on the opening date,
/// so none of it is income or expense.
fn push_opening_entries(inner: &AppStateInner, opening: &SiteOpening, out: &mut Vec<Entry>) {
    let mut push = |reference: String, description: String, debit: &str, credit: &str, amount| {
        if amount > Decimal::ZERO {
            out.push(Entry {
                date: opening.opening_date,
                source: "OPENING",
                reference,
                description,
                lines: vec![
                    Posting::debit(debit, amount),
                    Posting::credit(credit, amount),
                ],
            });
        }
    };
    for (reference, description, debit, credit, amount) in [
        (
            "DEVIR-KASA",
            "Devir kasa",
            de::CASH,
            de::OPENING_BALANCE,
            opening.cash,
        ),
        (
            "DEVIR-BANKA",
            "Devir banka",
            de::BANK,
            de::OPENING_BALANCE,
            opening.bank,
        ),
        (
            "DEVIR-YEDEK",
            "Devir yedek akçe",
            de::OPENING_BALANCE,
            de::RESERVE_FUND,
            opening.reserve,
        ),
        (
            "DEVIR-SATICI",
            "Devir ödenmemiş faturalar",
            de::OPENING_BALANCE,
            de::VENDORS_PAYABLE,
            opening.vendor_payables,
        ),
    ] {
        push(reference.into(), description.into(), debit, credit, amount);
    }
    for (index, line) in opening.lines.iter().enumerate() {
        let label = label_of(inner, &line.unit_id);
        let amount = line.principal + line.late_fee;
        match line.kind {
            OpeningLineKind::Debt => push(
                line.due_id.clone().unwrap_or_default(),
                format!("Devir borcu · {label}"),
                de::DUES_RECEIVABLE,
                de::OPENING_BALANCE,
                amount,
            ),
            OpeningLineKind::Credit => push(
                format!("DEVIR-ALACAK-{}", index + 1),
                format!("Devir alacağı · {label}"),
                de::OPENING_BALANCE,
                de::ADVANCES_RECEIVED,
                amount,
            ),
        }
    }
}

fn source_kind(source: &str) -> &'static str {
    match source {
        "ACCRUAL" => "ACCRUAL",
        "PENALTY" => "PENALTY",
        "RECEIPT" => "RECEIPT",
        "REVERSAL" => "REVERSAL",
        "ADVANCE_USE" => "ADVANCE_USE",
        "EXIT_PAYOUT" => "EXIT_PAYOUT",
        "WAIVER" => "WAIVER",
        "WRITE_OFF" => "WRITE_OFF",
        "EXPENSE" => "EXPENSE",
        "EXPENSE_PAYMENT" => "EXPENSE_PAYMENT",
        "CAPITAL_DISBURSEMENT" => "CAPITAL_DISBURSEMENT",
        "CANCELLATION" => "CANCELLATION",
        "CREDIT_NOTE" => "CREDIT_NOTE",
        "OPENING" => "OPENING",
        "OPENING_CORRECTION" => "OPENING_CORRECTION",
        "RESERVE_ALLOCATION" => "RESERVE_ALLOCATION",
        "RESERVE_USE" => "RESERVE_USE",
        "BANK_FEE" => "BANK_FEE",
        _ => "GENERAL",
    }
}

/// The original accrual and the reversing entry of every approved cancel and
/// re-issue, and the reversing entry of every approved credit note. The paid
/// amount that moved to the advance balance is posted by the advance-use entry,
/// because the receipts keep their allocation while the liability's paid amount
/// no longer counts them.
fn push_correction_entries(inner: &AppStateInner, site_id: &str, out: &mut Vec<Entry>) {
    for c in inner
        .finance
        .corrections
        .iter()
        .filter(|c| c.status == REQUEST_APPROVED && crate::auth::same_id(&c.site_id, site_id))
    {
        let original = inner
            .dues
            .iter()
            .find(|d| crate::auth::same_id(&d.id, &c.due_id));
        let revenue = match original {
            Some(d) if d.expense_type == ExpenseType::CapitalDues => de::CAPITAL_DUES_REVENUE,
            _ => de::OPERATING_DUES_REVENUE,
        };
        let date = c
            .decided_at
            .map(|t| local_date(inner, site_id, t))
            .unwrap_or_else(|| site_today(inner, site_id));
        let cancels = !is_partial_credit_correction(c);
        let principal = if cancels {
            c.principal_before.unwrap_or_default()
        } else {
            c.amount
        };
        let fee = if cancels {
            c.penalty_before.unwrap_or_default()
        } else {
            c.penalty_reversed.unwrap_or_default()
        };
        let label = label_of(inner, &c.unit_id);
        if cancels {
            // The liability itself is skipped above, so post what it accrued,
            // including what credit notes and adjustments took off before: each
            // of those has its own reversing entry.
            let (credited, fee_reversed) = credited_total(inner, &c.due_id);
            let principal =
                principal + credited + adjusted_total(inner, &c.due_id, ADJUSTMENT_WRITE_OFF);
            let fee = fee
                + fee_reversed
                + adjusted_total(inner, &c.due_id, ADJUSTMENT_PENALTY_WAIVER)
                + adjusted_total(inner, &c.due_id, ADJUSTMENT_PENALTY_REEVALUATION);
            if principal > Decimal::ZERO {
                out.push(Entry {
                    date: original.map_or(date, accrual_date),
                    source: "ACCRUAL",
                    reference: c.due_id.clone(),
                    description: format!("{} · {}", c.period, label),
                    lines: vec![
                        Posting::debit(de::DUES_RECEIVABLE, principal),
                        Posting::credit(revenue, principal),
                    ],
                });
            }
            match original {
                Some(d) => push_cancelled_late_fees(inner, d, fee, date, out),
                // Nothing tells when it was booked: post it with the reversal,
                // which reverses it either way.
                None if fee > Decimal::ZERO => {
                    out.push(penalty_entry(&c.due_id, &c.period, date, fee));
                }
                None => {}
            }
        }
        let mut lines = Vec::new();
        if principal > Decimal::ZERO {
            lines.push(Posting::debit(revenue, principal));
        }
        if fee > Decimal::ZERO {
            lines.push(Posting::debit(de::PENALTY_REVENUE, fee));
        }
        if lines.is_empty() {
            continue;
        }
        lines.push(Posting::credit(de::DUES_RECEIVABLE, principal + fee));
        out.push(Entry {
            date,
            source: if cancels {
                "CANCELLATION"
            } else {
                "CREDIT_NOTE"
            },
            reference: format!("KOR-{}", c.id),
            description: format!("{} · {} · {}", c.period, label, c.reason),
            lines,
        });
    }
}

/// The late fee of a cancelled liability, on the days it was booked, so a
/// cancellation decided after a year end leaves that year's fees in place (#2165).
fn push_cancelled_late_fees(
    inner: &AppStateInner,
    due: &DuesLiability,
    fee: Decimal,
    cancelled_on: NaiveDate,
    out: &mut Vec<Entry>,
) {
    let mut rest = fee;
    let mut first_booked: Option<NaiveDate> = None;
    for a in inner
        .finance
        .late_fee_accruals
        .iter()
        .filter(|a| a.due_id == due.id)
    {
        let day = a.booked_on.unwrap_or(a.accrual_date);
        first_booked = Some(first_booked.map_or(day, |first| first.min(day)));
        let amount = a.daily_amount.min(rest);
        if amount > Decimal::ZERO {
            rest -= amount;
            out.push(penalty_entry(
                &due.id,
                &due.period,
                day.min(cancelled_on),
                amount,
            ));
        }
    }
    if rest > Decimal::ZERO {
        let day = penalty_rest_date(due, first_booked, || cancelled_on);
        out.push(penalty_entry(
            &due.id,
            &due.period,
            day.min(cancelled_on),
            rest,
        ));
    }
}

fn in_range(date: NaiveDate, from: Option<NaiveDate>, to: Option<NaiveDate>) -> bool {
    from.is_none_or(|f| date >= f) && to.is_none_or(|t| date <= t)
}

fn balance(entries: &[Entry], account: &str, to: Option<NaiveDate>) -> Decimal {
    let lines: Vec<&Posting> = entries
        .iter()
        .filter(|e| in_range(e.date, None, to))
        .flat_map(|e| e.lines.iter())
        .filter(|l| l.account == account)
        .collect();
    de::trial_balance(lines)
        .first()
        .map(|r| r.balance)
        .unwrap_or(Decimal::ZERO)
}

fn movement(
    entries: &[Entry],
    account: &str,
    from: NaiveDate,
    to: NaiveDate,
    credit: bool,
) -> Decimal {
    entries
        .iter()
        .filter(|e| in_range(e.date, Some(from), Some(to)))
        .flat_map(|e| e.lines.iter())
        .filter(|l| l.account == account)
        .map(|l| if credit { l.credit } else { l.debit })
        .sum()
}

fn budget_for_year<'a>(
    inner: &'a AppStateInner,
    site_id: &str,
    year: i32,
) -> Option<&'a OperatingBudget> {
    inner
        .operating_budgets
        .iter()
        .filter(|b| crate::auth::same_id(&b.site_id, site_id) && b.fiscal_year == year)
        .filter(|b| b.is_in_force() || b.status == BUDGET_SUPERSEDED)
        .max_by_key(|b| (b.is_in_force(), b.created_at))
}

fn pct(part: Decimal, whole: Decimal) -> Option<Decimal> {
    (whole > Decimal::ZERO).then(|| {
        (part * Decimal::ONE_HUNDRED / whole)
            .round_dp_with_strategy(2, RoundingStrategy::MidpointNearestEven)
    })
}

pub fn budget_vs_actual(inner: &AppStateInner, site_id: &str, year: i32) -> BudgetVsActual {
    let budget = budget_for_year(inner, site_id, year);
    let mut rows: Vec<BudgetVsActualRow> = BUDGET_CATEGORIES
        .iter()
        .map(|c| {
            let budgeted: Decimal = budget
                .map(|b| {
                    b.lines
                        .iter()
                        .filter(|l| l.category == *c)
                        .map(|l| l.annual_amount)
                        .sum()
                })
                .unwrap_or(Decimal::ZERO);
            let actual: Decimal = inner
                .finance
                .expenses
                .iter()
                .filter(|e| {
                    crate::auth::same_id(&e.site_id, site_id)
                        && e.category == *c
                        && e.invoice_date.year() == year
                        && matches!(
                            e.status.as_str(),
                            EXPENSE_APPROVED | EXPENSE_PARTIALLY_PAID | EXPENSE_PAID
                        )
                })
                .map(|e| e.total_amount)
                .sum();
            BudgetVsActualRow {
                category: c.to_string(),
                budgeted,
                actual,
                variance: budgeted - actual,
                used_percent: pct(actual, budgeted),
            }
        })
        .filter(|r| !r.budgeted.is_zero() || !r.actual.is_zero())
        .collect();
    rows.sort_by(|a, b| a.category.cmp(&b.category));
    BudgetVsActual {
        site_id: site_id.to_string(),
        budget_id: budget.map(|b| b.id.clone()),
        fiscal_year: year,
        total_budgeted: rows.iter().map(|r| r.budgeted).sum(),
        total_actual: rows.iter().map(|r| r.actual).sum(),
        rows,
    }
}

/// Whether `caller` is eligible for SM-5 sole-manager self-approval (ignoring
/// whether they have already stepped up, so the UI can show the button and
/// trigger the password prompt on submit).
fn sole_manager_can_self_approve(inner: &AppStateInner, caller: &Caller) -> bool {
    crate::services::finance_common::authorize_four_eyes_decision(
        inner,
        &caller.site_id,
        &caller.user_id,
        caller.role,
        /* is_requester */ true,
        /* approve */ true,
        /* stepped_up */ true,
    )
    .is_ok_and(|self_approved| self_approved)
}

/// Whether `caller` may sign the invoice now; the same rules `approve_expense` enforces.
fn may_sign(inner: &AppStateInner, e: &ExpenseInvoice, caller: &Caller, limit: Decimal) -> bool {
    let is_creator = same_actor(&e.created_by, &caller.actor());
    e.status == EXPENSE_PENDING
        && (!is_creator || sole_manager_can_self_approve(inner, caller))
        && !e
            .approvals
            .iter()
            .any(|a| same_actor(&a.approver, &caller.actor()))
        && if caller.is_auditor() {
            auditor_may_approve(inner, e, limit)
        } else {
            caller.is_staff() && !redundant_manager_signature(e, limit)
        }
}

/// Above the manager limit a manager signature is already on the invoice, so another
/// manager signature cannot complete it: only the auditor's signature is still missing.
fn redundant_manager_signature(e: &ExpenseInvoice, limit: Decimal) -> bool {
    e.total_amount > limit
        && e.approvals
            .iter()
            .any(|a| a.role == Role::SiteManager.as_str())
}

fn expense_view(inner: &AppStateInner, e: &ExpenseInvoice, caller: &Caller) -> ExpenseView {
    let paid: Decimal = inner
        .finance
        .expense_payments
        .iter()
        .filter(|p| p.invoice_id == e.id)
        .map(|p| p.amount)
        .sum();
    let limit = manager_limit(inner, &e.site_id);
    ExpenseView {
        vendor_name: inner
            .finance
            .vendors
            .iter()
            .find(|v| v.id == e.vendor_id)
            .map(|v| v.name.clone())
            .unwrap_or_default(),
        paid_amount: paid,
        open_amount: (e.total_amount - paid).max(Decimal::ZERO),
        needs_auditor: e.status == EXPENSE_PENDING && e.total_amount > limit && !auditor_signed(e),
        auditor_may_approve: e.status == EXPENSE_PENDING
            && !auditor_signed(e)
            && auditor_may_approve(inner, e, limit),
        may_approve: may_sign(inner, e, caller, limit),
        signatures: e
            .approvals
            .iter()
            .map(|a| ExpenseSignature {
                name: actor_display_name(inner, &a.approver),
                role: a.role.clone(),
                signed_at: a.approved_at,
                self_approved: a.self_approved,
            })
            .collect(),
        needs_manager: e.status == EXPENSE_PENDING
            && !e
                .approvals
                .iter()
                .any(|a| a.role == Role::SiteManager.as_str())
            && (e.total_amount > limit || e.approvals.is_empty()),
        rejected_by_name: e
            .rejected_by
            .as_deref()
            .map(|actor| actor_display_name(inner, actor)),
        invoice: e.clone(),
    }
}

/// Whether `approve_expense` by this caller would move a pending invoice on:
/// not their own, not already approved by them, and by a role still needed.
pub(crate) fn expense_awaits(inner: &AppStateInner, caller: &Caller, e: &ExpenseInvoice) -> bool {
    if e.status != EXPENSE_PENDING
        || !crate::auth::same_id(&e.site_id, &caller.site_id)
        || e.approvals
            .iter()
            .any(|a| same_actor(&a.approver, &caller.actor()))
    {
        return false;
    }
    if same_actor(&e.created_by, &caller.actor()) && !sole_manager_can_self_approve(inner, caller) {
        return false;
    }
    let limit = manager_limit(inner, &caller.site_id);
    if caller.is_auditor() {
        return auditor_may_approve(inner, e, limit);
    }
    // Above the limit one manager approval is enough from the managers.
    !e.approvals
        .iter()
        .any(|a| a.role == Role::SiteManager.as_str())
}

/// Separation of duties (#1830): the auditor audits this spending later, so below
/// the manager limit the management side approves it. Only when the recorder is the
/// site's sole manager may the auditor sign instead, so the invoice is not stuck.
/// With no active manager at all `all` is vacuously true, for the same reason.
fn auditor_may_approve(inner: &AppStateInner, e: &ExpenseInvoice, limit: Decimal) -> bool {
    if e.total_amount > limit {
        return true;
    }
    let today = site_today(inner, &e.site_id);
    active_site_managers(inner, &e.site_id, today)
        .iter()
        .all(|id| same_actor(&format!("user:{id}"), &e.created_by))
}

fn auditor_signed(e: &ExpenseInvoice) -> bool {
    e.approvals.iter().any(|a| a.role == Role::Auditor.as_str())
}

fn manager_limit(inner: &AppStateInner, site_id: &str) -> Decimal {
    inner
        .finance
        .approval_policies
        .iter()
        .find(|p| crate::auth::same_id(&p.site_id, site_id))
        .map(|p| p.manager_limit)
        .unwrap_or_else(|| Decimal::from(DEFAULT_MANAGER_LIMIT))
}

pub struct AccountingService {
    store: FinanceStore,
}

impl AccountingService {
    pub fn new(state: &AppState) -> Self {
        Self {
            store: FinanceStore::new(state),
        }
    }

    // ----- vendors ---------------------------------------------------------

    pub async fn create_vendor(
        &self,
        caller: &Caller,
        req: CreateVendorRequest,
    ) -> FinanceResult<Vendor> {
        let name = non_empty(&req.name, 2, "name")?;
        let tax_id = TaxId::parse(&req.tax_id).map_err(|e| invalid(e.to_string()))?;
        let iban = match opt_text(&req.iban) {
            Some(raw) => Some(
                TrIban::parse(&raw)
                    .map_err(|e| invalid(e.to_string()))?
                    .into_string(),
            ),
            None => None,
        };
        let duplicate = self
            .store
            .read(|inner| {
                inner.finance.vendors.iter().any(|v| {
                    crate::auth::same_id(&v.site_id, &caller.site_id) && v.tax_id == tax_id.as_str()
                })
            })
            .await;
        if duplicate {
            return Err(conflict(format!(
                "A vendor with tax id {} exists",
                tax_id.as_str()
            )));
        }
        let vendor = Vendor {
            id: 0,
            site_id: caller.site_id.clone(),
            name,
            tax_id: tax_id.as_str().to_string(),
            iban,
            email: opt_text(&req.email),
            phone: opt_text(&req.phone),
            active: true,
            created_at: Utc::now(),
        };
        Ok(self.store.insert(vendor, col::vendors).await?)
    }

    pub async fn vendors(&self, site_id: &str) -> Vec<Vendor> {
        self.store
            .read(|inner| {
                inner
                    .finance
                    .vendors
                    .iter()
                    .filter(|v| crate::auth::same_id(&v.site_id, site_id))
                    .cloned()
                    .collect()
            })
            .await
    }

    // ----- approval policy and invoices -------------------------------------

    pub async fn policy(&self, site_id: &str) -> Decimal {
        self.store.read(|inner| manager_limit(inner, site_id)).await
    }

    pub async fn set_policy(
        &self,
        caller: &Caller,
        req: SetApprovalPolicyRequest,
    ) -> FinanceResult<ExpenseApprovalPolicy> {
        if req.manager_limit < Decimal::ZERO || req.manager_limit.scale() > 2 {
            return Err(invalid(
                "manager_limit must be zero or positive with at most 2 decimals",
            ));
        }
        let existing = self
            .store
            .read(|inner| {
                inner
                    .finance
                    .approval_policies
                    .iter()
                    .find(|p| crate::auth::same_id(&p.site_id, &caller.site_id))
                    .map(|p| p.id)
            })
            .await;
        let policy = ExpenseApprovalPolicy {
            id: existing.unwrap_or(0),
            site_id: caller.site_id.clone(),
            manager_limit: req.manager_limit,
            updated_by: caller.actor(),
            updated_at: Utc::now(),
        };
        Ok(self.store.upsert(policy, col::approval_policies).await?)
    }

    pub async fn create_expense(
        &self,
        caller: &Caller,
        req: CreateExpenseRequest,
    ) -> FinanceResult<ExpenseView> {
        money(req.net_amount, "net_amount")?;
        if req.vat_amount < Decimal::ZERO || req.vat_amount.scale() > 2 {
            return Err(invalid(
                "vat_amount must be zero or positive with at most 2 decimals",
            ));
        }
        let number = non_empty(&req.invoice_number, 1, "invoice_number")?;
        let category = BUDGET_CATEGORIES
            .into_iter()
            .find(|c| c.eq_ignore_ascii_case(req.category.trim()))
            .ok_or_else(|| invalid(format!("Unknown expense category '{}'", req.category)))?;
        if req.due_date.is_some_and(|d| d < req.invoice_date) {
            return Err(invalid("due_date is before invoice_date"));
        }
        let (budget_id, booked_on) = self
            .store
            .read(|inner| {
                let vendor_ok = inner.finance.vendors.iter().any(|v| {
                    v.id == req.vendor_id
                        && v.active
                        && crate::auth::same_id(&v.site_id, &caller.site_id)
                });
                if !vendor_ok {
                    return Err(not_found(format!("Vendor {} not found", req.vendor_id)));
                }
                if inner.finance.expenses.iter().any(|e| {
                    crate::auth::same_id(&e.site_id, &caller.site_id)
                        && e.vendor_id == req.vendor_id
                        && e.invoice_number == number
                }) {
                    return Err(conflict(format!(
                        "Invoice {} of this vendor is already recorded",
                        number
                    )));
                }
                let invoice_period =
                    crate::domain::billing_period::BillingPeriod::of_date(req.invoice_date);
                let is_closed = inner.dues_periods.iter().any(|p| {
                    crate::auth::same_id(&p.site_id, &caller.site_id)
                        && matches!(
                            p.status,
                            DuesPeriodStatus::Closed | DuesPeriodStatus::Locked
                        )
                        && crate::domain::billing_period::BillingPeriod::parse(&p.period_name)
                            .ok()
                            == Some(invoice_period)
                });
                let open_date = open_period_booking_date(inner, &caller.site_id, req.invoice_date);
                if is_closed && !req.post_in_open_month {
                    return Err(conflict(
                        sitepulse_domain::domain::PeriodRefusalCode::Rc2.format_conflict(format!(
                            "Billing period {} is closed. Post in the open month ({}) with a reference to {}. Alternative: post_in_open_month true, booking_date {}.",
                            invoice_period.key(),
                            open_date,
                            invoice_period.key(),
                            open_date
                        )),
                    ));
                }
                let booked_on = is_closed.then_some(open_date);
                let budget_id = crate::services::operating_budget_service::budget_in_force(
                    inner,
                    &caller.site_id,
                    req.invoice_date,
                )
                .map(|b| b.id.clone());
                Ok((budget_id, booked_on))
            })
            .await?;
        let invoice = ExpenseInvoice {
            id: 0,
            site_id: caller.site_id.clone(),
            vendor_id: req.vendor_id,
            invoice_number: number,
            invoice_date: req.invoice_date,
            due_date: req.due_date,
            category: category.to_string(),
            description: opt_text(&req.description),
            net_amount: req.net_amount,
            vat_amount: req.vat_amount,
            total_amount: req.net_amount + req.vat_amount,
            document_ref: opt_text(&req.document_ref),
            status: EXPENSE_PENDING.to_string(),
            budget_id,
            approvals: Vec::new(),
            rejection_reason: None,
            rejected_by: None,
            rejected_at: None,
            created_by: caller.actor(),
            created_at: Utc::now(),
            booked_on,
        };
        let saved = self.store.insert(invoice, col::expenses).await?;
        Ok(self
            .store
            .read(|inner| expense_view(inner, &saved, caller))
            .await)
    }

    pub async fn expenses(&self, caller: &Caller) -> Vec<ExpenseView> {
        let site_id = &caller.site_id;
        self.store
            .read(|inner| {
                let mut rows: Vec<ExpenseView> = inner
                    .finance
                    .expenses
                    .iter()
                    .filter(|e| crate::auth::same_id(&e.site_id, site_id))
                    .map(|e| expense_view(inner, e, caller))
                    .collect();
                rows.sort_by_key(|a| std::cmp::Reverse(a.invoice.invoice_date));

                rows
            })
            .await
    }

    async fn find_expense(&self, site_id: &str, id: i64) -> FinanceResult<ExpenseInvoice> {
        self.store
            .read(|inner| {
                inner
                    .finance
                    .expenses
                    .iter()
                    .find(|e| e.id == id && crate::auth::same_id(&e.site_id, site_id))
                    .cloned()
            })
            .await
            .ok_or_else(|| not_found(format!("Expense invoice {} not found", id)))
    }

    /// Four-eyes approval: never the creator unless SM-5 sole-manager
    /// self-approval applies with step-up; above the manager limit both a
    /// manager and the auditor approve.
    ///
    /// Always treats the caller as not stepped up (`stepped_up = false`); use
    /// [`Self::approve_expense_with_step_up`] when a request carries step-up.
    pub async fn approve_expense(&self, caller: &Caller, id: i64) -> FinanceResult<ExpenseView> {
        self.approve_expense_with_step_up(caller, id, false).await
    }

    /// Four-eyes approval allowing SM-5 sole-manager self-approval when
    /// `stepped_up` is true (#1886).
    pub async fn approve_expense_with_step_up(
        &self,
        caller: &Caller,
        id: i64,
        stepped_up: bool,
    ) -> FinanceResult<ExpenseView> {
        let mut e = self.find_expense(&caller.site_id, id).await?;
        if e.status != EXPENSE_PENDING {
            return Err(conflict(format!(
                "Invoice {} is {}",
                e.invoice_number, e.status
            )));
        }
        if e.approvals
            .iter()
            .any(|a| same_actor(&a.approver, &caller.actor()))
        {
            return Err(conflict("You have already approved this invoice"));
        }
        let is_creator = same_actor(&e.created_by, &caller.actor());
        let self_approved = if is_creator {
            self.store
                .read(|inner| {
                    crate::services::finance_common::authorize_four_eyes_decision(
                        inner,
                        &caller.site_id,
                        &caller.user_id,
                        caller.role,
                        true,
                        true,
                        stepped_up,
                    )
                })
                .await
                .map_err(|err| match err {
                    sitepulse_domain::domain::self_approval::FourEyesApprovalError::StepUpRequired => {
                        FinanceError::StepUp(err.to_string())
                    }
                    sitepulse_domain::domain::self_approval::FourEyesApprovalError::FourEyesRequired => {
                        FinanceError::Forbidden(
                            "The person who recorded the invoice cannot approve it (four-eyes)"
                                .into(),
                        )
                    }
                })?
        } else {
            false
        };
        if caller.is_auditor() {
            let allowed = self
                .store
                .read(|inner| auditor_may_approve(inner, &e, manager_limit(inner, &caller.site_id)))
                .await;
            if !allowed {
                return Err(FinanceError::Forbidden(
                    "An invoice within the manager limit is approved by a site manager".into(),
                ));
            }
        }
        let limit = self.policy(&caller.site_id).await;
        if !caller.is_auditor() && redundant_manager_signature(&e, limit) {
            return Err(conflict(
                "Above the manager limit the auditor's signature is still missing",
            ));
        }
        let role = if caller.is_auditor() {
            Role::Auditor
        } else {
            Role::SiteManager
        };
        e.approvals.push(ExpenseApproval {
            approver: caller.actor(),
            role: role.as_str().to_string(),
            approved_at: Utc::now(),
            self_approved,
        });
        let has_manager = e
            .approvals
            .iter()
            .any(|a| a.role == Role::SiteManager.as_str());
        let has_auditor = e.approvals.iter().any(|a| a.role == Role::Auditor.as_str());
        let complete = if e.total_amount > limit {
            has_manager && has_auditor
        } else {
            !e.approvals.is_empty()
        };
        if complete {
            e.status = EXPENSE_APPROVED.to_string();
            // A document dated in a closed month is booked in the open month so the
            // closed month keeps its close snapshot (STORY-07-12).
            e.booked_on = Some(
                self.store
                    .read(|inner| open_period_booking_date(inner, &caller.site_id, e.invoice_date))
                    .await,
            );
        }
        let saved = self.store.update(e, col::expenses).await?;
        Ok(self
            .store
            .read(|inner| expense_view(inner, &saved, caller))
            .await)
    }

    pub async fn reject_expense(
        &self,
        caller: &Caller,
        id: i64,
        req: RejectExpenseRequest,
    ) -> FinanceResult<ExpenseView> {
        let reason = non_empty(&req.reason, 3, "reason")?;
        let mut e = self.find_expense(&caller.site_id, id).await?;
        if e.status != EXPENSE_PENDING {
            return Err(conflict(format!(
                "Invoice {} is {}",
                e.invoice_number, e.status
            )));
        }
        e.status = EXPENSE_REJECTED.to_string();
        e.rejection_reason = Some(reason);
        e.rejected_by = Some(caller.actor());
        e.rejected_at = Some(Utc::now());
        let saved = self.store.update(e, col::expenses).await?;
        Ok(self
            .store
            .read(|inner| expense_view(inner, &saved, caller))
            .await)
    }

    pub async fn pay_expense(
        &self,
        caller: &Caller,
        id: i64,
        req: PayExpenseRequest,
    ) -> FinanceResult<ExpenseView> {
        money(req.amount, "amount")?;
        let method = req
            .method
            .as_deref()
            .unwrap_or("BANK_TRANSFER")
            .trim()
            .to_ascii_uppercase();
        if !EXPENSE_METHODS.contains(&method.as_str()) {
            return Err(invalid("method must be BANK_TRANSFER or CASH"));
        }
        let mut e = self.find_expense(&caller.site_id, id).await?;
        if !matches!(e.status.as_str(), EXPENSE_APPROVED | EXPENSE_PARTIALLY_PAID) {
            return Err(conflict(format!(
                "Invoice {} is {}; only an approved invoice is paid",
                e.invoice_number, e.status
            )));
        }
        let open = self
            .store
            .read(|inner| expense_view(inner, &e, caller).open_amount)
            .await;
        if req.amount > open {
            return Err(conflict(format!(
                "Only ₺{:.2} is open on this invoice",
                open
            )));
        }
        let today = self
            .store
            .read(|inner| site_today(inner, &caller.site_id))
            .await;
        let paid_on = req.paid_on.unwrap_or(today);
        let booked_on = self
            .store
            .read(|inner| open_period_booking_date(inner, &caller.site_id, paid_on))
            .await;
        let payment = ExpensePayment {
            id: 0,
            site_id: caller.site_id.clone(),
            invoice_id: e.id,
            amount: req.amount,
            paid_on,
            method,
            reference: opt_text(&req.reference),
            recorded_by: caller.actor(),
            created_at: Utc::now(),
            booked_on: Some(booked_on),
        };
        self.store.insert(payment, col::expense_payments).await?;
        e.status = if req.amount == open {
            EXPENSE_PAID
        } else {
            EXPENSE_PARTIALLY_PAID
        }
        .to_string();
        let saved = self.store.update(e, col::expenses).await?;
        Ok(self
            .store
            .read(|inner| expense_view(inner, &saved, caller))
            .await)
    }

    // ----- journal ---------------------------------------------------------

    pub async fn create_journal_entry(
        &self,
        caller: &Caller,
        req: CreateJournalEntryRequest,
    ) -> FinanceResult<JournalEntryView> {
        let description = non_empty(&req.description, 3, "description")?;
        let kind = req
            .kind
            .as_deref()
            .unwrap_or("GENERAL")
            .trim()
            .to_ascii_uppercase();
        if !matches!(
            kind.as_str(),
            "GENERAL" | "OPENING" | "RESERVE_ALLOCATION" | "RESERVE_USE" | "BANK_FEE"
        ) {
            return Err(invalid(format!("Unknown journal entry kind '{}'", kind)));
        }
        let postings: Vec<Posting> = req
            .lines
            .iter()
            .map(|l| Posting {
                account: l.account_code.trim().to_string(),
                debit: l.debit,
                credit: l.credit,
            })
            .collect();
        de::validate_entry(&postings).map_err(|e| invalid(e.to_string()))?;
        let (today, opened) = self
            .store
            .read(|inner| {
                (
                    site_today(inner, &caller.site_id),
                    confirmed_opening(inner, &caller.site_id).is_some(),
                )
            })
            .await;
        // OB-13: a confirmed site corrects its opening balances, not the books by hand.
        if kind == "OPENING" && opened {
            return Err(conflict(
                "The opening balances of this site are already confirmed",
            ));
        }
        let entry = ManualJournalEntry {
            id: 0,
            site_id: caller.site_id.clone(),
            entry_date: req.entry_date.unwrap_or(today),
            kind,
            description,
            created_by: caller.actor(),
            created_at: Utc::now(),
        };
        let lines: Vec<ManualJournalLine> = postings
            .iter()
            .map(|p| ManualJournalLine {
                id: 0,
                entry_id: 0,
                account_code: p.account.clone(),
                debit: p.debit,
                credit: p.credit,
            })
            .collect();
        let (entry, lines) = self
            .store
            .insert_with_children(
                entry,
                col::journal_entries,
                lines,
                col::journal_lines,
                |l, id| l.entry_id = id,
            )
            .await?;
        Ok(JournalEntryView {
            id: format!("MANUAL:YEV-{}", entry.id),
            date: entry.entry_date,
            source: "MANUAL".to_string(),
            reference: format!("YEV-{}", entry.id),
            description: entry.description,
            unit_id: None,
            unit_label: None,
            lines: lines
                .iter()
                .map(|l| line_view(&l.account_code, l.debit, l.credit))
                .collect(),
        })
    }

    pub async fn journal(
        &self,
        site_id: &str,
        from: Option<NaiveDate>,
        to: Option<NaiveDate>,
    ) -> Vec<JournalEntryView> {
        self.store
            .read(|inner| {
                let units = EntryUnits::new(inner, site_id);
                // Late-fee rows of one liability share source, reference and
                // date, so the id also counts the repeats.
                let mut seen = std::collections::HashMap::<String, u32>::new();
                derive_entries(inner, site_id)
                    .into_iter()
                    .filter(|e| in_range(e.date, from, to))
                    .map(|e| JournalEntryView {
                        id: {
                            let key = format!("{}:{}:{}", e.source, e.reference, e.date);
                            let repeat = seen.entry(key.clone()).or_default();
                            *repeat += 1;
                            format!("{key}:{repeat}")
                        },
                        unit_id: units.of(&e).map(str::to_string),
                        unit_label: units.of(&e).map(|unit| label_of(inner, unit)),
                        date: e.date,
                        source: e.source.to_string(),
                        reference: e.reference,
                        description: e.description,
                        lines: e
                            .lines
                            .iter()
                            .map(|l| line_view(&l.account, l.debit, l.credit))
                            .collect(),
                    })
                    .collect()
            })
            .await
    }

    pub async fn trial_balance(
        &self,
        site_id: &str,
        from: Option<NaiveDate>,
        to: Option<NaiveDate>,
    ) -> TrialBalance {
        self.store
            .read(|inner| {
                let entries = derive_entries(inner, site_id);
                let lines: Vec<&Posting> = entries
                    .iter()
                    .filter(|e| in_range(e.date, from, to))
                    .flat_map(|e| e.lines.iter())
                    .collect();
                let rows: Vec<TrialBalanceRowView> = de::trial_balance(lines)
                    .into_iter()
                    .map(|r| TrialBalanceRowView {
                        account_code: r.account,
                        account_name: r.name.to_string(),
                        debit: r.debit,
                        credit: r.credit,
                        balance: r.balance,
                    })
                    .collect();
                let total_debit: Decimal = rows.iter().map(|r| r.debit).sum();
                let total_credit: Decimal = rows.iter().map(|r| r.credit).sum();
                TrialBalance {
                    site_id: site_id.to_string(),
                    from,
                    to,
                    balanced: total_debit == total_credit,
                    rows,
                    total_debit,
                    total_credit,
                }
            })
            .await
    }

    pub async fn budget_vs_actual(&self, site_id: &str, year: i32) -> BudgetVsActual {
        self.store
            .read(|inner| budget_vs_actual(inner, site_id, year))
            .await
    }

    pub async fn reserve_fund(&self, site_id: &str, year: i32) -> ReserveFundStatus {
        self.store
            .read(|inner| {
                let target: Decimal = budget_for_year(inner, site_id, year)
                    .map(|b| {
                        b.lines
                            .iter()
                            .filter(|l| l.category == "RESERVE")
                            .map(|l| l.annual_amount)
                            .sum()
                    })
                    .unwrap_or(Decimal::ZERO);
                let entries = derive_entries(inner, site_id);
                let lines: Vec<&Posting> = entries
                    .iter()
                    .flat_map(|e| e.lines.iter())
                    .filter(|l| l.account == de::RESERVE_FUND)
                    .collect();
                let allocated: Decimal = lines.iter().map(|l| l.credit).sum();
                let used: Decimal = lines.iter().map(|l| l.debit).sum();
                ReserveFundStatus {
                    site_id: site_id.to_string(),
                    fiscal_year: year,
                    target,
                    allocated,
                    used,
                    balance: allocated - used,
                    target_reached_percent: pct(allocated - used, target),
                }
            })
            .await
    }

    /// Ledger figures YC4 ties out, as of `day`.
    pub(crate) async fn tie_out_balances(&self, site_id: &str, day: NaiveDate) -> TieOutBalances {
        self.store
            .read(|inner| {
                let entries = derive_entries(inner, site_id);
                let register: Vec<Entry> = entries
                    .iter()
                    .filter(|entry| {
                        matches!(
                            entry.source,
                            "RESERVE_ALLOCATION" | "RESERVE_USE" | "OPENING" | "OPENING_CORRECTION"
                        )
                    })
                    .cloned()
                    .collect();
                let disbursement_postings = entries
                    .iter()
                    .filter(|entry| entry.source == "CAPITAL_DISBURSEMENT")
                    .map(|entry| {
                        let amount = entry
                            .lines
                            .iter()
                            .filter(|line| line.account == de::CAPITAL_EXPENDITURE)
                            .map(|line| line.debit - line.credit)
                            .sum();
                        (entry.reference.clone(), amount)
                    })
                    .collect();
                TieOutBalances {
                    disbursement_postings,
                    // Credit-normal account: a positive figure is money in the fund.
                    reserve_ledger: balance(&entries, de::RESERVE_FUND, Some(day)),
                    reserve_register: balance(&register, de::RESERVE_FUND, Some(day)),
                    capital_expenditure: balance(&entries, de::CAPITAL_EXPENDITURE, None),
                }
            })
            .await
    }

    /// The ledger's bank balance for the whole site on `day` (all accounts together).
    pub async fn bank_ledger_balance(&self, site_id: &str, day: NaiveDate) -> Decimal {
        self.store
            .read(|inner| balance(&derive_entries(inner, site_id), de::BANK, Some(day)))
            .await
    }

    /// The manager's yearly account (hesap verme, KMK 35) to the assembly.
    pub async fn account_report(&self, site_id: &str, year: i32) -> FinanceResult<AccountReport> {
        let start = NaiveDate::from_ymd_opt(year, 1, 1).ok_or_else(|| invalid("Invalid year"))?;
        let end = NaiveDate::from_ymd_opt(year, 12, 31).ok_or_else(|| invalid("Invalid year"))?;
        Ok(self
            .store
            .read(|inner| {
                let entries = derive_entries(inner, site_id);
                // OB-16: a site with opening balances reports its fiscal year.
                let opening = confirmed_opening(inner, site_id);
                let (start, end) = opening
                    .and_then(|_| fiscal_dates(inner, site_id, year))
                    .unwrap_or((start, end));
                let brought_in: Decimal = opening.map_or(Decimal::ZERO, |_| {
                    entries
                        .iter()
                        .filter(|e| matches!(e.source, "OPENING" | "OPENING_CORRECTION"))
                        .filter(|e| in_range(e.date, Some(start), Some(end)))
                        .flat_map(|e| e.lines.iter())
                        .filter(|l| l.account == de::CASH || l.account == de::BANK)
                        .map(|l| l.debit - l.credit)
                        .sum()
                });
                let before = start.pred_opt();
                let cash = |to: Option<NaiveDate>| {
                    balance(&entries, de::CASH, to) + balance(&entries, de::BANK, to)
                };
                let bva = budget_vs_actual(inner, site_id, year);
                let tb_lines: Vec<&Posting> = entries.iter().flat_map(|e| e.lines.iter()).collect();
                let all = de::trial_balance(tb_lines);
                let collected: Decimal = entries
                    .iter()
                    .filter(|e| in_range(e.date, Some(start), Some(end)))
                    .filter(|e| matches!(e.source, "RECEIPT" | "REVERSAL"))
                    .flat_map(|e| e.lines.iter())
                    .filter(|l| l.account == de::CASH || l.account == de::BANK)
                    .map(|l| l.debit - l.credit)
                    .sum();
                AccountReport {
                    site_id: site_id.to_string(),
                    site_name: site_name(inner, site_id),
                    fiscal_year: year,
                    period_start: start,
                    period_end: end,
                    opening_cash: before.map(|b| cash(Some(b))).unwrap_or(Decimal::ZERO)
                        + brought_in,
                    closing_cash: cash(Some(end)),
                    dues_accrued: movement(&entries, de::OPERATING_DUES_REVENUE, start, end, true)
                        + movement(&entries, de::CAPITAL_DUES_REVENUE, start, end, true),
                    penalties_accrued: movement(&entries, de::PENALTY_REVENUE, start, end, true),
                    collected,
                    total_expenses: bva.total_actual,
                    expenses_by_category: bva.rows,
                    expenses_paid: movement(&entries, de::VENDORS_PAYABLE, start, end, false),
                    receivables_outstanding: balance(&entries, de::DUES_RECEIVABLE, Some(end)),
                    payables_outstanding: balance(&entries, de::VENDORS_PAYABLE, Some(end)),
                    advances_held: balance(&entries, de::ADVANCES_RECEIVED, Some(end)),
                    reserve_balance: balance(&entries, de::RESERVE_FUND, Some(end)),
                    waivers_and_write_offs: movement(
                        &entries,
                        de::PENALTY_WAIVED,
                        start,
                        end,
                        false,
                    ) + movement(
                        &entries,
                        de::WRITE_OFF_EXPENSE,
                        start,
                        end,
                        false,
                    ),
                    trial_balance_balanced: all.iter().map(|r| r.debit).sum::<Decimal>()
                        == all.iter().map(|r| r.credit).sum::<Decimal>(),
                    generated_at: Utc::now(),
                }
            })
            .await)
    }

    pub fn account_report_document(report: &AccountReport) -> TextDocument {
        TextDocument {
            issuer: report.site_name.clone(),
            issuer_lines: vec![format!(
                "{} – {} dönemi",
                report.period_start.format("%d.%m.%Y"),
                report.period_end.format("%d.%m.%Y")
            )],
            title: format!("{} YILI HESAP RAPORU (KMK 35)", report.fiscal_year),
            sections: vec![
                DocSection {
                    heading: Some("Kasa ve banka".into()),
                    rows: vec![
                        ("Dönem başı".into(), try_amount(report.opening_cash)),
                        ("Tahsilat".into(), try_amount(report.collected)),
                        ("Gider ödemeleri".into(), try_amount(report.expenses_paid)),
                        ("Dönem sonu".into(), try_amount(report.closing_cash)),
                    ],
                    ..DocSection::default()
                },
                DocSection {
                    heading: Some("Gelirler".into()),
                    rows: vec![
                        ("Tahakkuk eden aidat ve katılım".into(), try_amount(report.dues_accrued)),
                        ("Yasal gecikme tazminatı (KMK m.20)".into(), try_amount(report.penalties_accrued)),
                        ("Vazgeçilen / silinen".into(), try_amount(report.waivers_and_write_offs)),
                    ],
                    ..DocSection::default()
                },
                DocSection {
                    heading: Some("Giderler: bütçe ve gerçekleşen".into()),
                    table: Some(DocTable {
                        headers: vec!["Kalem".into(), "Bütçe".into(), "Gerçekleşen".into(), "Fark".into()],
                        rows: report
                            .expenses_by_category
                            .iter()
                            .map(|r| vec![r.category.clone(), try_amount(r.budgeted), try_amount(r.actual), try_amount(r.variance)])
                            .collect(),
                    }),
                    rows: vec![("Toplam gider".into(), try_amount(report.total_expenses))],
                    ..DocSection::default()
                },
                DocSection {
                    heading: Some("Dönem sonu bakiyeleri".into()),
                    rows: vec![
                        ("Sakinlerden alacaklar".into(), try_amount(report.receivables_outstanding)),
                        ("Satıcılara borçlar".into(), try_amount(report.payables_outstanding)),
                        ("Alınan avanslar".into(), try_amount(report.advances_held)),
                        ("Yedek akçe".into(), try_amount(report.reserve_balance)),
                        (
                            "Mizan".into(),
                            if report.trial_balance_balanced { "Denk".into() } else { "DENK DEĞİL".into() },
                        ),
                    ],
                    ..DocSection::default()
                },
            ],
            footer: "Bu rapor yöneticinin kat malikleri kuruluna hesap verme yükümlülüğü (KMK 35) için SitePulse defterlerinden üretilmiştir; denetçi incelemesine sunulur.".into(),
        }
    }
}

/// The stored fiscal year of `year`, or the one the site's start month gives.
fn fiscal_dates(inner: &AppStateInner, site_id: &str, year: i32) -> Option<(NaiveDate, NaiveDate)> {
    if let Some(record) = inner
        .fiscal_years
        .iter()
        .find(|r| crate::auth::same_id(&r.site_id, site_id) && r.year == year)
    {
        return Some((record.start_date, record.end_date));
    }
    let site = inner
        .sites
        .iter()
        .find(|site| crate::auth::same_id(&site.id, site_id))?;
    let year = sitepulse_domain::domain::FiscalYear::new(year, site.fiscal_year_start_month)?;
    Some((year.start, year.end))
}

fn line_view(account: &str, debit: Decimal, credit: Decimal) -> JournalLineView {
    JournalLineView {
        account_code: account.to_string(),
        account_name: de::account(account)
            .map(|a| a.name)
            .unwrap_or("?")
            .to_string(),
        debit,
        credit,
    }
}
