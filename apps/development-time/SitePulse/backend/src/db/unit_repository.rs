use deadpool_postgres::Pool;
use rust_decimal::prelude::ToPrimitive;
use rust_decimal::Decimal;
use tracing::info;

use super::base::{parse_id_to_i64, require_id, DbResult, RepositoryError};
use super::user_repository::save_user;
use crate::domain::virtual_iban::VirtualIbanService;
use crate::models::{CreateUnitsRequest, IndependentUnit, UnitDto, User};

/// Errors returned when adding an existing person card to a unit household.
#[derive(Debug, thiserror::Error)]
pub enum SaveUnitMemberError {
    #[error("{0}")]
    Repo(#[from] RepositoryError),
    #[error("Unit {0} not found")]
    UnitNotFound(String),
    #[error("{NO_CURRENT_OCCUPANT}")]
    NoCurrentOccupant,
    /// Errors from the person-reference path for existing and new cards.
    #[error(transparent)]
    Person(#[from] crate::domain::PersonApiError),
    /// Legacy flat-card creation errors produced by `resolve_new_site_person`.
    #[error(transparent)]
    PersonResolve(#[from] super::person_repository::ResolvePersonError),
}

pub async fn save_unit(
    pool: &Pool,
    unit: &IndependentUnit,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let mut conn = pool.get().await?;
    let id_num = parse_id_to_i64(&unit.id).unwrap_or(unit.unit_number as i64);
    let site_id_num = require_id("entity", &unit.site_id)?;
    let client = super::tenant_guard::begin_tenant_tx(&mut conn, site_id_num).await?;

    // Ensure site exists in PostgreSQL before inserting unit
    let site_exists = client
        .query_opt("SELECT id FROM sites WHERE id = $1", &[&site_id_num])
        .await?
        .is_some();
    if !site_exists {
        let license_end = crate::domain::clock::default_license_end(
            crate::domain::clock::DEFAULT_TIMEZONE.name(),
            crate::e2e_clock::now_utc(),
        );
        client
            .execute(
                r#"
                INSERT INTO sites (id, name, address, slug, status, plan_type, license_end_date)
                VALUES ($1, 'Site', 'Adres', 'site', 'ACTIVE', 'STANDARD', $2)
                ON CONFLICT (id) DO NOTHING
                "#,
                &[&site_id_num, &license_end],
            )
            .await?;
    }

    // Resolve or insert valid block_id for this site
    let block_id_num: i64 = match client
        .query_opt(
            "SELECT id FROM blocks WHERE site_id = $1 AND (block_name ILIKE $2 OR block_name ILIKE $3)",
            &[&site_id_num, &unit.block_id, &format!("{} Blok", unit.block_id)],
        )
        .await?
    {
        Some(r) => r.get(0),
        None => {
            let bname = if unit.block_id.trim().is_empty() {
                "A Blok".to_string()
            } else {
                unit.block_id.clone()
            };
            let r = client
                .query_one(
                    "INSERT INTO blocks (site_id, block_name, total_floors) VALUES ($1, $2, 10) RETURNING id",
                    &[&site_id_num, &bname],
                )
                .await?;
            r.get(0)
        }
    };

    let owner_id_num = unit.owner_user_id.as_deref().and_then(parse_id_to_i64);
    let effective_owner_id = if let Some(oid) = owner_id_num {
        let exists = client
            .query_opt(
                // person-scope: platform — startup sync mirrors the loaded unit's person cards
                "SELECT id FROM persons WHERE id = $1 AND deleted_at IS NULL",
                &[&oid],
            )
            .await?
            .is_some();
        if exists {
            Some(oid)
        } else {
            // person-scope: platform — startup sync mirrors the loaded unit's person cards
            let user_row = client.query_opt("SELECT COALESCE(p.full_name, ''), COALESCE(p.phone, ''), u.email FROM users u LEFT JOIN persons p ON u.person_id = p.id WHERE u.id = $1", &[&oid]).await?;
            if let Some(ur) = user_row {
                let name: String = ur.get(0);
                let phone: Option<String> = ur.get(1);
                let email: String = ur.get(2);
                let ph = phone.unwrap_or_default();
                super::person_repository::ensure_legacy_person(
                    &*client,
                    oid,
                    &name,
                    Some(&ph),
                    &email,
                    "HOME_OWNER",
                )
                .await?;
                Some(oid)
            } else {
                None
            }
        }
    } else {
        None
    };

    let tenant_id_num = unit.tenant_user_id.as_deref().and_then(parse_id_to_i64);
    let effective_tenant_id = if let Some(tid) = tenant_id_num {
        let exists = client
            .query_opt(
                // person-scope: platform — startup sync mirrors the loaded unit's person cards
                "SELECT id FROM persons WHERE id = $1 AND deleted_at IS NULL",
                &[&tid],
            )
            .await?
            .is_some();
        if exists {
            Some(tid)
        } else {
            // person-scope: platform — startup sync mirrors the loaded unit's person cards
            let user_row = client.query_opt("SELECT COALESCE(p.full_name, ''), COALESCE(p.phone, ''), u.email FROM users u LEFT JOIN persons p ON u.person_id = p.id WHERE u.id = $1", &[&tid]).await?;
            if let Some(ur) = user_row {
                let name: String = ur.get(0);
                let phone: Option<String> = ur.get(1);
                let email: String = ur.get(2);
                let ph = phone.unwrap_or_default();
                super::person_repository::ensure_legacy_person(
                    &*client,
                    tid,
                    &name,
                    Some(&ph),
                    &email,
                    "HOME_RESIDENT",
                )
                .await?;
                Some(tid)
            } else {
                None
            }
        }
    } else {
        None
    };

    client
        .execute(
            r#"
            INSERT INTO units (id, block_id, site_id, unit_number, floor, land_share, owner_person_id, tenant_person_id, virtual_iban)
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
            ON CONFLICT (id) DO UPDATE SET
                block_id = EXCLUDED.block_id,
                site_id = EXCLUDED.site_id,
                unit_number = EXCLUDED.unit_number,
                floor = EXCLUDED.floor,
                land_share = EXCLUDED.land_share,
                owner_person_id = EXCLUDED.owner_person_id,
                tenant_person_id = EXCLUDED.tenant_person_id,
                virtual_iban = EXCLUDED.virtual_iban
            "#,
            &[
                &id_num,
                &block_id_num,
                &site_id_num,
                &unit.unit_number,
                &unit.floor,
                &unit.land_share,
                &effective_owner_id,
                &effective_tenant_id,
                &unit.virtual_iban,
            ],
        )
        .await?;
    client.commit().await?;
    info!(
        "Saved unit {} (numeric ID: {}, D:{}) to PostgreSQL units",
        unit.id, id_num, unit.unit_number
    );
    Ok(())
}

/// Raised when a household member is added to a unit without an active occupancy.
pub const NO_CURRENT_OCCUPANT: &str = "Unit has no current occupant";

pub async fn save_unit_member(
    pool: &Pool,
    site_id: &str,
    unit_id: &str,
    full_name: &str,
    relationship: &str,
    phone: &str,
    email: &str,
) -> Result<i64, SaveUnitMemberError> {
    let site = require_id("site", site_id).map_err(RepositoryError::InvalidInput)?;
    let mut connection = pool.get().await.map_err(RepositoryError::from)?;
    let client = super::begin_tenant_tx(&mut connection, site).await?;
    let u_num = require_id("unit", unit_id).map_err(RepositoryError::InvalidInput)?;
    // Serialize occupancy selection and membership creation on the actual unit.
    // NULL-site units are outside the tenant model and intentionally cannot receive members.
    client
        .query_opt(
            "SELECT id FROM units WHERE id=$1 AND site_id=$2 AND deleted_at IS NULL FOR UPDATE",
            &[&u_num, &site],
        )
        .await
        .map_err(RepositoryError::from)?
        .ok_or_else(|| SaveUnitMemberError::UnitNotFound(unit_id.to_string()))?;
    let existing = client.query_opt(
        "SELECT id FROM unit_occupancies WHERE unit_id=$1 AND is_active AND end_date IS NULL ORDER BY id DESC LIMIT 1",
        &[&u_num],
    ).await.map_err(RepositoryError::from)?;
    // Invariant 6 (EPIC-08 §3.4): a member joins the active occupancy; adding
    // one never opens a session, which only a move-in or registration does.
    let occupancy_id: i64 = existing
        .map(|row| row.get(0))
        .ok_or(SaveUnitMemberError::NoCurrentOccupant)?;
    let normalized_email = crate::domain::email::NormalizedEmail::normalize(email);
    // S1: a household member is the unit's site's person; an address is matched only in that site.
    let existing_person = if normalized_email.is_empty() {
        None
    } else {
        client
            .query_opt(
                "SELECT id FROM persons WHERE site_id=$1 AND lower(email)=$2 AND deleted_at IS NULL",
                &[&site, &normalized_email],
            )
            .await
            .map_err(RepositoryError::from)?
    };
    let person_id: i64 = match existing_person {
        Some(row) => row.get(0),
        None => {
            super::person_repository::resolve_new_site_person(
                &client,
                full_name,
                Some(phone),
                (!normalized_email.is_empty()).then_some(normalized_email.as_str()),
                "HOME_RESIDENT",
                site,
                true,
            )
            .await?
        }
    };
    let row = client.query_one(
        "INSERT INTO occupancy_members(occupancy_id,person_id,full_name,relationship,phone,email,is_emergency_contact) VALUES ($1,$2,$3,$4,$5,$6,false) ON CONFLICT(occupancy_id,person_id) WHERE person_id IS NOT NULL DO UPDATE SET full_name=EXCLUDED.full_name,relationship=EXCLUDED.relationship,phone=EXCLUDED.phone,email=EXCLUDED.email RETURNING id",
        &[&occupancy_id,&person_id,&full_name,&relationship,&phone,&normalized_email],
    ).await.map_err(RepositoryError::from)?;
    client.commit().await.map_err(RepositoryError::from)?;

    let member_id: i64 = row.get(0);
    info!(
        "Saved household member #{} for unit {} (occupancy {})",
        member_id, unit_id, occupancy_id
    );
    Ok(member_id)
}

/// A household member added through a [`PersonRef`](crate::models::PersonRef).
pub struct SavedMember {
    pub member_id: i64,
    pub person_id: i64,
    pub full_name: String,
    pub phone: String,
    pub email: String,
}

async fn verify_unit_in_site_for_update(
    tx: &deadpool_postgres::Transaction<'_>,
    site_id: i64,
    unit_id: i64,
) -> Result<bool, RepositoryError> {
    let row = tx
        .query_opt(
            "SELECT 1 FROM units WHERE id=$1 AND site_id=$2 AND deleted_at IS NULL FOR UPDATE",
            &[&unit_id, &site_id],
        )
        .await?;
    Ok(row.is_some())
}

async fn fetch_active_occupancy_id(
    tx: &deadpool_postgres::Transaction<'_>,
    unit_id: i64,
) -> Result<Option<i64>, RepositoryError> {
    let row = tx
        .query_opt(
            "SELECT id FROM unit_occupancies WHERE unit_id=$1 AND is_active AND end_date IS NULL ORDER BY id DESC LIMIT 1",
            &[&unit_id],
        )
        .await?;
    Ok(row.map(|r| r.get(0)))
}

async fn insert_occupancy_member_from_person(
    tx: &deadpool_postgres::Transaction<'_>,
    occupancy_id: i64,
    person_id: i64,
    relationship: &str,
) -> Result<SavedMember, RepositoryError> {
    let card = tx
        .query_one(
            // person-scope: person — person_id is resolved by resolve_person_ref within the unit's site
            "SELECT full_name, COALESCE(phone, ''), COALESCE(email, '') FROM persons WHERE id=$1",
            &[&person_id],
        )
        .await?;
    let (full_name, phone, email): (String, String, String) =
        (card.get(0), card.get(1), card.get(2));
    let row = tx
        .query_one(
            "INSERT INTO occupancy_members(occupancy_id,person_id,full_name,relationship,phone,email,is_emergency_contact) VALUES ($1,$2,$3,$4,$5,$6,false) ON CONFLICT(occupancy_id,person_id) WHERE person_id IS NOT NULL DO UPDATE SET relationship=EXCLUDED.relationship RETURNING id",
            &[&occupancy_id, &person_id, &full_name, &relationship, &phone, &email],
        )
        .await?;
    Ok(SavedMember {
        member_id: row.get(0),
        person_id,
        full_name,
        phone,
        email,
    })
}

/// Adds a household member to the unit's active occupancy, resolving the person
/// by reference in the same transaction. The legacy contact columns of
/// `occupancy_members` are filled from the card until they are dropped.
pub async fn save_unit_member_ref(
    pool: &Pool,
    site_id: &str,
    unit_id: &str,
    person: &crate::models::PersonRef,
    relationship: &str,
) -> Result<SavedMember, SaveUnitMemberError> {
    let site = require_id("entity", site_id).map_err(RepositoryError::InvalidInput)?;
    let u_num = require_id("unit", unit_id).map_err(RepositoryError::InvalidInput)?;
    let mut connection = pool.get().await.map_err(RepositoryError::from)?;
    let tx = super::tenant_guard::begin_tenant_tx(&mut connection, site).await?;
    if !verify_unit_in_site_for_update(&tx, site, u_num).await? {
        return Err(SaveUnitMemberError::UnitNotFound(unit_id.to_string()));
    }
    let occupancy_id = fetch_active_occupancy_id(&tx, u_num)
        .await?
        .ok_or(SaveUnitMemberError::NoCurrentOccupant)?;
    let person_id = super::person_repository::resolve_person_ref(&tx, site, person).await?;
    let saved =
        insert_occupancy_member_from_person(&tx, occupancy_id, person_id, relationship).await?;
    tx.commit().await.map_err(RepositoryError::from)?;
    Ok(saved)
}

pub async fn save_remembered_sender_iban(
    pool: &Pool,
    iban: &str,
    unit_id: &str,
    label: Option<&str>,
    bank_name: Option<&str>,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    // tenant-guard: platform — resolves site_id from units(id) in INSERT.
    let mut conn = pool.get().await?;
    let tx = super::tenant_guard::begin_platform_tx(&mut conn).await?;
    let unit_id_num = require_id("entity", unit_id)?;
    tx.execute(
        r#"
            INSERT INTO unit_sender_ibans (sender_iban, unit_id, site_id, label, bank_name, created_at)
            VALUES ($1, $2, (SELECT site_id FROM units WHERE id = $2), $3, $4, CURRENT_TIMESTAMP)
            ON CONFLICT (unit_id, sender_iban) DO UPDATE SET
                label = EXCLUDED.label,
                bank_name = EXCLUDED.bank_name
            "#,
        &[&iban, &unit_id_num, &label, &bank_name],
    )
    .await?;
    tx.commit().await?;
    info!(
        "Saved remembered sender IBAN {} for unit {} to PostgreSQL",
        iban, unit_id
    );
    Ok(())
}

pub async fn find_unit_for_remembered_sender_iban(
    pool: &Pool,
    iban: &str,
) -> Result<Option<(String, String)>, RepositoryError> {
    let mut connection = pool.get().await?;
    let tx = super::tenant_guard::begin_platform_read(&mut connection).await?;
    let row = tx
        .query_opt(
            "SELECT sib.unit_id, u.site_id FROM unit_sender_ibans sib JOIN units u ON u.id = sib.unit_id WHERE sib.sender_iban = $1",
            &[&iban],
        )
        .await?;
    tx.commit().await?;
    Ok(row.map(|row| {
        let unit_id: i64 = row.get(0);
        let site_id: i64 = row.get(1);
        (unit_id.to_string(), site_id.to_string())
    }))
}

pub async fn list_remembered_sender_ibans_for_unit(
    pool: &Pool,
    site_id: &str,
    unit_id: &str,
) -> Result<Vec<(String, Option<String>, Option<String>)>, RepositoryError> {
    let site_id = require_id("entity", site_id).map_err(RepositoryError::InvalidInput)?;
    let unit_id = require_id("entity", unit_id).map_err(RepositoryError::InvalidInput)?;
    let mut connection = pool.get().await?;
    let tx = super::tenant_guard::begin_tenant_read(&mut connection, site_id).await?;
    let rows = tx
        .query(
            "SELECT sender_iban, label, bank_name FROM unit_sender_ibans WHERE unit_id = $1 ORDER BY sender_iban",
            &[&unit_id],
        )
        .await?;
    tx.commit().await?;
    Ok(rows
        .into_iter()
        .map(|row| (row.get(0), row.get(1), row.get(2)))
        .collect())
}

pub async fn delete_remembered_sender_iban(
    pool: &Pool,
    iban: &str,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    // tenant-guard: platform — keyed by sender_iban.
    let mut conn = pool.get().await?;
    let tx = super::tenant_guard::begin_platform_tx(&mut conn).await?;
    tx.execute(
        "DELETE FROM unit_sender_ibans WHERE sender_iban = $1",
        &[&iban],
    )
    .await?;
    tx.commit().await?;
    info!("Deleted remembered sender IBAN {} from PostgreSQL", iban);
    Ok(())
}

pub async fn save_unit_payer_names(
    pool: &Pool,
    unit_id: &str,
    names: &[String],
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    // tenant-guard: platform — keyed by unit_id.
    let mut conn = pool.get().await?;
    let tx = super::tenant_guard::begin_platform_tx(&mut conn).await?;
    let unit_id_num = require_id("entity", unit_id)?;
    tx.execute(
        "DELETE FROM unit_payer_names WHERE unit_id = $1",
        &[&unit_id_num],
    )
    .await?;
    for name in names {
        tx.execute(
            "INSERT INTO unit_payer_names (unit_id, payer_name) VALUES ($1, $2) ON CONFLICT DO NOTHING",
            &[&unit_id_num, &name],
        )
        .await
        .map_err(|e| e.to_string())?;
    }
    tx.commit().await?;
    info!(
        "Saved {} payer names for unit {} to PostgreSQL",
        names.len(),
        unit_id
    );
    Ok(())
}

/// Options of a title deed transfer (T6, STORY-08-05 and 08-09).
#[derive(Debug, Clone)]
pub struct TitleTransfer<'a> {
    pub unit_id: &'a str,
    pub site_id: &'a str,
    /// Created (with its person) when `buyer_person_id` is not given.
    pub new_user: &'a User,
    pub buyer_person_id: Option<i64>,
    pub new_owner_moves_in: bool,
    pub transfer_date: chrono::NaiveDate,
    pub today: chrono::NaiveDate,
    pub notes: Option<&'a str>,
}

/// The committed effect of a title deed transfer.
#[derive(Debug, Clone)]
pub struct TitleTransferOutcome {
    /// Exit balance of the occupancy session the transfer closed, if any.
    pub exit_balance: Option<Decimal>,
    pub buyer_person_id: i64,
    /// Seller advance now held for each person, in the same order as the owners.
    pub held_advance: Vec<(i64, Decimal)>,
}

/// Closes the old ownership, opens the new one and applies the occupancy
/// effect of the transfer in one transaction (§3.3 T6). Returns the exit
/// balance of the occupancy session the transfer closed, if any.
pub async fn transfer_unit_ownership_db(
    pool: &Pool,
    transfer: &TitleTransfer<'_>,
) -> Result<TitleTransferOutcome, crate::db::occupancy_repository::OccupancyError> {
    use crate::db::occupancy_repository::{self as occupancy, OccupancyError, TransitionInput};
    use crate::domain::unit_state::{self, Command, SessionRole};

    let storage =
        |e: Box<dyn std::error::Error + Send + Sync>| OccupancyError::Storage(e.to_string());
    let unit_id_num =
        require_id("unit", transfer.unit_id).map_err(|_| OccupancyError::UnitNotFound)?;
    let site_id_num =
        require_id("site", transfer.site_id).map_err(|_| OccupancyError::UnitNotFound)?;

    // 1. A new buyer gets an account and a person record first.
    if transfer.buyer_person_id.is_none() {
        save_user(pool, transfer.new_user).await.map_err(storage)?;
    }

    // 2. All ownership and occupancy changes commit together or not at all.
    let mut client = pool
        .get()
        .await
        .map_err(|e| OccupancyError::Storage(e.to_string()))?;
    let tx = client.transaction().await?;
    crate::db::tx_bind_tenant(&tx, site_id_num).await?;
    let snapshot =
        occupancy::lock_unit_snapshot(&tx, site_id_num, unit_id_num, transfer.today).await?;
    let buyer: i64 = match transfer.buyer_person_id {
        Some(person_id) => tx
            .query_opt(
                "SELECT id FROM persons WHERE id = $1 AND site_id = $2 AND deleted_at IS NULL",
                &[&person_id, &site_id_num],
            )
            .await?
            .map(|r| r.get(0))
            .ok_or(OccupancyError::PersonNotFound)?,
        None => tx
            .query_opt(
                // person-scope: identity — the buyer is looked up by email before the person row exists
                "SELECT person_id FROM users WHERE LOWER(email) = $1 AND is_active AND person_id IS NOT NULL",
                &[&crate::domain::email::NormalizedEmail::normalize(
                    &transfer.new_user.email,
                )],
            )
            .await?
            .map(|r| r.get(0))
            .ok_or(OccupancyError::PersonNotFound)?,
    };
    if snapshot.is_owner(buyer) {
        return Err(OccupancyError::BuyerIsOwner);
    }
    let buyer_is_tenant = snapshot
        .session
        .as_ref()
        .is_some_and(|s| s.role == SessionRole::Tenant && s.person_id == buyer);
    let plan = unit_state::plan(
        snapshot.state,
        Command::TitleTransfer {
            buyer_is_tenant,
            new_owner_moves_in: transfer.new_owner_moves_in,
        },
    )?;
    unit_state::validate_effective_date(transfer.transfer_date, transfer.today)?;

    // 3. Close every active ownership; an owner known only from the unit
    //    column (no ownership history) is archived so the history is complete.
    let closed_ownerships = tx
        .execute(
            "UPDATE unit_ownerships SET is_active = false, end_date = $2, start_date = LEAST(start_date, $2) WHERE unit_id = $1 AND is_active = true",
            &[&unit_id_num, &transfer.transfer_date],
        )
        .await?;
    if closed_ownerships == 0 {
        for owner in &snapshot.owners {
            tx.execute(
                r#"
                INSERT INTO unit_ownerships (unit_id, person_id, share_percentage, start_date, end_date, is_active, created_at)
                VALUES ($1, $2, 100.00, LEAST($3::date, $4::date), $4, false, CURRENT_TIMESTAMP)
                ON CONFLICT DO NOTHING
                "#,
                &[&unit_id_num, &owner.person_id, &owner.start_date, &transfer.transfer_date],
            )
            .await?;
        }
    }

    // 4. Open the new ownership (the owner column follows by trigger, V15).
    tx.execute(
        r#"
        INSERT INTO unit_ownerships (unit_id, person_id, share_percentage, start_date, is_active, created_at)
        VALUES ($1, $2, 100.00, $3, true, CURRENT_TIMESTAMP)
        "#,
        &[&unit_id_num, &buyer, &transfer.transfer_date],
    )
    .await?;
    tx.execute(
        "UPDATE units SET owner_person_id = $2 WHERE id = $1",
        &[&unit_id_num, &buyer],
    )
    .await?;

    // 5. Occupancy effect: close the old owner's or the buying tenant's
    //    session, and open the buyer's when they move in.
    let input = TransitionInput {
        effective_date: transfer.transfer_date,
        today: transfer.today,
        tenant_person_id: None,
        owner_person_id: None,
        new_owner_person_id: Some(buyer),
        notes: transfer.notes.map(str::to_string),
    };
    let incoming = plan.opens.map(|_| buyer);
    let outcome = occupancy::execute_plan(&tx, &snapshot, plan, incoming, &input).await?;

    // 6. The seller's owner advance never passes to the buyer: it moves to a
    //    person-scoped hold, per owner on record in proportion to their share.
    let held_advance =
        hold_owner_advance_for_sellers(&tx, unit_id_num, transfer.transfer_date, &snapshot.owners)
            .await?;

    tx.commit().await?;
    info!(
        unit_id = unit_id_num,
        from = %outcome.plan.from.label(),
        to = %outcome.plan.to.label(),
        "Transferred unit ownership in PostgreSQL"
    );
    Ok(TitleTransferOutcome {
        exit_balance: outcome.closed.map(|c| c.exit_balance),
        buyer_person_id: buyer,
        held_advance,
    })
}

/// Moves the unit's OWNER advance to a person-scoped hold for the owners on
/// record and writes both sides to the advance ledger. The role bucket returns
/// to zero, so the buyer starts with no advance of their own.
async fn hold_owner_advance_for_sellers(
    tx: &deadpool_postgres::Transaction<'_>,
    unit_id: i64,
    transfer_date: chrono::NaiveDate,
    owners: &[crate::db::occupancy_repository::OwnerOnRecord],
) -> Result<Vec<(i64, Decimal)>, crate::db::occupancy_repository::OccupancyError> {
    use crate::db::occupancy_repository::OccupancyError;

    let balance: Decimal = tx
        .query_opt(
            "SELECT balance FROM advance_balances
              WHERE unit_id = $1 AND debtor_type = 'OWNER' FOR UPDATE",
            &[&unit_id],
        )
        .await
        .map_err(|e| OccupancyError::Storage(e.to_string()))?
        .map(|row| row.get(0))
        .unwrap_or(Decimal::ZERO);
    if balance <= Decimal::ZERO {
        return Ok(Vec::new());
    }
    if owners.is_empty() {
        return Err(OccupancyError::Storage(
            "The unit has an owner advance but no owner on record to hold it".to_string(),
        ));
    }
    let weights: Vec<u64> = owners
        .iter()
        .map(|owner| {
            (owner.share_percentage * Decimal::ONE_HUNDRED)
                .max(Decimal::ZERO)
                .trunc()
                .to_u64()
                .unwrap_or(0)
        })
        .collect();
    let shares = crate::domain::apportionment::apportion(balance, &weights)
        .map_err(|e| OccupancyError::Storage(e.to_string()))?;
    let mut held = Vec::with_capacity(owners.len());
    for (owner, share) in owners.iter().zip(shares) {
        if share <= Decimal::ZERO {
            continue;
        }
        tx.execute(
            "INSERT INTO person_advance_holds
                 (site_id, unit_id, person_id, debtor_type, balance, updated_at)
             SELECT site_id, id, $2, 'OWNER', $3, CURRENT_TIMESTAMP
               FROM units WHERE id = $1
             ON CONFLICT (unit_id, person_id, debtor_type) DO UPDATE SET
                 balance = person_advance_holds.balance + EXCLUDED.balance,
                 updated_at = CURRENT_TIMESTAMP",
            &[&unit_id, &owner.person_id, &share],
        )
        .await
        .map_err(|e| OccupancyError::Storage(e.to_string()))?;
        tx.execute(
            "INSERT INTO advance_ledger_entries
                 (unit_id, debtor_type, person_id, entry_type, amount, reference_id, description)
             VALUES ($1, 'OWNER', $2, 'TITLE_TRANSFER_HOLD', $3, $4, $5)",
            &[
                &unit_id,
                &owner.person_id,
                &share,
                &format!("TITLE-TRANSFER-{transfer_date}"),
                &format!("Seller's advance held after the title transfer on {transfer_date}"),
            ],
        )
        .await
        .map_err(|e| OccupancyError::Storage(e.to_string()))?;
        held.push((owner.person_id, share));
    }
    tx.execute(
        "UPDATE advance_balances SET balance = balance - $2, updated_at = CURRENT_TIMESTAMP
          WHERE unit_id = $1 AND debtor_type = 'OWNER'",
        &[&unit_id, &balance],
    )
    .await
    .map_err(|e| OccupancyError::Storage(e.to_string()))?;
    tx.execute(
        "INSERT INTO advance_ledger_entries
             (unit_id, debtor_type, entry_type, amount, reference_id, description)
         VALUES ($1, 'OWNER', 'TITLE_TRANSFER_DEBIT', $2, $3, $4)",
        &[
            &unit_id,
            &balance,
            &format!("TITLE-TRANSFER-{transfer_date}"),
            &format!("Seller's advance moved to the sellers' holds on {transfer_date}"),
        ],
    )
    .await
    .map_err(|e| OccupancyError::Storage(e.to_string()))?;
    Ok(held)
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct UnitSummaryDto {
    pub unit_id: String,
    pub site_id: String,
    pub site_name: String,
    pub block: String,
    pub unit_number: i32,
    pub floor: i32,
    pub resident_name: String,
    pub email: String,
    pub virtual_iban: String,
    pub current_debt: String,
    pub advance_balance: String,
}

pub async fn fetch_units_summary_from_db(pool: &Pool) -> DbResult<Vec<UnitSummaryDto>> {
    // tenant-guard: platform — system summary across all sites.
    let mut conn = pool.get().await?;
    let client = super::tenant_guard::begin_platform_read(&mut conn).await?;
    let rows = client
        .query(
            // person-scope: platform — system summary across all sites
            r#"
            SELECT
                u.id::text,
                u.site_id::text,
                s.name as site_name,
                b.block_name,
                u.unit_number,
                u.floor,
                COALESCE(op.full_name, tp.full_name, '') as resident_name,
                COALESCE(op.email, tp.email, '') as email,
                COALESCE(u.virtual_iban, '') as virtual_iban,
                COALESCE(
                    (SELECT SUM(dl.principal_amount + dl.delay_penalty - dl.paid_amount)
                     FROM dues_liabilities dl
                     WHERE dl.unit_id = u.id AND dl.status != 'PAID' AND dl.status != 'CANCELLED'),
                    0.00
                ) as current_debt,
                COALESCE(
                    (SELECT SUM(ab.balance)
                     FROM advance_balances ab
                     WHERE ab.unit_id = u.id),
                    0.00
                ) as advance_balance
            FROM units u
            JOIN sites s ON u.site_id = s.id
            JOIN blocks b ON u.block_id = b.id
            LEFT JOIN persons op ON u.owner_person_id = op.id
            LEFT JOIN persons tp ON u.tenant_person_id = tp.id
            WHERE u.deleted_at IS NULL
            ORDER BY u.site_id, b.block_name, u.unit_number
            "#,
            &[],
        )
        .await?;
    client.commit().await?;

    let mut list = Vec::new();
    for row in rows {
        let unit_id: String = row.get(0);
        let site_id: String = row.get(1);
        let site_name: String = row.get(2);
        let block: String = row.get(3);
        let unit_number: i32 = row.get(4);
        let floor: i32 = row.get(5);
        let resident_name: String = row.get(6);
        let email: String = row.get(7);
        let virtual_iban: String = row.get(8);
        let current_debt: Decimal = row.get(9);
        let advance_balance: Decimal = row.get(10);

        list.push(UnitSummaryDto {
            unit_id,
            site_id,
            site_name,
            block,
            unit_number,
            floor,
            resident_name,
            email,
            virtual_iban,
            current_debt: current_debt.to_string(),
            advance_balance: advance_balance.to_string(),
        });
    }
    Ok(list)
}

pub async fn get_units_for_site_from_db(
    pool: &Pool,
    site_id: &str,
    block_id: Option<&str>,
) -> DbResult<Vec<UnitDto>> {
    let site_numeric = match require_id("entity", site_id) {
        Ok(id) => id,
        Err(_) => return Ok(Vec::new()),
    };

    let mut conn = pool.get().await?;
    let client = super::tenant_guard::begin_tenant_read(&mut conn, site_numeric).await?;
    let query = r#"
        SELECT u.id, u.site_id, u.block_id, b.block_name, u.unit_number, u.floor,
               u.occupancy_status, u.virtual_iban,
               u.owner_person_id, u.tenant_person_id
        FROM units u
        JOIN blocks b ON u.block_id = b.id
        WHERE u.site_id = $1 AND u.deleted_at IS NULL
        ORDER BY b.block_name ASC, u.unit_number ASC
    "#;
    let rows = client.query(query, &[&site_numeric]).await?;
    client.commit().await?;
    let mut list = Vec::new();
    for row in rows {
        let id: i64 = row.get(0);
        let s_id: i64 = row.get(1);
        let blk_id: i64 = row.get(2);
        let blk_name: String = row.get(3);
        let unit_number: i32 = row.get(4);
        let floor: i32 = row.get(5);
        let occ_status: String = row.get(6);
        let viban: Option<String> = row.get(7);
        let owner_pid: Option<i64> = row.get(8);
        let tenant_pid: Option<i64> = row.get(9);

        let clean_block = blk_name
            .trim()
            .trim_end_matches(" Blok")
            .trim_end_matches(" blok")
            .trim_end_matches(" BLOK")
            .trim();
        let label = format!("{}-{:02}", clean_block, unit_number);

        list.push(UnitDto {
            id: id.to_string(),
            site_id: s_id.to_string(),
            block_id: blk_id.to_string(),
            block_name: blk_name,
            unit_number,
            floor,
            label,
            owner_person_id: owner_pid.map(|p| p.to_string()),
            tenant_person_id: tenant_pid.map(|p| p.to_string()),
            virtual_iban: viban,
            occupancy_status: occ_status,
        });
    }
    if let Some(b_id) = block_id {
        list.retain(|u| u.block_id == b_id);
    }
    Ok(list)
}

/// One active unit of the tenant-scoped database inventory. Its `id` is the only
/// unit id that may be stored; in-memory unit ids can differ.
#[derive(Debug, Clone)]
pub struct InventoryUnit {
    pub id: String,
    pub block_id: String,
    pub block_name: String,
    pub unit_number: i32,
    pub floor: i32,
    pub land_share: i32,
}

impl InventoryUnit {
    pub fn label(&self) -> String {
        let block_name = self
            .block_name
            .trim()
            .trim_end_matches(" Blok")
            .trim_end_matches(" blok")
            .trim_end_matches(" BLOK")
            .trim();
        format!("{block_name} Blok D:{}", self.unit_number)
    }
}

/// Reads the active units using the same tenant-scoped DB inventory used by
/// unit-facing APIs.
pub async fn site_unit_inventory_from_db(
    pool: &Pool,
    site_id: &str,
) -> DbResult<Vec<InventoryUnit>> {
    let site_num = crate::db::require_id("site", site_id)?;
    let mut client = pool.get().await?;
    let tx = crate::db::tenant_guard::begin_tenant_read(&mut client, site_num).await?;
    let rows = tx
        .query(
            r#"
            SELECT u.id, u.block_id, b.block_name, u.unit_number, u.floor, u.land_share
            FROM units u
            JOIN blocks b ON b.id = u.block_id
            WHERE u.site_id = $1 AND u.deleted_at IS NULL
            ORDER BY u.id
            "#,
            &[&site_num],
        )
        .await?;
    let units = rows
        .iter()
        .map(|row| InventoryUnit {
            id: row.get::<_, i64>("id").to_string(),
            block_id: row.get::<_, i64>("block_id").to_string(),
            block_name: row.get("block_name"),
            unit_number: row.get("unit_number"),
            floor: row.get("floor"),
            land_share: row.get("land_share"),
        })
        .collect();
    tx.commit().await?;
    Ok(units)
}

/// Canonical active unit ids of a site when PostgreSQL is enabled, `None` otherwise. In-memory
/// unit lists can hold stale rows, so callers that write unit-owned rows filter by this set.
pub async fn canonical_unit_ids(
    pool: Option<&Pool>,
    site_id: &str,
) -> DbResult<Option<std::collections::HashSet<String>>> {
    match pool {
        Some(pool) => Ok(Some(
            site_unit_inventory_from_db(pool, site_id)
                .await?
                .into_iter()
                .map(|unit| unit.id)
                .collect(),
        )),
        None => Ok(None),
    }
}

pub async fn create_units_in_db(
    pool: &Pool,
    site_id: &str,
    req: &CreateUnitsRequest,
    unit_numbers: &[i32],
) -> DbResult<Vec<UnitDto>> {
    let site_numeric = require_id("entity", site_id)?;
    let land_share = req.land_share.unwrap_or(1).max(1);
    let block_name_trimmed = req.block_name.trim();

    let mut client = pool.get().await?;
    let tx = client.transaction().await?;
    super::tx_bind_tenant(&tx, site_numeric).await?;

    let existing_block_opt = tx
        .query_opt(
            super::site_admin_repository::FIND_BLOCK_SQL,
            &[&site_numeric, &block_name_trimmed],
        )
        .await?;

    let (block_numeric_id, db_block_name, block_total_floors): (i64, String, i32) = if let Some(
        row,
    ) =
        existing_block_opt
    {
        (row.get(0), row.get(1), row.get(2))
    } else {
        let new_block_row = tx
                .query_one(
                    "INSERT INTO blocks (site_id, block_name, total_floors) VALUES ($1, $2, 10) RETURNING id, block_name, total_floors",
                    &[&site_numeric, &block_name_trimmed],
                )
                .await?;
        (
            new_block_row.get(0),
            new_block_row.get(1),
            new_block_row.get(2),
        )
    };

    let block_id_str = block_numeric_id.to_string();
    let actual_block_name = db_block_name;

    // Check if any unit already exists in this block (including soft-deleted units)
    let existing_rows = tx
        .query(
            "SELECT unit_number FROM units WHERE block_id = $1 AND unit_number = ANY($2) ORDER BY unit_number",
            &[&block_numeric_id, &unit_numbers],
        )
        .await?;
    if !existing_rows.is_empty() {
        let existing_nums: Vec<i32> = existing_rows.iter().map(|r| r.get(0)).collect();
        return Err(format!(
            "Units already exist in block {}: {:?}",
            actual_block_name, existing_nums
        )
        .into());
    }

    // Resolve house_type_id if house_type matches a registered house_type for this site
    let house_type_id_opt: Option<i64> = if let Some(ref ht_name) = req.house_type {
        tx.query_opt(
            "SELECT id FROM house_types WHERE site_id = $1 AND (type_name = $2 OR LOWER(type_name) = LOWER($2)) LIMIT 1",
            &[&site_numeric, ht_name],
        )
        .await?
        .map(|r| r.get(0))
    } else {
        None
    };

    let mut result_dtos = Vec::new();
    let batch_len = unit_numbers.len();
    for (idx, unit_no) in unit_numbers.iter().enumerate() {
        let floor = req.floor.unwrap_or_else(|| {
            crate::domain::assign_batch_unit_floor(idx, batch_len, block_total_floors)
        });
        let clean_block = actual_block_name
            .trim()
            .trim_end_matches(" Blok")
            .trim_end_matches(" blok")
            .trim_end_matches(" BLOK")
            .trim();
        let label = format!("{}-{:02}", clean_block, unit_no);
        let viban =
            VirtualIbanService::generate_virtual_iban("00205", site_id, clean_block, *unit_no).ok();

        let unit_row = tx
            .query_one(
                r#"
                INSERT INTO units (block_id, site_id, unit_number, floor, land_share, occupancy_status, virtual_iban, house_type, house_type_id)
                VALUES ($1, $2, $3, $4, $5, 'VACANT', $6, $7, $8)
                RETURNING id, owner_person_id, tenant_person_id, occupancy_status, virtual_iban
                "#,
                &[
                    &block_numeric_id,
                    &site_numeric,
                    unit_no,
                    &floor,
                    &land_share,
                    &viban,
                    &req.house_type,
                    &house_type_id_opt,
                ],
            )
            .await?;

        let unit_db_id: i64 = unit_row.get(0);
        let owner_pid: Option<i64> = unit_row.get(1);
        let tenant_pid: Option<i64> = unit_row.get(2);
        let occ_status: String = unit_row.get(3);
        let final_viban: Option<String> = unit_row.get(4);

        result_dtos.push(UnitDto {
            id: unit_db_id.to_string(),
            site_id: site_id.to_string(),
            block_id: block_id_str.clone(),
            block_name: actual_block_name.clone(),
            unit_number: *unit_no,
            floor,
            label,
            owner_person_id: owner_pid.map(|p| p.to_string()),
            tenant_person_id: tenant_pid.map(|p| p.to_string()),
            virtual_iban: final_viban,
            occupancy_status: occ_status,
        });
    }

    tx.commit().await?;
    Ok(result_dtos)
}

/// Whether a unit has financial history that forbids archiving it: any
/// payment, receipt or advance movement, or a non-cancelled due that is paid
/// or already matured on `today`, the site-local date from the injected clock
/// (never the database session's UTC `CURRENT_DATE`).
pub async fn tx_unit_has_financial_history(
    tx: &deadpool_postgres::Transaction<'_>,
    unit_id: i64,
    today: chrono::NaiveDate,
) -> DbResult<bool> {
    let row = tx
        .query_one(
            r#"
            SELECT EXISTS (SELECT 1 FROM payment_entries WHERE unit_id = $1)
                OR EXISTS (SELECT 1 FROM payment_receipts WHERE unit_id = $1)
                OR EXISTS (SELECT 1 FROM advance_ledger_entries WHERE unit_id = $1)
                OR EXISTS (SELECT 1 FROM dues_liabilities WHERE unit_id = $1 AND status <> 'CANCELLED'
                           AND (paid_amount > 0 OR status = 'PAID' OR due_date < $2))
            "#,
            &[&unit_id, &today],
        )
        .await?;
    Ok(row.get(0))
}

/// Archives a unit's open history: cancels its untouched open dues and closes
/// the active occupancy and ownership rows on `today`, the site-local date
/// (an end date never precedes the row's start date).
pub async fn tx_close_unit_history(
    tx: &deadpool_postgres::Transaction<'_>,
    unit_id: i64,
    today: chrono::NaiveDate,
) -> DbResult<()> {
    tx.execute(
        "UPDATE dues_liabilities SET status = 'CANCELLED' WHERE unit_id = $1 AND status IN ('PENDING', 'OVERDUE') AND paid_amount = 0",
        &[&unit_id],
    )
    .await?;
    tx.execute(
        "UPDATE unit_occupancies SET is_active = FALSE, end_date = GREATEST(start_date, $2) WHERE unit_id = $1 AND is_active = TRUE",
        &[&unit_id, &today],
    )
    .await?;
    tx.execute(
        "UPDATE unit_ownerships SET is_active = FALSE, end_date = GREATEST(start_date, $2) WHERE unit_id = $1 AND is_active = TRUE",
        &[&unit_id, &today],
    )
    .await?;
    Ok(())
}
