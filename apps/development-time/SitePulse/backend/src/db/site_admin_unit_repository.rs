//! PostgreSQL repository helpers for unit/owner registration and occupancy provisioning.

use chrono::{DateTime, NaiveDate, Utc};
use deadpool_postgres::{Pool, Transaction};
use rust_decimal::Decimal;

use crate::domain::email::NormalizedEmail;
use crate::domain::household_relationship::{HouseholdRelationship, UNKNOWN_RELATIONSHIP};
use crate::domain::text::block_code;
use crate::domain::unit_state::{self, Command, Ownership};
use crate::models::RegisterHomeOwnerRequest;

/// Repository-level error mapped to `SiteAdminError` in the service layer.
pub enum SiteAdminDbError {
    Invalid(String),
    NotFound(String),
    Conflict(String),
    LoginChangeNotAllowed,
    EmailNotAvailable,
    NoHouseholdToJoin,
    UnitNotFound,
    UnitHasFinancialHistory,
    Occupancy(crate::db::occupancy_repository::OccupancyError),
    Internal(String),
}

impl From<crate::db::occupancy_repository::OccupancyError> for SiteAdminDbError {
    fn from(err: crate::db::occupancy_repository::OccupancyError) -> Self {
        Self::Occupancy(err)
    }
}

/// Token material created by the activation service so DB writes stay atomic.
pub struct IssuedTokenMaterial {
    pub token: String,
    pub digest: String,
    pub expires_at: DateTime<Utc>,
}

pub struct IssuedActivationRecord {
    pub user_id: i64,
    pub name: String,
    pub email: String,
    pub token: String,
    pub expires_at: DateTime<Utc>,
}

/// Marks a registration that comes from an imported file row. Such a row only takes a
/// vacant flat, and the floor and monthly due it gives replace the flat's own.
#[derive(Debug, Clone, Copy)]
pub struct ImportedFlatValues {
    /// The floor, when the file gives one.
    pub floor: Option<i32>,
    /// An earlier row of the same file created the account for this email and name,
    /// so this flat goes to that person (#1817).
    pub same_person: bool,
}

pub struct RegisterUnitDbOutcome {
    pub user_numeric_id: i64,
    pub person_numeric_id: i64,
    pub block_numeric_id: i64,
    pub unit_numeric_id: i64,
    pub floor: i32,
    /// The flat was there before this registration.
    pub flat_existed: bool,
    /// The flat's type and override after the registration.
    pub unit_house_type: Option<String>,
    pub unit_tariff_override: Option<Decimal>,
    pub effective_land_share: i32,
    pub explicit_tenant_pid: Option<i64>,
    pub pending_activations: Vec<IssuedActivationRecord>,
}

