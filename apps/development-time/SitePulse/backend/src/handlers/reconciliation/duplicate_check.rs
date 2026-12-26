use std::collections::HashSet;

use chrono::NaiveDate;
use rust_decimal::Decimal;

use super::{is_legacy_mt940_id, legacy_mt940_line_key};
use crate::models::{ReconciliationMatch, ReconciliationStatus};

pub(super) type LineKey = (String, NaiveDate, Decimal);
pub(super) type LegacyLineKey = (NaiveDate, Decimal, String);

/// A line uploaded again (same reference, date, amount) is not stored twice,
/// whatever its status unless `override_duplicate` is requested for a
/// previously `Rejected` or `AlreadyProcessed` line. Positional
/// FILE-ROW-*/TXN-ROW-*/TXN-MT940-nnn ids are not compared by id; legacy
/// TXN-MT940-nnn rows match by content instead.
pub(super) fn staged_line_key(m: &ReconciliationMatch) -> Option<LineKey> {
    let id = m.transaction.transaction_id.trim();
    (!id.is_empty()
        && !id.starts_with("FILE-ROW-")
        && !id.starts_with("TXN-ROW-")
        && !is_legacy_mt940_id(id))
    .then(|| {
        (
            id.to_string(),
            m.transaction.date,
            m.transaction.amount.normalize(),
        )
    })
}

pub(super) fn is_overridable_status(status: ReconciliationStatus) -> bool {
    matches!(
        status,
        ReconciliationStatus::Rejected | ReconciliationStatus::AlreadyProcessed
    )
}

pub(super) enum DuplicateCheckResult {
    Unique,
    Blocked,
    Overridable,
}

/// Indexes existing queue rows for a single site to classify incoming staged
/// rows as unique, blocked by an active/approved row, or overridable (matching
/// only `Rejected` / `AlreadyProcessed` rows).
pub(super) struct StagedDuplicateIndex {
    blocking_lines: HashSet<LineKey>,
    overridable_lines: HashSet<LineKey>,
    blocking_legacy_lines: HashSet<LegacyLineKey>,
    overridable_legacy_lines: HashSet<LegacyLineKey>,
}

impl StagedDuplicateIndex {
    pub(super) fn build(queue: &[ReconciliationMatch], site_id: &str) -> Self {
        let mut blocking_lines = HashSet::new();
        let mut overridable_lines = HashSet::new();
        let mut blocking_legacy_lines = HashSet::new();
        let mut overridable_legacy_lines = HashSet::new();

        for existing in queue
            .iter()
            .filter(|m| crate::auth::same_id(&m.site_id, site_id))
        {
            let overridable = is_overridable_status(existing.status);
            if let Some(key) = staged_line_key(existing) {
                if overridable {
                    overridable_lines.insert(key);
                } else {
                    blocking_lines.insert(key);
                }
            } else if is_legacy_mt940_id(existing.transaction.transaction_id.trim()) {
                let legacy_key = legacy_mt940_line_key(&existing.transaction);
                if overridable {
                    overridable_legacy_lines.insert(legacy_key);
                } else {
                    blocking_legacy_lines.insert(legacy_key);
                }
            }
        }

        Self {
            blocking_lines,
            overridable_lines,
            blocking_legacy_lines,
            overridable_legacy_lines,
        }
    }

    pub(super) fn classify(&self, m: &ReconciliationMatch) -> DuplicateCheckResult {
        let tid = m.transaction.transaction_id.trim();
        let check_legacy = tid.starts_with("AUTO-") || is_legacy_mt940_id(tid);
        let legacy_key = check_legacy.then(|| legacy_mt940_line_key(&m.transaction));
        let key = staged_line_key(m);

        let is_blocked = key
            .as_ref()
            .is_some_and(|k| self.blocking_lines.contains(k))
            || legacy_key
                .as_ref()
                .is_some_and(|k| self.blocking_legacy_lines.contains(k));
        if is_blocked {
            return DuplicateCheckResult::Blocked;
        }

        let is_overridable = key
            .as_ref()
            .is_some_and(|k| self.overridable_lines.contains(k))
            || legacy_key
                .as_ref()
                .is_some_and(|k| self.overridable_legacy_lines.contains(k));
        if is_overridable {
            DuplicateCheckResult::Overridable
        } else {
            DuplicateCheckResult::Unique
        }
    }
}

/// Filters incoming statement rows against the existing queue, normalizing
/// `match_id`, `site_id`, and `status` for rows accepted for staging.
pub(super) fn select_staged_candidates(
    existing_queue: &[ReconciliationMatch],
    site_id: &str,
    matches: Vec<ReconciliationMatch>,
    override_duplicate: bool,
) -> Vec<ReconciliationMatch> {
    // match_id is globally unique in reconciliation_queue (PK), so deduplicate
    // against all sites to prevent cross-site conflicts or silent memory drops.
    let mut existing_match_ids: HashSet<String> =
        existing_queue.iter().map(|m| m.match_id.clone()).collect();
    let duplicate_index = StagedDuplicateIndex::build(existing_queue, site_id);

    let mut added = Vec::new();
    for mut m in matches {
        let match_id = m.match_id.trim().to_string();
        if match_id.is_empty() {
            tracing::debug!(
                site_id = %site_id,
                "Skipping staged reconciliation row with empty match_id"
            );
            continue;
        }
        if existing_match_ids.contains(&match_id) {
            tracing::debug!(
                site_id = %site_id,
                match_id = %match_id,
                "Skipping already-staged reconciliation row"
            );
            continue;
        }
        match duplicate_index.classify(&m) {
            DuplicateCheckResult::Blocked => {
                tracing::info!(
                    site_id = %site_id,
                    match_id = %match_id,
                    "Skipping bank line that is already in the queue"
                );
                continue;
            }
            DuplicateCheckResult::Overridable => {
                if !override_duplicate {
                    tracing::info!(
                        site_id = %site_id,
                        match_id = %match_id,
                        "Skipping bank line that was previously rejected or marked as duplicate"
                    );
                    continue;
                }
                tracing::info!(
                    site_id = %site_id,
                    match_id = %match_id,
                    "Staging bank line with manual duplicate override"
                );
            }
            DuplicateCheckResult::Unique => {}
        }
        m.match_id = match_id.clone();
        m.site_id = site_id.to_string();
        // Staging never allows spoofing an already-approved or rejected payment.
        let staged_status = match m.status {
            ReconciliationStatus::Unmatched => ReconciliationStatus::Unmatched,
            ReconciliationStatus::AlreadyProcessed => ReconciliationStatus::AlreadyProcessed,
            _ => ReconciliationStatus::PendingApproval,
        };
        m.status = staged_status;
        m.status_code = staged_status.as_str().to_string();

        existing_match_ids.insert(match_id);
        added.push(m);
    }
    added
}
