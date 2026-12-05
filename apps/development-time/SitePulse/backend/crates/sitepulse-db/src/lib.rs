//! PostgreSQL adapter contracts shared by the compatibility backend.
//!
//! The adapter crate depends on application services and exposes database
//! types outward. Application and domain crates must never depend on this
//! crate.

use sitepulse_app::VirtualIbanService;

pub use deadpool_postgres::Pool as PgPool;

/// PostgreSQL connection and repository failure.
#[derive(Debug, thiserror::Error)]
pub enum RepositoryError {
    #[error("database pool error: {0}")]
    Pool(#[from] deadpool_postgres::PoolError),
    #[error("database query error: {0}")]
    Postgres(#[from] tokio_postgres::Error),
    #[error("{0}")]
    InvalidInput(String),
    #[error("tenant RLS config error: {0}")]
    RlsConfig(String),
}

/// Database operation result used by repository adapters.
pub type DbResult<T> = Result<T, Box<dyn std::error::Error + Send + Sync>>;

/// Refuse invalid virtual IBANs at the persistence boundary.
pub fn validate_virtual_iban_for_storage(iban: &str) -> Result<(), RepositoryError> {
    if VirtualIbanService::validate_tr_iban(iban) {
        Ok(())
    } else {
        Err(RepositoryError::InvalidInput(
            "Virtual IBAN must be a valid Turkish IBAN".to_owned(),
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::{validate_virtual_iban_for_storage, RepositoryError};
    use sitepulse_app::VirtualIbanService;

    #[test]
    fn accepts_a_generated_virtual_iban_for_persistence() {
        let iban = VirtualIbanService::generate_virtual_iban("00205", "site-1", "A", 14)
            .expect("fixture parameters produce a valid IBAN");

        assert!(validate_virtual_iban_for_storage(&iban).is_ok());
    }

    #[test]
    fn rejects_an_invalid_virtual_iban_before_persistence() {
        assert!(matches!(
            validate_virtual_iban_for_storage("not-an-iban"),
            Err(RepositoryError::InvalidInput(_))
        ));
    }
}
