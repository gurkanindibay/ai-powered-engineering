//! Unified person API: scoped search, role-free creation, card reads and
//! version-checked edits. Every query is limited to the caller's site.

pub use crate::db::person_repository::resolve_person_ref;
use crate::db::person_repository::{self, ResolvePersonError};
use crate::db::Storage;
pub use crate::domain::PersonApiError;
use crate::domain::{clean_email, clean_name, clean_phone};
use crate::models::{
    CreatePersonRequest, NewPerson, PersonCard, PersonCardResponse, PersonEligibility,
    PersonMutationResponse, PersonRef, PersonSearchContext, PersonSearchQuery,
    PersonSearchResponse, UpdatePersonRequest,
};
use crate::services::account_activation_service::{
    self as activation, AccountActivationService, ActivationDelivery, ActivationPurpose,
};
use crate::state::AppState;

const DEFAULT_LIMIT: i64 = 20;
const MAX_LIMIT: i64 = 50;
/// `persons.person_type` for cards that hold no role yet: none (V35).
const ROLE_FREE_PERSON_TYPE: Option<&str> = None;

fn storage(e: impl std::fmt::Display) -> PersonApiError {
    PersonApiError::Storage(e.to_string())
}

/// Whether `relations` (the person's active relations to the unit) permit `context`.
pub(crate) fn eligibility_for(
    context: PersonSearchContext,
    relations: &[String],
) -> PersonEligibility {
    let has = |name: &str| relations.iter().any(|r| r == name);
    let code = match context {
        PersonSearchContext::Owner if has("OWNER") => Some("ALREADY_OWNER_OF_UNIT"),
        PersonSearchContext::Tenant if has("OWNER") => Some("OWNER_CANNOT_BE_TENANT"),
        PersonSearchContext::Tenant if has("TENANT") => Some("ALREADY_TENANT_OF_UNIT"),
        PersonSearchContext::Household if has("HOUSEHOLD_MEMBER") => Some("ALREADY_MEMBER_OF_UNIT"),
        PersonSearchContext::PrimaryContact if relations.is_empty() => Some("NOT_ON_UNIT"),
        _ => None,
    };
    PersonEligibility {
        allowed: code.is_none(),
        code: code.map(str::to_string),
    }
}

pub struct PersonService {
    state: AppState,
    store: Storage,
}

impl PersonService {
    pub fn new(state: &AppState) -> Self {
        Self {
            state: state.clone(),
            store: Storage::from_pool(state.db_pool()),
        }
    }

    fn pool(&self) -> Result<&deadpool_postgres::Pool, PersonApiError> {
        match &self.store {
            Storage::Postgres(pool) => Ok(pool),
            Storage::Memory => Err(PersonApiError::Unavailable),
        }
    }

    /// Type-ahead search with optional role eligibility for a unit.
    ///
    /// # Errors
    /// An invalid unit reference or a storage failure.
    pub async fn search(
        &self,
        site: i64,
        query: &PersonSearchQuery,
    ) -> Result<PersonSearchResponse, PersonApiError> {
        let limit = query.limit.unwrap_or(DEFAULT_LIMIT).clamp(1, MAX_LIMIT);
        let page = query.page.unwrap_or(1).max(1);
        let offset = page.saturating_sub(1).saturating_mul(limit);
        let term = query.q.as_deref().unwrap_or_default().trim().to_lowercase();
        let digits: String = term.chars().filter(char::is_ascii_digit).collect();
        let pool = self.pool()?;
        crate::db::person_directory_repository::search_person_cards(
            pool,
            site,
            query,
            &term,
            &digits,
            limit,
            offset,
            eligibility_for,
        )
        .await
    }

    /// Creates a role-free card after validation and the shared duplicate rules.
    ///
    /// # Errors
    /// Invalid fields, a taken identity, an unconfirmed duplicate or a storage failure.
    pub async fn create(
        &self,
        site: i64,
        request: &CreatePersonRequest,
    ) -> Result<PersonMutationResponse, PersonApiError> {
        let card: &NewPerson = &request.card;
        let name = clean_name(&card.full_name)?;
        let phone = clean_phone(card.phone.as_deref())?;
        let email = clean_email(card.email.as_deref())?;
        let mut client = self.pool()?.get().await.map_err(storage)?;
        let tx = client.transaction().await.map_err(storage)?;
        crate::db::tx_bind_tenant(&tx, site)
            .await
            .map_err(storage)?;
        let id = person_repository::resolve_new_site_person(
            &tx,
            &name,
            phone.as_deref(),
            email.as_deref(),
            ROLE_FREE_PERSON_TYPE,
            site,
            request.confirm_distinct,
        )
        .await
        .map_err(|e| match e {
            ResolvePersonError::IdentityTaken(id) => PersonApiError::IdentityTaken(id),
            ResolvePersonError::PossibleDuplicate(found) => {
                PersonApiError::PossibleDuplicate(found)
            }
            ResolvePersonError::Database(e) => storage(e),
        })?;
        tx.commit().await.map_err(storage)?;
        Ok(PersonMutationResponse {
            card: self.load_card(site, id).await?,
        })
    }

