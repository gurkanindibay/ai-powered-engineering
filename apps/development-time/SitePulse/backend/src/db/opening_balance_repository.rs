//! Tenant-scoped persistence of a site's opening balances (SPEC-010, #1739).

use chrono::NaiveDate;
use deadpool_postgres::{GenericClient, Pool, Transaction};
use sitepulse_domain::domain::{FinanceError, FinanceResult};

use super::{audit_in_tx, base::require_id, tenant_guard::begin_tenant_tx};
use crate::domain::billing_period::BillingPeriod;
use crate::domain::fiscal_year::FiscalYear;
use crate::models::*;

/// What confirming wrote, for the in-memory mirror.
pub struct ConfirmedOpening {
    pub opening: SiteOpening,
    /// One liability per debt line, with its jointly liable owners.
    pub dues: Vec<(DuesLiability, Vec<JointLiabilityOwner>)>,
    pub fiscal_year_id: String,
    /// Set when the first year starts after the normal fiscal-year start.
    pub effective_on: Option<NaiveDate>,
}

pub(super) fn storage(error: impl std::fmt::Display) -> FinanceError {
    FinanceError::Unavailable(error.to_string())
}

pub(super) fn refused(message: &str) -> FinanceError {
    FinanceError::Conflict(message.to_string())
}

pub(super) async fn load_openings<C: GenericClient>(
    client: &C,
    site: Option<i64>,
) -> Result<Vec<SiteOpening>, Box<dyn std::error::Error + Send + Sync>> {
    let rows = client
        .query(
            "SELECT site_id, opening_date, status, cash, bank, reserve, vendor_payables,
                    confirmed_by, confirmed_at
               FROM site_openings WHERE $1::bigint IS NULL OR site_id = $1 ORDER BY site_id",
            &[&site],
        )
        .await?;
    let mut openings: Vec<SiteOpening> = rows
        .iter()
        .map(|row| SiteOpening {
            site_id: row.get::<_, i64>(0).to_string(),
            opening_date: row.get(1),
            status: if row.get::<_, String>(2) == "CONFIRMED" {
                OpeningStatus::Confirmed
            } else {
                OpeningStatus::Draft
            },
            cash: row.get(3),
            bank: row.get(4),
            reserve: row.get(5),
            vendor_payables: row.get(6),
            lines: Vec::new(),
            confirmed_by: row.get(7),
            confirmed_at: row.get(8),
            corrections: Vec::new(),
        })
        .collect();
    let lines = client
        .query(
            "SELECT site_id, unit_id, debtor_type, liable_person_id, kind, period_key, due_date,
                    principal, late_fee, note, due_id, id
               FROM site_opening_lines WHERE $1::bigint IS NULL OR site_id = $1 ORDER BY id",
            &[&site],
        )
        .await?;
    for row in lines {
        let site_id = row.get::<_, i64>(0).to_string();
        let Some(opening) = openings.iter_mut().find(|o| o.site_id == site_id) else {
            continue;
        };
        opening.lines.push(OpeningLine {
            line_id: Some(row.get(11)),
            unit_id: row.get::<_, i64>(1).to_string(),
            debtor_type: row.get(2),
            liable_person_id: row.get(3),
            kind: if row.get::<_, String>(4) == "CREDIT" {
                OpeningLineKind::Credit
            } else {
                OpeningLineKind::Debt
            },
            period_key: row.get(5),
            due_date: row.get(6),
            principal: row.get(7),
            late_fee: row.get(8),
            note: row.get(9),
            due_id: row.get::<_, Option<i64>>(10).map(|id| id.to_string()),
        });
    }
    super::opening_correction_repository::load_corrections(client, site, &mut openings).await?;
    Ok(openings)
}

/// Locks the site row, so a draft save and a confirmation never interleave.
pub(super) async fn lock_site(tx: &Transaction<'_>, site: i64) -> FinanceResult<(u8, bool)> {
    let row = tx
        .query_opt(
            "SELECT fiscal_year_start_month FROM sites WHERE id=$1 AND deleted_at IS NULL FOR UPDATE",
            &[&site],
        )
        .await
        .map_err(storage)?
        .ok_or_else(|| FinanceError::NotFound(format!("Site {site} not found")))?;
    let start_month = sitepulse_domain::domain::parse_start_month(row.get(0)).map_err(storage)?;
    let confirmed = tx
        .query_opt(
            "SELECT 1 FROM site_openings WHERE site_id=$1 AND status='CONFIRMED'",
            &[&site],
        )
        .await
        .map_err(storage)?
        .is_some();
    Ok((start_month, confirmed))
}

