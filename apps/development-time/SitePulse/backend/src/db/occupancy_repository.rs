//! Executes unit state transitions (EPIC-08 §3.3, STORY-08-06..10).
//!
//! Every move-in, move-out, compound move, owner registration and title transfer
//! runs here, inside the caller's transaction with the unit row locked. The
//! precondition is checked against the source-of-truth tables
//! (`unit_ownerships`, `unit_occupancies`) through `domain::unit_state::plan`;
//! an illegal command returns an error before any row changes. Projections on
//! `units` are maintained by triggers (V15, V31), and each transition is
//! recorded in `occupancy_transitions`.

use chrono::NaiveDate;
use deadpool_postgres::Transaction;
use rust_decimal::Decimal;

use crate::domain::unit_state::{
    self, Command, Occupancy, Occupant, Ownership, SessionRole, TransitionError, TransitionPlan,
    UnitState,
};
pub use crate::models::OccupancyError;

impl From<super::base::RepositoryError> for OccupancyError {
    fn from(err: super::base::RepositoryError) -> Self {
        Self::Storage(super::base::describe_db_error(&err))
    }
}

/// An owner on record.
#[derive(Debug, Clone, PartialEq, serde::Serialize)]
pub struct OwnerOnRecord {
    pub person_id: i64,
    pub full_name: String,
    pub share_percentage: Decimal,
    pub start_date: NaiveDate,
}

/// The unit's active occupancy session.
#[derive(Debug, Clone, PartialEq, serde::Serialize)]
pub struct ActiveSession {
    pub occupancy_id: i64,
    pub person_id: i64,
    pub full_name: String,
    pub role: SessionRole,
    pub start_date: NaiveDate,
}

/// The unit's state as read from the source-of-truth tables, under the row lock.
#[derive(Debug, Clone, PartialEq, serde::Serialize)]
pub struct UnitSnapshot {
    pub unit_id: i64,
    pub site_id: i64,
    pub state: UnitState,
    pub owners: Vec<OwnerOnRecord>,
    pub session: Option<ActiveSession>,
}

impl UnitSnapshot {
    pub fn is_owner(&self, person_id: i64) -> bool {
        self.owners.iter().any(|o| o.person_id == person_id)
    }

    /// The owner who moves in: the requested one (must be an owner), or the
    /// only owner when there is just one (decision A1).
    pub fn resolve_owner(&self, requested: Option<i64>) -> Result<i64, OccupancyError> {
        match requested {
            Some(person_id) if self.is_owner(person_id) => Ok(person_id),
            Some(_) => Err(OccupancyError::NotAnOwner),
            None => match self.owners.as_slice() {
                [only] => Ok(only.person_id),
                [] => Err(TransitionError::OwnerRequired.into()),
                _ => Err(OccupancyError::OwnerChoiceRequired),
            },
        }
    }
}

/// Parameters of one transition.
#[derive(Debug, Clone, Default)]
pub struct TransitionInput {
    pub effective_date: NaiveDate,
    pub today: NaiveDate,
    /// The incoming tenant (T2, C1, C2).
    pub tenant_person_id: Option<i64>,
    /// The owner who moves in (T3, C3), or the registered owner (T1).
    pub owner_person_id: Option<i64>,
    /// The buyer of a title transfer (T6).
    pub new_owner_person_id: Option<i64>,
    pub notes: Option<String>,
}

/// A session closed by a transition.
#[derive(Debug, Clone, PartialEq, serde::Serialize)]
pub struct ClosedSession {
    pub occupancy_id: i64,
    pub person_id: i64,
    pub role: SessionRole,
    pub start_date: NaiveDate,
    pub end_date: NaiveDate,
    pub exit_balance: Decimal,
}

/// A session opened by a transition.
#[derive(Debug, Clone, PartialEq, serde::Serialize)]
pub struct OpenedSession {
    pub occupancy_id: i64,
    pub person_id: i64,
    pub role: SessionRole,
    pub start_date: NaiveDate,
}

