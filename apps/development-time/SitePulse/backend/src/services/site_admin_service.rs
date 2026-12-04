use chrono::Utc;
use regex::Regex;
use std::sync::LazyLock;

use rust_decimal::Decimal;

use crate::models::{
    AuthProvider, DebtStatus, DebtorType, HomeOwnerResponse, IndependentUnit, OccupancyStatus,
    RegisterHomeOwnerRequest, Role, UnitMemberDto, User,
};
use crate::services::account_activation_service::{
    self as activation, AccountActivationService, ActivationPurpose, IssuedToken,
};
use crate::services::virtual_iban_service::VirtualIbanService;
use crate::state::AppState;

/// Refusal for deleting a unit that has payments, receipts, advance history, paid dues or a matured receivable.
pub const UNIT_HAS_FINANCIAL_HISTORY: &str =
    "Bu dairenin finansal geçmişi (ödeme, makbuz, avans, ödenmiş veya vadesi geçmiş aidat) var; silinemez. Tahliye veya malik devri kullanın.";

/// S8: one refusal for an address in use anywhere, without echoing it back.
pub const EMAIL_NOT_AVAILABLE: &str =
    "This email address cannot be used for a new account. Check it or contact support.";

/// A login email change was asked without identity permission and a recent step-up.
pub const LOGIN_CHANGE_NEEDS_STEP_UP: &str =
    "Changing a login email requires identity permission and a recent password check.";

/// Monthly dues used when neither a house type tariff nor an amount is given (F4).
pub const DEFAULT_MONTHLY_DUES: Decimal = Decimal::from_parts(140000, 0, 0, false, 2);
/// Response warning: the dues amount was not given and the default was used.
pub const WARNING_DUES_DEFAULTED: &str = "DUES_DEFAULTED";
/// Response warning: no land share was given; the site's most common share was used.
pub const WARNING_LAND_SHARE_DEFAULTED: &str = "LAND_SHARE_DEFAULTED";
static EMAIL_PATTERN: LazyLock<Result<Regex, regex::Error>> =
    LazyLock::new(|| Regex::new(r"^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$"));

/// A land share that is not a positive whole number.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[error("Land share must be a positive whole number of shares.")]
pub struct InvalidLandShare;

/// Typed service errors for site-admin operations (units, residents, blocks, tariffs).
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum SiteAdminError {
    #[error("{0}")]
    Invalid(String),
    #[error("{0}")]
    NotFound(String),
    #[error("{0}")]
    Conflict(String),
    #[error("{0}")]
    LoginChangeNotAllowed(String),
    #[error("{0}")]
    Unavailable(String),
    #[error("{0}")]
    Internal(String),
}

pub type SiteAdminResult<T> = Result<T, SiteAdminError>;

/// F3: a land share is a positive whole number of shares; `n/d` from older clients reads as `n`.
pub fn parse_land_share(value: Option<&str>) -> Result<Option<i32>, InvalidLandShare> {
    let Some(raw) = value.map(str::trim).filter(|v| !v.is_empty()) else {
        return Ok(None);
    };
    let numerator = match raw.split_once('/') {
        Some((numerator, denominator)) => {
            if denominator.contains('/')
                || !matches!(denominator.trim().parse::<i32>(), Ok(value) if value > 0)
            {
                return Err(InvalidLandShare);
            }
            numerator.trim()
        }
        None => raw,
    };
    numerator
        .parse::<i32>()
        .ok()
        .filter(|n| *n > 0)
        .map(Some)
        .ok_or(InvalidLandShare)
}

/// The chosen person is not one of this site's people.
pub const PERSON_NOT_FOUND: &str = "Person not found";

/// The unit is not in this site (or does not exist); never answered with invented data.
pub const UNIT_NOT_FOUND: &str = "Unit not found";
/// A household member joins the active occupancy; a vacant unit has none.
pub const NO_HOUSEHOLD_TO_JOIN: &str =
    "The unit is vacant; move a tenant or the owner in before adding household members";

/// A login email change staged until the new address confirms it.
struct PendingEmailChange {
    user_id: String,
    name: String,
    old_email: String,
    new_email: String,
    issued: IssuedToken,
}

