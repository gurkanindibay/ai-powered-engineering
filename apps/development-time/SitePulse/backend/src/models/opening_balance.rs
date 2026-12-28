//! Opening balances of a site that joins mid-year (SPEC-010, #1739).

use std::collections::HashMap;

use chrono::{DateTime, NaiveDate, Utc};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};
use sitepulse_domain::domain::{FinanceError, FinanceResult};

use super::{DebtStatus, DebtorType, DuesLiability};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum OpeningStatus {
    Draft,
    Confirmed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum OpeningLineKind {
    /// An earlier debt of a flat.
    Debt,
    /// Money the flat paid ahead; it becomes an advance.
    Credit,
}

/// One flat's earlier debt or credit.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct OpeningLine {
    pub unit_id: String,
    pub debtor_type: DebtorType,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub liable_person_id: Option<i64>,
    pub kind: OpeningLineKind,
    /// Original month (`YYYY-MM`); required for a debt.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub period_key: Option<String>,
    /// Original due date; required for a debt.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub due_date: Option<NaiveDate>,
    /// Remaining principal of a debt, or the amount of a credit.
    pub principal: Decimal,
    /// Late fee earned before the opening date.
    #[serde(default)]
    pub late_fee: Decimal,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub note: Option<String>,
    /// The liability a confirmed debt line created.
    #[serde(default, skip_serializing_if = "Option::is_none", skip_deserializing)]
    pub due_id: Option<String>,
    /// Database row of a loaded line; never part of the API.
    #[serde(skip)]
    pub line_id: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SiteOpening {
    pub site_id: String,
    pub opening_date: NaiveDate,
    pub status: OpeningStatus,
    pub cash: Decimal,
    pub bank: Decimal,
    pub reserve: Decimal,
    pub vendor_payables: Decimal,
    pub lines: Vec<OpeningLine>,
    pub confirmed_by: Option<String>,
    pub confirmed_at: Option<DateTime<Utc>>,
    /// Corrections since confirmation, oldest first (OB-12). `lines` and the
    /// money fields keep what was confirmed.
    #[serde(default)]
    pub corrections: Vec<OpeningCorrection>,
}

/// The one figure a correction replaces.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum OpeningTarget {
    Cash,
    Bank,
    Reserve,
    VendorPayables,
    Debt,
    Credit,
}

impl OpeningTarget {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Cash => "CASH",
            Self::Bank => "BANK",
            Self::Reserve => "RESERVE",
            Self::VendorPayables => "VENDOR_PAYABLES",
            Self::Debt => "DEBT",
            Self::Credit => "CREDIT",
        }
    }

    pub fn parse(value: &str) -> Option<Self> {
        [
            Self::Cash,
            Self::Bank,
            Self::Reserve,
            Self::VendorPayables,
            Self::Debt,
            Self::Credit,
        ]
        .into_iter()
        .find(|target| target.as_str() == value)
    }
}

/// One recorded correction: the old figure is reversed, the new one posted.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct OpeningCorrection {
    pub id: i64,
    pub target: OpeningTarget,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub unit_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub debtor_type: Option<DebtorType>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub liable_person_id: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub period_key: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub due_date: Option<NaiveDate>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub due_id: Option<String>,
    pub old_amount: Decimal,
    pub old_late_fee: Decimal,
    pub new_amount: Decimal,
    pub new_late_fee: Decimal,
    pub effective_date: NaiveDate,
    pub reason: String,
    pub created_by: String,
    pub created_at: DateTime<Utc>,
}

/// What a manager asks to change in confirmed opening balances.
#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct CorrectOpeningRequest {
    pub target: OpeningTarget,
    #[serde(default)]
    pub unit_id: Option<String>,
    #[serde(default)]
    pub debtor_type: Option<DebtorType>,
    #[serde(default)]
    pub liable_person_id: Option<i64>,
    /// The liability of the debt to change; absent to add a missed debt.
    #[serde(default)]
    pub due_id: Option<String>,
    #[serde(default)]
    pub period_key: Option<String>,
    #[serde(default)]
    pub due_date: Option<NaiveDate>,
    /// The right figure: a money total, a debt's principal or a flat's credit.
    pub amount: Decimal,
    #[serde(default)]
    pub late_fee: Decimal,
    pub reason: String,
}

/// The opening balances as a year-end pack shows them (OB-14).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct OpeningBlock {
    pub opening_date: NaiveDate,
    pub cash: Decimal,
    pub bank: Decimal,
    pub receivables: Decimal,
    pub credits: Decimal,
    pub reserve: Decimal,
    pub vendor_payables: Decimal,
}

impl SiteOpening {
    fn corrected_until(&self, until: NaiveDate) -> impl Iterator<Item = &OpeningCorrection> {
        self.corrections
            .iter()
            .filter(move |c| c.effective_date <= until)
    }

