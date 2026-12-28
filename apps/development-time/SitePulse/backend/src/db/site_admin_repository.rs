//! PostgreSQL repository helpers for site-admin reads, house types, blocks, and unit history.

use std::collections::{HashMap, HashSet};

use deadpool_postgres::Pool;
use rust_decimal::Decimal;

use crate::models::{
    DebtorType, HomeOwnerResponse, HouseTypeTariff, OccupancyHistoryItem, OccupancyStatus,
    UnitMemberDto,
};

pub async fn list_house_types_in_db(
    pool: &Pool,
    site_numeric: i64,
) -> Result<Vec<HouseTypeTariff>, Box<dyn std::error::Error + Send + Sync>> {
    let mut conn = pool.get().await?;
    let client = crate::db::begin_tenant_read(&mut conn, site_numeric).await?;
    let rows = client
        .query(
            "SELECT id, site_id, type_name, dues_amount, description FROM house_types WHERE site_id = $1 ORDER BY dues_amount ASC",
            &[&site_numeric],
        )
        .await?;
    client.commit().await?;
    Ok(rows
        .into_iter()
        .map(|row| {
            let id: i64 = row.get(0);
            let s_id: i64 = row.get(1);
            HouseTypeTariff {
                id: id.to_string(),
                site_id: s_id.to_string(),
                type_name: row.get(2),
                dues_amount: row.get(3),
                description: row.get(4),
            }
        })
        .collect())
}

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum HouseTypeDbError {
    #[error("{0}")]
    Invalid(String),
    #[error("{0}")]
    NotFound(String),
    #[error("{0}")]
    Conflict(String),
    #[error("{0}")]
    Unavailable(String),
}

pub fn duplicate_house_type_message(existing_name: &str, existing_amount: Decimal) -> String {
    format!(
        "'{}' konut tipi zaten ₺{} tutarıyla tanımlı.",
        existing_name,
        crate::services::receipt_document::format_try(existing_amount)
    )
}

pub async fn create_house_type_in_db(
    pool: &Pool,
    site_numeric: i64,
    type_name: &str,
    dues_amount: Decimal,
    description: &Option<String>,
) -> Result<HouseTypeTariff, HouseTypeDbError> {
    let trimmed = type_name.trim();
    let mut conn = pool
        .get()
        .await
        .map_err(|e| HouseTypeDbError::Unavailable(format!("DB connection error: {e}")))?;
    let client = crate::db::begin_tenant_tx(&mut conn, site_numeric)
        .await
        .map_err(|e| HouseTypeDbError::Unavailable(e.to_string()))?;
    if let Some(existing) = client
        .query_opt(
            "SELECT type_name, dues_amount
               FROM house_types
              WHERE site_id = $1 AND LOWER(TRIM(type_name)) = LOWER(TRIM($2))
              LIMIT 1",
            &[&site_numeric, &trimmed],
        )
        .await
        .map_err(|e| HouseTypeDbError::Unavailable(format!("DB query error: {e}")))?
    {
        let existing_name: String = existing.get(0);
        let existing_amount: Decimal = existing.get(1);
        return Err(HouseTypeDbError::Conflict(duplicate_house_type_message(
            &existing_name,
            existing_amount,
        )));
    }
    let row = match client
        .query_one(
            "INSERT INTO house_types (site_id, type_name, dues_amount, description)
             VALUES ($1, $2, $3, $4)
             RETURNING id",
            &[&site_numeric, &trimmed, &dues_amount, description],
        )
        .await
    {
        Ok(row) => row,
        Err(err) if err.code() == Some(&tokio_postgres::error::SqlState::UNIQUE_VIOLATION) => {
            return Err(HouseTypeDbError::Conflict(format!(
                "'{}' konut tipi zaten tanımlı.",
                trimmed
            )));
        }
        Err(err) => {
            return Err(HouseTypeDbError::Unavailable(format!(
                "DB insert error: {err}"
            )));
        }
    };
    let db_id: i64 = row.get(0);
    client
        .commit()
        .await
        .map_err(|e| HouseTypeDbError::Unavailable(e.to_string()))?;
    Ok(HouseTypeTariff {
        id: db_id.to_string(),
        site_id: site_numeric.to_string(),
        type_name: trimmed.to_string(),
        dues_amount,
        description: description.clone(),
    })
}

