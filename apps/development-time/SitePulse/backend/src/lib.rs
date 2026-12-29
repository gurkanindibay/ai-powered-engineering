//! SitePulse backend library.
#![deny(unused_must_use)]

pub mod app;
pub mod audit;
pub mod audit_export;
pub mod audit_filter;
pub mod auth;
pub mod authorization;
pub mod config;
pub mod daily_scheduler;
pub mod db;
pub mod domain;
pub mod e2e_clock;
pub mod error;
pub mod finance_book;
pub mod handlers;
pub mod migrations;
pub mod models;
pub mod money_format;
pub mod openapi;
pub mod period_close_scheduler;
pub mod profile_switching;
pub mod refresh_cookie;
pub mod scheduler;
pub mod security;
pub mod services;
pub mod state;
pub mod tenancy;

pub use error::{AppError, AppResult, ErrorBody, ErrorEnvelope};
