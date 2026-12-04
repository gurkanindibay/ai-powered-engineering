//! Backward-compatible domain API for backend consumers.
//!
//! Pure domain rules live in `sitepulse-domain`; legacy dues modules remain in
//! the backend because they depend on backend model types.

pub use sitepulse_domain::domain::*;

#[path = "services/dues/dues_calculation.rs"]
pub mod dues_calculation;
#[path = "services/dues/dues_ledger.rs"]
pub mod dues_ledger;

pub use dues_calculation::DuesCalculationService;