/// Why a person's email change was refused.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum EmailChangeError {
    #[error("{0}")]
    Invalid(String),
    #[error("{EMAIL_NOT_AVAILABLE}")]
    NotAvailable,
    #[error("{UNIT_NOT_FOUND}")]
    NotFound,
    /// A login email change needs `PersonIdentityManage` and a recent step-up.
    #[error("{LOGIN_CHANGE_NEEDS_STEP_UP}")]
    LoginChangeNotAllowed,
    #[error("DB error: {0}")]
    Storage(String),
}

impl From<EmailChangeError> for SiteAdminError {
    fn from(err: EmailChangeError) -> Self {
        match err {
            EmailChangeError::Invalid(m) => Self::Invalid(m),
            EmailChangeError::NotAvailable => Self::Conflict(EMAIL_NOT_AVAILABLE.to_string()),
            EmailChangeError::NotFound => Self::NotFound(UNIT_NOT_FOUND.to_string()),
            EmailChangeError::LoginChangeNotAllowed => {
                Self::LoginChangeNotAllowed(LOGIN_CHANGE_NEEDS_STEP_UP.to_string())
            }
            EmailChangeError::Storage(m) => Self::Internal(m),
        }
    }
}

impl From<crate::db::occupancy_repository::OccupancyError> for SiteAdminError {
    fn from(err: crate::db::occupancy_repository::OccupancyError) -> Self {
        use crate::db::occupancy_repository::OccupancyError;
        match err {
            OccupancyError::UnitNotFound => Self::NotFound(UNIT_NOT_FOUND.to_string()),
            OccupancyError::PersonNotFound => Self::NotFound(PERSON_NOT_FOUND.to_string()),
            OccupancyError::Storage(detail) => Self::Internal(detail),
            OccupancyError::TenantRequired
            | OccupancyError::InvalidEmail(_)
            | OccupancyError::InvalidDate(_) => Self::Invalid(err.to_string()),
            other => Self::Conflict(other.to_string()),
        }
    }
}

impl From<crate::db::site_admin_unit_repository::SiteAdminDbError> for SiteAdminError {
    fn from(err: crate::db::site_admin_unit_repository::SiteAdminDbError) -> Self {
        use crate::db::site_admin_unit_repository::SiteAdminDbError;
        match err {
            SiteAdminDbError::Invalid(m) => Self::Invalid(m),
            SiteAdminDbError::NotFound(m) => Self::NotFound(m),
            SiteAdminDbError::Conflict(m) => Self::Conflict(m),
            SiteAdminDbError::LoginChangeNotAllowed => {
                Self::LoginChangeNotAllowed(LOGIN_CHANGE_NEEDS_STEP_UP.to_string())
            }
            SiteAdminDbError::EmailNotAvailable => Self::Conflict(EMAIL_NOT_AVAILABLE.to_string()),
            SiteAdminDbError::NoHouseholdToJoin => Self::Invalid(NO_HOUSEHOLD_TO_JOIN.to_string()),
            SiteAdminDbError::UnitNotFound => Self::NotFound(UNIT_NOT_FOUND.to_string()),
            SiteAdminDbError::UnitHasFinancialHistory => {
                Self::Conflict(UNIT_HAS_FINANCIAL_HISTORY.to_string())
            }
            SiteAdminDbError::Occupancy(e) => e.into(),
            SiteAdminDbError::Internal(m) => Self::Internal(m),
        }
    }
}

fn make_token_material() -> crate::db::site_admin_unit_repository::IssuedTokenMaterial {
    let (issued, digest) = activation::prepare_issued_token();
    crate::db::site_admin_unit_repository::IssuedTokenMaterial {
        token: issued.token,
        digest,
        expires_at: issued.expires_at,
    }
}

