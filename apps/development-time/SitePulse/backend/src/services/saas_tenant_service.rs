use std::collections::HashMap;

use chrono::Utc;

use rust_decimal::Decimal;

use crate::models::{
    AuthProvider, DebtStatus, DuesLiability, PlanType, RegisterSiteRequest, Role,
    SaasGlobalStatsDto, SaasSiteSummaryDto, Site, SiteAdminPasswordResetResponse,
    SiteRegistrationResponse, SiteStatus, UpdateSiteRequest, User,
};
use crate::state::AppState;

/// Errors produced by SaaS multi-tenancy operations.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum SaasTenantError {
    #[error("{0}")]
    Invalid(String),
    #[error("{0}")]
    NotFound(String),
    #[error("{0}")]
    Conflict(String),
    #[error("{0}")]
    Unavailable(String),
}

/// The manager phone is optional, but a supplied one must be a Turkish mobile number.
fn check_manager_phone(phone: &str) -> Result<(), SaasTenantError> {
    if phone.trim().is_empty() {
        return Ok(());
    }
    crate::domain::validate_tr_phone(phone).map_err(SaasTenantError::Invalid)
}

fn resolve_site_city(city: Option<&str>, address: &str) -> String {
    match city {
        Some(value) => value.trim().to_string(),
        None => crate::domain::site_city_or_fallback("", address),
    }
}

pub struct SaasTenantService {
    state: AppState,
}

impl SaasTenantService {
    pub fn new(state: AppState) -> Self {
        Self { state }
    }

