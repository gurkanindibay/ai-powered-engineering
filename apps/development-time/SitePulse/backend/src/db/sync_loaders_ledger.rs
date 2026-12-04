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
        let rows = client.query("SELECT id, site_id, period_name, due_date, status, created_at FROM dues_periods ORDER BY due_date ASC",
            &[],).await?;
        for row in rows {
            let id: i64 = row.get(0);
            let site_id: i64 = row.get(1);
            let period_name: String = row.get(2);
            let due_date: NaiveDate = row.get(3);
            let status: DuesPeriodStatus = row.get(4);
            let created_at: Option<DateTime<Utc>> = row.get(5);

            let site_id_str = site_id.to_string();
            let period_item = crate::models::DuesPeriod {
                id: id.to_string(),
                site_id: site_id_str.clone(),
                period_name: period_name.clone(),
                due_date,
                status,
                created_at,
            };

            let legacy_site_id = format!("site-{}", site_id);
            if let Some(pos) = out.dues_periods.iter().position(|p| {
                (p.site_id == site_id_str || p.site_id == legacy_site_id)
                    && p.period_name == period_name
            }) {
                out.dues_periods[pos] = period_item.clone();
            } else {
                out.dues_periods.push(period_item.clone());
            }

            if !out
                .dues_periods
                .iter()
                .any(|p| p.site_id == legacy_site_id && p.period_name == period_name)
            {
                let mut leg_p = period_item;
                leg_p.site_id = legacy_site_id;
                out.dues_periods.push(leg_p);
            }
        }
        info!(
            "Loaded {} dues periods from PostgreSQL",
            out.dues_periods.len()
        );
    }

    // 4c. Frozen close reports and pending four-eyes reopen requests.
    {
        let rows = client.query(
            "SELECT site_id,period_id,period_key,accrued,collected,outstanding,corrections,per_unit,trial_balance,account_report,journal_entries,snapshot_version,closed_by,closed_at FROM dues_period_snapshots ORDER BY period_id,snapshot_version",
            &[],
        ).await?;
        for row in rows {
            let per_unit: tokio_postgres::types::Json<serde_json::Value> = row.get(7);
            let trial_balance: tokio_postgres::types::Json<serde_json::Value> = row.get(8);
            let account_report: tokio_postgres::types::Json<serde_json::Value> = row.get(9);
            let journal_entries: tokio_postgres::types::Json<serde_json::Value> = row.get(10);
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
            };
            out.dues_period_snapshots.push(snapshot);
        }
        let rows = client.query(
            "SELECT id,site_id,period_id,reason,requested_by,requested_at,status,decided_by,decided_at,decision_note FROM dues_period_reopen_requests ORDER BY id",
            &[],
        ).await?;
        for row in rows {
            out.dues_period_reopen_requests
                .push(crate::models::DuesPeriodReopenRequest {
                    id: row.get::<_, i64>(0).to_string(),
                    site_id: row.get::<_, i64>(1).to_string(),
                    period_id: row.get::<_, i64>(2).to_string(),
                    reason: row.get(3),
                    requested_by: row.get(4),
                    requested_at: row.get(5),
                    status: row.get(6),
                    decided_by: row.get(7),
                    decided_at: row.get(8),
                    decision_note: row.get(9),
                });
        }
    }

    // 5. Load Site Bank Accounts
    {
        let rows = client.query("SELECT id, site_id, bank_code, bank_name, iban, account_holder, statement_format, is_active, configured_by, created_at, updated_at FROM site_bank_accounts",
            &[],).await?;
        for row in rows {
            let id: i64 = row.get(0);
            let site_id: i64 = row.get(1);
            let bank_code: String = row.get(2);
            let bank_name: String = row.get(3);
            let iban: String = row.get(4);
            let account_holder: String = row.get(5);
            let statement_format: BankStatementFormat = row.get(6);
            let is_active: bool = row.get(7);
            let configured_by: Option<i64> = row.get(8);
            let created_at: Option<DateTime<Utc>> = row.get(9);
            let updated_at: Option<DateTime<Utc>> = row.get(10);

            let sba = SiteBankAccount {
                id: id.to_string(),
                site_id: site_id.to_string(),
                bank_code,
                bank_name,
                iban,
                account_holder,
                statement_format,
                is_active,
                configured_by: configured_by.map(|c| c.to_string()),
                created_at: created_at.unwrap_or_else(Utc::now),
                updated_at: updated_at.unwrap_or_else(Utc::now),
            };

            let legacy_id = format!("sba-{}", id);
            if let Some(pos) = out
                .site_bank_accounts
                .iter()
                .position(|b| b.id == sba.id || b.id == legacy_id)
            {
                out.site_bank_accounts[pos] = sba.clone();
            } else {
                out.site_bank_accounts.push(sba.clone());
            }
            if !out.site_bank_accounts.iter().any(|b| b.id == legacy_id) {
                let mut leg_sba = sba;
                leg_sba.id = legacy_id;
                out.site_bank_accounts.push(leg_sba);
            }
        }
        info!(
            "Loaded {} site bank accounts from PostgreSQL",
            out.site_bank_accounts.len()
        );
    }

    // 6. Load the unified payment ledger (payment_entries) and derive the legacy
    // homeowner-payment view from it so existing endpoints keep working.
    {
        let rows = client.query("SELECT id, site_id, unit_id, payer_name, payer_role, receipt_id, amount, payment_channel, settlement_status, description, external_reference, payment_date, created_at, entry_type, reverses_entry_id, reversal_reason, recorded_by FROM payment_entries ORDER BY payment_date ASC, id ASC",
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

    // 11. Load Unit Sender IBANs
    {
        let rows = client
            .query(
                "SELECT sender_iban, unit_id, label, bank_name FROM unit_sender_ibans",
                &[],
            )
            .await?;
        for row in rows {
            let sender_iban: String = row.get(0);
            let unit_id: i64 = row.get(1);
            let label: Option<String> = row.get(2);
            let bank_name: Option<String> = row.get(3);

            out.remembered_sender_ibans
                .insert(sender_iban.clone(), unit_id.to_string());
            out.sender_iban_metadata
                .insert(sender_iban, (label, bank_name));
        }
        info!(
            "Loaded {} remembered sender IBANs from PostgreSQL",
            out.remembered_sender_ibans.len()
        );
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
