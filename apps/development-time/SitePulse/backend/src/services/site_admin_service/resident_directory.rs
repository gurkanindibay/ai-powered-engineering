use super::*;

impl SiteAdminService {
    pub async fn get_home_owners_for_site(&self, site_id: &str) -> Vec<HomeOwnerResponse> {
        let mut owners = self.load_home_owners_for_site(site_id).await;
        let inner = self.state.inner.read().await;
        for o in owners.iter_mut() {
            let stored = o.primary_responsible.clone().or_else(|| {
                if self.state.pool.is_none() {
                    inner.unit_primary_contacts.get(&o.unit_id).cloned()
                } else {
                    None
                }
            });
            o.primary_responsible = stored.and_then(|contact| {
                crate::services::responsible_contact_service::resolve_contact(
                    o,
                    &crate::models::SelectResponsibleContactRequest {
                        person_id: None,
                        role: contact.primary_responsible_role,
                        resident_name: contact.primary_responsible_name,
                        member_id: contact.primary_responsible_member_id,
                    },
                )
                .ok()
            });
            let unit = inner
                .units
                .iter()
                .find(|u| crate::auth::same_id(&u.id, &o.unit_id))
                .map(|u| u.id.clone());
            o.advance_balance = Some(
                unit.map(|id| inner.advance_total(&id))
                    .unwrap_or(Decimal::ZERO)
                    .max(Decimal::ZERO),
            );
        }
        owners
    }

    async fn load_home_owners_for_site(&self, site_id: &str) -> Vec<HomeOwnerResponse> {
        let site_numeric = crate::db::parse_id_to_i64(site_id).unwrap_or(0);

        // 1. Try DB first if pool available
        if let Some(ref pool) = self.state.pool {
            if let Some(db_result) = crate::db::site_admin_repository::load_home_owners_in_db(
                pool,
                site_id,
                site_numeric,
            )
            .await
            {
                return db_result;
            }
        }

        // 2. In-memory fallback
        let inner = self.state.inner.read().await;
        let mut result = Vec::new();
        let mut seen = std::collections::HashSet::new();

        for user in inner.users.iter().filter(|u| {
            (u.site_id == site_id
                || crate::db::parse_id_to_i64(&u.site_id) == crate::db::parse_id_to_i64(site_id))
                && (u.role == Role::HomeResident || u.role == Role::HomeOwner)
        }) {
            let matching_unit = inner.units.iter().find(|u| {
                u.owner_user_id.as_deref() == Some(&user.id)
                    || u.tenant_user_id.as_deref() == Some(&user.id)
                    || inner
                        .unit_payer_names
                        .get(&u.id)
                        .map(|names| names.contains(&user.full_name))
                        .unwrap_or(false)
            });

            let (unit_id, block, unit_no, floor) = if let Some(u) = matching_unit {
                let clean_blk = u
                    .block_id
                    .to_uppercase()
                    .replace("BLOK", "")
                    .replace(['-', '_', ' '], "")
                    .trim()
                    .to_string();
                let effective_blk = if clean_blk.is_empty() {
                    u.block_id.clone()
                } else {
                    format!("{} Blok", clean_blk)
                };
                (u.id.clone(), effective_blk, u.unit_number, u.floor)
            } else {
                (format!("unit-{}", user.id), "A Blok".to_string(), 1, 1)
            };

            let dedup_key = format!("{}-{}", block, unit_no);
            if !seen.insert(dedup_key) {
                continue;
            }

            let monthly_dues = matching_unit
                .and_then(|u| u.monthly_tariff_override)
                .or_else(|| {
                    matching_unit.and_then(|u| {
                        let ht = u.house_type.as_deref()?;
                        inner
                            // This cache is only the memory-adapter fallback; PostgreSQL callers load tariffs through UnitStore.
                            .house_types
                            .iter()
                            .find(|h| {
                                (h.site_id == site_id || crate::auth::same_id(&h.site_id, site_id))
                                    && h.type_name.eq_ignore_ascii_case(ht)
                            })
                            .map(|h| h.dues_amount)
                    })
                })
                .or_else(|| {
                    inner
                        .dues
                        .iter()
                        .find(|d| d.unit_id == unit_id)
                        .map(|d| d.principal_amount)
                })
                .unwrap_or(DEFAULT_MONTHLY_DUES);

            let household = inner
                .unit_members
                .get(&unit_id)
                .cloned()
                .unwrap_or_default();

            result.push(HomeOwnerResponse {
                primary_responsible: None,
                unit_id,
                site_id: site_id.to_string(),
                block,
                unit_no,
                floor,
                owner_full_name: user.full_name.clone(),
                email: user.email.clone(),
                phone: user.phone.clone(),
                land_share: "1/24".to_string(),
                monthly_dues,
                house_type: matching_unit.and_then(|u| u.house_type.clone()),
                is_resident: user.role == Role::HomeResident
                    || matching_unit
                        .map(|u| u.tenant_user_id.is_none())
                        .unwrap_or(true),
                activation: None,
                tenant_activation: None,
                pending_email_changes: Vec::new(),
                warnings: Vec::new(),
                must_change_password: user.must_change_password,
                created_at: user.created_at,
                occupancy_status: Some(OccupancyStatus::OwnerOccupied),
                tenant_full_name: None,
                tenant_email: None,
                tenant_phone: None,
                operational_dues_balance: Some(Decimal::ZERO),
                capital_dues_balance: Some(Decimal::ZERO),
                advance_balance: None,
                household_residents: household,
                owner_person_id: None,
                tenant_person_id: None,
            });
        }

        result
    }

