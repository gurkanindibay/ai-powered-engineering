use super::*;

impl SiteAdminService {
    pub async fn add_unit_member(
        &self,
        site_id: &str,
        unit_id: &str,
        full_name: &str,
        phone: &str,
        email: &str,
        relationship: &str,
    ) -> SiteAdminResult<UnitMemberDto> {
        if full_name.trim().is_empty() {
            return Err(SiteAdminError::Invalid(
                "Sakin adı soyadı boş olamaz.".to_string(),
            ));
        }
        // A household member (a child, for example) may have no address; one that is given must be valid.
        if !email.trim().is_empty() {
            validate_email(email)?;
        }
        if !phone.trim().is_empty() {
            validate_phone(phone)?;
        }

        // F5: one of the fixed codes (legacy labels are read, unknown text is refused).
        let relationship_val =
            crate::domain::household_relationship::HouseholdRelationship::from_input(relationship)
                .ok_or_else(|| {
                    SiteAdminError::Invalid(
                        crate::domain::household_relationship::UNKNOWN_RELATIONSHIP.to_string(),
                    )
                })?
                .as_str();

        // Persist into the canonical household table; it resolves the unit's active
        // occupancy and links the person by email. The returned id is the real identifier.
        let member_id = match self.state.pool {
            Some(ref pool) => crate::db::save_unit_member(
                pool,
                site_id,
                unit_id,
                full_name,
                relationship_val,
                phone,
                email,
            )
            .await
            .map_err(SiteAdminError::from)?,
            None => 0,
        };

        let member = UnitMemberDto {
            resident_id: member_id.to_string(),
            full_name: full_name.to_string(),
            relationship: relationship_val.to_string(),
            phone: phone.to_string(),
            email: crate::domain::email::NormalizedEmail::normalize(email),
            is_owner: false,
            occupancy_id: None,
            person_id: None,
            resident_user_id: None,
        };

        let mut inner = self.state.inner.write().await;
        for key in &[
            unit_id.to_string(),
            format!("d-{}", unit_id),
            format!("unit-{}", unit_id),
        ] {
            inner
                .unit_members
                .entry(key.clone())
                .or_default()
                .push(member.clone());
        }

        Ok(member)
    }

    pub async fn delete_unit_member(
        &self,
        site_id: &str,
        unit_id: &str,
        resident_id: &str,
    ) -> SiteAdminResult<()> {
        if let Some(ref pool) = self.state.pool {
            let site_num =
                crate::db::require_id("entity", site_id).map_err(SiteAdminError::Invalid)?;
            let unit_id_num =
                crate::db::require_id("entity", unit_id).map_err(SiteAdminError::Invalid)?;
            let member_id = crate::db::parse_id_to_i64(resident_id);
            crate::db::site_admin_unit_update_repository::delete_unit_member_in_db(
                pool,
                site_num,
                unit_id_num,
                member_id,
            )
            .await
            .map_err(SiteAdminError::Internal)?;
        }

        let mut inner = self.state.inner.write().await;
        for key in &[
            unit_id.to_string(),
            format!("d-{}", unit_id),
            format!("unit-{}", unit_id),
        ] {
            if let Some(members) = inner.unit_members.get_mut(key) {
                members.retain(|m| m.resident_id != resident_id && m.full_name != resident_id);
            }
        }
        Ok(())
    }

    #[allow(clippy::too_many_arguments)]
    pub async fn update_unit_member(
        &self,
        site_id: &str,
        unit_id: &str,
        resident_id: &str,
        full_name: &str,
        phone: &str,
        email: &str,
        relationship: &str,
    ) -> SiteAdminResult<()> {
        let relationship =
            crate::domain::household_relationship::HouseholdRelationship::from_input(relationship)
                .ok_or_else(|| {
                    SiteAdminError::Invalid(
                        crate::domain::household_relationship::UNKNOWN_RELATIONSHIP.to_string(),
                    )
                })?
                .as_str();
        if let Some(ref pool) = self.state.pool {
            let site_num =
                crate::db::require_id("entity", site_id).map_err(SiteAdminError::Invalid)?;
            let unit_id_num =
                crate::db::require_id("entity", unit_id).map_err(SiteAdminError::Invalid)?;
            let member_id = crate::db::parse_id_to_i64(resident_id);
            crate::db::site_admin_unit_update_repository::update_unit_member_in_db(
                pool,
                site_num,
                unit_id_num,
                member_id,
                full_name,
                phone,
                email,
                relationship,
            )
            .await
            .map_err(SiteAdminError::Internal)?;
        }

        let mut inner = self.state.inner.write().await;
        for key in &[
            unit_id.to_string(),
            format!("d-{}", unit_id),
            format!("unit-{}", unit_id),
        ] {
            if let Some(members) = inner.unit_members.get_mut(key) {
                for m in members.iter_mut() {
                    if m.resident_id == resident_id || m.full_name == resident_id {
                        m.full_name = full_name.to_string();
                        m.phone = phone.to_string();
                        m.email = email.to_string();
                        m.relationship = relationship.to_string();
                    }
                }
            }
        }
        Ok(())
    }

