//! Person persistence. All new person rows are inserted through this module.

use crate::domain::{clean_email, clean_name, clean_phone};
pub use crate::domain::{DuplicateMatch, DuplicateReason, PersonApiError};

const ROLE_FREE_PERSON_TYPE: Option<&str> = None;

fn person_storage_error(e: impl std::fmt::Display) -> PersonApiError {
    PersonApiError::Storage(e.to_string())
}

/// Resolves a [`crate::models::PersonRef`] inside the caller's transaction so the
/// action and the card it uses commit or roll back together.
pub async fn resolve_person_ref(
    tx: &deadpool_postgres::Transaction<'_>,
    site: i64,
    person: &crate::models::PersonRef,
) -> Result<i64, PersonApiError> {
    match person {
        crate::models::PersonRef::Existing { person_id } => tx
            .query_opt(
                "SELECT id FROM persons WHERE id = $1 AND site_id = $2 \
                 AND deleted_at IS NULL AND merged_into_person_id IS NULL FOR UPDATE",
                &[person_id, &site],
            )
            .await
            .map_err(person_storage_error)?
            .map(|row| row.get(0))
            .ok_or(PersonApiError::NotFound),
        crate::models::PersonRef::New {
            card,
            confirm_distinct,
        } => {
            let name = clean_name(&card.full_name)?;
            let phone = clean_phone(card.phone.as_deref())?;
            let email = clean_email(card.email.as_deref())?;
            resolve_new_site_person(
                tx,
                &name,
                phone.as_deref(),
                email.as_deref(),
                ROLE_FREE_PERSON_TYPE,
                site,
                *confirm_distinct,
            )
            .await
            .map_err(|e| match e {
                ResolvePersonError::IdentityTaken(id) => PersonApiError::IdentityTaken(id),
                ResolvePersonError::PossibleDuplicate(found) => {
                    PersonApiError::PossibleDuplicate(found)
                }
                ResolvePersonError::Database(e) => person_storage_error(e),
            })
        }
    }
}

#[derive(Debug, thiserror::Error)]
pub enum ResolvePersonError {
    #[error("Person identity is already recorded: {0}")]
    IdentityTaken(i64),
    #[error("Possible duplicate people: {0:?}")]
    PossibleDuplicate(Vec<DuplicateMatch>),
    #[error(transparent)]
    Database(#[from] tokio_postgres::Error),
}

/// Resolves a new site person in the caller's transaction after duplicate checks.
/// Legacy request adapters pass `confirm_distinct = true` until the client can show
/// candidates and collect an explicit choice; new `PersonRef` callers must pass false
/// unless the manager confirms a distinct person.
pub async fn resolve_new_site_person<'a>(
    tx: &deadpool_postgres::Transaction<'_>,
    full_name: &str,
    phone: Option<&str>,
    email: Option<&str>,
    person_type: impl Into<Option<&'a str>>,
    site_id: i64,
    confirm_distinct: bool,
) -> Result<i64, ResolvePersonError> {
    if let Some(email) = email.filter(|value| !value.trim().is_empty()) {
        if let Some(row) = tx
            .query_opt(
                "SELECT id FROM persons WHERE site_id = $1 AND lower(email) = lower($2) AND deleted_at IS NULL",
                &[&site_id, &email],
            )
            .await?
        {
            return Err(ResolvePersonError::IdentityTaken(row.get(0)));
        }
    }
    let candidates = duplicate_candidates(
        tx,
        site_id,
        full_name,
        email.unwrap_or_default(),
        phone.unwrap_or_default(),
    )
    .await?;
    if !candidates.is_empty() && !confirm_distinct {
        return Err(ResolvePersonError::PossibleDuplicate(candidates));
    }
    insert_site_person(
        tx,
        full_name,
        phone,
        email,
        person_type.into(),
        Some(site_id),
    )
    .await
    .map_err(ResolvePersonError::Database)
}