    pub async fn update_home_owner(
        &self,
        site_id: &str,
        unit_or_user_id: &str,
        req: crate::models::UpdateHomeOwnerRequest,
        login_change_allowed: bool,
    ) -> SiteAdminResult<HomeOwnerResponse> {
        if let Some(email) = req.email.as_deref() {
            validate_email(email)?;
        }
        if let Some(phone) = req.phone.as_deref() {
            validate_phone(phone)?;
        }
        if let Some(email) = req
            .tenant_email
            .as_deref()
            .filter(|value| !value.trim().is_empty())
        {
            validate_email(email)?;
        }
        if let Some(phone) = req
            .tenant_phone
            .as_deref()
            .filter(|value| !value.trim().is_empty())
        {
            validate_phone(phone)?;
        }
        let site_numeric =
            crate::db::require_id("entity", site_id).map_err(SiteAdminError::Invalid)?;
        let id_numeric = crate::db::parse_id_to_i64(unit_or_user_id);

        // The database unit this request resolved to; the in-memory update below
        // follows it so the two never touch different units.
        let mut resolved_unit_id: Option<String> = None;

        // Login email changes waiting for the new address to confirm them.
        let mut email_changes: Vec<PendingEmailChange> = Vec::new();
        // Whether PostgreSQL holds the data; otherwise memory is the store.
        let mut persisted = false;
        let edit_today = {
            let inner = self.state.inner.read().await;
            crate::services::finance_common::site_today(&inner, site_id)
        };

        // 1. If DB pool is available, update database
        if let Some(ref pool) = self.state.pool {
            persisted = true;
            let outcome = crate::db::site_admin_unit_update_repository::update_home_owner_in_db(
                pool,
                site_numeric,
                id_numeric,
                &req,
                login_change_allowed,
                edit_today,
                |email| validate_email(email).map_err(|e| e.to_string()),
                make_token_material,
            )
            .await?;
            resolved_unit_id = outcome.resolved_unit_id;
            for ch in outcome.email_changes {
                email_changes.push(PendingEmailChange {
                    user_id: ch.user_id,
                    name: ch.name,
                    old_email: ch.old_email,
                    new_email: ch.new_email,
                    issued: IssuedToken {
                        token: ch.token,
                        expires_at: ch.expires_at,
                    },
                });
            }
        }

        // 2. Update in-memory state
        let mut inner = self.state.inner.write().await;

        // Resolve one unit, in order of precedence: the unit the database resolved,
        // an exact unit id, then a unit owned by the given user id. Unit and user ids
        // are both plain numbers, so a single OR-match picked whichever came first.
        let unit_idx = resolved_unit_id
            .as_deref()
            .and_then(|rid| inner.units.iter().position(|u| u.id == rid))
            .or_else(|| {
                inner.units.iter().position(|u| {
                    u.id == unit_or_user_id
                        || (id_numeric.is_some() && crate::db::parse_id_to_i64(&u.id) == id_numeric)
                })
            })
            .or_else(|| {
                inner
                    .units
                    .iter()
                    .position(|u| u.owner_user_id.as_deref() == Some(unit_or_user_id))
            });

        // The owner is the resolved unit's owner; only without a unit is the id read as a user id.
        let user_idx = match unit_idx {
            Some(uidx) => inner.units[uidx]
                .owner_user_id
                .clone()
                .and_then(|oid| inner.users.iter().position(|u| u.id == oid)),
            None => inner.users.iter().position(|u| u.id == unit_or_user_id),
        };

        let tenant_user_idx = if let Some(uidx) = unit_idx {
            if let Some(ref tuid) = inner.units[uidx].tenant_user_id {
                inner.users.iter().position(|u| &u.id == tuid)
            } else {
                None
            }
        } else {
            None
        };

        if let Some(uidx) = unit_idx {
            if req.remove_tenant == Some(true) {
                inner.units[uidx].tenant_user_id = None;
            } else if let Some(t_idx) = tenant_user_idx {
                if let Some(ref t_name) = req.tenant_full_name {
                    inner.users[t_idx].full_name = t_name.clone();
                }
                if let Some(ref t_email) = req.tenant_email {
                    if !persisted {
                        stage_memory_email_change(
                            &mut inner,
                            t_idx,
                            t_email,
                            &mut email_changes,
                            login_change_allowed,
                        )?;
                    }
                }
                if let Some(ref t_phone) = req.tenant_phone {
                    inner.users[t_idx].phone = t_phone.clone();
                }
            } else if let Some(ref t_name) = req.tenant_full_name {
                // With a database the tenant is a person, mirrored below.
                if !persisted && !t_name.trim().is_empty() {
                    let max_u = inner
                        .users
                        .iter()
                        .filter_map(|u| crate::db::parse_id_to_i64(&u.id))
                        .max()
                        .unwrap_or(0);
                    let new_uid = (max_u + 1).to_string();
                    let email = crate::domain::email::NormalizedEmail::normalize(
                        req.tenant_email.as_deref().unwrap_or(""),
                    );
                    let phone = req.tenant_phone.clone().unwrap_or_default();
                    inner.users.push(crate::models::User {
                        id: new_uid.clone(),
                        full_name: t_name.clone(),
                        email,
                        phone,
                        password_hash: None,
                        role: crate::models::Role::HomeResident,
                        site_id: site_id.to_string(),
                        must_change_password: true,
                        auth_provider: AuthProvider::Local,
                        google_sub: None,
                        avatar_url: None,
                        created_at: chrono::Utc::now(),
                        person_id: None,
                    });
                    inner.units[uidx].tenant_user_id = Some(new_uid);
                }
            }
            if let Some(ref ht) = req.house_type {
                inner.units[uidx].house_type = Some(ht.clone());
            }
            if let Some(dues) = req.monthly_dues {
                inner.units[uidx].monthly_tariff_override = if dues > rust_decimal::Decimal::ZERO {
                    Some(dues)
                } else {
                    None
                };
                let unit_id = inner.units[uidx].id.clone();
                for d in inner
                    .dues
                    .iter_mut()
                    .filter(|d| d.unit_id == unit_id && d.status == DebtStatus::Pending)
                {
                    d.principal_amount = dues;
                    d.total_amount = dues;
                }
            }
        }

        if let Some(usridx) = user_idx {
            if let Some(ref name) = req.owner_full_name {
                inner.users[usridx].full_name = name.clone();
            }
            if let Some(ref phone) = req.phone {
                inner.users[usridx].phone = phone.clone();
            }
            if let Some(ref email) = req.email {
                if !persisted {
                    stage_memory_email_change(
                        &mut inner,
                        usridx,
                        email,
                        &mut email_changes,
                        login_change_allowed,
                    )?;
                }
            }
        }

        if let (Some(uidx), Some(ref name)) = (unit_idx, &req.owner_full_name) {
            let unit_id = inner.units[uidx].id.clone();
            inner.unit_payer_names.insert(unit_id, vec![name.clone()]);
        }

        let resolved_unit_id = unit_idx
            .map(|uidx| inner.units[uidx].id.clone())
            .or(resolved_unit_id);
        drop(inner);
        if let Some(unit) = resolved_unit_id
            .as_deref()
            .and_then(crate::db::parse_id_to_i64)
        {
            self.mirror_unit_parties(site_numeric, unit).await;
        }

        // S5: tell the new address how to confirm and the old one that a change was asked for.
        let activations = AccountActivationService::new(self.state.clone());
        let mut pending = Vec::new();
        for change in &email_changes {
            let reference = format!("user-{}", change.user_id);
            let delivery = activations
                .deliver(
                    &reference,
                    &change.name,
                    &change.new_email,
                    ActivationPurpose::EmailChange,
                    &change.issued,
                )
                .await;
            activations
                .notify_previous_email(&reference, &change.name, &change.old_email)
                .await;
            pending.push(crate::models::PendingEmailChange {
                new_email: change.new_email.clone(),
                delivery,
            });
        }

        let all_owners = self.get_home_owners_for_site(site_id).await;
        let mut updated = resolved_unit_id
            .as_ref()
            .and_then(|rid| all_owners.iter().find(|o| &o.unit_id == rid).cloned())
            .or_else(|| {
                all_owners
                    .iter()
                    .find(|o| {
                        o.unit_id == unit_or_user_id
                            || crate::db::parse_id_to_i64(&o.unit_id) == id_numeric
                    })
                    .cloned()
            })
            .ok_or_else(|| SiteAdminError::NotFound(UNIT_NOT_FOUND.to_string()))?;
        updated.pending_email_changes = pending;
        Ok(updated)
    }

