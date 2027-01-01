//! Request and response contracts for the unified person API.

use chrono::NaiveDate;
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;

/// A reference to an existing person card or a draft card to create atomically.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum PersonRef {
    /// Link an existing person card.
    Existing { person_id: i64 },
    /// Create a new card and use it for the requested action.
    New {
        card: NewPerson,
        #[serde(default)]
        confirm_distinct: bool,
    },
}

/// Person fields accepted when creating a role-free card.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct NewPerson {
    /// The person's display name.
    pub full_name: String,
    /// Contact phone number, if known.
    #[serde(default)]
    pub phone: Option<String>,
    /// Contact email, if known.
    #[serde(default)]
    pub email: Option<String>,
    /// National identity number, if known.
    #[serde(default)]
    pub national_id: Option<String>,
}

/// Roles currently associated with a person card.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum PersonRole {
    Owner,
    OccupantOwner,
    Tenant,
    Member,
    PrimaryContact,
}

/// Login state visible to a site manager.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum PersonLoginState {
    None,
    Pending,
    Active,
}

/// A concise person card for directory and picker results.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct PersonCard {
    pub person_id: i64,
    pub full_name: String,
    pub email: Option<String>,
    pub phone: Option<String>,
    pub masked_national_id: Option<String>,
    pub roles: Vec<PersonRole>,
    pub unit_labels: Vec<String>,
    pub login: PersonLoginState,
    pub version: i64,
    pub allowed_actions: Vec<String>,
}

impl PersonCard {
    /// Remove management actions when the caller has read-only access.
    pub fn restrict_actions(&mut self, permissions: &[crate::models::Permission]) {
        if !permissions.contains(&crate::models::Permission::PersonManage) {
            self.allowed_actions.clear();
        }
    }
}

/// Whether a person can be used for a requested role in a unit.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct PersonEligibility {
    pub allowed: bool,
    /// Stable reason code when the person is not eligible.
    pub code: Option<String>,
}

/// A card result plus its role eligibility for the supplied search context.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct PersonSearchItem {
    pub card: PersonCard,
    pub eligibility: Option<PersonEligibility>,
}

/// Supported contexts for picker eligibility checks.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
#[serde(rename_all = "snake_case")]
pub enum PersonSearchContext {
    Owner,
    Tenant,
    Household,
    PrimaryContact,
    Registration,
}

/// Query parameters for a scoped person picker search.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct PersonSearchQuery {
    pub q: Option<String>,
    pub context: Option<PersonSearchContext>,
    pub unit_id: Option<String>,
    pub limit: Option<i64>,
    pub page: Option<i64>,
}

/// Paged scoped person search results.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct PersonSearchResponse {
    pub items: Vec<PersonSearchItem>,
    pub total: i64,
    pub page: i64,
    pub page_size: i64,
}

/// Create a role-free person card.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct CreatePersonRequest {
    pub card: NewPerson,
    #[serde(default)]
    pub confirm_distinct: bool,
}

/// Update contact details using optimistic version checking.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct UpdatePersonRequest {
    pub full_name: Option<String>,
    pub phone: Option<String>,
    pub email: Option<String>,
    pub version: i64,
}

/// One historical or active role held by the person in a unit.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct PersonUnitRelation {
    pub unit_id: String,
    pub unit_label: String,
    pub relation: PersonRole,
    pub start_date: Option<NaiveDate>,
    pub end_date: Option<NaiveDate>,
    pub active: bool,
}

/// Full person card response, including the person's unit history.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct PersonCardResponse {
    pub card: PersonCard,
    pub units: Vec<PersonUnitRelation>,
}

/// Result returned after creating or editing a person card.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct PersonMutationResponse {
    pub card: PersonCard,
}

/// Login state of a person, as a manager may see it.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum LoginState {
    /// No login account (a household member, for example).
    None,
    /// An account waiting for the person to use their activation link.
    Pending,
    /// The person has set a password or linked Google.
    Active,
}

