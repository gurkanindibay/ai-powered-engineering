//! SitePulse backend library.
#![deny(unused_must_use)]

pub mod app;
pub mod audit;
pub mod auth;
pub mod authorization;
pub mod config;
pub mod db;
/// Domain API exposed by the compatibility backend crate. The extracted
/// `sitepulse-domain` package contains only dependency-free domain rules;
/// these two legacy dues modules still depend on backend model types.
pub mod domain {
    pub use sitepulse_domain::domain::*;

    #[path = "../services/dues/dues_calculation.rs"]
    pub mod dues_calculation;
    #[path = "../services/dues/dues_ledger.rs"]
    pub mod dues_ledger;

    pub use dues_calculation::DuesCalculationService;
}
pub mod e2e_clock;
pub mod error;
pub mod finance_book;
pub mod handlers;
pub mod migrations;
pub mod models;
pub mod openapi;
pub mod scheduler;
pub mod security;
pub mod services;
pub mod state;
pub mod tenancy;

pub use error::{AppError, AppResult, ErrorBody, ErrorEnvelope};
