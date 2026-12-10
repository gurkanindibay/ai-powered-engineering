//! Role permission descriptions and assignments.

use super::{Permission, Role};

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
                Permission::PeriodRead,
                Permission::PeriodReopenApprove,
                Permission::YearAuditSign,
                Permission::ExpenseApprove,
                Permission::AuditLogRead,
            ],
        }
    }
}
