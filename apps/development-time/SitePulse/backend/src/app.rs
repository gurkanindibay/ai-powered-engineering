//! The single source of truth for registered method/template policies.
use crate::models::Permission::*;
use crate::{
    audit, auth, authorization, handlers, profile_switching, security,
    state::{self, AppState},
};
use authorization::RoutePolicy::{
    self, DevPublic, Development, Public, Require, RequireAny, SelfOnly,
};
use axum::{
    extract::Request,
    http::{header, HeaderName, HeaderValue, Method, StatusCode},
    middleware::{self, Next},
    response::{IntoResponse, Response},
    routing::{delete, get, patch, post, put},
    Router,
};
use tower_http::cors::{AllowOrigin, CorsLayer};

pub struct RouteSpec {
    pub method: &'static str,
    pub path: &'static str,
    pub policy: RoutePolicy,
}

/// Finds the route policy, including private E2E control routes when compiled and enabled.
pub fn route_policy(method: &str, path: &str) -> Option<RoutePolicy> {
    let policy = ROUTES
        .iter()
        .find(|route| {
            route.path == path
                && (route.method.eq_ignore_ascii_case(method)
                    || method == "HEAD" && route.method == "get")
        })
        .map(|route| route.policy);
    if policy.is_some() {
        return policy;
    }
    #[cfg(feature = "e2e")]
    if crate::e2e_clock::validate_e2e_configuration().unwrap_or(false) {
        if let Some(policy) = e2e_route_policy(method, path) {
            return Some(policy);
        }
    }
    None
}