pub async fn update_house_type_in_db(
    pool: &Pool,
    site_numeric: i64,
    id: &str,
    type_name: &str,
    dues_amount: Decimal,
    description: &Option<String>,
) -> Result<HouseTypeTariff, HouseTypeDbError> {
    let numeric_id = id
        .parse::<i64>()
        .map_err(|_| HouseTypeDbError::Invalid("house type id must be numeric".to_string()))?;
    let trimmed = type_name.trim();
    let mut conn = pool
        .get()
        .await
        .map_err(|e| HouseTypeDbError::Unavailable(format!("DB connection error: {e}")))?;
    let client = crate::db::begin_tenant_tx(&mut conn, site_numeric)
        .await
        .map_err(|e| HouseTypeDbError::Unavailable(e.to_string()))?;
    let existing = client
        .query_opt(
            "SELECT type_name FROM house_types WHERE id = $1 AND site_id = $2 FOR UPDATE",
            &[&numeric_id, &site_numeric],
        )
        .await
        .map_err(|e| HouseTypeDbError::Unavailable(format!("DB query error: {e}")))?
        .ok_or_else(|| HouseTypeDbError::NotFound("Konut tipi bulunamadı.".to_string()))?;
    let old_name: String = existing.get(0);

    if let Some(conflict) = client
        .query_opt(
            "SELECT type_name, dues_amount
               FROM house_types
              WHERE site_id = $1 AND id <> $2 AND LOWER(TRIM(type_name)) = LOWER(TRIM($3))
              LIMIT 1",
            &[&site_numeric, &numeric_id, &trimmed],
        )
        .await
        .map_err(|e| HouseTypeDbError::Unavailable(format!("DB query error: {e}")))?
    {
        let existing_name: String = conflict.get(0);
        let existing_amount: Decimal = conflict.get(1);
        return Err(HouseTypeDbError::Conflict(duplicate_house_type_message(
            &existing_name,
            existing_amount,
        )));
    }

    if let Err(err) = client
        .execute(
            "UPDATE house_types
                SET type_name = $3, dues_amount = $4, description = $5
              WHERE id = $1 AND site_id = $2",
            &[
                &numeric_id,
                &site_numeric,
                &trimmed,
                &dues_amount,
                description,
            ],
        )
        .await
    {
        if err.code() == Some(&tokio_postgres::error::SqlState::UNIQUE_VIOLATION) {
            return Err(HouseTypeDbError::Conflict(format!(
                "'{}' konut tipi zaten tanımlı.",
                trimmed
            )));
        }
        return Err(HouseTypeDbError::Unavailable(format!(
            "DB update error: {err}"
        )));
    }
    if old_name != trimmed {
        client
            .execute(
                "UPDATE units SET house_type = $3 WHERE site_id = $1 AND house_type_id = $2",
                &[&site_numeric, &numeric_id, &trimmed],
            )
            .await
            .map_err(|e| HouseTypeDbError::Unavailable(format!("DB update error: {e}")))?;
    }
    client
        .commit()
        .await
        .map_err(|e| HouseTypeDbError::Unavailable(e.to_string()))?;
    Ok(HouseTypeTariff {
        id: numeric_id.to_string(),
        site_id: site_numeric.to_string(),
        type_name: trimmed.to_string(),
        dues_amount,
        description: description.clone(),
    })
}

pub async fn delete_house_type_in_db(
    pool: &Pool,
    site_numeric: i64,
    id: &str,
) -> Result<(), String> {
    let numeric_id = id
        .parse::<i64>()
        .map_err(|_| "house type id must be numeric".to_string())?;
    let mut conn = pool
        .get()
        .await
        .map_err(|e| format!("DB connection error: {e}"))?;
    let client = crate::db::begin_tenant_tx(&mut conn, site_numeric)
        .await
        .map_err(|e| e.to_string())?;
    client
        .execute(
            "DELETE FROM house_types WHERE id = $1 AND site_id = $2",
            &[&numeric_id, &site_numeric],
        )
        .await
        .map_err(|e| e.to_string())?;
    client.commit().await.map_err(|e| e.to_string())?;
    Ok(())
}