/// What a transition did.
#[derive(Debug, Clone, PartialEq)]
pub struct TransitionOutcome {
    pub plan: TransitionPlan,
    pub closed: Option<ClosedSession>,
    pub opened: Option<OpenedSession>,
}

/// Locks the unit and reads its state from the source-of-truth tables.
/// `today` is the site-local date; it stands in for the ownership start date
/// when neither the ownership row nor the unit records one.
pub async fn lock_unit_snapshot(
    tx: &Transaction<'_>,
    site_id: i64,
    unit_id: i64,
    today: NaiveDate,
) -> Result<UnitSnapshot, OccupancyError> {
    tx.query_opt(
        "SELECT id FROM units WHERE id = $1 AND site_id = $2 AND deleted_at IS NULL FOR UPDATE",
        &[&unit_id, &site_id],
    )
    .await?
    .ok_or(OccupancyError::UnitNotFound)?;
    read_snapshot(tx, site_id, unit_id, today, true).await
}

async fn read_snapshot(
    tx: &Transaction<'_>,
    site_id: i64,
    unit_id: i64,
    today: NaiveDate,
    lock: bool,
) -> Result<UnitSnapshot, OccupancyError> {
    let owners = tx
        .query(
            // person-scope: person — the unit id is resolved within the site before the snapshot
            r#"
            SELECT o.person_id, p.full_name, COALESCE(w.share_percentage, 100.00), COALESCE(w.start_date, u.created_at::date, $2::date)
            FROM sp_unit_owner_ids($1) o
            JOIN persons p ON p.id = o.person_id
            JOIN units u ON u.id = $1
            LEFT JOIN unit_ownerships w ON w.unit_id = $1 AND w.person_id = o.person_id AND w.is_active
            ORDER BY 3 DESC, 4, 1
            "#,
            &[&unit_id, &today],
        )
        .await?
        .into_iter()
        .map(|row| OwnerOnRecord {
            person_id: row.get(0),
            full_name: row.get(1),
            share_percentage: row.get(2),
            start_date: row.get(3),
        })
        .collect::<Vec<_>>();
    let session_sql = if lock {
        // person-scope: person — the unit id is resolved within the site before the snapshot
        "SELECT oc.id, oc.person_id, p.full_name, oc.occupancy_type, oc.start_date \
         FROM unit_occupancies oc JOIN persons p ON p.id = oc.person_id \
         WHERE oc.unit_id = $1 AND oc.is_active \
         ORDER BY oc.start_date DESC, oc.id DESC LIMIT 1 FOR UPDATE OF oc"
    } else {
        // person-scope: person — the unit id is resolved within the site before the snapshot
        "SELECT oc.id, oc.person_id, p.full_name, oc.occupancy_type, oc.start_date \
         FROM unit_occupancies oc JOIN persons p ON p.id = oc.person_id \
         WHERE oc.unit_id = $1 AND oc.is_active \
         ORDER BY oc.start_date DESC, oc.id DESC LIMIT 1"
    };
    let session = tx
        .query_opt(session_sql, &[&unit_id])
        .await?
        .map(|row| ActiveSession {
            occupancy_id: row.get(0),
            person_id: row.get(1),
            full_name: row.get(2),
            role: SessionRole::from_stored(&row.get::<_, String>(3)),
            start_date: row.get(4),
        });
    let ownership = if owners.is_empty() {
        Ownership::Unowned
    } else {
        Ownership::Owned
    };
    let occupancy = Occupancy::from_session(session.as_ref().map(|s| s.role));
    Ok(UnitSnapshot {
        unit_id,
        site_id,
        state: UnitState::new(ownership, occupancy),
        owners,
        session,
    })
}

/// Applies an occupancy command (T2-T5, C1-C3) that does not change ownership.
pub async fn apply_occupancy_command(
    tx: &Transaction<'_>,
    site_id: i64,
    unit_id: i64,
    command: Command,
    input: &TransitionInput,
) -> Result<TransitionOutcome, OccupancyError> {
    let snapshot = lock_unit_snapshot(tx, site_id, unit_id, input.today).await?;
    let plan = unit_state::plan(snapshot.state, command)?;
    let incoming = incoming_person(&snapshot, &plan, input)?;
    unit_state::validate_effective_date(input.effective_date, input.today)?;
    if plan.closes.is_none() && plan.opens.is_some() {
        let vacant_since = vacant_since(tx, unit_id).await?;
        unit_state::validate_move_in_date(input.effective_date, vacant_since)?;
    }
    execute_plan(tx, &snapshot, plan, incoming, input).await
}