    fn money_until(&self, target: OpeningTarget, until: NaiveDate) -> Decimal {
        let confirmed = match target {
            OpeningTarget::Cash => self.cash,
            OpeningTarget::Bank => self.bank,
            OpeningTarget::Reserve => self.reserve,
            OpeningTarget::VendorPayables => self.vendor_payables,
            OpeningTarget::Debt | OpeningTarget::Credit => Decimal::ZERO,
        };
        self.corrected_until(until)
            .filter(|c| c.target == target)
            .last()
            .map_or(confirmed, |c| c.new_amount)
    }

    /// A money total as it stands now.
    pub fn money(&self, target: OpeningTarget) -> Decimal {
        self.money_until(target, NaiveDate::MAX)
    }

    fn debts_until(&self, until: NaiveDate) -> HashMap<&str, (Decimal, Decimal)> {
        let mut debts: HashMap<&str, (Decimal, Decimal)> = self
            .lines
            .iter()
            .filter_map(|l| Some((l.due_id.as_deref()?, (l.principal, l.late_fee))))
            .collect();
        for c in self.corrected_until(until) {
            if let (OpeningTarget::Debt, Some(due)) = (c.target, c.due_id.as_deref()) {
                debts.insert(due, (c.new_amount, c.new_late_fee));
            }
        }
        debts
    }

    /// Principal and earlier late fee of every debt as they stand now, by liability id.
    pub fn debts(&self) -> HashMap<&str, (Decimal, Decimal)> {
        self.debts_until(NaiveDate::MAX)
    }

    pub fn credits_until(&self, until: NaiveDate) -> HashMap<(&str, DebtorType), Decimal> {
        let mut credits = HashMap::new();
        for line in self
            .lines
            .iter()
            .filter(|l| l.kind == OpeningLineKind::Credit)
        {
            *credits
                .entry((line.unit_id.as_str(), line.debtor_type))
                .or_insert(Decimal::ZERO) += line.principal;
        }
        for c in self.corrected_until(until) {
            if let (OpeningTarget::Credit, Some(unit), Some(debtor)) =
                (c.target, c.unit_id.as_deref(), c.debtor_type)
            {
                credits.insert((unit, debtor), c.new_amount);
            }
        }
        credits
    }

    /// Credits as they stand now, by flat and debtor.
    pub fn credits(&self) -> HashMap<(&str, DebtorType), Decimal> {
        self.credits_until(NaiveDate::MAX)
    }

    /// The credit of each flat dated on the opening date itself (OB-15).
    pub fn unit_credits_at_opening(&self) -> HashMap<&str, Decimal> {
        let mut units = HashMap::new();
        for ((unit, _), amount) in self.credits_until(self.opening_date) {
            *units.entry(unit).or_insert(Decimal::ZERO) += amount;
        }
        units
    }

    /// Who a flat's credit was confirmed or last corrected for.
    pub fn credit_holder(&self, unit_id: &str, debtor: DebtorType) -> Option<i64> {
        self.corrections
            .iter()
            .rev()
            .filter(|c| c.target == OpeningTarget::Credit)
            .find(|c| c.unit_id.as_deref() == Some(unit_id) && c.debtor_type == Some(debtor))
            .and_then(|c| c.liable_person_id)
            .or_else(|| {
                self.credit_line(unit_id, debtor)
                    .and_then(|line| line.liable_person_id)
            })
    }

    fn credit_line(&self, unit_id: &str, debtor: DebtorType) -> Option<&OpeningLine> {
        self.lines.iter().find(|line| {
            line.kind == OpeningLineKind::Credit
                && line.unit_id == unit_id
                && line.debtor_type == debtor
        })
    }

    /// The opening balances as they stand now: money totals, one line per open
    /// debt and per flat credit, and the corrections that led there.
    pub fn current(&self) -> SiteOpening {
        if self.corrections.is_empty() {
            return self.clone();
        }
        let debts = self.debts();
        let credits = self.credits();
        let mut lines: Vec<OpeningLine> = self
            .lines
            .iter()
            .filter_map(|line| {
                let (principal, late_fee) = debts.get(line.due_id.as_deref()?).copied()?;
                Some(OpeningLine {
                    principal,
                    late_fee,
                    ..line.clone()
                })
            })
            .collect();
        for c in &self.corrections {
            let added = c.target == OpeningTarget::Debt
                && !lines.iter().any(|line| line.due_id == c.due_id)
                && !self.lines.iter().any(|line| line.due_id == c.due_id);
            let (Some(unit), Some(debtor), Some(due)) =
                (&c.unit_id, c.debtor_type, c.due_id.as_deref())
            else {
                continue;
            };
            let Some((principal, late_fee)) = debts.get(due).copied() else {
                continue;
            };
            if added {
                lines.push(OpeningLine {
                    unit_id: unit.clone(),
                    debtor_type: debtor,
                    liable_person_id: c.liable_person_id,
                    kind: OpeningLineKind::Debt,
                    period_key: c.period_key.clone(),
                    due_date: c.due_date,
                    principal,
                    late_fee,
                    note: None,
                    due_id: c.due_id.clone(),
                    line_id: None,
                });
            }
        }
        lines.retain(|line| !(line.principal + line.late_fee).is_zero());
        let mut flats: Vec<_> = credits
            .into_iter()
            .filter(|(_, amount)| !amount.is_zero())
            .collect();
        flats.sort_by_key(|((unit, debtor), _)| (unit.to_string(), debtor.as_str()));
        lines.extend(flats.into_iter().map(|((unit, debtor), principal)| {
            OpeningLine {
                unit_id: unit.to_string(),
                debtor_type: debtor,
                liable_person_id: self.credit_holder(unit, debtor),
                kind: OpeningLineKind::Credit,
                period_key: None,
                due_date: None,
                principal,
                late_fee: Decimal::ZERO,
                note: self
                    .credit_line(unit, debtor)
                    .and_then(|line| line.note.clone()),
                due_id: None,
                line_id: None,
            }
        }));
        SiteOpening {
            cash: self.money(OpeningTarget::Cash),
            bank: self.money(OpeningTarget::Bank),
            reserve: self.money(OpeningTarget::Reserve),
            vendor_payables: self.money(OpeningTarget::VendorPayables),
            lines,
            ..self.clone()
        }
    }

