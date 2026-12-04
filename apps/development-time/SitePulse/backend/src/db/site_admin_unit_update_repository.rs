//! PostgreSQL repository helpers for unit/owner updates, email staging, unit archival, and member updates.

use std::collections::BTreeSet;

use chrono::{DateTime, NaiveDate, Utc};
use deadpool_postgres::{GenericClient, Pool};
use rust_decimal::Decimal;

use crate::db::site_admin_unit_repository::{IssuedTokenMaterial, SiteAdminDbError};
use crate::domain::email::NormalizedEmail;
use crate::domain::unit_state::Command;
use crate::models::UpdateHomeOwnerRequest;

pub struct StagedEmailChange {
    pub user_id: String,
    pub name: String,
    pub old_email: String,
    pub new_email: String,
    pub token: String,
    pub expires_at: DateTime<Utc>,
}

pub struct UpdateUnitDbOutcome {
    pub resolved_unit_id: Option<String>,
    pub email_changes: Vec<StagedEmailChange>,
}

#[allow(clippy::too_many_arguments)]
pub async fn update_home_owner_in_db<V, F>(
    pool: &Pool,
    site_numeric: i64,
    id_numeric: Option<i64>,
    req: &UpdateHomeOwnerRequest,
    login_change_allowed: bool,
    edit_today: NaiveDate,
    validate_email: V,
    mut make_token: F,
) -> Result<UpdateUnitDbOutcome, SiteAdminDbError>
where
    V: Fn(&str) -> Result<(), String>,
    F: FnMut() -> IssuedTokenMaterial,
{
    let mut connection = pool
        .get()
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("Database connection error: {}", e)))?;
    let client = connection
        .transaction()
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("Transaction error: {}", e)))?;
    // Tenant guardrail (RLS, V25).
    crate::db::tx_bind_tenant(&client, site_numeric)
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("Transaction error: {}", e)))?;
    // S7: the route authorizes `:id` as a unit of this site, so it is read as nothing else.
    let unit_row_opt = match id_numeric {
        Some(uid) => client
            .query_opt(
                "SELECT id, block_id, unit_number, floor, owner_person_id, tenant_person_id, house_type FROM units \
                 WHERE id = $1 AND site_id = $2 AND deleted_at IS NULL FOR UPDATE",
                &[&uid, &site_numeric],
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?,
        None => None,
    };
    let u_row = unit_row_opt.ok_or(SiteAdminDbError::UnitNotFound)?;
    let u_id: i64 = u_row.get(0);
    let p_id: Option<i64> = u_row.get(4);
    let t_id: Option<i64> = u_row.get(5);
    let mut email_changes = Vec::new();
    let transition_input = |tenant: Option<i64>, owner: Option<i64>| {
        crate::db::occupancy_repository::TransitionInput {
            effective_date: edit_today,
            today: edit_today,
            tenant_person_id: tenant,
            owner_person_id: owner,
            new_owner_person_id: None,
            notes: None,
        }
    };

    if req.remove_tenant == Some(true) {
        if t_id.is_some() {
            let command = if req.is_resident == Some(true) {
                Command::OwnerTakesBack
            } else {
                Command::MoveOut
            };
            crate::db::occupancy_repository::apply_occupancy_command(
                &client,
                site_numeric,
                u_id,
                command,
                &transition_input(None, p_id),
            )
            .await?;
        }
    } else if let Some(tenant_person_id) = t_id {
        if let Some(ref t_name) = req.tenant_full_name {
            client
                .execute(
                    // person-scope: person — tenant/owner person ids come from the unit row selected with site_id = $2
                    "UPDATE persons SET full_name = $1 WHERE id = $2",
                    &[t_name, &tenant_person_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
        }
        if let Some(ref t_phone) = req.tenant_phone {
            client
                .execute(
                    // person-scope: person — person id from the unit row selected with site_id = $2
                    "UPDATE persons SET phone = $1 WHERE id = $2",
                    &[t_phone, &tenant_person_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
        }
        if let Some(ref t_email) = req.tenant_email {
            stage_person_email_change_in_db(
                &client,
                tenant_person_id,
                t_email,
                site_numeric,
                &mut email_changes,
                login_change_allowed,
                &validate_email,
                &mut make_token,
            )
            .await?;
        }
    } else if let Some(ref t_name) = req.tenant_full_name {
        if !t_name.trim().is_empty() {
            let t_email = NormalizedEmail::normalize(req.tenant_email.as_deref().unwrap_or(""));
            if !t_email.is_empty() {
                validate_email(&t_email).map_err(SiteAdminDbError::Invalid)?;
            }
            let t_phone = req.tenant_phone.clone().unwrap_or_default();
            // S1: reuse a person of this site only; never invent an address.
            let existing = if t_email.is_empty() {
                None
            } else {
                client
                    .query_opt(
                        "SELECT id FROM persons WHERE site_id = $1 AND lower(email) = $2 AND deleted_at IS NULL",
                        &[&site_numeric, &t_email],
                    )
                    .await
                    .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?
            };
            let new_t_id: i64 = match existing {
                Some(row) => row.get(0),
                None => crate::db::person_repository::resolve_new_site_person(
                    &client,
                    t_name,
                    Some(&t_phone),
                    Some(&t_email),
                    "HOME_RESIDENT",
                    site_numeric,
                    true,
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(format!("Failed to save tenant: {}", e)))?,
            };
            let snapshot = crate::db::occupancy_repository::lock_unit_snapshot(
                &client,
                site_numeric,
                u_id,
                edit_today,
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
            let command = if snapshot.state.occupancy
                == crate::domain::unit_state::Occupancy::OwnerOccupied
            {
                Command::OwnerRentsOut
            } else {
                Command::TenantMoveIn
            };
            crate::db::occupancy_repository::apply_occupancy_command(
                &client,
                site_numeric,
                u_id,
                command,
                &transition_input(Some(new_t_id), None),
            )
            .await?;
        }
    }

    if let Some(owner_person_id) = p_id {
        if let Some(ref name) = req.owner_full_name {
            client
                .execute(
                    // person-scope: person — person id from the unit row selected with site_id = $2
                    "UPDATE persons SET full_name = $1 WHERE id = $2",
                    &[name, &owner_person_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
        }
        if let Some(ref phone) = req.phone {
            client
                .execute(
                    // person-scope: person — person id from the unit row selected with site_id = $2
                    "UPDATE persons SET phone = $1 WHERE id = $2",
                    &[phone, &owner_person_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
        }
        if let Some(ref email) = req.email {
            stage_person_email_change_in_db(
                &client,
                owner_person_id,
                email,
                site_numeric,
                &mut email_changes,
                login_change_allowed,
                &validate_email,
                &mut make_token,
            )
            .await?;
        }
    }

    if let Some(ref ht) = req.house_type {
        client
            .execute(
                "UPDATE units SET house_type = $1 WHERE id = $2",
                &[ht, &u_id],
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
    }
    if let Some(dues) = req.monthly_dues {
        let override_val = if dues > Decimal::ZERO {
            Some(dues)
        } else {
            None
        };
        client
            .execute(
                "UPDATE units SET monthly_tariff_override = $1 WHERE id = $2",
                &[&override_val, &u_id],
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
        client
            .execute(
                "UPDATE dues_liabilities SET principal_amount = $1 WHERE unit_id = $2 AND status = 'PENDING'",
                &[&dues, &u_id],
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
    }

    client
        .commit()
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("Transaction commit error: {}", e)))?;
    Ok(UpdateUnitDbOutcome {
        resolved_unit_id: Some(u_id.to_string()),
        email_changes,
    })
}

#[allow(clippy::too_many_arguments)]
async fn stage_person_email_change_in_db<C: GenericClient, V, F>(
    client: &C,
    person_id: i64,
    requested: &str,
    site: i64,
    changes: &mut Vec<StagedEmailChange>,
    login_change_allowed: bool,
    validate_email: &V,
    make_token: &mut F,
) -> Result<(), SiteAdminDbError>
where
    V: Fn(&str) -> Result<(), String>,
    F: FnMut() -> IssuedTokenMaterial,
{
    let new_email = NormalizedEmail::normalize(requested);
    validate_email(&new_email).map_err(SiteAdminDbError::Invalid)?;
    let row = client
        .query_opt(
            "SELECT COALESCE(p.email, ''), p.full_name, u.id, COALESCE(u.email, '') FROM persons p \
             LEFT JOIN users u ON u.person_id = p.id AND u.is_active \
             WHERE p.id = $1 AND (p.site_id = $2 OR p.site_id IS NULL) LIMIT 1",
            &[&person_id, &site],
        )
        .await
        .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?
        .ok_or(SiteAdminDbError::UnitNotFound)?;
    let contact_email: String = row.get(0);
    let name: String = row.get(1);
    let user_id: Option<i64> = row.get(2);
    let login_email: String = row.get(3);
    let current = if login_email.is_empty() {
        contact_email
    } else {
        login_email
    };
    if crate::domain::email::same_email(&current, &new_email) {
        return Ok(());
    }
    let taken_in_site = client
        .query_opt(
            "SELECT 1 FROM persons WHERE site_id = $1 AND lower(email) = $2 AND id <> $3 AND deleted_at IS NULL",
            &[&site, &new_email, &person_id],
        )
        .await
        .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?
        .is_some();
    if taken_in_site {
        return Err(SiteAdminDbError::EmailNotAvailable);
    }
    match user_id {
        None => {
            client
                .execute(
                    // person-scope: person — person_id was resolved within this site above
                    "UPDATE persons SET email = $1 WHERE id = $2",
                    &[&new_email, &person_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
        }
        Some(user_id) => {
            if !login_change_allowed {
                return Err(SiteAdminDbError::LoginChangeNotAllowed);
            }
            let taken = client
                .query_opt(
                    // person-scope: identity — ensures the requested login email is globally available
                    "SELECT 1 FROM users WHERE lower(email) = $1 AND id <> $2 AND is_active",
                    &[&new_email, &user_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?
                .is_some();
            if taken {
                return Err(SiteAdminDbError::EmailNotAvailable);
            }
            let mat = make_token();
            crate::db::activation_repository::tx_store_activation_token(
                client,
                user_id,
                Some(site),
                "EMAIL_CHANGE",
                Some(&new_email),
                &mat.digest,
                mat.expires_at,
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
            changes.push(StagedEmailChange {
                user_id: user_id.to_string(),
                name,
                old_email: current,
                new_email,
                token: mat.token,
                expires_at: mat.expires_at,
            });
        }
    }
    Ok(())
}

pub async fn delete_home_owner_in_db(
    pool: &Pool,
    site_numeric: i64,
    id_numeric: Option<i64>,
    today: NaiveDate,
) -> Result<(), SiteAdminDbError> {
    let mut client = pool
        .get()
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("Database connection error: {}", e)))?;
    let tx = client
        .transaction()
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("Transaction error: {}", e)))?;
    // Tenant guardrail (V21): rows of other sites are invisible from here on.
    crate::db::tx_bind_tenant(&tx, site_numeric)
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("Transaction error: {}", e)))?;

    let unit_row_opt = if let Some(uid) = id_numeric {
        tx.query_opt(
            // S7: the route authorizes `:id` as a unit of this site, so it is read as nothing else.
            "SELECT id, owner_person_id, tenant_person_id FROM units WHERE id = $1 AND site_id = $2 AND deleted_at IS NULL FOR UPDATE",
            &[&uid, &site_numeric],
        )
        .await
        .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?
    } else {
        None
    };

    if let Some(u_row) = unit_row_opt {
        let u_id: i64 = u_row.get(0);
        let related_people = tx
            .query(
                "SELECT person_id FROM (SELECT owner_person_id AS person_id FROM units WHERE id = $1 UNION SELECT tenant_person_id FROM units WHERE id = $1 UNION SELECT person_id FROM unit_occupancies WHERE unit_id = $1 UNION SELECT m.person_id FROM occupancy_members m JOIN unit_occupancies o ON o.id = m.occupancy_id WHERE o.unit_id = $1 UNION SELECT person_id FROM unit_ownerships WHERE unit_id = $1) related WHERE person_id IS NOT NULL",
                &[&u_id],
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
        let person_ids: Vec<i64> = related_people
            .into_iter()
            .map(|row| row.get(0))
            .collect::<BTreeSet<_>>()
            .into_iter()
            .collect();

        let has_history =
            crate::db::unit_repository::tx_unit_has_financial_history(&tx, u_id, today)
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
        if has_history {
            return Err(SiteAdminDbError::UnitHasFinancialHistory);
        }

        crate::db::unit_repository::tx_close_unit_history(&tx, u_id, today)
            .await
            .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
        tx.execute(
            "UPDATE units SET owner_person_id = NULL, tenant_person_id = NULL, deleted_at = CURRENT_TIMESTAMP WHERE id = $1",
            &[&u_id],
        )
        .await
        .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;

        for person_id in person_ids {
            let other_units: i64 = tx
                .query_one(
                    "SELECT COUNT(*) FROM units u WHERE u.deleted_at IS NULL AND (u.owner_person_id = $1 OR u.tenant_person_id = $1 OR EXISTS (SELECT 1 FROM unit_ownerships o WHERE o.unit_id = u.id AND o.person_id = $1 AND o.is_active))",
                    &[&person_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?
                .get(0);
            let other_occ: i64 = tx
                .query_one(
                    "SELECT COUNT(*) FROM unit_occupancies o JOIN units u ON u.id = o.unit_id WHERE o.person_id = $1 AND o.is_active AND o.end_date IS NULL AND u.deleted_at IS NULL",
                    &[&person_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?
                .get(0);
            let other_members: i64 = tx
                .query_one(
                    "SELECT COUNT(*) FROM occupancy_members m JOIN unit_occupancies o ON o.id = m.occupancy_id AND o.is_active AND o.end_date IS NULL JOIN units u ON u.id = o.unit_id AND u.deleted_at IS NULL WHERE m.person_id = $1",
                    &[&person_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?
                .get(0);

            if other_units == 0 && other_occ == 0 && other_members == 0 {
                tx.execute(
                    "UPDATE users SET is_active = false, auth_version = auth_version + 1 WHERE site_id = $1 AND person_id = $2 AND is_active",
                    &[&site_numeric, &person_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
                tx.execute(
                    "UPDATE persons SET deleted_at = now() WHERE site_id = $1 AND id = $2 AND deleted_at IS NULL",
                    &[&site_numeric, &person_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
                tx.execute(
                    "UPDATE auth_sessions SET revoked_at = now() WHERE revoked_at IS NULL AND user_id IN (SELECT id FROM users WHERE site_id = $1 AND person_id = $2)",
                    &[&site_numeric, &person_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
                tx.execute(
                    "UPDATE account_activations SET used_at = now() WHERE used_at IS NULL AND user_id IN (SELECT id FROM users WHERE site_id = $1 AND person_id = $2)",
                    &[&site_numeric, &person_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
            }
        }
    }
    tx.commit()
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("Transaction commit error: {}", e)))?;
    Ok(())
}

pub async fn delete_unit_member_in_db(
    pool: &Pool,
    site_num: i64,
    unit_id_num: i64,
    member_id: Option<i64>,
) -> Result<(), String> {
    let Ok(mut conn) = pool.get().await else {
        return Ok(());
    };
    let Ok(client) = crate::db::begin_tenant_tx(&mut conn, site_num).await else {
        return Ok(());
    };
    client
        .execute(
            "DELETE FROM occupancy_members WHERE id = $1 AND occupancy_id IN (SELECT id FROM unit_occupancies WHERE unit_id = $2)",
            &[&member_id, &unit_id_num],
        )
        .await
        .map_err(|e| e.to_string())?;
    crate::db::responsible_contact_repository::clear_stale_primary_contact(&client, unit_id_num)
        .await
        .map_err(|e| e.to_string())?;
    client.commit().await.map_err(|e| e.to_string())?;
    Ok(())
}

#[allow(clippy::too_many_arguments)]
pub async fn update_unit_member_in_db(
    pool: &Pool,
    site_num: i64,
    unit_id_num: i64,
    member_id: Option<i64>,
    full_name: &str,
    phone: &str,
    email: &str,
    relationship: &str,
) -> Result<(), String> {
    let Ok(mut conn) = pool.get().await else {
        return Ok(());
    };
    let Ok(client) = crate::db::begin_tenant_tx(&mut conn, site_num).await else {
        return Ok(());
    };
    client
        .execute(
            "UPDATE occupancy_members SET full_name = $1, phone = $2, email = $3, relationship = $4 WHERE id = $5 AND occupancy_id IN (SELECT id FROM unit_occupancies WHERE unit_id = $6)",
            &[&full_name, &phone, &email, &relationship, &member_id, &unit_id_num],
        )
        .await
        .map_err(|e| e.to_string())?;
    client.commit().await.map_err(|e| e.to_string())?;
    Ok(())
}
