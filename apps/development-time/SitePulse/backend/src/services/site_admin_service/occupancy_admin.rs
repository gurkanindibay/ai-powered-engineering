use super::*;

impl SiteAdminService {
    /// T4/T5 move-out through the guarded transition service (STORY-08-07).
    pub async fn move_out_resident(
        &self,
        site_id: &str,
        unit_id: &str,
        req: crate::models::MoveOutResidentRequest,
    ) -> SiteAdminResult<crate::models::OccupancyHistoryItem> {
        if self.state.pool.is_none() {
            return self.move_out_in_memory(unit_id, req).await;
        }
        let request = crate::models::OccupancyTransitionRequest {
            person: None,
            command: crate::domain::unit_state::CommandKind::MoveOut,
            effective_date: parse_effective_date(req.end_date.as_deref())
                .map_err(|e| SiteAdminError::Invalid(e.to_string()))?,
            person_id: None,
            full_name: None,
            phone: None,
            email: None,
            owner_person_id: None,
            notes: req.notes,
        };
        crate::services::occupancy_service::OccupancyService::new(self.state.clone())
            .transition(site_id, unit_id, request)
            .await?
            .closed
            .ok_or_else(|| SiteAdminError::Internal("Move-out closed no occupancy".to_string()))
    }

    /// Demonstration storage (no PostgreSQL): only a tenant can move out.
    async fn move_out_in_memory(
        &self,
        unit_id: &str,
        req: crate::models::MoveOutResidentRequest,
    ) -> SiteAdminResult<crate::models::OccupancyHistoryItem> {
        let unit_numeric = crate::services::occupancy_service::parse_unit_id(unit_id)
            .ok_or_else(|| SiteAdminError::Invalid(format!("Invalid unit ID: {}", unit_id)))?;
        let mut inner = self.state.inner.write().await;
        let unit = inner
            .units
            .iter_mut()
            .find(|u| u.id == unit_id || crate::db::parse_id_to_i64(&u.id) == Some(unit_numeric))
            .ok_or_else(|| SiteAdminError::NotFound(UNIT_NOT_FOUND.to_string()))?;
        let state = crate::domain::unit_state::UnitState::new(
            if unit.owner_user_id.is_some() {
                crate::domain::unit_state::Ownership::Owned
            } else {
                crate::domain::unit_state::Ownership::Unowned
            },
            if unit.tenant_user_id.is_some() {
                crate::domain::unit_state::Occupancy::TenantOccupied
            } else {
                crate::domain::unit_state::Occupancy::Vacant
            },
        );
        crate::domain::unit_state::plan(state, crate::domain::unit_state::Command::MoveOut)
            .map_err(|e| SiteAdminError::Conflict(e.to_string()))?;
        let tenant = unit.tenant_user_id.take();
        let held_key = unit.id.clone();
        for key in [
            unit_numeric.to_string(),
            format!("d-{}", unit_numeric),
            format!("unit-{}", unit_numeric),
            unit_id.to_string(),
        ] {
            inner.unit_members.remove(&key);
        }
        if let Some(person) = tenant.as_deref().and_then(|id| {
            inner
                .users
                .iter()
                .find(|u| u.id == id)
                .and_then(|u| u.person_id)
        }) {
            inner.hold_role_advance(&held_key, &person.to_string(), DebtorType::Tenant.as_str());
        }
        let person_name = tenant
            .as_deref()
            .and_then(|id| inner.users.iter().find(|u| u.id == id))
            .map_or_else(|| "Tenant".to_string(), |u| u.full_name.clone());
        let today = chrono::Utc::now().format("%Y-%m-%d").to_string();
        Ok(crate::models::OccupancyHistoryItem {
            id: 1,
            unit_id: unit_numeric,
            person_id: 1,
            person_name,
            person_phone: None,
            person_email: None,
            role: DebtorType::Tenant,
            start_date: today.clone(),
            end_date: Some(req.end_date.unwrap_or(today)),
            is_active: false,
            exit_balance: Decimal::ZERO,
            notes: req.notes,
            created_at: chrono::Utc::now(),
        })
    }

    /// T2 tenant move-in or T3 owner move-in (STORY-08-06): an owner move-in
    /// names an owner on record and never changes ownership.
    pub async fn move_in_resident(
        &self,
        site_id: &str,
        unit_id: &str,
        req: crate::models::MoveInResidentRequest,
    ) -> SiteAdminResult<crate::models::OccupancyHistoryItem> {
        let request = move_in_request(req).map_err(|e| SiteAdminError::Invalid(e.to_string()))?;
        crate::services::occupancy_service::OccupancyService::new(self.state.clone())
            .transition(site_id, unit_id, request)
            .await?
            .opened
            .ok_or_else(|| SiteAdminError::Internal("Move-in opened no occupancy".to_string()))
    }

    pub async fn get_unit_occupancy_history(
        &self,
        site_id: &str,
        unit_id: &str,
    ) -> SiteAdminResult<Vec<crate::models::OccupancyHistoryItem>> {
        let unit_numeric = crate::db::parse_id_to_i64(unit_id)
            .or_else(|| {
                if unit_id.starts_with("unit-") {
                    unit_id
                        .strip_prefix("unit-")
                        .and_then(|s| s.parse::<i64>().ok())
                } else if unit_id.starts_with("d-") {
                    unit_id
                        .strip_prefix("d-")
                        .and_then(|s| s.parse::<i64>().ok())
                } else {
                    None
                }
            })
            .ok_or_else(|| SiteAdminError::Invalid(format!("Invalid unit ID: {}", unit_id)))?;

        if let Some(ref pool) = self.state.pool {
            let site_num = crate::db::parse_id_to_i64(site_id).unwrap_or(0);
            if let Some(items) = crate::db::site_admin_repository::get_unit_occupancy_history_in_db(
                pool,
                site_num,
                unit_numeric,
            )
            .await
            {
                return Ok(items);
            }
        }

        let inner = self.state.inner.read().await;
        if let Some(items) = inner
            .unit_occupancies
            .get(unit_id)
            .or_else(|| inner.unit_occupancies.get(&unit_numeric.to_string()))
            .or_else(|| {
                inner
                    .unit_occupancies
                    .get(&format!("unit-{}", unit_numeric))
            })
            .or_else(|| inner.unit_occupancies.get(&format!("d-{}", unit_numeric)))
        {
            return Ok(items.clone());
        }
        Ok(Vec::new())
    }
}
