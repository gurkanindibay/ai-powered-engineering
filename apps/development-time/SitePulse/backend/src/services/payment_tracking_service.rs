use chrono::{DateTime, NaiveDate, Utc};
use rust_decimal::Decimal;

use crate::models::{
    AllocationBreakdownItem, AuthProvider, DebtAgingReport, DebtStatus, DebtorType, DuesLiability,
    ExpenseType, InterLedgerTransferRequest, InterLedgerTransferResponse, OccupancyHistoryItem,
    PaymentChannel, PaymentEntry, PaymentMatchStatus, PaymentReceipt, PaymentStreamFilter,
    PaymentStreamResponse, RecordManualPaymentRequest, ReversePaymentRequest,
    ReversePaymentResponse, Role, SettlementStatus, TransferOwnershipRequest,
    TransferOwnershipResponse, User, LEDGER_KIND_COLLECTION, LEDGER_KIND_REVERSAL,
};
use crate::services::dues_ledger;
use crate::services::dues_store::DuesStore;
use crate::state::AppState;

pub use crate::services::dues_store::LedgerReadError;

/// Typed service errors for payment ingestion, transfers, receipts, and ownership transfer.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum PaymentError {
    #[error("{0}")]
    Invalid(String),
    #[error("{0}")]
    NotFound(String),
    #[error("{0}")]
    Conflict(String),
    #[error("{0}")]
    Forbidden(String),
    #[error("{0}")]
    StepUp(String),
    #[error("{0}")]
    Unavailable(String),
}

pub type PaymentResult<T> = Result<T, PaymentError>;

pub struct PaymentTrackingService {
    pub state: AppState,
}

impl PaymentTrackingService {
    pub fn new(state: AppState) -> Self {
        Self { state }
    }

    /// Generates canonical SHA-256 verification hash for tamper-proof digital receipts
    pub fn compute_verification_hash(
        receipt_number: &str,
        unit_id: &str,
        total_amount: Decimal,
        issued_at: &DateTime<Utc>,
    ) -> String {
        // Persisted contract: see `crate::domain::fingerprint::receipt_canonical_v1`.
        crate::domain::fingerprint::receipt_hash_v1(&crate::domain::fingerprint::ReceiptFields {
            receipt_number,
            unit_id,
            total_amount,
            issued_at,
        })
    }

    /// SPEC-009 R15: the v2 hash of an issued receipt, which also covers the payer
    /// and the allocation lines. New receipts carry it; v1 receipts keep theirs.
    pub fn compute_verification_hash_v2(receipt: &PaymentReceipt) -> String {
        use crate::domain::fingerprint::{
            receipt_hash_v2, AllocationLine, ReceiptFields, ReceiptFieldsV2,
        };
        let lines: Vec<AllocationLine<'_>> = receipt
            .allocation_breakdown
            .iter()
            .map(|b| AllocationLine {
                due_id: b.due_id.as_deref().unwrap_or(&b.period),
                principal: b.principal_paid,
                penalty: b.penalty_paid,
            })
            .collect();
        receipt_hash_v2(&ReceiptFieldsV2 {
            base: ReceiptFields {
                receipt_number: &receipt.receipt_number,
                unit_id: &receipt.unit_id,
                total_amount: receipt.total_amount,
                issued_at: &receipt.issued_at,
            },
            payer_name: &receipt.payer_name,
            payer_role: receipt.payer_role.as_str(),
            allocations: &lines,
        })
    }

    /// Detects possible capital intent so an automatic bank webhook can request manager review.
    pub fn is_capital_expenditure_intent(desc: &str) -> bool {
        let upper = desc.to_uppercase();
        upper.contains("DEMİRBAŞ")
            || upper.contains("DEMIRBAS")
            || upper.contains("ASANSÖR")
            || upper.contains("ASANSOR")
            || upper.contains("ÇATI")
            || upper.contains("CATI")
            || upper.contains("YALITIM")
            || upper.contains("KAZAN")
            || upper.contains("MANTOLAMA")
            || upper.contains("ISI PAY")
    }