    /// The opening balances with the corrections dated up to `until` (OB-14).
    pub fn block(&self, until: NaiveDate) -> OpeningBlock {
        OpeningBlock {
            opening_date: self.opening_date,
            cash: self.money_until(OpeningTarget::Cash, until),
            bank: self.money_until(OpeningTarget::Bank, until),
            receivables: self.debts_until(until).values().map(|(p, f)| p + f).sum(),
            credits: self.credits_until(until).values().copied().sum(),
            reserve: self.money_until(OpeningTarget::Reserve, until),
            vendor_payables: self.money_until(OpeningTarget::VendorPayables, until),
        }
    }
}

/// The draft a manager saves; it replaces the previous draft.
#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct SaveOpeningRequest {
    pub opening_date: NaiveDate,
    #[serde(default)]
    pub cash: Decimal,
    #[serde(default)]
    pub bank: Decimal,
    #[serde(default)]
    pub reserve: Decimal,
    #[serde(default)]
    pub vendor_payables: Decimal,
    #[serde(default)]
    pub lines: Vec<OpeningLine>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OpeningFiscalYear {
    pub year: i32,
    pub start_date: NaiveDate,
    pub end_date: NaiveDate,
}

/// A flat opening balances can be entered for. Carries no personal data, so every
/// finance reader may see it.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OpeningUnit {
    pub unit_id: String,
    pub block: String,
    pub unit_number: i32,
    /// A tenant is on record, so a debt or credit may belong to the tenant.
    pub has_tenant: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OpeningBalanceView {
    /// The site's fiscal year start month, to preview the first year.
    pub fiscal_year_start_month: u32,
    /// The site's flats.
    pub units: Vec<OpeningUnit>,
    /// `None` until a draft is saved.
    pub opening: Option<SiteOpening>,
    /// The first fiscal year the opening date gives.
    pub first_year: Option<OpeningFiscalYear>,
    /// Debts including earlier late fees.
    pub total_debts: Decimal,
    pub total_credits: Decimal,
}

/// The liability after a debt correction. A debt cannot go below what has been
/// paid on it; one corrected to nothing is cancelled.
pub fn corrected_liability(
    mut due: DuesLiability,
    correction: &OpeningCorrection,
) -> FinanceResult<DuesLiability> {
    let penalty = due.delay_penalty - correction.old_late_fee + correction.new_late_fee;
    let removed = correction.new_amount.is_zero() && correction.new_late_fee.is_zero();
    let paid = due.paid_principal + due.paid_penalty;
    if (removed && paid > Decimal::ZERO)
        || correction.new_amount < due.paid_principal
        || (!removed && penalty < due.paid_penalty)
    {
        return Err(FinanceError::Conflict(
            "A debt cannot be reduced below what has already been paid on it".into(),
        ));
    }
    due.principal_amount = correction.new_amount;
    due.delay_penalty = penalty.max(Decimal::ZERO);
    due.total_amount = due.principal_amount + due.delay_penalty;
    due.status = if removed {
        DebtStatus::Cancelled
    } else if paid >= due.total_amount {
        DebtStatus::Paid
    } else {
        DebtStatus::Overdue
    };
    Ok(due)
}

/// The debt line a correction that adds a missed debt stands for.
pub fn debt_line(correction: &OpeningCorrection) -> FinanceResult<OpeningLine> {
    let (Some(unit_id), Some(debtor_type)) = (correction.unit_id.clone(), correction.debtor_type)
    else {
        return Err(FinanceError::Invalid(
            "Choose the flat and the debtor".into(),
        ));
    };
    Ok(OpeningLine {
        unit_id,
        debtor_type,
        liable_person_id: correction.liable_person_id,
        kind: OpeningLineKind::Debt,
        period_key: correction.period_key.clone(),
        due_date: correction.due_date,
        principal: correction.new_amount,
        late_fee: correction.new_late_fee,
        note: None,
        due_id: correction.due_id.clone(),
        line_id: None,
    })
}