/// The no-database counterpart of database email staging for a login user.
fn stage_memory_email_change(
    inner: &mut crate::state::AppStateInner,
    user_idx: usize,
    requested: &str,
    changes: &mut Vec<PendingEmailChange>,
    login_change_allowed: bool,
) -> Result<(), EmailChangeError> {
    let new_email = crate::domain::email::NormalizedEmail::normalize(requested);
    validate_email(&new_email).map_err(|e| EmailChangeError::Invalid(e.to_string()))?;
    let user = inner.users[user_idx].clone();
    if crate::domain::email::same_email(&user.email, &new_email) {
        return Ok(());
    }
    if !login_change_allowed {
        return Err(EmailChangeError::LoginChangeNotAllowed);
    }
    if inner
        .users
        .iter()
        .any(|u| u.id != user.id && crate::domain::email::same_email(&u.email, &new_email))
    {
        return Err(EmailChangeError::NotAvailable);
    }
    let issued = activation::issue_in_memory(
        inner,
        &user.id,
        ActivationPurpose::EmailChange,
        Some(&new_email),
    );
    changes.push(PendingEmailChange {
        user_id: user.id,
        name: user.full_name,
        old_email: user.email,
        new_email,
        issued,
    });
    Ok(())
}

pub struct SiteAdminService {
    state: AppState,
}

pub fn validate_email(email: &str) -> SiteAdminResult<()> {
    let email = email.trim();
    if email.is_empty() {
        return Err(SiteAdminError::Invalid(
            "E-posta adresi boş bırakılamaz.".to_string(),
        ));
    }
    let pattern = EMAIL_PATTERN
        .as_ref()
        .map_err(|_| SiteAdminError::Internal("Email validation is unavailable".to_string()))?;
    if !pattern.is_match(email) {
        return Err(SiteAdminError::Invalid(
            "Geçerli bir e-posta adresi giriniz (örn: sakin@sitepulse.io).".to_string(),
        ));
    }
    Ok(())
}

pub fn validate_phone(phone: &str) -> SiteAdminResult<()> {
    crate::domain::validate_tr_phone(phone).map_err(SiteAdminError::Invalid)
}

/// The code a block is registered under: "a blok", "A-Blok" and "A" are all `A`;
/// an empty name is `A`.
pub fn block_code(name: &str) -> String {
    let code = name
        .to_uppercase()
        .replace("BLOK", "")
        .replace(['-', '_', ' '], "")
        .trim()
        .to_string();
    if code.is_empty() {
        "A".to_string()
    } else {
        code
    }
}

impl SiteAdminService {
    pub fn new(state: AppState) -> Self {
        Self { state }
    }

