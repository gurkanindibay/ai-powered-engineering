//! PostgreSQL persistence for multi-site accountant assignments and per-case contact grants.

use chrono::{DateTime, Utc};
use deadpool_postgres::Pool;

use crate::{
    authorization::SecurityError,
    domain::finance_error::{conflict, invalid, not_found, FinanceError, FinanceResult},
    models::Role,
};

pub struct ContactGrantActor<'a> {
    pub site_id: &'a str,
    pub user_id: &'a str,
    pub role: &'a str,
    pub actor: &'a str,
}

pub struct AccountantRepository<'a> {
    pool: Option<&'a Pool>,
}

impl<'a> AccountantRepository<'a> {
    pub fn for_pool(pool: Option<&'a Pool>) -> Self {
        Self { pool }
    }

    pub fn has_pool(&self) -> bool {
        self.pool.is_some()
    }

    pub async fn assigned_sites_for_user(
        &self,
        user_id: &str,
    ) -> Result<Option<Vec<String>>, SecurityError> {
        let Some(pool) = self.pool else {
            return Ok(None);
        };
        let mut client = pool.get().await.map_err(|_| SecurityError::Unavailable)?;
        let uid =
            crate::db::require_id("user", user_id).map_err(|_| SecurityError::Unauthenticated)?;
        let tx = client
            .transaction()
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        // tenant-guard: platform — resolves all active sites assigned to one user across tenants.
        crate::db::tx_bind_platform(&tx)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        // person-scope: identity — resolves all active sites assigned to the authenticated user.
        let rows = tx
            .query(
                "SELECT DISTINCT s.id::text
                 FROM sites s
                 WHERE s.status IN ('ACTIVE', 'TRIAL')
                   AND s.deleted_at IS NULL
                   AND (
                       EXISTS (
                           SELECT 1 FROM user_site_roles r
                           WHERE r.user_id = $1 AND r.site_id = s.id AND r.role = 'ACCOUNTANT'
                       )
                       OR EXISTS (
                           SELECT 1 FROM users u
                           WHERE u.id = $1 AND u.site_id = s.id AND u.role = 'ACCOUNTANT' AND u.is_active
                       )
                   )
                 ORDER BY s.id::text",
                &[&uid],
            )
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
        Ok(Some(
            rows.into_iter().map(|r| r.get::<_, String>(0)).collect(),
        ))
    }