    pub async fn get_house_types_for_site(
        &self,
        site_id: &str,
    ) -> Vec<crate::models::HouseTypeTariff> {
        let site_numeric = crate::db::parse_id_to_i64(site_id).unwrap_or(0);

        // 1. Try DB first if pool available
        if let Some(ref pool) = self.state.pool {
            if let Some(rows) =
                crate::db::site_admin_repository::list_house_types_in_db(pool, site_numeric).await
            {
                return rows;
            }
        }

        // 2. Read from in-memory state
        let inner = self.state.inner.read().await;
        let list: Vec<_> = inner
            .house_types
            .iter()
            .filter(|h| {
                h.site_id == site_id || crate::db::parse_id_to_i64(&h.site_id) == Some(site_numeric)
            })
            .cloned()
            .collect();
        if !list.is_empty() {
            return list;
        }

        // 3. Defaults fallback
        vec![
            crate::models::HouseTypeTariff {
                id: "1".to_string(),
                site_id: site_id.to_string(),
                type_name: "1+1".to_string(),
                dues_amount: Decimal::from(1000),
                description: Some("1 Oda 1 Salon".to_string()),
            },
            crate::models::HouseTypeTariff {
                id: "2".to_string(),
                site_id: site_id.to_string(),
                type_name: "2+1".to_string(),
                dues_amount: Decimal::from(1400),
                description: Some("2 Oda 1 Salon".to_string()),
            },
            crate::models::HouseTypeTariff {
                id: "3".to_string(),
                site_id: site_id.to_string(),
                type_name: "3+1".to_string(),
                dues_amount: Decimal::from(1800),
                description: Some("3 Oda 1 Salon".to_string()),
            },
            crate::models::HouseTypeTariff {
                id: "4".to_string(),
                site_id: site_id.to_string(),
                type_name: "4+1".to_string(),
                dues_amount: Decimal::from(2200),
                description: Some("4 Oda 1 Salon".to_string()),
            },
            crate::models::HouseTypeTariff {
                id: "5".to_string(),
                site_id: site_id.to_string(),
                type_name: "Dublex".to_string(),
                dues_amount: Decimal::from(2500),
                description: Some("Çatı Dubleks / Bahçe Katı".to_string()),
            },
        ]
    }

    pub async fn create_or_update_house_type(
        &self,
        site_id: &str,
        request: crate::models::CreateHouseTypeRequest,
    ) -> SiteAdminResult<crate::models::HouseTypeTariff> {
        if request.type_name.trim().is_empty() {
            return Err(SiteAdminError::Invalid(
                "Konut tipi adı boş olamaz (örn: 3+1).".to_string(),
            ));
        }
        if request.dues_amount <= Decimal::ZERO {
            return Err(SiteAdminError::Invalid(
                "Aidat tutarı sıfırdan büyük olmalıdır.".to_string(),
            ));
        }
        let site_numeric =
            crate::db::require_id("entity", site_id).map_err(SiteAdminError::Invalid)?;
        let type_name_trimmed = request.type_name.trim().to_string();

        let id_str = if let Some(ref pool) = self.state.pool {
            crate::db::site_admin_repository::upsert_house_type_in_db(
                pool,
                site_numeric,
                &type_name_trimmed,
                request.dues_amount,
                &request.description,
            )
            .await
            .map_err(SiteAdminError::Internal)?
        } else {
            let inner = self.state.inner.read().await;
            let max_id = inner
                .house_types
                .iter()
                .filter_map(|h| crate::db::parse_id_to_i64(&h.id))
                .max()
                .unwrap_or(0);
            (max_id + 1).to_string()
        };

        let tariff = crate::models::HouseTypeTariff {
            id: id_str,
            site_id: site_id.to_string(),
            type_name: type_name_trimmed,
            dues_amount: request.dues_amount,
            description: request.description,
        };

        // Update in-memory state
        let mut inner = self.state.inner.write().await;
        if let Some(pos) = inner.house_types.iter().position(|h| {
            (h.site_id == site_id || crate::db::parse_id_to_i64(&h.site_id) == Some(site_numeric))
                && h.type_name.eq_ignore_ascii_case(&tariff.type_name)
        }) {
            inner.house_types[pos] = tariff.clone();
        } else {
            inner.house_types.push(tariff.clone());
        }

        Ok(tariff)
    }

