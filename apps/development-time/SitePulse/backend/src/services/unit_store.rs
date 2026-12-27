//! Typed unit persistence port with separate PostgreSQL and memory adapters.

use deadpool_postgres::Pool;
use std::future::Future;

use crate::error::AppError;
use crate::models::{BlockDto, CreateHouseTypeRequest, HouseTypeTariff, UnitDto};
use crate::state::AppState;
use rust_decimal::Decimal;

pub trait UnitStore {
    fn create_house_type<'a>(
        &'a self,
        site_id: &'a str,
        request: CreateHouseTypeRequest,
    ) -> impl Future<Output = Result<HouseTypeTariff, AppError>> + Send + 'a;

    fn update_house_type<'a>(
        &'a self,
        site_id: &'a str,
        id: &'a str,
        request: CreateHouseTypeRequest,
    ) -> impl Future<Output = Result<HouseTypeTariff, AppError>> + Send + 'a;

    fn delete_house_type<'a>(
        &'a self,
        site_id: &'a str,
        id: &'a str,
    ) -> impl Future<Output = Result<(), AppError>> + Send + 'a;

    fn get_house_types_for_site<'a>(
        &'a self,
        site_id: &'a str,
    ) -> impl Future<Output = Result<Vec<HouseTypeTariff>, AppError>> + Send + 'a;

    fn get_blocks_for_site<'a>(
        &'a self,
        site_id: &'a str,
    ) -> impl Future<Output = Result<Vec<BlockDto>, AppError>> + Send + 'a;

    fn get_units_for_site<'a>(
        &'a self,
        site_id: &'a str,
        block_id: Option<&'a str>,
    ) -> impl Future<Output = Result<Vec<UnitDto>, AppError>> + Send + 'a;
}

pub enum UnitStoreBackend {
    Postgres(PostgresUnitStore),
    Memory(Box<MemoryUnitStore>),
}

pub struct PostgresUnitStore {
    pool: Pool,
}

pub struct MemoryUnitStore {
    state: AppState,
}

pub fn unit_store(state: &AppState) -> UnitStoreBackend {
    match state.db_pool() {
        Some(pool) => UnitStoreBackend::Postgres(PostgresUnitStore { pool: pool.clone() }),
        None => UnitStoreBackend::Memory(Box::new(MemoryUnitStore {
            state: state.clone(),
        })),
    }
}

impl UnitStore for UnitStoreBackend {
    #[allow(clippy::manual_async_fn)]
    fn create_house_type<'a>(
        &'a self,
        site_id: &'a str,
        request: CreateHouseTypeRequest,
    ) -> impl Future<Output = Result<HouseTypeTariff, AppError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.create_house_type(site_id, request).await,
                Self::Memory(store) => store.create_house_type(site_id, request).await,
            }
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn update_house_type<'a>(
        &'a self,
        site_id: &'a str,
        id: &'a str,
        request: CreateHouseTypeRequest,
    ) -> impl Future<Output = Result<HouseTypeTariff, AppError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.update_house_type(site_id, id, request).await,
                Self::Memory(store) => store.update_house_type(site_id, id, request).await,
            }
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn delete_house_type<'a>(
        &'a self,
        site_id: &'a str,
        id: &'a str,
    ) -> impl Future<Output = Result<(), AppError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.delete_house_type(site_id, id).await,
                Self::Memory(store) => store.delete_house_type(site_id, id).await,
            }
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn get_house_types_for_site<'a>(
        &'a self,
        site_id: &'a str,
    ) -> impl Future<Output = Result<Vec<HouseTypeTariff>, AppError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.get_house_types_for_site(site_id).await,
                Self::Memory(store) => store.get_house_types_for_site(site_id).await,
            }
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn get_blocks_for_site<'a>(
        &'a self,
        site_id: &'a str,
    ) -> impl Future<Output = Result<Vec<BlockDto>, AppError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.get_blocks_for_site(site_id).await,
                Self::Memory(store) => store.get_blocks_for_site(site_id).await,
            }
        }
    }

    // Keep the future Send so handlers can use this adapter in Axum futures.
    #[allow(clippy::manual_async_fn)]
    fn get_units_for_site<'a>(
        &'a self,
        site_id: &'a str,
        block_id: Option<&'a str>,
    ) -> impl Future<Output = Result<Vec<UnitDto>, AppError>> + Send + 'a {
        async move {
            match self {
                Self::Postgres(store) => store.get_units_for_site(site_id, block_id).await,
                Self::Memory(store) => store.get_units_for_site(site_id, block_id).await,
            }
        }
    }
}

