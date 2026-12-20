//! Site announcements as residents read them (STORY-01-04, STORY-02-05).

use crate::models::{Notification, SiteAnnouncementDto, SiteAnnouncementList};
use crate::services::finance_common::{find_unit, FinanceResult};
use crate::services::finance_store::FinanceStore;
use crate::state::AppState;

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

/// Announcements addressed to a whole site, newest first. Never fabricated: a
/// site without announcements yields an empty list.
pub fn site_announcements(
    inner: &crate::state::AppStateInner,
    site_id: &str,
) -> SiteAnnouncementList {
    let recipient = format!("site:{}:all", site_id);
    let mut rows: Vec<&Notification> = inner
        .finance
        .notifications
        .iter()
        .filter(|n| {
            crate::auth::same_id(&n.site_id, site_id)
                && n.category == "ANNOUNCEMENT"
                && n.recipient_ref == recipient
        })
        .collect();
    rows.sort_by_key(|n| std::cmp::Reverse((n.created_at, n.id)));
    let items: Vec<SiteAnnouncementDto> = rows
        .into_iter()
        .map(|n| SiteAnnouncementDto {
            id: n.id,
            title: n.subject.clone(),
            body: n.body.clone(),
            created_at: n.created_at,
        })
        .collect();
    SiteAnnouncementList {
        count: items.len(),
        items,
    }
}
