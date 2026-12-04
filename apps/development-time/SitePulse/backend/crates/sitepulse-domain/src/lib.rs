//! Pure domain rules shared across the SitePulse backend workspace.
//!
//! This crate intentionally has no HTTP, persistence, application state, or
//! service dependencies. The source modules remain at the legacy path while
//! consumers migrate to the workspace crate.

#[path = "../../../src/domain/mod.rs"]
pub mod domain;