    pub async fn register_site(
        &self,
        request: RegisterSiteRequest,
    ) -> Result<SiteRegistrationResponse, SaasTenantError> {
        if request.site_name.trim().is_empty() {
            return Err(SaasTenantError::Invalid(
                "Site name cannot be empty".to_string(),
            ));
        }
        if request.site_admin_email.trim().is_empty() {
            return Err(SaasTenantError::Invalid(
                "Site manager email cannot be empty".to_string(),
            ));
        }
        if request.site_admin_full_name.trim().is_empty() {
            return Err(SaasTenantError::Invalid(
                "Site manager full name cannot be empty".to_string(),
            ));
        }

        crate::services::site_admin_service::validate_email(&request.site_admin_email)
            .map_err(|e| SaasTenantError::Invalid(e.to_string()))?;
        check_manager_phone(&request.site_admin_phone)?;

        let email_norm =
            crate::domain::email::NormalizedEmail::normalize(&request.site_admin_email);
        let city = resolve_site_city(request.city.as_deref(), &request.address);
        let base_slug = to_slug(&request.site_name);

        let (slug, plan, license_end, blocks_list) = {
            let inner = self.state.inner.read().await;
            if self.state.pool.is_none()
                && inner
                    .users
                    .iter()
                    .any(|u| crate::domain::email::same_email(&u.email, &email_norm))
            {
                return Err(SaasTenantError::Conflict(format!(
                    "An account with this email address already exists (zaten mevcut): {}",
                    request.site_admin_email
                )));
            }

            let mut slug = base_slug.clone();
            let mut counter = 1;
            while inner.sites.iter().any(|s| s.slug == slug) {
                slug = format!("{}-{}", base_slug, counter);
                counter += 1;
            }

            let plan = request
                .plan_type
                .as_deref()
                .map(PlanType::from_str_loose)
                .unwrap_or(PlanType::Standard);
            let license_end = crate::domain::clock::default_license_end(
                &crate::models::default_site_timezone(),
                crate::e2e_clock::now_utc(),
            );

            let blocks_list: Vec<String> = match request.blocks {
                Some(b) => b,
                None => vec!["A Blok".to_string(), "B Blok".to_string()],
            };

            (slug, plan, license_end, blocks_list)
        };

        let temp_pass = generate_secure_temporary_password();
        let password_hash = crate::auth::hash_password_async(temp_pass.clone())
            .await
            .map_err(SaasTenantError::Unavailable)?;
        let expires_at = crate::security::temporary_password_expiry_from(self.state.now());

        let (site_id, user_id, block_dtos, person_id) = if let Some(ref pool) = self.state.pool {
            let reg = crate::db::create_site_with_manager_and_blocks(
                pool,
                &request.site_name,
                &city,
                &request.address,
                &slug,
                plan.as_str(),
                license_end,
                &request.site_admin_full_name,
                &request.site_admin_phone,
                &email_norm,
                &password_hash,
                expires_at,
                &blocks_list,
            )
            .await
            .map_err(|e| SaasTenantError::Conflict(crate::db::describe_db_error(e.as_ref())))?;

            (reg.site_id, reg.user_id, reg.blocks, Some(reg.person_id))
        } else {
            let inner = self.state.inner.read().await;
            let max_site = inner
                .sites
                .iter()
                .filter_map(|s| crate::db::parse_id_to_i64(&s.id))
                .max()
                .unwrap_or(0);
            let s_id = (max_site + 1).to_string();

            let max_user = inner
                .users
                .iter()
                .filter_map(|u| crate::db::parse_id_to_i64(&u.id))
                .max()
                .unwrap_or(0);
            let u_id = (max_user + 1).to_string();

            let mut max_block = inner
                .blocks
                .iter()
                .filter_map(|b| crate::db::parse_id_to_i64(&b.id))
                .max()
                .unwrap_or(0);
            let mut created_blocks = Vec::new();
            for bname in &blocks_list {
                max_block += 1;
                created_blocks.push(crate::models::BlockDto {
                    id: max_block.to_string(),
                    site_id: s_id.clone(),
                    block_name: bname.clone(),
                    total_floors: 10,
                });
            }

            (s_id, u_id, created_blocks, None)
        };

        let new_site = Site {
            id: site_id.clone(),
            name: request.site_name.clone(),
            city: city.clone(),
            address: request.address.clone(),
            slug: slug.clone(),
            status: SiteStatus::Active,
            plan_type: plan,
            license_end_date: license_end,
            timezone: crate::models::default_site_timezone(),
            proration_enabled: false,
            auto_close_enabled: false,
            auto_close_day: 10,
            max_open_periods: 2,
            fiscal_year_start_month: 1,
            fiscal_year_start_effective_on: None,
            tax_id: None,
            tax_office: None,
        };

        let admin_user = User {
            id: user_id.clone(),
            site_id: site_id.clone(),
            full_name: request.site_admin_full_name.clone(),
            email: email_norm.clone(),
            phone: request.site_admin_phone.clone(),
            password_hash: Some(password_hash),
            role: Role::SiteManager,
            must_change_password: true,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: Utc::now(),
            person_id,
        };

        {
            let mut inner = self.state.inner.write().await;
            inner.sites.push(new_site);
            inner.users.push(admin_user.clone());
            inner
                .temporary_password_expiry
                .insert(admin_user.id.clone(), expires_at);
            for b in block_dtos {
                inner.blocks.push(b);
            }
        }

        // The manager's own mobile number receives the credential alert. A
        // delivery failure never rolls back the site: the SaaS admin still sees
        // the password on the registration screen and can retry the reset.
        let recipient = crate::services::notification_service::Recipient {
            reference: admin_user.id.clone(),
            name: admin_user.full_name.clone(),
            email: Some(admin_user.email.clone()),
            phone: Some(admin_user.phone.clone()).filter(|phone| !phone.trim().is_empty()),
            has_app: true,
        };
        let body = credential_alert_body(
            &admin_user.full_name,
            &admin_user.email,
            &temp_pass,
            &self.state.settings.app_link("login"),
        );
        if let Err(error) = crate::services::notification_service::send_credential_sms(
            &self.state.settings,
            &recipient,
            CREDENTIAL_ALERT_SUBJECT,
            &body,
        )
        .await
        {
            tracing::warn!(
                user_id = %admin_user.id,
                error = %error,
                "The manager credential alert could not be delivered"
            );
        }

        Ok(SiteRegistrationResponse {
            site_id,
            site_name: request.site_name,
            city,
            slug,
            status: SiteStatus::Active,
            plan_type: plan,
            admin_user_id: user_id,
            admin_full_name: request.site_admin_full_name,
            admin_email: email_norm,
            temporary_password: temp_pass,
            temporary_password_expires_at: Some(expires_at),
            must_change_password: true,
            created_at: Utc::now(),
            blocks: blocks_list,
        })
    }

    pub async fn get_all_sites(&self) -> Vec<SaasSiteSummaryDto> {
        let now = self.state.now();
        let mut sites = self.load_site_summaries().await;
        for site in &mut sites {
            site.primary_manager_temporary_password_expired = site
                .primary_manager_temporary_password_expires_at
                .map(|at| now >= at);
        }
        sites
    }