    /// Next sequential receipt number for a given site (e.g., #TAH-2026-000001)
    pub async fn next_receipt_number(&self, site_id: &str) -> (String, i64) {
        let year = Utc::now().format("%Y").to_string();
        if let Some(ref pool) = self.state.pool {
            if let Ok(next_seq) = crate::db::get_next_receipt_sequence(pool, site_id).await {
                let receipt_no = format!("TAH-{}-{:06}", year, next_seq);
                return (receipt_no, next_seq);
            }
        }
        let inner = self.state.inner.read().await;
        let max_seq = inner
            .payment_receipts
            .iter()
            .filter(|r| r.site_id == site_id && r.receipt_type == LEDGER_KIND_COLLECTION)
            .map(|r| r.sequence_number)
            .max()
            .unwrap_or(0);
        let next_seq = max_seq + 1;
        let receipt_no = format!("TAH-{}-{:06}", year, next_seq);
        (receipt_no, next_seq)
    }
}

/// The late-fee day rows of a liability after a re-evaluation: those dated after
/// the payment are replaced (#187), so the stored figure, the day rows and the
/// ledger agree.
/// Inputs shared by the persisted and in-memory payment paths.
struct ReceiptContext {
    site_id: String,
    unit_id: String,
    payer_name: String,
    payer_role: DebtorType,
    payer_person_id: Option<i64>,
    on_behalf_of_person_id: Option<i64>,
    payment_channel: PaymentChannel,
    amount: Decimal,
    issued_at: DateTime<Utc>,
    value_date: Option<chrono::NaiveDate>,
    on_behalf_of_owner: bool,
    owner_name: Option<String>,
    on_behalf_of_tenant: bool,
    tenant_name: Option<String>,
    channel_reference: Option<String>,
    description: Option<String>,
    external_reference: Option<String>,
    /// The debtor whose advance receives the surplus (or is debited by a virman).
    advance_debtor: String,
    /// Display label of the unit ("A Blok D:14").
    unit_label: String,
    /// Names of the people who have occupied the unit, by person id, to name the
    /// debtor of the settled liabilities.
    unit_people: std::collections::HashMap<i64, String>,
}

const VIRMAN_NOTE: &str = "Avans bakiyesinden demirbaş/ortak gider borcuna virman işlemi.";

/// Opening debts by liability id: the entered late fee and the opening date.
type OpeningFees = std::collections::HashMap<String, (Decimal, NaiveDate)>;

fn opening_fees(inner: &crate::state::AppStateInner, site_id: &str) -> OpeningFees {
    crate::services::opening_balance_service::confirmed_opening(inner, site_id)
        .into_iter()
        .flat_map(|o| {
            o.lines
                .iter()
                .filter_map(|line| Some((line.due_id.clone()?, (line.late_fee, o.opening_date))))
        })
        .collect()
}

/// The liability as the day rows see it: an opening debt accrues from the opening date.
fn accrual_basis(due: &DuesLiability, openings: &OpeningFees) -> DuesLiability {
    let mut basis = due.clone();
    if let Some((_, start)) = openings.get(&due.id) {
        basis.effective_due_date = Some(*start);
    }
    basis
}

fn fee_through(
    calc: &crate::services::DuesCalculationService,
    due: &DuesLiability,
    opening: Option<(Decimal, NaiveDate)>,
    through: NaiveDate,
    payments: &[(NaiveDate, Decimal)],
) -> Decimal {
    let (kept, start) = opening.unwrap_or((Decimal::ZERO, due.fee_due_date()));
    kept + calc.penalty_through_with_grace(
        due.principal_amount,
        start,
        through,
        payments,
        due.grace_days,
    )
}

/// Key of `AppStateInner.payment_idempotency`: the site id in its numeric form
/// (in-memory `site-1` and PostgreSQL `1` are the same site) and the key.
/// A liability whose late fee is re-evaluated because a payment carries a value
/// date earlier than `penalty_accrued_through` (#187).
struct PenaltyRewind {
    index: usize,
    original: DuesLiability,
    history: Vec<(NaiveDate, Decimal)>,
}

