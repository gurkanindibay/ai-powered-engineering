//! Person directory, profile, record, import, and card persistence queries.

use chrono::{DateTime, Utc};
use deadpool_postgres::{Pool, Transaction};
use tokio_postgres::error::SqlState;

use crate::domain::{match_reasons, DuplicateReason, PersonApiError, PersonKeys};
use crate::models::{
    ChannelConsent, ContactPreferences, DirectoryPage, LoginState, PersonCard,
    PersonDirectoryError, PersonEligibility, PersonProfile, PersonRecord, PersonRecordError,
    PersonRole, PersonSearchContext, PersonSearchItem, PersonSearchQuery, PersonSearchResponse,
    PersonSummary, PersonUnit, PersonUnitRelation,
};

const CONSENT_CHANNELS: [&str; 4] = ["EMAIL", "SMS", "PUSH", "WHATSAPP"];

// person-scope: site — the shared filter binds p.site_id = $1
const SUMMARY_SELECT: &str = "SELECT p.id, p.full_name, COALESCE(p.email, ''), COALESCE(p.phone, ''), \
     COALESCE(r.derived_role, ''), r.owned_units, r.occupied_units + r.member_units, \
     CASE WHEN usr.id IS NULL THEN 'NONE' \
          WHEN usr.password_hash IS NULL AND usr.google_sub IS NULL THEN 'PENDING' ELSE 'ACTIVE' END \
     FROM persons p JOIN v_person_roles r ON r.person_id = p.id \
     LEFT JOIN users usr ON usr.person_id = p.id AND usr.is_active";

const CARD_SELECT: &str = "SELECT person_id, full_name, email, phone, national_id_masked, version, \
     is_owner, is_owner_occupant, is_tenant, is_member, is_primary_contact, login_state, unit_labels \
     FROM v_person_card";

fn dir_storage(e: impl std::fmt::Display) -> PersonDirectoryError {
    PersonDirectoryError::Storage(e.to_string())
}

fn rec_storage(e: impl std::fmt::Display) -> PersonRecordError {
    PersonRecordError::Storage(e.to_string())
}

fn api_storage(e: impl std::fmt::Display) -> PersonApiError {
    PersonApiError::Storage(e.to_string())
}

fn summary(row: &tokio_postgres::Row) -> PersonSummary {
    let login: String = row.get(7);
    PersonSummary {
        person_id: row.get(0),
        full_name: row.get(1),
        email: row.get(2),
        phone: row.get(3),
        role: row.get(4),
        owned_units: row.get(5),
        occupied_units: row.get(6),
        login: match login.as_str() {
            "PENDING" => LoginState::Pending,
            "ACTIVE" => LoginState::Active,
            _ => LoginState::None,
        },
    }
}

fn card_of(row: &tokio_postgres::Row) -> PersonCard {
    let flags: [(usize, PersonRole); 5] = [
        (6, PersonRole::Owner),
        (7, PersonRole::OccupantOwner),
        (8, PersonRole::Tenant),
        (9, PersonRole::Member),
        (10, PersonRole::PrimaryContact),
    ];
    let roles = flags
        .iter()
        .filter(|(idx, _)| row.get::<_, bool>(*idx))
        .map(|(_, role)| *role)
        .collect();
    let login: String = row.get(11);
    let version: i32 = row.get(5);
    PersonCard {
        person_id: row.get(0),
        full_name: row.get(1),
        email: row.get(2),
        phone: row.get(3),
        masked_national_id: row.get(4),
        roles,
        unit_labels: row.get(12),
        login: if login == "ACTIVE" {
            crate::models::PersonLoginState::Active
        } else {
            crate::models::PersonLoginState::None
        },
        version: i64::from(version),
        allowed_actions: if login == "ACTIVE" {
            vec!["EDIT".to_string(), "REMOVE_LOGIN".to_string()]
        } else {
            vec!["EDIT".to_string(), "OPEN_LOGIN".to_string()]
        },
    }
}