    pub async fn site_has_accountant(&self, site_id: i64) -> Result<Option<bool>, SecurityError> {
        let Some(pool) = self.pool else {
            return Ok(None);
        };
        let mut client = pool.get().await.map_err(|_| SecurityError::Unavailable)?;
        let tx = client
            .transaction()
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        crate::db::tx_bind_tenant(&tx, site_id)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        let row = tx
            .query_one(
                "SELECT (
                    EXISTS (
                        SELECT 1 FROM users u
                        WHERE u.site_id = $1 AND u.role = 'ACCOUNTANT' AND u.is_active
                    )
                    OR EXISTS (
                        SELECT 1 FROM user_site_roles r
                        JOIN users u ON u.id = r.user_id
                        WHERE r.site_id = $1 AND r.role = 'ACCOUNTANT' AND u.is_active
                    )
                )",
                &[&site_id],
            )
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
        Ok(Some(row.get::<_, bool>(0)))
    }

    pub async fn assign_accountant_site(
        &self,
        user_id: &str,
        site_id: i64,
    ) -> Result<(), SecurityError> {
        let Some(pool) = self.pool else {
            return Ok(());
        };
        let uid = crate::db::require_id("user", user_id).map_err(|_| SecurityError::BadRequest)?;
        let mut client = pool.get().await.map_err(|_| SecurityError::Unavailable)?;
        let tx = client
            .transaction()
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        // tenant-guard: platform — multi-site accountant assignment across sites.
        crate::db::tx_bind_platform(&tx)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        // person-scope: identity — checks target user is an active accountant before assignment.
        let user_ok = tx
            .query_opt(
                "SELECT role FROM users WHERE id = $1 AND is_active",
                &[&uid],
            )
            .await
            .map_err(|_| SecurityError::Unavailable)?
            .ok_or(SecurityError::NotFound)?;
        let role_str: String = user_ok.get(0);
        if role_str != Role::Accountant.as_str() {
            return Err(SecurityError::Conflict);
        }
        let site_ok = tx
            .query_opt(
                "SELECT id FROM sites WHERE id = $1 AND status IN ('ACTIVE', 'TRIAL') AND deleted_at IS NULL",
                &[&site_id],
            )
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        if site_ok.is_none() {
            return Err(SecurityError::NotFound);
        }
        // person-scope: site — inserts the user_site_roles row for the site in $2.
        tx.execute(
            "INSERT INTO user_site_roles (user_id, site_id, role) VALUES ($1, $2, 'ACCOUNTANT') ON CONFLICT DO NOTHING",
            &[&uid, &site_id],
        )
        .await
        .map_err(|_| SecurityError::Unavailable)?;
        tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
        Ok(())
    }

    pub async fn unassign_accountant_site(
        &self,
        user_id: &str,
        site_id: i64,
    ) -> Result<(), SecurityError> {
        let Some(pool) = self.pool else {
            return Ok(());
        };
        let uid = crate::db::require_id("user", user_id).map_err(|_| SecurityError::BadRequest)?;
        let mut client = pool.get().await.map_err(|_| SecurityError::Unavailable)?;
        let tx = client
            .transaction()
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        // tenant-guard: platform — multi-site accountant unassignment.
        crate::db::tx_bind_platform(&tx)
            .await
            .map_err(|_| SecurityError::Unavailable)?;
        tx.execute(
            "DELETE FROM user_site_roles WHERE user_id = $1 AND site_id = $2 AND role = 'ACCOUNTANT'",
            &[&uid, &site_id],
        )
        .await
        .map_err(|_| SecurityError::Unavailable)?;
        tx.commit().await.map_err(|_| SecurityError::Unavailable)?;
        Ok(())
    }

    pub async fn insert_contact_grant(
        &self,
        actor: &ContactGrantActor<'_>,
        case_id: i64,
        accountant_id: &str,
        reason: &str,
        valid_from: DateTime<Utc>,
        expires_at: DateTime<Utc>,
    ) -> FinanceResult<Option<String>> {
        let Some(pool) = self.pool else {
            return Ok(None);
        };
        let sid = actor
            .site_id
            .parse::<i64>()
            .map_err(|_| invalid("Invalid site id"))?;
        let uid = crate::db::require_id("user", accountant_id)
            .map_err(|_| invalid("Invalid accountant user id"))?;
        let mut client = pool
            .get()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let tx = client
            .transaction()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        crate::db::tx_bind_tenant(&tx, sid)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let case_exists = tx
            .query_opt(
                "SELECT id FROM collection_cases WHERE id = $1 AND site_id = $2",
                &[&case_id, &sid],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        if case_exists.is_none() {
            return Err(not_found("Collection case was not found"));
        }
        let assigned = tx
            .query_opt(
                "SELECT u.id FROM users u
                 WHERE u.id = $1 AND u.role = 'ACCOUNTANT' AND u.is_active
                   AND (
                       u.site_id = $2
                       OR EXISTS (
                           SELECT 1 FROM user_site_roles r
                           WHERE r.user_id = u.id AND r.site_id = $2 AND r.role = 'ACCOUNTANT'
                       )
                   )",
                &[&uid, &sid],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        if assigned.is_none() {
            return Err(conflict("Accountant is not assigned to this site"));
        }
        let row = tx
            .query_one(
                "INSERT INTO accountant_contact_grants
                    (site_id, accountant_user_id, collection_case_id, granted_by, reason, valid_from, expires_at)
                 VALUES ($1, $2, $3, $4, $5, $6, $7)
                 RETURNING id::text",
                &[
                    &sid,
                    &uid,
                    &case_id,
                    &actor.actor,
                    &reason,
                    &valid_from,
                    &expires_at,
                ],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let id: String = row.get(0);
        let req_id =
            crate::audit::current_request_id().unwrap_or_else(|| uuid::Uuid::new_v4().to_string());
        tx.execute(
            "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes)
             VALUES ($1,'USER',$2,$3,$4,'ACCOUNTANT_CONTACT_ACCESS_GRANTED','collection_case',$5,'SUCCESS',jsonb_build_object('grant_id',$6::text,'accountant_id',$7::text,'reason',$8::text))",
            &[
                &req_id,
                &actor.user_id,
                &actor.role,
                &sid,
                &case_id.to_string(),
                &id,
                &accountant_id,
                &reason,
            ],
        )
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx.commit()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        Ok(Some(id))
    }

    pub async fn revoke_contact_grant(
        &self,
        actor: &ContactGrantActor<'_>,
        case_id: i64,
        grant_id: &str,
        now: DateTime<Utc>,
    ) -> FinanceResult<bool> {
        let Some(pool) = self.pool else {
            return Ok(false);
        };
        let sid = actor
            .site_id
            .parse::<i64>()
            .map_err(|_| invalid("Invalid site id"))?;
        let gid = grant_id
            .parse::<i64>()
            .map_err(|_| invalid("Invalid grant id"))?;
        let mut client = pool
            .get()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let tx = client
            .transaction()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        crate::db::tx_bind_tenant(&tx, sid)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let updated = tx
            .execute(
                "UPDATE accountant_contact_grants
                 SET revoked_at = $1, revoked_by = $2
                 WHERE id = $3 AND site_id = $4 AND collection_case_id = $5 AND revoked_at IS NULL",
                &[&now, &actor.actor, &gid, &sid, &case_id],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        if updated == 0 {
            return Err(not_found("Contact access grant was not found"));
        }
        let req_id =
            crate::audit::current_request_id().unwrap_or_else(|| uuid::Uuid::new_v4().to_string());
        tx.execute(
            "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes)
             VALUES ($1,'USER',$2,$3,$4,'ACCOUNTANT_CONTACT_ACCESS_REVOKED','collection_case',$5,'SUCCESS',jsonb_build_object('grant_id',$6::text))",
            &[
                &req_id,
                &actor.user_id,
                &actor.role,
                &sid,
                &case_id.to_string(),
                &grant_id,
            ],
        )
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx.commit()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        Ok(true)
    }

    pub async fn list_case_contact_grants(
        &self,
        accountant_id: &str,
        site_id: &str,
        case_id: i64,
    ) -> FinanceResult<Option<Vec<(DateTime<Utc>, DateTime<Utc>, bool)>>> {
        let Some(pool) = self.pool else {
            return Ok(None);
        };
        let sid = site_id
            .parse::<i64>()
            .map_err(|_| invalid("Invalid site id"))?;
        let uid = crate::db::require_id("user", accountant_id)
            .map_err(|_| invalid("Invalid accountant user id"))?;
        let mut client = pool
            .get()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let tx = crate::db::begin_tenant_read(&mut client, sid)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        // person-scope: identity — resolves all active sites assigned to the authenticated user.
        let rows = tx
            .query(
                "SELECT valid_from, expires_at, revoked_at IS NOT NULL AS revoked
                 FROM accountant_contact_grants
                 WHERE site_id = $1 AND accountant_user_id = $2 AND collection_case_id = $3",
                &[&sid, &uid, &case_id],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx.commit()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        Ok(Some(
            rows.into_iter()
                .map(|row| (row.get(0), row.get(1), row.get(2)))
                .collect(),
        ))
    }

    pub async fn case_targets_unit(
        &self,
        site_id: &str,
        unit_id: &str,
        case_id: i64,
    ) -> FinanceResult<Option<bool>> {
        let Some(pool) = self.pool else {
            return Ok(None);
        };
        let sid = site_id
            .parse::<i64>()
            .map_err(|_| invalid("Invalid site id"))?;
        let uid = crate::db::require_id("unit", unit_id).map_err(|_| invalid("Invalid unit id"))?;
        let mut client = pool
            .get()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let tx = crate::db::begin_tenant_read(&mut client, sid)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let row = tx
            .query_opt(
                "SELECT id FROM collection_cases WHERE id = $1 AND site_id = $2 AND unit_id = $3",
                &[&case_id, &sid, &uid],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx.commit()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        Ok(Some(row.is_some()))
    }
}
