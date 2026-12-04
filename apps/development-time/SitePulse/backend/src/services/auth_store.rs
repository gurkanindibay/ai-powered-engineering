//! Typed user identity lookup port with PostgreSQL and memory adapters.

use std::future::Future;

use deadpool_postgres::Pool;

use crate::models::User;
use crate::state::AppState;

#[derive(Debug, thiserror::Error)]
pub enum AuthStoreError {
    #[error("Identity storage unavailable")]
    Unavailable,
}

pub trait AuthStore {
    fn find_user_by_email<'a>(
        &'a self,
        email: &'a str,
    ) -> impl Future<Output = Result<Option<User>, AuthStoreError>> + Send + 'a;
}

pub enum AuthStoreBackend {
    Postgres(PostgresAuthStore),
    Memory(Box<MemoryAuthStore>),
}

pub struct PostgresAuthStore {
    pool: Pool,
}

pub struct MemoryAuthStore {
    state: AppState,
}

pub fn auth_store(state: &AppState) -> AuthStoreBackend {
    match state.db_pool() {
        Some(pool) => AuthStoreBackend::Postgres(PostgresAuthStore { pool: pool.clone() }),
        None => AuthStoreBackend::Memory(Box::new(MemoryAuthStore {
            state: state.clone(),
        })),
    }
}

impl AuthStore for AuthStoreBackend {
    #[allow(clippy::manual_async_fn)]
    fn find_user_by_email<'a>(
        &'a self,
        email: &'a str,
    ) -> impl Future<Output = Result<Option<User>, AuthStoreError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.find_user_by_email(email).await,
                Self::Memory(store) => store.find_user_by_email(email).await,
            }
        }
    }
}

impl AuthStore for PostgresAuthStore {
    #[allow(clippy::manual_async_fn)]
    fn find_user_by_email<'a>(
        &'a self,
        email: &'a str,
    ) -> impl Future<Output = Result<Option<User>, AuthStoreError>> + Send + 'a {
        async move {
            crate::db::get_user_by_email(&self.pool, email)
                .await
                .map_err(|_| AuthStoreError::Unavailable)
        }
    }
}

impl AuthStore for MemoryAuthStore {
    #[allow(clippy::manual_async_fn)]
    fn find_user_by_email<'a>(
        &'a self,
        email: &'a str,
    ) -> impl Future<Output = Result<Option<User>, AuthStoreError>> + Send + 'a {
        async move {
            let inner = self.state.inner.read().await;
            Ok(inner
                .users
                .iter()
                .find(|user| crate::domain::email::same_email(&user.email, email))
                .cloned())
        }
    }
}
