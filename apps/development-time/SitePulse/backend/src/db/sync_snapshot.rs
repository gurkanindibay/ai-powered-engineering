//! Pure DB-loaded boot snapshot container (decoupled from `AppStateInner`).

use std::collections::HashMap;

use chrono::{DateTime, Utc};
use rust_decimal::Decimal;

use crate::domain::accrual_schedule::AccrualSchedule;
use crate::models::{
    BlockDto, CapitalContractorDisbursement, CapitalProject, DuesLiability, DuesPeriod,
    DuesPeriodReopenRequest, DuesPeriodSnapshot, HomeownerPaymentRecord, IndependentUnit,
    JointLiabilityOwner, OccupancyHistoryItem, PaymentEntry, PaymentReceipt,
    PendingRegistrationResponse, ReconciliationMatch, Site, SiteInviteTokenRecord,
    UnitInviteLinkResponse, UnitMemberDto, User,
};

#[derive(Default)]
pub struct DbLoadedSnapshot {
    pub sites: Vec<Site>,
    pub site_accrual_schedules: HashMap<String, AccrualSchedule>,
    pub site_modes: HashMap<String, crate::models::SiteModeState>,
    pub users: Vec<User>,
    pub units: Vec<IndependentUnit>,
    pub unit_payer_names: HashMap<String, Vec<String>>,
    pub blocks: Vec<BlockDto>,
    pub dues: Vec<DuesLiability>,
    pub dues_created_at: HashMap<String, DateTime<Utc>>,
    pub dues_source_period: HashMap<String, String>,
    pub joint_liability_owners: HashMap<String, Vec<JointLiabilityOwner>>,
    pub dues_periods: Vec<DuesPeriod>,
    pub fiscal_years: Vec<crate::models::FiscalYearRecord>,
    pub openings: Vec<crate::models::SiteOpening>,
    pub fiscal_year_snapshots: Vec<crate::models::FiscalYearSnapshot>,
    pub fiscal_year_audit_reports: Vec<crate::models::FiscalYearAuditReport>,
    pub fiscal_year_assembly_decisions: Vec<crate::models::FiscalYearAssemblyDecision>,
    pub management_terms: Vec<crate::models::ManagementTermRecord>,
    pub audit_board_unanimity_sites: std::collections::HashSet<String>,
    pub dues_period_snapshots: Vec<DuesPeriodSnapshot>,
    pub dues_period_reviews: Vec<crate::models::DuesPeriodReviewRecord>,
    pub dues_period_review_votes: Vec<crate::models::DuesPeriodReviewVote>,
    pub auditor_review_intervals: HashMap<String, u8>,
    pub dues_period_reopen_requests: Vec<DuesPeriodReopenRequest>,
    pub payment_entries: Vec<PaymentEntry>,
    pub homeowner_payments: Vec<HomeownerPaymentRecord>,
    pub payment_receipts: Vec<PaymentReceipt>,
    pub capital_projects: Vec<CapitalProject>,
    pub capital_due_links: std::collections::HashMap<String, String>,
    pub capital_disbursements: Vec<CapitalContractorDisbursement>,
    pub pending_registrations: Vec<PendingRegistrationResponse>,
    pub unit_members: HashMap<String, Vec<UnitMemberDto>>,
    pub unit_occupancies: HashMap<String, Vec<OccupancyHistoryItem>>,
    pub site_invite_tokens: HashMap<String, SiteInviteTokenRecord>,
    pub unit_invite_tokens: HashMap<String, UnitInviteLinkResponse>,
    pub advance_balances: Vec<(String, String, Decimal)>,
    pub held_advances: Vec<(String, String, String, Decimal)>,
    pub pending_exit_advance_reservations: HashMap<(String, String), Decimal>,
    pub payment_idempotency: HashMap<(String, String), i64>,
    pub reconciliation_queue: Vec<ReconciliationMatch>,
}

/// Replaces the element with the same id, or appends it. One copy per id.
pub(crate) fn upsert_by_id<T>(items: &mut Vec<T>, item: T, id: impl Fn(&T) -> &String) {
    let key = id(&item).clone();
    if let Some(pos) = items.iter().position(|x| *id(x) == key) {
        items[pos] = item;
    } else {
        items.push(item);
    }
}
