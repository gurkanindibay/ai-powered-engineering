use chrono::{DateTime, NaiveDate, Utc};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};

mod person_api;
pub use person_api::*;

mod payments_phase2;
pub use payments_phase2::*;
mod payments_phase3;
pub use payments_phase3::*;

macro_rules! impl_sql_for_enum {
    ($t:ty) => {
        impl<'a> tokio_postgres::types::FromSql<'a> for $t {
            fn from_sql(
                ty: &tokio_postgres::types::Type,
                raw: &'a [u8],
            ) -> Result<Self, Box<dyn std::error::Error + Sync + Send>> {
                let s = <&str as tokio_postgres::types::FromSql>::from_sql(ty, raw)?;
                Ok(Self::from_str_loose(s))
            }

            fn accepts(ty: &tokio_postgres::types::Type) -> bool {
                <&str as tokio_postgres::types::FromSql>::accepts(ty)
            }
        }

        impl tokio_postgres::types::ToSql for $t {
            fn to_sql(
                &self,
                ty: &tokio_postgres::types::Type,
                out: &mut tokio_postgres::types::private::BytesMut,
            ) -> Result<tokio_postgres::types::IsNull, Box<dyn std::error::Error + Sync + Send>>
            {
                self.as_str().to_sql(ty, out)
            }

            fn accepts(ty: &tokio_postgres::types::Type) -> bool {
                <&str as tokio_postgres::types::ToSql>::accepts(ty)
            }

            tokio_postgres::types::to_sql_checked!();
        }
    };
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum Role {
    HomeOwner,
    HomeResident,
    SiteManager,
    SaasAdmin,
    /// Denetçi (KMK 41): read-only access to the books; approves large expenses.
    Auditor,
}

impl Role {
    pub fn as_str(&self) -> &'static str {
        match self {
            Role::HomeOwner => "HOME_OWNER",
            Role::HomeResident => "HOME_RESIDENT",
            Role::SiteManager => "SITE_MANAGER",
            Role::SaasAdmin => "SAAS_ADMIN",
            Role::Auditor => "AUDITOR",
        }
    }

    /// Parse a role without granting authority to unknown values.
    ///
    /// # Errors
    /// Returns an error for unrecognized or legacy role strings.
    pub fn parse(value: &str) -> Result<Self, String> {
        match value {
            "HOME_OWNER" => Ok(Self::HomeOwner),
            "HOME_RESIDENT" => Ok(Self::HomeResident),
            "SITE_MANAGER" => Ok(Self::SiteManager),
            "SAAS_ADMIN" => Ok(Self::SaasAdmin),
            "AUDITOR" => Ok(Self::Auditor),
            _ => Err("Unknown role".to_string()),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum Permission {
    UnitRead,
    UnitPay,
    UnitInviteCoResident,
    UnitManageHousehold,
    SiteManage,
    ResidentInviteSite,
    ResidentApprove,
    LedgerManageAll,
    AnnouncementBroadcast,
    TenantManage,
    PaymentRecordManual,
    PaymentReverse,
    BankAccountManage,
    ReconciliationConfirm,
    RoleGrant,
    AuditLogRead,
    AuditLogExport,
    SupportAccess,
    PlatformIntegrationConfigure,
    /// SPEC-009: read the books, reports, collections and analytics.
    FinanceRead,
    /// Review a closed billing month as the site's auditor.
    PeriodReview,
    /// View and decide reopen requests as the site's auditor.
    PeriodReopenApprove,
    /// SPEC-009: expenses, journal, dunning, plans, cases, leases, heat-share, KVKK settings.
    FinanceManage,
    /// SPEC-009: approve an expense invoice (four-eyes; the auditor above the limit).
    ExpenseApprove,
    /// SPEC-009: approve a waiver or write-off requested by someone else.
    AdjustmentApprove,
    /// SPEC-009: assembly meetings, votes and the decisions book.
    GovernanceManage,
    /// SPEC-009: a management company's portfolio of sites.
    PortfolioRead,
    /// Person module: read the site's owners and residents directory and unit history.
    PersonRead,
    /// Person module: register and edit people, households and contact details.
    PersonManage,
    /// Person module: change a login email (with step-up); identity, not contact data.
    PersonIdentityManage,
    /// Person module: move-in, move-out and ownership transfer.
    OccupancyManage,
    /// Person module: a unit's payer IBANs and payer names used for bank matching.
    UnitPaymentProfileManage,
    /// Person module: export the people directory (step-up, audited).
    PersonExport,
}

impl Permission {
    pub fn description(&self) -> &'static str {
        match self {
            Permission::UnitRead => "View unit dues and payment receipts",
            Permission::UnitPay => "Pay unit dues online (Credit Card / FAST)",
            Permission::UnitInviteCoResident => "Generate co-resident/family member invite link",
            Permission::UnitManageHousehold => "List and manage household members",
            Permission::SiteManage => "Manage site, blocks, units, and staff infrastructure",
            Permission::ResidentInviteSite => "Generate site-wide resident registration link",
            Permission::ResidentApprove => "Review and approve resident registration applications",
            Permission::LedgerManageAll => {
                "Manage dues liabilities and statutory delay penalties for all units"
            }
            Permission::AnnouncementBroadcast => {
                "Broadcast announcements and notifications to residents"
            }
            Permission::TenantManage => "Manage SaaS platform sites and subscriptions",
            Permission::PaymentRecordManual => "Record manual payments",
            Permission::PaymentReverse => "Reverse payments after step-up",
            Permission::BankAccountManage => "Manage site banking configuration",
            Permission::ReconciliationConfirm => "Confirm bank reconciliation",
            Permission::RoleGrant => "Manage role assignments",
            Permission::AuditLogRead => "Read scoped audit events",
            Permission::AuditLogExport => "Export scoped audit events",
            Permission::SupportAccess => "Request and approve support access",
            Permission::PlatformIntegrationConfigure => "Configure platform bank integration",
            Permission::FinanceRead => "Read the general ledger, reports, collections and analytics",
            Permission::PeriodReview => "Review closed billing months",
            Permission::PeriodReopenApprove => "Approve billing period reopen requests",
            Permission::FinanceManage => {
                "Manage expenses, journal entries, dunning, payment plans, collection cases and leases"
            }
            Permission::ExpenseApprove => "Approve expense invoices",
            Permission::AdjustmentApprove => "Approve penalty waivers and write-offs",
            Permission::GovernanceManage => "Manage assembly meetings and the decisions book",
            Permission::PortfolioRead => "View a management company's site portfolio",
            Permission::PersonRead => "View the owners and residents directory",
            Permission::PersonManage => "Register and edit people, households and contact details",
            Permission::PersonIdentityManage => "Change a resident's login email (step-up)",
            Permission::OccupancyManage => "Record move-in, move-out and ownership transfer",
            Permission::UnitPaymentProfileManage => "Manage a unit's payer IBANs and payer names",
            Permission::PersonExport => "Export the people directory (step-up, audited)",
        }
    }

    pub fn permissions_for_role(role: Role) -> Vec<Permission> {
        match role {
            Role::SaasAdmin => vec![
                Permission::TenantManage,
                Permission::AnnouncementBroadcast,
                Permission::RoleGrant,
                Permission::AuditLogRead,
                Permission::SupportAccess,
                Permission::PlatformIntegrationConfigure,
            ],
            Role::SiteManager => vec![
                Permission::UnitRead,
                Permission::PaymentRecordManual,
                Permission::PaymentReverse,
                Permission::BankAccountManage,
                Permission::ReconciliationConfirm,
                Permission::RoleGrant,
                Permission::AuditLogRead,
                Permission::AuditLogExport,
                Permission::SiteManage,
                Permission::ResidentInviteSite,
                Permission::ResidentApprove,
                Permission::LedgerManageAll,
                Permission::AnnouncementBroadcast,
                Permission::FinanceRead,
                Permission::FinanceManage,
                Permission::ExpenseApprove,
                Permission::AdjustmentApprove,
                Permission::GovernanceManage,
                Permission::PortfolioRead,
                Permission::PersonRead,
                Permission::PersonManage,
                Permission::PersonIdentityManage,
                Permission::OccupancyManage,
                Permission::UnitPaymentProfileManage,
                Permission::PersonExport,
            ],
            Role::HomeOwner => vec![
                Permission::UnitRead,
                Permission::UnitPay,
                Permission::UnitInviteCoResident,
                Permission::UnitManageHousehold,
                Permission::UnitPaymentProfileManage,
            ],
            Role::HomeResident => vec![Permission::UnitRead, Permission::UnitPay],
            Role::Auditor => vec![
                Permission::FinanceRead,
                Permission::PeriodReview,
                Permission::PeriodReopenApprove,
                Permission::ExpenseApprove,
                Permission::AuditLogRead,
            ],
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum DebtStatus {
    Pending,
    Overdue,
    Paid,
    /// Cancelled by an approved accrual correction (STORY-07-11). The row is kept
    /// as it was; it owes nothing and is never collected.
    Cancelled,
}

impl DebtStatus {
    /// Still to be collected: neither settled nor cancelled.
    pub fn is_collectable(self) -> bool {
        matches!(self, DebtStatus::Pending | DebtStatus::Overdue)
    }
}

#[derive(
    Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize, Default,
)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum DebtorType {
    #[default]
    Tenant,
    Owner,
}

impl DebtorType {
    pub fn as_str(&self) -> &'static str {
        match self {
            DebtorType::Tenant => "TENANT",
            DebtorType::Owner => "OWNER",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "OWNER" | "KAT_MALIKI" => DebtorType::Owner,
            _ => DebtorType::Tenant,
        }
    }
}

impl std::fmt::Display for DebtorType {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(DebtorType);

/// Manager assignment for a held transfer: either by debtor role or by specific person.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum DebtorAssignment {
    Role(DebtorType),
    PersonId(i64),
    Person(String),
}

impl From<DebtorType> for DebtorAssignment {
    fn from(role: DebtorType) -> Self {
        DebtorAssignment::Role(role)
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DevQuickUserItem {
    pub email: String,
    pub full_name: String,
    pub role: String,
    pub site_id: String,
    pub site_name: String,
}

#[derive(Debug, Deserialize)]
pub struct DevLoginRequest {
    pub email: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum ExpenseType {
    #[default]
    OperationalDues,
    CapitalDues,
}

impl ExpenseType {
    pub fn as_str(&self) -> &'static str {
        match self {
            ExpenseType::OperationalDues => "OPERATIONAL_DUES",
            ExpenseType::CapitalDues => "CAPITAL_DUES",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "CAPITAL_DUES" | "CAPITAL" | "DEMIRBAS" => ExpenseType::CapitalDues,
            _ => ExpenseType::OperationalDues,
        }
    }
}

impl std::fmt::Display for ExpenseType {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(ExpenseType);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum OccupancyStatus {
    #[default]
    OwnerOccupied,
    TenantOccupied,
    Vacant,
}

impl OccupancyStatus {
    pub fn as_str(&self) -> &'static str {
        match self {
            OccupancyStatus::OwnerOccupied => "OWNER_OCCUPIED",
            OccupancyStatus::TenantOccupied => "TENANT_OCCUPIED",
            OccupancyStatus::Vacant => "VACANT",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "TENANT_OCCUPIED" | "TENANT" => OccupancyStatus::TenantOccupied,
            "VACANT" => OccupancyStatus::Vacant,
            _ => OccupancyStatus::OwnerOccupied,
        }
    }
}

impl std::fmt::Display for OccupancyStatus {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(OccupancyStatus);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum DuesPeriodStatus {
    #[default]
    #[serde(rename = "OPEN", alias = "ACTIVE")]
    Active,
    Closed,
    Draft,
    Reopened,
    Locked,
}

impl DuesPeriodStatus {
    pub const fn is_open(self) -> bool {
        matches!(self, Self::Active | Self::Reopened)
    }

    pub fn transition(
        self,
        command: sitepulse_domain::domain::PeriodTransition,
    ) -> Result<Self, sitepulse_domain::domain::TransitionError> {
        use sitepulse_domain::domain::PeriodState;
        let state = match self {
            Self::Draft => PeriodState::Draft,
            Self::Active => PeriodState::Open,
            Self::Closed => PeriodState::Closed,
            Self::Reopened => PeriodState::Reopened,
            Self::Locked => PeriodState::Locked,
        };
        let next = state.transition(command)?;
        Ok(match next {
            PeriodState::Draft => Self::Draft,
            PeriodState::Open => Self::Active,
            PeriodState::Closed => Self::Closed,
            PeriodState::Reopened => Self::Reopened,
            PeriodState::Locked => Self::Locked,
        })
    }

    pub fn as_str(&self) -> &'static str {
        match self {
            DuesPeriodStatus::Active => "OPEN",
            DuesPeriodStatus::Closed => "CLOSED",
            DuesPeriodStatus::Draft => "DRAFT",
            DuesPeriodStatus::Reopened => "REOPENED",
            DuesPeriodStatus::Locked => "LOCKED",
        }
    }

    pub fn parse(s: &str) -> Option<Self> {
        match s.to_uppercase().as_str() {
            "CLOSED" => Some(DuesPeriodStatus::Closed),
            "DRAFT" => Some(DuesPeriodStatus::Draft),
            "REOPENED" => Some(DuesPeriodStatus::Reopened),
            "LOCKED" => Some(DuesPeriodStatus::Locked),
            "OPEN" | "ACTIVE" => Some(DuesPeriodStatus::Active),
            _ => None,
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        Self::parse(s).unwrap_or_else(|| {
            tracing::warn!("Unrecognized billing period status; using OPEN fallback");
            DuesPeriodStatus::Active
        })
    }
}

impl std::fmt::Display for DuesPeriodStatus {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(DuesPeriodStatus);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum SiteStatus {
    #[default]
    Active,
    Suspended,
    Deleted,
}

impl SiteStatus {
    pub fn as_str(&self) -> &'static str {
        match self {
            SiteStatus::Active => "ACTIVE",
            SiteStatus::Suspended => "SUSPENDED",
            SiteStatus::Deleted => "DELETED",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "SUSPENDED" => SiteStatus::Suspended,
            "DELETED" => SiteStatus::Deleted,
            _ => SiteStatus::Active,
        }
    }
}

impl std::fmt::Display for SiteStatus {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(SiteStatus);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum PlanType {
    #[default]
    Standard,
    Premium,
    Enterprise,
    Community,
}

impl PlanType {
    pub fn as_str(&self) -> &'static str {
        match self {
            PlanType::Standard => "STANDARD",
            PlanType::Premium => "PREMIUM",
            PlanType::Enterprise => "ENTERPRISE",
            PlanType::Community => "COMMUNITY",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "PREMIUM" => PlanType::Premium,
            "ENTERPRISE" | "PRO" => PlanType::Enterprise,
            "COMMUNITY" => PlanType::Community,
            _ => PlanType::Standard,
        }
    }
}

impl std::fmt::Display for PlanType {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(PlanType);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum AuthProvider {
    #[default]
    Local,
    Google,
    Hybrid,
}

impl AuthProvider {
    pub fn as_str(&self) -> &'static str {
        match self {
            AuthProvider::Local => "LOCAL",
            AuthProvider::Google => "GOOGLE",
            AuthProvider::Hybrid => "HYBRID",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "GOOGLE" => AuthProvider::Google,
            "HYBRID" => AuthProvider::Hybrid,
            _ => AuthProvider::Local,
        }
    }
}

impl std::fmt::Display for AuthProvider {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(AuthProvider);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum PaymentChannel {
    CreditCard,
    BankTransfer,
    BankStatement,
    Fast,
    Cash,
    #[default]
    ManualCash,
    VirtualIban,
    InterLedger,
    OnlinePayment,
    Other,
}

impl PaymentChannel {
    pub fn as_str(&self) -> &'static str {
        match self {
            PaymentChannel::CreditCard => "CREDIT_CARD",
            PaymentChannel::BankTransfer => "BANK_TRANSFER",
            PaymentChannel::BankStatement => "BANK_STATEMENT",
            PaymentChannel::Fast => "FAST",
            PaymentChannel::Cash => "CASH",
            PaymentChannel::ManualCash => "MANUAL_CASH",
            PaymentChannel::VirtualIban => "VIRTUAL_IBAN",
            PaymentChannel::InterLedger => "INTER_LEDGER",
            PaymentChannel::OnlinePayment => "ONLINE_PAYMENT",
            PaymentChannel::Other => "OTHER",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        let u = s.to_uppercase();
        if u.contains("CARD") || u.contains("KART") || u.contains("POS") {
            PaymentChannel::CreditCard
        } else if u.contains("VIBAN") || u.contains("VIRTUAL") {
            PaymentChannel::VirtualIban
        } else if u.contains("FAST") {
            PaymentChannel::Fast
        } else if u.contains("INTER_LEDGER") {
            PaymentChannel::InterLedger
        } else if u.contains("STATEMENT") || u.contains("EKSTRE") {
            PaymentChannel::BankStatement
        } else if u.contains("ONLINE") {
            PaymentChannel::OnlinePayment
        } else if u.contains("BANK")
            || u.contains("HAVALE")
            || u.contains("EFT")
            || u.contains("TRANSFER")
        {
            PaymentChannel::BankTransfer
        } else if u.contains("MANUAL") {
            PaymentChannel::ManualCash
        } else if u.contains("CASH") || u.contains("NAKIT") {
            PaymentChannel::Cash
        } else {
            PaymentChannel::Other
        }
    }
}

impl std::fmt::Display for PaymentChannel {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(PaymentChannel);

pub type PaymentMethod = PaymentChannel;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum SettlementStatus {
    #[default]
    Settled,
    Pending,
    Unmatched,
    Reversed,
}

impl SettlementStatus {
    pub fn as_str(&self) -> &'static str {
        match self {
            SettlementStatus::Settled => "SETTLED",
            SettlementStatus::Pending => "PENDING",
            SettlementStatus::Unmatched => "UNMATCHED",
            SettlementStatus::Reversed => "REVERSED",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "PENDING" => SettlementStatus::Pending,
            "UNMATCHED" => SettlementStatus::Unmatched,
            "REVERSED" => SettlementStatus::Reversed,
            _ => SettlementStatus::Settled,
        }
    }
}

impl std::fmt::Display for SettlementStatus {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(SettlementStatus);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum RegistrationStatus {
    #[default]
    Pending,
    Approved,
    Rejected,
}

impl RegistrationStatus {
    pub fn as_str(&self) -> &'static str {
        match self {
            RegistrationStatus::Pending => "PENDING",
            RegistrationStatus::Approved => "APPROVED",
            RegistrationStatus::Rejected => "REJECTED",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "APPROVED" => RegistrationStatus::Approved,
            "REJECTED" => RegistrationStatus::Rejected,
            _ => RegistrationStatus::Pending,
        }
    }
}

impl std::fmt::Display for RegistrationStatus {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(RegistrationStatus);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum CapitalProjectStatus {
    #[default]
    Active,
    Completed,
    Cancelled,
    Draft,
}

impl CapitalProjectStatus {
    pub fn as_str(&self) -> &'static str {
        match self {
            CapitalProjectStatus::Active => "ACTIVE",
            CapitalProjectStatus::Completed => "COMPLETED",
            CapitalProjectStatus::Cancelled => "CANCELLED",
            CapitalProjectStatus::Draft => "DRAFT",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "COMPLETED" => CapitalProjectStatus::Completed,
            "CANCELLED" => CapitalProjectStatus::Cancelled,
            "DRAFT" => CapitalProjectStatus::Draft,
            _ => CapitalProjectStatus::Active,
        }
    }
}

impl std::fmt::Display for CapitalProjectStatus {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(CapitalProjectStatus);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum DisbursementMethod {
    #[default]
    BankTransfer,
    Fast,
    Cash,
    Check,
}

impl DisbursementMethod {
    pub fn as_str(&self) -> &'static str {
        match self {
            DisbursementMethod::BankTransfer => "BANK_TRANSFER",
            DisbursementMethod::Fast => "FAST",
            DisbursementMethod::Cash => "CASH",
            DisbursementMethod::Check => "CHECK",
        }
    }

    pub fn from_str_loose(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "FAST" => DisbursementMethod::Fast,
            "CASH" => DisbursementMethod::Cash,
            "CHECK" => DisbursementMethod::Check,
            _ => DisbursementMethod::BankTransfer,
        }
    }
}

impl std::fmt::Display for DisbursementMethod {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.as_str())
    }
}

impl_sql_for_enum!(DisbursementMethod);

mod dues;
pub use dues::*;
mod occupancy;
pub use occupancy::*;
mod bank_reconciliation;
pub use bank_reconciliation::*;
mod payments_admin;
pub use payments_admin::*;