#[allow(clippy::too_many_arguments)]
pub async fn register_home_owner_in_db<F>(
    pool: &Pool,
    site_numeric_id: i64,
    request: &RegisterHomeOwnerRequest,
    email_norm: &str,
    formatted_block_name: &str,
    effective_clean_block: &str,
    effective_floor: i32,
    requested_house_type: Option<&str>,
    new_unit_house_type: &str,
    // The override the request asks for, given the type the flat ends up with.
    tariff_override: impl Fn(Option<&str>) -> Option<Decimal> + Send,
    viban: &str,
    requested_land_share: Option<i32>,
    is_tenant: bool,
    is_resident_only: bool,
    has_explicit_tenant: bool,
    registration_today: NaiveDate,
    imported: Option<ImportedFlatValues>,
    mut make_token: F,
) -> Result<RegisterUnitDbOutcome, SiteAdminDbError>
where
    F: FnMut() -> IssuedTokenMaterial,
{
    sitepulse_db::validate_virtual_iban_for_storage(viban)
        .map_err(|error| SiteAdminDbError::Invalid(error.to_string()))?;
    let mut connection = pool
        .get()
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("DB connection error: {}", e)))?;
    // F11: the person, account, block, unit, occupancy and dues are one unit of work.
    let client = connection
        .transaction()
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("Transaction error: {}", e)))?;
    // Tenant guardrail (RLS, V25): the new unit and its dues stay in this site.
    crate::db::tx_bind_tenant(&client, site_numeric_id)
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("Transaction error: {}", e)))?;

    let owner_ref_pid: Option<i64> = match &request.owner {
        Some(reference) => Some(
            crate::db::person_repository::resolve_person_ref(&client, site_numeric_id, reference)
                .await
                .map_err(|e| SiteAdminDbError::Invalid(e.to_string()))?,
        ),
        None => None,
    };

    // person-scope: identity — registration checks if the globally unique email already belongs to this card
    let existing_user = client
        .query_opt(
            "SELECT id, person_id FROM users WHERE LOWER(email) = $1 AND is_active",
            &[&email_norm],
        )
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("DB query error: {}", e)))?;
    let reused_user_id: Option<i64> = match (&existing_user, owner_ref_pid) {
        (Some(row), Some(pid)) if row.get::<_, Option<i64>>(1) == Some(pid) => Some(row.get(0)),
        (Some(row), None) if imported.is_some_and(|values| values.same_person) => Some(row.get(0)),
        (Some(_), _) => return Err(SiteAdminDbError::EmailNotAvailable),
        (None, _) => None,
    };

    // Blocks match as users read them ("B", "B Blok", "b-blok"); among several, the one
    // that holds the flat wins.
    let existing_block: Option<i64> = client
        .query(
            "SELECT b.id, b.block_name FROM blocks b WHERE b.site_id = $1 \
             ORDER BY EXISTS (SELECT 1 FROM units u WHERE u.block_id = b.id AND u.unit_number = $2 AND u.deleted_at IS NULL) DESC, b.id",
            &[&site_numeric_id, &request.unit_no],
        )
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("DB query error: {}", e)))?
        .iter()
        .find(|row| block_code(row.get(1)) == effective_clean_block)
        .map(|row| row.get(0));

    let block_numeric_id: i64 = if let Some(id) = existing_block {
        id
    } else {
        let row = client
            .query_one(
                "INSERT INTO blocks (site_id, block_name, total_floors) VALUES ($1, $2, 10) RETURNING id",
                &[&site_numeric_id, &formatted_block_name],
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(format!("Failed to insert block: {}", e)))?;
        row.get(0)
    };

    let person_type = if request.is_resident {
        "HOME_RESIDENT"
    } else {
        "HOME_OWNER"
    };
    // S1: a person is matched only inside this site.
    let existing_person = client
        .query_opt(
            "SELECT id FROM persons WHERE site_id = $2 AND LOWER(email) = $1 AND deleted_at IS NULL",
            &[&email_norm, &site_numeric_id],
        )
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("DB query error: {}", e)))?;

    let person_numeric_id: i64 = if let Some(pid) = owner_ref_pid {
        pid
    } else if let Some(row) = existing_person {
        row.get(0)
    } else {
        crate::db::person_repository::resolve_new_site_person(
            &client,
            &request.owner_full_name,
            Some(request.phone.as_str()).filter(|phone| !phone.is_empty()),
            Some(email_norm),
            person_type,
            site_numeric_id,
            true,
        )
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("Failed to insert person: {}", e)))?
    };

    let mut pending_activations = Vec::new();
    let user_numeric_id: i64 = if let Some(existing_login) = reused_user_id {
        existing_login
    } else {
        let user_role_str = if is_tenant || is_resident_only {
            "HOME_RESIDENT"
        } else {
            "HOME_OWNER"
        };
        let user_row = client
            .query_one(
                // person-scope: site — registers the owner/resident login for this site
                r#"
                INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
                VALUES ($1, $2, $3, NULL, $4, TRUE)
                RETURNING id
                "#,
                &[&site_numeric_id, &person_numeric_id, &email_norm, &user_role_str],
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(format!("Failed to insert user: {}", e)))?;
        let new_uid: i64 = user_row.get(0);
        let mat = make_token();
        crate::db::activation_repository::tx_store_activation_token(
            &client,
            new_uid,
            Some(site_numeric_id),
            "ACTIVATE",
            None,
            &mat.digest,
            mat.expires_at,
        )
        .await
        .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
        pending_activations.push(IssuedActivationRecord {
            user_id: new_uid,
            name: request.owner_full_name.clone(),
            email: email_norm.to_string(),
            token: mat.token,
            expires_at: mat.expires_at,
        });
        new_uid
    };

    let mut explicit_tenant_person_id: Option<i64> = None;
    let mut explicit_tenant_pid: Option<i64> = None;
    if has_explicit_tenant {
        let t_name = request.tenant_full_name.as_deref().unwrap_or("").trim();
        let t_phone = request.tenant_phone.as_deref().unwrap_or("").trim();
        let t_email_norm =
            NormalizedEmail::normalize(request.tenant_email.as_deref().unwrap_or(""));

        let existing_t_person = if !t_email_norm.is_empty() {
            client
                .query_opt(
                    "SELECT id FROM persons WHERE site_id = $2 AND LOWER(email) = $1 AND deleted_at IS NULL",
                    &[&t_email_norm, &site_numeric_id],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(format!("DB query error: {}", e)))?
        } else {
            None
        };

        let tenant_ref_pid: Option<i64> = match &request.tenant {
            Some(reference) => Some(
                crate::db::person_repository::resolve_person_ref(
                    &client,
                    site_numeric_id,
                    reference,
                )
                .await
                .map_err(|e| SiteAdminDbError::Invalid(e.to_string()))?,
            ),
            None => None,
        };
        let t_pid: i64 = if let Some(pid) = tenant_ref_pid {
            pid
        } else if let Some(row) = existing_t_person {
            row.get(0)
        } else {
            crate::db::person_repository::resolve_new_site_person(
                &client,
                t_name,
                Some(t_phone),
                Some(&t_email_norm),
                "HOME_RESIDENT",
                site_numeric_id,
                true,
            )
            .await
            .map_err(|e| {
                SiteAdminDbError::Internal(format!("Failed to insert tenant person: {}", e))
            })?
        };
        explicit_tenant_person_id = Some(t_pid);
        explicit_tenant_pid = Some(t_pid);

        if !t_email_norm.is_empty() {
            let existing_t_user = client
                .query_opt(
                    // person-scope: identity — registration checks that the email is globally unique
                    "SELECT id FROM users WHERE LOWER(email) = $1 AND is_active",
                    &[&t_email_norm],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(format!("DB query error: {}", e)))?;
            if existing_t_user.is_none() {
                // S2: the tenant gets their own account and their own activation link.
                let tenant_user_id: i64 = client
                    .query_one(
                        // person-scope: site — creates the tenant's login for the caller's site
                        r#"
                        INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password)
                        VALUES ($1, $2, $3, NULL, 'HOME_RESIDENT', TRUE)
                        RETURNING id
                        "#,
                        &[&site_numeric_id, &t_pid, &t_email_norm],
                    )
                    .await
                    .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?
                    .get(0);
                let mat = make_token();
                crate::db::activation_repository::tx_store_activation_token(
                    &client,
                    tenant_user_id,
                    Some(site_numeric_id),
                    "ACTIVATE",
                    None,
                    &mat.digest,
                    mat.expires_at,
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
                pending_activations.push(IssuedActivationRecord {
                    user_id: tenant_user_id,
                    name: t_name.to_string(),
                    email: t_email_norm,
                    token: mat.token,
                    expires_at: mat.expires_at,
                });
            }
        }
    }

    let mut effective_land_share = requested_land_share.unwrap_or(1);
    if requested_land_share.is_none() {
        let typical: Option<i32> = client
            .query_one(
                "SELECT mode() WITHIN GROUP (ORDER BY land_share) FROM units WHERE site_id = $1 AND deleted_at IS NULL",
                &[&site_numeric_id],
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(format!("DB query error: {}", e)))?
            .get(0);
        effective_land_share = typical.unwrap_or(1);
    }

    let existing_unit_opt = client
        .query_opt(
            "SELECT id, owner_person_id, tenant_person_id, house_type, monthly_tariff_override, floor, land_share, deleted_at FROM units WHERE block_id = $1 AND unit_number = $2 FOR UPDATE",
            &[&block_numeric_id, &request.unit_no],
        )
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("DB query error: {}", e)))?;

    // The reference column follows the type text; a type the site has not defined has none.
    let written_house_type = match (requested_house_type, &existing_unit_opt) {
        (Some(name), _) => Some(name),
        (None, None) => Some(new_unit_house_type),
        (None, Some(_)) => None,
    };
    let house_type_id: Option<i64> = match written_house_type {
        Some(name) => client
            .query_opt(
                "SELECT id FROM house_types WHERE site_id = $1 AND LOWER(type_name) = LOWER($2) ORDER BY (type_name = $2) DESC, id LIMIT 1",
                &[&site_numeric_id, &name],
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(format!("DB query error: {}", e)))?
            .map(|row| row.get(0)),
        None => None,
    };

    // An existing flat keeps its floor and share unless the registration changes them.
    let mut floor = effective_floor;
    let mut flat_existed = false;
    if let Some(unit) = existing_unit_opt
        .as_ref()
        .filter(|unit| unit.get::<_, Option<DateTime<Utc>>>("deleted_at").is_none())
    {
        flat_existed = true;
        floor = unit.get("floor");
        effective_land_share = requested_land_share.unwrap_or_else(|| unit.get("land_share"));
        // Checked again under the row lock: an import never replaces anyone.
        if imported.is_some()
            && (unit.get::<_, Option<i64>>("owner_person_id").is_some()
                || unit.get::<_, Option<i64>>("tenant_person_id").is_some())
        {
            return Err(SiteAdminDbError::Conflict(
                "Bu daire zaten kayıtlı.".to_string(),
            ));
        }
    }

    let unit_house_type: Option<String>;
    let unit_tariff_override: Option<Decimal>;
    let unit_numeric_id: i64 = if let Some(existing_unit) = existing_unit_opt {
        let uid: i64 = existing_unit.get("id");
        if is_resident_only {
            insert_resident_member_for_unit(
                &client,
                uid,
                person_numeric_id,
                user_numeric_id,
                &request.owner_full_name,
                &request.phone,
                email_norm,
            )
            .await?;
            unit_house_type = existing_unit.get("house_type");
            unit_tariff_override = existing_unit.get("monthly_tariff_override");
        } else {
            register_occupancy(
                &client,
                site_numeric_id,
                uid,
                registration_today,
                person_numeric_id,
                is_tenant,
                request.is_resident && !has_explicit_tenant,
                explicit_tenant_person_id,
            )
            .await?;
            // An omitted house type keeps the flat's type, reference and override.
            let current: Option<String> = existing_unit.get("house_type");
            let override_amount = tariff_override(requested_house_type.or(current.as_deref()));
            let type_requested = requested_house_type.is_some();
            // A due given by an imported row replaces the override, even with none.
            let replace_override =
                imported.is_some() && request.monthly_dues.is_some_and(|d| d > Decimal::ZERO);
            let imported_floor = imported.and_then(|values| values.floor);
            let row = client
                .query_one(
                    "UPDATE units SET house_type = COALESCE($1, house_type), virtual_iban = COALESCE(virtual_iban, $2), monthly_tariff_override = CASE WHEN $7 THEN $3 ELSE COALESCE($3, monthly_tariff_override) END, house_type_id = CASE WHEN $5 THEN $6 ELSE house_type_id END, floor = COALESCE($8, floor) WHERE id = $4 RETURNING house_type, monthly_tariff_override, floor",
                    &[&requested_house_type, &viban, &override_amount, &uid, &type_requested, &house_type_id, &replace_override, &imported_floor],
                )
                .await
                .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
            unit_house_type = row.get(0);
            unit_tariff_override = row.get(1);
            floor = row.get(2);
        }
        uid
    } else {
        let owner_pid: Option<i64> = None;
        let tenant_pid: Option<i64> = None;
        let occ_status = "VACANT";
        let new_type = requested_house_type.unwrap_or(new_unit_house_type);
        let new_override = tariff_override(Some(new_type));
        let unit_row = client
            .query_one(
                r#"
                INSERT INTO units (block_id, site_id, unit_number, floor, land_share, owner_person_id, tenant_person_id, virtual_iban, house_type, occupancy_status, monthly_tariff_override, house_type_id)
                VALUES ($1, $2, $3, $4, $10, $5, $6, $7, $8, $9, $11, $12)
                ON CONFLICT (block_id, unit_number) DO UPDATE SET
                    deleted_at = NULL,
                    floor = EXCLUDED.floor,
                    owner_person_id = EXCLUDED.owner_person_id,
                    tenant_person_id = EXCLUDED.tenant_person_id,
                    house_type = EXCLUDED.house_type,
                    house_type_id = EXCLUDED.house_type_id,
                    occupancy_status = EXCLUDED.occupancy_status,
                    monthly_tariff_override = COALESCE(EXCLUDED.monthly_tariff_override, units.monthly_tariff_override)
                -- only an archived (soft-deleted) flat is revived; an active one still conflicts
                WHERE units.deleted_at IS NOT NULL
                RETURNING id, house_type, monthly_tariff_override
                "#,
                &[
                    &block_numeric_id,
                    &site_numeric_id,
                    &request.unit_no,
                    &effective_floor,
                    &owner_pid,
                    &tenant_pid,
                    &viban,
                    &new_type,
                    &occ_status,
                    &effective_land_share,
                    &new_override,
                    &house_type_id,
                ],
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(format!("Failed to insert unit: {}", e)))?;
        let uid: i64 = unit_row.get(0);
        unit_house_type = unit_row.get(1);
        unit_tariff_override = unit_row.get(2);
        if is_resident_only {
            insert_resident_member_for_unit(
                &client,
                uid,
                person_numeric_id,
                user_numeric_id,
                &request.owner_full_name,
                &request.phone,
                email_norm,
            )
            .await?;
        } else {
            register_occupancy(
                &client,
                site_numeric_id,
                uid,
                registration_today,
                person_numeric_id,
                is_tenant,
                request.is_resident && !has_explicit_tenant,
                explicit_tenant_person_id,
            )
            .await?;
        }
        uid
    };

    if let Some(share) = requested_land_share {
        client
            .execute(
                "UPDATE units SET land_share = $1 WHERE id = $2",
                &[&share, &unit_numeric_id],
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
    }

    for member in &request.members {
        let relationship =
            HouseholdRelationship::from_input(member.relationship.as_deref().unwrap_or("OTHER"))
                .ok_or_else(|| SiteAdminDbError::Invalid(UNKNOWN_RELATIONSHIP.to_string()))?
                .as_str();
        let member_pid = crate::db::person_repository::resolve_person_ref(
            &client,
            site_numeric_id,
            &member.person,
        )
        .await
        .map_err(|e| SiteAdminDbError::Invalid(e.to_string()))?;
        let joined = client
            .execute(
                // person-scope: person — person id and unit are resolved within the site before the household insert
                r#"
                INSERT INTO occupancy_members (occupancy_id, person_id, full_name, relationship, phone, email, is_emergency_contact)
                SELECT uo.id, p.id, p.full_name, $3, COALESCE(p.phone, ''), COALESCE(p.email, ''), false
                FROM unit_occupancies uo JOIN persons p ON p.id = $2
                WHERE uo.unit_id = $1 AND uo.is_active AND uo.end_date IS NULL
                ORDER BY uo.id DESC LIMIT 1
                ON CONFLICT (occupancy_id, person_id) WHERE person_id IS NOT NULL
                DO UPDATE SET relationship = EXCLUDED.relationship
                "#,
                &[&unit_numeric_id, &member_pid, &relationship],
            )
            .await
            .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
        if joined == 0 {
            return Err(SiteAdminDbError::NoHouseholdToJoin);
        }
    }

    client
        .commit()
        .await
        .map_err(|e| SiteAdminDbError::Internal(format!("Transaction commit error: {}", e)))?;

    Ok(RegisterUnitDbOutcome {
        user_numeric_id,
        person_numeric_id,
        block_numeric_id,
        unit_numeric_id,
        floor,
        flat_existed,
        unit_house_type,
        unit_tariff_override,
        effective_land_share,
        explicit_tenant_pid,
        pending_activations,
    })
}