    async fn load_site_summaries(&self) -> Vec<SaasSiteSummaryDto> {
        if let Some(ref pool) = self.state.pool {
            if let Ok(summaries) = crate::db::fetch_all_saas_site_summaries(pool).await {
                return summaries;
            }
        }

        let inner = self.state.inner.read().await;
        inner
            .sites
            .iter()
            .map(|site| {
                let today = crate::services::management_term_service::today_for(
                    &self.state,
                    &inner,
                    &site.id,
                );
                let primary_manager = crate::services::management_term_service::role_holders(
                    &inner,
                    &site.id,
                    Role::SiteManager,
                    today,
                )
                .first()
                .copied();

                let total_units = inner.units.iter().filter(|u| u.site_id == site.id).count();
                let site_unit_ids: std::collections::HashSet<&str> = inner
                    .units
                    .iter()
                    .filter(|u| u.site_id == site.id)
                    .map(|u| u.id.as_str())
                    .collect();
                let totals = dues_totals(
                    inner
                        .dues
                        .iter()
                        .filter(|d| site_unit_ids.contains(d.unit_id.as_str())),
                    |_| today,
                );

                let site_blocks: Vec<String> = inner
                    .blocks
                    .iter()
                    .filter(|b| b.site_id == site.id || site.id.ends_with(&b.site_id))
                    .map(|b| b.block_name.clone())
                    .collect();
                let blocks = site_blocks;

                SaasSiteSummaryDto {
                    site_id: site.id.clone(),
                    site_name: site.name.clone(),
                    slug: site.slug.clone(),
                    city: site.display_city(),
                    address: site.address.clone(),
                    status: site.status,
                    plan_type: site.plan_type,
                    license_end_date: site.license_end_date,
                    total_units: total_units as i32,
                    monthly_dues_volume: totals.accrued,
                    collected_amount: totals.collected,
                    overdue_amount: totals.overdue,
                    primary_manager_name: primary_manager
                        .map(|m| m.full_name.clone())
                        .unwrap_or_default(),
                    primary_manager_email: primary_manager
                        .map(|m| m.email.clone())
                        .unwrap_or_default(),
                    primary_manager_phone: primary_manager
                        .map(|m| m.phone.clone())
                        .unwrap_or_default(),
                    primary_manager_must_change_password: primary_manager
                        .map(|m| m.must_change_password),
                    primary_manager_temporary_password_expires_at: primary_manager
                        .filter(|m| m.must_change_password)
                        .and_then(|m| inner.temporary_password_expiry.get(&m.id).copied()),
                    primary_manager_temporary_password_expired: None,
                    blocks,
                }
            })
            .collect()
    }

    pub async fn get_global_stats(&self) -> SaasGlobalStatsDto {
        if let Some(p) = self.state.db_pool() {
            if let Ok(stats) = crate::db::fetch_saas_global_stats(p).await {
                return stats;
            }
        }

        let inner = self.state.inner.read().await;
        let total_sites = inner.sites.len();
        let active_sites = inner
            .sites
            .iter()
            .filter(|s| s.status == SiteStatus::Active)
            .count();
        let total_units = inner.units.len();
        // Each due is overdue by its own site's date, not one site's.
        let day = |site_id: &str| {
            crate::services::management_term_service::today_for(&self.state, &inner, site_id)
        };
        let site_days: HashMap<&str, chrono::NaiveDate> = inner
            .sites
            .iter()
            .map(|s| (s.id.as_str(), day(&s.id)))
            .collect();
        let unit_days: HashMap<&str, chrono::NaiveDate> = inner
            .units
            .iter()
            .map(|u| {
                let today = site_days.get(u.site_id.as_str()).copied();
                (u.id.as_str(), today.unwrap_or_else(|| day(&u.site_id)))
            })
            .collect();
        let default_day = day("");
        let totals = dues_totals(inner.dues.iter(), |d| {
            unit_days
                .get(d.unit_id.as_str())
                .copied()
                .unwrap_or(default_day)
        });

        SaasGlobalStatsDto {
            total_sites,
            active_sites,
            total_units,
            monthly_collection_volume: totals.accrued,
            collected_amount: totals.collected,
            overdue_amount: totals.overdue,
        }
    }