/// The end of the unit's latest closed session, if it ever had one.
async fn vacant_since(
    tx: &Transaction<'_>,
    unit_id: i64,
) -> Result<Option<NaiveDate>, OccupancyError> {
    let row = tx
        .query_one(
            // person-scope: person — the unit id is resolved within the site before the snapshot
            "SELECT MAX(end_date) FROM unit_occupancies WHERE unit_id = $1 AND NOT is_active",
            &[&unit_id],
        )
        .await?;
    Ok(row.get(0))
}

/// The person whose session the plan opens, validated against the owners.
fn incoming_person(
    snapshot: &UnitSnapshot,
    plan: &TransitionPlan,
    input: &TransitionInput,
) -> Result<Option<i64>, OccupancyError> {
    let Some((_, occupant)) = plan.opens else {
        return Ok(None);
    };
    match occupant {
        Occupant::IncomingTenant => {
            let tenant = input
                .tenant_person_id
                .ok_or(OccupancyError::TenantRequired)?;
            if snapshot.is_owner(tenant) {
                return Err(OccupancyError::TenantIsOwner);
            }
            if snapshot
                .session
                .as_ref()
                .is_some_and(|s| s.person_id == tenant)
            {
                return Err(OccupancyError::SameTenant);
            }
            Ok(Some(tenant))
        }
        Occupant::OwnerOnRecord => match plan.from.ownership {
            // T1: the owner being registered is not on record yet.
            Ownership::Unowned => input
                .owner_person_id
                .map(Some)
                .ok_or(OccupancyError::NotAnOwner),
            Ownership::Owned => snapshot.resolve_owner(input.owner_person_id).map(Some),
        },
        Occupant::NewOwner => input
            .new_owner_person_id
            .map(Some)
            .ok_or(OccupancyError::PersonNotFound),
    }
}

/// Closes and opens the sessions the plan names and records the transition.
/// The caller has validated the plan, the incoming person and the date.
pub async fn execute_plan(
    tx: &Transaction<'_>,
    snapshot: &UnitSnapshot,
    plan: TransitionPlan,
    incoming: Option<i64>,
    input: &TransitionInput,
) -> Result<TransitionOutcome, OccupancyError> {
    let closed = match (plan.closes, snapshot.session.as_ref()) {
        (Some(_), Some(session)) => Some(
            close_session(
                tx,
                snapshot,
                session,
                input.effective_date,
                input.notes.as_deref(),
            )
            .await?,
        ),
        (Some(_), None) => {
            return Err(OccupancyError::Storage(
                "the unit has no active occupancy session to close".to_string(),
            ))
        }
        _ => None,
    };
    if let Some(leaver) = closed.as_ref().filter(|c| c.role == SessionRole::Tenant) {
        hold_tenant_advance(tx, snapshot.unit_id, leaver.person_id, input.effective_date).await?;
    }
    let opened = match (plan.opens, incoming) {
        (Some((role, _)), Some(person_id)) => Some(
            open_session(
                tx,
                snapshot.unit_id,
                person_id,
                role,
                input.effective_date,
                input.notes.as_deref(),
            )
            .await?,
        ),
        (Some(_), None) => return Err(OccupancyError::TenantRequired),
        _ => None,
    };
    record_transition(
        tx,
        snapshot,
        &plan,
        input.effective_date,
        closed.as_ref(),
        opened.as_ref(),
    )
    .await?;
    let (new_occupancy_status, new_tenant_person_id) = match plan.to.occupancy {
        crate::domain::unit_state::Occupancy::Vacant => ("VACANT", None),
        crate::domain::unit_state::Occupancy::OwnerOccupied => ("OWNER_OCCUPIED", None),
        crate::domain::unit_state::Occupancy::TenantOccupied => {
            let pid = opened
                .as_ref()
                .filter(|o| o.role == SessionRole::Tenant)
                .map(|o| o.person_id)
                .or_else(|| {
                    snapshot
                        .session
                        .as_ref()
                        .filter(|s| s.role == SessionRole::Tenant)
                        .map(|s| s.person_id)
                });
            ("TENANT_OCCUPIED", pid)
        }
    };
    tx.execute(
        "UPDATE units SET occupancy_status = $1, tenant_person_id = $2 WHERE id = $3",
        &[
            &new_occupancy_status,
            &new_tenant_person_id,
            &snapshot.unit_id,
        ],
    )
    .await?;
    super::responsible_contact_repository::clear_stale_primary_contact(tx, snapshot.unit_id)
        .await?;
    Ok(TransitionOutcome {
        plan,
        closed,
        opened,
    })
}