/// Policies for the private E2E routes: the clock endpoint is readable (`GET`, used
/// by the PM Workbench Time Machine) and writable (`POST`); reloading state is POST only.
#[cfg(feature = "e2e")]
pub fn e2e_route_policy(method: &str, path: &str) -> Option<RoutePolicy> {
    let is_clock = path == "/__e2e/clock" || path == "/api/e2e/clock";
    let is_reload = path == "/api/e2e/reload-state" || path == "/__e2e/reload-state";
    let is_get = method.eq_ignore_ascii_case("GET");
    let is_post = method.eq_ignore_ascii_case("POST");
    if (is_clock && (is_get || is_post)) || (is_reload && is_post) {
        return Some(Public);
    }
    None
}
macro_rules! routes {
    ($( $method:ident $path:literal => $handler:path, $policy:expr; )*) => {
        pub const ROUTES:&[RouteSpec]=&[$(RouteSpec{method:stringify!($method),path:$path,policy:$policy}),*];
        fn registered_routes(dev_routes: bool)->Router<AppState>{
            let mut app=Router::new();
            $(if !matches!($policy, Development | DevPublic) || dev_routes { app = app.route($path, $method($handler)); })*
            app
        }
    }
}
routes! {
    post "/api/v1/saas/platform-roles" => authorization::assign_platform_role, Require(TenantManage);
    post "/api/v1/saas/accountants/assignments" => handlers::saas_assign_accountant, Require(TenantManage);
    delete "/api/v1/saas/accountants/assignments" => handlers::saas_unassign_accountant, Require(TenantManage);
    post "/api/v1/auth/link-google" => security::link_google, SelfOnly;
    get "/api/v1/auth/sites" => profile_switching::list_assigned_sites, SelfOnly;
    get "/api/v1/accountant/board" => handlers::get_accountant_board, SelfOnly;
    post "/api/v1/accountant/contact-access-requests" => handlers::request_accountant_contact_access, SelfOnly;
    post "/api/v1/auth/switch-site" => profile_switching::switch_site, SelfOnly;
    get "/api/v1/auth/profiles" => profile_switching::list_profiles, SelfOnly;
    get "/api/v1/auth/past-units" => profile_switching::list_past_units, SelfOnly;
    post "/api/v1/auth/switch-profile" => profile_switching::switch_profile, SelfOnly;
    get "/api/v1/site-admin/professionals" => handlers::list_site_professionals, Require(SiteManage);
    post "/api/v1/site-admin/professionals" => handlers::invite_site_professional, Require(RoleGrant);
    post "/api/v1/site-admin/professionals/{user_id}/{role}/resend" => handlers::resend_site_professional, Require(RoleGrant);
    delete "/api/v1/site-admin/professionals/{user_id}/{role}" => handlers::remove_site_professional, Require(RoleGrant);
    put "/api/v1/site-admin/professionals/{user_id}/agreement" => handlers::record_site_agreement, Require(RoleGrant);
    get "/api/v1/saas/sites/{site_id}/professionals" => handlers::saas_list_professionals, Require(TenantManage);
    post "/api/v1/saas/sites/{site_id}/professionals" => handlers::saas_invite_professional, Require(TenantManage);
    post "/api/v1/saas/sites/{site_id}/professionals/{user_id}/{role}/resend" => handlers::saas_resend_professional, Require(TenantManage);
    delete "/api/v1/saas/sites/{site_id}/professionals/{user_id}/{role}" => handlers::saas_remove_professional, Require(TenantManage);
    put "/api/v1/saas/sites/{site_id}/professionals/{user_id}/agreement" => handlers::saas_record_agreement, Require(TenantManage);
    post "/api/v1/site-admin/roles" => authorization::assign_role, Require(RoleGrant);
    post "/api/v1/site-admin/accountants" => handlers::assign_site_accountant, Require(RoleGrant);
    delete "/api/v1/site-admin/accountants/{user_id}" => handlers::unassign_site_accountant, Require(RoleGrant);
    get "/health" => handlers::health_check, Public;
    get "/api/v1/health" => handlers::health_check, Public;
    get "/ready" => handlers::readiness_check, Public;
    get "/api/v1/ready" => handlers::readiness_check, Public;
    get "/api-docs/openapi.json" => handlers::openapi_spec, Public;
    get "/api/v1/openapi.json" => handlers::openapi_spec, Public;
    get "/openapi.json" => handlers::openapi_spec, Public;
    get "/swagger-ui" => handlers::swagger_ui, Public;
    get "/swagger-ui/" => handlers::swagger_ui, Public;
    get "/swagger-ui/index.html" => handlers::swagger_ui, Public;
    get "/docs" => handlers::swagger_ui, Public;
    get "/scalar" => handlers::scalar_ui, Public;
    get "/api/v1/residents/{unit_id}/dashboard" => handlers::get_resident_dashboard, Require(UnitRead);
    post "/api/v1/auth/login" => handlers::login_password, Public;
    post "/api/v1/auth/google" => handlers::login_google, Public;
    post "/api/v1/auth/register" => handlers::register_password, Public;
    post "/api/v1/auth/change-password" => handlers::change_password, SelfOnly;
    post "/api/v1/auth/forgot-password" => handlers::request_password_reset, Public;
    post "/api/v1/auth/reset-password" => handlers::reset_password, Public;
    post "/api/v1/auth/activate" => handlers::activate_account, Public;
    post "/api/v1/auth/confirm-email" => handlers::confirm_email_change, Public;
    get "/api/v1/auth/me" => handlers::get_profile, SelfOnly;
    get "/api/v1/saas/sites" => handlers::get_all_sites, Require(TenantManage);
    post "/api/v1/saas/sites" => handlers::register_site, Require(TenantManage);
    put "/api/v1/saas/sites/{id}" => handlers::update_site, Require(TenantManage);
    delete "/api/v1/saas/sites/{id}" => handlers::delete_site, Require(TenantManage);
    post "/api/v1/saas/sites/{id}/reset-admin-password" => handlers::reset_site_admin_password, Require(TenantManage);
    get "/api/v1/saas/stats" => handlers::get_saas_stats, Require(TenantManage);
    get "/api/v1/site-admin/home-owners" => handlers::get_home_owners, Require(PersonRead);
    post "/api/v1/site-admin/home-owners" => handlers::register_home_owner, Require(PersonManage);
    put "/api/v1/site-admin/home-owners/{id}" => handlers::update_home_owner, Require(PersonManage);
    delete "/api/v1/site-admin/home-owners/{id}" => handlers::delete_home_owner, Require(PersonManage);
    post "/api/v1/site-admin/home-owners/{id}/resend-activation" => handlers::resend_activation, Require(PersonManage);
    get "/api/v1/site-admin/persons" => handlers::list_persons, Require(PersonRead);
    get "/api/v1/site-admin/persons/search" => handlers::search_people, Require(PersonRead);
    post "/api/v1/site-admin/persons" => handlers::create_person, Require(PersonManage);
    get "/api/v1/site-admin/persons/{person_id}/card" => handlers::get_person_card, Require(PersonRead);
    patch "/api/v1/site-admin/persons/{person_id}" => handlers::update_person, Require(PersonManage);
    post "/api/v1/site-admin/persons/{person_id}/login" => handlers::open_person_login, Require(PersonManage);
    delete "/api/v1/site-admin/persons/{person_id}/login" => handlers::remove_person_login, Require(PersonManage);
    get "/api/v1/site-admin/persons/export" => handlers::export_persons, Require(PersonExport);
    get "/api/v1/site-admin/persons/{person_id}" => handlers::get_person_profile, Require(PersonRead);
    post "/api/v1/site-admin/persons/duplicate-check" => handlers::check_person_duplicates, Require(PersonRead);
    post "/api/v1/site-admin/persons/import" => handlers::import_persons, Require(PersonManage);
    put "/api/v1/site-admin/persons/{person_id}/national-id" => handlers::set_person_national_id, Require(PersonIdentityManage);
    post "/api/v1/site-admin/persons/{person_id}/merge" => handlers::merge_person, Require(PersonManage);
    put "/api/v1/site-admin/persons/{person_id}/preferences" => handlers::update_person_preferences, Require(PersonManage);
    put "/api/v1/site-admin/units/{id}/responsible-contact" => handlers::select_responsible_contact, Require(PersonManage);
    post "/api/v1/site-admin/units/{id}/move-out" => handlers::move_out_resident, Require(OccupancyManage);
    post "/api/v1/site-admin/units/{id}/move-in" => handlers::move_in_resident, Require(OccupancyManage);
    post "/api/v1/site-admin/units/{id}/occupancy-transitions" => handlers::apply_occupancy_transition, Require(OccupancyManage);
    post "/api/v1/site-admin/units/{unit_id}/advance-exit-settlements" => handlers::create_advance_exit_settlement, RequireAny(&[OccupancyManage, FinanceManage]);
    get "/api/v1/site-admin/advance-exit-settlements" => handlers::list_advance_exit_settlements, RequireAny(&[FinanceManage, AdjustmentApprove]);
    post "/api/v1/site-admin/advance-exit-settlements/{id}/decide" => handlers::decide_advance_exit_settlement, RequireAny(&[FinanceManage, AdjustmentApprove]);
    get "/api/v1/site-admin/units/{unit_id}/sale-clearance" => handlers::get_sale_clearance, RequireAny(&[OccupancyManage, FinanceManage]);
    post "/api/v1/site-admin/units/{unit_id}/seller-pays-overrides" => handlers::create_seller_pays_override, RequireAny(&[OccupancyManage, FinanceManage]);
    get "/api/v1/site-admin/seller-pays-overrides" => handlers::list_seller_pays_overrides, Require(FinanceManage);
    post "/api/v1/site-admin/seller-pays-overrides/{id}/decide" => handlers::decide_seller_pays_override, Require(FinanceManage);
    put "/api/v1/site-admin/proration-policy" => handlers::set_proration_policy, Require(SiteManage);
    get "/api/v1/site-admin/proration-policy" => handlers::get_proration_policy, Require(SiteManage);
    get "/api/v1/site-admin/units/{id}/occupancy-state" => handlers::get_unit_occupancy_state, Require(PersonRead);
    get "/api/v1/site-admin/units/{id}/occupancy-history" => handlers::get_unit_occupancy_history, Require(PersonRead);
    get "/api/v1/site-admin/house-types" => handlers::get_house_types, Require(SiteManage);
    post "/api/v1/site-admin/house-types" => handlers::create_house_type, Require(SiteManage);
    put "/api/v1/site-admin/house-types/{id}" => handlers::update_house_type, Require(SiteManage);
    delete "/api/v1/site-admin/house-types/{id}" => handlers::delete_house_type, Require(SiteManage);
    get "/api/v1/site-admin/blocks" => handlers::get_blocks, Require(SiteManage);
    post "/api/v1/site-admin/blocks" => handlers::create_block, Require(SiteManage);
    get "/api/v1/site-admin/units" => handlers::get_units, Require(SiteManage);
    post "/api/v1/site-admin/units" => handlers::create_units, Require(SiteManage);
    get "/api/v1/registration/invite-link" => handlers::generate_registration_link, Require(ResidentInviteSite);
    post "/api/v1/registration/submit/{slug}" => handlers::submit_self_registration, Public;
    post "/api/v1/public/invitations/check" => handlers::check_invitation, Public;
    get "/api/v1/registration/pending" => handlers::get_pending_registrations, Require(ResidentApprove);
    get "/api/v1/registration/history" => handlers::get_registration_history, Require(ResidentApprove);
    post "/api/v1/registration/approve/{id}" => handlers::approve_registration, Require(ResidentApprove);
    post "/api/v1/registration/reject/{id}" => handlers::reject_registration, Require(ResidentApprove);
    get "/api/v1/home-residents/invite-link/{unit_id}" => handlers::generate_unit_invite_link, Require(UnitInviteCoResident);
    post "/api/v1/home-residents/register" => handlers::register_home_resident, Public;
    get "/api/v1/home-residents/members/{unit_id}" => handlers::get_unit_members, RequireAny(&[UnitManageHousehold, PersonManage]);
    post "/api/v1/home-residents/members/{unit_id}" => handlers::add_unit_member, RequireAny(&[UnitManageHousehold, PersonManage]);
    delete "/api/v1/home-residents/members/{unit_id}/{resident_id}" => handlers::delete_unit_member, RequireAny(&[UnitManageHousehold, PersonManage]);
    put "/api/v1/home-residents/members/{unit_id}/{resident_id}" => handlers::update_unit_member, RequireAny(&[UnitManageHousehold, PersonManage]);
    post "/api/v1/bank/statements/parse" => handlers::parse_bank_statement, Require(ReconciliationConfirm);
    get "/api/v1/bank/statements/reconciliation-queue" => handlers::get_reconciliation_queue, Require(ReconciliationConfirm);
    post "/api/v1/bank/statements/reconciliation-queue" => handlers::stage_reconciliation_queue, Require(ReconciliationConfirm);
    post "/api/v1/bank/statements/payer-preview" => handlers::preview_statement_payers, Require(ReconciliationConfirm);
    get "/api/v1/bank/statements/debt-quote" => handlers::get_reconciliation_debt_quote, Require(ReconciliationConfirm);
    post "/api/v1/bank/statements/confirm-reconciliation" => handlers::confirm_reconciliation, Require(ReconciliationConfirm);
    post "/api/v1/bank/statements/reconciliation-queue/{match_id}/assign" => handlers::assign_reconciliation_match, Require(ReconciliationConfirm);
    post "/api/v1/bank/statements/reconciliation-queue/{match_id}/reject" => handlers::reject_reconciliation_match, Require(ReconciliationConfirm);
    get "/api/v1/site-admin/banks" => handlers::list_supported_banks, Public;
    get "/api/v1/site-admin/bank-account/{site_id}" => handlers::get_site_bank_account, Require(BankAccountManage);
    post "/api/v1/site-admin/bank-account/{site_id}" => handlers::configure_site_bank_account, Require(BankAccountManage);
    get "/api/v1/units/{id}/virtual-iban" => handlers::get_or_allocate_virtual_iban, Require(UnitRead);
    post "/api/v1/units/{id}/virtual-iban" => handlers::get_or_allocate_virtual_iban, Require(UnitRead);
    get "/api/v1/bank/kuveyt-turk/status" => handlers::get_kuveyt_turk_status, RequireAny(&[BankAccountManage, PlatformIntegrationConfigure]);
    post "/api/v1/bank/kuveyt-turk/configure" => handlers::configure_kuveyt_turk, Require(PlatformIntegrationConfigure);
    post "/api/v1/bank/kuveyt-turk/test-connection" => handlers::test_kuveyt_turk_connection, Require(PlatformIntegrationConfigure);
    post "/api/v1/bank/webhook/incoming-transfer" => handlers::handle_bank_incoming_webhook, Public;
    post "/api/v1/bank/remembered-ibans" => handlers::remember_sender_iban, Require(ReconciliationConfirm);
    get "/api/v1/residents/{unit_id}/matching-criteria" => handlers::get_unit_matching_criteria, Require(UnitRead);
    post "/api/v1/residents/{unit_id}/matching-criteria/ibans" => handlers::add_unit_sender_iban, Require(UnitPaymentProfileManage);
    delete "/api/v1/residents/{unit_id}/matching-criteria/ibans/{sender_iban}" => handlers::delete_unit_sender_iban, Require(UnitPaymentProfileManage);
    put "/api/v1/residents/{unit_id}/matching-criteria/payer-names" => handlers::update_unit_payer_names, Require(UnitPaymentProfileManage);
    get "/api/v1/dues/periods" => handlers::list_dues_periods, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose, PeriodRead]);
    post "/api/v1/dues/periods" => handlers::create_dues_period, Require(LedgerManageAll);
    get "/api/v1/dues/periods/{period_id}/summary" => handlers::billing_period_summary, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose, PeriodRead]);
    get "/api/v1/dues/periods/{period_id}/collection" => handlers::billing_period_collection, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose, PeriodRead]);
    get "/api/v1/dues/periods/{period_id}/snapshots" => handlers::billing_period_snapshots, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose, PeriodRead]);
    get "/api/v1/dues/periods/{period_id}/closing-pack" => handlers::billing_period_closing_pack, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose, PeriodRead]);
    get "/api/v1/dues/close-checks" => handlers::billing_period_close_checks, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose]);
    post "/api/v1/dues/periods/{period_id}/close" => handlers::close_billing_period, Require(PeriodClose);
    post "/api/v1/dues/periods/{period_id}/review" => handlers::review_billing_period, Require(PeriodReview);
    post "/api/v1/dues/periods/{period_id}/close-through" => handlers::close_billing_periods_through, Require(PeriodClose);
    post "/api/v1/dues/periods/{period_id}/reopen" => handlers::request_billing_period_reopen, RequireAny(&[LedgerManageAll, PeriodClose]);
    post "/api/v1/dues/periods/{period_id}/reopen-with-later-months" => handlers::request_billing_period_reopen_with_later, RequireAny(&[LedgerManageAll, PeriodClose]);
    get "/api/v1/dues/periods/{period_id}/reopen-impact" => handlers::billing_period_reopen_impact, RequireAny(&[LedgerManageAll, PeriodClose, PeriodReopenApprove]);
    get "/api/v1/dues/period-reopen-requests" => handlers::list_billing_period_reopen_requests, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose, PeriodReopenApprove]);
    post "/api/v1/dues/period-reopen-requests/{request_id}/decide" => handlers::decide_billing_period_reopen, RequireAny(&[LedgerManageAll, PeriodReopenApprove]);
    post "/api/v1/dues/period-reopen-requests/{request_id}/withdraw" => handlers::withdraw_billing_period_reopen, RequireAny(&[LedgerManageAll, PeriodClose]);
    post "/api/v1/dues/accrue-period" => handlers::accrue_monthly_dues, Require(LedgerManageAll);
    get "/api/v1/dues/accrual-runs" => handlers::list_accrual_runs, Require(LedgerManageAll);
    post "/api/v1/payments/record" => handlers::record_homeowner_payment, Require(PaymentRecordManual);
    post "/api/v1/payments/match-all" => handlers::match_all_homeowner_payments, Require(PaymentRecordManual);
    get "/api/v1/payments/homeowner-records" => handlers::get_homeowner_payments, Require(LedgerManageAll);
    get "/api/v1/payments/stream" => handlers::get_payment_stream, RequireAny(&[LedgerManageAll, FinanceRead]);
    get "/api/v1/payments/debt-aging" => handlers::get_debt_aging_report, Require(LedgerManageAll);
    post "/api/v1/payments/record-manual" => handlers::record_manual_payment, Require(PaymentRecordManual);
    post "/api/v1/payments/record-manual/preview" => handlers::preview_manual_payment, Require(PaymentRecordManual);
    post "/api/v1/payments/inter-ledger-transfer" => handlers::inter_ledger_transfer, Require(LedgerManageAll);
    post "/api/v1/payments/reverse" => handlers::reverse_payment, Require(PaymentReverse);
    post "/api/v1/payments/reassignments/preview" => handlers::preview_payment_reassignment, Require(PaymentReverse);
    post "/api/v1/payments/reassignments" => handlers::request_payment_reassignment, Require(PaymentReverse);
    post "/api/v1/payments/reassignments/{id}/decide" => handlers::decide_payment_reassignment, Require(PaymentReassignmentApprove);
    // The queue uses the non-sensitive permission to avoid step-up on a read.
    // The handler checks PaymentReassignmentApprove and decisions require step-up.
    get "/api/v1/payments/reassignments" => handlers::list_payment_reassignments, Require(AdjustmentApprove);
    post "/api/v1/payments/receipts/{id}/validate-edit" => handlers::validate_payment_edit, Require(PaymentReverse);
    post "/api/v1/payments/debt-aging/snapshot" => handlers::snapshot_debt_aging, Require(LedgerManageAll);
    get "/api/v1/payments/receipts/{id}" => handlers::get_payment_receipt, RequireAny(&[UnitRead, FinanceRead]);
    // Read-only site-wide trace for the auditor and accountant, who hold no unit.
    get "/api/v1/finance/receipts/{id}" => handlers::get_finance_receipt, Require(FinanceRead);
    post "/api/v1/site-admin/units/{id}/transfer-ownership" => handlers::transfer_unit_ownership, Require(OccupancyManage);
    get "/api/v1/capital-projects" => handlers::list_capital_projects, Require(UnitRead);
    post "/api/v1/capital-projects" => handlers::create_capital_project, Require(SiteManage);
    get "/api/v1/capital-projects/{id}" => handlers::get_capital_project, Require(UnitRead);
    put "/api/v1/capital-projects/{id}" => handlers::update_capital_project, Require(SiteManage);
    post "/api/v1/capital-projects/{id}/cancel" => handlers::cancel_capital_project, Require(SiteManage);
    get "/api/v1/capital-projects/{id}/installments" => handlers::list_capital_installments, Require(UnitRead);
    post "/api/v1/capital-projects/{id}/accrue-installment" => handlers::accrue_capital_installment, Require(LedgerManageAll);
    get "/api/v1/capital-projects/{id}/disbursements" => handlers::list_capital_disbursements, Require(SiteManage);
    post "/api/v1/capital-projects/{id}/disbursements" => handlers::record_capital_disbursement, Require(SiteManage);
    get "/api/v1/capital-projects/{id}/audit-export" => handlers::export_capital_project_audit, Require(SiteManage);
    get "/api/v1/capital-projects/{id}/unit-shares" => handlers::get_unit_capital_shares, Require(UnitRead);
    get "/api/v1/site-admin/overview" => handlers::get_site_overview, Require(SiteManage);
    post "/api/v1/system/reset-demo-data" => handlers::reset_demo_data, Development;
    post "/api/v1/system/sync-db" => handlers::sync_db, Development;
    post "/api/v1/system/reset-to-initial-state" => handlers::reset_to_initial_state, Development;
    post "/api/v1/system/wipe-all-data" => handlers::wipe_all_data, Development;
    post "/api/v1/system/delete-all-data" => handlers::wipe_all_data, Development;
    post "/api/v1/system/fresh-start" => handlers::wipe_all_data, Development;
    post "/api/v1/system/purge-site/{site_id}" => handlers::purge_site_cascade, Development;
    post "/api/v1/system/delete-site-cascade/{site_id}" => handlers::purge_site_cascade, Development;
    post "/api/v1/system/recreate-db" => handlers::recreate_db, Development;
    post "/api/v1/system/accrue-test-due" => handlers::accrue_test_due, Development;
    post "/api/v1/system/seed-test-fixtures" => handlers::seed_test_fixtures, Development;
    post "/api/v1/system/seed-test-data" => handlers::seed_test_fixtures, Development;
    get "/api/v1/dev/users" => handlers::list_dev_users, DevPublic;
    post "/api/v1/dev/login" => handlers::dev_login, DevPublic;
    post "/api/v1/system/clear-all-data" => handlers::clear_all_data, Development;
    post "/api/v1/system/provision-site-units" => handlers::provision_site_units, Development;
    get "/api/v1/system/units-summary" => handlers::get_units_summary, Development;
    get "/api/v1/system/site-payments" => handlers::get_site_payments, Development;
    post "/api/v1/auth/refresh" => security::refresh, Public;
    post "/api/v1/auth/logout" => security::logout, SelfOnly;
    post "/api/v1/auth/logout-all" => security::logout_all, SelfOnly;
    post "/api/v1/auth/step-up" => security::step_up, SelfOnly;
    get "/api/v1/audit/events" => authorization::audit_events, Require(AuditLogRead);
    get "/api/v1/audit/export" => authorization::audit_events, Require(AuditLogExport);
    post "/api/v1/support/grants" => authorization::request_grant, Require(SupportAccess);
    post "/api/v1/support/grants/approve" => authorization::approve_grant, Require(SupportAccess);
    post "/api/v1/support/grants/revoke" => authorization::revoke_grant, Require(SupportAccess);
    get "/api/v1/payments/receipts/{id}/pdf" => handlers::get_payment_receipt_pdf_logged, RequireAny(&[UnitRead, FinanceRead]);
    get "/api/v1/public/receipts/verify" => handlers::verify_receipt_public, Public;
    post "/api/v1/payments/provider/webhook" => handlers::provider_webhook_v2, Public;
    get "/api/v1/payment-provider/sandbox/checkout/{reference}" => handlers::sandbox_checkout_page, Public;
    post "/api/v1/payment-provider/sandbox/checkout/{reference}/complete" => handlers::sandbox_checkout_complete, Public;
    get "/api/v1/residents/{unit_id}/statement" => handlers::get_resident_statement_logged, RequireAny(&[UnitRead, FinanceRead]);
    get "/api/v1/residents/{unit_id}/statement/pdf" => handlers::get_resident_statement_pdf, Require(UnitRead);
    get "/api/v1/residents/{unit_id}/year-statements" => handlers::get_resident_year_statements, Require(UnitRead);
    get "/api/v1/residents/{unit_id}/year-statements/{fiscal_year}/pdf" => handlers::get_resident_year_statement_pdf, Require(UnitRead);
    get "/api/v1/residents/{unit_id}/tenant" => handlers::get_unit_tenant, Require(UnitManageHousehold);
    get "/api/v1/residents/{unit_id}/operating-budget" => handlers::get_resident_operating_budget, Require(UnitRead);
    post "/api/v1/residents/{unit_id}/payment-intents" => handlers::create_payment_intent_v2, Require(UnitPay);
    get "/api/v1/residents/{unit_id}/payment-intents/{intent_id}" => handlers::get_payment_intent, Require(UnitPay);
    get "/api/v1/operating-budgets" => handlers::list_operating_budgets, Require(SiteManage);
    post "/api/v1/operating-budgets" => handlers::create_operating_budget, Require(SiteManage);
    post "/api/v1/operating-budgets/preview" => handlers::preview_operating_budget, Require(SiteManage);
    get "/api/v1/operating-budgets/compliance" => handlers::get_budget_compliance, Require(SiteManage);
    put "/api/v1/operating-budgets/policy" => handlers::set_budget_policy, Require(SiteManage);
    get "/api/v1/operating-budgets/{id}" => handlers::get_operating_budget, Require(SiteManage);
    delete "/api/v1/operating-budgets/{id}" => handlers::delete_operating_budget, Require(SiteManage);
    post "/api/v1/operating-budgets/{id}/issue-interim" => handlers::issue_interim_budget, Require(SiteManage);
    post "/api/v1/operating-budgets/{id}/approve" => handlers::approve_operating_budget, Require(SiteManage);
    post "/api/v1/operating-budgets/{id}/reject" => handlers::reject_operating_budget, Require(SiteManage);
    post "/api/v1/operating-budgets/{id}/finalize" => handlers::finalize_operating_budget, Require(SiteManage);
    post "/api/v1/operating-budgets/{id}/service" => handlers::record_budget_service, Require(SiteManage);
    post "/api/v1/operating-budgets/{id}/objections" => handlers::file_budget_objection, Require(SiteManage);
    post "/api/v1/operating-budgets/{id}/objections/{objection_id}/resolve" => handlers::resolve_budget_objection, Require(SiteManage);
    get "/api/v1/revaluation-rates" => handlers::list_revaluation_rates, SelfOnly;
    put "/api/v1/revaluation-rates" => handlers::set_revaluation_rate, Require(TenantManage);
    // SPEC-009 R1: budget legal basis and transition mode
    get "/api/v1/operating-budgets/legal-basis" => handlers::budget_legal_basis, Require(SiteManage);
    put "/api/v1/operating-budgets/transition" => handlers::set_budget_transition, Require(SiteManage);
    // SPEC-009 R2: KVKK (the caller's own notice and consents are SelfOnly, so every role reaches them)
    get "/api/v1/kvkk/me" => handlers::kvkk_status, SelfOnly;
    post "/api/v1/kvkk/me/acknowledge" => handlers::kvkk_acknowledge, SelfOnly;
    put "/api/v1/kvkk/me/consents" => handlers::kvkk_update_consents, SelfOnly;
    post "/api/v1/kvkk/privacy-notices" => handlers::publish_privacy_notice, Require(FinanceManage);
    get "/api/v1/kvkk/debtor-export" => handlers::debtor_export, RequireAny(&[FinanceManage, FinanceRead]);
    get "/api/v1/kvkk/access-log" => handlers::financial_access_log, Require(AuditLogRead);
    get "/api/v1/kvkk/retention" => handlers::retention_review, Require(FinanceManage);
    put "/api/v1/kvkk/retention" => handlers::set_retention_policy, Require(FinanceManage);
    post "/api/v1/kvkk/retention/purge" => handlers::retention_purge, Require(FinanceManage);
    // SPEC-009 R3: KMK 22 leases. The certificate stays under /payments/receipts/ so the
    // middleware resolves the receipt and checks the caller's unit relationship.
    get "/api/v1/leases" => handlers::list_leases, Require(FinanceManage);
    post "/api/v1/leases" => handlers::upsert_lease, Require(FinanceManage);
    get "/api/v1/leases/joint-exposure" => handlers::joint_exposure, Require(FinanceRead);
    get "/api/v1/payments/receipts/{id}/rent-deduction-certificate" => handlers::rent_deduction_certificate, Require(UnitRead);
    // SPEC-009 R4: notifications and dunning
    get "/api/v1/notifications" => handlers::list_notifications, RequireAny(&[FinanceManage, FinanceRead, UnitRead]);
    post "/api/v1/announcements" => handlers::create_announcement, Require(AnnouncementBroadcast);
    get "/api/v1/announcements" => handlers::list_announcements, Require(AnnouncementBroadcast);
    put "/api/v1/announcements/{id}" => handlers::update_announcement, Require(AnnouncementBroadcast);
    delete "/api/v1/announcements/{id}" => handlers::withdraw_announcement, Require(AnnouncementBroadcast);
    post "/api/v1/notifications/broadcast" => handlers::broadcast_notification, Require(AnnouncementBroadcast);
    get "/api/v1/dunning/policy" => handlers::get_dunning_policy, Require(FinanceManage);
    put "/api/v1/dunning/policy" => handlers::set_dunning_policy, Require(FinanceManage);
    post "/api/v1/dunning/run" => handlers::run_dunning, Require(FinanceManage);
    get "/api/v1/dunning/actions" => handlers::dunning_actions, Require(FinanceRead);
    get "/api/v1/late-fees/reconciliation" => handlers::late_fee_reconciliation, Require(FinanceRead);
    get "/api/v1/dunning/notice-letter/{due_id}" => handlers::dunning_notice_letter, Require(FinanceManage);
    // SPEC-009 R5: resident requests
    get "/api/v1/residents/{unit_id}/virman-requests" => handlers::unit_virman_requests, Require(UnitRead);
    post "/api/v1/residents/{unit_id}/virman-requests" => handlers::create_virman_request, Require(UnitRead);
    get "/api/v1/residents/{unit_id}/disputes" => handlers::unit_disputes, Require(UnitRead);
    post "/api/v1/residents/{unit_id}/disputes" => handlers::create_dispute, Require(UnitRead);
    post "/api/v1/residents/{unit_id}/issue-reports" => handlers::create_issue_report, Require(UnitRead);
    get "/api/v1/residents/{unit_id}/issue-reports" => handlers::unit_issue_reports, Require(UnitRead);
    get "/api/v1/residents/{unit_id}/announcements" => handlers::unit_announcements, Require(UnitRead);
    get "/api/v1/resident-requests/issue-reports" => handlers::site_issue_reports, Require(FinanceManage);
    post "/api/v1/resident-requests/issue-reports/{id}/status" => handlers::update_issue_report, Require(FinanceManage);
    get "/api/v1/residents/{unit_id}/payment-plans" => handlers::unit_plans, Require(UnitRead);
    get "/api/v1/approvals/waiting" => handlers::waiting_approvals, Require(FinanceRead);
    get "/api/v1/resident-requests/virman" => handlers::site_virman_requests, Require(FinanceManage);
    post "/api/v1/resident-requests/virman/{id}/decide" => handlers::decide_virman_request, Require(FinanceManage);
    get "/api/v1/resident-requests/disputes" => handlers::site_disputes, Require(FinanceManage);
    post "/api/v1/resident-requests/disputes/{id}/resolve" => handlers::resolve_dispute, Require(FinanceManage);
    // SPEC-009 R6: autopay
    get "/api/v1/residents/{unit_id}/autopay" => handlers::autopay_overview, Require(UnitPay);
    post "/api/v1/residents/{unit_id}/autopay/mandates" => handlers::create_mandate, Require(UnitPay);
    post "/api/v1/residents/{unit_id}/autopay/mandates/{mandate_id}/cancel" => handlers::cancel_mandate, Require(UnitPay);
    post "/api/v1/autopay/run" => handlers::run_autopay, Require(FinanceManage);
    // SPEC-009 R7: expenses, general ledger, account report, reserve fund
    get "/api/v1/accounting/chart" => handlers::chart_of_accounts, Require(FinanceRead);
    get "/api/v1/accounting/vendors" => handlers::list_vendors, Require(FinanceRead);
    post "/api/v1/accounting/vendors" => handlers::create_vendor, Require(FinanceManage);
    get "/api/v1/accounting/approval-policy" => handlers::get_approval_policy, Require(FinanceRead);
    put "/api/v1/accounting/approval-policy" => handlers::set_approval_policy, Require(FinanceManage);
    get "/api/v1/accounting/expenses" => handlers::list_expenses, Require(FinanceRead);
    post "/api/v1/accounting/expenses" => handlers::create_expense, Require(FinanceManage);
    post "/api/v1/accounting/expenses/{id}/approve" => handlers::approve_expense, Require(ExpenseApprove);
    post "/api/v1/accounting/expenses/{id}/reject" => handlers::reject_expense, Require(ExpenseApprove);
    post "/api/v1/accounting/expenses/{id}/payments" => handlers::pay_expense, Require(FinanceManage);
    get "/api/v1/accounting/journal" => handlers::journal, Require(FinanceRead);
    post "/api/v1/accounting/journal" => handlers::create_journal_entry, Require(FinanceManage);
    get "/api/v1/accounting/trial-balance" => handlers::trial_balance, Require(FinanceRead);
    get "/api/v1/accounting/budget-vs-actual" => handlers::budget_vs_actual, Require(FinanceRead);
    get "/api/v1/accounting/opening-balances" => handlers::get_opening_balances, Require(FinanceRead);
    put "/api/v1/accounting/opening-balances" => handlers::save_opening_balances, Require(FinanceManage);
    post "/api/v1/accounting/opening-balances/confirm" => handlers::confirm_opening_balances, Require(FinanceManage);
    post "/api/v1/accounting/opening-balances/corrections" => handlers::correct_opening_balances, Require(FinanceManage);
    get "/api/v1/accounting/reserve-fund" => handlers::reserve_fund, Require(FinanceRead);
    get "/api/v1/accounting/account-report" => handlers::account_report, Require(FinanceRead);
    // SPEC-009 R8: collections and legal handover
    get "/api/v1/collections/workspace" => handlers::collections_workspace, Require(FinanceRead);
    post "/api/v1/collections/promises" => handlers::record_payment_promise, Require(FinanceManage);
    post "/api/v1/collections/reminders" => handlers::send_collection_reminder, Require(FinanceManage);
    // The waiver/write-off debt picker (CL-3): the accountant has no UnitRead.
    get "/api/v1/collections/open-dues/{id}" => handlers::get_unit_open_dues, Require(FinanceRead);
    get "/api/v1/collections/cases" => handlers::list_cases, Require(FinanceRead);
    post "/api/v1/collections/cases" => handlers::open_case, Require(FinanceManage);
    get "/api/v1/collections/cases/{id}" => handlers::get_case, Require(FinanceRead);
    post "/api/v1/collections/cases/{id}/advance" => handlers::advance_case, Require(FinanceManage);
    get "/api/v1/collections/cases/{id}/evidence-pack" => handlers::evidence_pack, Require(FinanceRead);
    post "/api/v1/collections/cases/{id}/lawyer-access" => handlers::grant_lawyer_access, Require(FinanceManage);
    post "/api/v1/collections/cases/{id}/accountant-contact-access" => handlers::grant_accountant_contact_access, Require(FinanceManage);
    delete "/api/v1/collections/cases/{id}/accountant-contact-access/{grant_id}" => handlers::revoke_accountant_contact_access, Require(FinanceManage);
    get "/api/v1/public/collection-cases/pack" => handlers::lawyer_pack, Public;
    // SPEC-009 R9: bank feeds, payer matching, daily reconciliation
    post "/api/v1/bank-matching/suggest" => handlers::suggest_matches, Require(ReconciliationConfirm);
    get "/api/v1/bank-matching/feeds" => handlers::list_bank_feeds, Require(ReconciliationConfirm);
    post "/api/v1/bank-matching/feeds" => handlers::create_bank_feed, Require(ReconciliationConfirm);
    post "/api/v1/bank-matching/feeds/{id}/sync" => handlers::sync_bank_feed, Require(ReconciliationConfirm);
    get "/api/v1/bank-matching/daily-reconciliation" => handlers::reconciliation_runs, Require(ReconciliationConfirm);
    post "/api/v1/bank-matching/daily-reconciliation" => handlers::daily_reconciliation, Require(ReconciliationConfirm);
    get "/api/v1/bank-matching/year-end-statements" => handlers::year_end_statements, Require(ReconciliationConfirm);
    // SPEC-009 R10: payment plans, waivers and write-offs
    get "/api/v1/payment-plans" => handlers::list_plans, Require(FinanceRead);
    get "/api/v1/payment-plans/approvers" => handlers::list_plan_approvers, Require(FinanceManage);
    post "/api/v1/payment-plans" => handlers::create_plan, Require(FinanceManage);
    post "/api/v1/payment-plans/run" => handlers::run_plans, Require(FinanceManage);
    post "/api/v1/payment-plans/{id}/decide" => handlers::decide_plan, RequireAny(&[FinanceManage, FinanceRead]);
    post "/api/v1/payment-plans/{id}/cancel" => handlers::cancel_plan, Require(FinanceManage);
    get "/api/v1/adjustments" => handlers::list_adjustments, Require(FinanceRead);
    post "/api/v1/adjustments" => handlers::request_adjustment, RequireAny(&[FinanceManage, AdjustmentPost]);
    post "/api/v1/adjustments/{id}/decide" => handlers::decide_adjustment, Require(AdjustmentApprove);
    // STORY-07-23: simple or standard site mode (PM-1: only the manager switches)
    get "/api/v1/site-mode" => handlers::get_site_mode, Require(FinanceRead);
    put "/api/v1/site-mode" => handlers::update_site_mode, Require(SiteManage);
    // STORY-07-10: the site's accrual schedule
    get "/api/v1/accrual-schedule" => handlers::get_accrual_schedule, Require(FinanceRead);
    put "/api/v1/accrual-schedule" => handlers::update_accrual_schedule, Require(FinanceManage);
    get "/api/v1/billing-period-close-policy" => handlers::get_billing_period_close_policy, Require(FinanceRead);
    put "/api/v1/billing-period-close-policy" => handlers::update_billing_period_close_policy, RequireAny(&[FinanceManage, PeriodClose]);
    get "/api/v1/fiscal-years" => handlers::list_fiscal_years, Require(FinanceRead);
    get "/api/v1/fiscal-years/{year}" => handlers::get_fiscal_year, Require(FinanceRead);
    get "/api/v1/fiscal-years/{year}/close-preview" => handlers::preview_fiscal_year_close, Require(PeriodClose);
    post "/api/v1/fiscal-years/{year}/start" => handlers::start_fiscal_year_close, Require(PeriodClose);
    post "/api/v1/fiscal-years/{year}/close" => handlers::close_fiscal_year, Require(PeriodClose);
    get "/api/v1/fiscal-year-settings" => handlers::get_fiscal_year_settings, Require(FinanceRead);
    put "/api/v1/fiscal-year-settings" => handlers::update_fiscal_year_settings, Require(FinanceManage);
    get "/api/v1/fiscal-years/{fiscal_year}/year-end-pack" => handlers::fiscal_year_end_pack, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose]);
    get "/api/v1/fiscal-years/{fiscal_year}/unit-statements" => handlers::fiscal_year_unit_statements, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose]);
    get "/api/v1/fiscal-years/{fiscal_year}/unit-statements/pdf" => handlers::fiscal_year_unit_statements_pdf, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose]);
    get "/api/v1/fiscal-years/{fiscal_year}/units/{unit_id}/statement" => handlers::fiscal_year_unit_statement, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose]);
    get "/api/v1/fiscal-years/{fiscal_year}/units/{unit_id}/statement/pdf" => handlers::fiscal_year_unit_statement_pdf, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose]);
    get "/api/v1/fiscal-years/{fiscal_year}/audit-report" => handlers::get_fiscal_year_audit_report, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose, PeriodReview]);
    post "/api/v1/fiscal-years/{fiscal_year}/audit-report/sign" => handlers::sign_fiscal_year_audit_report, RequireAny(&[PeriodReview, PeriodClose, FinanceManage]);
    get "/api/v1/fiscal-years/{fiscal_year}/audit-report/pdf" => handlers::fiscal_year_audit_report_pdf, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose, PeriodReview]);
    get "/api/v1/management-terms" => handlers::get_management_terms, Require(FinanceRead);
    get "/api/v1/management-terms/election-options" => handlers::get_election_options, Require(SiteManage);
    post "/api/v1/management-terms/elections" => handlers::record_election, Require(RoleGrant);
    post "/api/v1/management-terms/handover-complete" => handlers::complete_handover, Require(RoleGrant);
    put "/api/v1/management-terms/settings" => handlers::update_management_term_settings, Require(SiteManage);
    put "/api/v1/management-terms/assembly-schedule" => handlers::update_assembly_schedule, Require(SiteManage);
    get "/api/v1/fiscal-years/{fiscal_year}/management" => handlers::fiscal_year_management, Require(FinanceRead);
    get "/api/v1/management-handovers" => handlers::list_management_handovers, Require(FinanceRead);
    post "/api/v1/management-handovers/{handover_id}/acknowledge" => handlers::acknowledge_management_handover, Require(FinanceRead);
    put "/api/v1/fiscal-year-settings/audit-board" => handlers::update_audit_board_settings, Require(FinanceManage);
    get "/api/v1/fiscal-years/{fiscal_year}/assembly-decision" => handlers::get_fiscal_year_assembly_decision, RequireAny(&[LedgerManageAll, FinanceRead, PeriodClose, GovernanceManage]);
    post "/api/v1/fiscal-years/{fiscal_year}/assembly-decision" => handlers::record_fiscal_year_assembly_decision, Require(GovernanceManage);
    // STORY-07-11: accrual corrections (cancel, re-issue, credit note)
    get "/api/v1/accrual-corrections" => handlers::list_corrections, Require(FinanceRead);
    get "/api/v1/accrual-corrections/debts" => handlers::list_correction_debts, RequireAny(&[FinanceManage, AdjustmentPost]);
    post "/api/v1/accrual-corrections" => handlers::request_correction, RequireAny(&[FinanceManage, AdjustmentPost]);
    post "/api/v1/accrual-corrections/{id}/decide" => handlers::decide_correction, Require(AdjustmentApprove);
    post "/api/v1/billing-periods/{id}/bulk-tariff-correction" => handlers::request_bulk_tariff_correction, Require(FinanceManage);
    // SPEC-009 R11: heat-share billing
    get "/api/v1/heat-share/periods" => handlers::list_heat_periods, Require(FinanceRead);
    post "/api/v1/heat-share/preview" => handlers::preview_heat_period, Require(FinanceManage);
    get "/api/v1/heat-share/unit-areas" => handlers::list_unit_floor_areas, Require(FinanceRead);
    put "/api/v1/heat-share/unit-areas" => handlers::set_unit_floor_area, Require(FinanceManage);
    post "/api/v1/heat-share/periods" => handlers::create_heat_period, Require(FinanceManage);
    get "/api/v1/heat-share/periods/{id}" => handlers::get_heat_period, Require(FinanceRead);
    put "/api/v1/heat-share/periods/{id}/readings" => handlers::record_heat_readings, Require(FinanceManage);
    post "/api/v1/heat-share/periods/{id}/approve" => handlers::approve_heat_period, Require(FinanceManage);
    // SPEC-009 R12: assembly and decisions book
    get "/api/v1/assembly/meetings" => handlers::list_meetings, Require(GovernanceManage);
    post "/api/v1/assembly/meetings" => handlers::create_meeting, Require(GovernanceManage);
    get "/api/v1/assembly/meetings/{id}" => handlers::get_meeting, Require(GovernanceManage);
    post "/api/v1/assembly/meetings/{id}/attendance" => handlers::record_attendance, Require(GovernanceManage);
    post "/api/v1/assembly/agenda-items/{id}/votes" => handlers::cast_votes, Require(GovernanceManage);
    post "/api/v1/assembly/agenda-items/{id}/close" => handlers::close_agenda_item, Require(GovernanceManage);
    get "/api/v1/assembly/decisions" => handlers::list_decisions, RequireAny(&[GovernanceManage, FinanceRead, UnitRead]);
    post "/api/v1/assembly/decisions" => handlers::record_decision, Require(GovernanceManage);
    // SPEC-009 R13: management companies
    get "/api/v1/saas/companies" => handlers::list_companies, Require(TenantManage);
    post "/api/v1/saas/companies" => handlers::create_company, Require(TenantManage);
    get "/api/v1/saas/company-options" => handlers::company_options, Require(TenantManage);
    post "/api/v1/saas/companies/{id}/sites" => handlers::attach_company_site, Require(TenantManage);
    put "/api/v1/saas/companies/{id}" => handlers::update_company, Require(TenantManage);
    delete "/api/v1/saas/companies/{id}" => handlers::delete_company, Require(TenantManage);
    put "/api/v1/saas/companies/{id}/sites/{site_id}" => handlers::update_company_site, Require(TenantManage);
    delete "/api/v1/saas/companies/{id}/sites/{site_id}" => handlers::detach_company_site, Require(TenantManage);
    post "/api/v1/saas/companies/{id}/members" => handlers::add_company_member, Require(TenantManage);
    get "/api/v1/saas/companies/{id}/members" => handlers::list_company_members, Require(TenantManage);
    delete "/api/v1/saas/companies/{id}/members/{membership_id}" => handlers::remove_company_member, Require(TenantManage);
    get "/api/v1/saas/companies/{id}/summary" => handlers::portfolio_summary, Require(TenantManage);
    get "/api/v1/saas/companies/{id}/fee-invoices" => handlers::list_fee_invoices, Require(TenantManage);
    post "/api/v1/saas/companies/{id}/fee-invoices" => handlers::issue_fee_invoices, Require(TenantManage);
    get "/api/v1/portfolio/companies/{id}/summary" => handlers::portfolio_summary, Require(PortfolioRead);
    // SPEC-009 R14: analytics
    get "/api/v1/analytics/collections" => handlers::collection_analytics, Require(FinanceRead);
}
pub fn build_router(state: AppState) -> Router {
    let cors = CorsLayer::new()
        .allow_origin(cors_origins(&state.settings))
        .allow_credentials(true)
        .allow_methods([
            Method::GET,
            Method::POST,
            Method::PUT,
            Method::PATCH,
            Method::DELETE,
            Method::OPTIONS,
        ])
        .allow_headers([
            header::AUTHORIZATION,
            header::CONTENT_TYPE,
            HeaderName::from_static("idempotency-key"),
            HeaderName::from_static("x-sitepulse-support-grant"),
            // The Flutter client sends a correlation id on every request
            // (docs/standards/LOGGING_STANDARDS.md); without it every browser preflight fails.
            HeaderName::from_static("x-request-id"),
        ])
        .expose_headers([HeaderName::from_static("x-request-id"), header::RETRY_AFTER]);
    let dev_routes_enabled = state.settings.dev_routes_enabled && !state.settings.production;
    let routes = registered_routes(dev_routes_enabled);
    #[cfg(feature = "e2e")]
    let routes = if state.e2e_clock.is_some() {
        routes
            .route(
                "/__e2e/clock",
                post(crate::e2e_clock::control).get(crate::e2e_clock::get_clock),
            )
            .route(
                "/api/e2e/clock",
                post(crate::e2e_clock::control).get(crate::e2e_clock::get_clock),
            )
            .route(
                "/api/e2e/reload-state",
                post(crate::e2e_clock::reload_state),
            )
            .route("/__e2e/reload-state", post(crate::e2e_clock::reload_state))
    } else {
        routes
    };
    routes
        .layer(middleware::from_fn_with_state(
            state.clone(),
            auth::require_auth,
        ))
        .layer(middleware::from_fn_with_state(
            state.clone(),
            audit::security_boundary,
        ))
        .layer(cors)
        .layer(middleware::from_fn_with_state(
            state.clone(),
            security_headers,
        ))
        .layer(middleware::from_fn(audit::correlate))
        .layer(middleware::from_fn(enforce_request_timeout))
        .layer(tower::limit::ConcurrencyLimitLayer::new(
            max_concurrent_requests(),
        ))
        .with_state(state)
}