    pub async fn register_home_owner(
        &self,
        site_id: &str,
        request: RegisterHomeOwnerRequest,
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
        validate_phone(&request.phone)?;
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

        // PostgreSQL owns active identity availability; cached people can outlive archival.
        if self.state.pool.is_none() {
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

        let effective_floor = if request.floor > 0 {
            request.floor
        } else {
            ((request.unit_no - 1) / 4) + 1
        };

        let effective_house_type = request
            .house_type
            .clone()
            .or_else(|| Some("2+1".to_string()));
        let mut resolved_dues = request.monthly_dues;
        let mut house_type_tariff_amount: Option<rust_decimal::Decimal> = None;

        // Resolve monthly dues from house_type tariff
        if let Some(ref ht_name) = effective_house_type {
            let inner = self.state.inner.read().await;
            if let Some(tariff) = inner.house_types.iter().find(|t| {
                (t.site_id == site_id
                    || crate::db::parse_id_to_i64(&t.site_id)
                        == crate::db::parse_id_to_i64(site_id))
                    && t.type_name.eq_ignore_ascii_case(ht_name)
            }) {
                house_type_tariff_amount = Some(tariff.dues_amount);
                if resolved_dues.is_none() {
                    resolved_dues = Some(tariff.dues_amount);
                }
            }
        }

        // A custom tariff override is an explicit amount differing from the house-type
        // tariff (or specified when no house type tariff exists). If the request merely passed the
        // current house-type tariff amount, do not freeze it as a unit override so subsequent
        // house-type tariff updates apply live to the unit.
        let custom_tariff_override = request
            .monthly_dues
            .filter(|d| *d > rust_decimal::Decimal::ZERO)
            .filter(|d| house_type_tariff_amount != Some(*d));
        // F4: a fallback amount is never applied silently; the response says so.
        let mut warnings: Vec<String> = Vec::new();
        let monthly_dues = resolved_dues.unwrap_or_else(|| {
            warnings.push(WARNING_DUES_DEFAULTED.to_string());
            DEFAULT_MONTHLY_DUES
        });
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
        let mut block_numeric_id = 1i64;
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
                effective_house_type.as_deref(),
                custom_tariff_override,
                &viban,
                requested_land_share,
                is_tenant,
                is_resident_only,
                has_explicit_tenant,
                registration_today,
                make_token_material,
            )
            .await?;
            user_numeric_id = outcome.user_numeric_id;
            person_numeric_id = outcome.person_numeric_id;
            block_numeric_id = outcome.block_numeric_id;
            unit_numeric_id = outcome.unit_numeric_id;
            effective_land_share = outcome.effective_land_share;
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

        let user_id = if user_numeric_id > 0 {
            user_numeric_id.to_string()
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
        if !persisted {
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
        inner.users.push(resident_user.clone());

        let existing_unit_pos = inner.units.iter().position(|u| {
            (u.site_id == site_id || crate::auth::same_id(&u.site_id, site_id))
                && u.unit_number == request.unit_no
        });
        let unit_id = if let Some(pos) = existing_unit_pos {
            inner.units[pos].id.clone()
        } else if unit_numeric_id > 0 {
            unit_numeric_id.to_string()
        } else {
            format!("unit-{}", request.unit_no)
        };

        let block_id_str = if block_numeric_id > 0 {
            block_numeric_id.to_string()
        } else {
            format!("blok-{}", effective_clean_block)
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
            if legacy_id != unit_id {
                inner
                    .unit_members
                    .entry(legacy_id)
                    .or_default()
                    .push(member_dto.clone());
            }
            let unit_prefix_id = format!("unit-{}", request.unit_no);
            if unit_prefix_id != unit_id {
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
                block_id: block_id_str,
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
                virtual_iban: Some(viban),
                house_type: effective_house_type.clone(),
                monthly_tariff_override: custom_tariff_override,
                created_on,
            };

            // Insert or update in-memory unit
            if let Some(pos) = existing_unit_pos {
                inner.units[pos] = unit.clone();
            } else {
                inner.units.push(unit.clone());
            }

            // Add legacy alias for unit
            let legacy_unit_id = format!("d-{}", request.unit_no);
            if !inner.units.iter().any(|u| u.id == legacy_unit_id) {
                let mut leg = unit.clone();
                leg.id = legacy_unit_id.clone();
                inner.units.push(leg);
            }

            // Register unit payer names
            inner
                .unit_payer_names
                .entry(unit.id.clone())
                .or_default()
                .push(request.owner_full_name.clone());
            inner
                .unit_payer_names
                .entry(legacy_unit_id.clone())
                .or_default()
                .push(request.owner_full_name.clone());

            if let Some(ref t_name) = request.tenant_full_name {
                inner
                    .unit_payer_names
                    .entry(unit.id.clone())
                    .or_default()
                    .push(t_name.clone());
                inner
                    .unit_payer_names
                    .entry(legacy_unit_id)
                    .or_default()
                    .push(t_name.clone());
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
                    person_phone: Some(request.phone.clone()),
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
            let delivery = activations.deliver(
                &format!("user-{}", id),
                name,
                email,
                ActivationPurpose::Activate,
                issued,
            );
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
            house_type: effective_house_type,
            is_resident: request.is_resident,
            activation: owner_activation,
            tenant_activation,
            pending_email_changes: Vec::new(),
            warnings: {
                if requested_land_share.is_none() {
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
                if !t_name.trim().is_empty() {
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

        // S5: tell the new address how to confirm and the old one that a change was asked for.
        let activations = AccountActivationService::new(self.state.clone());
        let mut pending = Vec::new();
        for change in &email_changes {
            let reference = format!("user-{}", change.user_id);
            let delivery = activations.deliver(
                &reference,
                &change.name,
                &change.new_email,
                ActivationPurpose::EmailChange,
                &change.issued,
            );
            activations.notify_previous_email(&reference, &change.name, &change.old_email);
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
            .map_err(map_save_unit_member_error)?,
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

    /// T4/T5 move-out through the guarded transition service (STORY-08-07).
    pub async fn move_out_resident(
        &self,
        site_id: &str,
        unit_id: &str,
        req: crate::models::MoveOutResidentRequest,
    ) -> SiteAdminResult<crate::models::OccupancyHistoryItem> {
        if self.state.pool.is_none() {
            return self.move_out_in_memory(unit_id, req).await;
        }
        let request = crate::models::OccupancyTransitionRequest {
            person: None,
            command: crate::domain::unit_state::CommandKind::MoveOut,
            effective_date: parse_effective_date(req.end_date.as_deref())
                .map_err(|e| SiteAdminError::Invalid(e.to_string()))?,
            person_id: None,
            full_name: None,
            phone: None,
            email: None,
            owner_person_id: None,
            notes: req.notes,
        };
        crate::services::occupancy_service::OccupancyService::new(self.state.clone())
            .transition(site_id, unit_id, request)
            .await?
            .closed
            .ok_or_else(|| SiteAdminError::Internal("Move-out closed no occupancy".to_string()))
    }

    /// Demonstration storage (no PostgreSQL): only a tenant can move out.
    async fn move_out_in_memory(
        &self,
        unit_id: &str,
        req: crate::models::MoveOutResidentRequest,
    ) -> SiteAdminResult<crate::models::OccupancyHistoryItem> {
        let unit_numeric = crate::services::occupancy_service::parse_unit_id(unit_id)
            .ok_or_else(|| SiteAdminError::Invalid(format!("Invalid unit ID: {}", unit_id)))?;
        let mut inner = self.state.inner.write().await;
        let unit = inner
            .units
            .iter_mut()
            .find(|u| u.id == unit_id || crate::db::parse_id_to_i64(&u.id) == Some(unit_numeric))
            .ok_or_else(|| SiteAdminError::NotFound(UNIT_NOT_FOUND.to_string()))?;
        let state = crate::domain::unit_state::UnitState::new(
            if unit.owner_user_id.is_some() {
                crate::domain::unit_state::Ownership::Owned
            } else {
                crate::domain::unit_state::Ownership::Unowned
            },
            if unit.tenant_user_id.is_some() {
                crate::domain::unit_state::Occupancy::TenantOccupied
            } else {
                crate::domain::unit_state::Occupancy::Vacant
            },
        );
        crate::domain::unit_state::plan(state, crate::domain::unit_state::Command::MoveOut)
            .map_err(|e| SiteAdminError::Conflict(e.to_string()))?;
        let tenant = unit.tenant_user_id.take();
        for key in [
            unit_numeric.to_string(),
            format!("d-{}", unit_numeric),
            format!("unit-{}", unit_numeric),
            unit_id.to_string(),
        ] {
            inner.unit_members.remove(&key);
        }
        let person_name = tenant
            .as_deref()
            .and_then(|id| inner.users.iter().find(|u| u.id == id))
            .map_or_else(|| "Tenant".to_string(), |u| u.full_name.clone());
        let today = chrono::Utc::now().format("%Y-%m-%d").to_string();
        Ok(crate::models::OccupancyHistoryItem {
            id: 1,
            unit_id: unit_numeric,
            person_id: 1,
            person_name,
            person_phone: None,
            person_email: None,
            role: DebtorType::Tenant,
            start_date: today.clone(),
            end_date: Some(req.end_date.unwrap_or(today)),
            is_active: false,
            exit_balance: Decimal::ZERO,
            notes: req.notes,
            created_at: chrono::Utc::now(),
        })
    }

    /// T2 tenant move-in or T3 owner move-in (STORY-08-06): an owner move-in
    /// names an owner on record and never changes ownership.
    pub async fn move_in_resident(
        &self,
        site_id: &str,
        unit_id: &str,
        req: crate::models::MoveInResidentRequest,
    ) -> SiteAdminResult<crate::models::OccupancyHistoryItem> {
        let request = move_in_request(req).map_err(|e| SiteAdminError::Invalid(e.to_string()))?;
        crate::services::occupancy_service::OccupancyService::new(self.state.clone())
            .transition(site_id, unit_id, request)
            .await?
            .opened
            .ok_or_else(|| SiteAdminError::Internal("Move-in opened no occupancy".to_string()))
    }

    pub async fn get_unit_occupancy_history(
        &self,
        site_id: &str,
        unit_id: &str,
    ) -> SiteAdminResult<Vec<crate::models::OccupancyHistoryItem>> {
        let unit_numeric = crate::db::parse_id_to_i64(unit_id)
            .or_else(|| {
                if unit_id.starts_with("unit-") {
                    unit_id
                        .strip_prefix("unit-")
                        .and_then(|s| s.parse::<i64>().ok())
                } else if unit_id.starts_with("d-") {
                    unit_id
                        .strip_prefix("d-")
                        .and_then(|s| s.parse::<i64>().ok())
                } else {
                    None
                }
            })
            .ok_or_else(|| SiteAdminError::Invalid(format!("Invalid unit ID: {}", unit_id)))?;

        if let Some(ref pool) = self.state.pool {
            let site_num = crate::db::parse_id_to_i64(site_id).unwrap_or(0);
            if let Some(items) = crate::db::site_admin_repository::get_unit_occupancy_history_in_db(
                pool,
                site_num,
                unit_numeric,
            )
            .await
            {
                return Ok(items);
            }
        }

        let inner = self.state.inner.read().await;
        if let Some(items) = inner
            .unit_occupancies
            .get(unit_id)
            .or_else(|| inner.unit_occupancies.get(&unit_numeric.to_string()))
            .or_else(|| {
                inner
                    .unit_occupancies
                    .get(&format!("unit-{}", unit_numeric))
            })
            .or_else(|| inner.unit_occupancies.get(&format!("d-{}", unit_numeric)))
        {
            return Ok(items.clone());
        }
        Ok(Vec::new())
    }
}

/// Reads an optional `YYYY-MM-DD` effective date from a move request.
pub fn parse_effective_date(
    value: Option<&str>,
) -> Result<Option<chrono::NaiveDate>, crate::db::occupancy_repository::OccupancyError> {
    match value.map(str::trim).filter(|v| !v.is_empty()) {
        None => Ok(None),
        Some(text) => chrono::NaiveDate::parse_from_str(text, "%Y-%m-%d")
            .map(Some)
            .map_err(|_| {
                crate::db::occupancy_repository::OccupancyError::InvalidDate(text.to_string())
            }),
    }
}

/// The guarded command a move-in request stands for: the role picks T2 or T3.
pub fn move_in_request(
    req: crate::models::MoveInResidentRequest,
) -> Result<
    crate::models::OccupancyTransitionRequest,
    crate::db::occupancy_repository::OccupancyError,
> {
    let command = match req.role {
        DebtorType::Tenant => crate::domain::unit_state::CommandKind::TenantMoveIn,
        DebtorType::Owner => crate::domain::unit_state::CommandKind::OwnerMoveIn,
    };
    Ok(crate::models::OccupancyTransitionRequest {
        person: None,
        command,
        effective_date: parse_effective_date(req.start_date.as_deref())?,
        person_id: req.person_id,
        full_name: req.full_name,
        phone: req.phone,
        email: req.email,
        owner_person_id: None,
        notes: req.notes,
    })
}

/// Copies the contact data of `owner` and `tenant` references into the legacy
/// request fields, so validation and the in-memory projection see one shape. The
/// references themselves are resolved later, inside the registration transaction.
async fn prefill_person_refs(
    state: &crate::state::AppState,
    site_id: &str,
    request: &mut RegisterHomeOwnerRequest,
) -> Result<(), crate::services::person_service::PersonApiError> {
    use crate::models::PersonRef;
    use crate::services::person_service::PersonApiError;
    if request.owner.is_none() && request.tenant.is_none() && request.members.is_empty() {
        return Ok(());
    }
    if state.pool.is_none() {
        return Err(PersonApiError::Unavailable);
    }
    let site = crate::db::parse_id_to_i64(site_id)
        .ok_or_else(|| PersonApiError::Validation("Site ID is not valid".into()))?;
    let people = crate::services::person_service::PersonService::new(state);
    let contact = |reference: PersonRef| {
        let people = &people;
        async move {
            match reference {
                PersonRef::Existing { person_id } => people
                    .card(site, person_id)
                    .await
                    .map(|c| (c.card.full_name, c.card.email, c.card.phone)),
                PersonRef::New { card, .. } => Ok((card.full_name, card.email, card.phone)),
            }
        }
    };
    if let Some(owner) = request.owner.clone() {
        let (name, email, phone) = contact(owner).await?;
        request.owner_full_name = name;
        request.email = email.unwrap_or_default();
        request.phone = phone.unwrap_or_default();
    }
    if let Some(tenant) = request.tenant.clone() {
        let (name, email, phone) = contact(tenant).await?;
        request.tenant_full_name = Some(name);
        request.tenant_email = email;
        request.tenant_phone = phone;
    }
    Ok(())
}

fn map_save_unit_member_error(error: crate::db::SaveUnitMemberError) -> SiteAdminError {
    match error {
        crate::db::SaveUnitMemberError::UnitNotFound(_) => {
            SiteAdminError::NotFound(UNIT_NOT_FOUND.to_string())
        }
        crate::db::SaveUnitMemberError::NoCurrentOccupant => {
            // A vacant unit has no household to join (EPIC-08 invariant 6).
            SiteAdminError::Invalid(NO_HOUSEHOLD_TO_JOIN.to_string())
        }
        crate::db::SaveUnitMemberError::Repo(crate::db::RepositoryError::InvalidInput(message)) => {
            SiteAdminError::Invalid(message)
        }
        crate::db::SaveUnitMemberError::PersonResolve(
            crate::db::person_repository::ResolvePersonError::IdentityTaken(_),
        ) => SiteAdminError::Conflict("This person is already recorded in the site.".to_string()),
        crate::db::SaveUnitMemberError::PersonResolve(
            crate::db::person_repository::ResolvePersonError::PossibleDuplicate(_),
        ) => SiteAdminError::Conflict("A similar person already exists in the site.".to_string()),
        crate::db::SaveUnitMemberError::Repo(_)
        | crate::db::SaveUnitMemberError::Person(_)
        | crate::db::SaveUnitMemberError::PersonResolve(
            crate::db::person_repository::ResolvePersonError::Database(_),
        ) => SiteAdminError::Unavailable("Household storage unavailable".to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unit_member_person_resolution_conflicts_are_not_storage_errors() {
        use crate::db::person_repository::ResolvePersonError;

        let identity_taken = map_save_unit_member_error(
            crate::db::SaveUnitMemberError::PersonResolve(ResolvePersonError::IdentityTaken(42)),
        );
        assert_eq!(
            identity_taken,
            SiteAdminError::Conflict("This person is already recorded in the site.".to_string())
        );

        let possible_duplicate =
            map_save_unit_member_error(crate::db::SaveUnitMemberError::PersonResolve(
                ResolvePersonError::PossibleDuplicate(Vec::new()),
            ));
        assert_eq!(
            possible_duplicate,
            SiteAdminError::Conflict("A similar person already exists in the site.".to_string())
        );

        let storage_failure = map_save_unit_member_error(crate::db::SaveUnitMemberError::Repo(
            crate::db::RepositoryError::RlsConfig("test".to_string()),
        ));
        assert_eq!(
            storage_failure,
            SiteAdminError::Unavailable("Household storage unavailable".to_string())
        );
    }

    #[tokio::test]
    async fn when_registering_home_owner_then_does_not_create_due_liability() {
        let state = AppState::new_with_test_fixtures();
        let service = SiteAdminService::new(state.clone());

        let req = RegisterHomeOwnerRequest {
            block: "A".to_string(),
            unit_no: 99,
            floor: 1,
            owner: None,
            tenant: None,
            members: Vec::new(),
            owner_full_name: "Yeni Malik".to_string(),
            email: "yeni.malik.286@sitepulse.test".to_string(),
            phone: "+90 555 123 4567".to_string(),
            tenant_full_name: None,
            tenant_email: None,
            tenant_phone: None,
            land_share: Some("24/24".to_string()),
            monthly_dues: Some(Decimal::new(1500, 0)),
            house_type: Some("2+1".to_string()),
            is_resident: true,
            role: Some("OWNER".to_string()),
        };

        let response = service
            .register_home_owner("site-1", req)
            .await
            .expect("registration should succeed");

        let inner = state.inner.read().await;
        let created_dues: Vec<_> = inner
            .dues
            .iter()
            .filter(|d| d.unit_id == response.unit_id)
            .collect();

        assert!(
            created_dues.is_empty(),
            "registering an owner must not generate dues liabilities (issue #286)"
        );

        let unit = inner
            .units
            .iter()
            .find(|u| u.id == response.unit_id)
            .expect("unit must exist");
        assert_eq!(
            unit.monthly_tariff_override,
            Some(Decimal::new(1500, 0)),
            "per-unit custom tariff override must be persisted on unit (issue #297)"
        );
        assert_eq!(
            response.monthly_dues,
            Decimal::new(1500, 0),
            "registration response must return the custom tariff override (issue #297)"
        );
        assert_eq!(
            crate::scheduler::tariff_for(&inner, unit),
            Some(Decimal::new(1500, 0)),
            "scheduler::tariff_for must prefer custom override over house type tariff (issue #297)"
        );
    }

    #[tokio::test]
    async fn when_updating_unit_monthly_dues_then_tariff_override_is_updated() {
        let state = AppState::new_with_test_fixtures();
        let service = SiteAdminService::new(state.clone());

        let req = crate::models::UpdateHomeOwnerRequest {
            owner_full_name: None,
            email: None,
            phone: None,
            tenant_full_name: None,
            tenant_email: None,
            tenant_phone: None,
            remove_tenant: None,
            house_type: None,
            monthly_dues: Some(Decimal::new(2500, 0)),
            land_share: None,
            is_resident: None,
        };

        service
            .update_home_owner("site-1", "d-14", req, false)
            .await
            .expect("update should succeed");

        let inner = state.inner.read().await;
        let unit = inner
            .units
            .iter()
            .find(|u| u.id == "d-14")
            .expect("unit d-14 must exist");
        assert_eq!(
            unit.monthly_tariff_override,
            Some(Decimal::new(2500, 0)),
            "unit update must store monthly_tariff_override (issue #297)"
        );
        assert_eq!(
            crate::scheduler::tariff_for(&inner, unit),
            Some(Decimal::new(2500, 0)),
            "tariff_for must reflect the updated override"
        );
    }

    #[tokio::test]
    async fn when_registering_with_default_house_type_tariff_then_no_override_is_pinned() {
        let state = AppState::new_with_test_fixtures();
        let service = SiteAdminService::new(state.clone());

        // In test fixtures, 2+1 house type has 1400.00 tariff
        let req = RegisterHomeOwnerRequest {
            block: "A".to_string(),
            unit_no: 89,
            floor: 1,
            owner: None,
            tenant: None,
            members: Vec::new(),
            owner_full_name: "Inherited Tariff Malik".to_string(),
            email: "inherited.tariff@sitepulse.test".to_string(),
            phone: "+90 555 987 6543".to_string(),
            tenant_full_name: None,
            tenant_email: None,
            tenant_phone: None,
            land_share: Some("24/24".to_string()),
            monthly_dues: Some(Decimal::new(1400, 0)), // Matches house type tariff
            house_type: Some("2+1".to_string()),
            is_resident: true,
            role: Some("OWNER".to_string()),
        };

        let response = service
            .register_home_owner("site-1", req)
            .await
            .expect("registration should succeed");

        {
            let inner = state.inner.read().await;
            let unit = inner
                .units
                .iter()
                .find(|u| u.id == response.unit_id)
                .expect("unit must exist");
            assert_eq!(
                unit.monthly_tariff_override, None,
                "an ordinary registration inheriting house-type tariff must not pin an override"
            );
            assert_eq!(
                crate::scheduler::tariff_for(&inner, unit),
                Some(Decimal::new(1400, 0)),
                "tariff_for resolves from house-type tariff"
            );
        }

        // Now simulate manager updating the house-type tariff to 1800.00
        {
            let mut inner = state.inner.write().await;
            if let Some(ht) = inner
                .house_types
                .iter_mut()
                .find(|ht| ht.site_id == "site-1" && ht.type_name == "2+1")
            {
                ht.dues_amount = Decimal::new(1800, 0);
            }
        }

        // Verify the unit's effective tariff live-updates to 1800.00
        {
            let inner = state.inner.read().await;
            let unit = inner
                .units
                .iter()
                .find(|u| u.id == response.unit_id)
                .expect("unit must exist");
            assert_eq!(
                crate::scheduler::tariff_for(&inner, unit),
                Some(Decimal::new(1800, 0)),
                "unit without override must follow subsequent house-type tariff increase"
            );
        }
    }
}
