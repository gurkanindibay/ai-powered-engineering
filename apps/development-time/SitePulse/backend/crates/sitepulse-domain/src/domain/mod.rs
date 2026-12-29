//! Pure domain primitives with no Axum, PostgreSQL, or `AppState` dependency.
//!
//! Each module owns exactly one rule that was previously implemented in more
//! than one place. They are the intended extraction candidates described in
//! `docs/reusability/rust-backend-reusability-report.md`; keep them free of I/O,
//! environment access, and global state so they stay independently testable.

pub mod accountant_access;
pub mod accrual_schedule;
pub mod apportionment;
pub mod billing_period;
pub mod clock;
pub mod email;
pub mod finance_error;
pub mod fingerprint;
pub mod fiscal_year;
pub mod household_relationship;
pub mod iban;
pub mod ids;
pub mod management_term;
pub mod money;
pub mod opening_balance;
pub mod period_lifecycle;
pub mod period_refusal;
pub mod person_matching;
pub mod phone;
pub mod reopen_approval;
pub mod self_approval;
pub mod text;
pub mod virtual_iban;

pub use apportionment::{apportion, ApportionmentError};
pub use email::{EmailError, NormalizedEmail};
pub use finance_error::{conflict, invalid, not_found, FinanceError, FinanceResult};
pub use fiscal_year::{
    first_year_after_change, parse_start_month, plan_start_month_change, ExistingFiscalYear,
    FiscalYear, FiscalYearState, FiscalYearTransition, FiscalYearTransitionError,
    InvalidStartMonth, StartMonthChange, StartMonthChangeError,
};
pub use iban::{IbanError, TrIban};
pub use ids::{parse_id_to_i64, same_id};
pub use money::{round_money, MONEY_SCALE};
pub use period_lifecycle::{
    plan_board_review, AppliedBoardReview, BoardReviewPlan, PeriodBoardVote, PeriodReviewStatus,
    PeriodState, PeriodTransition, TransitionError,
};
pub use period_refusal::{PeriodRefusal, PeriodRefusalCode};
pub use person_matching::{
    clean_email, clean_name, clean_phone, match_reasons, name_key, national_id_digits, phone_key,
    DuplicateMatch, DuplicateReason, PersonApiError, PersonKeys,
};
pub use phone::validate_tr_phone;
pub use text::{flat_key, fold_turkish, site_city_or_fallback};
pub use virtual_iban::VirtualIbanService;
// SPEC-009 (payments phase 3) rules.
pub mod assembly_vote;
pub mod collection_metrics;
pub mod double_entry;
pub mod dunning;
pub mod heat_share;
pub mod installments;
pub mod joint_liability;
pub mod kvkk;
pub mod limitation;
pub mod occupancy_proration;
pub mod payer_match;
pub mod sale_clearance;
pub mod tax_id;
pub mod unit_floor;
// EPIC-08 unit ownership & occupancy state machine.
pub mod unit_state;

pub use unit_floor::assign_batch_unit_floor;
