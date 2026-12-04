//! What a manager keeps on a person beside the directory (person module F7/F9/F10):
//! the optional national ID used for payer matching, contact preferences, the
//! person's own channel consents (read-only here), and duplicate detection before a
//! new person is created.

use serde::Deserialize;

use crate::authorization::AuthzContext;
use crate::db::Storage;
use crate::domain::tax_id::is_valid_tckn;
pub use crate::models::{
    ChannelConsent, ContactPreferences, PersonRecord, PersonRecordError, PersonSummary,
};
use crate::state::AppState;

/// Most candidates a duplicate check returns.
pub const MAX_DUPLICATES: usize = 10;

/// Channels a person can prefer; the consentable ones match `communication_consents`.
pub const CHANNELS: [&str; 4] = ["EMAIL", "SMS", "WHATSAPP", "PHONE"];
pub const LANGUAGES: [&str; 2] = ["tr", "en"];
pub(crate) fn validate_contact_preferences(
    prefs: ContactPreferences,
) -> Result<ContactPreferences, PersonRecordError> {
    let ch = prefs.preferred_channel.trim().to_ascii_uppercase();
    let lang = prefs.preferred_language.trim().to_ascii_lowercase();
    if !CHANNELS.contains(&ch.as_str()) {
        return Err(PersonRecordError::InvalidPreference("preferred_channel"));
    }
    if !LANGUAGES.contains(&lang.as_str()) {
        return Err(PersonRecordError::InvalidPreference("preferred_language"));
    }
    let emergency_contact_name = non_empty(prefs.emergency_contact_name);
    let emergency_contact_phone = non_empty(prefs.emergency_contact_phone);
    if emergency_contact_name.is_some() != emergency_contact_phone.is_some() {
        return Err(PersonRecordError::InvalidPreference("emergency_contact"));
    }
    Ok(ContactPreferences {
        preferred_channel: ch,
        preferred_language: lang,
        emergency_contact_name,
        emergency_contact_phone,
    })
}

fn non_empty(value: Option<String>) -> Option<String> {
    value
        .map(|v| v.trim().to_string())
        .filter(|v| !v.is_empty())
}

#[derive(Debug, Clone, Default, Deserialize)]
pub struct SetNationalIdRequest {
    /// Absent or empty clears the recorded ID.
    #[serde(default)]
    pub national_id: Option<String>,
}

#[cfg(test)]
use crate::domain::person_matching::within_one_edit;
pub use crate::domain::person_matching::{
    match_reasons, name_key, national_id_digits, phone_key, DuplicateReason, PersonKeys,
};

#[derive(Debug, Clone, Default, Deserialize)]
pub struct DuplicateQuery {
    #[serde(default)]
    pub full_name: Option<String>,
    #[serde(default)]
    pub email: Option<String>,
    #[serde(default)]
    pub phone: Option<String>,
    #[serde(default)]
    pub national_id: Option<String>,
    /// The person being edited, so it does not match itself.
    #[serde(default)]
    pub exclude_person_id: Option<i64>,
}

#[derive(Debug, Clone, serde::Serialize, PartialEq, Eq)]
pub struct DuplicateCandidate {
    pub person: PersonSummary,
    pub reasons: Vec<DuplicateReason>,
}

pub struct PersonRecordService {
    state: AppState,
    store: Storage,
}

impl PersonRecordService {
    pub fn new(state: AppState) -> Self {
        let store = Storage::from_pool(state.db_pool());
        Self { state, store }
    }

    fn pool(&self) -> Result<&deadpool_postgres::Pool, PersonRecordError> {
        match &self.store {
            Storage::Postgres(pool) => Ok(pool),
            Storage::Memory => Err(PersonRecordError::Unavailable),
        }
    }

    /// The profile record of a person the caller has already resolved in `site`.
    ///
    /// # Errors
    /// A storage failure, or [`PersonRecordError::NotFound`].
    pub async fn record(
        &self,
        site: i64,
        person_id: i64,
    ) -> Result<PersonRecord, PersonRecordError> {
        let pool = self.pool()?;
        crate::db::person_directory_repository::fetch_person_record(pool, site, person_id).await
    }