pub(super) async fn require_unit(tx: &Transaction<'_>, site: i64, unit: i64) -> FinanceResult<()> {
    tx.query_opt(
        "SELECT 1 FROM units WHERE id=$1 AND site_id=$2 AND deleted_at IS NULL",
        &[&unit, &site],
    )
    .await
    .map_err(storage)?
    .map(|_| ())
    .ok_or_else(|| FinanceError::NotFound(format!("Unit {unit} not found")))
}

/// The person liable for a line: the named one, who must have owned or lived in
/// the flat, or the flat's current owner or tenant.
pub(super) async fn liable_person(
    tx: &Transaction<'_>,
    unit: i64,
    debtor: DebtorType,
    named: Option<i64>,
) -> FinanceResult<i64> {
    let person = match named {
        Some(person) => tx
            .query_opt(
                "SELECT $2::bigint FROM units u WHERE u.id=$1 AND (
                     u.owner_person_id=$2 OR u.tenant_person_id=$2
                     OR EXISTS (SELECT 1 FROM unit_ownerships WHERE unit_id=$1 AND person_id=$2)
                     OR EXISTS (SELECT 1 FROM unit_occupancies WHERE unit_id=$1 AND person_id=$2))",
                &[&unit, &person],
            )
            .await
            .map_err(storage)?
            .map(|row| row.get::<_, i64>(0)),
        None => tx
            .query_one(
                "SELECT CASE WHEN $2::text = 'TENANT' THEN tenant_person_id ELSE owner_person_id END
                   FROM units WHERE id=$1",
                &[&unit, &debtor.as_str()],
            )
            .await
            .map_err(storage)?
            .get::<_, Option<i64>>(0),
    };
    if let Some(person) = person {
        return Ok(person);
    }
    // Name the flat as the manager knows it, not by its row id.
    let Some(row) = tx
        .query_opt(
            "SELECT b.block_name, u.unit_number::text
               FROM units u LEFT JOIN blocks b ON b.id = u.block_id WHERE u.id=$1",
            &[&unit],
        )
        .await
        .map_err(storage)?
    else {
        return Err(FinanceError::Invalid(
            "The flat of this line no longer exists".to_string(),
        ));
    };
    let number: String = row.get(1);
    let label = match row.get::<_, Option<String>>(0) {
        Some(block) => format!("{} D:{number}", crate::domain::block_title(&block)),
        None => format!("D:{number}"),
    };
    Err(FinanceError::Invalid(format!(
        "Flat {label} has no matching {} on record",
        debtor.as_str().to_ascii_lowercase()
    )))
}

/// Stores the draft; without a database only the in-memory mirror keeps it.
pub async fn save_draft(pool: Option<&Pool>, opening: &SiteOpening) -> FinanceResult<()> {
    let Some(pool) = pool else {
        return Ok(());
    };
    let site = require_id("site", &opening.site_id).map_err(FinanceError::Invalid)?;
    let mut client = pool.get().await.map_err(storage)?;
    let tx = begin_tenant_tx(&mut client, site).await.map_err(storage)?;
    if lock_site(&tx, site).await?.1 {
        return Err(refused("Opening balances are already confirmed"));
    }
    tx.execute(
        "INSERT INTO site_openings (site_id, opening_date, cash, bank, reserve, vendor_payables)
         VALUES ($1,$2,$3,$4,$5,$6)
         ON CONFLICT (site_id) DO UPDATE SET opening_date=EXCLUDED.opening_date, cash=EXCLUDED.cash,
             bank=EXCLUDED.bank, reserve=EXCLUDED.reserve, vendor_payables=EXCLUDED.vendor_payables",
        &[
            &site,
            &opening.opening_date,
            &opening.cash,
            &opening.bank,
            &opening.reserve,
            &opening.vendor_payables,
        ],
    )
    .await
    .map_err(storage)?;
    tx.execute("DELETE FROM site_opening_lines WHERE site_id=$1", &[&site])
        .await
        .map_err(storage)?;
    for line in &opening.lines {
        let unit = require_id("unit", &line.unit_id).map_err(FinanceError::Invalid)?;
        require_unit(&tx, site, unit).await?;
        let kind = match line.kind {
            OpeningLineKind::Debt => "DEBT",
            OpeningLineKind::Credit => "CREDIT",
        };
        tx.execute(
            "INSERT INTO site_opening_lines (site_id, unit_id, debtor_type, liable_person_id, kind,
                 period_key, due_date, principal, late_fee, note)
             VALUES ($1,$2,$3::text,$4,$5,$6,$7,$8,$9,$10)",
            &[
                &site,
                &unit,
                &line.debtor_type.as_str(),
                &line.liable_person_id,
                &kind,
                &line.period_key,
                &line.due_date,
                &line.principal,
                &line.late_fee,
                &line.note,
            ],
        )
        .await
        .map_err(storage)?;
    }
    tx.commit().await.map_err(storage)
}

