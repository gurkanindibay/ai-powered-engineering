use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};

/// Maps a user to a site with an explicit role (supports multi-site accountants, RL-1).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UserSiteRoleRecord {
    pub user_id: String,
    pub site_id: String,
    pub role: Role,
}

/// Time-limited, per-case contact access grant for an accountant (RL-4).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AccountantContactGrant {
    pub id: String,
    pub site_id: String,
    pub accountant_id: String,
    pub case_id: i64,
    pub granted_by: String,
    pub reason: String,
    pub valid_from: DateTime<Utc>,
    pub expires_at: DateTime<Utc>,
    pub revoked_at: Option<DateTime<Utc>>,
    pub revoked_by: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum Role {
    HomeOwner,
    HomeResident,
    SiteManager,
    SaasAdmin,
    /// Denetçi (KMK 41): read-only access to the books; approves large expenses and period reopens.
    Auditor,
    /// Muhasebeci (RL-1): external or internal accountant closing periods and years across assigned sites.
    Accountant,
}

impl Role {
    pub fn as_str(&self) -> &'static str {
        match self {
            Role::HomeOwner => "HOME_OWNER",
            Role::HomeResident => "HOME_RESIDENT",
            Role::SiteManager => "SITE_MANAGER",
            Role::SaasAdmin => "SAAS_ADMIN",
            Role::Auditor => "AUDITOR",
            Role::Accountant => "ACCOUNTANT",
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
            "ACCOUNTANT" => Ok(Self::Accountant),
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
    /// Decide payment reassignments after step-up without granting direct reversal.
    PaymentReassignmentApprove,
    BankAccountManage,
    ReconciliationConfirm,
    RoleGrant,
    AuditLogRead,
    AuditLogExport,
    SupportAccess,
    PlatformIntegrationConfigure,
    /// SPEC-009: read the books, reports, collections and analytics.
    FinanceRead,
    /// RL-1: export financial reports and packs.
    FinanceExport,
    /// RL-1: close billing periods and fiscal years.
    PeriodClose,
    /// RL-1: post prior-period adjustments and accrual corrections.
    AdjustmentPost,
    /// Review a closed billing month as the site's auditor.
    PeriodReview,
    /// RL-2/RL-3: read billing periods and snapshots.
    PeriodRead,
    /// RL-2: approve or reject billing period reopen requests.
    PeriodReopenApprove,
    /// RL-2: sign fiscal year audit reports.
    YearAuditSign,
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
            Permission::PaymentReassignmentApprove => "Approve payment reassignments after step-up",
            Permission::BankAccountManage => "Manage site banking configuration",
            Permission::ReconciliationConfirm => "Confirm bank reconciliation",
            Permission::RoleGrant => "Manage role assignments",
            Permission::AuditLogRead => "Read scoped audit events",
            Permission::AuditLogExport => "Export scoped audit events",
            Permission::SupportAccess => "Request and approve support access",
            Permission::PlatformIntegrationConfigure => "Configure platform bank integration",
            Permission::FinanceRead => "Read the general ledger, reports, collections and analytics",
            Permission::FinanceExport => "Export financial reports and closing packs",
            Permission::PeriodClose => "Close billing periods and fiscal years",
            Permission::AdjustmentPost => "Post prior-period adjustments and corrections",
            Permission::PeriodReview => "Review closed billing months",
            Permission::PeriodRead => "Read billing periods",
            Permission::PeriodReopenApprove => "Approve billing period reopen requests",
            Permission::YearAuditSign => "Sign fiscal year audits",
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
                Permission::PaymentReassignmentApprove,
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
                Permission::FinanceExport,
                Permission::PeriodClose,
                Permission::AdjustmentPost,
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
                Permission::PeriodRead,
                Permission::PeriodReopenApprove,
                Permission::YearAuditSign,
                Permission::ExpenseApprove,
                Permission::AuditLogRead,
            ],
            Role::Accountant => vec![
                Permission::PaymentReassignmentApprove,
                Permission::FinanceRead,
                Permission::FinanceExport,
                Permission::PeriodClose,
                Permission::AdjustmentPost,
                Permission::ReconciliationConfirm,
                Permission::AdjustmentApprove,
                Permission::PersonRead,
            ],
        }
    }
}