async fn insert_resident_member_for_unit(
    client: &Transaction<'_>,
    unit_numeric_id: i64,
    person_numeric_id: i64,
    user_numeric_id: i64,
    full_name: &str,
    phone: &str,
    email_norm: &str,
) -> Result<(), SiteAdminDbError> {
    client
        .execute(
            r#"
            INSERT INTO occupancy_members (occupancy_id, person_id, resident_user_id, full_name, relationship, phone, email, is_emergency_contact, created_at)
            SELECT uo.id, $2, $3, $4, 'OTHER', $5, $6, false, CURRENT_TIMESTAMP
            FROM unit_occupancies uo
            WHERE uo.unit_id = $1 AND uo.is_active = true
            "#,
            &[
                &unit_numeric_id,
                &Some(person_numeric_id),
                &Some(user_numeric_id),
                &full_name,
                &phone,
                &email_norm,
            ],
        )
        .await
        .map_err(|e| SiteAdminDbError::Internal(e.to_string()))?;
    Ok(())
}

#[allow(clippy::too_many_arguments)]
async fn register_occupancy(
    tx: &Transaction<'_>,
    site: i64,
    unit: i64,
    today: NaiveDate,
    person: i64,
    is_tenant: bool,
    resides: bool,
    explicit_tenant: Option<i64>,
) -> Result<(), crate::db::occupancy_repository::OccupancyError> {
    use crate::db::occupancy_repository::{self as repo, OccupancyError, TransitionInput};

    let input = |tenant: Option<i64>, owner: Option<i64>| TransitionInput {
        effective_date: today,
        today,
        tenant_person_id: tenant,
        owner_person_id: owner,
        new_owner_person_id: None,
        notes: None,
    };
    if is_tenant {
        repo::apply_occupancy_command(
            tx,
            site,
            unit,
            Command::TenantMoveIn,
            &input(Some(person), None),
        )
        .await?;
        return Ok(());
    }
    let snapshot = repo::lock_unit_snapshot(tx, site, unit, today).await?;
    if !snapshot.is_owner(person) {
        if snapshot.state.ownership == Ownership::Owned {
            return Err(OccupancyError::UnitHasOwner);
        }
        let plan = unit_state::plan(snapshot.state, Command::RegisterOwner { resides })?;
        tx.execute(
            "INSERT INTO unit_ownerships (unit_id, person_id, share_percentage, start_date, is_active) VALUES ($1, $2, 100.00, $3, TRUE)",
            &[&unit, &person, &today],
        )
        .await?;
        repo::execute_plan(
            tx,
            &snapshot,
            plan,
            plan.opens.map(|_| person),
            &input(None, Some(person)),
        )
        .await?;
    }
    if let Some(tenant) = explicit_tenant {
        repo::apply_occupancy_command(
            tx,
            site,
            unit,
            Command::TenantMoveIn,
            &input(Some(tenant), None),
        )
        .await?;
    }
    Ok(())
}