    pub async fn delete_house_type(&self, site_id: &str, id: &str) -> SiteAdminResult<()> {
        let site_numeric =
            crate::db::require_id("entity", site_id).map_err(SiteAdminError::Invalid)?;
        if let Some(ref pool) = self.state.pool {
            crate::db::site_admin_repository::delete_house_type_in_db(pool, site_numeric, id)
                .await
                .map_err(SiteAdminError::Internal)?;
        }
        let mut inner = self.state.inner.write().await;
        inner.house_types.retain(|h| h.id != id);
        Ok(())
    }

    pub async fn get_blocks_for_site(&self, site_id: &str) -> Vec<crate::models::BlockDto> {
        if let Some(ref pool) = self.state.pool {
            if let Ok(db_blocks) = crate::db::get_blocks_for_site_from_db(pool, site_id).await {
                return db_blocks;
            }
        }
        let site_numeric = crate::db::parse_id_to_i64(site_id);
        let inner = self.state.inner.read().await;
        let mut list: Vec<crate::models::BlockDto> = inner
            .blocks
            .iter()
            .filter(|b| {
                b.site_id == site_id
                    || (site_numeric.is_some()
                        && crate::db::parse_id_to_i64(&b.site_id) == site_numeric)
            })
            .cloned()
            .collect();

        let site_exists = inner.sites.iter().any(|s| {
            s.id == site_id
                || (site_numeric.is_some() && crate::db::parse_id_to_i64(&s.id) == site_numeric)
        });

        if !site_exists && list.is_empty() {
            list = vec![
                crate::models::BlockDto {
                    id: "b-1".to_string(),
                    site_id: site_id.to_string(),
                    block_name: "A Blok".to_string(),
                    total_floors: 10,
                },
                crate::models::BlockDto {
                    id: "b-2".to_string(),
                    site_id: site_id.to_string(),
                    block_name: "B Blok".to_string(),
                    total_floors: 10,
                },
            ];
        }

        // Strictly deduplicate by block_name
        let mut unique_list: Vec<crate::models::BlockDto> = Vec::new();
        for b in list {
            if !unique_list
                .iter()
                .any(|u| u.block_name.eq_ignore_ascii_case(&b.block_name))
            {
                unique_list.push(b);
            }
        }
        unique_list
    }

    pub async fn create_or_update_block(
        &self,
        site_id: &str,
        request: crate::models::CreateBlockRequest,
    ) -> SiteAdminResult<crate::models::BlockDto> {
        let block_name = request.block_name.trim();
        if block_name.is_empty() {
            return Err(SiteAdminError::Invalid(
                "Blok adı boş olamaz (örn: A Blok).".to_string(),
            ));
        }
        let total_floors = request.total_floors.unwrap_or(10);
        let site_numeric =
            crate::db::require_id("entity", site_id).map_err(SiteAdminError::Invalid)?;

        let id_str = if let Some(ref pool) = self.state.pool {
            crate::db::site_admin_repository::upsert_block_in_db(
                pool,
                site_numeric,
                block_name,
                total_floors,
            )
            .await
            .map_err(SiteAdminError::Internal)?
        } else {
            let inner = self.state.inner.read().await;
            let max_id = inner
                .blocks
                .iter()
                .filter_map(|b| crate::db::parse_id_to_i64(&b.id))
                .max()
                .unwrap_or(0);
            (max_id + 1).to_string()
        };

        let block = crate::models::BlockDto {
            id: id_str,
            site_id: site_id.to_string(),
            block_name: block_name.to_string(),
            total_floors,
        };

        let mut inner = self.state.inner.write().await;
        if let Some(pos) = inner.blocks.iter().position(|b| {
            (b.site_id == site_id || crate::db::parse_id_to_i64(&b.site_id) == Some(site_numeric))
                && b.block_name.eq_ignore_ascii_case(&block.block_name)
        }) {
            inner.blocks[pos] = block.clone();
        } else {
            inner.blocks.push(block.clone());
        }

        Ok(block)
    }

