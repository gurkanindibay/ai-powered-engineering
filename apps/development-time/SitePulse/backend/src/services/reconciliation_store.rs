//! Typed reconciliation persistence port with PostgreSQL and memory adapters.

use std::future::Future;

use deadpool_postgres::Pool;

use crate::error::AppError;
use crate::models::ReconciliationMatch;
use crate::state::AppState;

pub trait ReconciliationStore {
    fn get_queue<'a>(
        &'a self,
        site_id: Option<&'a str>,
    ) -> impl Future<Output = Result<Vec<ReconciliationMatch>, AppError>> + Send + 'a;
}

pub enum ReconciliationStoreBackend {
    Postgres(PostgresReconciliationStore),
    Memory(Box<MemoryReconciliationStore>),
}

pub struct PostgresReconciliationStore {
    pool: Pool,
}

pub struct MemoryReconciliationStore {
    state: AppState,
}

pub fn reconciliation_store(state: &AppState) -> ReconciliationStoreBackend {
    match state.db_pool() {
        Some(pool) => {
            ReconciliationStoreBackend::Postgres(PostgresReconciliationStore { pool: pool.clone() })
        }
        None => ReconciliationStoreBackend::Memory(Box::new(MemoryReconciliationStore {
            state: state.clone(),
        })),
    }
}

impl ReconciliationStore for ReconciliationStoreBackend {
    #[allow(clippy::manual_async_fn)]
    fn get_queue<'a>(
        &'a self,
        site_id: Option<&'a str>,
    ) -> impl Future<Output = Result<Vec<ReconciliationMatch>, AppError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.get_queue(site_id).await,
                Self::Memory(store) => store.get_queue(site_id).await,
            }
        }
    }
}

impl ReconciliationStore for PostgresReconciliationStore {
    #[allow(clippy::manual_async_fn)]
    fn get_queue<'a>(
        &'a self,
        site_id: Option<&'a str>,
    ) -> impl Future<Output = Result<Vec<ReconciliationMatch>, AppError>> + Send + 'a {
        async move {
            crate::db::fetch_reconciliation_queue_from_db(&self.pool, site_id)
                .await
                .map_err(|error| AppError::Unavailable(error.to_string()))
        }
    }
}

impl ReconciliationStore for MemoryReconciliationStore {
    #[allow(clippy::manual_async_fn)]
    fn get_queue<'a>(
        &'a self,
        site_id: Option<&'a str>,
    ) -> impl Future<Output = Result<Vec<ReconciliationMatch>, AppError>> + Send + 'a {
        async move {
            let inner = self.state.inner.read().await;
            Ok(match site_id {
                Some(target_site) => inner
                    .reconciliation_queue
                    .iter()
                    .filter(|entry| crate::auth::same_id(&entry.site_id, target_site))
                    .cloned()
                    .collect(),
                None => inner.reconciliation_queue.clone(),
            })
        }
    }
}