    pub async fn delete_site(&self, site_id: &str) -> Result<(), SaasTenantError> {
        let actual_site_id = {
            let inner = self.state.inner.read().await;
            let site = inner
                .sites
                .iter()
                .find(|s| {
                    s.id == site_id
                        || crate::db::parse_id_to_i64(&s.id) == crate::db::parse_id_to_i64(site_id)
                })
                .ok_or_else(|| {
                    SaasTenantError::NotFound(format!("Site with id '{}' not found", site_id))
                })?;

            let actual_site_id = site.id.clone();

            // Invariant Guard 1: Check if any independent units exist for this site
            let has_units = inner.units.iter().any(|u| {
                u.site_id == actual_site_id
                    || crate::db::parse_id_to_i64(&u.site_id)
                        == crate::db::parse_id_to_i64(&actual_site_id)
            });
            if has_units {
                return Err(SaasTenantError::Conflict(format!(
                    "Cannot delete site '{}': active units exist in complex (işlem kaydı mevcut)",
                    site_id
                )));
            }

            // Invariant Guard 2: Check if any pending registrations exist for this site
            let has_pending = inner.pending_registrations.iter().any(|r| {
                r.site_id == actual_site_id
                    || crate::db::parse_id_to_i64(&r.site_id)
                        == crate::db::parse_id_to_i64(&actual_site_id)
            });
            if has_pending {
                return Err(SaasTenantError::Conflict(format!(
                    "Cannot delete site '{}': pending registration requests exist",
                    site_id
                )));
            }

            // Invariant Guard 3: Check if any dues liabilities exist for units belonging to this site
            let unit_ids: Vec<String> = inner
                .units
                .iter()
                .filter(|u| {
                    u.site_id == actual_site_id
                        || crate::db::parse_id_to_i64(&u.site_id)
                            == crate::db::parse_id_to_i64(&actual_site_id)
                })
                .map(|u| u.id.clone())
                .collect();
            let has_dues = inner.dues.iter().any(|d| unit_ids.contains(&d.unit_id));
            if has_dues {
                return Err(SaasTenantError::Conflict(format!(
                    "Cannot delete site '{}': financial dues liabilities exist",
                    site_id
                )));
            }
            actual_site_id
        };

        // Invariants passed: soft-delete. The row (and anything that references it)
        // is kept for audit; the site disappears from listings and its users can
        // no longer sign in. The database is updated first, memory only on success.
        if let Some(ref pool) = self.state.pool {
            crate::db::soft_delete_site(pool, &actual_site_id)
                .await
                .map_err(|e| SaasTenantError::Unavailable(e.to_string()))?;
        }

        {
            let mut inner = self.state.inner.write().await;
            if let Some(pos) = inner.sites.iter().position(|s| s.id == actual_site_id) {
                inner.sites.remove(pos);
            }
            inner.users.retain(|u| {
                !crate::auth::same_id(&u.site_id, &actual_site_id) || u.role == Role::SaasAdmin
            });
        }

        Ok(())
    }