pub async fn fetch_directory_page(
    pool: &Pool,
    site: i64,
    q: &str,
    role: &str,
    login: &str,
    page: i64,
    page_size: i64,
) -> Result<DirectoryPage, PersonDirectoryError> {
    let mut conn = pool.get().await.map_err(dir_storage)?;
    // `v_person_roles` resolves ownership through `units`, a tenant table.
    let client = super::tenant_guard::begin_tenant_read(&mut conn, site)
        .await
        .map_err(dir_storage)?;
    let filter = "WHERE p.site_id = $1 \
         AND ($2 = '' OR strpos(lower(p.full_name), $2) > 0 OR strpos(lower(COALESCE(p.email, '')), $2) > 0 \
              OR strpos(regexp_replace(COALESCE(p.phone, ''), '\\D', '', 'g'), regexp_replace($2, '\\D', '', 'g')) > 0 AND regexp_replace($2, '\\D', '', 'g') <> '') \
         AND ($3 = '' OR r.derived_role = $3) \
         AND ($4 = '' OR (CASE WHEN usr.id IS NULL THEN 'NONE' \
              WHEN usr.password_hash IS NULL AND usr.google_sub IS NULL THEN 'PENDING' ELSE 'ACTIVE' END) = $4)";
    let total: i64 = client
        .query_one(
            &format!(
                // person-scope: site — the shared filter binds p.site_id = $1
                "SELECT count(*) FROM persons p JOIN v_person_roles r ON r.person_id = p.id \
                 LEFT JOIN users usr ON usr.person_id = p.id AND usr.is_active {filter}"
            ),
            &[&site, &q, &role, &login],
        )
        .await
        .map_err(dir_storage)?
        .get(0);
    let offset = (page - 1) * page_size;
    let rows = client
        .query(
            &format!(
                "{SUMMARY_SELECT} {filter} ORDER BY lower(p.full_name), p.id LIMIT $5 OFFSET $6"
            ),
            &[&site, &q, &role, &login, &page_size, &offset],
        )
        .await
        .map_err(dir_storage)?;
    Ok(DirectoryPage {
        items: rows.iter().map(summary).collect(),
        total,
        page,
        page_size,
    })
}

pub async fn fetch_person_profile(
    pool: &Pool,
    site: i64,
    person_id: i64,
) -> Result<PersonProfile, PersonDirectoryError> {
    let mut conn = pool.get().await.map_err(dir_storage)?;
    let client = super::tenant_guard::begin_tenant_read(&mut conn, site)
        .await
        .map_err(dir_storage)?;
    // A merged ID resolves to the card that absorbed it (V34 tombstone).
    let canonical_id: i64 = client
        .query_one(
            "SELECT COALESCE(sp_canonical_person($1), $1)",
            &[&person_id],
        )
        .await
        .map_err(dir_storage)?
        .get(0);
    let person = client
        .query_opt(
            &format!("{SUMMARY_SELECT} WHERE p.id = $1 AND p.site_id = $2"),
            &[&canonical_id, &site],
        )
        .await
        .map_err(dir_storage)?
        .map(|row| summary(&row))
        .ok_or(PersonDirectoryError::NotFound)?;
    let rows = client
        .query(
            "SELECT u.id::text, b.block_name, u.unit_number, rel, start_date, end_date, active FROM ( \
                SELECT o.unit_id, 'OWNER' AS rel, o.start_date, o.end_date, o.is_active AS active \
                  FROM unit_ownerships o WHERE o.person_id = $1 \
                UNION ALL \
                SELECT u.id, 'OWNER', NULL::date, NULL::date, true FROM units u \
                  WHERE u.owner_person_id = $1 AND u.deleted_at IS NULL \
                    AND NOT EXISTS (SELECT 1 FROM unit_ownerships o WHERE o.unit_id = u.id AND o.person_id = $1) \
                UNION ALL \
                SELECT o.unit_id, CASE WHEN o.occupancy_type = 'TENANT' THEN 'TENANT' ELSE 'OCCUPANT_OWNER' END, \
                       o.start_date, o.end_date, o.is_active AND o.end_date IS NULL \
                  FROM unit_occupancies o WHERE o.person_id = $1 \
                UNION ALL \
                SELECT o.unit_id, 'MEMBER', o.start_date, o.end_date, o.is_active AND o.end_date IS NULL \
                  FROM occupancy_members m JOIN unit_occupancies o ON o.id = m.occupancy_id WHERE m.person_id = $1 \
             ) rel_rows JOIN units u ON u.id = rel_rows.unit_id AND u.site_id = $2 \
             JOIN blocks b ON b.id = u.block_id \
             ORDER BY active DESC, start_date DESC NULLS LAST, u.unit_number",
            &[&canonical_id, &site],
        )
        .await
        .map_err(dir_storage)?;
    client.commit().await.map_err(dir_storage)?;
    let units = rows
        .iter()
        .map(|r| PersonUnit {
            unit_id: r.get(0),
            block: r.get(1),
            unit_no: r.get(2),
            relation: r.get(3),
            start_date: r.get(4),
            end_date: r.get(5),
            active: r.get(6),
        })
        .collect();
    drop(conn);
    let record = fetch_person_record(pool, site, canonical_id)
        .await
        .map_err(dir_storage)?;
    Ok(PersonProfile {
        person,
        units,
        record,
    })
}