/// Upper bound for one request, so stalled clients cannot hold a connection forever.
const REQUEST_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(30);

/// The E2E clock `tick` runs a whole scheduler pass inside the request. At nightly
/// volume that exceeds [`REQUEST_TIMEOUT`], so it gets the 30-minute accrual SLO.
#[cfg(feature = "e2e")]
const E2E_CLOCK_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(30 * 60);

/// The deadline for a request to `path`. Only builds with the `e2e` feature extend it.
pub fn request_timeout(path: &str) -> std::time::Duration {
    #[cfg(feature = "e2e")]
    if matches!(path, "/__e2e/clock" | "/api/e2e/clock") {
        return E2E_CLOCK_TIMEOUT;
    }
    #[cfg(not(feature = "e2e"))]
    let _ = path;
    REQUEST_TIMEOUT
}

/// Answers `408 Request Timeout` when a request outlives its [`request_timeout`].
async fn enforce_request_timeout(request: Request, next: Next) -> Response {
    let limit = request_timeout(request.uri().path());
    tokio::time::timeout(limit, next.run(request))
        .await
        .unwrap_or_else(|_| StatusCode::REQUEST_TIMEOUT.into_response())
}

fn max_concurrent_requests() -> usize {
    std::env::var("SITEPULSE_MAX_CONCURRENT_REQUESTS")
        .ok()
        .and_then(|v| v.parse::<usize>().ok())
        .filter(|n| *n > 0)
        .unwrap_or(1024)
}

