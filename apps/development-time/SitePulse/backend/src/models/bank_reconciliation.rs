use super::*;

/// Supported Turkish banks and their associated statement file format.
/// Adding a new bank here automatically enables its format for upload.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum SupportedBank {
    KuveytTurk,
    IsBankasi,
    ZiraatBankasi,
    GarantiBbva,
    AkBank,
    YapiKredi,
    Halkbank,
    Vakifbank,
    DenizBank,
    QnbFinansbank,
}

impl SupportedBank {
    /// Returns the canonical bank code string stored in the database.
    pub fn as_code(&self) -> &'static str {
        match self {
            SupportedBank::KuveytTurk => "KUVEYT_TURK",
            SupportedBank::IsBankasi => "IS_BANKASI",
            SupportedBank::ZiraatBankasi => "ZIRAAT_BANKASI",
            SupportedBank::GarantiBbva => "GARANTI_BBVA",
            SupportedBank::AkBank => "AKBANK",
            SupportedBank::YapiKredi => "YAPI_KREDI",
            SupportedBank::Halkbank => "HALKBANK",
            SupportedBank::Vakifbank => "VAKIFBANK",
            SupportedBank::DenizBank => "DENIZBANK",
            SupportedBank::QnbFinansbank => "QNB_FINANSBANK",
        }
    }

    /// Five-digit EFT bank code carried in characters 5–9 of the bank's IBANs.
    pub fn eft_code(&self) -> &'static str {
        match self {
            SupportedBank::KuveytTurk => "00205",
            SupportedBank::IsBankasi => "00064",
            SupportedBank::ZiraatBankasi => "00010",
            SupportedBank::GarantiBbva => "00062",
            SupportedBank::AkBank => "00046",
            SupportedBank::YapiKredi => "00067",
            SupportedBank::Halkbank => "00012",
            SupportedBank::Vakifbank => "00015",
            SupportedBank::DenizBank => "00134",
            SupportedBank::QnbFinansbank => "00111",
        }
    }

    /// Human-readable display name for the bank.
    pub fn display_name(&self) -> &'static str {
        match self {
            SupportedBank::KuveytTurk => "Kuveyt Türk Katılım Bankası",
            SupportedBank::IsBankasi => "Türkiye İş Bankası",
            SupportedBank::ZiraatBankasi => "Ziraat Bankası",
            SupportedBank::GarantiBbva => "Garanti BBVA",
            SupportedBank::AkBank => "Akbank",
            SupportedBank::YapiKredi => "Yapı Kredi Bankası",
            SupportedBank::Halkbank => "Halkbank",
            SupportedBank::Vakifbank => "Vakıfbank",
            SupportedBank::DenizBank => "DenizBank",
            SupportedBank::QnbFinansbank => "QNB Finansbank",
        }
    }

    /// Derives the required statement file format from the bank.
    /// Banks that provide SWIFT MT940 exports use MT940;
    /// banks whose online-banking portal exports XLSX use Excel.
    /// All others default to CSV.
    pub fn statement_format(&self) -> BankStatementFormat {
        match self {
            // Kuveyt Türk and Yapı Kredi export XLSX from online banking
            SupportedBank::KuveytTurk | SupportedBank::YapiKredi => BankStatementFormat::Excel,
            // Ziraat, Halkbank, Vakıfbank support MT940 exports
            SupportedBank::ZiraatBankasi | SupportedBank::Halkbank | SupportedBank::Vakifbank => {
                BankStatementFormat::Mt940
            }
            // All others use CSV
            _ => BankStatementFormat::Csv,
        }
    }

    /// Resolves a bank from its code string (case-insensitive).
    pub fn from_code(code: &str) -> Option<Self> {
        match code.to_uppercase().as_str() {
            "KUVEYT_TURK" => Some(SupportedBank::KuveytTurk),
            "IS_BANKASI" => Some(SupportedBank::IsBankasi),
            "ZIRAAT_BANKASI" => Some(SupportedBank::ZiraatBankasi),
            "GARANTI_BBVA" => Some(SupportedBank::GarantiBbva),
            "AKBANK" => Some(SupportedBank::AkBank),
            "YAPI_KREDI" => Some(SupportedBank::YapiKredi),
            "HALKBANK" => Some(SupportedBank::Halkbank),
            "VAKIFBANK" => Some(SupportedBank::Vakifbank),
            "DENIZBANK" => Some(SupportedBank::DenizBank),
            "QNB_FINANSBANK" => Some(SupportedBank::QnbFinansbank),
            _ => None,
        }
    }
}

