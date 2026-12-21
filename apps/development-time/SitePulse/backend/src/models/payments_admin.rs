use super::*;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProvisionSiteUnitsRequest {
    pub site_id: Option<String>,
    pub site_name: Option<String>,
    pub block: Option<String>,
    pub units_count: Option<usize>,
    pub monthly_dues: Option<Decimal>,
    pub accrue_initial_dues: Option<bool>,
    pub period: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProvisionedUnitDto {
    pub unit_id: String,
    pub unit_number: i32,
    pub block: String,
    pub floor: i32,
    pub resident_name: String,
    pub email: String,
    pub phone: String,
    pub virtual_iban: String,
    pub current_debt: Decimal,
    pub advance_balance: Decimal,
    pub sender_iban: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProvisionSiteUnitsResponse {
    pub status: String,
    pub message: String,
    pub site_id: String,
    pub site_name: String,
    pub units_count: usize,
    pub total_monthly_dues_volume: Decimal,
    pub units: Vec<ProvisionedUnitDto>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SiteOverviewQuery {
    pub site_id: Option<String>,
    pub period: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SiteSummaryBriefDto {
    pub id: String,
    pub name: String,
    pub address: String,
    pub total_units: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SiteCollectionSummaryDto {
    pub total_expected: Decimal,
    pub total_collected: Decimal,
    pub total_overdue_with_interest: Decimal,
    pub total_advance_balance: Decimal,
    pub paid_units_count: usize,
    pub overdue_units_count: usize,
    pub total_units_count: usize,
    pub collection_percentage: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SiteOverviewResponse {
    pub site_id: String,
    pub site_name: String,
    pub address: String,
    pub manager_name: String,
    pub manager_email: String,
    pub selected_period: String,
    pub available_periods: Vec<String>,
    pub available_sites: Vec<SiteSummaryBriefDto>,
    pub summary: SiteCollectionSummaryDto,
    pub flats: Vec<SiteFlatStatusDto>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub guidance: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AllocationBreakdownItem {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub due_id: Option<String>,
    pub period: String,
    pub expense_type: ExpenseType,
    pub principal_paid: Decimal,
    pub penalty_paid: Decimal,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PaymentReceipt {
    pub id: i64,
    pub site_id: String,
    pub unit_id: String,
    /// Block and door label of `unit_id`, for display. Filled when a receipt is
    /// issued or read; not stored.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub unit_label: Option<String>,
    /// Internal identity keys used for resident authorization; never serialized in receipt responses.
    #[serde(skip)]
    pub payer_person_id: Option<i64>,
    #[serde(skip)]
    pub on_behalf_of_person_id: Option<i64>,
    pub receipt_number: String,
    pub sequence_number: i64,
    pub payer_name: String,
    pub payer_role: DebtorType,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub on_behalf_of_name: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub on_behalf_of_role: Option<DebtorType>,
    pub total_amount: Decimal,
    pub payment_channel: PaymentChannel,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub channel_reference: Option<String>,
    pub allocated_principal: Decimal,
    pub allocated_penalty: Decimal,
    pub allocated_advance: Decimal,
    #[serde(default)]
    pub allocation_breakdown: Vec<AllocationBreakdownItem>,
    pub is_rent_offset_eligible: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub legal_statutory_note: Option<String>,
    pub verification_hash: String,
    pub issued_at: DateTime<Utc>,
    /// Bank value date retained when a receipt is booked on its arrival date.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub value_date: Option<NaiveDate>,
    /// `COLLECTION` (TAH- series) or `REVERSAL` (IAD- series).
    #[serde(default = "default_ledger_kind")]
    pub receipt_type: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reverses_receipt_id: Option<i64>,
    /// The debtor whose advance received `allocated_advance` (None when it is 0).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub advance_debtor_type: Option<String>,
    /// Issuer legal details as printed when the receipt was issued.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub issuer_name: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub issuer_address: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub issuer_tax_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub issuer_tax_office: Option<String>,
}

impl PaymentReceipt {
    /// The role the payer actually has on the unit. `payer_role` names the
    /// debtor whose liabilities were settled; when the receipt was paid on behalf
    /// of that same role, the payer is the unit's other party.
    pub fn payer_relation(&self) -> DebtorType {
        match (self.on_behalf_of_role, self.payer_role) {
            (Some(DebtorType::Tenant), DebtorType::Tenant) => DebtorType::Owner,
            (Some(DebtorType::Owner), DebtorType::Owner) => DebtorType::Tenant,
            (_, role) => role,
        }
    }
}

/// One open liability of the unit in a manual-payment preview.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ManualPaymentPreviewItem {
    pub due_id: String,
    pub period: String,
    pub expense_type: ExpenseType,
    pub debtor_type: DebtorType,
    pub applied_principal: Decimal,
    pub applied_penalty: Decimal,
    pub remaining: Decimal,
}

/// Where a manual payment would go if it were recorded now. Nothing is written.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ManualPaymentPreview {
    pub items: Vec<ManualPaymentPreviewItem>,
    pub advance: Decimal,
}

pub const LEDGER_KIND_COLLECTION: &str = "COLLECTION";
pub const LEDGER_KIND_REVERSAL: &str = "REVERSAL";

pub fn default_ledger_kind() -> String {
    LEDGER_KIND_COLLECTION.to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PaymentEntry {
    pub id: i64,
    pub site_id: String,
    pub unit_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub unit_label: Option<String>,
    pub payer_name: String,
    pub payer_role: DebtorType,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub receipt_id: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub receipt_number: Option<String>,
    #[serde(default)]
    pub settled_periods: Vec<String>,
    pub amount: Decimal,
    pub payment_channel: PaymentChannel,
    pub settlement_status: SettlementStatus,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub description: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub external_reference: Option<String>,
    pub payment_date: DateTime<Utc>,
    /// Bank value date; `payment_date` remains the date the funds arrived.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub value_date: Option<NaiveDate>,
    pub created_at: DateTime<Utc>,
    /// `COLLECTION`, or `REVERSAL` for the contra entry of a reversed payment.
    #[serde(default = "default_ledger_kind")]
    pub entry_type: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reverses_entry_id: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reversal_reason: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub recorded_by: Option<String>,
}

/// A unit's advance (avans) balance, one bucket per debtor (V12 `advance_balances`).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct UnitAdvance {
    pub owner: Decimal,
    pub tenant: Decimal,
}

impl UnitAdvance {
    pub fn total(&self) -> Decimal {
        self.owner + self.tenant
    }

    /// Balance of one debtor (`OWNER` or `TENANT`, case-insensitive).
    pub fn of(&self, debtor_type: &str) -> Decimal {
        if debtor_type.eq_ignore_ascii_case("OWNER") {
            self.owner
        } else {
            self.tenant
        }
    }

    pub fn bucket_mut(&mut self, debtor_type: &str) -> &mut Decimal {
        if debtor_type.eq_ignore_ascii_case("OWNER") {
            &mut self.owner
        } else {
            &mut self.tenant
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct PaymentStreamFilter {
    #[serde(default)]
    pub site_id: Option<String>,
    #[serde(default)]
    pub channel: Option<PaymentChannel>,
    #[serde(default)]
    pub payer_role: Option<DebtorType>,
    #[serde(default)]
    pub settlement_status: Option<SettlementStatus>,
    #[serde(default)]
    pub unit_id: Option<String>,
    #[serde(default)]
    pub search: Option<String>,
    #[serde(default)]
    pub start_date: Option<NaiveDate>,
    #[serde(default)]
    pub end_date: Option<NaiveDate>,
    #[serde(default)]
    pub page: Option<usize>,
    #[serde(default)]
    pub page_size: Option<usize>,
    #[serde(default)]
    pub limit: Option<usize>,
    #[serde(default)]
    pub offset: Option<usize>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PaymentStreamResponse {
    pub entries: Vec<PaymentEntry>,
    pub total_volume: Decimal,
    pub settled_volume: Decimal,
    pub unmatched_volume: Decimal,
    pub total_count: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DebtAgingBracket {
    pub unit_id: String,
    pub unit_label: String,
    pub resident_name: String,
    pub debtor_type: DebtorType,
    pub current_due: Decimal,
    pub overdue_1_30_days: Decimal,
    pub overdue_31_60_days: Decimal,
    pub overdue_60_plus_days: Decimal,
    pub accrued_delay_penalty: Decimal,
    pub total_outstanding: Decimal,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DebtAgingReport {
    pub as_of_date: NaiveDate,
    pub total_current: Decimal,
    pub total_1_30_days: Decimal,
    pub total_31_60_days: Decimal,
    pub total_60_plus_days: Decimal,
    pub total_penalty: Decimal,
    pub grand_total: Decimal,
    pub brackets: Vec<DebtAgingBracket>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct InterLedgerTransferRequest {
    #[serde(default)]
    pub site_id: Option<String>,
    pub unit_id: String,
    pub amount: Decimal,
    #[serde(default)]
    pub note: Option<String>,
    #[serde(default)]
    pub operator_user_id: Option<String>,
    /// Whose advance is debited: `OWNER` (default) or `TENANT`.
    #[serde(default)]
    pub source_debtor: Option<String>,
    /// Whose liabilities are settled: `OWNER` (default, e.g. Demirbaş) or `TENANT`.
    /// TENANT -> OWNER is the tenant surplus paying the owner's capital dues.
    #[serde(default)]
    pub target_debtor: Option<String>,
}

/// Staff request to reverse a settled payment (SPEC-006 R2).
#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct ReversePaymentRequest {
    #[serde(default)]
    pub site_id: Option<String>,
    /// The receipt of the payment to reverse (`TAH-...` number or numeric id).
    pub receipt: String,
    /// Why the payment is reversed (bounced transfer, refund to payer, wrong unit...).
    /// A receipt is reversed at most once, so a retry returns the first reversal.
    pub reason: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ReversePaymentResponse {
    pub reversal_receipt: PaymentReceipt,
    pub reversed_receipt_number: String,
    /// Advance that was refunded (debited from the advance ledger as REFUND).
    pub refunded_advance: Decimal,
    /// Liabilities whose paid amounts were restored.
    pub reopened_due_ids: Vec<String>,
    /// Advance credited back to the source debtor when a virman is reversed
    /// (written to the advance ledger as VIRMAN_REVERSAL); zero otherwise.
    #[serde(default)]
    pub restored_advance: Decimal,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct InterLedgerTransferResponse {
    pub success: bool,
    pub message: String,
    pub receipt_number: String,
    pub transferred_amount: Decimal,
    pub remaining_advance_balance: Decimal,
    pub cleared_capital_due_amount: Decimal,
    pub verification_hash: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct RecordManualPaymentRequest {
    #[serde(default)]
    pub site_id: Option<String>,
    pub unit_id: String,
    pub amount: Decimal,
    pub payer_name: String,
    #[serde(default)]
    pub payer_role: DebtorType,
    /// Explicit person ID of the payer when known (e.g. from debtor assignments or matched party).
    /// Skipped during deserialization so public endpoints cannot be injected with an untrusted person ID.
    #[serde(skip_deserializing, default)]
    pub payer_person_id: Option<i64>,
    #[serde(default)]
    pub payment_channel: PaymentChannel,
    #[serde(default)]
    pub description: Option<String>,
    #[serde(default)]
    pub payment_date: Option<DateTime<Utc>>,
    /// Bank's value date. The receipt is still booked on its arrival date.
    #[serde(default)]
    pub value_date: Option<NaiveDate>,
    /// Client-generated key; retrying with the same key returns the first receipt.
    #[serde(default)]
    pub idempotency_key: Option<String>,
    /// TBK 101: which liabilities the payer is paying (settled first).
    #[serde(default)]
    pub designation: Option<PaymentDesignation>,
    /// Explicitly settles the property owner's capital dues when a tenant pays.
    /// Description text never grants this authority by itself.
    #[serde(default)]
    pub settles_owner_capital_dues: bool,
    /// Owner paid toward a tenant liability linked to their title interval.
    #[serde(default)]
    pub settles_tenant_joint_liability: bool,
    /// Bank/channel transaction reference, stored on the ledger entry.
    #[serde(default)]
    pub external_reference: Option<String>,
    /// When set (bank channels), a period named in `description` designates
    /// the liability if no explicit `designation` is given.
    #[serde(default)]
    pub designate_from_description: bool,
    /// Settles this existing UNMATCHED ledger entry instead of inserting a new
    /// one (match-all, SPEC-005 R2). Its amount must equal `amount`.
    #[serde(default)]
    pub settles_unmatched_entry_id: Option<String>,
}

/// Payer's designation of the liabilities a payment settles (TBK 101).
#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct PaymentDesignation {
    #[serde(default)]
    pub due_ids: Vec<String>,
    #[serde(default)]
    pub periods: Vec<String>,
    #[serde(default)]
    pub expense_type: Option<String>,
    /// Allocate the entire payment only to the selected open debts.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub exact: bool,
}

impl PaymentDesignation {
    pub fn is_empty(&self) -> bool {
        !self.exact
            && self.due_ids.is_empty()
            && self.periods.is_empty()
            && self.expense_type.is_none()
    }

    /// Human-readable form recorded on the ledger entry.
    pub fn describe(&self) -> String {
        let mut parts = Vec::new();
        if !self.periods.is_empty() {
            parts.push(format!("periods={}", self.periods.join(",")));
        }
        if !self.due_ids.is_empty() {
            parts.push(format!("dues={}", self.due_ids.join(",")));
        }
        if let Some(e) = &self.expense_type {
            parts.push(format!("expense={}", e));
        }
        parts.join("; ")
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TransferOwnershipRequest {
    #[serde(default)]
    pub site_id: Option<String>,
    pub unit_id: String,
    /// Preferred: the buyer as an existing card or a new one. Overrides the
    /// `new_owner_*` fields, which remain for one release.
    #[serde(default)]
    pub new_owner: Option<PersonRef>,
    #[serde(default)]
    pub new_owner_name: String,
    #[serde(default)]
    pub new_owner_national_id: Option<String>,
    #[serde(default)]
    pub new_owner_phone: Option<String>,
    #[serde(default)]
    pub new_owner_email: Option<String>,
    #[serde(default)]
    pub transfer_date: Option<NaiveDate>,
    #[serde(default)]
    pub notes: Option<String>,
    /// The buyer as an existing person of the site (for example the tenant
    /// buying the unit); otherwise a new owner is created from the fields above.
    #[serde(default)]
    pub new_owner_person_id: Option<i64>,
    /// The new owner moves in at transfer (owner-occupied units only, A4).
    #[serde(default)]
    pub new_owner_moves_in: bool,
    /// Asks that the seller pays the capital installments accruing after the sale. It takes
    /// effect only when a different manager approves it; the buyer must be an existing person.
    #[serde(default)]
    pub seller_pays_override_reason: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TransferOwnershipResponse {
    pub success: bool,
    /// Four-eyes split of the sale month's dues, when an owner-occupied unit was sold mid-month.
    #[serde(default)]
    pub correction_requests: Vec<AccrualCorrection>,
    /// The seller-pays override requested with the transfer.
    #[serde(default)]
    pub seller_pays_override: Option<SellerPaysOverride>,
    /// Follow-up steps that failed after the transfer completed; the transfer stands.
    #[serde(default)]
    pub warnings: Vec<String>,
    pub message: String,
    pub unit_id: String,
    pub old_owner_name: String,
    pub old_owner_exit_balance: Decimal,
    pub new_owner_name: String,
    pub transferred_at: DateTime<Utc>,
}

// ==========================================
// EPIC-10: Capital Projects & Fixture Dues Models
// ==========================================

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum CapitalProjectCategory {
    Elevator,
    FacadeInsulation,
    RoofWaterproofing,
    Generator,
    SecuritySystem,
    FireSafety,
    #[default]
    Other,
}

impl CapitalProjectCategory {
    pub fn as_str(&self) -> &'static str {
        match self {
            CapitalProjectCategory::Elevator => "ELEVATOR",
            CapitalProjectCategory::FacadeInsulation => "FACADE_INSULATION",
            CapitalProjectCategory::RoofWaterproofing => "ROOF_WATERPROOFING",
            CapitalProjectCategory::Generator => "GENERATOR",
            CapitalProjectCategory::SecuritySystem => "SECURITY_SYSTEM",
            CapitalProjectCategory::FireSafety => "FIRE_SAFETY",
            CapitalProjectCategory::Other => "OTHER",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "ELEVATOR" | "ASANSOR" => CapitalProjectCategory::Elevator,
            "FACADE_INSULATION" | "MANTOLAMA" => CapitalProjectCategory::FacadeInsulation,
            "ROOF_WATERPROOFING" | "ROOF_FACADE" | "CATI" => {
                CapitalProjectCategory::RoofWaterproofing
            }
            "GENERATOR" | "JENERATOR" => CapitalProjectCategory::Generator,
            "SECURITY_SYSTEM" | "GUVENLIK" => CapitalProjectCategory::SecuritySystem,
            "FIRE_SAFETY" | "YANGIN" => CapitalProjectCategory::FireSafety,
            _ => CapitalProjectCategory::Other,
        }
    }
}

impl std::fmt::Display for CapitalProjectCategory {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(CapitalProjectCategory);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum AllocationBasis {
    #[default]
    ByLandShare,
    EqualPerUnit,
}

impl AllocationBasis {
    pub fn as_str(&self) -> &'static str {
        match self {
            AllocationBasis::ByLandShare => "BY_LAND_SHARE",
            AllocationBasis::EqualPerUnit => "EQUAL_PER_UNIT",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "EQUAL_PER_UNIT" => AllocationBasis::EqualPerUnit,
            _ => AllocationBasis::ByLandShare,
        }
    }
}

impl std::fmt::Display for AllocationBasis {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(AllocationBasis);

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CapitalProject {
    pub id: String,
    pub site_id: String,
    pub title: String,
    pub category: CapitalProjectCategory,
    #[serde(default)]
    pub description: Option<String>,
    pub total_budget: Decimal,
    pub allocation_basis: AllocationBasis,
    pub target_start_date: NaiveDate,
    #[serde(default)]
    pub target_completion_date: Option<NaiveDate>,
    #[serde(default)]
    pub contractor_name: Option<String>,
    #[serde(default)]
    pub contractor_tax_no: Option<String>,
    #[serde(default)]
    pub contractor_iban: Option<String>,
    #[serde(default)]
    pub contract_amount: Option<Decimal>,
    pub status: CapitalProjectStatus,
    pub collected_amount: Decimal,
    pub disbursed_amount: Decimal,
    pub remaining_fund_balance: Decimal,
    pub total_units_count: i64,
    pub installments_count: i64,
    #[serde(default)]
    pub created_at: Option<DateTime<Utc>>,
    /// Authenticated user who created the project (audit trail).
    #[serde(default)]
    pub created_by: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CapitalProjectInstallment {
    pub id: String,
    pub project_id: String,
    pub installment_number: i32,
    pub total_installments: i32,
    pub due_date: NaiveDate,
    pub installment_budget: Decimal,
    pub percentage: Decimal,
    pub is_accrued: bool,
    #[serde(default)]
    pub accrued_at: Option<DateTime<Utc>>,
    #[serde(default)]
    pub created_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CapitalContractorDisbursement {
    pub id: String,
    pub project_id: String,
    pub milestone_name: String,
    #[serde(default)]
    pub invoice_number: Option<String>,
    pub amount: Decimal,
    pub disbursement_date: NaiveDate,
    pub recipient_name: String,
    pub recipient_iban: String,
    #[serde(default)]
    pub payment_reference: Option<String>,
    #[serde(default)]
    pub disbursement_method: DisbursementMethod,
    #[serde(default)]
    pub notes: Option<String>,
    #[serde(default)]
    pub created_at: Option<DateTime<Utc>>,
    /// Authenticated user who authorized the disbursement (audit trail).
    #[serde(default)]
    pub authorized_by: Option<String>,
}

/// Tenant-scoped audit report of one capital project: the project, its
/// installment schedule and every contractor disbursement with its actor.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CapitalProjectAuditReport {
    pub project: CapitalProject,
    pub installments: Vec<CapitalProjectInstallment>,
    pub disbursements: Vec<CapitalContractorDisbursement>,
    pub generated_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UnitCapitalShareSummary {
    pub unit_id: String,
    pub block: String,
    pub unit_number: i32,
    pub owner_name: String,
    #[serde(default)]
    pub owner_phone: Option<String>,
    pub land_share: i32,
    pub total_project_share: Decimal,
    pub total_accrued: Decimal,
    pub total_paid: Decimal,
    pub remaining_debt: Decimal,
    pub is_settled: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CreateCapitalProjectRequest {
    #[serde(default)]
    pub site_id: Option<String>,
    pub title: String,
    #[serde(default)]
    pub category: Option<CapitalProjectCategory>,
    #[serde(default)]
    pub description: Option<String>,
    pub total_budget: Decimal,
    #[serde(default)]
    pub allocation_basis: Option<AllocationBasis>,
    #[serde(default)]
    pub target_start_date: Option<NaiveDate>,
    #[serde(default)]
    pub target_completion_date: Option<NaiveDate>,
    #[serde(default)]
    pub contractor_name: Option<String>,
    #[serde(default)]
    pub contractor_tax_no: Option<String>,
    #[serde(default)]
    pub contractor_iban: Option<String>,
    #[serde(default)]
    pub contract_amount: Option<Decimal>,
    #[serde(default)]
    pub installments: Option<Vec<CreateInstallmentItem>>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CreateInstallmentItem {
    pub installment_number: i32,
    pub total_installments: i32,
    pub due_date: NaiveDate,
    pub installment_budget: Decimal,
    #[serde(default)]
    pub percentage: Option<Decimal>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AccrueInstallmentRequest {
    pub installment_number: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AccrueInstallmentResponse {
    pub success: bool,
    pub message: String,
    pub project_id: String,
    pub installment_number: i32,
    pub total_accrued_amount: Decimal,
    pub charged_units_count: i64,
    pub accrued_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RecordDisbursementRequest {
    pub milestone_name: String,
    #[serde(default)]
    pub invoice_number: Option<String>,
    pub amount: Decimal,
    #[serde(default)]
    pub disbursement_date: Option<NaiveDate>,
    pub recipient_name: String,
    pub recipient_iban: String,
    #[serde(default)]
    pub payment_reference: Option<String>,
    #[serde(default)]
    pub disbursement_method: Option<DisbursementMethod>,
    #[serde(default)]
    pub notes: Option<String>,
}

/// Four-eyes payment reassignment request (CR-5, PY-2): reverses a settled
/// payment and records a replacement payment dated today on the target account.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PaymentReassignment {
    pub id: String,
    pub site_id: String,
    pub original_receipt_number: String,
    pub original_receipt_id: i64,
    pub original_unit_id: String,
    pub original_payer_role: DebtorType,
    pub amount: Decimal,
    pub target_unit_id: String,
    pub target_payer_role: DebtorType,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub target_payer_name: Option<String>,
    #[serde(default)]
    pub target_due_ids: Vec<String>,
    pub reason: String,
    pub status: String,
    pub requested_by: String,
    pub requested_at: DateTime<Utc>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub decided_by: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub decided_at: Option<DateTime<Utc>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub decision_note: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reversal_receipt_number: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub replacement_receipt_number: Option<String>,
    #[serde(default)]
    pub self_approved: bool,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct RequestPaymentReassignmentRequest {
    #[serde(default)]
    pub site_id: Option<String>,
    pub receipt: String,
    pub target_unit_id: String,
    #[serde(default)]
    pub target_payer_role: DebtorType,
    #[serde(default)]
    pub target_payer_name: Option<String>,
    #[serde(default)]
    pub target_due_ids: Vec<String>,
    pub reason: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct DecidePaymentReassignmentRequest {
    #[serde(default)]
    pub site_id: Option<String>,
    pub approve: bool,
    #[serde(default)]
    pub decision_note: Option<String>,
}