    async fn load_card(&self, site: i64, person_id: i64) -> Result<PersonCard, PersonApiError> {
        let pool = self.pool()?;
        crate::db::person_directory_repository::fetch_person_card(pool, site, person_id).await
    }

    /// One card with its unit history.
    ///
    /// # Errors
    /// [`PersonApiError::NotFound`] for a card of another site, archived or merged.
    pub async fn card(
        &self,
        site: i64,
        person_id: i64,
    ) -> Result<PersonCardResponse, PersonApiError> {
        let pool = self.pool()?;
        let card = self.load_card(site, person_id).await?;
        let units = crate::db::person_directory_repository::fetch_person_unit_relations(
            pool, site, person_id,
        )
        .await?;
        Ok(PersonCardResponse { card, units })
    }

    /// Checks a reference without keeping anything: an existing card must be usable,
    /// a new card must pass validation and the duplicate rules. Lets a caller return
    /// the coded error before a long operation resolves the reference for real.
    ///
    /// # Errors
    /// The same errors as [`resolve_person_ref`].
    pub async fn preflight(&self, site: i64, person: &PersonRef) -> Result<(), PersonApiError> {
        let mut client = self.pool()?.get().await.map_err(storage)?;
        let tx = client.transaction().await.map_err(storage)?;
        crate::db::tx_bind_tenant(&tx, site)
            .await
            .map_err(storage)?;
        resolve_person_ref(&tx, site, person).await?;
        // Dropping the transaction rolls the probe back.
        Ok(())
    }

    /// Opens a login for the person (or re-sends the activation link while it is
    /// still pending). Needs an email; no password is ever issued.
    ///
    /// # Errors
    /// A missing card or email, an email used by another login, or a storage failure.
    pub async fn open_login(
        &self,
        site: i64,
        person_id: i64,
    ) -> Result<ActivationDelivery, PersonApiError> {
        let pool = self.pool()?;
        let (issued, digest) = activation::prepare_issued_token();
        let (user_id, name, email) = crate::db::person_directory_repository::open_person_login_tx(
            pool,
            site,
            person_id,
            &digest,
            issued.expires_at,
        )
        .await?;
        Ok(AccountActivationService::new(self.state.clone())
            .deliver(
                &format!("user-{user_id}"),
                &name,
                &email,
                ActivationPurpose::Activate,
                &issued,
            )
            .await)
    }

    /// Deactivates the person's resident login and revokes its sessions and links.
    ///
    /// # Errors
    /// A missing card, no removable login, or a storage failure.
    pub async fn remove_login(&self, site: i64, person_id: i64) -> Result<(), PersonApiError> {
        self.load_card(site, person_id).await?;
        let pool = self.pool()?;
        crate::db::person_directory_repository::remove_person_login_tx(pool, site, person_id).await
    }

    /// Edits name, phone and email under optimistic version checking.
    ///
    /// # Errors
    /// Invalid fields, a missing card, a stale version, or a taken email.
    pub async fn update(
        &self,
        site: i64,
        person_id: i64,
        request: &UpdatePersonRequest,
    ) -> Result<PersonMutationResponse, PersonApiError> {
        let name = request.full_name.as_deref().map(clean_name).transpose()?;
        let phone = clean_phone(request.phone.as_deref())?;
        let email = clean_email(request.email.as_deref())?;
        let version = i32::try_from(request.version)
            .map_err(|_| PersonApiError::Validation("Version is not valid.".into()))?;
        self.load_card(site, person_id).await?;
        let mut client = self.pool()?.get().await.map_err(storage)?;
        let tx = client.transaction().await.map_err(storage)?;
        crate::db::tx_bind_tenant(&tx, site)
            .await
            .map_err(storage)?;
        crate::db::person_directory_repository::update_person_in_db(
            &tx,
            site,
            person_id,
            name.as_deref(),
            phone.as_deref(),
            email.as_deref(),
            version,
        )
        .await?;
        tx.commit().await.map_err(storage)?;
        Ok(PersonMutationResponse {
            card: self.load_card(site, person_id).await?,
        })
    }