pub async fn insert_directory_export_audit(
    pool: &Pool,
    request_id: &str,
    actor_id: &str,
    actor_role: &str,
    site: Option<i64>,
    rows: i64,
) -> Result<(), PersonDirectoryError> {
    let client = pool.get().await.map_err(dir_storage)?;
    client
        .execute(
            "INSERT INTO audit_events(request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,outcome,changes) \
             VALUES ($1,'USER',$2,$3,$4,'PERSON_DIRECTORY_EXPORTED','persons','SUCCESS',jsonb_build_object('rows',$5::bigint))",
            &[&request_id, &actor_id, &actor_role, &site, &rows],
        )
        .await
        .map_err(dir_storage)?;
    Ok(())
}

pub async fn fetch_person_record(
    pool: &Pool,
    site: i64,
    person_id: i64,
) -> Result<PersonRecord, PersonRecordError> {
    let mut conn = pool.get().await.map_err(rec_storage)?;
    let client = super::tenant_guard::begin_tenant_read(&mut conn, site)
        .await
        .map_err(rec_storage)?;
    let row = client
        .query_opt(
            "SELECT p.national_id_masked, p.preferred_channel, p.preferred_language, \
                    p.emergency_contact_name, p.emergency_contact_phone, \
                    (SELECT u.id::text FROM users u WHERE u.person_id = p.id AND u.is_active LIMIT 1) \
             FROM persons p WHERE p.id = $1 AND p.site_id = $2 AND p.deleted_at IS NULL",
            &[&person_id, &site],
        )
        .await
        .map_err(rec_storage)?
        .ok_or(PersonRecordError::NotFound)?;
    let user_ref: Option<String> = row.get(5);
    let consents = match user_ref {
        None => Vec::new(),
        Some(user_ref) => {
            let refused: Vec<String> = client
                .query(
                    "SELECT channel FROM communication_consents \
                     WHERE site_id = $1 AND user_ref = $2 AND NOT granted",
                    &[&site, &user_ref],
                )
                .await
                .map_err(rec_storage)?
                .iter()
                .map(|r| r.get(0))
                .collect();
            CONSENT_CHANNELS
                .iter()
                .map(|c| ChannelConsent {
                    channel: (*c).to_string(),
                    granted: !refused.iter().any(|r| r == c),
                })
                .collect()
        }
    };
    Ok(PersonRecord {
        national_id_masked: row.get(0),
        preferences: ContactPreferences {
            preferred_channel: row.get(1),
            preferred_language: row.get(2),
            emergency_contact_name: row.get(3),
            emergency_contact_phone: row.get(4),
        },
        consents,
    })
}

pub async fn set_national_id_in_db(
    pool: &Pool,
    site: i64,
    person_id: i64,
    digits: Option<&str>,
    request_id: &str,
    actor_id: &str,
    actor_role: &str,
) -> Result<Option<String>, PersonRecordError> {
    let mut client = pool.get().await.map_err(rec_storage)?;
    let tx = client.transaction().await.map_err(rec_storage)?;
    super::tenant_guard::tx_bind_tenant(&tx, site)
        .await
        .map_err(rec_storage)?;
    let updated = match digits {
        Some(d) => tx
            .query_opt(
                "UPDATE persons SET national_id = $1 WHERE id = $2 AND site_id = $3 AND deleted_at IS NULL RETURNING national_id_masked",
                &[&d, &person_id, &site],
            )
            .await
            .map_err(|e| {
                if e.code() == Some(&SqlState::UNIQUE_VIOLATION) {
                    PersonRecordError::NationalIdInUse
                } else {
                    rec_storage(e)
                }
            })?,
        None => tx
            .query_opt(
                "UPDATE persons SET national_id_hash = NULL, national_id_masked = NULL \
                 WHERE id = $1 AND site_id = $2 AND deleted_at IS NULL RETURNING national_id_masked",
                &[&person_id, &site],
            )
            .await
            .map_err(rec_storage)?,
    };
    let masked: Option<String> = updated.ok_or(PersonRecordError::NotFound)?.get(0);
    let action = if digits.is_some() {
        "PERSON_NATIONAL_ID_SET"
    } else {
        "PERSON_NATIONAL_ID_CLEARED"
    };
    tx.execute(
        "INSERT INTO audit_events(request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
         VALUES ($1,'USER',$2,$3,$4,$5,'persons',$6,'SUCCESS',jsonb_build_object('person_id',$7::bigint))",
        &[&request_id, &actor_id, &actor_role, &site, &action, &person_id.to_string(), &person_id],
    )
    .await
    .map_err(rec_storage)?;
    tx.commit().await.map_err(rec_storage)?;
    Ok(masked)
}