/// Adds the standard hardening headers to every response.
async fn security_headers(
    axum::extract::State(state): axum::extract::State<AppState>,
    req: axum::extract::Request,
    next: middleware::Next,
) -> axum::response::Response {
    let is_html_docs = matches!(
        req.uri().path(),
        "/swagger-ui" | "/swagger-ui/" | "/swagger-ui/index.html" | "/docs" | "/scalar"
    );
    let is_receipt_verification = req.uri().path() == "/api/v1/public/receipts/verify";
    let mut res = next.run(req).await;
    let h = res.headers_mut();
    h.insert(
        header::X_CONTENT_TYPE_OPTIONS,
        HeaderValue::from_static("nosniff"),
    );
    h.insert(header::X_FRAME_OPTIONS, HeaderValue::from_static("DENY"));
    h.insert(
        header::REFERRER_POLICY,
        HeaderValue::from_static("no-referrer"),
    );
    if state.settings.production {
        h.insert(
            header::STRICT_TRANSPORT_SECURITY,
            HeaderValue::from_static("max-age=31536000; includeSubDomains"),
        );
    }
    let csp = if is_html_docs {
        // The documentation pages load pinned, integrity-checked scripts from one CDN
        // and run an inline bootstrap script.
        "default-src 'none'; script-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net; \
         style-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net; img-src 'self' data: https:; \
         font-src 'self' data: https://cdn.jsdelivr.net; connect-src 'self'; \
         frame-ancestors 'none'; base-uri 'none'"
    } else if is_receipt_verification {
        crate::services::receipt_document::VERIFICATION_CSP
    } else {
        "default-src 'none'; frame-ancestors 'none'; base-uri 'none'"
    };
    h.insert(
        header::CONTENT_SECURITY_POLICY,
        HeaderValue::from_static(csp),
    );
    // Tokens can travel in query strings on public links: never cache those responses.
    if !h.contains_key(header::CACHE_CONTROL) {
        h.insert(header::CACHE_CONTROL, HeaderValue::from_static("no-store"));
    }
    res
}
/// Origins allowed by CORS: `SITEPULSE_CORS_ORIGINS` (comma separated), plus
/// localhost on any port outside production for local Flutter web development.
fn cors_origins(settings: &state::AppSettings) -> AllowOrigin {
    let configured = settings.cors_origins.clone();
    let allow_localhost = !settings.production;
    AllowOrigin::predicate(move |origin: &HeaderValue, _| {
        let Ok(o) = origin.to_str() else { return false };
        if configured.iter().any(|c| c == o) {
            return true;
        }
        allow_localhost
            && (o == "http://localhost"
                || o.starts_with("http://localhost:")
                || o == "http://127.0.0.1"
                || o.starts_with("http://127.0.0.1:")
                || o == "http://0.0.0.0"
                || o.starts_with("http://0.0.0.0:"))
    })
}