/// OB-10 and OB-11: posts the stored draft in one transaction. `None` without a
/// database, where the caller posts in memory.
pub async fn confirm(
    pool: Option<&Pool>,
    site_id: &str,
    actor: &str,
) -> FinanceResult<Option<ConfirmedOpening>> {
    let Some(pool) = pool else {
        return Ok(None);
    };
    let site = require_id("site", site_id).map_err(FinanceError::Invalid)?;
    let mut client = pool.get().await.map_err(storage)?;
    let tx = begin_tenant_tx(&mut client, site).await.map_err(storage)?;
    let (start_month, confirmed) = lock_site(&tx, site).await?;
    if confirmed {
        return Err(refused("Opening balances are already confirmed"));
    }
    let mut opening = load_openings(&tx, Some(site))
        .await
        .map_err(storage)?
        .pop()
        .ok_or_else(|| FinanceError::NotFound("Save the opening balances first".into()))?;
    let billed = tx
        .query_one(
            "SELECT EXISTS (SELECT 1 FROM dues_periods WHERE site_id=$1)
                 OR EXISTS (SELECT 1 FROM dues_liabilities d JOIN units u ON u.id=d.unit_id
                             WHERE u.site_id=$1 AND d.status <> 'CANCELLED')
                 OR EXISTS (SELECT 1 FROM fiscal_years WHERE site_id=$1)",
            &[&site],
        )
        .await
        .map_err(storage)?
        .get::<_, bool>(0);
    if billed {
        return Err(refused(super::OPENING_AFTER_BILLING));
    }
    let date = opening.opening_date;
    let first_year: FiscalYear =
        sitepulse_domain::domain::opening_balance::first_fiscal_year(date, start_month)
            .ok_or_else(|| FinanceError::Invalid("The opening date gives no fiscal year".into()))?;

    let mut dues = Vec::new();
    for line in &mut opening.lines {
        let unit = require_id("unit", &line.unit_id).map_err(FinanceError::Invalid)?;
        require_unit(&tx, site, unit).await?;
        let person = liable_person(&tx, unit, line.debtor_type, line.liable_person_id).await?;
        line.liable_person_id = Some(person);
        if line.kind == OpeningLineKind::Credit {
            post_credit(&tx, unit, line.debtor_type, line.principal, "Devir alacağı").await?;
            continue;
        }
        let (due_id, owners) = insert_liability(&tx, site, unit, line, date).await?;
        line.due_id = Some(due_id.to_string());
        dues.push((opening_liability(due_id.to_string(), line, date), owners));
    }
    for line in &opening.lines {
        let due = line
            .due_id
            .as_deref()
            .and_then(|due| due.parse::<i64>().ok());
        tx.execute(
            "UPDATE site_opening_lines SET due_id=$2, liable_person_id=$3 WHERE id=$1",
            &[&line.line_id, &due, &line.liable_person_id],
        )
        .await
        .map_err(storage)?;
    }

    let year_id: i64 = tx
        .query_one(
            "INSERT INTO fiscal_years (site_id,fiscal_year,start_month,start_date,end_date,status)
             VALUES ($1,$2,$3,$4,$5,'OPEN') RETURNING id",
            &[
                &site,
                &first_year.year,
                &i16::from(first_year.start_month),
                &first_year.start,
                &first_year.end,
            ],
        )
        .await
        .map_err(storage)?
        .get(0);
    let natural = FiscalYear::new(first_year.year, start_month);
    let effective_on = (natural.map(|year| year.start) != Some(date)).then_some(date);
    tx.execute(
        "UPDATE sites SET fiscal_year_start_effective_on=$2 WHERE id=$1",
        &[&site, &effective_on],
    )
    .await
    .map_err(storage)?;
    let now = crate::e2e_clock::now_utc();
    tx.execute(
        "UPDATE site_openings SET status='CONFIRMED', confirmed_by=$2, confirmed_at=$3 WHERE site_id=$1",
        &[&site, &actor, &now],
    )
    .await
    .map_err(storage)?;
    audit_in_tx::insert(
        &tx,
        audit_in_tx::SuccessAudit {
            site_id: site,
            actor_id: actor,
            action: "OPENING_BALANCES_CONFIRMED",
            resource_type: "SITE_OPENING",
            resource_id: site,
            changes: &serde_json::json!({
                "opening_date": date,
                "cash": opening.cash,
                "bank": opening.bank,
                "reserve": opening.reserve,
                "vendor_payables": opening.vendor_payables,
                "lines": opening.lines.len(),
            }),
        },
    )
    .await
    .map_err(storage)?;
    tx.commit().await.map_err(storage)?;
    opening.status = OpeningStatus::Confirmed;
    opening.confirmed_by = Some(actor.to_string());
    opening.confirmed_at = Some(now);
    Ok(Some(ConfirmedOpening {
        opening,
        dues,
        fiscal_year_id: year_id.to_string(),
        effective_on,
    }))
}

