use super::memory_flats::find_unit_position;
use super::new_flat_type::{block_house_type, DEFAULT_NEW_UNIT_HOUSE_TYPE};
use super::*;
use crate::db::site_admin_unit_repository::ImportedFlatValues;
use crate::services::unit_store::UnitStore;

impl SiteAdminService {
    pub async fn register_home_owner(
        &self,
        site_id: &str,
        request: RegisterHomeOwnerRequest,
    ) -> SiteAdminResult<HomeOwnerResponse> {
        self.register(site_id, request, None).await
    }

    /// Registers one row of an imported file; see [`ImportedFlatValues`].
    pub(crate) async fn register_imported_home_owner(
        &self,
        site_id: &str,
        request: RegisterHomeOwnerRequest,
        values: ImportedFlatValues,
    ) -> SiteAdminResult<HomeOwnerResponse> {
        self.register(site_id, request, Some(values)).await
    }

    async fn register(
        &self,
        site_id: &str,
        request: RegisterHomeOwnerRequest,
        imported: Option<ImportedFlatValues>,
    ) -> SiteAdminResult<HomeOwnerResponse> {
        if site_id.trim().is_empty() {
            return Err(SiteAdminError::Invalid(
                "Site ID cannot be empty".to_string(),
            ));
        }
        let mut request = request;
        prefill_person_refs(&self.state, site_id, &mut request)
            .await
            .map_err(|e| SiteAdminError::Invalid(e.to_string()))?;
        if request.owner_full_name.trim().is_empty() {
            return Err(SiteAdminError::Invalid(
                "Home owner name cannot be empty".to_string(),
            ));
        }
        if request.block.trim().is_empty() {
            return Err(SiteAdminError::Invalid(
                "Block name cannot be empty".to_string(),
            ));
        }

        // Validate email & phone
        validate_email(&request.email)?;
        // An imported owner needs no phone, like a person card.
        if imported.is_none() || !request.phone.trim().is_empty() {
            validate_owner_phone(&request)?;
        }
        if request.phone.trim().is_empty() {
            request.phone.clear();
        }
        if let Some(email) = request
            .tenant_email
            .as_deref()
            .filter(|value| !value.trim().is_empty())
        {
            validate_email(email)?;
        }
        if let Some(phone) = request
            .tenant_phone
            .as_deref()
            .filter(|value| !value.trim().is_empty())
        {
            validate_phone(phone)?;
        }

        let email_norm = crate::domain::email::NormalizedEmail::normalize(&request.email);

        let same_person = imported.is_some_and(|values| values.same_person);
        // PostgreSQL owns active identity availability; cached people can outlive archival.
        if self.state.pool.is_none() && !same_person {
            let inner = self.state.inner.read().await;
            if inner
                .users
                .iter()
                .any(|u| crate::domain::email::same_email(&u.email, &email_norm))
            {
                return Err(SiteAdminError::Conflict(EMAIL_NOT_AVAILABLE.to_string()));
            }
        }

        let effective_clean_block = block_code(&request.block);
        let formatted_block_name = format!("{} Blok", effective_clean_block);

        let imported_floor = imported.and_then(|values| values.floor);
        let mut effective_floor = imported_floor.unwrap_or(if request.floor > 0 {
            request.floor
        } else {
            ((request.unit_no - 1) / 4) + 1
        });

        // An omitted house type means "keep the flat's type"; only a new flat gets the default.
        let requested_house_type = request
            .house_type
            .as_deref()
            .map(str::trim)
            .filter(|name| !name.is_empty());
        let house_types = crate::services::unit_store::unit_store(&self.state)
            .get_house_types_for_site(site_id)
            .await
            .map_err(|error| match error {
                crate::error::AppError::Validation(message, _) => SiteAdminError::Invalid(message),
                crate::error::AppError::Unavailable(message) => {
                    SiteAdminError::Unavailable(message)
                }
                other => SiteAdminError::Internal(other.to_string()),
            })?;
        // An imported row carries no type, so its new flat takes the block's.
        let new_unit_house_type = if imported.is_some() {
            block_house_type(
                &*self.state.inner.read().await,
                site_id,
                &formatted_block_name,
            )
        } else {
            DEFAULT_NEW_UNIT_HOUSE_TYPE.to_string()
        };
        let tariff_of = |name: Option<&str>| {
            name.and_then(|name| {
                house_types
                    .iter()
                    .find(|tariff| tariff.type_name.eq_ignore_ascii_case(name))
                    .map(|tariff| tariff.dues_amount)
            })
        };
        // A custom tariff override is an explicit amount differing from the house-type
        // tariff (or specified when no house type tariff exists). If the request merely passed the
        // current house-type tariff amount, do not freeze it as a unit override so subsequent
        // house-type tariff updates apply live to the unit.
        let tariff_override = |name: Option<&str>| {
            request
                .monthly_dues
                .filter(|d| *d > rust_decimal::Decimal::ZERO)
                .filter(|d| tariff_of(name) != Some(*d))
        };
        let mut flat_existed = false;
        let mut unit_house_type: Option<String> = None;
        let mut unit_tariff_override: Option<Decimal> = None;
        let mut warnings: Vec<String> = Vec::new();
        // F3: the unit's land share weights capital costs, so it is stored as given.
        let requested_land_share = parse_land_share(request.land_share.as_deref())
            .map_err(|e| SiteAdminError::Invalid(e.to_string()))?;
        let mut effective_land_share = requested_land_share.unwrap_or(1);

        // Parse numeric IDs
        let site_numeric_id =
            crate::db::require_id("entity", site_id).map_err(SiteAdminError::Invalid)?;
        let viban = VirtualIbanService::generate_virtual_iban(
            VirtualIbanService::KUVEYT_TURK_BANK_CODE,
            &site_numeric_id.to_string(),
            &format!("blok-{}", effective_clean_block),
            request.unit_no,
        )
        .map_err(|e| SiteAdminError::Invalid(e.to_string()))?;

        let mut user_numeric_id = 0i64;
        #[allow(unused_assignments)]
        let mut person_numeric_id = 0i64;
        let mut block_numeric_id = 0i64;
        let mut unit_numeric_id = 0i64;
        let req_role = request.role.as_deref().unwrap_or("OWNER").to_uppercase();
        let is_tenant = req_role == "TENANT";
        let is_resident_only = req_role == "RESIDENT";
        let has_explicit_tenant = request
            .tenant_full_name
            .as_ref()
            .map(|s| !s.trim().is_empty())
            .unwrap_or(false);
        let mut explicit_tenant_pid: Option<i64> = None;
        // Activation tokens issued inside the transaction, delivered after commit:
        // (user id, display name, email).
        let mut pending_activations: Vec<(i64, String, String, IssuedToken)> = Vec::new();
        // Whether PostgreSQL holds the data (and its tokens); otherwise memory is the store.
        let mut persisted = false;

        let registration_today = {
            let inner = self.state.inner.read().await;
            crate::services::finance_common::site_today(&inner, site_id)
        };
        // 2. Persist to PostgreSQL if pool is available
        if let Some(ref pool) = self.state.pool {
            persisted = true;
            let outcome = crate::db::site_admin_unit_repository::register_home_owner_in_db(
                pool,
                site_numeric_id,
                &request,
                &email_norm,
                &formatted_block_name,
                &effective_clean_block,
                effective_floor,
                requested_house_type,
                &new_unit_house_type,
                tariff_override,
                &viban,
                requested_land_share,
                is_tenant,
                is_resident_only,
                has_explicit_tenant,
                registration_today,
                imported,
                make_token_material,
            )
            .await?;
            user_numeric_id = outcome.user_numeric_id;
            person_numeric_id = outcome.person_numeric_id;
            block_numeric_id = outcome.block_numeric_id;
            unit_numeric_id = outcome.unit_numeric_id;
            unit_house_type = outcome.unit_house_type;
            unit_tariff_override = outcome.unit_tariff_override;
            effective_land_share = outcome.effective_land_share;
            effective_floor = outcome.floor;
            flat_existed = outcome.flat_existed;
            explicit_tenant_pid = outcome.explicit_tenant_pid;
            for rec in outcome.pending_activations {
                pending_activations.push((
                    rec.user_id,
                    rec.name,
                    rec.email,
                    IssuedToken {
                        token: rec.token,
                        expires_at: rec.expires_at,
                    },
                ));
            }
        }

        // 3. Update in-memory state
        let mut inner = self.state.inner.write().await;
        let site_today = crate::services::finance_common::site_today(&inner, site_id);

        let reused_login = same_person
            .then(|| {
                inner
                    .users
                    .iter()
                    .find(|u| crate::domain::email::same_email(&u.email, &email_norm))
                    .map(|u| u.id.clone())
            })
            .flatten();
        let user_id = if user_numeric_id > 0 {
            user_numeric_id.to_string()
        } else if let Some(id) = reused_login.clone() {
            id
        } else {
            let max_u = inner
                .users
                .iter()
                .filter_map(|u| crate::db::parse_id_to_i64(&u.id))
                .max()
                .unwrap_or(0);
            (max_u + 1).to_string()
        };

        let resident_user = User {
            id: user_id.clone(),
            site_id: site_id.to_string(),
            full_name: request.owner_full_name.clone(),
            email: email_norm.clone(),
            phone: request.phone.clone(),
            password_hash: None,
            role: if is_tenant || is_resident_only {
                Role::HomeResident
            } else {
                Role::HomeOwner
            },
            must_change_password: true,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: Utc::now(),
            person_id: if person_numeric_id > 0 {
                Some(person_numeric_id)
            } else {
                None
            },
        };
        let mut memory_activations: Vec<(String, String, String, IssuedToken)> = Vec::new();
        if !persisted && reused_login.is_none() {
            let issued = activation::issue_in_memory(
                &mut inner,
                &user_id,
                ActivationPurpose::Activate,
                None,
            );
            memory_activations.push((
                user_id.clone(),
                request.owner_full_name.clone(),
                email_norm.clone(),
                issued,
            ));
        }
        if reused_login.is_none() {
            inner.users.push(resident_user.clone());
        }

        let existing_unit_pos =
            find_unit_position(&inner, site_id, &effective_clean_block, request.unit_no);
        if let Some(unit) = existing_unit_pos
            .filter(|_| !persisted)
            .map(|pos| &inner.units[pos])
        {
            // As in PostgreSQL, only an imported row changes the floor of an existing flat.
            effective_floor = imported_floor.unwrap_or(unit.floor);
            effective_land_share = requested_land_share.unwrap_or(unit.land_share);
            flat_existed = true;
        }
        if !persisted {
            match existing_unit_pos.map(|pos| &inner.units[pos]) {
                Some(unit) if is_resident_only => {
                    unit_house_type = unit.house_type.clone();
                    unit_tariff_override = unit.monthly_tariff_override;
                }
                Some(unit) => {
                    unit_house_type = requested_house_type
                        .map(str::to_string)
                        .or_else(|| unit.house_type.clone());
                    let replace = imported.is_some()
                        && request.monthly_dues.is_some_and(|d| d > Decimal::ZERO);
                    unit_tariff_override = tariff_override(unit_house_type.as_deref())
                        .or(unit.monthly_tariff_override.filter(|_| !replace));
                }
                None => {
                    let name = requested_house_type.unwrap_or(&new_unit_house_type);
                    unit_house_type = Some(name.to_string());
                    unit_tariff_override = tariff_override(Some(name));
                }
            }
        }
        // Another block's flat with this number already owns the number-only ids and keys.
        let number_taken = existing_unit_pos.is_none()
            && inner.units.iter().any(|u| {
                u.unit_number == request.unit_no && crate::auth::same_id(&u.site_id, site_id)
            });
        let unit_id = if let Some(pos) = existing_unit_pos {
            inner.units[pos].id.clone()
        } else if unit_numeric_id > 0 {
            unit_numeric_id.to_string()
        } else if number_taken {
            format!("unit-{}-{}", effective_clean_block, request.unit_no)
        } else {
            format!("unit-{}", request.unit_no)
        };

        let block_id_str = if block_numeric_id > 0 {
            block_numeric_id.to_string()
        } else {
            // Without a database the block is named by its code, as in the fixtures.
            effective_clean_block.clone()
        };

        if is_resident_only {
            let member_dto = crate::models::UnitMemberDto {
                resident_id: user_id.clone(),
                full_name: request.owner_full_name.clone(),
                relationship: "OTHER".to_string(),
                phone: request.phone.clone(),
                email: email_norm.clone(),
                is_owner: false,
                occupancy_id: None,
                person_id: None,
                resident_user_id: None,
            };
            inner
                .unit_members
                .entry(unit_id.clone())
                .or_default()
                .push(member_dto.clone());
            if unit_numeric_id > 0 {
                inner
                    .unit_members
                    .entry(unit_numeric_id.to_string())
                    .or_default()
                    .push(member_dto.clone());
            }
            let legacy_id = format!("d-{}", request.unit_no);
            if legacy_id != unit_id && !number_taken {
                inner
                    .unit_members
                    .entry(legacy_id)
                    .or_default()
                    .push(member_dto.clone());
            }
            let unit_prefix_id = format!("unit-{}", request.unit_no);
            if unit_prefix_id != unit_id && !number_taken {
                inner
                    .unit_members
                    .entry(unit_prefix_id)
                    .or_default()
                    .push(member_dto);
            }
        } else {
            let existing_owner_id =
                existing_unit_pos.and_then(|p| inner.units[p].owner_user_id.clone());
            let existing_tenant_id =
                existing_unit_pos.and_then(|p| inner.units[p].tenant_user_id.clone());
            // Registering a party must not move the unit's creation date: occupancy-aware
            // proration starts its chargeable window there (STORY-07-09). Only a unit the
            // site creates here starts today.
            let created_on = existing_unit_pos
                .and_then(|p| inner.units[p].created_on)
                .or(Some(site_today));

            let mut explicit_tenant_user_id_in_mem: Option<String> = None;
            if has_explicit_tenant {
                let max_u = inner
                    .users
                    .iter()
                    .filter_map(|u| crate::db::parse_id_to_i64(&u.id))
                    .max()
                    .unwrap_or(0);
                let tenant_email_norm = crate::domain::email::NormalizedEmail::normalize(
                    request.tenant_email.as_deref().unwrap_or(""),
                );
                let tid = pending_activations
                    .iter()
                    .find(|(_, _, email, _)| !email.is_empty() && *email == tenant_email_norm)
                    .map(|(id, _, _, _)| id.to_string())
                    .unwrap_or_else(|| (max_u + 1).to_string());
                let tenant_user = User {
                    id: tid.clone(),
                    site_id: site_id.to_string(),
                    full_name: request.tenant_full_name.clone().unwrap_or_default(),
                    email: request
                        .tenant_email
                        .clone()
                        .unwrap_or_default()
                        .trim()
                        .to_lowercase(),
                    phone: request.tenant_phone.clone().unwrap_or_default(),
                    password_hash: None,
                    role: Role::HomeResident,
                    must_change_password: true,
                    auth_provider: AuthProvider::Local,
                    google_sub: None,
                    avatar_url: None,
                    created_at: Utc::now(),
                    person_id: explicit_tenant_pid,
                };
                if !persisted && !tenant_user.email.is_empty() {
                    let issued = activation::issue_in_memory(
                        &mut inner,
                        &tid,
                        ActivationPurpose::Activate,
                        None,
                    );
                    memory_activations.push((
                        tid.clone(),
                        tenant_user.full_name.clone(),
                        tenant_user.email.clone(),
                        issued,
                    ));
                }
                inner.users.push(tenant_user);
                explicit_tenant_user_id_in_mem = Some(tid);
            }

            let unit = IndependentUnit {
                id: unit_id.clone(),
                site_id: site_id.to_string(),
                // Assigning a person does not move a flat to another block.
                block_id: existing_unit_pos
                    .filter(|_| !persisted)
                    .map(|pos| inner.units[pos].block_id.clone())
                    .unwrap_or(block_id_str),
                unit_number: request.unit_no,
                floor: effective_floor,
                land_share: effective_land_share,
                owner_user_id: if is_tenant && !has_explicit_tenant {
                    existing_owner_id
                } else {
                    Some(user_id.clone())
                },
                tenant_user_id: if has_explicit_tenant {
                    explicit_tenant_user_id_in_mem
                } else if is_tenant {
                    Some(user_id.clone())
                } else if request.is_resident {
                    None
                } else {
                    existing_tenant_id
                },
                virtual_iban: existing_unit_pos
                    .and_then(|pos| inner.units[pos].virtual_iban.clone())
                    .or(Some(viban)),
                house_type: unit_house_type.clone(),
                monthly_tariff_override: unit_tariff_override,
                created_on,
            };

            // Insert or update in-memory unit
            if let Some(pos) = existing_unit_pos {
                inner.units[pos] = unit.clone();
            } else {
                inner.units.push(unit.clone());
            }

            // Add legacy alias for unit
            // A number-only alias would point at the other block's flat.
            let legacy_unit_id = if number_taken {
                unit.id.clone()
            } else {
                format!("d-{}", request.unit_no)
            };
            // An imported row for an existing flat must not list that flat twice.
            let attached = imported.is_some() && existing_unit_pos.is_some();
            if !persisted && !attached && !inner.units.iter().any(|u| u.id == legacy_unit_id) {
                let mut leg = unit.clone();
                leg.id = legacy_unit_id.clone();
                inner.units.push(leg);
            }

            // Register unit payer names
            let mut payer_keys = vec![unit.id.clone(), legacy_unit_id];
            payer_keys.dedup();
            let payer_names =
                std::iter::once(&request.owner_full_name).chain(request.tenant_full_name.as_ref());
            for name in payer_names {
                for key in &payer_keys {
                    inner
                        .unit_payer_names
                        .entry(key.clone())
                        .or_default()
                        .push(name.clone());
                }
            }
        }

        if !is_resident_only {
            let occ_type = if has_explicit_tenant || is_tenant {
                "TENANT"
            } else {
                "OWNER"
            };
            let history_key = unit_id.clone();
            let history_list = inner.unit_occupancies.entry(history_key).or_default();
            for item in history_list.iter_mut() {
                if item.is_active {
                    item.is_active = false;
                    item.end_date = Some(site_today.to_string());
                    item.notes = Some(format!(
                        "{} • Ayrıldı (Yeni sakin devri)",
                        item.notes.as_deref().unwrap_or("")
                    ));
                }
            }
            if has_explicit_tenant {
                history_list.push(crate::models::OccupancyHistoryItem {
                    id: (history_list.len() + 1) as i64,
                    unit_id: unit_numeric_id,
                    person_id: 202,
                    person_name: request.tenant_full_name.clone().unwrap_or_default(),
                    person_phone: request.tenant_phone.clone(),
                    person_email: request.tenant_email.clone(),
                    role: DebtorType::Tenant,
                    start_date: site_today.to_string(),
                    end_date: None,
                    is_active: true,
                    exit_balance: Decimal::ZERO,
                    notes: Some("Yeni kiracı kaydı".to_string()),
                    created_at: Utc::now(),
                });
            } else if is_tenant || request.is_resident {
                history_list.push(crate::models::OccupancyHistoryItem {
                    id: (history_list.len() + 1) as i64,
                    unit_id: unit_numeric_id,
                    person_id: person_numeric_id,
                    person_name: request.owner_full_name.clone(),
                    person_phone: (!request.phone.is_empty()).then(|| request.phone.clone()),
                    person_email: Some(email_norm.clone()),
                    role: DebtorType::from_str_loose(occ_type),
                    start_date: site_today.to_string(),
                    end_date: None,
                    is_active: true,
                    exit_balance: Decimal::ZERO,
                    notes: Some(format!(
                        "Yeni {} kaydı",
                        if is_tenant { "kiracı" } else { "malik" }
                    )),
                    created_at: Utc::now(),
                });
            }
            let cloned = history_list.clone();
            if !persisted && !number_taken {
                inner
                    .unit_occupancies
                    .insert(request.unit_no.to_string(), cloned.clone());
                inner
                    .unit_occupancies
                    .insert(format!("unit-{}", request.unit_no), cloned.clone());
                inner
                    .unit_occupancies
                    .insert(format!("d-{}", request.unit_no), cloned);
            }
        }

        let household = if is_resident_only {
            vec![crate::models::UnitMemberDto {
                resident_id: user_id.clone(),
                full_name: request.owner_full_name.clone(),
                relationship: "OTHER".to_string(),
                phone: request.phone.clone(),
                email: email_norm.clone(),
                is_owner: false,
                occupancy_id: None,
                person_id: None,
                resident_user_id: None,
            }]
        } else {
            Vec::new()
        };

        drop(inner);
        self.mirror_unit_parties(site_numeric_id, unit_numeric_id)
            .await;
        // F4: a fallback amount is never applied silently; the response says so.
        let monthly_dues = unit_tariff_override
            .or(request.monthly_dues)
            .or_else(|| tariff_of(unit_house_type.as_deref()))
            .unwrap_or_else(|| {
                warnings.push(WARNING_DUES_DEFAULTED.to_string());
                DEFAULT_MONTHLY_DUES
            });
        // Deliver after the data is committed, so a link never points at a rolled-back account.
        let activations = AccountActivationService::new(self.state.clone());
        let mut deliveries: Vec<(String, String, String, IssuedToken)> = pending_activations
            .into_iter()
            .map(|(id, name, email, issued)| (id.to_string(), name, email, issued))
            .collect();
        deliveries.extend(memory_activations);
        let mut owner_activation = None;
        let mut tenant_activation = None;
        for (id, name, email, issued) in &deliveries {
            let delivery = activations
                .deliver(
                    &format!("user-{}", id),
                    name,
                    email,
                    ActivationPurpose::Activate,
                    issued,
                )
                .await;
            if crate::auth::same_id(id, &user_id) {
                owner_activation = Some(delivery);
            } else {
                tenant_activation = Some(delivery);
            }
        }

        Ok(HomeOwnerResponse {
            primary_responsible: None,
            unit_id,
            site_id: site_id.to_string(),
            block: request.block,
            unit_no: request.unit_no,
            floor: effective_floor,
            owner_full_name: request.owner_full_name,
            email: email_norm,
            phone: request.phone,
            land_share: format!("{}/24", effective_land_share),
            monthly_dues,
            house_type: unit_house_type,
            is_resident: request.is_resident,
            activation: owner_activation,
            tenant_activation,
            pending_email_changes: Vec::new(),
            warnings: {
                // An existing flat keeps its own share, so nothing was defaulted.
                if requested_land_share.is_none() && !flat_existed {
                    warnings.push(WARNING_LAND_SHARE_DEFAULTED.to_string());
                }
                warnings
            },
            must_change_password: true,
            created_at: Utc::now(),
            occupancy_status: Some(if request.is_resident {
                OccupancyStatus::OwnerOccupied
            } else {
                OccupancyStatus::Vacant
            }),
            tenant_full_name: None,
            tenant_email: None,
            tenant_phone: None,
            operational_dues_balance: Some(Decimal::ZERO),
            capital_dues_balance: Some(Decimal::ZERO),
            advance_balance: None,
            household_residents: household,
            owner_person_id: None,
            tenant_person_id: None,
        })
    }
}