/// Outcome of a re-evaluation: the penalty the liability no longer owes and the
/// penalty already paid beyond the recalculated amount.
#[derive(Clone)]
struct PenaltyReevaluation {
    /// Liability after the re-evaluation (final penalty and paid amounts).
    due: DuesLiability,
    /// Liability as stored before the payment was applied.
    original: DuesLiability,
    reversed: Decimal,
    refund: Decimal,
    /// Principal payments of the liability including the backdated one.
    payments: Vec<(NaiveDate, Decimal)>,
}

struct AccrualRewrite {
    due_id: String,
    after: NaiveDate,
    rows: Vec<crate::models::LateFeeAccrual>,
}

/// Moves every liability with a late fee accrued past `payment_date` back to the
/// payment date, as if the payment had been entered on time. Liabilities whose
/// payment history does not add up to `paid_principal` are left alone.
fn rewind_penalties(
    calc: &crate::services::DuesCalculationService,
    dues: &mut [DuesLiability],
    histories: &std::collections::HashMap<String, Vec<(NaiveDate, Decimal)>>,
    payment_date: NaiveDate,
    openings: &OpeningFees,
) -> Vec<PenaltyRewind> {
    let mut rewinds = Vec::new();
    for (index, d) in dues.iter_mut().enumerate() {
        if !d.penalty_accrued_through.is_some_and(|t| t > payment_date) {
            continue;
        }
        let Some(history) = histories.get(&d.id) else {
            continue;
        };
        if history.iter().map(|h| h.1).sum::<Decimal>() != d.paid_principal {
            continue;
        }
        let terms = openings.get(&d.id).copied();
        // Nothing was accrued here before the opening date (SPEC-010 OB-9).
        if terms.is_some_and(|(_, start)| payment_date < start) {
            continue;
        }
        let original = d.clone();
        d.delay_penalty =
            fee_through(calc, d, terms, payment_date, history).min(original.delay_penalty);
        d.penalty_accrued_through = Some(payment_date);
        rewinds.push(PenaltyRewind {
            index,
            original,
            history: history.clone(),
        });
    }
    rewinds
}

/// After allocation: recalculates the late fee of each rewound liability the
/// payment settled, from its due date to the original `penalty_accrued_through`,
/// with the payment's principal counted from its date. Untouched liabilities
/// return to their stored state. The fee is never raised.
fn finish_penalty_reevaluation(
    calc: &crate::services::DuesCalculationService,
    dues: &mut [DuesLiability],
    rewinds: Vec<PenaltyRewind>,
    lines: &[dues_ledger::AllocationLine],
    payment_date: NaiveDate,
    openings: &OpeningFees,
) -> Vec<PenaltyReevaluation> {
    let mut out = Vec::new();
    for rw in rewinds {
        let Some(line) = lines.iter().find(|l| l.due_index == rw.index) else {
            dues[rw.index] = rw.original;
            continue;
        };
        let accrued_through = rw.original.penalty_accrued_through.unwrap_or(payment_date);
        let mut history = rw.history;
        if line.settlement.principal > Decimal::ZERO {
            history.push((payment_date, line.settlement.principal));
        }
        let recalculated = fee_through(
            calc,
            &rw.original,
            openings.get(&rw.original.id).copied(),
            accrued_through,
            &history,
        )
        .min(rw.original.delay_penalty);
        let d = &mut dues[rw.index];
        let refund = (d.paid_penalty - recalculated).max(Decimal::ZERO);
        d.paid_penalty -= refund;
        d.delay_penalty = recalculated;
        d.penalty_accrued_through = Some(accrued_through);
        *d = calc.calculate_delay_penalty(d.clone(), accrued_through);
        let reversed = rw.original.delay_penalty - recalculated;
        if reversed > Decimal::ZERO || refund > Decimal::ZERO {
            out.push(PenaltyReevaluation {
                due: d.clone(),
                original: rw.original,
                reversed,
                refund,
                payments: history,
            });
        }
    }
    out
}