    pub async fn update_site(
        &self,
        site_id: &str,
        req: UpdateSiteRequest,
    ) -> Result<SaasSiteSummaryDto, SaasTenantError> {
        // Issuer tax id printed on receipts (O-5): validated before anything changes.
        let tax_id: Option<Option<String>> = match req.tax_id.as_deref() {
            None => None,
            Some(raw) => {
                let clean: String = raw.chars().filter(|c| !c.is_whitespace()).collect();
                let valid = clean.is_empty()
                    || ((clean.len() == 10 || clean.len() == 11)
                        && clean.chars().all(|c| c.is_ascii_digit()));
                if !valid {
                    return Err(SaasTenantError::Invalid(
                        "tax_id must be 10 (VKN) or 11 (TCKN) digits".to_string(),
                    ));
                }
                Some(if clean.is_empty() { None } else { Some(clean) })
            }
        };
        if let Some(ref phone) = req.site_admin_phone {
            check_manager_phone(phone)?;
        }
        if let Some(ref email) = req.site_admin_email {
            if !email.trim().is_empty() {
                crate::services::site_admin_service::validate_email(email)
                    .map_err(|e| SaasTenantError::Invalid(e.to_string()))?;
            }
        }
        let _update_guard = self.state.saas_update_lock.lock().await;
        // Stage changes privately. Publish them only after the database commits.
        let mut inner = self.state.inner.read().await.clone();
        let site_idx = inner
            .sites
            .iter()
            .position(|s| {
                s.id == site_id
                    || crate::db::parse_id_to_i64(&s.id) == crate::db::parse_id_to_i64(site_id)
            })
            .ok_or_else(|| {
                SaasTenantError::NotFound(format!("Site with id '{}' not found", site_id))
            })?;
        let actual_site_id = inner.sites[site_idx].id.clone();
        let original_admin = inner
            .users
            .iter()
            .find(|u| {
                crate::auth::same_id(&u.site_id, &actual_site_id)
                    && u.role == Role::SiteManager
                    && is_login_account(u)
            })
            .cloned();

        // Validate everything before mutating state, so a rejected request leaves
        // both memory and PostgreSQL untouched.
        if let Some(ref name) = req.site_name {
            if name.trim().is_empty() {
                return Err(SaasTenantError::Invalid(
                    "Site name cannot be empty".to_string(),
                ));
            }
        }

        // Check email uniqueness if a new email is provided
        if let Some(ref email) = req.site_admin_email {
            let email_clean = crate::domain::email::NormalizedEmail::normalize(email);
            if !email_clean.is_empty() {
                let user_idx = inner.users.iter().position(|u| {
                    (u.site_id == actual_site_id
                        || crate::db::parse_id_to_i64(&u.site_id)
                            == crate::db::parse_id_to_i64(&actual_site_id))
                        && u.role == Role::SiteManager
                        && is_login_account(u)
                });
                let current = user_idx.map(|idx| &inner.users[idx]);
                // The manager's own `person-<id>` shadow row carries the same email;
                // it is the same person, not a second account.
                let email_exists = inner.users.iter().any(|u| {
                    let same_person = current.is_some_and(|c| {
                        c.id == u.id || (c.person_id.is_some() && c.person_id == u.person_id)
                    });
                    !same_person && crate::domain::email::same_email(&u.email, &email_clean)
                });
                if email_exists {
                    return Err(SaasTenantError::Conflict(format!(
                        "An account with this email address already exists (zaten mevcut): {}",
                        email
                    )));
                }
            }
        }

        // Blocks are reconciled by name: kept names keep their ids (units reference
        // them), so only blocks that disappear from the list are removed.
        let requested_blocks: Option<Vec<String>> = req.blocks.as_ref().map(|names| {
            let mut unique: Vec<String> = Vec::new();
            for name in names.iter().map(|n| n.trim()).filter(|n| !n.is_empty()) {
                if !unique.iter().any(|u| u == name) {
                    unique.push(name.to_string());
                }
            }
            unique
        });
        if let Some(ref wanted) = requested_blocks {
            let occupied = inner
                .blocks
                .iter()
                .filter(|b| {
                    b.site_id == actual_site_id
                        || crate::db::parse_id_to_i64(&b.site_id)
                            == crate::db::parse_id_to_i64(&actual_site_id)
                })
                .filter(|b| !wanted.contains(&b.block_name))
                .find(|b| {
                    inner
                        .units
                        .iter()
                        .any(|u| crate::auth::same_id(&u.block_id, &b.id))
                });
            if let Some(block) = occupied {
                return Err(SaasTenantError::Conflict(format!(
                    "Block '{}' still has units and cannot be removed",
                    block.block_name
                )));
            }
        }

        if let Some(ref name) = req.site_name {
            inner.sites[site_idx].name = name.trim().to_string();
            inner.sites[site_idx].slug = to_slug(name);
        }
        if let Some(ref city) = req.city {
            inner.sites[site_idx].city = city.trim().to_string();
        }
        if let Some(ref addr) = req.address {
            inner.sites[site_idx].address = addr.trim().to_string();
            if req.city.is_none() && inner.sites[site_idx].city.is_empty() && addr.contains(',') {
                inner.sites[site_idx].city = crate::domain::site_city_or_fallback("", addr);
            }
        }
        if let Some(ref status) = req.status {
            inner.sites[site_idx].status = SiteStatus::from_str_loose(status);
        }
        if let Some(ref plan) = req.plan_type {
            inner.sites[site_idx].plan_type = PlanType::from_str_loose(plan);
        }
        if let Some(tax_id) = tax_id.clone() {
            inner.sites[site_idx].tax_id = tax_id;
        }
        if let Some(ref office) = req.tax_office {
            let office = office.trim();
            inner.sites[site_idx].tax_office = if office.is_empty() {
                None
            } else {
                Some(office.to_string())
            };
        }

        let updated_site = inner.sites[site_idx].clone();

        // Update site admin user if details are provided
        let mut admin_user_to_save: Option<User> = None;
        let mut recovery_identity_changed = None;
        if req.site_admin_full_name.is_some()
            || req.site_admin_email.is_some()
            || req.site_admin_phone.is_some()
        {
            if let Some(user) = inner.users.iter_mut().find(|u| {
                (u.site_id == actual_site_id
                    || crate::db::parse_id_to_i64(&u.site_id)
                        == crate::db::parse_id_to_i64(&actual_site_id))
                    && u.role == Role::SiteManager
                    && is_login_account(u)
            }) {
                if let Some(ref fname) = req.site_admin_full_name {
                    if !fname.trim().is_empty() {
                        user.full_name = fname.trim().to_string();
                    }
                }
                if let Some(ref email) = req.site_admin_email {
                    let email_clean = crate::domain::email::NormalizedEmail::normalize(email);
                    if !email_clean.is_empty() && user.email != email_clean {
                        recovery_identity_changed = Some(user.id.clone());
                        user.email = email_clean;
                    }
                }
                if let Some(ref phone) = req.site_admin_phone {
                    user.phone = phone.trim().to_string();
                }
                admin_user_to_save = Some(user.clone());
            }
        }

        if let Some(ref user_id) = recovery_identity_changed {
            if let Some(admin) = admin_user_to_save.as_ref() {
                for card in inner.users.iter_mut().filter(|u| {
                    u.is_person_card()
                        && admin.person_id.is_some()
                        && u.person_id == admin.person_id
                }) {
                    card.email = admin.email.clone();
                    card.full_name = admin.full_name.clone();
                    card.phone = admin.phone.clone();
                }
            }
            for entry in inner.account_activations.values_mut() {
                if entry.user_id == *user_id && entry.purpose == crate::services::account_activation_service::ActivationPurpose::PasswordReset {
                    entry.used = true;
                }
            }
        }

        // Update blocks if provided
        if let Some(ref wanted) = requested_blocks {
            inner.blocks.retain(|b| {
                let same_site = b.site_id == actual_site_id
                    || crate::db::parse_id_to_i64(&b.site_id)
                        == crate::db::parse_id_to_i64(&actual_site_id);
                !same_site || wanted.contains(&b.block_name)
            });
            let mut max_block = inner
                .blocks
                .iter()
                .filter_map(|b| crate::db::parse_id_to_i64(&b.id))
                .max()
                .unwrap_or(0);
            for name in wanted {
                let exists = inner
                    .blocks
                    .iter()
                    .filter(|b| {
                        b.site_id == actual_site_id
                            || crate::db::parse_id_to_i64(&b.site_id)
                                == crate::db::parse_id_to_i64(&actual_site_id)
                    })
                    .any(|b| &b.block_name == name);
                if !exists {
                    max_block += 1;
                    inner.blocks.push(crate::models::BlockDto {
                        id: max_block.to_string(),
                        site_id: actual_site_id.clone(),
                        block_name: name.clone(),
                        total_floors: 10,
                    });
                }
            }
        }
        let updated_blocks: Vec<String> = match requested_blocks {
            Some(wanted) => wanted,
            None => inner
                .blocks
                .iter()
                .filter(|b| {
                    b.site_id == actual_site_id
                        || crate::db::parse_id_to_i64(&b.site_id)
                            == crate::db::parse_id_to_i64(&actual_site_id)
                })
                .map(|b| b.block_name.clone())
                .collect(),
        };

        // Find current admin info for summary
        let admin_info = inner.users.iter().find(|u| {
            (u.site_id == actual_site_id
                || crate::db::parse_id_to_i64(&u.site_id)
                    == crate::db::parse_id_to_i64(&actual_site_id))
                && u.role == Role::SiteManager
                && is_login_account(u)
        });

        let primary_name = admin_info.map(|u| u.full_name.clone()).unwrap_or_default();
        let primary_email = admin_info.map(|u| u.email.clone()).unwrap_or_default();
        let primary_phone = admin_info.map(|u| u.phone.clone()).unwrap_or_default();
        let primary_must_change_password = admin_info.map(|u| u.must_change_password);
        let pending_manager_id = admin_info
            .filter(|u| u.must_change_password)
            .map(|u| u.id.clone());

        let total_units = inner
            .units
            .iter()
            .filter(|u| {
                u.site_id == actual_site_id
                    || crate::db::parse_id_to_i64(&u.site_id)
                        == crate::db::parse_id_to_i64(&actual_site_id)
            })
            .count() as i32;

        let site_unit_ids: std::collections::HashSet<&str> = inner
            .units
            .iter()
            .filter(|u| {
                u.site_id == actual_site_id
                    || crate::db::parse_id_to_i64(&u.site_id)
                        == crate::db::parse_id_to_i64(&actual_site_id)
            })
            .map(|u| u.id.as_str())
            .collect();

        let today = crate::services::management_term_service::today_for(
            &self.state,
            &inner,
            &actual_site_id,
        );
        let totals = dues_totals(
            inner
                .dues
                .iter()
                .filter(|d| site_unit_ids.contains(d.unit_id.as_str())),
            |_| today,
        );

        let primary_expires_at = match pending_manager_id {
            Some(id) => crate::security::temporary_password_expires_at(&self.state, &id)
                .await
                .unwrap_or_else(|error| {
                    tracing::warn!(user_id = %id, ?error, "Temporary password expiry unavailable");
                    None
                }),
            None => None,
        };

        if let Some(ref pool) = self.state.pool {
            crate::db::site_repository::save_saas_site_update(
                pool,
                &updated_site,
                original_admin.as_ref(),
                admin_user_to_save.as_ref(),
                req.blocks.as_ref().map(|_| updated_blocks.as_slice()),
            )
            .await
            .map_err(|e| SaasTenantError::Unavailable(e.to_string()))?;
        }

        // Publish only the fields owned by this update, preserving unrelated activity.
        {
            let mut live = self.state.inner.write().await;
            if let Some(site) = live.sites.iter_mut().find(|s| s.id == actual_site_id) {
                *site = updated_site.clone();
            }
            if let Some(ref admin) = admin_user_to_save {
                for user in live.users.iter_mut().filter(|u| {
                    u.id == admin.id
                        || (u.is_person_card()
                            && admin.person_id.is_some()
                            && u.person_id == admin.person_id)
                }) {
                    user.email = admin.email.clone();
                    user.full_name = admin.full_name.clone();
                    user.phone = admin.phone.clone();
                }
            }
            if let Some(ref user_id) = recovery_identity_changed {
                for entry in live.account_activations.values_mut() {
                    if entry.user_id == *user_id && entry.purpose == crate::services::account_activation_service::ActivationPurpose::PasswordReset {
                        entry.used = true;
                    }
                }
            }
            if req.blocks.is_some() {
                live.blocks
                    .retain(|b| !crate::auth::same_id(&b.site_id, &actual_site_id));
                live.blocks.extend(
                    inner
                        .blocks
                        .iter()
                        .filter(|b| crate::auth::same_id(&b.site_id, &actual_site_id))
                        .cloned(),
                );
            }
        }

        let city = updated_site.display_city();
        Ok(SaasSiteSummaryDto {
            site_id: actual_site_id,
            site_name: updated_site.name,
            slug: updated_site.slug,
            city,
            address: updated_site.address,
            status: updated_site.status,
            plan_type: updated_site.plan_type,
            license_end_date: updated_site.license_end_date,
            total_units,
            monthly_dues_volume: totals.accrued,
            collected_amount: totals.collected,
            overdue_amount: totals.overdue,
            primary_manager_name: primary_name,
            primary_manager_email: primary_email,
            primary_manager_phone: primary_phone,
            primary_manager_must_change_password: primary_must_change_password,
            primary_manager_temporary_password_expires_at: primary_expires_at,
            primary_manager_temporary_password_expired: primary_expires_at
                .map(|at| self.state.now() >= at),
            blocks: updated_blocks,
        })
    }

