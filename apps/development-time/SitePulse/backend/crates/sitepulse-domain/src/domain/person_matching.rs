//! Pure person matching, normalization keys, and person API validation errors.

use serde::{Deserialize, Serialize};

use crate::domain::{fold_turkish, validate_tr_phone, NormalizedEmail};

pub const MAX_PERSON_NAME_LEN: usize = 120;

/// Collapses internal whitespace and rejects empty or oversized person names.
pub fn clean_name(raw: &str) -> Result<String, PersonApiError> {
    let name = raw.split_whitespace().collect::<Vec<_>>().join(" ");
    if name.is_empty() {
        return Err(PersonApiError::Validation("Full name is required.".into()));
    }
    if name.chars().count() > MAX_PERSON_NAME_LEN {
        return Err(PersonApiError::Validation("Full name is too long.".into()));
    }
    Ok(name)
}

/// Trims and validates an optional Turkish mobile phone number.
pub fn clean_phone(raw: Option<&str>) -> Result<Option<String>, PersonApiError> {
    match raw.map(str::trim).filter(|v| !v.is_empty()) {
        None => Ok(None),
        Some(phone) => validate_tr_phone(phone)
            .map(|()| Some(phone.to_string()))
            .map_err(PersonApiError::Validation),
    }
}

/// Trims, normalizes, and validates an optional email address.
pub fn clean_email(raw: Option<&str>) -> Result<Option<String>, PersonApiError> {
    match raw.map(str::trim).filter(|v| !v.is_empty()) {
        None => Ok(None),
        Some(email) => NormalizedEmail::parse(email)
            .map(|e| Some(e.into_string()))
            .map_err(|e| PersonApiError::Validation(e.to_string())),
    }
}

/// Why a person looks like the one being entered (F9).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum DuplicateReason {
    SameEmail,
    SamePhone,
    SameNationalId,
    SimilarName,
}

/// Candidate found by the shared soft duplicate rules.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DuplicateMatch {
    pub person_id: i64,
    pub reasons: Vec<DuplicateReason>,
}

/// Domain/API errors raised by person validation and persistence workflows.
#[derive(Debug, thiserror::Error)]
pub enum PersonApiError {
    #[error("Person not found")]
    NotFound,
    #[error("{0}")]
    Validation(String),
    #[error("Person identity is already recorded")]
    IdentityTaken(i64),
    #[error("Possible duplicate people")]
    PossibleDuplicate(Vec<DuplicateMatch>),
    #[error("The person already has an active login")]
    LoginAlreadyActive,
    #[error("The person has no login to remove")]
    NoLogin,
    #[error("The person card changed since it was loaded")]
    StaleVersion,
    #[error("Person records need the database")]
    Unavailable,
    #[error("Person storage error: {0}")]
    Storage(String),
}

/// The comparable form of a person.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct PersonKeys {
    pub email: Option<String>,
    pub phone: Option<String>,
    pub national_id_hash: Option<String>,
    pub name: Option<String>,
}

impl PersonKeys {
    pub fn of(full_name: &str, email: &str, phone: &str, national_id_hash: Option<String>) -> Self {
        Self {
            email: Some(NormalizedEmail::normalize(email)).filter(|e| !e.is_empty()),
            phone: phone_key(phone),
            national_id_hash,
            name: name_key(full_name),
        }
    }
}

/// The last ten digits, so `0532…`, `+90 532…` and `532…` compare equal.
pub fn phone_key(raw: &str) -> Option<String> {
    let digits: String = raw.chars().filter(char::is_ascii_digit).collect();
    (digits.len() >= 10).then(|| digits[digits.len() - 10..].to_string())
}

/// Case-, diacritic- and word-order-insensitive name.
pub fn name_key(raw: &str) -> Option<String> {
    let folded = fold_turkish(raw);
    let mut words: Vec<&str> = folded.split_whitespace().collect();
    words.sort_unstable();
    let key = words.join(" ");
    (!key.is_empty()).then_some(key)
}

/// At most one edit between two strings (insert, delete or substitute).
pub fn within_one_edit(a: &str, b: &str) -> bool {
    let (a, b): (Vec<char>, Vec<char>) = (a.chars().collect(), b.chars().collect());
    let (short, long) = if a.len() <= b.len() { (a, b) } else { (b, a) };
    if long.len() - short.len() > 1 {
        return false;
    }
    let prefix = short.iter().zip(&long).take_while(|(x, y)| x == y).count();
    if short.len() == long.len() {
        prefix == short.len() || short[prefix + 1..] == long[prefix + 1..]
    } else {
        short[prefix..] == long[prefix + 1..]
    }
}

/// Why `candidate` may be the same person as `probe`; empty when it is not.
pub fn match_reasons(candidate: &PersonKeys, probe: &PersonKeys) -> Vec<DuplicateReason> {
    let same = |a: &Option<String>, b: &Option<String>| a.is_some() && a == b;
    let mut reasons = Vec::new();
    if same(&candidate.national_id_hash, &probe.national_id_hash) {
        reasons.push(DuplicateReason::SameNationalId);
    }
    if same(&candidate.email, &probe.email) {
        reasons.push(DuplicateReason::SameEmail);
    }
    if same(&candidate.phone, &probe.phone) {
        reasons.push(DuplicateReason::SamePhone);
    }
    if let (Some(a), Some(b)) = (&candidate.name, &probe.name) {
        // A one-letter typo counts only for names long enough that it is not chance.
        if a == b || (a.chars().count() >= 8 && within_one_edit(a, b)) {
            reasons.push(DuplicateReason::SimilarName);
        }
    }
    reasons
}

/// Only digits; a national ID is never matched by its formatting.
pub fn national_id_digits(raw: &str) -> String {
    raw.chars().filter(char::is_ascii_digit).collect()
}