/// Validates the owner phone on unit registration: existing person cards may have no
/// phone on file, while non-empty phones and new/legacy owner registrations must be valid.
fn validate_owner_phone(request: &RegisterHomeOwnerRequest) -> SiteAdminResult<()> {
    if !matches!(
        request.owner,
        Some(crate::models::PersonRef::Existing { .. })
    ) || !request.phone.trim().is_empty()
    {
        validate_phone(&request.phone)?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::{NewPerson, PersonRef};

    fn base_request(owner: Option<PersonRef>, phone: &str) -> RegisterHomeOwnerRequest {
        RegisterHomeOwnerRequest {
            block: "A".to_string(),
            unit_no: 1,
            floor: 1,
            owner,
            tenant: None,
            members: Vec::new(),
            owner_full_name: "Deniz Arslan".to_string(),
            email: "deniz.arslan@example.com".to_string(),
            phone: phone.to_string(),
            tenant_full_name: None,
            tenant_email: None,
            tenant_phone: None,
            land_share: None,
            monthly_dues: None,
            house_type: None,
            is_resident: false,
            role: None,
        }
    }

    #[test]
    fn number_only_match_is_limited_to_flats_with_an_unresolvable_block() {
        let mut inner = crate::state::AppState::new()
            .inner
            .try_read()
            .expect("unshared state")
            .clone();
        let mut unit = inner.units[0].clone();
        unit.unit_number = 5;
        unit.block_id = "A".to_string();
        inner.units = vec![unit.clone()];
        assert_eq!(find_unit_position(&inner, &unit.site_id, "B", 5), None);
        assert_eq!(find_unit_position(&inner, &unit.site_id, "A", 5), Some(0));

        inner.units[0].block_id = "987654".to_string();
        assert_eq!(find_unit_position(&inner, &unit.site_id, "B", 5), Some(0));
    }

    #[test]
    fn existing_owner_without_phone_is_allowed() {
        let req = base_request(Some(PersonRef::Existing { person_id: 22 }), "");
        assert_eq!(validate_owner_phone(&req), Ok(()));

        let whitespace_req = base_request(Some(PersonRef::Existing { person_id: 22 }), "   ");
        assert_eq!(validate_owner_phone(&whitespace_req), Ok(()));
    }

    #[test]
    fn existing_owner_with_non_empty_phone_is_still_validated() {
        let valid_req = base_request(Some(PersonRef::Existing { person_id: 22 }), "05325550001");
        assert_eq!(validate_owner_phone(&valid_req), Ok(()));

        let invalid_req = base_request(Some(PersonRef::Existing { person_id: 22 }), "123");
        assert_eq!(
            validate_owner_phone(&invalid_req),
            Err(SiteAdminError::Invalid(
                "Geçerli bir cep telefonu numarası giriniz (örn: 05XX XXX XX XX).".to_string()
            ))
        );
    }

    #[test]
    fn new_or_legacy_owner_still_requires_valid_phone() {
        let legacy_empty = base_request(None, "");
        assert_eq!(
            validate_owner_phone(&legacy_empty),
            Err(SiteAdminError::Invalid(
                "Telefon numarası boş bırakılamaz.".to_string()
            ))
        );

        let new_empty = base_request(
            Some(PersonRef::New {
                card: NewPerson {
                    full_name: "Deniz Arslan".to_string(),
                    phone: None,
                    email: Some("deniz.arslan@example.com".to_string()),
                    national_id: None,
                },
                confirm_distinct: false,
            }),
            "",
        );
        assert_eq!(
            validate_owner_phone(&new_empty),
            Err(SiteAdminError::Invalid(
                "Telefon numarası boş bırakılamaz.".to_string()
            ))
        );
    }
}
