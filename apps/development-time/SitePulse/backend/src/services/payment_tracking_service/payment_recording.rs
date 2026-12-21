use super::*;
use crate::models::{ManualPaymentPreview, ManualPaymentPreviewItem};

impl PaymentTrackingService {
    /// The single ingestion path for every payment channel (SPEC-005 R1).
    ///
    /// Allocation: the payer's designated liabilities first (TBK 101), each with
    /// the TBK 100 waterfall (penalty, then principal); then the payer's other
    /// open liabilities oldest first (TBK 102); the surplus goes to the advance
    /// ledger of the settling debtor. Penalties are brought up to the payment
    /// date first (KMK 20 segmented accrual).
    ///
    /// With PostgreSQL the whole payment is one transaction: the unit and its open
    /// liabilities are locked (`FOR UPDATE`), the receipt number comes from the
    /// per-site counter row, and receipt, entry, allocations, liability updates,
    /// advance credit and idempotency key commit together. A back-dated payment
    /// also re-checks and share-locks its month's period row, so a closed month
    /// refuses it. In-memory state is updated only after the commit, from the
    /// committed values. Any failure is returned to the caller and nothing is
    /// applied. A retry with the same idempotency key returns the first receipt.
    pub async fn record_and_allocate_payment(
        &self,
        req: RecordManualPaymentRequest,
    ) -> PaymentResult<PaymentReceipt> {
        self.record_or_preview(req, None).await
    }

    /// Runs the recording path for `req` up to the allocation and reports where
    /// the money would go. Nothing is written.
    pub async fn preview_manual_payment(
        &self,
        mut req: RecordManualPaymentRequest,
    ) -> PaymentResult<ManualPaymentPreview> {
        req.idempotency_key = None;
        let mut preview = None;
        self.record_or_preview(req, Some(&mut preview)).await?;
        preview.ok_or_else(|| PaymentError::Invalid("No preview for this payment".to_string()))
    }