    pub async fn reset_site_admin_password(
        &self,
        site_id: &str,
    ) -> Result<SiteAdminPasswordResetResponse, SaasTenantError> {
        let temp_pass = generate_secure_temporary_password();
        let password_hash = crate::auth::hash_password_async(temp_pass.clone())
            .await
            .map_err(SaasTenantError::Unavailable)?;
        let expires_at = crate::security::temporary_password_expiry_from(self.state.now());

        if let Some(ref pool) = self.state.pool {
            let res_opt = crate::db::reset_site_admin_password_by_site(
                pool,
                site_id,
                &password_hash,
                expires_at,
            )
            .await
            .map_err(|e| SaasTenantError::Unavailable(e.to_string()))?;

            if let Some(res) = res_opt {
                // Sync in-memory state
                let mut inner = self.state.inner.write().await;
                if let Some(user) = inner.users.iter_mut().find(|u| {
                    u.id == res.user_id.to_string()
                        || crate::db::parse_id_to_i64(&u.id) == Some(res.user_id)
                        || crate::domain::email::same_email(&u.email, &res.user_email)
                }) {
                    user.password_hash = Some(password_hash.clone());
                    user.must_change_password = true;
                }

                return Ok(SiteAdminPasswordResetResponse {
                    site_id: res.site_id.to_string(),
                    site_name: res.site_name,
                    admin_user_id: res.user_id.to_string(),
                    admin_full_name: res.user_name,
                    admin_email: res.user_email,
                    temporary_password: temp_pass,
                    temporary_password_expires_at: Some(expires_at),
                    must_change_password: true,
                    renewed_at: Utc::now(),
                });
            } else {
                return Err(SaasTenantError::NotFound(format!(
                    "Site {} not found or has no active site manager",
                    site_id
                )));
            }
        }

        let inner = self.state.inner.read().await;

        let site = inner
            .sites
            .iter()
            .find(|s| {
                s.id == site_id
                    || crate::db::parse_id_to_i64(&s.id) == crate::db::parse_id_to_i64(site_id)
            })
            .ok_or_else(|| {
                SaasTenantError::NotFound(format!("Site with id '{}' not found", site_id))
            })?
            .clone();

        let actual_site_id = site.id.clone();

        let user_idx = inner
            .users
            .iter()
            .position(|u| {
                (u.site_id == actual_site_id
                    || crate::db::parse_id_to_i64(&u.site_id)
                        == crate::db::parse_id_to_i64(&actual_site_id))
                    && u.role == Role::SiteManager
                    && is_login_account(u)
            })
            .ok_or_else(|| {
                SaasTenantError::NotFound(format!("No SiteManager found for site '{}'", site_id))
            })?;

        let admin_user_id;
        let admin_full_name;
        let admin_email;
        let updated_user = {
            let mut user = inner.users[user_idx].clone();
            user.password_hash = Some(password_hash);
            user.must_change_password = true;
            admin_user_id = user.id.clone();
            admin_full_name = user.full_name.clone();
            admin_email = user.email.clone();
            user
        };
        drop(inner);

        // Database first, without the global lock: memory gets the new credential
        // only once it is stored, so the two never disagree about a password.
        if let Some(ref pool) = self.state.pool {
            crate::db::save_user(pool, &updated_user)
                .await
                .map_err(|e| SaasTenantError::Unavailable(e.to_string()))?;
        }
        {
            let mut inner = self.state.inner.write().await;
            if let Some(user) = inner.users.iter_mut().find(|u| u.id == updated_user.id) {
                *user = updated_user.clone();
            }
            inner
                .temporary_password_expiry
                .insert(updated_user.id.clone(), expires_at);
        }

        Ok(SiteAdminPasswordResetResponse {
            site_id: site.id,
            site_name: site.name,
            admin_user_id,
            admin_full_name,
            admin_email,
            temporary_password: temp_pass,
            temporary_password_expires_at: Some(expires_at),
            must_change_password: true,
            renewed_at: Utc::now(),
        })
    }
}