/// Adds `delta` to a flat's advance balance, with its unit-bucket ledger entry.
pub(super) async fn post_credit(
    tx: &Transaction<'_>,
    unit: i64,
    debtor: DebtorType,
    delta: rust_decimal::Decimal,
    description: &str,
) -> FinanceResult<()> {
    let debtor = debtor.as_str();
    tx.execute(
        "INSERT INTO advance_balances (unit_id, debtor_type, balance) VALUES ($1,$2::text,0)
         ON CONFLICT (unit_id, debtor_type) DO NOTHING",
        &[&unit, &debtor],
    )
    .await
    .map_err(storage)?;
    let updated = tx
        .execute(
            "UPDATE advance_balances SET balance = balance + $3, updated_at = CURRENT_TIMESTAMP
              WHERE unit_id=$1 AND debtor_type=$2::text AND balance + $3 >= 0",
            &[&unit, &debtor, &delta],
        )
        .await
        .map_err(storage)?;
    if updated == 0 {
        return Err(refused(CREDIT_ALREADY_USED));
    }
    let entry = if delta < rust_decimal::Decimal::ZERO {
        "ADJUSTMENT_DEBIT"
    } else {
        "ADJUSTMENT_CREDIT"
    };
    tx.execute(
        "INSERT INTO advance_ledger_entries
             (unit_id, debtor_type, entry_type, amount, reference_id, description)
         VALUES ($1,$2::text,$3::text,$4,'OPENING',$5)",
        &[&unit, &debtor, &entry, &delta.abs(), &description],
    )
    .await
    .map_err(storage)?;
    Ok(())
}

pub const CREDIT_ALREADY_USED: &str =
    "The credit cannot be reduced below what has already been used";

/// Creates the open liability of an opening debt (OB-7). The late fee up to the
/// opening date is kept; new late fee starts on it (OB-9).
pub(super) async fn insert_liability(
    tx: &Transaction<'_>,
    site: i64,
    unit: i64,
    line: &OpeningLine,
    opening_date: NaiveDate,
) -> FinanceResult<(i64, Vec<JointLiabilityOwner>)> {
    let (Some(key), Some(due_date), Some(person)) = (
        line.period_key.as_deref(),
        line.due_date,
        line.liable_person_id,
    ) else {
        return Err(FinanceError::Invalid(
            "A debt line needs its original month, due date and liable person".into(),
        ));
    };
    let month = BillingPeriod::parse(key)
        .map_err(|_| FinanceError::Invalid(format!("Invalid month '{key}'")))?;
    let label = month.label();
    let debtor = line.debtor_type.as_str();
    let row = tx
        .query_one(
            "INSERT INTO dues_liabilities (unit_id, period, period_key, principal_amount, due_date,
                 status, delay_penalty, debtor_type, expense_type, penalty_accrued_through,
                 liable_person_id, origin)
             VALUES ($1,$2,$3,$4,$5,'OVERDUE',$6,$7::text,$8,$9,$10,'OPENING') RETURNING id",
            &[
                &unit,
                &label,
                &month.key(),
                &line.principal,
                &due_date,
                &line.late_fee,
                &debtor,
                &ExpenseType::OperationalDues,
                &opening_date,
                &person,
            ],
        )
        .await
        .map_err(storage)?;
    let due_id: i64 = row.get(0);
    let owners = if line.debtor_type == DebtorType::Tenant {
        super::dues_repository::tx_record_joint_owners(
            tx,
            site,
            unit,
            due_id,
            Some(person),
            (month.first_day(), month.last_day()),
        )
        .await
        .map_err(storage)?
    } else {
        Vec::new()
    };
    Ok((due_id, owners))
}

/// The liability a confirmed debt line becomes.
pub fn opening_liability(id: String, line: &OpeningLine, opening_date: NaiveDate) -> DuesLiability {
    let month = line
        .period_key
        .as_deref()
        .and_then(|key| BillingPeriod::parse(key).ok());
    let due_date = line.due_date.unwrap_or(opening_date);
    DuesLiability {
        id,
        unit_id: line.unit_id.clone(),
        period: month
            .unwrap_or_else(|| BillingPeriod::of_date(due_date))
            .label(),
        principal_amount: line.principal,
        delay_penalty: line.late_fee,
        total_amount: line.principal + line.late_fee,
        due_date,
        status: DebtStatus::Overdue,
        paid_principal: rust_decimal::Decimal::ZERO,
        paid_penalty: rust_decimal::Decimal::ZERO,
        debtor_type: line.debtor_type,
        expense_type: ExpenseType::OperationalDues,
        penalty_accrued_through: Some(opening_date),
        grace_days: 0,
        effective_due_date: None,
        liable_person_id: line.liable_person_id,
    }
}