/// The audited, system-approved adjustment that reverses re-evaluated late fee.
fn penalty_reevaluation_adjustment(
    site_id: &str,
    re: &PenaltyReevaluation,
    receipt_number: &str,
    booked_on: NaiveDate,
    now: DateTime<Utc>,
) -> crate::models::LedgerAdjustment {
    crate::models::LedgerAdjustment {
        id: 0,
        site_id: site_id.to_string(),
        unit_id: re.due.unit_id.clone(),
        due_id: re.due.id.clone(),
        kind: crate::models::ADJUSTMENT_PENALTY_REEVALUATION.to_string(),
        amount: re.reversed,
        reason: format!(
            "Late fee of {} re-evaluated for payment {} and booked on {}: ₺{:.2} charged, ₺{:.2} owed",
            re.due.period,
            receipt_number,
            booked_on,
            re.original.delay_penalty,
            re.due.delay_penalty
        ),
        source: crate::models::ADJUSTMENT_SOURCE_PAYMENT_DATE.to_string(),
        requested_by: "system:backdated-payment".to_string(),
        requested_at: now,
        status: crate::models::REQUEST_APPROVED.to_string(),
        decided_by: Some("system:late-fee-reevaluation".to_string()),
        decided_at: Some(now),
        decision_note: Some(format!("Triggered by receipt {}", receipt_number)),
        principal_before: Some(re.original.principal_amount),
        penalty_before: Some(re.original.delay_penalty),
        booked_on: Some(booked_on),
        self_approved: false,
    }
}

/// Principal payments per liability from the in-memory ledger (reversed
/// payments and reversal receipts excluded).
pub(crate) fn memory_principal_histories(
    inner: &crate::state::AppStateInner,
    due_ids: &[String],
) -> std::collections::HashMap<String, Vec<(NaiveDate, Decimal)>> {
    let reversed: std::collections::HashSet<i64> = inner
        .payment_receipts
        .iter()
        .filter_map(|r| r.reverses_receipt_id)
        .collect();
    let mut out: std::collections::HashMap<String, Vec<(NaiveDate, Decimal)>> =
        due_ids.iter().map(|id| (id.clone(), Vec::new())).collect();
    for r in inner
        .payment_receipts
        .iter()
        .filter(|r| r.receipt_type == LEDGER_KIND_COLLECTION && !reversed.contains(&r.id))
    {
        for item in &r.allocation_breakdown {
            if let Some(history) = item.due_id.as_ref().and_then(|id| out.get_mut(id)) {
                if item.principal_paid > Decimal::ZERO {
                    history.push((
                        crate::services::finance_common::local_date(inner, &r.site_id, r.issued_at),
                        item.principal_paid,
                    ));
                }
            }
        }
    }
    out
}

fn idempotency_slot(site_id: &str, key: &str) -> (String, String) {
    let site = crate::db::parse_id_to_i64(site_id)
        .map(|n| n.to_string())
        .unwrap_or_else(|| site_id.to_string());
    (site, key.to_string())
}

/// Next in-memory receipt sequence of a site within one series.
fn next_memory_sequence(
    inner: &crate::state::AppStateInner,
    site_id: &str,
    receipt_type: &str,
) -> i64 {
    inner
        .payment_receipts
        .iter()
        .filter(|r| crate::auth::same_id(&r.site_id, site_id) && r.receipt_type == receipt_type)
        .map(|r| r.sequence_number)
        .max()
        .unwrap_or(0)
        + 1
}