#[derive(Default)]
struct DuesTotals {
    accrued: Decimal,
    collected: Decimal,
    overdue: Decimal,
}

/// Principal totals; a cancelled accrual owes nothing and is left out.
fn dues_totals<'a>(
    dues: impl Iterator<Item = &'a DuesLiability>,
    today_of: impl Fn(&DuesLiability) -> chrono::NaiveDate,
) -> DuesTotals {
    dues.filter(|d| d.status != DebtStatus::Cancelled).fold(
        DuesTotals::default(),
        |mut totals, d| {
            totals.accrued += d.principal_amount;
            totals.collected += d.paid_principal;
            if d.status != DebtStatus::Paid && d.due_date < today_of(d) {
                totals.overdue += (d.principal_amount - d.paid_principal).max(Decimal::ZERO);
            }
            totals
        },
    )
}

/// True for a real login account; false for the `person-<id>` shadow rows that
/// state hydration adds to `users` for resident resolution.
fn is_login_account(user: &User) -> bool {
    !user.id.starts_with("person-")
}

pub fn to_slug(input: &str) -> String {
    // Shared folding: "İstanbul" -> "istanbul" (the previous per-call
    // replacement left U+0307 behind and produced "i-stanbul"). Stored slugs
    // are identifiers and are never regenerated by this change.
    let s = crate::domain::fold_turkish(input);
    let cleaned: String = s
        .chars()
        .map(|c| if c.is_alphanumeric() { c } else { '-' })
        .collect();
    let trimmed = cleaned.trim_matches('-');
    if trimmed.is_empty() {
        "site".to_string()
    } else {
        trimmed.to_string()
    }
}

