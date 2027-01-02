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

/// Response warning: no house-type tariff or unit-specific amount is configured.
pub const WARNING_DUES_TARIFF_MISSING: &str = "DUES_TARIFF_MISSING";
/// Response warning: no land share was given; the site's most common share was used.
pub const WARNING_LAND_SHARE_DEFAULTED: &str = "LAND_SHARE_DEFAULTED";
static EMAIL_PATTERN: LazyLock<Result<Regex, regex::Error>> =
    LazyLock::new(|| Regex::new(r"^[A-Za-z0-9._%+-]+@(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,}$"));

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

pub use crate::domain::text::{block_code, land_share_label};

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

/// The sum of the land shares of a site's cached units.
pub(crate) fn site_land_share_total(
    units: &[crate::models::IndependentUnit],
    site_id: &str,
) -> i64 {
    let mut seen = std::collections::HashSet::new();
    units
        .iter()
        .filter(|u| crate::auth::same_id(&u.site_id, site_id))
        // The in-memory store keeps a legacy alias beside a flat; count each once.
        .filter(|u| seen.insert((u.block_id.as_str(), u.unit_number)))
        .map(|u| i64::from(u.land_share.max(0)))
        .sum()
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
    let local = email.split('@').next().unwrap_or_default();
    if !pattern.is_match(email)
        || local.starts_with('.')
        || local.ends_with('.')
        || local.contains("..")
    {
        return Err(SiteAdminError::Invalid(
            "Geçerli bir e-posta adresi giriniz (örn: sakin@sitepulse.io).".to_string(),
        ));
    }
    Ok(())
}

pub fn validate_phone(phone: &str) -> SiteAdminResult<()> {
    crate::domain::validate_tr_phone(phone).map_err(SiteAdminError::Invalid)
}

impl SiteAdminService {
    pub fn new(state: AppState) -> Self {
        Self { state }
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

/// The account already held under `email`, for a later flat of the same imported owner.
fn login_id_of(inner: &crate::state::AppStateInner, email: &str) -> Option<String> {
    inner
        .users
        .iter()
        .find(|u| crate::domain::email::same_email(&u.email, email))
        .map(|u| u.id.clone())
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

impl From<crate::db::SaveUnitMemberError> for SiteAdminError {
    fn from(error: crate::db::SaveUnitMemberError) -> Self {
        match error {
            crate::db::SaveUnitMemberError::UnitNotFound(_) => {
                Self::NotFound(UNIT_NOT_FOUND.to_string())
            }
            crate::db::SaveUnitMemberError::NoCurrentOccupant => {
                // A vacant unit has no household to join (EPIC-08 invariant 6).
                Self::Invalid(NO_HOUSEHOLD_TO_JOIN.to_string())
            }
            crate::db::SaveUnitMemberError::Repo(crate::db::RepositoryError::InvalidInput(
                message,
            )) => Self::Invalid(message),
            crate::db::SaveUnitMemberError::PersonResolve(
                crate::db::person_repository::ResolvePersonError::IdentityTaken(_),
            ) => Self::Conflict("This person is already recorded in the site.".to_string()),
            crate::db::SaveUnitMemberError::PersonResolve(
                crate::db::person_repository::ResolvePersonError::PossibleDuplicate(_),
            ) => Self::Conflict("A similar person already exists in the site.".to_string()),
            crate::db::SaveUnitMemberError::Repo(_)
            | crate::db::SaveUnitMemberError::Person(_)
            | crate::db::SaveUnitMemberError::PersonResolve(
                crate::db::person_repository::ResolvePersonError::Database(_),
            ) => Self::Unavailable("Household storage unavailable".to_string()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // covers: SC-01-01-91, SC-03-03-09
    #[test]
    fn a_double_dot_in_the_domain_is_refused() {
        assert!(validate_email("a..b@ornek.com").is_err());
        assert!(validate_email(".ab@ornek.com").is_err());
        assert!(validate_email("ab.@ornek.com").is_err());
        assert!(validate_email("ad@ornek..com").is_err());
        assert!(validate_email("ad@alt.ornek.com").is_ok());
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

mod memory_flats;
mod new_flat_type;
mod occupancy_admin;
mod resident_directory;
mod resident_registration;
mod unit_admin;
mod unit_mirror;