#[cfg(test)]
mod tests {
    use super::build_router;
    use axum::body::Body;
    use axum::http::{header, Method, Request, StatusCode};
    use tower::ServiceExt;

    #[tokio::test]
    async fn cors_preflight_allows_patch_method() {
        let state = crate::state::AppState::new();
        let router = build_router(state);
        let req = Request::builder()
            .method(Method::OPTIONS)
            .uri("/api/v1/site-admin/persons/22")
            .header(header::ORIGIN, "http://localhost:9090")
            .header(header::ACCESS_CONTROL_REQUEST_METHOD, "PATCH")
            .header(
                header::ACCESS_CONTROL_REQUEST_HEADERS,
                "authorization,content-type",
            )
            .body(Body::empty())
            .expect("valid preflight request");

        let res = router.oneshot(req).await.expect("preflight response");
        assert_eq!(res.status(), StatusCode::OK);
        let allow_origin = res
            .headers()
            .get(header::ACCESS_CONTROL_ALLOW_ORIGIN)
            .and_then(|v| v.to_str().ok())
            .unwrap_or("");
        assert_eq!(
            allow_origin, "http://localhost:9090",
            "expected echoed origin in access-control-allow-origin, got: {allow_origin}"
        );
        let allow_methods = res
            .headers()
            .get(header::ACCESS_CONTROL_ALLOW_METHODS)
            .and_then(|v| v.to_str().ok())
            .unwrap_or("");
        for method in ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"] {
            assert!(
                allow_methods.contains(method),
                "expected {method} in access-control-allow-methods, got: {allow_methods}"
            );
        }
    }

    #[tokio::test]
    async fn cors_exposes_retry_after_to_browser() {
        let router = build_router(crate::state::AppState::new());
        let req = Request::builder()
            .method(Method::GET)
            .uri("/api/v1/openapi.json")
            .header(header::ORIGIN, "http://localhost:9090")
            .body(Body::empty())
            .expect("valid cross-origin request");
        let res = router.oneshot(req).await.expect("cross-origin response");
        let exposed = res
            .headers()
            .get(header::ACCESS_CONTROL_EXPOSE_HEADERS)
            .and_then(|value| value.to_str().ok())
            .unwrap_or("");
        assert!(exposed
            .split(',')
            .any(|name| name.trim().eq_ignore_ascii_case("retry-after")));
        assert!(exposed
            .split(',')
            .any(|name| name.trim().eq_ignore_ascii_case("x-request-id")));
    }
}