/// The departing person's own unpaid liabilities for this unit (STORY-08-10):
/// liabilities charged to them, or tied to their session, or, for rows without
/// a debtor link, those of their role that fell due during their period. A
/// tenant owes operational dues only; capital dues stay with the owner.
pub async fn exit_balance(
    tx: &Transaction<'_>,
    unit_id: i64,
    session: &ActiveSession,
    period_start: NaiveDate,
    until: NaiveDate,
) -> Result<Decimal, OccupancyError> {
    let include_capital = session.role == SessionRole::Owner;
    let role = session.role.as_str();
    let row = tx
        .query_one(
            r#"
            SELECT COALESCE(SUM(principal_amount + delay_penalty - paid_amount), 0.00)
            FROM dues_liabilities
            WHERE unit_id = $1
              AND status NOT IN ('PAID', 'CANCELLED')
              AND ($2 OR expense_type <> 'CAPITAL_DUES')
              AND (liable_person_id = $3
                   OR occupancy_id = $4
                   OR (liable_person_id IS NULL AND occupancy_id IS NULL
                       AND debtor_type = $5 AND due_date >= $6 AND due_date <= $7))
            "#,
            &[
                &unit_id,
                &include_capital,
                &session.person_id,
                &session.occupancy_id,
                &role,
                &period_start,
                &until,
            ],
        )
        .await?;
    Ok(row.get(0))
}

/// Moves the unit's TENANT advance to a hold for the departing tenant, so the
/// next tenant starts without it and only the leaver can claim it (#1789).
///
/// The ledger reuses the `TITLE_TRANSFER_*` entry types of a title transfer: the
/// money moves the same way. Tenant exits are told apart by `debtor_type = 'TENANT'`
/// and their `TENANT-EXIT-<person>-<date>` reference.
async fn hold_tenant_advance(
    tx: &Transaction<'_>,
    unit_id: i64,
    person_id: i64,
    date: NaiveDate,
) -> Result<(), OccupancyError> {
    let storage = |e: tokio_postgres::Error| OccupancyError::Storage(e.to_string());
    let balance: rust_decimal::Decimal = tx
        .query_opt(
            "SELECT balance FROM advance_balances
              WHERE unit_id = $1 AND debtor_type = 'TENANT' FOR UPDATE",
            &[&unit_id],
        )
        .await
        .map_err(storage)?
        .map_or(rust_decimal::Decimal::ZERO, |row| row.get(0));
    if balance <= rust_decimal::Decimal::ZERO {
        return Ok(());
    }
    tx.execute(
        "INSERT INTO person_advance_holds
             (site_id, unit_id, person_id, debtor_type, balance, updated_at)
         SELECT site_id, id, $2, 'TENANT', $3, CURRENT_TIMESTAMP
           FROM units WHERE id = $1
         ON CONFLICT (unit_id, person_id, debtor_type) DO UPDATE SET
             balance = person_advance_holds.balance + EXCLUDED.balance,
             updated_at = CURRENT_TIMESTAMP",
        &[&unit_id, &person_id, &balance],
    )
    .await
    .map_err(storage)?;
    tx.execute(
        "UPDATE advance_balances SET balance = balance - $2, updated_at = CURRENT_TIMESTAMP
          WHERE unit_id = $1 AND debtor_type = 'TENANT'",
        &[&unit_id, &balance],
    )
    .await
    .map_err(storage)?;
    let reference = format!("TENANT-EXIT-{person_id}-{date}");
    tx.execute(
        "INSERT INTO advance_ledger_entries
             (unit_id, debtor_type, person_id, entry_type, amount, reference_id, description)
         VALUES ($1, 'TENANT', $2, 'TITLE_TRANSFER_HOLD', $3, $4, $5)",
        &[
            &unit_id,
            &person_id,
            &balance,
            &reference,
            &format!("Departed tenant's advance held after move-out on {date}"),
        ],
    )
    .await
    .map_err(storage)?;
    tx.execute(
        "INSERT INTO advance_ledger_entries
             (unit_id, debtor_type, entry_type, amount, reference_id, description)
         VALUES ($1, 'TENANT', 'TITLE_TRANSFER_DEBIT', $2, $3, $4)",
        &[
            &unit_id,
            &balance,
            &reference,
            &format!("Tenant advance moved to the departing tenant's hold on {date}"),
        ],
    )
    .await
    .map_err(storage)?;
    Ok(())
}