pub async fn update_contact_preferences_in_db(
    pool: &Pool,
    site: i64,
    person_id: i64,
    p: &ContactPreferences,
) -> Result<(), PersonRecordError> {
    let mut conn = pool.get().await.map_err(rec_storage)?;
    let tx = super::tenant_guard::begin_tenant_tx(&mut conn, site)
        .await
        .map_err(rec_storage)?;
    let changed = tx
        .execute(
            "UPDATE persons SET preferred_channel = $1, preferred_language = $2, \
                    emergency_contact_name = $3, emergency_contact_phone = $4 \
             WHERE id = $5 AND site_id = $6",
            &[
                &p.preferred_channel,
                &p.preferred_language,
                &p.emergency_contact_name,
                &p.emergency_contact_phone,
                &person_id,
                &site,
            ],
        )
        .await
        .map_err(rec_storage)?;
    if changed == 0 {
        return Err(PersonRecordError::NotFound);
    }
    tx.commit().await.map_err(rec_storage)?;
    Ok(())
}

#[allow(clippy::too_many_arguments)]
pub async fn find_duplicate_candidates_in_db(
    pool: &Pool,
    site: i64,
    national_id_digits: Option<&str>,
    full_name: &str,
    email: &str,
    phone: &str,
    exclude_person_id: Option<i64>,
    rank_and_limit: impl Fn(&mut Vec<(i64, Vec<DuplicateReason>)>),
) -> Result<Vec<(PersonSummary, Vec<DuplicateReason>)>, PersonRecordError> {
    let client = pool.get().await.map_err(rec_storage)?;
    let hash: Option<String> = match national_id_digits {
        Some(d) => client
            .query_one(
                "SELECT encode(hmac(convert_to($1, 'UTF8'), (SELECT hmac_key FROM pii_settings), 'sha256'), 'hex')",
                &[&d],
            )
            .await
            .map_err(rec_storage)?
            .get(0),
        None => None,
    };
    let probe = PersonKeys::of(full_name, email, phone, hash);
    let rows = client
        .query(
            "SELECT id, full_name, COALESCE(email, ''), COALESCE(phone, ''), national_id_hash \
             FROM persons WHERE site_id = $1 AND deleted_at IS NULL",
            &[&site],
        )
        .await
        .map_err(rec_storage)?;
    let mut matched: Vec<(i64, Vec<DuplicateReason>)> = rows
        .iter()
        .filter(|r| Some(r.get::<_, i64>(0)) != exclude_person_id)
        .filter_map(|r| {
            let keys = PersonKeys::of(r.get(1), r.get(2), r.get(3), r.get(4));
            let reasons = match_reasons(&keys, &probe);
            (!reasons.is_empty()).then(|| (r.get(0), reasons))
        })
        .collect();
    rank_and_limit(&mut matched);
    let ids: Vec<i64> = matched.iter().map(|(id, _)| *id).collect();
    if ids.is_empty() {
        return Ok(Vec::new());
    }
    let summaries: Vec<PersonSummary> = client
        .query(
            &format!("{SUMMARY_SELECT} WHERE p.id = ANY($1) AND p.site_id = $2"),
            &[&ids, &site],
        )
        .await
        .map_err(rec_storage)?
        .iter()
        .map(summary)
        .collect();
    Ok(matched
        .into_iter()
        .filter_map(|(id, reasons)| {
            let person = summaries.iter().find(|s| s.person_id == id)?.clone();
            Some((person, reasons))
        })
        .collect())
}

