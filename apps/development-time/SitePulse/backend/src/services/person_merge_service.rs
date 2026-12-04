//! Merging one person card into another (unified owners and residents design,
//! "Merge A into B").
//!
//! A merge runs in one transaction. Both cards are locked in ID order, so two
//! merges that touch the same cards serialise instead of deadlocking, and the
//! second one sees the first one's tombstone and is refused. Every relationship row
//! is repointed to the surviving card. The append-only payment ledger is never
//! touched: it keeps the old person ID, and `sp_canonical_person` (V34) resolves the
//! tombstone for readers that need the current card.

use serde::Deserialize;

use crate::authorization::AuthzContext;
use crate::db::Storage;
pub use crate::models::{MergeOutcome, PersonMergeError};
use crate::state::AppState;

#[derive(Debug, Clone, Deserialize)]
pub struct MergePersonRequest {
    /// The card that survives.
    pub target_person_id: String,
    /// Version of the target card the caller saw; a stale value is refused.
    #[serde(default)]
    pub expected_target_version: Option<i32>,
}

pub struct PersonMergeService {
    store: Storage,
}

impl PersonMergeService {
    pub fn new(state: &AppState) -> Self {
        Self {
            store: Storage::from_pool(state.db_pool()),
        }
    }

    /// Merges `source_id` into the card named by the request.
    ///
    /// # Errors
    /// Missing step-up, unknown or foreign cards, archived or merged cards, a stale
    /// target version, conflicting unit roles, or a storage failure.
    pub async fn merge(
        &self,
        ctx: &AuthzContext,
        site_id: &str,
        source_id: i64,
        request: &MergePersonRequest,
    ) -> Result<MergeOutcome, PersonMergeError> {
        if !ctx.stepped_up {
            return Err(PersonMergeError::StepUpRequired);
        }
        let site = crate::domain::parse_id_to_i64(site_id).ok_or(PersonMergeError::NotFound)?;
        let target_id = crate::domain::parse_id_to_i64(&request.target_person_id)
            .ok_or(PersonMergeError::NotFound)?;
        if source_id == target_id {
            return Err(PersonMergeError::SamePerson);
        }
        let Storage::Postgres(pool) = &self.store else {
            return Err(PersonMergeError::Unavailable);
        };
        crate::db::person_merge_repository::merge_persons_in_db(
            pool,
            site,
            source_id,
            target_id,
            request.expected_target_version,
            &ctx.request_id,
            &ctx.claims.sub,
            ctx.claims.role.as_str(),
        )
        .await
    }
}
