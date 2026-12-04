use sitepulse_backend::db::person_repository::ResolvePersonError;
use sitepulse_backend::db::{RepositoryError, SaveUnitMemberError};
use sitepulse_backend::services::SiteAdminError;

// covers: SC-08-02-04
#[test]
fn legacy_household_identity_taken_maps_to_conflict() {
    let error = SiteAdminError::from(SaveUnitMemberError::PersonResolve(
        ResolvePersonError::IdentityTaken(42),
    ));

    assert_eq!(
        error,
        SiteAdminError::Conflict("This person is already recorded in the site.".to_string())
    );
}

#[test]
fn legacy_household_possible_duplicate_maps_to_conflict() {
    let error = SiteAdminError::from(SaveUnitMemberError::PersonResolve(
        ResolvePersonError::PossibleDuplicate(Vec::new()),
    ));

    assert_eq!(
        error,
        SiteAdminError::Conflict("A similar person already exists in the site.".to_string())
    );
}

#[test]
fn legacy_household_repository_failure_remains_unavailable() {
    let error = SiteAdminError::from(SaveUnitMemberError::Repo(RepositoryError::RlsConfig(
        "test".to_string(),
    )));

    assert_eq!(
        error,
        SiteAdminError::Unavailable("Household storage unavailable".to_string())
    );
}