/// Block names are the same block with or without the trailing word "Blok",
/// in any letter case: "A" and "A Blok" must not become two blocks.
pub fn block_name_key(name: &str) -> String {
    let lower = name.trim().to_lowercase();
    match lower.strip_suffix(" blok") {
        Some(short) => short.trim_end().to_string(),
        None => lower,
    }
}

/// The site's block with the same [`block_name_key`] as `block_name`, an exact
/// spelling winning over the other forms.
pub const FIND_BLOCK_SQL: &str = "SELECT id, block_name, total_floors FROM blocks WHERE site_id = $1 \
    AND regexp_replace(LOWER(TRIM(block_name)), '\\s+blok$', '') = regexp_replace(LOWER(TRIM($2)), '\\s+blok$', '') \
    ORDER BY (LOWER(block_name) = LOWER($2)) DESC, id LIMIT 1";

/// Creates the block or updates the matching one; returns its id and stored name.
pub async fn upsert_block_in_db(
    pool: &Pool,
    site_numeric: i64,
    block_name: &str,
    total_floors: i32,
) -> Result<(String, String), String> {
    let mut conn = pool
        .get()
        .await
        .map_err(|e| format!("DB connection error: {}", e))?;
    let client = crate::db::begin_tenant_tx(&mut conn, site_numeric)
        .await
        .map_err(|e| e.to_string())?;
    let existing = client
        .query_opt(FIND_BLOCK_SQL, &[&site_numeric, &block_name])
        .await
        .map_err(|e| format!("DB query error: {}", e))?;

    let block = if let Some(row) = existing {
        let db_id: i64 = row.get(0);
        client
            .execute(
                "UPDATE blocks SET total_floors = $1 WHERE id = $2",
                &[&total_floors, &db_id],
            )
            .await
            .map_err(|e| e.to_string())?;
        (db_id.to_string(), row.get(1))
    } else {
        let row = client
            .query_one(
                "INSERT INTO blocks (site_id, block_name, total_floors) VALUES ($1, $2, $3) RETURNING id",
                &[&site_numeric, &block_name, &total_floors],
            )
            .await
            .map_err(|e| format!("DB insert error: {}", e))?;
        let db_id: i64 = row.get(0);
        (db_id.to_string(), block_name.to_string())
    };
    client.commit().await.map_err(|e| e.to_string())?;
    Ok(block)
}

