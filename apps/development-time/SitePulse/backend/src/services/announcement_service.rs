//! Site announcements as residents read them (STORY-01-04, STORY-02-05).

use crate::db::announcement_repository::AnnouncementChange;
use crate::models::{Notification, SiteAnnouncementDto, SiteAnnouncementList};
use crate::services::finance_common::{find_unit, invalid, Caller, FinanceError, FinanceResult};
use crate::services::finance_store::FinanceStore;
use crate::state::AppState;
use chrono::Utc;

pub struct AnnouncementService {
    store: FinanceStore,
}

impl AnnouncementService {
    pub fn new(state: &AppState) -> Self {
        Self {
            store: FinanceStore::new(state),
        }
    }

    /// Real announcements of the site, newest first (empty when none).
    pub async fn site_announcements(&self, site_id: &str) -> SiteAnnouncementList {
        self.store
            .read(|inner| site_announcements(inner, site_id))
            .await
    }

    /// A manager corrects the title or text of a published announcement.
    pub async fn edit(
        &self,
        caller: &Caller,
        id: i64,
        title: &str,
        body: &str,
    ) -> FinanceResult<()> {
        validate_announcement(title, body)?;
        let record = self.published(&caller.site_id, id).await?;
        // Saving unchanged content is not an edit: no edit time, no audit.
        if record.subject == title.trim() && record.body == body.trim() {
            return Ok(());
        }
        let changes = serde_json::json!({
            "previous_title": record.subject,
            "previous_body": record.body,
        });
        let change = AnnouncementChange::Edit {
            title: title.trim().to_string(),
            body: body.trim().to_string(),
            at: Utc::now(),
        };
        self.apply(caller, id, change, "ANNOUNCEMENT_EDITED", changes)
            .await
    }

    /// Soft delete: hidden from residents, kept as the record of what was sent.
    pub async fn withdraw(&self, caller: &Caller, id: i64) -> FinanceResult<()> {
        let record = self.published(&caller.site_id, id).await?;
        let changes = serde_json::json!({ "title": record.subject });
        let change = AnnouncementChange::Withdraw {
            at: Utc::now(),
            by: caller.actor(),
        };
        self.apply(caller, id, change, "ANNOUNCEMENT_WITHDRAWN", changes)
            .await
    }

    /// Writes one change; an announcement withdrawn since it was read is `NotFound`.
    async fn apply(
        &self,
        caller: &Caller,
        id: i64,
        change: AnnouncementChange,
        action: &str,
        changes: serde_json::Value,
    ) -> FinanceResult<()> {
        let applied = self
            .store
            .change_announcement(
                &caller.site_id,
                id,
                change,
                &caller.actor(),
                action,
                changes,
            )
            .await?;
        if !applied {
            return Err(FinanceError::NotFound("announcement".into()));
        }
        Ok(())
    }

    /// The site's live announcement with this id; anything else is `NotFound`.
    async fn published(&self, site_id: &str, id: i64) -> FinanceResult<Notification> {
        self.store
            .read(|inner| {
                live_announcements(inner, site_id)
                    .find(|n| n.id == id)
                    .cloned()
            })
            .await
            .ok_or(FinanceError::NotFound("announcement".into()))
    }

    /// Announcements for the site that owns `unit_id`. The unit is resolved
    /// inside the caller's tenant first (unknown or foreign units are
    /// `NotFound`), then its own site selects the announcements.
    pub async fn unit_announcements(
        &self,
        caller_site_id: &str,
        unit_id: &str,
    ) -> FinanceResult<SiteAnnouncementList> {
        self.store
            .read(|inner| {
                let unit = find_unit(inner, caller_site_id, unit_id)?;
                Ok(site_announcements(inner, &unit.site_id))
            })
            .await
    }
}

/// Title and text limits of an announcement.
pub fn validate_announcement(title: &str, body: &str) -> FinanceResult<()> {
    if title.trim().is_empty()
        || body.trim().is_empty()
        || title.chars().count() > 120
        || body.chars().count() > 2_000
    {
        return Err(invalid(
            "Title and body are required and must be within their length limits",
        ));
    }
    Ok(())
}

/// A site-wide announcement of `site_id` that has not been withdrawn.
pub fn is_live(n: &Notification, site_id: &str) -> bool {
    crate::auth::same_id(&n.site_id, site_id)
        && n.category == "ANNOUNCEMENT"
        && n.recipient_ref == format!("site:{}:all", site_id)
        && n.withdrawn_at.is_none()
}

/// The site's announcements that residents can still see.
fn live_announcements<'a>(
    inner: &'a crate::state::AppStateInner,
    site_id: &'a str,
) -> impl Iterator<Item = &'a Notification> {
    inner
        .finance
        .notifications
        .iter()
        .filter(move |n| is_live(n, site_id))
}

/// Announcements addressed to a whole site, newest first. Never fabricated: a
/// site without announcements yields an empty list.
pub fn site_announcements(
    inner: &crate::state::AppStateInner,
    site_id: &str,
) -> SiteAnnouncementList {
    let mut rows: Vec<&Notification> = live_announcements(inner, site_id).collect();
    rows.sort_by_key(|n| std::cmp::Reverse((n.created_at, n.id)));
    let items: Vec<SiteAnnouncementDto> = rows
        .into_iter()
        .map(|n| SiteAnnouncementDto {
            id: n.id,
            title: n.subject.clone(),
            body: n.body.clone(),
            created_at: n.created_at,
            edited_at: n.edited_at,
        })
        .collect();
    SiteAnnouncementList {
        count: items.len(),
        items,
    }
}