async fn close_session(
    tx: &Transaction<'_>,
    snapshot: &UnitSnapshot,
    session: &ActiveSession,
    end_date: NaiveDate,
    notes: Option<&str>,
) -> Result<ClosedSession, OccupancyError> {
    // An owner owes what accrued to them as owner, including vacant periods.
    // The session never starts after the day it ends.
    let start_date = session.start_date.min(end_date);
    let period_start = match session.role {
        SessionRole::Owner => snapshot
            .owners
            .iter()
            .find(|o| o.person_id == session.person_id)
            .map_or(start_date, |o| o.start_date.min(start_date)),
        SessionRole::Tenant => start_date,
    };
    let balance = exit_balance(tx, snapshot.unit_id, session, period_start, end_date).await?;
    // Closing the session also archives its household members: active members
    // are those of an active session.
    tx.execute(
        r#"
        UPDATE unit_occupancies
        SET is_active = FALSE, start_date = $5, end_date = $2, exit_balance = $3,
            notes = COALESCE($4, notes)
        WHERE id = $1
        "#,
        &[
            &session.occupancy_id,
            &end_date,
            &balance,
            &notes,
            &start_date,
        ],
    )
    .await?;
    Ok(ClosedSession {
        occupancy_id: session.occupancy_id,
        person_id: session.person_id,
        role: session.role,
        start_date,
        end_date,
        exit_balance: balance,
    })
}

async fn open_session(
    tx: &Transaction<'_>,
    unit_id: i64,
    person_id: i64,
    role: SessionRole,
    start_date: NaiveDate,
    notes: Option<&str>,
) -> Result<OpenedSession, OccupancyError> {
    let row = tx
        .query_one(
            r#"
            INSERT INTO unit_occupancies (unit_id, person_id, occupancy_type, start_date, is_active, exit_balance, notes)
            VALUES ($1, $2, $3, $4, TRUE, 0.00, $5)
            RETURNING id
            "#,
            &[&unit_id, &person_id, &role.as_str(), &start_date, &notes],
        )
        .await?;
    Ok(OpenedSession {
        occupancy_id: row.get(0),
        person_id,
        role,
        start_date,
    })
}

async fn record_transition(
    tx: &Transaction<'_>,
    snapshot: &UnitSnapshot,
    plan: &TransitionPlan,
    effective_date: NaiveDate,
    closed: Option<&ClosedSession>,
    opened: Option<&OpenedSession>,
) -> Result<(), OccupancyError> {
    tx.execute(
        r#"
        INSERT INTO occupancy_transitions (
            site_id, unit_id, command, from_ownership, from_occupancy, to_ownership, to_occupancy,
            effective_date, closed_occupancy_id, opened_occupancy_id)
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
        "#,
        &[
            &snapshot.site_id,
            &snapshot.unit_id,
            &plan.command.as_str(),
            &plan.from.ownership.as_str(),
            &plan.from.occupancy.as_str(),
            &plan.to.ownership.as_str(),
            &plan.to.occupancy.as_str(),
            &effective_date,
            &closed.map(|c| c.occupancy_id),
            &opened.map(|o| o.occupancy_id),
        ],
    )
    .await?;
    Ok(())
}