    /// Records or clears a person's national ID (TCKN). The database keeps only a keyed
    /// hash, for payer matching, and the masked form (V15). Returns the masked form.
    ///
    /// # Errors
    /// An invalid TCKN, an ID already recorded for another person of the site, a person
    /// of another site, or a storage failure.
    pub async fn set_national_id(
        &self,
        ctx: &AuthzContext,
        site_id: &str,
        person_id: i64,
        national_id: Option<&str>,
    ) -> Result<Option<String>, PersonRecordError> {
        let site = crate::domain::parse_id_to_i64(site_id).ok_or(PersonRecordError::NotFound)?;
        let digits = national_id
            .map(national_id_digits)
            .filter(|d| !d.is_empty());
        if digits.as_deref().is_some_and(|d| !is_valid_tckn(d)) {
            return Err(PersonRecordError::InvalidNationalId);
        }
        let pool = self.pool()?;
        crate::db::person_directory_repository::set_national_id_in_db(
            pool,
            site,
            person_id,
            digits.as_deref(),
            &ctx.request_id,
            &ctx.claims.sub,
            ctx.claims.role.as_str(),
        )
        .await
    }

    /// Saves how the site reaches a person.
    ///
    /// # Errors
    /// An invalid preference, a person of another site, or a storage failure.
    pub async fn update_preferences(
        &self,
        site_id: &str,
        person_id: i64,
        preferences: ContactPreferences,
    ) -> Result<ContactPreferences, PersonRecordError> {
        let site = crate::domain::parse_id_to_i64(site_id).ok_or(PersonRecordError::NotFound)?;
        let p = validate_contact_preferences(preferences)?;
        let pool = self.pool()?;
        crate::db::person_directory_repository::update_contact_preferences_in_db(
            pool, site, person_id, &p,
        )
        .await?;
        Ok(p)
    }

    /// People of the site who may be the person being entered, strongest match first.
    ///
    /// # Errors
    /// A storage failure.
    pub async fn duplicates(
        &self,
        site_id: &str,
        query: &DuplicateQuery,
    ) -> Result<Vec<DuplicateCandidate>, PersonRecordError> {
        let digits = query
            .national_id
            .as_deref()
            .map(national_id_digits)
            .filter(|d| !d.is_empty());
        match &self.store {
            Storage::Postgres(pool) => self.duplicates_in_db(pool, site_id, query, digits).await,
            Storage::Memory => Ok(self.duplicates_in_memory(site_id, query).await),
        }
    }

    async fn duplicates_in_db(
        &self,
        pool: &deadpool_postgres::Pool,
        site_id: &str,
        query: &DuplicateQuery,
        national_id: Option<String>,
    ) -> Result<Vec<DuplicateCandidate>, PersonRecordError> {
        let Some(site) = crate::domain::parse_id_to_i64(site_id) else {
            return Ok(Vec::new());
        };
        let rows = crate::db::person_directory_repository::find_duplicate_candidates_in_db(
            pool,
            site,
            national_id.as_deref(),
            query.full_name.as_deref().unwrap_or_default(),
            query.email.as_deref().unwrap_or_default(),
            query.phone.as_deref().unwrap_or_default(),
            query.exclude_person_id,
            rank,
        )
        .await?;
        Ok(rows
            .into_iter()
            .map(|(person, reasons)| DuplicateCandidate { person, reasons })
            .collect())
    }

    async fn duplicates_in_memory(
        &self,
        site_id: &str,
        query: &DuplicateQuery,
    ) -> Vec<DuplicateCandidate> {
        let probe = probe_keys(query, None);
        let inner = self.state.inner.read().await;
        let mut found: Vec<DuplicateCandidate> = inner
            .users
            .iter()
            .filter(|u| crate::auth::same_id(&u.site_id, site_id))
            .filter(|u| u.person_id.is_none() || u.person_id != query.exclude_person_id)
            .filter_map(|u| {
                let reasons = match_reasons(
                    &PersonKeys::of(&u.full_name, &u.email, &u.phone, None),
                    &probe,
                );
                (!reasons.is_empty()).then(|| DuplicateCandidate {
                    person: PersonSummary {
                        person_id: u.person_id.unwrap_or_default(),
                        full_name: u.full_name.clone(),
                        email: u.email.clone(),
                        phone: u.phone.clone(),
                        role: u.role.as_str().to_string(),
                        owned_units: 0,
                        occupied_units: 0,
                        login: crate::services::person_directory_service::LoginState::Active,
                    },
                    reasons,
                })
            })
            .collect();
        found.sort_by_key(|c| std::cmp::Reverse(strength(&c.reasons)));
        found.truncate(MAX_DUPLICATES);
        found
    }
}

