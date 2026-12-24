//! Applies a unit's committed parties to the in-memory read model.

use super::*;

impl SiteAdminService {
    /// Makes the cached unit name the persons PostgreSQL holds for it. Login accounts have
    /// their own ids, so a cached account id would be read as some other person.
    ///
    /// The write is already committed, so a failed read is logged, not returned.
    pub(super) async fn mirror_unit_parties(&self, site_numeric_id: i64, unit_numeric_id: i64) {
        let Some(pool) = self.state.pool.as_ref() else {
            return;
        };
        let loaded =
            crate::db::unit_mirror::load_unit_mirror(pool, site_numeric_id, unit_numeric_id).await;
        let mirror = match loaded {
            Ok(Some(mirror)) => mirror,
            Ok(None) => return,
            Err(error) => {
                tracing::error!(
                    %error,
                    unit_id = unit_numeric_id,
                    "Unit parties could not be re-read after the change; restart to resynchronise"
                );
                return;
            }
        };
        let unit_id = unit_numeric_id.to_string();
        let mut inner = self.state.inner.write().await;
        for person in mirror.persons {
            match inner.users.iter().position(|u| u.id == person.id) {
                Some(pos) => inner.users[pos] = person,
                None => inner.users.push(person),
            }
        }
        if let Some(unit) = inner.units.iter_mut().find(|u| u.id == unit_id) {
            let key = |p: i64| format!("person-{p}");
            unit.owner_user_id = mirror.owner_person_id.map(key);
            unit.tenant_user_id = mirror.tenant_person_id.map(key);
        }
        inner.unit_occupancies.insert(unit_id, mirror.occupancies);
    }
}