/// A unit the site already has, with the people currently on it.
pub struct ImportUnit {
    pub block: String,
    pub unit_no: i32,
    pub owner_name: Option<String>,
    pub owner_email: Option<String>,
    pub tenant_email: Option<String>,
}

pub async fn fetch_import_site_facts(
    pool: &Pool,
    site: i64,
    emails: &[String],
) -> Result<(Vec<ImportUnit>, Vec<String>, Vec<(String, PersonKeys)>), super::base::RepositoryError>
{
    let mut conn = pool.get().await?;
    let client = super::tenant_guard::begin_tenant_read(&mut conn, site).await?;
    let units = client
        .query(
            "SELECT b.block_name, u.unit_number, o.full_name, o.email, t.email \
             FROM units u JOIN blocks b ON b.id = u.block_id \
             LEFT JOIN persons o ON o.id = u.owner_person_id AND o.site_id = u.site_id \
             LEFT JOIN persons t ON t.id = u.tenant_person_id AND t.site_id = u.site_id \
             WHERE u.site_id = $1 AND u.deleted_at IS NULL",
            &[&site],
        )
        .await?
        .iter()
        .map(|r| ImportUnit {
            block: r.get(0),
            unit_no: r.get(1),
            owner_name: r.get(2),
            owner_email: r.get(3),
            tenant_email: r.get(4),
        })
        .collect();
    // person-scope: identity — login emails are unique across the platform, as registration requires.
    let login_emails = client
        .query(
            "SELECT lower(email) FROM users WHERE is_active AND lower(email) = ANY($1)",
            &[&emails],
        )
        .await?
        .iter()
        .map(|r| r.get(0))
        .collect();
    let people = client
        .query(
            "SELECT full_name, COALESCE(email, ''), COALESCE(phone, '') FROM persons WHERE site_id = $1 AND deleted_at IS NULL",
            &[&site],
        )
        .await?
        .iter()
        .map(|r| {
            (
                r.get::<_, String>(0),
                PersonKeys::of(r.get(0), r.get(1), r.get(2), None),
            )
        })
        .collect();
    client.commit().await?;
    Ok((units, login_emails, people))
}

pub async fn record_person_import_audit(
    pool: &Pool,
    request_id: &str,
    actor_id: &str,
    actor_role: &str,
    site: Option<i64>,
    rows: i64,
    created: i64,
) -> Result<(), super::base::RepositoryError> {
    let client = pool.get().await?;
    client
        .execute(
            "INSERT INTO audit_events(request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,outcome,changes) \
             VALUES ($1,'USER',$2,$3,$4,'PERSON_IMPORT_COMMITTED','persons','SUCCESS', \
                     jsonb_build_object('rows',$5::bigint,'created',$6::bigint))",
            &[&request_id, &actor_id, &actor_role, &site, &rows, &created],
        )
        .await?;
    Ok(())
}

#[allow(clippy::too_many_arguments)]
pub async fn search_person_cards(
    pool: &Pool,
    site: i64,
    query: &PersonSearchQuery,
    term: &str,
    digits: &str,
    limit: i64,
    offset: i64,
    eligibility_for: impl Fn(PersonSearchContext, &[String]) -> PersonEligibility,
) -> Result<PersonSearchResponse, PersonApiError> {
    let mut conn = pool.get().await.map_err(api_storage)?;
    let client = super::tenant_guard::begin_tenant_read(&mut conn, site)
        .await
        .map_err(api_storage)?;
    let filter = " WHERE site_id = $1 AND ($2 = '' OR strpos(lower(full_name), $2) > 0 \
         OR strpos(lower(COALESCE(email, '')), $2) > 0 \
         OR ($3 <> '' AND strpos(regexp_replace(COALESCE(phone, ''), '\\D', '', 'g'), $3) > 0))";
    let total: i64 = client
        .query_one(
            &format!("SELECT count(*) FROM v_person_card{filter}"),
            &[&site, &term, &digits],
        )
        .await
        .map_err(api_storage)?
        .get(0);
    let rows = client
        .query(
            &format!(
                "{CARD_SELECT}{filter} ORDER BY lower(full_name), person_id LIMIT $4 OFFSET $5"
            ),
            &[&site, &term, &digits, &limit, &offset],
        )
        .await
        .map_err(api_storage)?;
    let mut relations: std::collections::HashMap<i64, Vec<String>> =
        std::collections::HashMap::new();
    if let Some(raw_unit) = query.unit_id.as_deref().filter(|_| query.context.is_some()) {
        let unit = super::base::parse_id_to_i64(raw_unit)
            .ok_or_else(|| PersonApiError::Validation("Unit reference is not valid.".into()))?;
        let rel_rows = client
            .query(
                "SELECT person_id, relation FROM v_person_unit_relations \
                 WHERE site_id = $1 AND unit_id = $2 AND active",
                &[&site, &unit],
            )
            .await
            .map_err(api_storage)?;
        for row in &rel_rows {
            relations.entry(row.get(0)).or_default().push(row.get(1));
        }
    }
    let items = rows
        .iter()
        .map(card_of)
        .map(|card| {
            let eligibility = query.context.map(|context| {
                let own = relations.get(&card.person_id).cloned().unwrap_or_default();
                eligibility_for(context, &own)
            });
            PersonSearchItem { card, eligibility }
        })
        .collect();
    Ok(PersonSearchResponse {
        items,
        total,
        page: query.page.unwrap_or(1).max(1),
        page_size: limit,
    })
}