/// The single active bank account for a site, as persisted.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SiteBankAccount {
    pub id: String,
    pub site_id: String,
    pub bank_code: String,
    pub bank_name: String,
    pub iban: String,
    pub account_holder: String,
    /// Automatically derived from bank_code; stored as canonical string.
    pub statement_format: BankStatementFormat,
    pub is_active: bool,
    pub configured_by: Option<String>,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

// --- Request / Response DTOs ---

/// Request body for configuring or replacing the site bank account.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ConfigureBankAccountRequest {
    /// One of the supported bank codes, e.g. "KUVEYT_TURK".
    pub bank_code: String,
    /// IBAN in TR format (26 chars, e.g. TR620020500009863791600001).
    pub iban: String,
    /// Legal name of the account holder.
    pub account_holder: String,
    /// Optional: ID of the user performing the configuration.
    pub configured_by: Option<String>,
}

/// Full bank account info returned to the client, including the auto-set format.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BankAccountConfigResponse {
    pub id: String,
    pub site_id: String,
    pub bank_code: String,
    pub bank_name: String,
    pub iban: String,
    pub account_holder: String,
    /// The statement file format required for this bank (EXCEL / CSV / MT940).
    pub statement_format: BankStatementFormat,
    pub is_active: bool,
    pub configured_by: Option<String>,
    pub updated_at: DateTime<Utc>,
}

/// Lightweight catalogue entry used to populate the bank selector dropdown.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SupportedBankEntry {
    pub code: String,
    pub display_name: String,
    /// Statement format automatically applied when this bank is selected.
    pub statement_format: BankStatementFormat,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum BankStatementFormat {
    #[default]
    Excel,
    Csv,
    Mt940,
    Auto,
}

impl BankStatementFormat {
    pub fn as_str(&self) -> &'static str {
        match self {
            BankStatementFormat::Excel => "EXCEL",
            BankStatementFormat::Csv => "CSV",
            BankStatementFormat::Mt940 => "MT940",
            BankStatementFormat::Auto => "AUTO",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "CSV" => BankStatementFormat::Csv,
            "MT940" => BankStatementFormat::Mt940,
            "AUTO" => BankStatementFormat::Auto,
            _ => BankStatementFormat::Excel,
        }
    }
}

impl std::fmt::Display for BankStatementFormat {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(BankStatementFormat);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum ReconciliationStatus {
    PendingApproval,  // "ONAY_BEKLIYOR"
    Approved,         // "ONAYLANDI"
    Unmatched,        // "ESLESTIRILEMEDI"
    Rejected,         // "REDDEDILDI"
    AlreadyProcessed, // "ZATEN_YUKLENDI"
}

impl ReconciliationStatus {
    pub fn as_str(&self) -> &'static str {
        match self {
            ReconciliationStatus::PendingApproval => "ONAY_BEKLIYOR",
            ReconciliationStatus::Approved => "ONAYLANDI",
            ReconciliationStatus::Unmatched => "ESLESTIRILEMEDI",
            ReconciliationStatus::Rejected => "REDDEDILDI",
            ReconciliationStatus::AlreadyProcessed => "ZATEN_YUKLENDI",
        }
    }