    /// With `preview` set, fills it and returns an unsaved receipt before any write.
    async fn record_or_preview(
        &self,
        req: RecordManualPaymentRequest,
        preview: Option<&mut Option<ManualPaymentPreview>>,
    ) -> PaymentResult<PaymentReceipt> {
        let now = self.state.clock.now();
        let PreparedManualPayment {
            site_id,
            unit_id,
            payment_amount,
            issued_at,
            value_date,
            payer_role,
            idempotency_key,
            unmatched_entry,
            designation,
            transfer_designation,
            on_behalf_of_owner,
            on_behalf_of_tenant,
            settling_role,
            credit_debtor,
        } = prepare_manual_payment(&req, now)?;
        let (
            unit,
            owner_name,
            tenant_name,
            owner_person_id,
            tenant_person_id,
            eligible_joint_due_ids,
        ) = {
            let inner = self.state.inner.read().await;
            if let Some(key) = idempotency_key.as_deref() {
                if let Some(rid) = inner
                    .payment_idempotency
                    .get(&idempotency_slot(&site_id, key))
                {
                    if let Some(existing) = inner.payment_receipts.iter().find(|r| r.id == *rid) {
                        return verify_idempotent_replay(
                            existing.clone(),
                            &unit_id,
                            payment_amount,
                            key,
                        );
                    }
                }
            }
            if let Some(requested_at) = req.payment_date {
                if let Some(error) = super::payment_period::closed_period_error(
                    &inner,
                    &site_id,
                    requested_at,
                    req.value_date,
                ) {
                    return Err(error);
                }
            }
            if matches!(
                req.payment_channel,
                PaymentChannel::ManualCash | PaymentChannel::Cash | PaymentChannel::Other
            ) {
                if let Some(reason) =
                    Self::payment_date_violation(issued_at, now, Self::backdate_window_days())
                {
                    return Err(PaymentError::Invalid(reason));
                }
            }
            let unit = inner
                .units
                .iter()
                .find(|u| {
                    crate::auth::same_id(&u.id, &unit_id)
                        && crate::auth::same_id(&u.site_id, &site_id)
                })
                .cloned()
                .ok_or_else(|| PaymentError::NotFound(format!("Daire bulunamadı: {}", unit_id)))?;
            let owner = unit
                .owner_user_id
                .as_ref()
                .and_then(|id| inner.users.iter().find(|user| &user.id == id));
            let owner_name = owner.map(|user| user.full_name.clone());
            let active_tenant_name = unit.tenant_user_id.as_ref().and_then(|id| {
                inner
                    .users
                    .iter()
                    .find(|user| &user.id == id)
                    .map(|user| user.full_name.clone())
            });
            let tenant_person_id = unit
                .tenant_user_id
                .as_ref()
                .and_then(|id| inner.users.iter().find(|user| &user.id == id))
                .and_then(|user| user.person_id)
                .or_else(|| {
                    unit.tenant_user_id
                        .as_ref()
                        .and_then(|id| id.strip_prefix("person-"))
                        .and_then(|id| id.parse::<i64>().ok())
                });
            let owner_person_id = owner.and_then(|user| user.person_id).or_else(|| {
                unit.owner_user_id
                    .as_ref()
                    .and_then(|id| id.strip_prefix("person-"))
                    .and_then(|id| id.parse::<i64>().ok())
            });
            let eligible_joint_due_ids = owner_person_id
                .map(|person_id| {
                    inner
                        .joint_liability_owners
                        .iter()
                        .filter(|(_, owners)| {
                            owners.iter().any(|owner| owner.person_id == person_id)
                        })
                        .filter_map(|(due_id, _)| {
                            inner
                                .dues
                                .iter()
                                .any(|due| {
                                    due.id == *due_id
                                        && crate::auth::same_id(&due.unit_id, &unit.id)
                                        && due.debtor_type == DebtorType::Tenant
                                        && due.status.is_collectable()
                                })
                                .then_some(due_id.clone())
                        })
                        .collect::<std::collections::HashSet<_>>()
                })
                .unwrap_or_default();
            let tenant_name = active_tenant_name.or_else(|| {
                eligible_joint_due_ids.iter().find_map(|due_id| {
                    inner
                        .joint_liability_owners
                        .get(due_id)
                        .and_then(|owners| {
                            owners
                                .iter()
                                .find(|owner| Some(owner.person_id) == owner_person_id)
                        })
                        .and_then(|owner| owner.tenant_person_id)
                        .and_then(|person_id| {
                            inner
                                .users
                                .iter()
                                .find(|user| user.person_id == Some(person_id))
                                .map(|user| user.full_name.clone())
                        })
                })
            });
            (
                unit,
                owner_name,
                tenant_name,
                owner_person_id,
                tenant_person_id,
                eligible_joint_due_ids,
            )
        };
        let resolved_payer_person_id = if let Some(pid) = req.payer_person_id {
            Some(pid)
        } else {
            let folded_payer = crate::domain::fold_turkish(req.payer_name.trim());
            if owner_name
                .as_ref()
                .is_some_and(|n| crate::domain::fold_turkish(n.trim()) == folded_payer)
            {
                owner_person_id
            } else if tenant_name
                .as_ref()
                .is_some_and(|n| crate::domain::fold_turkish(n.trim()) == folded_payer)
            {
                tenant_person_id
            } else {
                // Scope the lookup to this unit's occupancy history and fail closed
                // (None) when there is no match or more than one distinct person.
                let inner = self.state.inner.read().await;
                let mut matches = inner
                    .unit_occupancies
                    .get(&unit.id)
                    .into_iter()
                    .flatten()
                    .filter(|item| {
                        crate::domain::fold_turkish(item.person_name.trim()) == folded_payer
                    })
                    .map(|item| item.person_id)
                    .collect::<Vec<_>>();
                matches.sort_unstable();
                matches.dedup();
                match matches.as_slice() {
                    [only] => Some(*only),
                    _ => None,
                }
            }
        };

        if on_behalf_of_tenant {
            if eligible_joint_due_ids.is_empty() {
                return Err(PaymentError::Invalid(
                    "Owner has no jointly liable tenant balance for this unit".to_string(),
                ));
            }
            if designation.as_ref().is_some_and(|d| {
                d.due_ids
                    .iter()
                    .any(|due_id| !eligible_joint_due_ids.contains(due_id))
            }) {
                return Err(PaymentError::Invalid(
                    "The selected liability is not jointly linked to this owner".to_string(),
                ));
            }
        }
        if let Some(des) = designation.as_ref() {
            let inner = self.state.inner.read().await;
            let matching_dues: Vec<&DuesLiability> = inner
                .dues
                .iter()
                .filter(|d| {
                    crate::auth::same_id(&d.unit_id, &unit_id)
                        && (des.due_ids.is_empty()
                            || des.due_ids.iter().any(|id| crate::auth::same_id(id, &d.id)))
                        && (des.periods.is_empty()
                            || des.periods.iter().any(|p| {
                                crate::domain::fold_turkish(p.trim())
                                    == crate::domain::fold_turkish(d.period.trim())
                            }))
                        && des
                            .expense_type
                            .as_deref()
                            .is_none_or(|e| e.eq_ignore_ascii_case(d.expense_type.as_str()))
                })
                .collect();
            if !matching_dues.is_empty() && matching_dues.iter().all(|d| !d.status.is_collectable())
            {
                if matching_dues.iter().all(|d| d.status == DebtStatus::Paid) {
                    return Err(PaymentError::Conflict(
                        "The designated liability is already PAID".to_string(),
                    ));
                }
                if matching_dues
                    .iter()
                    .all(|d| d.status == DebtStatus::Cancelled)
                {
                    return Err(PaymentError::Conflict(
                        "The designated liability is CANCELLED".to_string(),
                    ));
                }
            }
        }
        let allocate = |dues: &mut Vec<DuesLiability>| {
            let mut candidates = dues_ledger::open_dues_for(dues, |_| true, settling_role.as_str());
            if on_behalf_of_owner {
                candidates.retain(|&i| dues[i].expense_type == ExpenseType::CapitalDues);
            } else if on_behalf_of_tenant {
                candidates.retain(|&i| eligible_joint_due_ids.contains(&dues[i].id));
            }
            let designated = dues_ledger::designated_dues(
                dues,
                &candidates,
                designation.as_ref().or(transfer_designation.as_ref()),
                None,
            );
            if !on_behalf_of_owner && !on_behalf_of_tenant {
                let payer_designated = designation
                    .as_ref()
                    .map_or(&[][..], |_| designated.as_slice());
                candidates = dues_ledger::filter_candidates_by_payer(
                    dues,
                    &candidates,
                    payer_designated,
                    resolved_payer_person_id,
                );
            }
            super::payment_input::allocate_payment(
                dues,
                &candidates,
                &designated,
                payment_amount,
                designation.as_ref(),
                transfer_designation.is_some(),
            )
        };

        let calc = crate::services::DuesCalculationService::new();
        let (today, booked_on) =
            super::payment_period::recording_dates(&self.state, &site_id, issued_at).await;
        let ctx = ReceiptContext {
            site_id: site_id.clone(),
            unit_id: unit.id.clone(),
            unit_label: self
                .state
                .inner
                .read()
                .await
                .unit_label(&unit.block_id, unit.unit_number),
            payer_name: req.payer_name.clone(),
            payer_role,
            payer_person_id: resolved_payer_person_id,
            on_behalf_of_person_id: if on_behalf_of_owner {
                owner_person_id
            } else if on_behalf_of_tenant {
                tenant_person_id
            } else {
                None
            },
            payment_channel: req.payment_channel,
            amount: payment_amount,
            issued_at,
            value_date,
            on_behalf_of_owner,
            owner_name,
            on_behalf_of_tenant,
            tenant_name,
            // O-4: the channel's own reference only; idempotency keys live in
            // payment_idempotency_keys (and AppStateInner.payment_idempotency).
            channel_reference: req
                .external_reference
                .clone()
                .filter(|r| !r.trim().is_empty()),
            description: None,
            external_reference: req
                .external_reference
                .clone()
                .filter(|r| !r.trim().is_empty()),
            advance_debtor: credit_debtor.clone(),
        };

        // Late-fee re-evaluation of a backdated payment (#187): the audited
        // adjustments and the penalty handed back to the payer's advance.
        let mut adjustments: Vec<crate::models::LedgerAdjustment> = Vec::new();
        let mut penalty_refund = Decimal::ZERO;
        let mut accrual_rewrites: Vec<AccrualRewrite> = Vec::new();
        let (receipt, settled_dues, mut entry) = if let Some(ref pool) = self.state.pool {
            let site_num =
                crate::db::require_id("site", &site_id).map_err(PaymentError::Invalid)?;
            let unit_num =
                crate::db::require_id("unit", &unit.id).map_err(PaymentError::Invalid)?;
            let mut client = pool
                .get()
                .await
                .map_err(|e| PaymentError::Unavailable(format!("Database unavailable: {}", e)))?;
            let tx = client
                .transaction()
                .await
                .map_err(|e| PaymentError::Unavailable(format!("Database unavailable: {}", e)))?;
            let db_err = |e: Box<dyn std::error::Error + Send + Sync>| {
                PaymentError::Unavailable(format!(
                    "Payment was not recorded: {}",
                    crate::db::describe_db_error(e.as_ref())
                ))
            };
            // Tenant guardrail: from here on PostgreSQL row-level security
            // hides every other site's rows (V21).
            crate::db::tx_bind_tenant(&tx, site_num)
                .await
                .map_err(|e| db_err(e.into()))?;

            if let Some(key) = idempotency_key.as_deref() {
                if let Some(rid) = crate::db::tx_find_idempotent_receipt(&tx, site_num, key)
                    .await
                    .map_err(db_err)?
                {
                    drop(tx);
                    let existing = crate::db::get_payment_receipt_by_id(pool, rid)
                        .await
                        .map_err(db_err)?
                        .ok_or_else(|| {
                            PaymentError::NotFound("Idempotent receipt not found".to_string())
                        })?;
                    return verify_idempotent_replay(existing, &unit_id, payment_amount, key);
                }
            }
            if let Some(requested_at) = req.payment_date {
                super::payment_period::ensure_month_open_in_transaction(
                    &self.state,
                    &tx,
                    &site_id,
                    site_num,
                    requested_at,
                    req.value_date,
                )
                .await?;
            }
            if !crate::db::tx_lock_unit(&tx, unit_num, site_num)
                .await
                .map_err(db_err)?
            {
                return Err(PaymentError::NotFound(format!(
                    "Daire bulunamadı: {}",
                    unit_id
                )));
            }
            if let Some(des) = designation.as_ref() {
                super::payment_designation::ensure_collectable_in_transaction(&tx, unit_num, des)
                    .await?;
            }
            let mut dues: Vec<DuesLiability> = crate::db::tx_load_open_dues(&tx, unit_num)
                .await
                .map_err(db_err)?
                .into_iter()
                .map(|d| calc.calculate_delay_penalty(d, today))
                .collect();
            let mut histories = std::collections::HashMap::new();
            for d in dues
                .iter()
                .filter(|d| d.penalty_accrued_through.is_some_and(|t| t > today))
            {
                let due_num = crate::db::require_id("dues liability", &d.id)
                    .map_err(PaymentError::Invalid)?;
                histories.insert(
                    d.id.clone(),
                    crate::db::tx_load_due_principal_payments(&tx, due_num)
                        .await
                        .map_err(db_err)?,
                );
            }
            let rewinds = rewind_penalties(&calc, &mut dues, &histories, today);
            let (lines, surplus, designated_any) = allocate(&mut dues)?;
            let reevaluations =
                finish_penalty_reevaluation(&calc, &mut dues, rewinds, &lines, today);

            if let Some(preview) = preview {
                *preview = Some(allocation_preview(&dues, &lines, surplus));
                // Dropping the transaction rolls it back.
                return Ok(build_receipt(&ctx, &dues, &lines, surplus, 0));
            }

            let sequence =
                crate::db::tx_next_receipt_sequence(&tx, site_num, LEDGER_KIND_COLLECTION)
                    .await
                    .map_err(db_err)?;
            let mut receipt = build_receipt(&ctx, &dues, &lines, surplus, sequence);
            crate::db::tx_insert_receipt(&tx, &mut receipt, site_num, unit_num)
                .await
                .map_err(db_err)?;
            let mut entry = build_entry(&ctx, &receipt);
            entry.description = entry_description(
                req.description.as_deref(),
                designation.as_ref().or(transfer_designation.as_ref()),
                designated_any,
            );
            entry.id = match unmatched_entry.as_deref() {
                Some(uid) => {
                    let entry_num = crate::db::require_id("payment entry", uid)
                        .map_err(PaymentError::Invalid)?;
                    crate::db::tx_claim_unmatched_entry(&tx, entry_num, site_num, unit_num, payment_amount, receipt.id)
                        .await
                        .map_err(db_err)?
                        .ok_or_else(|| {
                            PaymentError::Conflict(format!(
                                "Payment entry {} is not an open UNMATCHED entry of ₺{:.2} for this unit",
                                uid, payment_amount
                            ))
                        })?
                }
                None => crate::db::tx_insert_entry(&tx, &entry, site_num, unit_num)
                    .await
                    .map_err(db_err)?,
            };
            for line in &lines {
                let mut d = dues[line.due_index].clone();
                // A re-evaluated liability is settled against its stored penalty
                // first and lowered afterwards, so no row is ever inconsistent.
                if let Some(re) = reevaluations.iter().find(|r| r.due.id == d.id) {
                    d.delay_penalty = re.original.delay_penalty;
                    // Not settled until the reevaluation below lowers the penalty;
                    // the status check constraint ties PAID to the stored penalty.
                    d.status = DebtStatus::Overdue;
                }
                crate::db::tx_settle_due(
                    &tx,
                    entry.id,
                    &d,
                    line.settlement.principal,
                    line.settlement.penalty,
                )
                .await
                .map_err(db_err)?;
            }
            for re in &reevaluations {
                let due_num = crate::db::require_id("dues liability", &re.due.id)
                    .map_err(PaymentError::Invalid)?;
                crate::db::tx_apply_penalty_reevaluation(
                    &tx,
                    due_num,
                    re.due.delay_penalty,
                    re.refund,
                )
                .await
                .map_err(db_err)?;
                // STORY-07-13 day rows dated after the payment were computed on the
                // principal before it; rewrite them with the stored figure.
                let deleted = crate::db::tx_delete_late_fee_accruals_after(&tx, due_num, today)
                    .await
                    .map_err(db_err)?;
                if deleted > 0 {
                    let mut rows = crate::services::late_fee_service::rewritten_accruals(
                        &site_id,
                        &re.original,
                        &re.payments,
                        today,
                        re.original.penalty_accrued_through.unwrap_or(today),
                    );
                    for row in rows.iter_mut() {
                        row.id = crate::db::finance_records::insert(&*tx, row)
                            .await
                            .map_err(db_err)?;
                    }
                    accrual_rewrites.push(AccrualRewrite {
                        due_id: re.due.id.clone(),
                        after: today,
                        rows,
                    });
                }
                if re.reversed > Decimal::ZERO {
                    let mut adjustment = penalty_reevaluation_adjustment(
                        &site_id,
                        re,
                        &receipt.receipt_number,
                        booked_on,
                        self.state.clock.now(),
                    );
                    adjustment.id = crate::db::finance_records::insert(&*tx, &adjustment)
                        .await
                        .map_err(db_err)?;
                    adjustments.push(adjustment);
                }
                if re.refund > Decimal::ZERO {
                    crate::db::tx_credit_advance(
                        &tx,
                        unit_num,
                        &credit_debtor,
                        "ADJUSTMENT_CREDIT",
                        re.refund,
                        Some(&receipt.receipt_number),
                        Some("Gecikme tazminatı yeniden hesaplandı; fazla ödenen tutar avansa aktarıldı"),
                    )
                    .await
                    .map_err(db_err)?;
                }
            }
            if surplus > Decimal::ZERO {
                crate::db::tx_credit_advance(
                    &tx,
                    unit_num,
                    &credit_debtor,
                    "PAYMENT_SURPLUS",
                    surplus,
                    Some(&receipt.receipt_number),
                    Some("Fazla ödeme avans bakiyesine aktarıldı"),
                )
                .await
                .map_err(db_err)?;
            }
            if let Some(key) = idempotency_key.as_deref() {
                crate::db::tx_store_idempotency_key(&tx, site_num, key, receipt.id)
                    .await
                    .map_err(db_err)?;
            }
            tx.commit().await.map_err(|e| {
                PaymentError::Unavailable(format!("Payment was not recorded: {}", e))
            })?;
            penalty_refund = reevaluations.iter().map(|r| r.refund).sum();
            let touched: Vec<DuesLiability> =
                lines.iter().map(|l| dues[l.due_index].clone()).collect();
            (receipt, touched, entry)
        } else {
            // No database (tests / demo): same allocation on the in-memory ledger.
            let inner = self.state.inner.read().await;
            if let Some(uid) = unmatched_entry.as_deref() {
                let open = inner.homeowner_payments.iter().any(|h| {
                    h.id == uid
                        && h.status == PaymentMatchStatus::Pending
                        && h.amount == payment_amount
                        && crate::auth::same_id(&h.unit_id, &unit.id)
                });
                if !open {
                    return Err(PaymentError::Conflict(format!(
                        "Payment entry {} is not an open UNMATCHED entry of ₺{:.2} for this unit",
                        uid, payment_amount
                    )));
                }
            }
            let mut dues: Vec<DuesLiability> = inner
                .dues
                .iter()
                .filter(|d| d.status.is_collectable() && crate::auth::same_id(&d.unit_id, &unit.id))
                .cloned()
                .map(|d| calc.calculate_delay_penalty(d, today))
                .collect();
            let next_seq = next_memory_sequence(&inner, &site_id, LEDGER_KIND_COLLECTION);
            let next_receipt_id = inner
                .payment_receipts
                .iter()
                .map(|r| r.id)
                .max()
                .unwrap_or(0)
                + 1;
            let next_entry_id = inner
                .payment_entries
                .iter()
                .map(|e| e.id)
                .max()
                .unwrap_or(0)
                + 1;
            let issuer = Issuer::of(&inner, &site_id);
            let due_ids: Vec<String> = dues
                .iter()
                .filter(|d| d.penalty_accrued_through.is_some_and(|t| t > today))
                .map(|d| d.id.clone())
                .collect();
            let histories = memory_principal_histories(&inner, &due_ids);
            let mut next_adjustment_id = inner
                .finance
                .adjustments
                .iter()
                .map(|a| a.id)
                .max()
                .unwrap_or(0)
                + 1;
            drop(inner);
            let rewinds = rewind_penalties(&calc, &mut dues, &histories, today);
            let (lines, surplus, designated_any) = allocate(&mut dues)?;
            let reevaluations =
                finish_penalty_reevaluation(&calc, &mut dues, rewinds, &lines, today);
            if let Some(preview) = preview {
                *preview = Some(allocation_preview(&dues, &lines, surplus));
                return Ok(build_receipt(&ctx, &dues, &lines, surplus, 0));
            }
            let mut receipt = build_receipt(&ctx, &dues, &lines, surplus, next_seq);
            receipt.id = next_receipt_id;
            issuer.apply(&mut receipt);
            for re in &reevaluations {
                accrual_rewrites.push(AccrualRewrite {
                    due_id: re.due.id.clone(),
                    after: today,
                    rows: crate::services::late_fee_service::rewritten_accruals(
                        &site_id,
                        &re.original,
                        &re.payments,
                        today,
                        re.original.penalty_accrued_through.unwrap_or(today),
                    ),
                });
                if re.reversed > Decimal::ZERO {
                    let mut adjustment = penalty_reevaluation_adjustment(
                        &site_id,
                        re,
                        &receipt.receipt_number,
                        booked_on,
                        self.state.clock.now(),
                    );
                    adjustment.id = next_adjustment_id;
                    next_adjustment_id += 1;
                    adjustments.push(adjustment);
                }
                penalty_refund += re.refund;
            }
            let mut entry = build_entry(&ctx, &receipt);
            entry.id = unmatched_entry
                .as_deref()
                .and_then(crate::db::parse_id_to_i64)
                .unwrap_or(next_entry_id);
            entry.description = entry_description(
                req.description.as_deref(),
                designation.as_ref().or(transfer_designation.as_ref()),
                designated_any,
            );
            let touched: Vec<DuesLiability> =
                lines.iter().map(|l| dues[l.due_index].clone()).collect();
            (receipt, touched, entry)
        };

        // Apply the committed result to the in-memory view.
        let mut inner = self.state.inner.write().await;
        for settled in &settled_dues {
            if let Some(d) = inner
                .dues
                .iter_mut()
                .find(|d| crate::auth::same_id(&d.id, &settled.id))
            {
                let unit_key = d.unit_id.clone();
                *d = settled.clone();
                d.unit_id = unit_key;
            }
        }
        if receipt.allocated_advance > Decimal::ZERO {
            inner.adjust_advance(&unit.id, &credit_debtor, receipt.allocated_advance);
        }
        if penalty_refund > Decimal::ZERO {
            inner.adjust_advance(&unit.id, &credit_debtor, penalty_refund);
        }
        inner.finance.adjustments.extend(adjustments);
        for rewrite in accrual_rewrites {
            let stale = |a: &crate::models::LateFeeAccrual| {
                a.due_id == rewrite.due_id && a.accrual_date > rewrite.after
            };
            let had_rows = inner.finance.late_fee_accruals.iter().any(stale);
            // With PostgreSQL the rows were rewritten in the transaction (ids set);
            // in memory they are rewritten only where the daily job had written some.
            if !had_rows && rewrite.rows.iter().all(|r| r.id == 0) {
                continue;
            }
            inner.finance.late_fee_accruals.retain(|a| !stale(a));
            let mut next_id = inner
                .finance
                .late_fee_accruals
                .iter()
                .map(|a| a.id)
                .max()
                .unwrap_or(0)
                + 1;
            for mut row in rewrite.rows {
                if row.id == 0 {
                    row.id = next_id;
                    next_id += 1;
                }
                inner.finance.late_fee_accruals.push(row);
            }
        }
        if let Some(key) = idempotency_key.as_deref() {
            inner
                .payment_idempotency
                .insert(idempotency_slot(&site_id, key), receipt.id);
        }
        let cleared = receipt.allocated_principal + receipt.allocated_penalty;
        let match_status = if cleared > Decimal::ZERO && receipt.allocated_advance > Decimal::ZERO {
            PaymentMatchStatus::PartiallyMatched
        } else if cleared > Decimal::ZERO {
            PaymentMatchStatus::MatchedDebt
        } else {
            PaymentMatchStatus::MatchedAdvance
        };
        inner.payment_receipts.push(receipt.clone());
        let homeowner_id = match unmatched_entry.as_deref() {
            Some(uid) => uid.to_string(),
            None => format!("rec-{}", receipt.id),
        };
        if let Some(existing) = inner
            .payment_entries
            .iter_mut()
            .find(|e| unmatched_entry.is_some() && e.id == entry.id)
        {
            existing.settlement_status = SettlementStatus::Settled;
            existing.receipt_id = entry.receipt_id;
            existing.receipt_number = entry.receipt_number.clone();
        } else {
            if unmatched_entry.is_some() {
                // The pending row lives only in the legacy homeowner view.
                entry.external_reference = entry
                    .external_reference
                    .clone()
                    .or_else(|| Some(homeowner_id.clone()));
            }
            inner.payment_entries.push(entry);
        }
        if let Some(h) = inner
            .homeowner_payments
            .iter_mut()
            .find(|h| h.id == homeowner_id)
        {
            h.status = match_status;
            h.cleared_debt_amount = cleared;
            h.advance_credit_amount = receipt.allocated_advance;
            h.reference_code = h
                .reference_code
                .clone()
                .or_else(|| Some(receipt.receipt_number.clone()));
        } else {
            inner
                .homeowner_payments
                .push(crate::models::HomeownerPaymentRecord {
                    id: homeowner_id,
                    unit_id: unit.id.clone(),
                    block_id: unit.block_id.clone(),
                    unit_number: unit.unit_number,
                    homeowner_name: Some(req.payer_name.clone()),
                    amount: payment_amount,
                    payment_method: req.payment_channel,
                    reference_code: Some(receipt.receipt_number.clone()),
                    note: req.description.clone(),
                    status: match_status,
                    cleared_debt_amount: cleared,
                    advance_credit_amount: receipt.allocated_advance,
                    created_at: issued_at,
                });
        }
        Ok(receipt)
    }
}