fn generate_secure_temporary_password() -> String {
    crate::auth::generate_scoped_temporary_password(crate::auth::TemporaryPasswordScope::SiteAdmin)
}

const CREDENTIAL_ALERT_SUBJECT: &str = "SitePulse yönetici girişiniz";

/// The SMS a new site manager receives: where to sign in and the temporary
/// password the SaaS admin just saw. The first sign-in forces a new password.
fn credential_alert_body(
    full_name: &str,
    email: &str,
    temporary_password: &str,
    login_link: &str,
) -> String {
    format!(
        "Sayın {full_name}, SitePulse site yönetici hesabınız hazır.\n\
         Giriş: {login_link}\n\
         E-posta: {email}\n\
         Geçici şifre: {temporary_password}\n\
         İlk girişte şifrenizi değiştirmeniz istenecek."
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn credential_alert_carries_the_login_and_the_temporary_password() {
        let body = credential_alert_body(
            "Murat Yıldırım",
            "murat@e2e.test",
            "SP-TEMP-1234",
            "https://sitepulse.test/#/login",
        );
        assert!(body.contains("Murat Yıldırım"));
        assert!(body.contains("https://sitepulse.test/#/login"));
        assert!(body.contains("murat@e2e.test"));
        assert!(body.contains("SP-TEMP-1234"));
        assert!(body.contains("şifrenizi değiştirmeniz"));
    }
}