pub async fn load_home_owners_in_db(
    pool: &Pool,
    site_id: &str,
    site_numeric: i64,
) -> Option<Vec<HomeOwnerResponse>> {
    let mut conn = pool.get().await.ok()?;
    let client = if site_numeric > 0 {
        crate::db::begin_tenant_read(&mut conn, site_numeric)
            .await
            .ok()?
    } else {
        // tenant-guard: platform — empty/non-numeric site_id fallback.
        crate::db::begin_platform_read(&mut conn).await.ok()?
    };
    let mut household_map: HashMap<String, Vec<UnitMemberDto>> = HashMap::new();
    if let Some(m_rows) = crate::db::logged(
        client
            .query(
                r#"
                SELECT uo.unit_id, om.id, om.full_name, om.relationship, COALESCE(om.phone, ''), COALESCE(om.email, ''), (uo.occupancy_type = 'OWNER'), om.occupancy_id, om.person_id
                FROM occupancy_members om
                JOIN unit_occupancies uo ON om.occupancy_id = uo.id
                WHERE uo.is_active = true
                ORDER BY om.id ASC
                "#,
                &[],
            )
            .await,
        "site_admin_service",
    ) {
        for mr in m_rows {
            let u_id = mr.get::<_, i64>(0).to_string();
            household_map.entry(u_id).or_default().push(UnitMemberDto {
                resident_id: mr.get::<_, i64>(1).to_string(),
                full_name: mr.get(2),
                relationship: mr.get(3),
                phone: mr.get(4),
                email: mr.get(5),
                is_owner: mr.get(6),
                occupancy_id: mr.try_get(7).ok().flatten(),
                person_id: mr.try_get(8).ok().flatten(),
                resident_user_id: None,
            });
        }
    }

    let query = r#"
        SELECT
            u.id::text as unit_id,
            u.primary_responsible_contact,
            u.site_id as site_id,
            COALESCE(b.block_name, 'A Blok') as block_name,
            COALESCE(u.unit_number, 0) as unit_number,
            COALESCE(u.floor, 1) as floor,
            COALESCE(po.full_name, '') as full_name,
            COALESCE(po.email, '') as email,
            COALESCE(po.phone, '') as phone,
            COALESCE(u.land_share, 24) as land_share,
            site_share.total as site_land_share,
            u.house_type,
            COALESCE(
                u.monthly_tariff_override,
                (SELECT ht.dues_amount FROM house_types ht WHERE ht.site_id = u.site_id AND LOWER(ht.type_name) = LOWER(u.house_type) LIMIT 1),
                (SELECT principal_amount FROM dues_liabilities WHERE unit_id = u.id ORDER BY id DESC LIMIT 1),
                1400.00
            ) as monthly_dues,
            COALESCE(usr.must_change_password, false) as must_change_password,
            COALESCE(usr.created_at, NOW()) as created_at,
            COALESCE(u.occupancy_status, 'OWNER_OCCUPIED') as occupancy_status,
            pt.full_name as tenant_full_name,
            pt.email as tenant_email,
            pt.phone as tenant_phone,
            u.owner_person_id as owner_person_id,
            u.tenant_person_id as tenant_person_id,
            COALESCE((SELECT SUM(principal_amount + delay_penalty - paid_amount) FROM dues_liabilities WHERE unit_id = u.id AND status NOT IN ('PAID', 'CANCELLED') AND expense_type IS DISTINCT FROM 'CAPITAL_DUES'), 0.00) as operational_dues_balance,
            COALESCE((SELECT SUM(principal_amount + delay_penalty - paid_amount) FROM dues_liabilities WHERE unit_id = u.id AND status NOT IN ('PAID', 'CANCELLED') AND expense_type = 'CAPITAL_DUES'), 0.00) as capital_dues_balance,
            CASE
                WHEN u.tenant_person_id IS NOT NULL THEN false
                ELSE true
            END as is_resident
        FROM units u
        CROSS JOIN (
            SELECT COALESCE(SUM(COALESCE(s.land_share, 24)), 0)::bigint AS total
            FROM units s WHERE s.site_id = $1 AND s.deleted_at IS NULL
        ) site_share
        LEFT JOIN blocks b ON u.block_id = b.id
        LEFT JOIN persons po ON u.owner_person_id = po.id
        LEFT JOIN persons pt ON u.tenant_person_id = pt.id
        LEFT JOIN users usr ON LOWER(usr.email) = LOWER(po.email)
        WHERE u.site_id = $1
        ORDER BY b.block_name, u.unit_number
    "#;
    let rows = crate::db::logged(
        client.query(query, &[&site_numeric]).await,
        "site_admin_service",
    )?;
    if rows.is_empty() {
        return None;
    }
    let mut db_result = Vec::new();
    let mut seen = HashSet::new();
    for r in rows {
        let block_name: String = r.get("block_name");
        let unit_no: i32 = r.get("unit_number");
        let unit_id_val: String = r.get("unit_id");
        if !seen.insert(format!("{}-{}", block_name, unit_no)) {
            continue;
        }
        let land_share_val: i32 = r.get("land_share");
        let site_land_share: i64 = r.get("site_land_share");
        let occ_status: String = r.get("occupancy_status");
        let mut household = household_map.get(&unit_id_val).cloned().unwrap_or_default();
        if household.is_empty() {
            household = household_map
                .get(&unit_no.to_string())
                .cloned()
                .unwrap_or_default();
        }
        if household.is_empty() {
            household = household_map
                .get(&format!("d-{}", unit_no))
                .cloned()
                .unwrap_or_default();
        }
        if household.is_empty() {
            household = household_map
                .get(&format!("unit-{}", unit_no))
                .cloned()
                .unwrap_or_default();
        }
        db_result.push(HomeOwnerResponse {
            primary_responsible: r
                .get::<_, Option<serde_json::Value>>("primary_responsible_contact")
                .and_then(|value| serde_json::from_value(value).ok()),
            unit_id: unit_id_val,
            site_id: site_id.to_string(),
            block: block_name,
            unit_no,
            floor: r.get("floor"),
            owner_full_name: r.get("full_name"),
            email: r.get("email"),
            phone: r.get("phone"),
            land_share: crate::domain::text::land_share_label(land_share_val, site_land_share),
            monthly_dues: r.get("monthly_dues"),
            house_type: r.get("house_type"),
            is_resident: r.get("is_resident"),
            activation: None,
            tenant_activation: None,
            pending_email_changes: Vec::new(),
            warnings: Vec::new(),
            must_change_password: r.get("must_change_password"),
            created_at: r.get("created_at"),
            occupancy_status: Some(OccupancyStatus::from_str_loose(&occ_status)),
            tenant_full_name: r.get("tenant_full_name"),
            tenant_email: r.get("tenant_email"),
            tenant_phone: r.get("tenant_phone"),
            operational_dues_balance: Some(r.get("operational_dues_balance")),
            capital_dues_balance: Some(r.get("capital_dues_balance")),
            advance_balance: None,
            household_residents: household,
            owner_person_id: r.get("owner_person_id"),
            tenant_person_id: r.get("tenant_person_id"),
        });
    }
    Some(db_result)
}