    pub async fn create_units(
        &self,
        site_id: &str,
        req: crate::models::CreateUnitsRequest,
    ) -> crate::error::AppResult<Vec<crate::models::UnitDto>> {
        let block_name_trimmed = req.block_name.trim();
        if block_name_trimmed.is_empty() {
            return Err(crate::error::AppError::Validation(
                "Block name cannot be empty".to_string(),
                None,
            ));
        }

        let mut unit_numbers: Vec<i32> = if let Some(nums) = req.unit_numbers.clone() {
            if nums.is_empty() {
                return Err(crate::error::AppError::Validation(
                    "unit_numbers list cannot be empty".to_string(),
                    None,
                ));
            }
            if nums.len() > 500 {
                return Err(crate::error::AppError::Validation(
                    "Cannot create more than 500 units at once".to_string(),
                    None,
                ));
            }
            for &n in &nums {
                if n <= 0 {
                    return Err(crate::error::AppError::Validation(
                        format!("unit_number must be greater than 0, got {}", n),
                        None,
                    ));
                }
            }
            nums
        } else if let (Some(s), Some(e)) = (req.start_unit, req.end_unit) {
            if s <= 0 {
                return Err(crate::error::AppError::Validation(
                    "start_unit must be greater than 0".to_string(),
                    None,
                ));
            }
            if e < s {
                return Err(crate::error::AppError::Validation(
                    "end_unit must be greater than or equal to start_unit".to_string(),
                    None,
                ));
            }
            if e - s + 1 > 500 {
                return Err(crate::error::AppError::Validation(
                    "Cannot create more than 500 units at once".to_string(),
                    None,
                ));
            }
            (s..=e).collect()
        } else if let Some(u) = req.unit_number {
            if u <= 0 {
                return Err(crate::error::AppError::Validation(
                    "unit_number must be greater than 0".to_string(),
                    None,
                ));
            }
            vec![u]
        } else {
            return Err(crate::error::AppError::Validation(
                "Either unit_number, start_unit..end_unit, or unit_numbers must be specified"
                    .to_string(),
                None,
            ));
        };

        unit_numbers.sort_unstable();
        unit_numbers.dedup();

        let site_numeric = crate::db::require_id("entity", site_id)
            .map_err(|e| crate::error::AppError::Validation(e.to_string(), None))?;
        let land_share = req.land_share.unwrap_or(1).max(1);

        tracing::info!(
            site_id = %site_id,
            block = %block_name_trimmed,
            count = unit_numbers.len(),
            "Creating units for site"
        );

        let storage = crate::db::Storage::from_pool(self.state.db_pool());
        if let crate::db::Storage::Postgres(ref pool) = storage {
            let result_dtos = crate::db::create_units_in_db(pool, site_id, &req, &unit_numbers)
                .await
                .map_err(|e| {
                    let err_msg = e.to_string();
                    if err_msg.contains("already exist") {
                        crate::error::AppError::Conflict(err_msg)
                    } else {
                        crate::error::AppError::Internal(err_msg)
                    }
                })?;

            // Also keep in-memory cache in sync without overwriting occupied units
            {
                let mut inner = self.state.inner.write().await;
                let site_today = crate::services::finance_common::site_today(&inner, site_id);
                if let Some(first) = result_dtos.first() {
                    let block_id_str = &first.block_id;
                    let actual_block_name = &first.block_name;
                    if !inner.blocks.iter().any(|b| {
                        b.id == *block_id_str
                            || (b.site_id == site_id && b.block_name == *actual_block_name)
                    }) {
                        inner.blocks.push(crate::models::BlockDto {
                            id: block_id_str.clone(),
                            site_id: site_id.to_string(),
                            block_name: actual_block_name.clone(),
                            total_floors: 10,
                        });
                    }

                    for dto in &result_dtos {
                        let ind_unit = crate::models::IndependentUnit {
                            id: dto.id.clone(),
                            site_id: site_id.to_string(),
                            block_id: dto.block_id.clone(),
                            unit_number: dto.unit_number,
                            floor: dto.floor,
                            land_share,
                            owner_user_id: None,
                            tenant_user_id: None,
                            virtual_iban: dto.virtual_iban.clone(),
                            house_type: req.house_type.clone(),
                            monthly_tariff_override: None,
                            created_on: Some(site_today),
                        };
                        if !inner.units.iter().any(|u| u.id == dto.id) {
                            inner.units.push(ind_unit);
                        }
                    }
                }
            }

            return Ok(result_dtos);
        }

        let mut inner = self.state.inner.write().await;
        let site_today = crate::services::finance_common::site_today(&inner, site_id);
        let existing_block = inner
            .blocks
            .iter()
            .find(|b| {
                (b.site_id == site_id
                    || crate::db::parse_id_to_i64(&b.site_id) == Some(site_numeric))
                    && (b.block_name.eq_ignore_ascii_case(block_name_trimmed)
                        || b.block_name
                            .eq_ignore_ascii_case(&format!("{} Blok", block_name_trimmed)))
            })
            .cloned();

        let (blk_id, blk_name) = if let Some(b) = existing_block {
            (b.id, b.block_name)
        } else {
            let new_id = format!("blk-{}-{}", site_id, inner.blocks.len() + 1);
            let new_b = crate::models::BlockDto {
                id: new_id.clone(),
                site_id: site_id.to_string(),
                block_name: block_name_trimmed.to_string(),
                total_floors: 10,
            };
            inner.blocks.push(new_b);
            (new_id, block_name_trimmed.to_string())
        };

        // Check if any unit already exists in this block in memory
        let existing_in_mem: Vec<i32> = inner
            .units
            .iter()
            .filter(|u| u.block_id == blk_id && unit_numbers.contains(&u.unit_number))
            .map(|u| u.unit_number)
            .collect();
        if !existing_in_mem.is_empty() {
            return Err(crate::error::AppError::Conflict(format!(
                "Units already exist in block {}: {:?}",
                blk_name, existing_in_mem
            )));
        }

        let mut result_dtos = Vec::new();
        for unit_no in &unit_numbers {
            let floor = req.floor.unwrap_or_else(|| ((unit_no - 1) / 4) + 1);
            let clean_block = blk_name
                .trim()
                .trim_end_matches(" Blok")
                .trim_end_matches(" blok")
                .trim_end_matches(" BLOK")
                .trim();
            let label = format!("{}-{:02}", clean_block, unit_no);
            let viban =
                VirtualIbanService::generate_virtual_iban("00205", site_id, clean_block, *unit_no)
                    .ok();

            let unit_id = format!("u-{}-{}-{}", site_id, blk_id, unit_no);
            let ind_unit = crate::models::IndependentUnit {
                id: unit_id.clone(),
                site_id: site_id.to_string(),
                block_id: blk_id.clone(),
                unit_number: *unit_no,
                floor,
                land_share,
                owner_user_id: None,
                tenant_user_id: None,
                virtual_iban: viban.clone(),
                house_type: req.house_type.clone(),
                monthly_tariff_override: None,
                created_on: Some(site_today),
            };

            inner.units.push(ind_unit);

            result_dtos.push(crate::models::UnitDto {
                id: unit_id,
                site_id: site_id.to_string(),
                block_id: blk_id.clone(),
                block_name: blk_name.clone(),
                unit_number: *unit_no,
                floor,
                label,
                owner_person_id: None,
                tenant_person_id: None,
                virtual_iban: viban,
                occupancy_status: "VACANT".to_string(),
            });
        }

        Ok(result_dtos)
    }

    pub async fn get_units_for_site(
        &self,
        site_id: &str,
        block_id: Option<&str>,
    ) -> Result<Vec<crate::models::UnitDto>, crate::error::AppError> {
        let storage = crate::db::Storage::from_pool(self.state.db_pool());
        if let crate::db::Storage::Postgres(ref pool) = storage {
            match crate::db::get_units_for_site_from_db(pool, site_id, block_id).await {
                Ok(db_units) => return Ok(db_units),
                Err(e) => {
                    tracing::error!(
                        site_id = %site_id,
                        error = %e,
                        "Failed to load units from database"
                    );
                    return Err(crate::error::AppError::Internal(e.to_string()));
                }
            }
        }

        let site_numeric = match crate::db::require_id("entity", site_id) {
            Ok(id) => id,
            Err(_) => return Ok(Vec::new()),
        };

        // In-memory fallback
        let inner = self.state.inner.read().await;
        let mut list = Vec::new();
        for u in &inner.units {
            if u.site_id == site_id || crate::db::parse_id_to_i64(&u.site_id) == Some(site_numeric)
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