    pub async fn add_unit_member_ref(
        &self,
        site_id: &str,
        unit_id: &str,
        person: &PersonRef,
        relationship_code: &str,
    ) -> Result<crate::models::UnitMemberDto, AddUnitMemberError> {
        let pool = self
            .state
            .pool
            .as_ref()
            .ok_or(AddUnitMemberError::DatabaseRequired)?;
        let saved =
            crate::db::save_unit_member_ref(pool, site_id, unit_id, person, relationship_code)
                .await
                .map_err(map_save_unit_member_error)?;
        Ok(crate::models::UnitMemberDto {
            resident_id: saved.member_id.to_string(),
            full_name: saved.full_name,
            relationship: relationship_code.to_string(),
            phone: saved.phone,
            email: saved.email,
            is_owner: false,
            occupancy_id: None,
            person_id: Some(saved.person_id),
            resident_user_id: None,
        })
    }
}

fn map_save_unit_member_error(error: crate::db::SaveUnitMemberError) -> AddUnitMemberError {
    match error {
        crate::db::SaveUnitMemberError::Person(person_error) => {
            AddUnitMemberError::Person(person_error)
        }
        crate::db::SaveUnitMemberError::PersonResolve(person_error) => {
            AddUnitMemberError::Storage(person_error.to_string())
        }
        crate::db::SaveUnitMemberError::NoCurrentOccupant => AddUnitMemberError::NoCurrentOccupant,
        crate::db::SaveUnitMemberError::Repo(repo_error) => {
            AddUnitMemberError::Storage(crate::db::describe_db_error(&repo_error))
        }
        crate::db::SaveUnitMemberError::UnitNotFound(unit_id) => {
            AddUnitMemberError::UnitNotFound(unit_id)
        }
    }
}

#[derive(Debug, thiserror::Error)]
pub enum AddUnitMemberError {
    #[error("Person records need the database")]
    DatabaseRequired,
    #[error("Unit {0} not found")]
    UnitNotFound(String),
    #[error("The unit has no current household to join")]
    NoCurrentOccupant,
    #[error(transparent)]
    Person(#[from] PersonApiError),
    #[error("Household storage failure: {0}")]
    Storage(String),
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rel(items: &[&str]) -> Vec<String> {
        items.iter().map(|s| (*s).to_string()).collect()
    }

    #[test]
    fn owner_cannot_be_tenant_of_the_same_unit() {
        let e = eligibility_for(PersonSearchContext::Tenant, &rel(&["OWNER"]));
        assert!(!e.allowed);
        assert_eq!(e.code.as_deref(), Some("OWNER_CANNOT_BE_TENANT"));
    }

    #[test]
    fn primary_contact_must_be_on_the_unit() {
        assert!(!eligibility_for(PersonSearchContext::PrimaryContact, &[]).allowed);
        assert!(
            eligibility_for(
                PersonSearchContext::PrimaryContact,
                &rel(&["HOUSEHOLD_MEMBER"])
            )
            .allowed
        );
    }

    #[test]
    fn unrelated_person_may_be_added_as_member() {
        assert!(eligibility_for(PersonSearchContext::Household, &[]).allowed);
    }

    #[test]
    fn names_are_collapsed_and_validated() {
        assert_eq!(clean_name("  Ayşe   Demir ").unwrap(), "Ayşe Demir");
        assert!(clean_name("   ").is_err());
        assert!(clean_phone(Some("123")).is_err());
        assert_eq!(clean_phone(Some(" ")).unwrap(), None);
        assert!(clean_email(Some("nope")).is_err());
    }

    #[test]
    fn save_unit_member_error_maps_typed_variants() {
        assert!(matches!(
            map_save_unit_member_error(crate::db::SaveUnitMemberError::NoCurrentOccupant),
            AddUnitMemberError::NoCurrentOccupant
        ));
        assert!(matches!(
            map_save_unit_member_error(crate::db::SaveUnitMemberError::Person(
                PersonApiError::NotFound
            )),
            AddUnitMemberError::Person(PersonApiError::NotFound)
        ));
        assert!(matches!(
            map_save_unit_member_error(crate::db::SaveUnitMemberError::UnitNotFound(
                "42".to_string()
            )),
            AddUnitMemberError::UnitNotFound(ref id) if id == "42"
        ));
        assert!(matches!(
            map_save_unit_member_error(crate::db::SaveUnitMemberError::Repo(
                crate::db::RepositoryError::InvalidInput("bad id".to_string())
            )),
            AddUnitMemberError::Storage(ref msg) if msg == "bad id"
        ));
    }
}