/// `OWNER` / `TENANT` from an optional request field (default OWNER).
fn normalize_debtor(raw: Option<&str>, field: &str) -> PaymentResult<&'static str> {
    match raw.map(|r| r.trim().to_uppercase()) {
        None => Ok(dues_ledger::DEBTOR_OWNER),
        Some(r) if r.is_empty() || r == dues_ledger::DEBTOR_OWNER => Ok(dues_ledger::DEBTOR_OWNER),
        Some(r) if r == dues_ledger::DEBTOR_TENANT => Ok(dues_ledger::DEBTOR_TENANT),
        Some(r) => Err(PaymentError::Invalid(format!(
            "{} must be OWNER or TENANT, got '{}'",
            field, r
        ))),
    }
}

/// Issuer legal details snapshotted on a receipt (O-5). With PostgreSQL the
/// insert takes them from `sites` in the same statement.
struct Issuer {
    name: Option<String>,
    address: Option<String>,
    tax_id: Option<String>,
    tax_office: Option<String>,
}

impl Issuer {
    fn of(inner: &crate::state::AppStateInner, site_id: &str) -> Self {
        let site = inner
            .sites
            .iter()
            .find(|s| crate::auth::same_id(&s.id, site_id));
        Issuer {
            name: site.map(|s| s.name.clone()),
            address: site.map(|s| s.address.clone()).filter(|a| !a.is_empty()),
            tax_id: site.and_then(|s| s.tax_id.clone()),
            tax_office: site.and_then(|s| s.tax_office.clone()),
        }
    }

    fn apply(&self, receipt: &mut PaymentReceipt) {
        receipt.issuer_name = self.name.clone();
        receipt.issuer_address = self.address.clone();
        receipt.issuer_tax_id = self.tax_id.clone();
        receipt.issuer_tax_office = self.tax_office.clone();
    }
}

/// The debtor whose advance a receipt credited.
fn advance_debtor_of(receipt: &PaymentReceipt) -> String {
    receipt
        .advance_debtor_type
        .clone()
        .unwrap_or_else(|| receipt.payer_role.to_string())
}

fn check_reversible(
    original: &PaymentReceipt,
    settlement_status: SettlementStatus,
) -> PaymentResult<()> {
    if settlement_status != SettlementStatus::Settled {
        return Err(PaymentError::Conflict(format!(
            "{} is {} and cannot be reversed",
            original.receipt_number, settlement_status
        )));
    }
    Ok(())
}

/// A virman receipt: its amount was taken from the payer's advance, not paid in.
fn is_virman(receipt: &PaymentReceipt) -> bool {
    receipt.payment_channel == PaymentChannel::InterLedger
}

/// The `IAD-YYYY-NNNNNN` reversal receipt: the original's amounts and lines, in
/// the reversal series, linked by `reverses_receipt_id`.
fn build_reversal_receipt(
    original: &PaymentReceipt,
    sequence_number: i64,
    reason: &str,
    issued_at: DateTime<Utc>,
) -> PaymentReceipt {
    let receipt_number = format!("IAD-{}-{:06}", issued_at.format("%Y"), sequence_number);
    PaymentReceipt {
        id: 0,
        site_id: original.site_id.clone(),
        unit_id: original.unit_id.clone(),
        unit_label: original.unit_label.clone(),
        payer_person_id: original.payer_person_id,
        on_behalf_of_person_id: original.on_behalf_of_person_id,
        verification_hash: PaymentTrackingService::compute_verification_hash(
            &receipt_number,
            &original.unit_id,
            original.total_amount,
            &issued_at,
        ),
        receipt_number,
        sequence_number,
        payer_name: original.payer_name.clone(),
        payer_role: original.payer_role,
        on_behalf_of_name: original.on_behalf_of_name.clone(),
        on_behalf_of_role: original.on_behalf_of_role,
        total_amount: original.total_amount,
        payment_channel: original.payment_channel,
        channel_reference: Some(original.receipt_number.clone()),
        allocated_principal: original.allocated_principal,
        allocated_penalty: original.allocated_penalty,
        allocated_advance: original.allocated_advance,
        allocation_breakdown: original.allocation_breakdown.clone(),
        is_rent_offset_eligible: false,
        legal_statutory_note: Some(if is_virman(original) {
            format!("{} numaralı virman makbuzunun iptali; tutar avans bakiyesine geri alındı. Gerekçe: {}", original.receipt_number, reason)
        } else {
            format!(
                "{} numaralı tahsilat makbuzunun iptali / iadesi. Gerekçe: {}",
                original.receipt_number, reason
            )
        }),
        issued_at,
        value_date: None,
        receipt_type: LEDGER_KIND_REVERSAL.to_string(),
        reverses_receipt_id: Some(original.id),
        advance_debtor_type: original.advance_debtor_type.clone().or_else(|| {
            (original.allocated_advance > Decimal::ZERO).then(|| original.payer_role.to_string())
        }),
        issuer_name: None,
        issuer_address: None,
        issuer_tax_id: None,
        issuer_tax_office: None,
    }
}