fn map_house_type_db_error(err: crate::db::site_admin_repository::HouseTypeDbError) -> AppError {
    use crate::db::site_admin_repository::HouseTypeDbError;
    match err {
        HouseTypeDbError::Invalid(message) => AppError::Validation(message, None),
        HouseTypeDbError::NotFound(message) => AppError::NotFound(message),
        HouseTypeDbError::Conflict(message) => AppError::Conflict(message),
        HouseTypeDbError::Unavailable(message) => AppError::Unavailable(message),
    }
}

impl UnitStore for PostgresUnitStore {
    #[allow(clippy::manual_async_fn)]
    fn create_house_type<'a>(
        &'a self,
        site_id: &'a str,
        request: CreateHouseTypeRequest,
    ) -> impl Future<Output = Result<HouseTypeTariff, AppError>> + Send + 'a {
        async move {
            let site_numeric = crate::db::require_id("entity", site_id)
                .map_err(|error| AppError::Validation(error.to_string(), None))?;
            let mut tariff = crate::db::site_admin_repository::create_house_type_in_db(
                &self.pool,
                site_numeric,
                request.type_name.trim(),
                request.dues_amount,
                &request.description,
            )
            .await
            .map_err(map_house_type_db_error)?;
            tariff.site_id = site_id.to_string();
            Ok(tariff)
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn update_house_type<'a>(
        &'a self,
        site_id: &'a str,
        id: &'a str,
        request: CreateHouseTypeRequest,
    ) -> impl Future<Output = Result<HouseTypeTariff, AppError>> + Send + 'a {
        async move {
            let site_numeric = crate::db::require_id("entity", site_id)
                .map_err(|error| AppError::Validation(error.to_string(), None))?;
            let mut tariff = crate::db::site_admin_repository::update_house_type_in_db(
                &self.pool,
                site_numeric,
                id,
                request.type_name.trim(),
                request.dues_amount,
                &request.description,
            )
            .await
            .map_err(map_house_type_db_error)?;
            tariff.site_id = site_id.to_string();
            Ok(tariff)
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn delete_house_type<'a>(
        &'a self,
        site_id: &'a str,
        id: &'a str,
    ) -> impl Future<Output = Result<(), AppError>> + Send + 'a {
        async move {
            let site_numeric = crate::db::require_id("entity", site_id)
                .map_err(|error| AppError::Validation(error.to_string(), None))?;
            crate::db::site_admin_repository::delete_house_type_in_db(&self.pool, site_numeric, id)
                .await
                .map_err(|error| AppError::Unavailable(format!("house type deletion: {error}")))
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn get_house_types_for_site<'a>(
        &'a self,
        site_id: &'a str,
    ) -> impl Future<Output = Result<Vec<HouseTypeTariff>, AppError>> + Send + 'a {
        async move {
            let site_id = crate::db::require_id("entity", site_id)
                .map_err(|error| AppError::Validation(error.to_string(), None))?;
            crate::db::site_admin_repository::list_house_types_in_db(&self.pool, site_id)
                .await
                .map_err(|error| AppError::Unavailable(format!("house type listing: {error}")))
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn get_blocks_for_site<'a>(
        &'a self,
        site_id: &'a str,
    ) -> impl Future<Output = Result<Vec<BlockDto>, AppError>> + Send + 'a {
        async move {
            crate::db::get_blocks_for_site_from_db(&self.pool, site_id)
                .await
                .map_err(|error| AppError::Unavailable(format!("block listing: {error}")))
        }
    }

    // Keep the future Send so handlers can use this adapter in Axum futures.
    #[allow(clippy::manual_async_fn)]
    fn get_units_for_site<'a>(
        &'a self,
        site_id: &'a str,
        block_id: Option<&'a str>,
    ) -> impl Future<Output = Result<Vec<UnitDto>, AppError>> + Send + 'a {
        async move {
            crate::db::get_units_for_site_from_db(&self.pool, site_id, block_id)
                .await
                .map_err(|e| {
                tracing::error!(site_id = %site_id, error = %e, "Failed to load units from database");
                AppError::Internal(e.to_string())
            })
        }
    }
}