    /// The single stored vocabulary of `reconciliation_queue.status` (V17, O-7).
    pub fn db_code(&self) -> &'static str {
        match self {
            ReconciliationStatus::PendingApproval => "PENDING_APPROVAL",
            ReconciliationStatus::Approved => "APPROVED",
            ReconciliationStatus::Unmatched => "UNMATCHED",
            ReconciliationStatus::Rejected => "REJECTED",
            ReconciliationStatus::AlreadyProcessed => "ALREADY_PROCESSED",
        }
    }

    pub fn from_db_code(code: &str) -> Self {
        match code {
            "APPROVED" => ReconciliationStatus::Approved,
            "UNMATCHED" => ReconciliationStatus::Unmatched,
            "REJECTED" => ReconciliationStatus::Rejected,
            "ALREADY_PROCESSED" => ReconciliationStatus::AlreadyProcessed,
            _ => ReconciliationStatus::PendingApproval,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BankTransactionItem {
    pub transaction_id: String,
    pub date: NaiveDate,
    pub amount: Decimal,
    pub currency: String,
    pub description: String,
    pub sender_name: Option<String>,
    pub sender_iban: Option<String>,
    pub reference_no: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ReconciliationMatch {
    pub match_id: String,
    #[serde(default)]
    pub site_id: String,
    pub transaction: BankTransactionItem,
    pub matched_unit_id: Option<String>,
    pub matched_block: Option<String>,
    pub matched_unit_number: Option<i32>,
    pub matched_resident_name: Option<String>,
    pub confidence_score: u8,
    pub matched_due_id: Option<String>,
    pub outstanding_balance: Option<Decimal>,
    pub amount_matches_balance: bool,
    pub status: ReconciliationStatus,
    pub status_code: String,
    pub notes: Option<String>,
    /// Unit a manager selected, overriding the automatic match when present.
    #[serde(default)]
    pub assigned_unit_id: Option<String>,
    /// Debtor role chosen together with `assigned_unit_id`.
    #[serde(default)]
    pub assigned_debtor_role: Option<DebtorType>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ParseBankStatementRequest {
    #[serde(default)]
    pub site_id: String,
    pub content: String,
    pub format: Option<BankStatementFormat>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ParseBankStatementResponse {
    pub site_id: String,
    pub total_transactions: usize,
    pub matched_count: usize,
    pub unmatched_count: usize,
    #[serde(default)]
    pub already_processed_count: usize,
    pub matches: Vec<ReconciliationMatch>,
    /// Statement entries that were not imported, with the reason. Previously
    /// such rows were dropped silently.
    #[serde(default)]
    pub skipped_entries: Vec<SkippedStatementEntry>,
}

/// A statement line or MT940 entry that was not turned into a transaction.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SkippedStatementEntry {
    /// 1-based line number in the uploaded content.
    pub line_number: usize,
    pub reason: String,
    pub content: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct ConfirmReconciliationRequest {
    #[serde(default)]
    pub site_id: String,
    pub match_ids: Vec<String>,
    /// Client matched rows are accepted for uploads that were parsed locally.
    /// The handler revalidates the site and unit before recording any payment.
    #[serde(default)]
    pub matches: Vec<ReconciliationMatch>,
    #[serde(default)]
    pub optional_message: Option<String>,
    #[serde(default)]
    pub remember_sender_iban: Option<bool>,
    /// Match ids explicitly approved for owner capital allocation by the manager.
    #[serde(default)]
    pub owner_capital_match_ids: Vec<String>,
    /// Debtor chosen by the manager for a transfer held for several open debtors
    /// (match id to `OWNER`, `TENANT`, or a specific person name/id).
    #[serde(default)]
    pub debtor_assignments: std::collections::HashMap<String, DebtorAssignment>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ConfirmReconciliationResponse {
    pub confirmed_count: usize,
    pub total_amount_cleared: Decimal,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub total_debt_applied: Option<Decimal>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub total_remaining_debt: Option<Decimal>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub total_advance_credited: Option<Decimal>,
    pub updated_unit_ids: Vec<String>,
    pub confirmed_matches: Vec<ReconciliationMatch>,
    #[serde(default)]
    pub message_sent: bool,
    #[serde(default)]
    pub notification_summary: Option<String>,
    #[serde(default)]
    pub remembered_ibans_count: usize,
}

/// Manager decision for a statement item that no automatic rule could match:
/// the unit it belongs to and which debtor paid.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AssignReconciliationMatchRequest {
    #[serde(default)]
    pub site_id: String,
    pub unit_id: String,
    /// `OWNER` or `TENANT`; any other value is rejected during deserialization.
    pub debtor_role: DebtorType,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RememberSenderIbanRequest {
    #[serde(default)]
    pub site_id: String,
    pub unit_id: String,
    pub sender_iban: String,
    #[serde(default)]
    pub sender_name: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RememberSenderIbanResponse {
    pub success: bool,
    pub unit_id: String,
    pub sender_iban: String,
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BankIncomingWebhookRequest {
    pub transaction_id: String,
    pub virtual_iban: String,
    pub amount: Decimal,
    #[serde(default)]
    pub currency: Option<String>,
    #[serde(default)]
    pub sender_name: Option<String>,
    #[serde(default)]
    pub sender_iban: Option<String>,
    #[serde(default)]
    pub description: Option<String>,
    #[serde(default)]
    pub value_date: Option<NaiveDate>,
    #[serde(default)]
    pub signature: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BankIncomingWebhookResponse {
    pub status: String,
    pub transaction_id: String,
    pub matched_unit_id: String,
    pub matched_block: String,
    pub matched_unit_number: i32,
    pub cleared_due_period: Option<String>,
    pub cleared_amount: Decimal,
    pub remaining_debt: Decimal,
    #[serde(default)]
    pub advance_payment: Decimal,
    pub receipt_id: String,
    pub message: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum PaymentMatchStatus {
    Pending,
    MatchedDebt,
    MatchedAdvance,
    PartiallyMatched,
}

impl PaymentMatchStatus {
    #[allow(dead_code)]
    pub fn as_str(&self) -> &'static str {
        match self {
            PaymentMatchStatus::Pending => "PENDING",
            PaymentMatchStatus::MatchedDebt => "MATCHED_DEBT",
            PaymentMatchStatus::MatchedAdvance => "MATCHED_ADVANCE",
            PaymentMatchStatus::PartiallyMatched => "PARTIALLY_MATCHED",
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HomeownerPaymentRecord {
    pub id: String,
    pub unit_id: String,
    pub block_id: String,
    pub unit_number: i32,
    pub homeowner_name: Option<String>,
    pub amount: Decimal,
    pub payment_method: PaymentChannel,
    pub reference_code: Option<String>,
    pub note: Option<String>,
    pub status: PaymentMatchStatus,
    pub cleared_debt_amount: Decimal,
    pub advance_credit_amount: Decimal,
    pub created_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RecordHomeownerPaymentRequest {
    pub unit_id: String,
    pub amount: Decimal,
    pub payment_method: PaymentChannel,
    #[serde(default)]
    pub reference_code: Option<String>,
    #[serde(default)]
    pub note: Option<String>,
    #[serde(default)]
    pub homeowner_name: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RecordHomeownerPaymentResponse {
    pub payment_id: String,
    pub unit_id: String,
    pub amount: Decimal,
    pub cleared_debt_amount: Decimal,
    pub advance_payment_amount: Decimal,
    pub remaining_debt: Decimal,
    pub total_unit_advance_balance: Decimal,
    pub status: PaymentMatchStatus,
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MatchAllPaymentsRequest {
    #[serde(default)]
    pub site_id: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MatchAllPaymentsResponse {
    pub total_payments_processed: usize,
    pub total_debt_cleared: Decimal,
    pub total_advance_credited: Decimal,
    pub matched_debts_count: usize,
    pub matched_advance_count: usize,
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RegisteredSenderIbanDto {
    pub sender_iban: String,
    pub formatted_iban: String,
    #[serde(default)]
    pub label: Option<String>,
    #[serde(default)]
    pub bank_name: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UnitMatchingCriteriaDto {
    pub unit_id: String,
    pub block: String,
    pub unit_number: i32,
    pub resident_name: String,
    pub virtual_iban: Option<String>,
    pub remembered_ibans: Vec<RegisteredSenderIbanDto>,
    pub registered_payer_names: Vec<String>,
    pub recommended_description: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AddSenderIbanRequest {
    pub sender_iban: String,
    #[serde(default)]
    pub label: Option<String>,
    #[serde(default)]
    pub bank_name: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UpdatePayerNamesRequest {
    pub payer_names: Vec<String>,
}