/// Finds possible duplicates inside the caller's transaction and tenant scope.
pub async fn duplicate_candidates(
    tx: &deadpool_postgres::Transaction<'_>,
    site_id: i64,
    full_name: &str,
    email: &str,
    phone: &str,
) -> Result<Vec<DuplicateMatch>, tokio_postgres::Error> {
    use crate::domain::{match_reasons, PersonKeys};

    let rows = tx
        .query(
            "SELECT id, full_name, COALESCE(email, ''), COALESCE(phone, ''), national_id_hash \
             FROM persons WHERE site_id = $1 AND deleted_at IS NULL ORDER BY id LIMIT 10000",
            &[&site_id],
        )
        .await?;
    let probe = PersonKeys::of(full_name, email, phone, None);
    let mut matches = rows
        .iter()
        .filter_map(|row| {
            let existing = PersonKeys::of(row.get(1), row.get(2), row.get(3), row.get(4));
            let reasons = match_reasons(&existing, &probe);
            (!reasons.is_empty()).then(|| DuplicateMatch {
                person_id: row.get(0),
                reasons,
            })
        })
        .collect::<Vec<_>>();
    matches.truncate(10);
    Ok(matches)
}

/// Inserts a site person and returns the database assigned identity.
pub async fn insert_site_person<'a>(
    client: &deadpool_postgres::Transaction<'_>,
    full_name: &str,
    phone: Option<&str>,
    email: Option<&str>,
    person_type: impl Into<Option<&'a str>>,
    site_id: Option<i64>,
) -> Result<i64, tokio_postgres::Error> {
    let person_type: Option<&str> = person_type.into();
    let row = client
        .query_one(
            // person-scope: site — inserts the person row for the site in $5
            "INSERT INTO persons (full_name, phone, email, person_type, site_id) VALUES ($1, $2, $3, $4, $5) RETURNING id",
            &[&full_name, &phone, &email, &person_type, &site_id],
        )
        .await?;
    Ok(row.get(0))
}

/// Inserts a platform person without a tenant site.
pub async fn insert_platform_person(
    client: &impl deadpool_postgres::GenericClient,
    full_name: &str,
    email: &str,
    person_type: &str,
) -> Result<i64, tokio_postgres::Error> {
    let row = client
        .query_one(
            // person-scope: platform — SaaS admin person, created before any site exists
            "INSERT INTO persons (full_name, email, person_type) VALUES ($1, $2, $3) RETURNING id",
            &[&full_name, &email, &person_type],
        )
        .await?;
    Ok(row.get(0))
}

/// Imports a legacy identity using its historical ID when it is not present.
pub async fn ensure_legacy_person(
    client: &impl tokio_postgres::GenericClient,
    id: i64,
    full_name: &str,
    phone: Option<&str>,
    email: &str,
    person_type: &str,
) -> Result<(), tokio_postgres::Error> {
    client
        .execute(
            // person-scope: platform — legacy sync id without a site row
            "INSERT INTO persons (id, full_name, phone, email, person_type) VALUES ($1, $2, $3, $4, $5) ON CONFLICT (id) DO NOTHING",
            &[&id, &full_name, &phone, &email, &person_type],
        )
        .await?;
    Ok(())
}

/// Applies a contact edit guarded by the card version. Returns the new version,
/// or `None` when the card is missing, archived, merged or the version is stale.
pub async fn update_person_contact(
    tx: &deadpool_postgres::Transaction<'_>,
    site_id: i64,
    person_id: i64,
    full_name: Option<&str>,
    phone: Option<&str>,
    email: Option<&str>,
    expected_version: i32,
) -> Result<Option<i32>, tokio_postgres::Error> {
    let row = tx
        .query_opt(
            "UPDATE persons SET full_name = COALESCE($3, full_name), phone = COALESCE($4, phone), \
             email = COALESCE($5, email), version = version + 1 \
             WHERE id = $1 AND site_id = $2 AND version = $6 \
             AND deleted_at IS NULL AND merged_into_person_id IS NULL RETURNING version",
            &[
                &person_id,
                &site_id,
                &full_name,
                &phone,
                &email,
                &expected_version,
            ],
        )
        .await?;
    Ok(row.map(|r| r.get(0)))
}