impl UnitStore for MemoryUnitStore {
    #[allow(clippy::manual_async_fn)]
    fn create_house_type<'a>(
        &'a self,
        site_id: &'a str,
        request: CreateHouseTypeRequest,
    ) -> impl Future<Output = Result<HouseTypeTariff, AppError>> + Send + 'a {
        async move {
            let site_numeric = crate::db::parse_id_to_i64(site_id);
            let trimmed = request.type_name.trim();
            let mut inner = self.state.inner.write().await;
            if let Some(existing) = inner.house_types.iter().find(|house_type| {
                (house_type.site_id == site_id
                    || (site_numeric.is_some()
                        && crate::db::parse_id_to_i64(&house_type.site_id) == site_numeric))
                    && house_type.type_name.trim().eq_ignore_ascii_case(trimmed)
            }) {
                return Err(AppError::Conflict(
                    crate::db::site_admin_repository::duplicate_house_type_message(
                        &existing.type_name,
                        existing.dues_amount,
                    ),
                ));
            }
            let next_id = inner
                .house_types
                .iter()
                .filter_map(|house_type| crate::db::parse_id_to_i64(&house_type.id))
                .max()
                .unwrap_or(0)
                + 1;
            let tariff = HouseTypeTariff {
                id: next_id.to_string(),
                site_id: site_id.to_string(),
                type_name: trimmed.to_string(),
                dues_amount: request.dues_amount,
                description: request.description,
            };
            inner.house_types.push(tariff.clone());
            Ok(tariff)
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn update_house_type<'a>(
        &'a self,
        site_id: &'a str,
        id: &'a str,
        request: CreateHouseTypeRequest,
    ) -> impl Future<Output = Result<HouseTypeTariff, AppError>> + Send + 'a {
        async move {
            let site_numeric = crate::db::parse_id_to_i64(site_id);
            let trimmed = request.type_name.trim();
            let mut inner = self.state.inner.write().await;
            let same_site = |house_type: &HouseTypeTariff| {
                house_type.site_id == site_id
                    || (site_numeric.is_some()
                        && crate::db::parse_id_to_i64(&house_type.site_id) == site_numeric)
            };
            let Some(position) = inner
                .house_types
                .iter()
                .position(|house_type| same_site(house_type) && house_type.id == id)
            else {
                return Err(AppError::NotFound("Konut tipi bulunamadı.".to_string()));
            };
            if let Some(conflict) = inner.house_types.iter().find(|house_type| {
                same_site(house_type)
                    && house_type.id != id
                    && house_type.type_name.trim().eq_ignore_ascii_case(trimmed)
            }) {
                return Err(AppError::Conflict(
                    crate::db::site_admin_repository::duplicate_house_type_message(
                        &conflict.type_name,
                        conflict.dues_amount,
                    ),
                ));
            }
            let old_name = inner.house_types[position].type_name.clone();
            let tariff = HouseTypeTariff {
                id: id.to_string(),
                site_id: inner.house_types[position].site_id.clone(),
                type_name: trimmed.to_string(),
                dues_amount: request.dues_amount,
                description: request.description,
            };
            inner.house_types[position] = tariff.clone();
            if old_name != trimmed {
                for unit in &mut inner.units {
                    if crate::auth::same_id(&unit.site_id, site_id)
                        && unit
                            .house_type
                            .as_deref()
                            .is_some_and(|ht| ht.eq_ignore_ascii_case(&old_name))
                    {
                        unit.house_type = Some(trimmed.to_string());
                    }
                }
            }
            Ok(tariff)
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn delete_house_type<'a>(
        &'a self,
        site_id: &'a str,
        id: &'a str,
    ) -> impl Future<Output = Result<(), AppError>> + Send + 'a {
        async move {
            let mut inner = self.state.inner.write().await;
            inner.house_types.retain(|house_type| {
                house_type.id != id || !crate::auth::same_id(&house_type.site_id, site_id)
            });
            Ok(())
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn get_house_types_for_site<'a>(
        &'a self,
        site_id: &'a str,
    ) -> impl Future<Output = Result<Vec<HouseTypeTariff>, AppError>> + Send + 'a {
        async move {
            let site_numeric = crate::db::parse_id_to_i64(site_id);
            let inner = self.state.inner.read().await;
            let list: Vec<_> = inner
                .house_types
                .iter()
                .filter(|house_type| {
                    house_type.site_id == site_id
                        || (site_numeric.is_some()
                            && crate::db::parse_id_to_i64(&house_type.site_id) == site_numeric)
                })
                .cloned()
                .collect();
            if !list.is_empty() {
                return Ok(list);
            }
            Ok(default_house_types(site_id))
        }
    }

    #[allow(clippy::manual_async_fn)]
    fn get_blocks_for_site<'a>(
        &'a self,
        site_id: &'a str,
    ) -> impl Future<Output = Result<Vec<BlockDto>, AppError>> + Send + 'a {
        async move {
            let site_numeric = crate::db::parse_id_to_i64(site_id);
            let inner = self.state.inner.read().await;
            let mut blocks: Vec<BlockDto> = inner
                .blocks
                .iter()
                .filter(|block| {
                    block.site_id == site_id
                        || (site_numeric.is_some()
                            && crate::db::parse_id_to_i64(&block.site_id) == site_numeric)
                })
                .cloned()
                .collect();
            let site_exists = inner.sites.iter().any(|site| {
                site.id == site_id
                    || (site_numeric.is_some()
                        && crate::db::parse_id_to_i64(&site.id) == site_numeric)
            });
            if !site_exists && blocks.is_empty() {
                blocks = vec![
                    BlockDto {
                        id: "b-1".to_string(),
                        site_id: site_id.to_string(),
                        block_name: "A Blok".to_string(),
                        total_floors: 10,
                    },
                    BlockDto {
                        id: "b-2".to_string(),
                        site_id: site_id.to_string(),
                        block_name: "B Blok".to_string(),
                        total_floors: 10,
                    },
                ];
            }
            let mut unique = Vec::new();
            for block in blocks {
                if !unique.iter().any(|existing: &BlockDto| {
                    existing.block_name.eq_ignore_ascii_case(&block.block_name)
                }) {
                    unique.push(block);
                }
            }
            Ok(unique)
        }
    }

    // Keep the future Send so handlers can use this adapter in Axum futures.
    #[allow(clippy::manual_async_fn)]
    fn get_units_for_site<'a>(
        &'a self,
        site_id: &'a str,
        block_id: Option<&'a str>,
    ) -> impl Future<Output = Result<Vec<UnitDto>, AppError>> + Send + 'a {
        async move {
            let site_numeric = match crate::db::require_id("entity", site_id) {
                Ok(id) => id,
                Err(_) => return Ok(Vec::new()),
            };

            // In-memory fallback
            let inner = self.state.inner.read().await;
            let mut list = Vec::new();
            for u in &inner.units {
                if u.site_id == site_id
                    || crate::db::parse_id_to_i64(&u.site_id) == Some(site_numeric)
                {
                    let blk_name = inner
                        .blocks
                        .iter()
                        .find(|b| b.id == u.block_id)
                        .map(|b| b.block_name.clone())
                        .unwrap_or_else(|| "A".to_string());
                    let clean_block = blk_name
                        .trim()
                        .trim_end_matches(" Blok")
                        .trim_end_matches(" blok")
                        .trim_end_matches(" BLOK")
                        .trim();
                    let label = format!("{}-{:02}", clean_block, u.unit_number);

                    let occ_status = if u.tenant_user_id.is_some() {
                        "TENANT_OCCUPIED"
                    } else if u.owner_user_id.is_some() {
                        "OWNER_OCCUPIED"
                    } else {
                        "VACANT"
                    };

                    list.push(crate::models::UnitDto {
                        id: u.id.clone(),
                        site_id: site_id.to_string(),
                        block_id: u.block_id.clone(),
                        block_name: blk_name,
                        unit_number: u.unit_number,
                        floor: u.floor,
                        label,
                        owner_person_id: u.owner_user_id.clone(),
                        tenant_person_id: u.tenant_user_id.clone(),
                        virtual_iban: u.virtual_iban.clone(),
                        occupancy_status: occ_status.to_string(),
                    });
                }
            }
            list.sort_by(|a, b| {
                a.block_name
                    .cmp(&b.block_name)
                    .then_with(|| a.unit_number.cmp(&b.unit_number))
            });
            if let Some(b_id) = block_id {
                list.retain(|u| u.block_id == b_id);
            }
            Ok(list)
        }
    }
}

fn default_house_types(site_id: &str) -> Vec<HouseTypeTariff> {
    [
        ("1", "1+1", 1000, "1 Oda 1 Salon"),
        ("2", "2+1", 1400, "2 Oda 1 Salon"),
        ("3", "3+1", 1800, "3 Oda 1 Salon"),
        ("4", "4+1", 2200, "4 Oda 1 Salon"),
        ("5", "Dublex", 2500, "Çatı Dubleks / Bahçe Katı"),
    ]
    .into_iter()
    .map(
        |(id, type_name, dues_amount, description)| HouseTypeTariff {
            id: id.to_string(),
            site_id: site_id.to_string(),
            type_name: type_name.to_string(),
            dues_amount: Decimal::from(dues_amount),
            description: Some(description.to_string()),
        },
    )
    .collect()
}