pub async fn fetch_person_card(
    pool: &Pool,
    site: i64,
    person_id: i64,
) -> Result<PersonCard, PersonApiError> {
    let mut conn = pool.get().await.map_err(api_storage)?;
    let client = super::tenant_guard::begin_tenant_read(&mut conn, site)
        .await
        .map_err(api_storage)?;
    client
        .query_opt(
            &format!("{CARD_SELECT} WHERE site_id = $1 AND person_id = $2"),
            &[&site, &person_id],
        )
        .await
        .map_err(api_storage)?
        .map(|row| card_of(&row))
        .ok_or(PersonApiError::NotFound)
}

pub async fn fetch_person_unit_relations(
    pool: &Pool,
    site: i64,
    person_id: i64,
) -> Result<Vec<PersonUnitRelation>, PersonApiError> {
    let mut conn = pool.get().await.map_err(api_storage)?;
    let client = super::tenant_guard::begin_tenant_read(&mut conn, site)
        .await
        .map_err(api_storage)?;
    let rows = client
        .query(
            "SELECT unit_id, unit_label, relation, start_date, end_date, active \
             FROM v_person_unit_relations WHERE site_id = $1 AND person_id = $2 \
             ORDER BY active DESC, start_date DESC NULLS LAST",
            &[&site, &person_id],
        )
        .await
        .map_err(api_storage)?;
    Ok(rows
        .iter()
        .map(|row| {
            let relation: String = row.get(2);
            PersonUnitRelation {
                unit_id: row.get::<_, i64>(0).to_string(),
                unit_label: row.get::<_, String>(1).trim().to_string(),
                relation: match relation.as_str() {
                    "OWNER" => PersonRole::Owner,
                    "TENANT" => PersonRole::Tenant,
                    _ => PersonRole::Member,
                },
                start_date: row.get(3),
                end_date: row.get(4),
                active: row.get(5),
            }
        })
        .collect())
}

