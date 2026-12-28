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

/// A block's display name, always ending in "Blok" (e.g. "A" reads "A Blok").
pub fn block_title(name: &str) -> String {
    if name.to_lowercase().contains("blok") {
        name.to_string()
    } else {
        format!("{name} Blok")
    }
}

#[cfg(test)]
mod block_title_tests {
    use super::block_title;

    #[test]
    fn a_bare_block_name_gets_the_word_blok_once() {
        assert_eq!(block_title("A"), "A Blok");
        assert_eq!(block_title("A Blok"), "A Blok");
    }
}