/// Reads the unit's state without changing it (for the state endpoint and UI).
/// `today` is the site-local date; it stands in for the ownership start date
/// when neither the ownership row nor the unit records one.
pub async fn read_unit_snapshot(
    tx: &Transaction<'_>,
    site_id: i64,
    unit_id: i64,
    today: NaiveDate,
) -> Result<UnitSnapshot, OccupancyError> {
    tx.query_opt(
        "SELECT id FROM units WHERE id = $1 AND site_id = $2 AND deleted_at IS NULL",
        &[&unit_id, &site_id],
    )
    .await?
    .ok_or(OccupancyError::UnitNotFound)?;
    read_snapshot(tx, site_id, unit_id, today, false).await
}

/// Reads the current unit owner before a title transfer (if any) and whether they occupy as owner.
pub async fn find_unit_seller(
    pool: &deadpool_postgres::Pool,
    site_id: i64,
    unit_id: i64,
) -> Result<Option<(i64, bool)>, super::base::RepositoryError> {
    let mut conn = pool.get().await?;
    let client = super::tenant_guard::begin_tenant_read(&mut conn, site_id).await?;
    let row = client
        .query_opt(
            "SELECT u.owner_person_id,
                    EXISTS (SELECT 1 FROM unit_occupancies o
                             WHERE o.unit_id = u.id AND o.is_active AND o.end_date IS NULL
                               AND o.occupancy_type = 'OWNER'
                               AND o.person_id = u.owner_person_id)
               FROM units u WHERE u.id = $1 AND u.site_id = $2",
            &[&unit_id, &site_id],
        )
        .await?;
    let Some(row) = row else {
        return Ok(None);
    };
    let person_id: Option<i64> = row.get(0);
    Ok(person_id.map(|pid| (pid, row.get(1))))
}

pub async fn find_active_person_in_site_by_id(
    tx: &Transaction<'_>,
    site_id: i64,
    person_id: i64,
) -> Result<Option<i64>, tokio_postgres::Error> {
    let row = tx
        .query_opt(
            "SELECT id FROM persons WHERE id = $1 AND site_id = $2 AND deleted_at IS NULL",
            &[&person_id, &site_id],
        )
        .await?;
    Ok(row.map(|r| r.get(0)))
}

pub async fn find_active_person_in_site_by_email(
    tx: &Transaction<'_>,
    site_id: i64,
    email: &str,
) -> Result<Option<i64>, tokio_postgres::Error> {
    let row = tx
        .query_opt(
            "SELECT id FROM persons WHERE site_id = $2 AND LOWER(email) = $1 AND deleted_at IS NULL",
            &[&email, &site_id],
        )
        .await?;
    Ok(row.map(|r| r.get(0)))
}

pub async fn fetch_person_contact(
    tx: &Transaction<'_>,
    person_id: i64,
) -> Result<(String, Option<String>, Option<String>), tokio_postgres::Error> {
    let row = tx
        .query_one(
            // person-scope: person — person ids come from the occupancy sessions loaded for this site's unit
            "SELECT full_name, phone, email FROM persons WHERE id = $1",
            &[&person_id],
        )
        .await?;
    Ok((row.get(0), row.get(1), row.get(2)))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::db::RepositoryError;

    #[test]
    fn repository_error_converts_into_occupancy_storage_message() {
        let converted = OccupancyError::from(RepositoryError::InvalidInput("bad unit".to_string()));
        assert!(matches!(converted, OccupancyError::Storage(ref msg) if msg == "bad unit"));

        let rls_converted =
            OccupancyError::from(RepositoryError::RlsConfig("missing key".to_string()));
        assert!(matches!(
            rls_converted,
            OccupancyError::Storage(ref msg) if msg == "tenant RLS config error: missing key"
        ));
    }
}