/// The contra entry of a reversal: same amount and unit, REVERSED, linked.
fn build_contra_entry(
    original: &PaymentReceipt,
    reversal: &PaymentReceipt,
    original_entry_id: i64,
    reason: &str,
    actor: &str,
) -> PaymentEntry {
    PaymentEntry {
        id: 0,
        site_id: original.site_id.clone(),
        unit_id: original.unit_id.clone(),
        unit_label: None,
        payer_name: original.payer_name.clone(),
        payer_role: original.payer_role,
        receipt_id: Some(reversal.id),
        receipt_number: Some(reversal.receipt_number.clone()),
        settled_periods: Vec::new(),
        amount: original.total_amount,
        payment_channel: original.payment_channel,
        settlement_status: SettlementStatus::Reversed,
        description: Some(format!("{} iptali: {}", original.receipt_number, reason)),
        external_reference: None,
        payment_date: reversal.issued_at,
        value_date: None,
        created_at: Utc::now(),
        entry_type: LEDGER_KIND_REVERSAL.to_string(),
        reverses_entry_id: Some(original_entry_id),
        reversal_reason: Some(reason.to_string()),
        recorded_by: Some(actor.to_string()),
    }
}

fn reversal_response(
    reversal: PaymentReceipt,
    original: &PaymentReceipt,
) -> ReversePaymentResponse {
    ReversePaymentResponse {
        refunded_advance: reversal.allocated_advance,
        reopened_due_ids: reversal
            .allocation_breakdown
            .iter()
            .filter_map(|b| b.due_id.clone())
            .collect(),
        reversed_receipt_number: original.receipt_number.clone(),
        restored_advance: if is_virman(original) {
            original.total_amount
        } else {
            Decimal::ZERO
        },
        reversal_receipt: reversal,
    }
}

/// SPEC-009 R3: the tenant pays the owner's items as the owner's joint debtor
/// (KMK 22, capped at the rent) and deducts it from the rent (TBK 314). Verify
/// the wording with counsel before it is printed in production.
const RENT_OFFSET_NOTE: &str = "634 sayılı KMK Madde 22 uyarınca kiracı, kat malikinin ortak gider ve avans borcundan kira bedeli ile sınırlı olarak malikle birlikte sorumludur; ana gayrimenkulün demirbaş/yatırım giderleri kat malikine aittir (KMK Madde 20). Kiracının kat maliki adına ödediği bu tutar kira bedelinden mahsup edilebilir (TBK md. 314; verify).";