pub async fn get_unit_occupancy_history_in_db(
    pool: &Pool,
    site_num: i64,
    unit_numeric: i64,
) -> Option<Vec<OccupancyHistoryItem>> {
    let mut conn = pool.get().await.ok()?;
    let client = crate::db::begin_tenant_read(&mut conn, site_num)
        .await
        .ok()?;
    // person-scope: person — the unit id is read inside a tenant-bound transaction
    let query = r#"
        SELECT
            uo.id,
            uo.unit_id,
            uo.person_id,
            p.full_name,
            p.phone,
            p.email,
            uo.occupancy_type,
            uo.start_date::text,
            uo.end_date::text,
            uo.is_active,
            uo.exit_balance,
            uo.notes,
            uo.created_at
        FROM unit_occupancies uo
        JOIN persons p ON uo.person_id = p.id
        WHERE uo.unit_id = $1
        ORDER BY uo.start_date DESC, uo.id DESC
    "#;
    let rows = crate::db::logged(
        client.query(query, &[&unit_numeric]).await,
        "site_admin_service",
    )?;
    let items: Vec<_> = rows
        .into_iter()
        .map(|r| OccupancyHistoryItem {
            id: r.get(0),
            unit_id: r.get(1),
            person_id: r.get(2),
            person_name: r.get(3),
            person_phone: r.get(4),
            person_email: r.get(5),
            role: DebtorType::from_str_loose(&r.get::<_, String>(6)),
            start_date: r.get(7),
            end_date: r.get(8),
            is_active: r.get(9),
            exit_balance: r.get(10),
            notes: r.get(11),
            created_at: r.get(12),
        })
        .collect();
    (!items.is_empty()).then_some(items)
}

#[cfg(test)]
mod block_name_tests {
    use super::block_name_key;

    #[test]
    fn a_block_is_the_same_with_or_without_the_word_blok() {
        assert_eq!(block_name_key("A"), block_name_key(" a BLOK "));
        assert_ne!(block_name_key("A"), block_name_key("B Blok"));
        assert_eq!(block_name_key("Blok"), "blok");
    }
}
