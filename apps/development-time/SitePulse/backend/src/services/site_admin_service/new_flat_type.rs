//! Which house type, and so which dues, a flat created by a registration gets.

use rust_decimal::Decimal;

use super::{SiteAdminError, SiteAdminResult};
use crate::services::unit_store::UnitStore;
use crate::services::SiteAdminService;

/// Type given to a flat that this registration creates without one.
pub(super) const DEFAULT_NEW_UNIT_HOUSE_TYPE: &str = "2+1";

/// The type a flat added to `block` takes: the most common one in that block,
/// else the most common one on the site. The fixed default is only for a site
/// that has no typed flat at all.
pub(super) fn block_house_type(
    inner: &crate::state::AppStateInner,
    site_id: &str,
    block: &str,
) -> String {
    let code = crate::domain::text::block_code(block);
    let most_common = |same_block_only: bool| {
        let mut counts = std::collections::BTreeMap::<&str, usize>::new();
        for unit in &inner.units {
            if !crate::auth::same_id(&unit.site_id, site_id)
                || (same_block_only
                    && crate::domain::text::block_code(&inner.block_label(&unit.block_id)) != code)
            {
                continue;
            }
            if let Some(name) = unit.house_type.as_deref().filter(|n| !n.is_empty()) {
                *counts.entry(name).or_default() += 1;
            }
        }
        counts
            .into_iter()
            .max_by_key(|(_, count)| *count)
            .map(|(name, _)| name.to_string())
    };
    most_common(true)
        .or_else(|| most_common(false))
        .unwrap_or_else(|| DEFAULT_NEW_UNIT_HOUSE_TYPE.to_string())
}

impl SiteAdminService {
    /// Type and monthly tariff an imported row gives a flat it has to create.
    /// The tariff is `None` when the site defines none for the type.
    pub(crate) async fn imported_flat_terms(
        &self,
        site_id: &str,
        block: &str,
    ) -> SiteAdminResult<(String, Option<Decimal>)> {
        let house_type = block_house_type(&*self.state.inner.read().await, site_id, block);
        let dues = crate::services::unit_store::unit_store(&self.state)
            .get_house_types_for_site(site_id)
            .await
            .map_err(|error| SiteAdminError::Internal(error.to_string()))?
            .into_iter()
            .find(|t| t.type_name.eq_ignore_ascii_case(&house_type))
            .map(|t| t.dues_amount);
        Ok((house_type, dues))
    }
}
