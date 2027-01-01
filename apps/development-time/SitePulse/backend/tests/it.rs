//! Consolidated SitePulse backend integration-test crate.

#[path = "it/aaa_security_tests.rs"]
mod aaa_security_tests;

#[path = "it/accountant_board_tests.rs"]
mod accountant_board_tests;
#[path = "it/accountant_fixtures.rs"]
mod accountant_fixtures;

#[path = "it/accountant_role_tests.rs"]
mod accountant_role_tests;
#[path = "it/professional_account_tests.rs"]
mod professional_account_tests;

#[path = "it/accrual_corrections_tests.rs"]
mod accrual_corrections_tests;
#[path = "it/correction_payer_money_tests.rs"]
mod correction_payer_money_tests;
#[path = "it/manual_collection_receipt_tests.rs"]
mod manual_collection_receipt_tests;

#[path = "it/accrual_schedule_tests.rs"]
mod accrual_schedule_tests;

#[path = "it/api_security_tests.rs"]
mod api_security_tests;

#[path = "it/architecture_flaws_regression_tests.rs"]
mod architecture_flaws_regression_tests;

#[path = "it/bank_fee_and_sender_tests.rs"]
mod bank_fee_and_sender_tests;
#[path = "it/bank_multi_debtor_tests.rs"]
mod bank_multi_debtor_tests;

#[path = "it/bank_account_store_pg_tests.rs"]
mod bank_account_store_pg_tests;

#[path = "it/finance_tariff_readers_pg_tests.rs"]
mod finance_tariff_readers_pg_tests;

#[path = "it/remembered_sender_store_pg_tests.rs"]
mod remembered_sender_store_pg_tests;

#[path = "it/billing_period_lifecycle_tests.rs"]
mod billing_period_lifecycle_tests;

#[path = "it/billing_period_closing_pack_tests.rs"]
mod billing_period_closing_pack_tests;

#[path = "it/fiscal_year_close_tests.rs"]
mod fiscal_year_close_tests;

#[path = "it/billing_period_tests.rs"]
mod billing_period_tests;

#[path = "it/opening_balance_tests.rs"]
mod opening_balance_tests;

#[path = "it/capital_apportionment_tests.rs"]
mod capital_apportionment_tests;
#[path = "it/capital_audit_tests.rs"]
mod capital_audit_tests;

#[path = "it/close_check_rule_tests.rs"]
mod close_check_rule_tests;

#[path = "it/contract_golden_tests.rs"]
mod contract_golden_tests;

#[allow(dead_code)]
#[path = "it/db_accrual_atomic_tests.rs"]
mod db_accrual_atomic_tests;

#[path = "it/db_accrual_persistence_tests.rs"]
mod db_accrual_persistence_tests;

#[path = "it/db_advance_exit_settlements_tests.rs"]
mod db_advance_exit_settlements_tests;

#[path = "it/db_unit_iban_tests.rs"]
mod db_unit_iban_tests;

#[path = "it/db_payable_unit_tests.rs"]
mod db_payable_unit_tests;

#[path = "it/db_payment_reassignment_repository_tests.rs"]
mod db_payment_reassignment_repository_tests;
#[path = "it/db_payment_reassignment_service_tests.rs"]
mod db_payment_reassignment_service_tests;
#[path = "it/db_receipt_access_tests.rs"]
mod db_receipt_access_tests;

#[path = "it/db_audit_access_events_tests.rs"]
mod db_audit_access_events_tests;

#[path = "it/db_audit_export_tests.rs"]
mod db_audit_export_tests;
#[path = "it/db_audit_filters_tests.rs"]
mod db_audit_filters_tests;

#[path = "it/db_site_invitation_tokens_tests.rs"]
mod db_site_invitation_tokens_tests;

#[path = "it/db_audit_loader_tests.rs"]
mod db_audit_loader_tests;

#[path = "it/db_closed_period_payment_tests.rs"]
mod db_closed_period_payment_tests;
#[path = "it/db_correction_kind_tests.rs"]
mod db_correction_kind_tests;
#[path = "it/db_debt_quote_tests.rs"]
mod db_debt_quote_tests;

#[path = "it/db_fiscal_year_close_tests.rs"]
mod db_fiscal_year_close_tests;

#[path = "it/db_fiscal_year_settings_tests.rs"]
mod db_fiscal_year_settings_tests;

#[path = "it/db_occupancy_transitions_tests.rs"]
mod db_occupancy_transitions_tests;

#[path = "it/db_community_tests.rs"]
mod db_community_tests;

#[allow(dead_code)]
#[path = "it/db_person_api_tests.rs"]
mod db_person_api_tests;

#[path = "it/db_person_merge_tests.rs"]
mod db_person_merge_tests;

#[path = "it/db_period_close_bank_tests.rs"]
mod db_period_close_bank_tests;

#[path = "it/db_capital_project_tests.rs"]
mod db_capital_project_tests;
#[path = "it/db_period_snapshot_tests.rs"]
mod db_period_snapshot_tests;

#[path = "it/db_historical_payment_intent_tests.rs"]
mod db_historical_payment_intent_tests;

#[path = "it/db_scheduler_advance_offset_tests.rs"]
mod db_scheduler_advance_offset_tests;

#[path = "it/db_scheduler_owner_tests.rs"]
mod db_scheduler_owner_tests;

#[path = "it/db_period_status_tests.rs"]
mod db_period_status_tests;

#[path = "it/db_site_local_date_tests.rs"]
mod db_site_local_date_tests;

#[path = "it/db_sole_manager_approval_tests.rs"]
mod db_sole_manager_approval_tests;

#[path = "it/db_tenant_isolation_tests.rs"]
mod db_tenant_isolation_tests;

