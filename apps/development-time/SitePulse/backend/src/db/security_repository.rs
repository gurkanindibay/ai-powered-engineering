//! Connection boundary for security operations. Absence means explicit memory mode;
//! acquisition failures remain errors and never fall back to cached authority.

use crate::authorization::SecurityError;

/// Acquire an attributed security connection, or select the memory adapter.
///
/// # Errors
/// Returns unavailable when configured persistent storage cannot be reached.
pub async fn security_connection(
    pool: Option<&deadpool_postgres::Pool>,
) -> Result<Option<deadpool_postgres::Object>, SecurityError> {
    match pool {
        Some(database) => database
            .get()
            .await
            .map(Some)
            .map_err(|_| SecurityError::Unavailable),
        None => Ok(None),
    }
}
