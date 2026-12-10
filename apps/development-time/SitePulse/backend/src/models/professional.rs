//! Accountant and auditor accounts, and the profiles one account can act as (#1056).

use chrono::NaiveDate;
use serde::{Deserialize, Serialize};

use super::Role;

/// A signed data processing agreement between a site and an accountant (RL-4).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DataAgreement {
    pub signed_on: NaiveDate,
    pub reference: String,
}

/// The current agreement of one accountant on one site, in the read model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AccountantDataAgreement {
    pub user_id: String,
    pub site_id: String,
    pub signed_on: NaiveDate,
    pub reference: String,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct InviteProfessionalRequest {
    pub email: String,
    pub full_name: String,
    /// `ACCOUNTANT` or `AUDITOR`.
    pub role: Role,
    /// Accountants only; without it the accountant has no access yet.
    #[serde(default)]
    pub agreement: Option<DataAgreement>,
}

/// The same answer whether or not the address already had an account.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct InvitationResponse {
    pub status: String,
    /// `SENT` or `DELIVERY_FAILED`.
    pub delivery: String,
}

/// One accountant or auditor of a site.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProfessionalAccount {
    pub user_id: String,
    pub full_name: String,
    pub email: String,
    pub role: Role,
    /// A password (or linked sign-in) exists, so there is nothing to resend.
    pub activated: bool,
    pub agreement: Option<DataAgreement>,
    /// False for an accountant whose agreement is not recorded.
    pub has_access: bool,
}

impl ProfessionalAccount {
    pub fn new(
        user_id: String,
        full_name: String,
        email: String,
        role: Role,
        activated: bool,
        agreement: Option<(NaiveDate, String)>,
    ) -> Self {
        let agreement = agreement.map(|(signed_on, reference)| DataAgreement {
            signed_on,
            reference,
        });
        Self {
            user_id,
            full_name,
            email,
            role,
            activated,
            has_access: role != Role::Accountant || agreement.is_some(),
            agreement,
        }
    }
}

/// A (site, role) pair an account can act as.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Profile {
    pub site_id: String,
    pub role: Role,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProfileSummary {
    pub site_id: String,
    pub site_name: String,
    pub role: Role,
    pub active: bool,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SwitchProfileRequest {
    pub site_id: String,
    pub role: Role,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SwitchProfileResponse {
    pub site_id: String,
    pub role: Role,
}
