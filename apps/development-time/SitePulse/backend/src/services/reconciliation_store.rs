//! Typed reconciliation persistence port with PostgreSQL and memory adapters.

use std::future::Future;

use deadpool_postgres::Pool;

use crate::error::AppError;
use crate::models::{DuesLiability, ReconciliationMatch, RegisteredSenderIbanDto};
use crate::state::AppState;

pub trait ReconciliationStore {
    fn get_queue<'a>(
        &'a self,
        site_id: Option<&'a str>,
    ) -> impl Future<Output = Result<Vec<ReconciliationMatch>, AppError>> + Send + 'a;

    fn get_sender_iban_mapping<'a>(
        &'a self,
        iban: &'a str,
    ) -> impl Future<Output = Result<Option<(String, String)>, AppError>> + Send + 'a;

    fn list_sender_ibans<'a>(
        &'a self,
        site_id: &'a str,
        unit_id: &'a str,
    ) -> impl Future<Output = Result<Vec<RegisteredSenderIbanDto>, AppError>> + Send + 'a;

    fn get_active_bank_account_site<'a>(
        &'a self,
        iban: &'a str,
    ) -> impl Future<Output = Result<Option<(String, String)>, AppError>> + Send + 'a;

    fn save_staged_match<'a>(
        &'a self,
        item: &'a ReconciliationMatch,
        site_id: &'a str,
        site_bank_id: Option<i64>,
    ) -> impl Future<Output = Result<(), AppError>> + Send + 'a;

    /// Collectable liabilities of the site, read from where posting reads them.
    fn open_dues<'a>(
        &'a self,
        site_id: &'a str,
    ) -> impl Future<Output = Result<Vec<DuesLiability>, AppError>> + Send + 'a;

    /// Principal payments of each listed liability, as `(date, amount)`. The flag
    /// says whether any principal has been paid at all.
    fn principal_histories<'a>(
        &'a self,
        site_id: &'a str,
        dues: &'a [(String, bool)],
    ) -> impl Future<Output = Result<PrincipalHistories, AppError>> + Send + 'a;
}