fn probe_keys(query: &DuplicateQuery, national_id_hash: Option<String>) -> PersonKeys {
    PersonKeys::of(
        query.full_name.as_deref().unwrap_or_default(),
        query.email.as_deref().unwrap_or_default(),
        query.phone.as_deref().unwrap_or_default(),
        national_id_hash,
    )
}

/// An identifier match outweighs any number of name matches.
fn strength(reasons: &[DuplicateReason]) -> u32 {
    reasons
        .iter()
        .map(|r| match r {
            DuplicateReason::SameNationalId => 100,
            DuplicateReason::SameEmail | DuplicateReason::SamePhone => 10,
            DuplicateReason::SimilarName => 1,
        })
        .sum()
}

fn rank(matched: &mut Vec<(i64, Vec<DuplicateReason>)>) {
    matched.sort_by_key(|(id, reasons)| (std::cmp::Reverse(strength(reasons)), *id));
    matched.truncate(MAX_DUPLICATES);
}

#[cfg(test)]
mod preference_validation_helper {
    use super::*;
    impl ContactPreferences {
        pub fn validated(self) -> Result<Self, PersonRecordError> {
            validate_contact_preferences(self)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn phone_numbers_compare_by_their_last_ten_digits() {
        assert_eq!(phone_key("0532 111 22 33"), phone_key("+90 (532) 111-2233"));
        assert_eq!(phone_key("5321112233").as_deref(), Some("5321112233"));
        assert_eq!(phone_key("12345"), None);
    }

    #[test]
    fn names_ignore_case_diacritics_and_word_order() {
        assert_eq!(name_key("Ayşe  YILMAZ"), name_key("yilmaz ayse"));
        assert_eq!(name_key("   "), None);
    }

    #[test]
    fn identifier_and_name_matches_are_reported() {
        let existing = PersonKeys::of(
            "Mehmet Öztürk",
            "Mehmet@Example.com",
            "0532 111 22 33",
            Some("h".into()),
        );
        let probe = PersonKeys::of(
            "mehmet ozturk",
            "mehmet@example.com",
            "5321112233",
            Some("h".into()),
        );
        assert_eq!(
            match_reasons(&existing, &probe),
            vec![
                DuplicateReason::SameNationalId,
                DuplicateReason::SameEmail,
                DuplicateReason::SamePhone,
                DuplicateReason::SimilarName
            ]
        );
        let typo = PersonKeys::of("Mehmet Ozturkk", "", "", None);
        assert_eq!(
            match_reasons(&existing, &typo),
            vec![DuplicateReason::SimilarName]
        );
        let short = PersonKeys::of("Ali Can", "", "", None);
        assert!(match_reasons(&PersonKeys::of("Ali Cam", "", "", None), &short).is_empty());
        assert!(match_reasons(&existing, &PersonKeys::default()).is_empty());
    }

    #[test]
    fn edit_distance_of_one_is_detected() {
        assert!(within_one_edit("abcdef", "abcdef"));
        assert!(within_one_edit("abcdef", "abcxef"));
        assert!(within_one_edit("abcdef", "abcdefg"));
        assert!(within_one_edit("abcdef", "bcdef"));
        assert!(!within_one_edit("abcdef", "abxdxf"));
        assert!(!within_one_edit("abc", "abcde"));
    }

    #[test]
    fn preferences_are_normalized_and_validated() {
        let p = ContactPreferences {
            preferred_channel: " sms ".into(),
            preferred_language: "EN".into(),
            emergency_contact_name: Some(" Ali Veli ".into()),
            emergency_contact_phone: Some("0532 111 22 33".into()),
        }
        .validated();
        assert_eq!(
            p.map(|p| (
                p.preferred_channel,
                p.preferred_language,
                p.emergency_contact_name
            )),
            Ok(("SMS".into(), "en".into(), Some("Ali Veli".into())))
        );
        let half = ContactPreferences {
            emergency_contact_name: Some("Ali".into()),
            ..ContactPreferences::default()
        };
        assert_eq!(
            half.validated(),
            Err(PersonRecordError::InvalidPreference("emergency_contact"))
        );
        let fax = ContactPreferences {
            preferred_channel: "FAX".into(),
            ..ContactPreferences::default()
        };
        assert_eq!(
            fax.validated(),
            Err(PersonRecordError::InvalidPreference("preferred_channel"))
        );
    }
}
