use super::*;

/// What a site manager may know about an activation: whether it was sent, never the link.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ActivationDelivery {
    /// `SENT`, `DELIVERY_FAILED` or `NO_EMAIL`.
    pub status: String,
    pub expires_at: Option<DateTime<Utc>>,
}

impl ActivationDelivery {
    pub fn no_email() -> Self {
        Self {
            status: "NO_EMAIL".to_string(),
            expires_at: None,
        }
    }
}

/// Why a unit ownership/occupancy transition could not be applied.
#[derive(Debug, thiserror::Error)]
pub enum OccupancyError {
    #[error(transparent)]
    Rule(#[from] crate::domain::unit_state::TransitionError),
    #[error("Unit not found")]
    UnitNotFound,
    #[error("Person not found")]
    PersonNotFound,
    #[error("The incoming tenant must be named")]
    TenantRequired,
    #[error("This person is an owner of the unit; use owner move-in instead of tenant move-in")]
    TenantIsOwner,
    #[error("This person is already the unit's tenant")]
    SameTenant,
    #[error("Only an owner on record can move in as owner; a new owner is recorded by a title deed transfer")]
    NotAnOwner,
    #[error("The buyer is already an owner of the unit")]
    BuyerIsOwner,
    #[error("The unit has several owners; choose which owner moves in")]
    OwnerChoiceRequired,
    #[error("{0} is not an occupancy command; use owner registration or title transfer")]
    UnsupportedCommand(&'static str),
    #[error("{0}")]
    InvalidEmail(String),
    #[error("Invalid date {0}; expected YYYY-MM-DD")]
    InvalidDate(String),
    #[error(
        "The unit already has an owner on record; a new owner is recorded by a title deed transfer"
    )]
    UnitHasOwner,
    #[error(transparent)]
    Person(#[from] crate::domain::PersonApiError),
    #[error("Database error: {0}")]
    Storage(String),
}

impl From<tokio_postgres::Error> for OccupancyError {
    fn from(error: tokio_postgres::Error) -> Self {
        // "db error" alone hides the cause; keep the server's message for the log.
        let detail = error
            .as_db_error()
            .map_or_else(|| error.to_string(), |db| db.message().to_string());
        Self::Storage(detail)
    }
}

/// A login email change the person has not confirmed yet.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct PendingEmailChange {
    pub new_email: String,
    pub delivery: ActivationDelivery,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MoveOutResidentRequest {
    pub end_date: Option<String>,
    pub notes: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MoveInResidentRequest {
    pub person_id: Option<i64>,
    pub full_name: Option<String>,
    pub phone: Option<String>,
    pub email: Option<String>,
    pub role: DebtorType,
    pub start_date: Option<String>,
    pub notes: Option<String>,
}

/// One guarded occupancy command on a unit (EPIC-08 §3.3).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OccupancyTransitionRequest {
    pub command: crate::domain::unit_state::CommandKind,
    /// The date the move takes effect; today when omitted. Never in the future.
    #[serde(default)]
    pub effective_date: Option<NaiveDate>,
    /// The incoming person as a reference: an existing card or a new one created
    /// atomically with the move. Takes precedence over the legacy fields below.
    #[serde(default)]
    pub person: Option<PersonRef>,
    /// The incoming tenant: an existing person of the site...
    #[serde(default)]
    pub person_id: Option<i64>,
    /// ...or a new person (tenant commands only).
    #[serde(default)]
    pub full_name: Option<String>,
    #[serde(default)]
    pub phone: Option<String>,
    #[serde(default)]
    pub email: Option<String>,
    /// Which owner moves in when the unit has several (decision A1).
    #[serde(default)]
    pub owner_person_id: Option<i64>,
    #[serde(default)]
    pub notes: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OccupancyTransitionResponse {
    pub unit_id: i64,
    pub command: crate::domain::unit_state::CommandKind,
    pub from_state: crate::domain::unit_state::UnitState,
    pub to_state: crate::domain::unit_state::UnitState,
    /// The session the command closed, with its exit balance.
    pub closed: Option<OccupancyHistoryItem>,
    /// The session the command opened.
    pub opened: Option<OccupancyHistoryItem>,
    /// Corrections requested when this transition changed an accrued open-period share.
    #[serde(default)]
    pub correction_requests: Vec<AccrualCorrection>,
    /// Supplementary charges posted for days of already accrued months that nobody was billed
    /// for (a back-dated start residing date, STORY-07-13).
    #[serde(default)]
    pub supplementary_charges: Vec<DuesLiability>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UnitOwnerDto {
    pub person_id: i64,
    pub full_name: String,
    pub share_percentage: Decimal,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UnitOccupantDto {
    pub occupancy_id: i64,
    pub person_id: i64,
    pub full_name: String,
    pub role: DebtorType,
    pub start_date: NaiveDate,
}

/// What a flat owner may know about the current tenant: name and move-in date
/// only, never contact details, payments or advance (KVKK).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UnitTenantSummary {
    pub full_name: String,
    pub move_in_date: NaiveDate,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UnitTenantResponse {
    pub tenant: Option<UnitTenantSummary>,
}

/// A unit's ownership and occupancy and the commands legal from there.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UnitOccupancyStateResponse {
    pub unit_id: i64,
    pub ownership: crate::domain::unit_state::Ownership,
    pub occupancy: crate::domain::unit_state::Occupancy,
    pub owners: Vec<UnitOwnerDto>,
    pub occupant: Option<UnitOccupantDto>,
    pub allowed_commands: Vec<crate::domain::unit_state::CommandKind>,
    /// The site's current date; an effective date may not be later.
    pub today: NaiveDate,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OccupancyHistoryItem {
    pub id: i64,
    pub unit_id: i64,
    pub person_id: i64,
    pub person_name: String,
    pub person_phone: Option<String>,
    pub person_email: Option<String>,
    pub role: DebtorType,
    pub start_date: String,
    pub end_date: Option<String>,
    pub is_active: bool,
    pub exit_balance: Decimal,
    pub notes: Option<String>,
    pub created_at: DateTime<Utc>,
}

/// A unit's selected communication contact, independent of ownership and occupancy.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PrimaryResponsibleContact {
    pub primary_responsible_name: String,
    pub primary_responsible_role: String,
    pub primary_responsible_phone: String,
    pub primary_responsible_email: String,
    #[serde(default)]
    pub primary_responsible_member_id: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SelectResponsibleContactRequest {
    /// Preferred: the person card chosen as primary contact. Replaces `role` and name.
    #[serde(default)]
    pub person_id: Option<i64>,
    #[serde(default)]
    pub role: String,
    #[serde(default)]
    pub resident_name: String,
    #[serde(default)]
    pub member_id: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HomeOwnerResponse {
    #[serde(default, flatten)]
    pub primary_responsible: Option<PrimaryResponsibleContact>,
    pub unit_id: String,
    pub site_id: String,
    pub block: String,
    pub unit_no: i32,
    pub floor: i32,
    pub owner_full_name: String,
    pub email: String,
    pub phone: String,
    pub land_share: String,
    /// Zero can mean an explicit zero tariff or a missing tariff. Consumers
    /// must inspect `warnings` for `DUES_TARIFF_MISSING` to distinguish them.
    pub monthly_dues: Decimal,
    #[serde(default)]
    pub house_type: Option<String>,
    pub is_resident: bool,
    /// Whether the owner's activation link was sent. The link itself is never returned.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub activation: Option<ActivationDelivery>,
    /// The same for a tenant account created together with the owner.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub tenant_activation: Option<ActivationDelivery>,
    /// Login email changes waiting for the new address to confirm them.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub pending_email_changes: Vec<PendingEmailChange>,
    /// Configuration gaps or defaults the manager should check (`DUES_TARIFF_MISSING`, `LAND_SHARE_DEFAULTED`).
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub warnings: Vec<String>,
    pub must_change_password: bool,
    pub created_at: DateTime<Utc>,
    #[serde(default)]
    pub occupancy_status: Option<OccupancyStatus>,
    #[serde(default)]
    pub tenant_full_name: Option<String>,
    #[serde(default)]
    pub tenant_email: Option<String>,
    #[serde(default)]
    pub tenant_phone: Option<String>,
    #[serde(default)]
    pub operational_dues_balance: Option<Decimal>,
    #[serde(default)]
    pub capital_dues_balance: Option<Decimal>,
    /// The unit's advance (avans) balance, owner + tenant (used by the virman dialog).
    #[serde(default)]
    pub advance_balance: Option<Decimal>,
    #[serde(default)]
    pub household_residents: Vec<UnitMemberDto>,
    /// Person card of the owner on record, for the unit-to-person link.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub owner_person_id: Option<i64>,
    /// Person card of the tenant on record, for the unit-to-person link.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub tenant_person_id: Option<i64>,
}

// Registration Approval DTOs
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SiteInvitationLinkResponse {
    pub site_id: String,
    pub site_name: String,
    pub slug: String,
    pub token: String,
    pub join_url: String,
    pub expires_at: DateTime<Utc>,
}

/// What an applicant sends to learn whether an invitation link still works.
/// `unit_invite` marks a household invitation; the flat comes from the token.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct InvitationCheckRequest {
    pub token: String,
    /// Used for site-wide invitations only; ignored when `unit_invite` is true.
    pub site_slug: String,
    #[serde(default)]
    pub unit_invite: bool,
}

/// The human names behind a live invitation link.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct InvitationCheckResponse {
    pub site_name: String,
    pub unit_label: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SiteInviteTokenRecord {
    pub token_digest: String,
    pub site_id: String,
    pub expires_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SubmitSelfRegistrationRequest {
    pub block: String,
    pub unit_no: i32,
    pub floor: i32,
    pub full_name: String,
    pub email: String,
    pub phone: String,
    pub is_resident: bool,
    #[serde(default)]
    pub token: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PendingRegistrationResponse {
    pub request_id: String,
    pub site_id: String,
    pub block: String,
    pub unit_no: i32,
    pub floor: i32,
    pub full_name: String,
    pub email: String,
    pub phone: String,
    pub is_resident: bool,
    pub status: RegistrationStatus,
    pub submitted_at: DateTime<Utc>,
}

/// One decided self-registration request (approved or rejected).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RegistrationDecisionResponse {
    pub request_id: String,
    pub block: String,
    pub unit_no: i32,
    pub full_name: String,
    pub is_resident: bool,
    pub status: RegistrationStatus,
    pub submitted_at: DateTime<Utc>,
    pub decided_at: Option<DateTime<Utc>>,
    pub decided_by_name: Option<String>,
    pub rejection_reason: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ApprovalResultResponse {
    pub request_id: String,
    pub site_id: String,
    pub status: RegistrationStatus,
    pub unit_id: String,
    pub email: String,
    pub temporary_password: String,
    pub approved_at: DateTime<Utc>,
}

// Unit Invitation DTOs
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UnitInviteLinkResponse {
    pub invite_url: String,
    pub token: String,
    #[serde(default)]
    pub site_name: String,
    pub unit_id: String,
    pub building: String,
    pub unit_number: String,
    pub relationship: String,
    pub expires_at: DateTime<Utc>,
    pub security_notice: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RegisterHomeResidentRequest {
    pub token: String,
    pub full_name: String,
    pub email: String,
    pub phone: Option<String>,
    pub relationship: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HomeResidentResponse {
    pub resident_id: String,
    pub full_name: String,
    pub email: String,
    pub phone: Option<String>,
    pub unit_id: String,
    pub role: String,
    pub temporary_password: String,
    pub permission_scope: String,
    pub created_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UnitMemberDto {
    /// `occupancy_members.id` — the sole, real identifier for a household member.
    pub resident_id: String,
    pub full_name: String,
    pub relationship: String,
    pub phone: String,
    pub email: String,
    pub is_owner: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub occupancy_id: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub person_id: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub resident_user_id: Option<i64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AddUnitMemberRequest {
    /// An existing card or a new one created atomically with the member.
    pub person: PersonRef,
    #[serde(default)]
    pub relationship: Option<String>,
}

// ============================================================================
// Bank Statement Ingestion & Automated Reconciliation Models (STORY-07-02)
// ============================================================================

// ============================================================================
// Site Bank Account Configuration (STORY-08-01)
// Allows a site manager to define the bank and IBAN for the site.
// The statement file format is automatically derived from the bank.
// Only one active bank account is permitted per site at any time.
// ============================================================================
