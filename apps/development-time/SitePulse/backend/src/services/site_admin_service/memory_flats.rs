//! Flat lookup of the in-memory registration path.

use super::*;

/// The cached flat being registered: the one in the named block, else the first one with
/// that number whose block the cache cannot resolve.
pub(super) fn find_unit_position(
    inner: &crate::state::AppStateInner,
    site_id: &str,
    block: &str,
    unit_no: i32,
) -> Option<usize> {
    let same_number = |u: &IndependentUnit| {
        (u.site_id == site_id || crate::auth::same_id(&u.site_id, site_id))
            && u.unit_number == unit_no
    };
    // A numeric id with no cached block record names no block.
    let cached_block = |u: &IndependentUnit| {
        inner
            .blocks
            .iter()
            .find(|b| b.id == u.block_id)
            .map(|b| b.block_name.as_str())
            .or_else(|| {
                Some(u.block_id.as_str()).filter(|id| id.chars().any(|c| !c.is_ascii_digit()))
            })
            .map(block_code)
    };
    inner
        .units
        .iter()
        .position(|u| same_number(u) && cached_block(u).as_deref() == Some(block))
        .or_else(|| {
            inner
                .units
                .iter()
                .position(|u| same_number(u) && cached_block(u).is_none())
        })
}