#[derive(Debug, Clone, Default, Deserialize)]
pub struct DirectoryQuery {
    /// Matches name, email or phone (case-insensitive substring).
    #[serde(default)]
    pub q: Option<String>,
    /// `HOME_OWNER` or `HOME_RESIDENT`.
    #[serde(default)]
    pub role: Option<String>,
    /// `NONE`, `PENDING` or `ACTIVE`.
    #[serde(default)]
    pub login: Option<String>,
    #[serde(default)]
    pub page: Option<i64>,
    #[serde(default)]
    pub page_size: Option<i64>,
    #[serde(default)]
    pub site_id: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct PersonSummary {
    pub person_id: i64,
    pub full_name: String,
    pub email: String,
    pub phone: String,
    /// Derived from what the person holds now (V23).
    pub role: String,
    pub owned_units: i64,
    pub occupied_units: i64,
    pub login: LoginState,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct DirectoryPage {
    pub items: Vec<PersonSummary>,
    pub total: i64,
    pub page: i64,
    pub page_size: i64,
}

/// One period of a person's relation to a unit.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct PersonUnit {
    pub unit_id: String,
    pub block: String,
    pub unit_no: i32,
    /// `OWNER`, `OCCUPANT_OWNER`, `TENANT` or `MEMBER`.
    pub relation: String,
    pub start_date: Option<NaiveDate>,
    pub end_date: Option<NaiveDate>,
    pub active: bool,
}

/// How the site reaches a person (F7).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ContactPreferences {
    pub preferred_channel: String,
    pub preferred_language: String,
    #[serde(default)]
    pub emergency_contact_name: Option<String>,
    #[serde(default)]
    pub emergency_contact_phone: Option<String>,
}

impl Default for ContactPreferences {
    fn default() -> Self {
        Self {
            preferred_channel: "EMAIL".into(),
            preferred_language: "tr".into(),
            emergency_contact_name: None,
            emergency_contact_phone: None,
        }
    }
}

/// A channel consent as the person set it; a channel without a record is granted.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ChannelConsent {
    pub channel: String,
    pub granted: bool,
}

/// The record shown on the person profile.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, Default)]
pub struct PersonRecord {
    /// Last four digits only; the full number is never stored (V15).
    pub national_id_masked: Option<String>,
    pub preferences: ContactPreferences,
    /// Empty when the person has no login account, so cannot have chosen any.
    pub consents: Vec<ChannelConsent>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct PersonProfile {
    pub person: PersonSummary,
    /// Newest first; active relations before ended ones.
    pub units: Vec<PersonUnit>,
    /// National ID (masked), contact preferences and channel consents (F7/F10).
    pub record: PersonRecord,
}

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum PersonDirectoryError {
    #[error("Person not found")]
    NotFound,
    #[error("Invalid directory filter: {0}")]
    InvalidFilter(String),
    #[error("Person directory storage error: {0}")]
    Storage(String),
}

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum PersonRecordError {
    #[error("Person not found")]
    NotFound,
    #[error("Invalid national ID")]
    InvalidNationalId,
    #[error("This national ID is already recorded for another person of this site")]
    NationalIdInUse,
    #[error("Invalid contact preference: {0}")]
    InvalidPreference(&'static str),
    #[error("Person records need the database")]
    Unavailable,
    #[error("Person record storage error: {0}")]
    Storage(String),
}

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum PersonMergeError {
    #[error("Person not found")]
    NotFound,
    #[error("A person cannot be merged into itself")]
    SamePerson,
    #[error("Archived or already merged cards cannot be merged")]
    NotMergeable,
    #[error("The target card changed since it was loaded")]
    VersionMismatch,
    #[error("Both cards hold conflicting roles on unit {unit_id}")]
    RoleConflict { unit_id: i64 },
    #[error("Merging a person needs a recent step-up verification")]
    StepUpRequired,
    #[error("Person merge needs the database")]
    Unavailable,
    #[error("Person merge storage error: {0}")]
    Storage(String),
}

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct MergeOutcome {
    pub source_person_id: String,
    pub target_person_id: String,
    pub target_version: i32,
}