fn build_receipt(
    ctx: &ReceiptContext,
    dues: &[DuesLiability],
    lines: &[dues_ledger::AllocationLine],
    surplus: Decimal,
    sequence_number: i64,
) -> PaymentReceipt {
    let receipt_number = format!("TAH-{}-{:06}", ctx.issued_at.format("%Y"), sequence_number);
    let allocation_breakdown: Vec<AllocationBreakdownItem> = lines
        .iter()
        .map(|l| {
            let d = &dues[l.due_index];
            AllocationBreakdownItem {
                due_id: Some(d.id.clone()),
                period: d.period.clone(),
                // Taken from the liability itself, never guessed from the description.
                expense_type: d.expense_type,
                principal_paid: l.settlement.principal,
                penalty_paid: l.settlement.penalty,
            }
        })
        .collect();
    let allocated_principal: Decimal = lines.iter().map(|l| l.settlement.principal).sum();
    let allocated_penalty: Decimal = lines.iter().map(|l| l.settlement.penalty).sum();
    let paid_capital = allocation_breakdown
        .iter()
        .any(|b| b.expense_type == ExpenseType::CapitalDues);
    let is_rent_offset_eligible = ctx.on_behalf_of_owner && paid_capital;
    let pays_jointly_liable_tenant = ctx.on_behalf_of_tenant && !lines.is_empty();
    let third_party_debtor = (!lines.is_empty() && !is_rent_offset_eligible)
        .then(|| {
            third_party_debtor(
                &ctx.payer_name,
                ctx.payer_role,
                ctx.owner_name.as_deref(),
                ctx.tenant_name.as_deref(),
            )
        })
        .flatten()
        .filter(|_| !pays_jointly_liable_tenant);
    let unrelated_debtor = (!lines.is_empty()
        && !is_rent_offset_eligible
        && !pays_jointly_liable_tenant
        && third_party_debtor.is_none())
    .then(|| unrelated_payer_debtor(ctx, dues, lines))
    .flatten();
    let mut receipt = PaymentReceipt {
        id: 0,
        site_id: ctx.site_id.clone(),
        unit_id: ctx.unit_id.clone(),
        unit_label: Some(ctx.unit_label.clone()),
        payer_person_id: ctx.payer_person_id,
        on_behalf_of_person_id: if pays_jointly_liable_tenant || is_rent_offset_eligible {
            ctx.on_behalf_of_person_id
        } else {
            None
        },
        verification_hash: String::new(),
        receipt_number,
        sequence_number,
        payer_name: ctx.payer_name.clone(),
        payer_role: ctx.payer_role,
        on_behalf_of_name: if pays_jointly_liable_tenant {
            ctx.tenant_name.clone()
        } else if is_rent_offset_eligible {
            ctx.owner_name.clone()
        } else {
            third_party_debtor.map(str::to_string).or(unrelated_debtor)
        },
        on_behalf_of_role: if pays_jointly_liable_tenant {
            Some(DebtorType::Tenant)
        } else if is_rent_offset_eligible {
            Some(DebtorType::Owner)
        } else {
            third_party_debtor.map(|_| ctx.payer_role)
        },
        total_amount: ctx.amount,
        payment_channel: ctx.payment_channel,
        channel_reference: ctx.channel_reference.clone(),
        allocated_principal,
        allocated_penalty,
        allocated_advance: surplus,
        allocation_breakdown,
        is_rent_offset_eligible,
        legal_statutory_note: if is_rent_offset_eligible {
            Some(RENT_OFFSET_NOTE.to_string())
        } else {
            None
        },
        issued_at: ctx.issued_at,
        value_date: ctx.value_date,
        receipt_type: LEDGER_KIND_COLLECTION.to_string(),
        reverses_receipt_id: None,
        advance_debtor_type: (surplus > Decimal::ZERO).then(|| ctx.advance_debtor.clone()),
        issuer_name: None,
        issuer_address: None,
        issuer_tax_id: None,
        issuer_tax_office: None,
    };
    // SPEC-009 R15: new collection receipts carry the v2 hash (payer + allocation).
    receipt.verification_hash = PaymentTrackingService::compute_verification_hash_v2(&receipt);
    receipt
}

