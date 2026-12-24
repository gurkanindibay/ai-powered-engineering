//! Re-reads one unit's parties after a write, so the in-memory read model names the same
//! people a restart would load.

use deadpool_postgres::Pool;

use super::base::DbResult;
use super::sync_loaders_core::{occupancy_item, person_user};
use crate::models::{OccupancyHistoryItem, User};

/// The committed owner, tenant and occupancy history of one unit.
pub struct UnitMirror {
    pub owner_person_id: Option<i64>,
    pub tenant_person_id: Option<i64>,
    /// The owner and tenant as directory entries.
    pub persons: Vec<User>,
    pub occupancies: Vec<OccupancyHistoryItem>,
}

/// Loads the unit of `site_id`, or `None` when that site has no such live unit.
pub async fn load_unit_mirror(
    pool: &Pool,
    site_id: i64,
    unit_id: i64,
) -> DbResult<Option<UnitMirror>> {
    let mut connection = pool.get().await?;
    let tx = super::tenant_guard::begin_tenant_read(&mut connection, site_id).await?;
    let Some(unit) = tx
        .query_opt(
            "SELECT owner_person_id, tenant_person_id FROM units WHERE id = $1 AND site_id = $2 AND deleted_at IS NULL",
            &[&unit_id, &site_id],
        )
        .await?
    else {
        return Ok(None);
    };
    let owner_person_id: Option<i64> = unit.get(0);
    let tenant_person_id: Option<i64> = unit.get(1);
    let ids: Vec<i64> = owner_person_id
        .into_iter()
        .chain(tenant_person_id)
        .collect();
    let persons = tx
        .query(
            // person-scope: site — the unit's own owner and tenant
            "SELECT p.id, p.full_name, p.email, p.phone, COALESCE(r.derived_role, 'HOME_RESIDENT'), COALESCE(p.site_id::text, '') \
             FROM persons p JOIN v_person_roles r ON r.person_id = p.id \
             WHERE p.deleted_at IS NULL AND p.site_id = $1 AND p.id = ANY($2)",
            &[&site_id, &ids],
        )
        .await?
        .iter()
        .map(person_user)
        .collect::<DbResult<Vec<_>>>()?;
    let occupancies = tx
        .query(
            // person-scope: site — the history of one unit of this site
            "SELECT uo.id, uo.unit_id, uo.person_id, p.full_name, p.phone, p.email, \
                    uo.occupancy_type, uo.start_date, uo.end_date, uo.is_active, \
                    COALESCE(uo.exit_balance, 0.00), uo.notes, uo.created_at \
             FROM unit_occupancies uo JOIN persons p ON uo.person_id = p.id \
             JOIN units u ON u.id = uo.unit_id \
             WHERE uo.unit_id = $1 AND u.site_id = $2 ORDER BY uo.start_date ASC",
            &[&unit_id, &site_id],
        )
        .await?
        .iter()
        .map(occupancy_item)
        .collect();
    tx.commit().await?;
    Ok(Some(UnitMirror {
        owner_person_id,
        tenant_person_id,
        persons,
        occupancies,
    }))
}