#[allow(dead_code)]
#[path = "it/db_unit_person_action_cycles_tests.rs"]
mod db_unit_person_action_cycles_tests;

#[path = "it/db_saas_site_update_tests.rs"]
mod db_saas_site_update_tests;

#[path = "it/db_site_mode_tests.rs"]
mod db_site_mode_tests;
#[path = "it/site_mode_tests.rs"]
mod site_mode_tests;
#[path = "it/unit_member_error_mapping_tests.rs"]
mod unit_member_error_mapping_tests;

#[cfg(feature = "e2e")]
#[path = "it/e2e_clock_reset_tests.rs"]
mod e2e_clock_reset_tests;

#[cfg(feature = "e2e")]
#[path = "it/e2e_clock_tests.rs"]
mod e2e_clock_tests;

#[path = "it/error_management_tests.rs"]
mod error_management_tests;

#[path = "it/finance_store_pg_tests.rs"]
mod finance_store_pg_tests;

#[path = "it/unit_store_pg_tests.rs"]
mod unit_store_pg_tests;

#[path = "it/financial_fixtures.rs"]
mod financial_fixtures;

#[path = "it/integration_tests.rs"]
mod integration_tests;

#[path = "it/late_fee_consistency_tests.rs"]
mod late_fee_consistency_tests;

#[path = "it/late_fee_day_rows_tests.rs"]
mod late_fee_day_rows_tests;

#[path = "it/late_fee_reevaluation_tests.rs"]
mod late_fee_reevaluation_tests;

#[path = "it/notification_sender_tests.rs"]
mod notification_sender_tests;

#[path = "it/occupancy_proration_tests.rs"]
mod occupancy_proration_tests;

#[path = "it/occupancy_state_machine_tests.rs"]
mod occupancy_state_machine_tests;

#[path = "it/openapi_tests.rs"]
mod openapi_tests;

#[path = "it/resident_receipts_tests.rs"]
mod resident_receipts_tests;

#[path = "it/payment_compliance_tests.rs"]
mod payment_compliance_tests;

#[path = "it/payment_ledger_hardening_tests.rs"]
mod payment_ledger_hardening_tests;

#[path = "it/payment_collection_batch_tests.rs"]
mod payment_collection_batch_tests;

#[path = "it/payments_phase2_tests.rs"]
mod payments_phase2_tests;

#[path = "it/approval_card_tests.rs"]
mod approval_card_tests;
#[path = "it/payments_phase3_tests.rs"]
mod payments_phase3_tests;

#[path = "it/person_records_tests.rs"]
mod person_records_tests;

#[path = "it/person_security_tests.rs"]
mod person_security_tests;

#[path = "it/reconciliation_assignment_tests.rs"]
mod reconciliation_assignment_tests;
#[path = "it/resident_statement_pdf_tests.rs"]
mod resident_statement_pdf_tests;

#[path = "it/sale_clearance_tests.rs"]
mod sale_clearance_tests;

#[path = "it/shared_rules_tests.rs"]
mod shared_rules_tests;

#[path = "it/statement_access_tests.rs"]
mod statement_access_tests;

#[path = "it/supplementary_charge_tests.rs"]
mod supplementary_charge_tests;

#[path = "it/temporary_password_expiry_tests.rs"]
mod temporary_password_expiry_tests;

#[path = "it/test_db.rs"]
mod test_db;

#[path = "it/support/mod.rs"]
mod support;

#[path = "it/db_management_term_tests.rs"]
mod db_management_term_tests;
#[path = "it/db_portfolio_tests.rs"]
mod db_portfolio_tests;

#[path = "it/db_manual_payment_preview_tests.rs"]
mod db_manual_payment_preview_tests;

#[path = "it/management_term_tests.rs"]
mod management_term_tests;

#[path = "it/management_handover_tests.rs"]
mod management_handover_tests;

#[path = "it/money_rules_proptest.rs"]
mod money_rules_proptest;

#[path = "it/reconciliation_store_consistency_tests.rs"]
mod reconciliation_store_consistency_tests;

#[path = "it/fiscal_year_pack_tests.rs"]
mod fiscal_year_pack_tests;

#[path = "it/fiscal_year_audit_tests.rs"]
mod fiscal_year_audit_tests;

#[path = "it/assembly_budget_tests.rs"]
mod assembly_budget_tests;

#[path = "it/fiscal_year_assembly_finalize_tests.rs"]
mod fiscal_year_assembly_finalize_tests;
#[path = "it/fiscal_year_assembly_tests.rs"]
mod fiscal_year_assembly_tests;

#[path = "it/db_fiscal_year_assembly_tests.rs"]
mod db_fiscal_year_assembly_tests;

#[path = "it/responsibility_transfer_tests.rs"]
mod responsibility_transfer_tests;

#[path = "it/payment_reassignment_tests.rs"]
mod payment_reassignment_tests;

#[path = "it/period_notifications_tests.rs"]
mod period_notifications_tests;

#[path = "it/period_refusal_tests.rs"]
mod period_refusal_tests;
#[path = "it/reopen_impact_tests.rs"]
mod reopen_impact_tests;

#[path = "it/bulk_tariff_correction_tests.rs"]
mod bulk_tariff_correction_tests;

#[path = "it/flat_visibility_tests.rs"]
mod flat_visibility_tests;
#[path = "it/remaining_period_refusals_tests.rs"]
mod remaining_period_refusals_tests;

#[path = "it/journey_turkish_text_tests.rs"]
mod journey_turkish_text_tests;

#[path = "it/db_journey_guards_tests.rs"]
mod db_journey_guards_tests;

#[path = "it/journey_moved_out_tests.rs"]
mod journey_moved_out_tests;