fn build_entry(ctx: &ReceiptContext, receipt: &PaymentReceipt) -> PaymentEntry {
    PaymentEntry {
        id: 0,
        site_id: ctx.site_id.clone(),
        unit_id: ctx.unit_id.clone(),
        unit_label: Some(ctx.unit_label.clone()),
        payer_name: ctx.payer_name.clone(),
        payer_role: ctx.payer_role,
        receipt_id: if receipt.id > 0 {
            Some(receipt.id)
        } else {
            None
        },
        receipt_number: Some(receipt.receipt_number.clone()),
        settled_periods: Vec::new(),
        amount: ctx.amount,
        payment_channel: ctx.payment_channel,
        settlement_status: SettlementStatus::Settled,
        description: ctx.description.clone(),
        external_reference: ctx.external_reference.clone(),
        payment_date: ctx.issued_at,
        value_date: ctx.value_date,
        created_at: Utc::now(),
        entry_type: LEDGER_KIND_COLLECTION.to_string(),
        reverses_entry_id: None,
        reversal_reason: None,
        recorded_by: None,
    }
}

/// Canonical `payment_channel` (the V14 vocabulary) for a client-supplied value.
pub fn normalize_payment_channel(raw: &str) -> PaymentResult<String> {
    const KNOWN: [&str; 7] = [
        "VIRTUAL_IBAN",
        "BANK_STATEMENT",
        "BANK_TRANSFER",
        "CREDIT_CARD",
        "MANUAL_CASH",
        "INTER_LEDGER",
        "ONLINE_PAYMENT",
    ];
    let folded = dues_ledger::fold_turkish(raw.trim()).to_uppercase();
    if let Some(k) = KNOWN.iter().find(|k| **k == folded) {
        return Ok(k.to_string());
    }
    let channel = if folded == "CASH" || folded.contains("NAKIT") || folded.contains("CASH") {
        "MANUAL_CASH"
    } else if folded.contains("CARD") || folded.contains("KART") || folded.contains("POS") {
        "CREDIT_CARD"
    } else if folded.contains("IBAN") {
        "VIRTUAL_IBAN"
    } else if folded.contains("FAST")
        || folded.contains("EFT")
        || folded.contains("HAVALE")
        || folded.contains("TRANSFER")
    {
        "BANK_TRANSFER"
    } else if folded.contains("STATEMENT") || folded.contains("EKSTRE") {
        "BANK_STATEMENT"
    } else if folded.contains("ONLINE") {
        "ONLINE_PAYMENT"
    } else {
        return Err(PaymentError::Invalid(format!(
            "Unknown payment channel '{}'",
            raw
        )));
    };
    Ok(channel.to_string())
}

/// Ledger-entry description: the payer's note plus the designation applied.
fn entry_description(
    note: Option<&str>,
    designation: Option<&crate::models::PaymentDesignation>,
    designated_any: bool,
) -> Option<String> {
    let note = note.map(str::trim).filter(|n| !n.is_empty());
    let applied = match designation {
        Some(d) if designated_any => Some(format!("Seçilen borçlar: {}", d.describe())),
        Some(d) => Some(format!(
            "Seçilen borçlarla eşleşen açık borç yok: {}",
            d.describe()
        )),
        None => None,
    };
    match (note, applied) {
        (Some(n), Some(a)) => Some(format!("{} | {}", n, a)),
        (Some(n), None) => Some(n.to_string()),
        (None, Some(a)) => Some(a),
        (None, None) => None,
    }
}

pub(super) fn verify_idempotent_replay(
    existing: PaymentReceipt,
    unit_id: &str,
    payment_amount: Decimal,
    key: &str,
) -> PaymentResult<PaymentReceipt> {
    if !crate::auth::same_id(&existing.unit_id, unit_id) || existing.total_amount != payment_amount
    {
        return Err(PaymentError::Conflict(format!(
            "Idempotency key '{}' was already used for a different unit or amount",
            key
        )));
    }
    Ok(existing)
}

mod payment_input;
use payment_input::{prepare_manual_payment, PreparedManualPayment};

mod debt_quote;
mod payment_designation;
mod payment_lifecycle;
mod payment_period;
mod payment_preview;
mod receipt_debtor;
use receipt_debtor::{third_party_debtor, unit_people, unrelated_payer_debtor};
mod payment_queries;
mod payment_reassignment;
mod payment_recording;
mod payment_transfers;