/// Every open liability of the unit, oldest first, with what `lines` would put on it.
fn allocation_preview(
    dues: &[DuesLiability],
    lines: &[dues_ledger::AllocationLine],
    advance: Decimal,
) -> ManualPaymentPreview {
    let mut order: Vec<usize> = (0..dues.len()).collect();
    order.sort_by(|&a, &b| {
        (dues[a].due_date, &dues[a].period).cmp(&(dues[b].due_date, &dues[b].period))
    });
    let items = order
        .into_iter()
        .map(|index| {
            let due = &dues[index];
            let (applied_principal, applied_penalty) = lines
                .iter()
                .filter(|line| line.due_index == index)
                .fold((Decimal::ZERO, Decimal::ZERO), |(p, z), line| {
                    (p + line.settlement.principal, z + line.settlement.penalty)
                });
            ManualPaymentPreviewItem {
                due_id: due.id.clone(),
                period: due.period.clone(),
                expense_type: due.expense_type,
                debtor_type: due.debtor_type,
                applied_principal,
                applied_penalty,
                remaining: dues_ledger::outstanding(due),
            }
        })
        .filter(|item| {
            item.remaining > Decimal::ZERO
                || item.applied_principal + item.applied_penalty > Decimal::ZERO
        })
        .collect();
    ManualPaymentPreview { items, advance }
}