    pub async fn delete_home_owner(
        &self,
        site_id: &str,
        unit_or_user_id: &str,
    ) -> SiteAdminResult<()> {
        let site_numeric =
            crate::db::require_id("entity", site_id).map_err(SiteAdminError::Invalid)?;
        let id_numeric = crate::db::parse_id_to_i64(unit_or_user_id);
        // Site-local date from the injected clock: "matured" dues and the end
        // date of the closed occupancy/ownership follow the site's calendar,
        // not the database session's UTC CURRENT_DATE.
        let today = {
            let inner = self.state.inner.read().await;
            crate::services::finance_common::site_today(&inner, site_id)
        };

        // 1. If DB pool is available, dissociate in PostgreSQL inside a single transaction
        if let Some(ref pool) = self.state.pool {
            crate::db::site_admin_unit_update_repository::delete_home_owner_in_db(
                pool,
                site_numeric,
                id_numeric,
                today,
            )
            .await?;
        }

        // 2. In-memory state cleanup
        let mut inner = self.state.inner.write().await;

        let target_units: Vec<IndependentUnit> = inner
            .units
            .iter()
            .filter(|u| {
                (u.site_id == site_id
                    || crate::db::parse_id_to_i64(&u.site_id) == Some(site_numeric))
                    && (u.id == unit_or_user_id
                        || crate::db::parse_id_to_i64(&u.id) == id_numeric
                        || u.owner_user_id.as_deref() == Some(unit_or_user_id)
                        || u.owner_user_id
                            .as_ref()
                            .and_then(|uid| crate::db::parse_id_to_i64(uid))
                            == id_numeric
                        || u.tenant_user_id.as_deref() == Some(unit_or_user_id)
                        || u.tenant_user_id
                            .as_ref()
                            .and_then(|uid| crate::db::parse_id_to_i64(uid))
                            == id_numeric)
            })
            .cloned()
            .collect();

        if !target_units.is_empty() {
            let target_unit_ids: Vec<String> = target_units.iter().map(|u| u.id.clone()).collect();
            if self.state.pool.is_none() {
                let has_history = target_unit_ids.iter().any(|uid| {
                    inner.payment_receipts.iter().any(|r| &r.unit_id == uid)
                        || inner.payment_entries.iter().any(|e| &e.unit_id == uid)
                        || inner.advance_total(uid) > rust_decimal::Decimal::ZERO
                        || inner.held_advance_total(uid) > rust_decimal::Decimal::ZERO
                        || inner.dues.iter().any(|d| {
                            &d.unit_id == uid
                                && (d.paid_principal + d.paid_penalty > rust_decimal::Decimal::ZERO
                                    || d.due_date < today)
                        })
                });
                if has_history {
                    return Err(SiteAdminError::Conflict(
                        UNIT_HAS_FINANCIAL_HISTORY.to_string(),
                    ));
                }
            }
            let target_user_ids: std::collections::BTreeSet<String> = target_units
                .iter()
                .flat_map(|u| [u.owner_user_id.clone(), u.tenant_user_id.clone()])
                .flatten()
                .collect();
            let target_members: Vec<UnitMemberDto> = target_unit_ids
                .iter()
                .filter_map(|unit_id| inner.unit_members.get(unit_id))
                .flatten()
                .cloned()
                .collect();
            let target_user_ids: std::collections::BTreeSet<String> = target_user_ids
                .into_iter()
                .chain(
                    target_members
                        .iter()
                        .filter_map(|m| m.resident_user_id.map(|id| id.to_string())),
                )
                .collect();
            let target_person_ids: std::collections::BTreeSet<i64> = inner
                .users
                .iter()
                .filter(|u| target_user_ids.contains(&u.id))
                .filter_map(|u| u.person_id)
                .chain(target_members.iter().filter_map(|m| m.person_id))
                .collect();
            let target_emails: std::collections::BTreeSet<String> = inner
                .users
                .iter()
                .filter(|u| {
                    target_user_ids.contains(&u.id)
                        || u.person_id
                            .is_some_and(|id| target_person_ids.contains(&id))
                })
                .map(|u| crate::domain::email::NormalizedEmail::normalize(&u.email))
                .chain(
                    target_members
                        .iter()
                        .map(|m| crate::domain::email::NormalizedEmail::normalize(&m.email)),
                )
                .collect();

            // Clear matching units for this site
            inner.units.retain(|u| {
                let matches_site = u.site_id == site_id
                    || crate::db::parse_id_to_i64(&u.site_id) == Some(site_numeric);
                if !matches_site {
                    return true;
                }
                !target_unit_ids.contains(&u.id)
            });

            // Clean dues strictly for target units in this site
            inner.dues.retain(|d| !target_unit_ids.contains(&d.unit_id));

            // Clean advance and mappings strictly for target units
            for u_id in &target_unit_ids {
                inner.advance_balances.remove(u_id);
                inner
                    .person_advance_holds
                    .retain(|(unit, _, _), _| unit != u_id);
                inner.unit_members.remove(u_id);
                inner.unit_payer_names.remove(u_id);
                inner.unit_invite_tokens.remove(u_id);
            }

            let active_user_ids: std::collections::BTreeSet<String> = inner
                .units
                .iter()
                .flat_map(|u| [u.owner_user_id.clone(), u.tenant_user_id.clone()])
                .flatten()
                .chain(
                    inner
                        .unit_members
                        .values()
                        .flatten()
                        .filter_map(|m| m.resident_user_id.map(|id| id.to_string())),
                )
                .collect();
            let active_person_ids: std::collections::BTreeSet<i64> = inner
                .users
                .iter()
                .filter(|u| active_user_ids.contains(&u.id))
                .filter_map(|u| u.person_id)
                .chain(
                    inner
                        .unit_members
                        .values()
                        .flatten()
                        .filter_map(|m| m.person_id),
                )
                .collect();
            let active_emails: std::collections::BTreeSet<String> = inner
                .users
                .iter()
                .filter(|u| {
                    active_user_ids.contains(&u.id)
                        || u.person_id
                            .is_some_and(|id| active_person_ids.contains(&id))
                })
                .map(|u| crate::domain::email::NormalizedEmail::normalize(&u.email))
                .chain(
                    inner
                        .unit_members
                        .values()
                        .flatten()
                        .map(|m| crate::domain::email::NormalizedEmail::normalize(&m.email)),
                )
                .collect();
            inner.users.retain(|u| {
                let is_archived_identity = target_user_ids.contains(&u.id)
                    || u.person_id
                        .is_some_and(|id| target_person_ids.contains(&id))
                    || target_emails
                        .contains(&crate::domain::email::NormalizedEmail::normalize(&u.email));
                !is_archived_identity
                    || active_user_ids.contains(&u.id)
                    || u.person_id
                        .is_some_and(|id| active_person_ids.contains(&id))
                    || active_emails
                        .contains(&crate::domain::email::NormalizedEmail::normalize(&u.email))
            });
            Ok(())
        } else {
            // Also check if id is a user
            if let Some(usridx) = inner.users.iter().position(|u| {
                (u.site_id == site_id
                    || crate::db::parse_id_to_i64(&u.site_id) == Some(site_numeric))
                    && (u.id == unit_or_user_id
                        || crate::db::parse_id_to_i64(&u.id) == id_numeric
                        || u.email.eq_ignore_ascii_case(unit_or_user_id))
            }) {
                inner.users.remove(usridx);
                Ok(())
            } else {
                Err(SiteAdminError::NotFound(format!(
                    "Kat maliki / daire '{}' bulunamadı.",
                    unit_or_user_id
                )))
            }
        }
    }
}