pub async fn open_person_login_tx(
    pool: &Pool,
    site: i64,
    person_id: i64,
    token_digest: &str,
    expires_at: DateTime<Utc>,
) -> Result<(i64, String, String), PersonApiError> {
    let mut client = pool.get().await.map_err(api_storage)?;
    let tx = client.transaction().await.map_err(api_storage)?;
    super::tenant_guard::tx_bind_tenant(&tx, site)
        .await
        .map_err(api_storage)?;
    let person = tx
        .query_opt(
            "SELECT p.full_name, COALESCE(p.email, ''), \
                    EXISTS (SELECT 1 FROM v_person_roles r WHERE r.person_id = p.id AND r.is_owner) \
             FROM persons p WHERE p.id = $1 AND p.site_id = $2 \
             AND p.deleted_at IS NULL AND p.merged_into_person_id IS NULL FOR UPDATE",
            &[&person_id, &site],
        )
        .await
        .map_err(api_storage)?
        .ok_or(PersonApiError::NotFound)?;
    let (name, email, is_owner): (String, String, bool) =
        (person.get(0), person.get(1), person.get(2));
    if email.trim().is_empty() {
        return Err(PersonApiError::Validation(
            "An email address is required to open a login.".into(),
        ));
    }
    let existing = tx
        .query_opt(
            "SELECT id, role, (password_hash IS NOT NULL OR google_sub IS NOT NULL) \
             FROM users WHERE person_id = $1 AND site_id = $2 AND is_active",
            &[&person_id, &site],
        )
        .await
        .map_err(api_storage)?;
    let user_id: i64 = match existing {
        Some(row) => {
            let role: String = row.get(1);
            let active: bool = row.get(2);
            if active || !matches!(role.as_str(), "HOME_OWNER" | "HOME_RESIDENT") {
                return Err(PersonApiError::LoginAlreadyActive);
            }
            row.get(0)
        }
        None => {
            let role = if is_owner {
                "HOME_OWNER"
            } else {
                "HOME_RESIDENT"
            };
            tx.query_one(
                // person-scope: site — opens the login for the person's site
                "INSERT INTO users (site_id, person_id, email, password_hash, role, must_change_password) \
                 VALUES ($1, $2, $3, NULL, $4, TRUE) RETURNING id",
                &[&site, &person_id, &email, &role],
            )
            .await
            .map_err(|_| {
                PersonApiError::Validation("This email is already used by another login.".into())
            })?
            .get(0)
        }
    };
    tx.execute(
        "UPDATE account_activations SET used_at = now() WHERE user_id = $1 AND purpose = 'ACTIVATE' AND used_at IS NULL",
        &[&user_id],
    )
    .await
    .map_err(api_storage)?;
    tx.execute(
        "INSERT INTO account_activations (token_hash, user_id, site_id, purpose, new_email, expires_at) VALUES ($1, $2, $3, 'ACTIVATE', NULL, $4)",
        &[&token_digest, &user_id, &Some(site), &expires_at],
    )
    .await
    .map_err(api_storage)?;
    tx.commit().await.map_err(api_storage)?;
    Ok((user_id, name, email))
}

pub async fn remove_person_login_tx(
    pool: &Pool,
    site: i64,
    person_id: i64,
) -> Result<(), PersonApiError> {
    let mut client = pool.get().await.map_err(api_storage)?;
    let tx = client.transaction().await.map_err(api_storage)?;
    super::tenant_guard::tx_bind_tenant(&tx, site)
        .await
        .map_err(api_storage)?;
    let ids: Vec<i64> = tx
        .query(
            "UPDATE users SET is_active = false, auth_version = auth_version + 1 \
             WHERE site_id = $1 AND person_id = $2 AND is_active \
             AND role IN ('HOME_OWNER', 'HOME_RESIDENT') RETURNING id",
            &[&site, &person_id],
        )
        .await
        .map_err(api_storage)?
        .iter()
        .map(|r| r.get(0))
        .collect();
    if ids.is_empty() {
        return Err(PersonApiError::NoLogin);
    }
    tx.execute(
        "UPDATE auth_sessions SET revoked_at = now() WHERE revoked_at IS NULL AND user_id = ANY($1)",
        &[&ids],
    )
    .await
    .map_err(api_storage)?;
    tx.execute(
        "UPDATE account_activations SET used_at = now() WHERE used_at IS NULL AND user_id = ANY($1)",
        &[&ids],
    )
    .await
    .map_err(api_storage)?;
    tx.commit().await.map_err(api_storage)
}

pub async fn update_person_in_db(
    tx: &Transaction<'_>,
    site: i64,
    person_id: i64,
    name: Option<&str>,
    phone: Option<&str>,
    email: Option<&str>,
    version: i32,
) -> Result<(), PersonApiError> {
    if let Some(email) = email {
        let taken = tx
            .query_opt(
                "SELECT id FROM persons WHERE site_id = $1 AND lower(email) = lower($2) \
                 AND id <> $3 AND deleted_at IS NULL",
                &[&site, &email, &person_id],
            )
            .await
            .map_err(api_storage)?;
        if let Some(row) = taken {
            return Err(PersonApiError::IdentityTaken(row.get(0)));
        }
    }
    super::person_repository::update_person_contact(
        tx, site, person_id, name, phone, email, version,
    )
    .await
    .map_err(api_storage)?
    .ok_or(PersonApiError::StaleVersion)?;
    Ok(())
}