/// Principal payment history per liability id.
pub type PrincipalHistories =
    std::collections::HashMap<String, Vec<(chrono::NaiveDate, rust_decimal::Decimal)>>;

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

    #[allow(clippy::manual_async_fn)]
    fn get_sender_iban_mapping<'a>(
        &'a self,
        iban: &'a str,
    ) -> impl Future<Output = Result<Option<(String, String)>, AppError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.get_sender_iban_mapping(iban).await,
                Self::Memory(store) => store.get_sender_iban_mapping(iban).await,
            }
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn list_sender_ibans<'a>(
        &'a self,
        site_id: &'a str,
        unit_id: &'a str,
    ) -> impl Future<Output = Result<Vec<RegisteredSenderIbanDto>, AppError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.list_sender_ibans(site_id, unit_id).await,
                Self::Memory(store) => store.list_sender_ibans(site_id, unit_id).await,
            }
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn get_active_bank_account_site<'a>(
        &'a self,
        iban: &'a str,
    ) -> impl Future<Output = Result<Option<(String, String)>, AppError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.get_active_bank_account_site(iban).await,
                Self::Memory(store) => store.get_active_bank_account_site(iban).await,
            }
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn save_staged_match<'a>(
        &'a self,
        item: &'a ReconciliationMatch,
        site_id: &'a str,
        site_bank_id: Option<i64>,
    ) -> impl Future<Output = Result<(), AppError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.save_staged_match(item, site_id, site_bank_id).await,
                Self::Memory(store) => store.save_staged_match(item, site_id, site_bank_id).await,
            }
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn open_dues<'a>(
        &'a self,
        site_id: &'a str,
    ) -> impl Future<Output = Result<Vec<DuesLiability>, AppError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.open_dues(site_id).await,
                Self::Memory(store) => store.open_dues(site_id).await,
            }
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn principal_histories<'a>(
        &'a self,
        site_id: &'a str,
        dues: &'a [(String, bool)],
    ) -> impl Future<Output = Result<PrincipalHistories, AppError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.principal_histories(site_id, dues).await,
                Self::Memory(store) => store.principal_histories(site_id, dues).await,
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

    #[allow(clippy::manual_async_fn)]
    fn get_sender_iban_mapping<'a>(
        &'a self,
        iban: &'a str,
    ) -> impl Future<Output = Result<Option<(String, String)>, AppError>> + Send + 'a {
        async move {
            crate::db::find_unit_for_remembered_sender_iban(&self.pool, iban)
                .await
                .map_err(|error| AppError::Unavailable(error.to_string()))
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn list_sender_ibans<'a>(
        &'a self,
        site_id: &'a str,
        unit_id: &'a str,
    ) -> impl Future<Output = Result<Vec<RegisteredSenderIbanDto>, AppError>> + Send + 'a {
        async move {
            let rows =
                crate::db::list_remembered_sender_ibans_for_unit(&self.pool, site_id, unit_id)
                    .await
                    .map_err(|error| AppError::Unavailable(error.to_string()))?;
            Ok(rows
                .into_iter()
                .map(|(sender_iban, label, bank_name)| RegisteredSenderIbanDto {
                    formatted_iban: crate::services::VirtualIbanService::format_for_display(
                        &sender_iban,
                    ),
                    sender_iban,
                    label,
                    bank_name,
                })
                .collect())
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn get_active_bank_account_site<'a>(
        &'a self,
        iban: &'a str,
    ) -> impl Future<Output = Result<Option<(String, String)>, AppError>> + Send + 'a {
        async move {
            crate::db::find_site_for_active_iban(&self.pool, iban)
                .await
                .map_err(|error| AppError::Unavailable(error.to_string()))
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn save_staged_match<'a>(
        &'a self,
        item: &'a ReconciliationMatch,
        site_id: &'a str,
        site_bank_id: Option<i64>,
    ) -> impl Future<Output = Result<(), AppError>> + Send + 'a {
        async move {
            crate::services::ReconciliationService::save_match_for_site(
                &self.pool,
                item,
                site_id,
                site_bank_id,
            )
            .await
            .map_err(|error| AppError::Unavailable(error.to_string()))
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn open_dues<'a>(
        &'a self,
        site_id: &'a str,
    ) -> impl Future<Output = Result<Vec<DuesLiability>, AppError>> + Send + 'a {
        async move {
            crate::db::load_site_open_dues(&self.pool, site_id)
                .await
                .map_err(|error| AppError::Unavailable(error.to_string()))
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn principal_histories<'a>(
        &'a self,
        site_id: &'a str,
        dues: &'a [(String, bool)],
    ) -> impl Future<Output = Result<PrincipalHistories, AppError>> + Send + 'a {
        async move {
            crate::db::load_principal_histories(&self.pool, site_id, dues)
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

    #[allow(clippy::manual_async_fn)]
    fn get_sender_iban_mapping<'a>(
        &'a self,
        iban: &'a str,
    ) -> impl Future<Output = Result<Option<(String, String)>, AppError>> + Send + 'a {
        async move {
            let inner = self.state.inner.read().await;
            let mapping = inner.remembered_sender_ibans.get(iban).and_then(|unit_id| {
                inner
                    .units
                    .iter()
                    .find(|unit| unit.id == *unit_id)
                    .map(|unit| (unit.id.clone(), unit.site_id.clone()))
            });
            Ok(mapping)
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn list_sender_ibans<'a>(
        &'a self,
        site_id: &'a str,
        unit_id: &'a str,
    ) -> impl Future<Output = Result<Vec<RegisteredSenderIbanDto>, AppError>> + Send + 'a {
        async move {
            let inner = self.state.inner.read().await;
            let mut accounts = Vec::new();
            for (iban, mapped_unit_id) in &inner.remembered_sender_ibans {
                if mapped_unit_id == unit_id
                    && inner
                        .units
                        .iter()
                        .any(|unit| unit.id == *unit_id && unit.site_id == site_id)
                {
                    let (label, bank_name) = inner
                        .sender_iban_metadata
                        .get(iban)
                        .cloned()
                        .unwrap_or((None, None));
                    accounts.push(RegisteredSenderIbanDto {
                        sender_iban: iban.clone(),
                        formatted_iban: crate::services::VirtualIbanService::format_for_display(
                            iban,
                        ),
                        label,
                        bank_name,
                    });
                }
            }
            accounts.sort_by(|left, right| left.sender_iban.cmp(&right.sender_iban));
            Ok(accounts)
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn get_active_bank_account_site<'a>(
        &'a self,
        iban: &'a str,
    ) -> impl Future<Output = Result<Option<(String, String)>, AppError>> + Send + 'a {
        async move {
            let inner = self.state.inner.read().await;
            Ok(inner
                .site_bank_accounts
                .iter()
                .find(|account| {
                    account.is_active
                        && account.iban.replace(' ', "").to_uppercase()
                            == iban.replace(' ', "").to_uppercase()
                })
                .map(|account| (account.site_id.clone(), account.id.clone())))
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn save_staged_match<'a>(
        &'a self,
        _item: &'a ReconciliationMatch,
        _site_id: &'a str,
        _site_bank_id: Option<i64>,
    ) -> impl Future<Output = Result<(), AppError>> + Send + 'a {
        async move { Ok(()) }
    }

    #[allow(clippy::manual_async_fn)]
    fn open_dues<'a>(
        &'a self,
        site_id: &'a str,
    ) -> impl Future<Output = Result<Vec<DuesLiability>, AppError>> + Send + 'a {
        async move {
            let inner = self.state.inner.read().await;
            let units: std::collections::HashSet<&str> = inner
                .units
                .iter()
                .filter(|unit| crate::auth::same_id(&unit.site_id, site_id))
                .map(|unit| unit.id.as_str())
                .collect();
            Ok(inner
                .dues
                .iter()
                .filter(|due| due.status.is_collectable() && units.contains(due.unit_id.as_str()))
                .cloned()
                .collect())
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn principal_histories<'a>(
        &'a self,
        _site_id: &'a str,
        dues: &'a [(String, bool)],
    ) -> impl Future<Output = Result<PrincipalHistories, AppError>> + Send + 'a {
        async move {
            let inner = self.state.inner.read().await;
            let ids: Vec<String> = dues.iter().map(|(id, _)| id.clone()).collect();
            Ok(crate::services::payment_tracking_service::memory_principal_histories(&inner, &ids))
        }
    }
}
