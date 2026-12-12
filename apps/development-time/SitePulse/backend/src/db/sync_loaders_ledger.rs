//! Dues, payments, receipts, advances, and reconciliation boot loaders.

use chrono::{DateTime, NaiveDate, Utc};
use deadpool_postgres::Transaction;
use rust_decimal::Decimal;
use tracing::info;

use super::base::{parse_id_to_i64, DbResult};
use super::sync_snapshot::{upsert_by_id, DbLoadedSnapshot};
use crate::models::*;

pub(crate) async fn load_ledger_tables(
    client: &Transaction<'_>,
    out: &mut DbLoadedSnapshot,
) -> DbResult<()> {
    // Capital projects and their contractor payments post to the ledger (YC4).
    out.capital_projects = super::capital_project_repository::load_projects(client, None).await?;
    out.capital_disbursements =
        super::capital_project_repository::load_disbursements(client).await?;

    // 4. Load Dues Liabilities
    {
        let rows = client.query("SELECT id, unit_id, period, principal_amount, due_date, status, delay_penalty, paid_principal, paid_penalty, debtor_type, expense_type, penalty_accrued_through, grace_days, effective_due_date, source_period, liable_person_id FROM dues_liabilities d WHERE d.status <> 'CANCELLED' AND EXISTS (SELECT 1 FROM units u WHERE u.id = d.unit_id AND u.deleted_at IS NULL) ORDER BY d.id",
            &[],).await?;
        for row in rows {
            let id: i64 = row.get(0);
            let unit_id: i64 = row.get(1);
            let period: String = row.get(2);
            let principal_amount: Decimal = row.get(3);
            let due_date: NaiveDate = row.get(4);
            let status_str: String = row.get(5);
            let delay_penalty: Decimal = row.get(6);
            let paid_principal: Decimal = row.get(7);
            let paid_penalty: Decimal = row.get(8);
            let debtor_type: DebtorType = row.get(9);
            let expense_type: ExpenseType = row.get(10);
            let penalty_accrued_through: Option<NaiveDate> = row.get(11);
            let grace_days = u32::try_from(row.get::<_, i32>(12)).unwrap_or(0);
            let effective_due_date: Option<NaiveDate> = row.get(13);
            let source_period: Option<String> = row.get(14);
            let liable_person_id: Option<i64> = row.get(15);

            let status = match status_str.to_uppercase().as_str() {
                "PAID" => DebtStatus::Paid,
                "OVERDUE" => DebtStatus::Overdue,
                "CANCELLED" => DebtStatus::Cancelled,
                _ => DebtStatus::Pending,
            };

            let mut due = DuesLiability {
                id: id.to_string(),
                unit_id: unit_id.to_string(),
                period,
                principal_amount,
                due_date,
                status,
                delay_penalty,
                total_amount: Decimal::ZERO,
                paid_principal,
                paid_penalty,
                debtor_type,
                expense_type,
                penalty_accrued_through,
                grace_days,
                effective_due_date,
                liable_person_id,
            };
            crate::domain::dues_ledger::refresh(&mut due);
            if let Some(source) = source_period {
                out.dues_source_period.insert(due.id.clone(), source);
            }
            upsert_by_id(&mut out.dues, due, |x| &x.id);
        }
        info!("Loaded {} dues liabilities from PostgreSQL", out.dues.len());
    }

    // 4a. Jointly liable titled owners remain attached to the tenant's one liability.
    {
        let rows = client
            .query(
                "SELECT due_id, owner_person_id, tenant_person_id, liable_from, liable_through FROM dues_liability_joint_owners ORDER BY due_id, liable_from, owner_person_id",
                &[],
            )
            .await?;
        for row in rows {
            let due_id: i64 = row.get(0);
            out.joint_liability_owners
                .entry(due_id.to_string())
                .or_default()
                .push(JointLiabilityOwner {
                    person_id: row.get(1),
                    tenant_person_id: row.get(2),
                    start_date: row.get(3),
                    end_date: Some(row.get(4)),
                });
        }
    }

    // 4b. Load Dues Periods
    {
        let rows = client.query("SELECT id, site_id, period_name, due_date, status, review_status, created_at FROM dues_periods ORDER BY due_date ASC",
            &[],).await?;
        for row in rows {
            let id: i64 = row.get(0);
            let site_id: i64 = row.get(1);
            let period_name: String = row.get(2);
            let due_date: NaiveDate = row.get(3);
            let status: DuesPeriodStatus = row.get(4);
            let review_status =
                sitepulse_domain::domain::PeriodReviewStatus::parse(&row.get::<_, String>(5))
                    .unwrap_or_default();
            let created_at: Option<DateTime<Utc>> = row.get(6);

            let period_item = crate::models::DuesPeriod {
                id: id.to_string(),
                site_id: site_id.to_string(),
                period_name: period_name.clone(),
                due_date,
                status,
                review_status,
                created_at,
            };
            out.dues_periods.push(period_item);
        }
        info!(
            "Loaded {} dues periods from PostgreSQL",
            out.dues_periods.len()
        );
    }

    // Audit events are append-only and contain the review comment and timestamp.
    for row in client.query(
        "SELECT site_id,resource_id,changes->>'review_status',changes->>'comment',COALESCE((changes->>'reviewed_at')::timestamptz,occurred_at) FROM audit_events WHERE action='DUES_PERIOD_REVIEWED' AND outcome='SUCCESS' AND site_id IS NOT NULL AND resource_id IS NOT NULL AND changes->>'review_status' IS NOT NULL ORDER BY event_id",
        &[],
    ).await? {
        out.dues_period_reviews.push(crate::models::DuesPeriodReviewRecord {
            site_id: row.get::<_, i64>(0).to_string(),
            period_id: row.get(1),
            status: row.get(2),
            comment: row.get(3),
            reviewed_at: row.get(4),
        });
    }

    // RL-5: the current monthly board round is every vote after the last boundary
    // for the period (an applied review or a close, which starts a new round),
    // one per member (the latest vote wins).
    for row in client
        .query(
            "WITH applied AS (
             SELECT site_id, resource_id, MAX(event_id) AS last_applied
             FROM audit_events
             WHERE action IN ('DUES_PERIOD_REVIEWED', 'DUES_PERIOD_CLOSED')
             GROUP BY site_id, resource_id
         )
         SELECT v.site_id, v.resource_id, v.actor_id, v.changes->>'target_status',
                v.changes->>'note', COALESCE((v.changes->>'voted_at')::timestamptz, v.occurred_at)
         FROM audit_events v
         LEFT JOIN applied a ON a.site_id = v.site_id AND a.resource_id = v.resource_id
         WHERE v.action='DUES_PERIOD_REVIEW_VOTED' AND v.site_id IS NOT NULL
           AND v.resource_id IS NOT NULL AND v.actor_id IS NOT NULL
           AND v.event_id > COALESCE(a.last_applied, 0)
         ORDER BY v.event_id",
            &[],
        )
        .await?
    {
        let site_id = row.get::<_, i64>(0).to_string();
        let period_id: String = row.get(1);
        let user_id: String = row.get(2);
        let Some(target_status) =
            sitepulse_domain::domain::PeriodReviewStatus::parse(&row.get::<_, String>(3))
        else {
            continue;
        };
        let vote = crate::models::DuesPeriodReviewVote {
            site_id,
            period_id,
            user_id,
            target_status,
            note: row.get(4),
            voted_at: row.get(5),
        };
        let existing = out.dues_period_review_votes.iter_mut().find(|current| {
            current.site_id == vote.site_id
                && current.period_id == vote.period_id
                && current.user_id == vote.user_id
        });
        match existing {
            Some(current) => *current = vote,
            None => out.dues_period_review_votes.push(vote),
        }
    }

    // 4c. Frozen close reports and pending four-eyes reopen requests.
    {
        let rows = client.query(
            "SELECT site_id,period_id,period_key,accrued,collected,outstanding,corrections,per_unit,trial_balance,account_report,journal_entries,snapshot_version,closed_by,closed_at,accepted_warnings,change_note FROM dues_period_snapshots ORDER BY period_id,snapshot_version",
            &[],
        ).await?;
        for row in rows {
            let per_unit: tokio_postgres::types::Json<serde_json::Value> = row.get(7);
            let trial_balance: tokio_postgres::types::Json<serde_json::Value> = row.get(8);
            let account_report: tokio_postgres::types::Json<serde_json::Value> = row.get(9);
            let journal_entries: tokio_postgres::types::Json<serde_json::Value> = row.get(10);
            let accepted_warnings: tokio_postgres::types::Json<serde_json::Value> = row.get(14);
            let snapshot = crate::models::DuesPeriodSnapshot {
                site_id: row.get::<_, i64>(0).to_string(),
                period_id: row.get::<_, i64>(1).to_string(),
                period_key: row.get(2),
                accrued: row.get(3),
                collected: row.get(4),
                outstanding: row.get(5),
                corrections: row.get(6),
                per_unit: serde_json::from_value(per_unit.0)?,
                trial_balance: serde_json::from_value(trial_balance.0)?,
                account_report: serde_json::from_value(account_report.0)?,
                journal_entries: serde_json::from_value(journal_entries.0)?,
                snapshot_version: row.get(11),
                closed_by: row.get(12),
                closed_at: row.get(13),
                accepted_warnings: serde_json::from_value(accepted_warnings.0)?,
                change_note: row.get(15),
            };
            out.dues_period_snapshots.push(snapshot);
        }
        let rows = client
            .query(
                "SELECT id,site_id,fiscal_year,start_month,start_date,end_date,status,snapshot_voided,audit_signature_voided,rejection_flag FROM fiscal_years ORDER BY site_id,fiscal_year",
                &[],
            )
            .await?;
        for row in rows {
            let status: String = row.get(6);
            let state = sitepulse_domain::domain::FiscalYearState::parse(&status)
                .ok_or_else(|| format!("Unknown fiscal year state: {status}"))?;
            out.fiscal_years.push(crate::models::FiscalYearRecord {
                id: row.get::<_, i64>(0).to_string(),
                site_id: row.get::<_, i64>(1).to_string(),
                year: row.get(2),
                start_month: sitepulse_domain::domain::parse_start_month(row.get(3))?,
                start_date: row.get(4),
                end_date: row.get(5),
                state,
                snapshot_voided: row.get(7),
                audit_signature_voided: row.get(8),
                rejection_flag: row.get(9),
            });
        }
        let rows = client
            .query(
                "SELECT content FROM fiscal_year_snapshots ORDER BY site_id,fiscal_year_id,snapshot_version",
                &[],
            )
            .await?;
        for row in rows {
            let content: tokio_postgres::types::Json<serde_json::Value> = row.get(0);
            out.fiscal_year_snapshots
                .push(serde_json::from_value(content.0)?);
        }
        let rows = client
            .query(
                "SELECT id,site_id,fiscal_year_id,fiscal_year,snapshot_version,no_independent_review,status,summary,findings,signatures,signed_by,signed_at FROM fiscal_year_audit_reports ORDER BY site_id,fiscal_year,snapshot_version",
                &[],
            )
            .await?;
        for row in rows {
            let findings_json: tokio_postgres::types::Json<serde_json::Value> = row.get(8);
            let signatures_json: tokio_postgres::types::Json<serde_json::Value> = row.get(9);
            out.fiscal_year_audit_reports
                .push(crate::models::FiscalYearAuditReport {
                    id: row.get::<_, i64>(0).to_string(),
                    site_id: row.get::<_, i64>(1).to_string(),
                    fiscal_year_id: row.get::<_, i64>(2).to_string(),
                    fiscal_year: row.get(3),
                    snapshot_version: row.get(4),
                    no_independent_review: row.get(5),
                    status: row.get(6),
                    summary: row.get(7),
                    findings: serde_json::from_value(findings_json.0)?,
                    signatures: serde_json::from_value(signatures_json.0)?,
                    signed_by: row.get(10),
                    signed_at: row.get(11),
                });
        }
        out.management_terms = crate::db::management_term_repository::all_terms(client).await?;
        let rows = client
            .query(
                "SELECT id,site_id,fiscal_year_id,fiscal_year,decision_id,decision_number,outcome,decided_on,call_number,notes,recorded_by,recorded_at,manager_releases,adopted_budget FROM fiscal_year_assembly_decisions ORDER BY site_id,fiscal_year,recorded_at,id",
                &[],
            )
            .await?;
        for row in rows {
            let outcome_str: String = row.get(6);
            let outcome =
                crate::models::AssemblyDecisionOutcome::parse(&outcome_str).ok_or_else(|| {
                    format!("Unknown fiscal year assembly decision outcome: {outcome_str}")
                })?;
            out.fiscal_year_assembly_decisions
                .push(crate::models::FiscalYearAssemblyDecision {
                    id: row.get::<_, i64>(0).to_string(),
                    site_id: row.get::<_, i64>(1).to_string(),
                    fiscal_year_id: row.get::<_, i64>(2).to_string(),
                    fiscal_year: row.get(3),
                    decision_id: row.get(4),
                    decision_number: row.get(5),
                    outcome,
                    decided_on: row.get(7),
                    call_number: i32::from(row.get::<_, i16>(8)),
                    notes: row.get(9),
                    recorded_by: row.get(10),
                    recorded_at: row.get(11),
                    manager_releases: serde_json::from_value(
                        row.get::<_, tokio_postgres::types::Json<serde_json::Value>>(12)
                            .0,
                    )?,
                    adopted_budget: row
                        .get::<_, Option<tokio_postgres::types::Json<serde_json::Value>>>(13)
                        .map(|json| serde_json::from_value(json.0))
                        .transpose()?,
                });
        }
        let rows = client.query(
            "SELECT id,site_id,period_id,reason,requested_by,requested_by_user_id,requested_at,status,decided_by,decided_by_user_id,decided_at,decision_note,self_approved,additional_period_ids FROM dues_period_reopen_requests ORDER BY id",
            &[],
        ).await?;
        for row in rows {
            out.dues_period_reopen_requests
                .push(crate::models::DuesPeriodReopenRequest {
                    id: row.get::<_, i64>(0).to_string(),
                    site_id: row.get::<_, i64>(1).to_string(),
                    period_id: row.get::<_, i64>(2).to_string(),
                    period_name: None,
                    reason: row.get(3),
                    additional_period_ids: row
                        .get::<_, Vec<i64>>(13)
                        .into_iter()
                        .map(|id| id.to_string())
                        .collect(),
                    requested_by: row.get(4),
                    requested_by_user_id: row.get(5),
                    requested_at: row.get(6),
                    status: row.get(7),
                    decided_by: row.get(8),
                    decided_at: row.get(10),
                    decision_note: row.get(11),
                    self_approved: row.get(12),
                });
        }
    }

    // 5. Load the unified payment ledger (payment_entries) and derive the legacy
    // homeowner-payment view from it so existing endpoints keep working.
    {
        let rows = client.query("SELECT id, site_id, unit_id, payer_name, payer_role, receipt_id, amount, payment_channel, settlement_status, description, external_reference, payment_date, created_at, entry_type, reverses_entry_id, reversal_reason, recorded_by, value_date FROM payment_entries ORDER BY payment_date ASC, id ASC",
            &[],).await?;
        for row in rows {
            let id: i64 = row.get(0);
            let site_id: i64 = row.get(1);
            let unit_id: i64 = row.get(2);
            let payer_name: String = row.get(3);
            let payer_role: DebtorType = row.get(4);
            let receipt_id: Option<i64> = row.get(5);
            let amount: Decimal = row.get(6);
            let payment_channel: PaymentChannel = row.get(7);
            let settlement_status: SettlementStatus = row.get(8);
            let description: Option<String> = row.get(9);
            let external_reference: Option<String> = row.get(10);
            let payment_date: Option<DateTime<Utc>> = row.get(11);
            let created_at: Option<DateTime<Utc>> = row.get(12);

            let entry = PaymentEntry {
                id,
                site_id: site_id.to_string(),
                unit_id: unit_id.to_string(),
                unit_label: None,
                payer_name: payer_name.clone(),
                payer_role,
                receipt_id,
                receipt_number: None,
                amount,
                payment_channel,
                settlement_status,
                description: description.clone(),
                external_reference: external_reference.clone(),
                payment_date: payment_date.unwrap_or_else(Utc::now),
                created_at: created_at.unwrap_or_else(Utc::now),
                entry_type: row.get(13),
                reverses_entry_id: row.get(14),
                reversal_reason: row.get(15),
                recorded_by: row.get(16),
                value_date: row.get(17),
            };
            let is_contra = entry.entry_type == crate::models::LEDGER_KIND_REVERSAL;

            if let Some(pos) = out.payment_entries.iter().position(|e| e.id == id) {
                out.payment_entries[pos] = entry;
            } else {
                out.payment_entries.push(entry);
            }

            // Derive the legacy homeowner-payment record for the match/reconcile endpoints
            // (reversal contra entries have no counterpart there).
            if is_contra {
                continue;
            }
            let matched_unit = out
                .units
                .iter()
                .find(|u| parse_id_to_i64(&u.id) == Some(unit_id));
            let record = HomeownerPaymentRecord {
                id: id.to_string(),
                unit_id: unit_id.to_string(),
                block_id: matched_unit.map(|u| u.block_id.clone()).unwrap_or_default(),
                unit_number: matched_unit.map(|u| u.unit_number).unwrap_or(0),
                homeowner_name: Some(payer_name),
                amount,
                payment_method: payment_channel,
                reference_code: external_reference,
                note: description,
                status: if settlement_status == SettlementStatus::Settled {
                    PaymentMatchStatus::MatchedDebt
                } else if settlement_status == SettlementStatus::Unmatched {
                    PaymentMatchStatus::Pending
                } else {
                    PaymentMatchStatus::MatchedDebt
                },
                cleared_debt_amount: if settlement_status == SettlementStatus::Settled {
                    amount
                } else {
                    Decimal::ZERO
                },
                advance_credit_amount: Decimal::ZERO,
                created_at: created_at.unwrap_or_else(Utc::now),
            };
            if let Some(pos) = out
                .homeowner_payments
                .iter()
                .position(|h| h.id == record.id)
            {
                out.homeowner_payments[pos] = record;
            } else {
                out.homeowner_payments.push(record);
            }
        }
        info!(
            "Loaded {} payment entries from PostgreSQL",
            out.payment_entries.len()
        );
    }

    // 6b. Load Payment Receipts
    {
        let rows = client
            .query(&format!("SELECT {} FROM payment_receipts ORDER BY receipt_type ASC, sequence_number ASC", super::RECEIPT_COLUMNS), &[])
            .await?;
        for row in rows {
            let receipt = super::receipt_from_row(&row);
            let id = receipt.id;
            if let Some(pos) = out.payment_receipts.iter().position(|r| r.id == id) {
                out.payment_receipts[pos] = receipt;
            } else {
                out.payment_receipts.push(receipt);
            }
        }
        info!(
            "Loaded {} payment receipts from PostgreSQL",
            out.payment_receipts.len()
        );
    }

    // 10. Load Advance Balances
    {
        let rows = client
            .query(
                "SELECT unit_id, debtor_type, balance FROM advance_balances",
                &[],
            )
            .await?;
        out.advance_balances.clear();
        for row in rows {
            let unit_id: i64 = row.get(0);
            let debtor_type: String = row.get(1);
            let balance: Decimal = row.get(2);
            out.advance_balances
                .push((unit_id.to_string(), debtor_type, balance));
        }
        info!(
            "Loaded advance balances of {} units from PostgreSQL",
            out.advance_balances.len()
        );
    }

    // Advance held for a person after a title transfer or occupancy change.
    {
        let rows = client
            .query(
                "SELECT unit_id, person_id, debtor_type, balance FROM person_advance_holds",
                &[],
            )
            .await?;
        for row in rows {
            let unit_id: i64 = row.get(0);
            let person_id: i64 = row.get(1);
            let debtor_type: String = row.get(2);
            let balance: Decimal = row.get(3);
            if !balance.is_zero() {
                out.held_advances.push((
                    unit_id.to_string(),
                    person_id.to_string(),
                    debtor_type,
                    balance,
                ));
            }
        }
    }

    // Pending exit settlements reserve advances across backend restarts too.
    {
        let rows = client
            .query(
                "SELECT unit_id, source_debtor, SUM(amount)::NUMERIC(15,2)
                   FROM advance_exit_settlements
                  WHERE status = 'PENDING'
                  GROUP BY unit_id, source_debtor",
                &[],
            )
            .await?;
        out.pending_exit_advance_reservations.clear();
        for row in rows {
            let unit_id: i64 = row.get(0);
            let debtor_type: String = row.get(1);
            let amount: Decimal = row.get(2);
            out.pending_exit_advance_reservations
                .insert((unit_id.to_string(), debtor_type), amount);
        }
    }

    // 10b. Load idempotency keys (O-4: the only home of idempotency).
    {
        let rows = client
            .query(
                "SELECT site_id, idempotency_key, receipt_id FROM payment_idempotency_keys",
                &[],
            )
            .await?;
        for row in rows {
            let site: i64 = row.get(0);
            out.payment_idempotency
                .insert((site.to_string(), row.get(1)), row.get(2));
        }
    }

    // 12. Load Unit Payer Names
    {
        let rows = client
            .query("SELECT unit_id, payer_name FROM unit_payer_names", &[])
            .await?;
        for row in rows {
            let unit_id: i64 = row.get(0);
            let payer_name: String = row.get(1);
            let list = out.unit_payer_names.entry(unit_id.to_string()).or_default();
            if !list.contains(&payer_name) {
                list.push(payer_name);
            }
        }
    }

    // 13. Load Reconciliation Queue
    {
        let rows = client.query("SELECT match_id, transaction_id, txn_date, amount, currency, description, sender_name, sender_iban, reference_no, matched_unit_id, matched_block, matched_unit_number, matched_resident_name, confidence_score, matched_due_id, outstanding_balance, amount_matches_balance, status, notes, site_id, assigned_unit_id, assigned_debtor_role FROM reconciliation_queue ORDER BY txn_date ASC",
            &[],).await?;
        for row in rows {
            let match_id: String = row.get(0);
            let transaction_id: String = row.get(1);
            let txn_date: NaiveDate = row.get(2);
            let amount: Decimal = row.get(3);
            let currency: String = row.get(4);
            let description: String = row.get(5);
            let sender_name: Option<String> = row.get(6);
            let sender_iban: Option<String> = row.get(7);
            let reference_no: Option<String> = row.get(8);
            let matched_unit_id: Option<i64> = row.get(9);
            let matched_block: Option<String> = row.get(10);
            let matched_unit_number: Option<i32> = row.get(11);
            let matched_resident_name: Option<String> = row.get(12);
            let confidence_score: i32 = row.get(13);
            let matched_due_id: Option<i64> = row.get(14);
            let outstanding_balance: Option<Decimal> = row.get(15);
            let amount_matches_balance: bool = row.get(16);
            let status_str: String = row.get(17);
            let notes: Option<String> = row.get(18);
            let site_id_num: Option<i64> = row.get(19);
            let assigned_unit_id: Option<i64> = row.get(20);
            let assigned_debtor_role: Option<String> = row.get(21);
            // A row without a site belongs to no tenant (never to site 1).
            let site_id = site_id_num.map(|s| s.to_string()).unwrap_or_default();

            let status = ReconciliationStatus::from_db_code(&status_str);
            let status_code = status.as_str().to_string();

            let m = ReconciliationMatch {
                match_id: match_id.clone(),
                site_id,
                transaction: BankTransactionItem {
                    transaction_id,
                    date: txn_date,
                    amount,
                    currency,
                    description,
                    sender_name,
                    sender_iban,
                    reference_no,
                },
                matched_unit_id: matched_unit_id.map(|v| v.to_string()),
                matched_block,
                matched_unit_number,
                matched_resident_name,
                confidence_score: confidence_score as u8,
                matched_due_id: matched_due_id.map(|v| v.to_string()),
                outstanding_balance,
                amount_matches_balance,
                status,
                status_code,
                notes,
                assigned_unit_id: assigned_unit_id.map(|v| v.to_string()),
                assigned_debtor_role: assigned_debtor_role
                    .map(|role| DebtorType::from_str_loose(&role)),
            };

            if let Some(pos) = out
                .reconciliation_queue
                .iter()
                .position(|q| q.match_id == m.match_id)
            {
                out.reconciliation_queue[pos] = m;
            } else {
                out.reconciliation_queue.push(m);
            }
        }
        info!(
            "Loaded {} reconciliation queue items from PostgreSQL",
            out.reconciliation_queue.len()
        );
    }

    Ok(())
}
