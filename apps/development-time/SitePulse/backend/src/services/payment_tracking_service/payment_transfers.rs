use super::*;

impl PaymentTrackingService {
    /// Inter-ledger transfer (virman): moves advance balance onto open liabilities.
    ///
    /// `source_debtor` is whose advance is debited and `target_debtor` whose
    /// liabilities are settled (both default to OWNER). TENANT -> OWNER is the
    /// EPIC-09 §2.3 flow: the tenant's surplus pays the owner's capital dues on the
    /// owner's behalf (KMK 22 / TBK 314 rent offset). Only the amount that actually
    /// clears debt leaves the advance; with PostgreSQL the transfer is one
    /// transaction (O-1).
    pub async fn inter_ledger_transfer(
        &self,
        req: InterLedgerTransferRequest,
    ) -> PaymentResult<InterLedgerTransferResponse> {
        let site_id = req
            .site_id
            .clone()
            .filter(|s| !s.trim().is_empty())
            .ok_or_else(|| PaymentError::Invalid("site_id is required".to_string()))?;
        let unit_id = req.unit_id.clone();
        let transfer_amount = req.amount;
        if transfer_amount <= Decimal::ZERO || transfer_amount.scale() > 2 {
            return Err(PaymentError::Invalid(
                "Virman tutarı 0.00'dan büyük olmalıdır".to_string(),
            ));
        }
        let source = normalize_debtor(req.source_debtor.as_deref(), "source_debtor")?;
        let target = normalize_debtor(req.target_debtor.as_deref(), "target_debtor")?;

        let (unit, owner_name, tenant_name, owner_person_id, tenant_person_id) = {
            let inner = self.state.inner.read().await;
            let unit = inner
                .units
                .iter()
                .find(|u| {
                    crate::auth::same_id(&u.id, &unit_id)
                        && crate::auth::same_id(&u.site_id, &site_id)
                })
                .cloned()
                .ok_or_else(|| PaymentError::NotFound(format!("Daire bulunamadı: {}", unit_id)))?;
            let name_of = |uid: &Option<String>| {
                uid.as_ref()
                    .and_then(|id| inner.users.iter().find(|u| &u.id == id))
                    .map(|u| u.full_name.clone())
            };
            let person_id_of = |uid: &Option<String>| {
                uid.as_ref()
                    .and_then(|id| inner.users.iter().find(|u| &u.id == id))
                    .and_then(|user| user.person_id)
                    .or_else(|| {
                        uid.as_ref()
                            .and_then(|id| id.strip_prefix("person-"))
                            .and_then(|id| id.parse::<i64>().ok())
                    })
            };
            (
                unit.clone(),
                name_of(&unit.owner_user_id),
                name_of(&unit.tenant_user_id),
                person_id_of(&unit.owner_user_id),
                person_id_of(&unit.tenant_user_id),
            )
        };
        let payer_name = if source == dues_ledger::DEBTOR_OWNER {
            owner_name
                .clone()
                .unwrap_or_else(|| "Kat Maliki".to_string())
        } else {
            tenant_name.clone().unwrap_or_else(|| "Kiracı".to_string())
        };
        let now = self.state.clock.now();
        let today = {
            let inner = self.state.inner.read().await;
            crate::services::finance_common::local_date(&inner, &site_id, now)
        };
        let calc = crate::services::DuesCalculationService::new();
        let ctx = ReceiptContext {
            unit_people: Default::default(),
            site_id: site_id.clone(),
            unit_id: unit.id.clone(),
            unit_label: self
                .state
                .inner
                .read()
                .await
                .unit_label(&unit.block_id, unit.unit_number),
            payer_name,
            payer_role: DebtorType::from_str_loose(source),
            payer_person_id: if source == dues_ledger::DEBTOR_OWNER {
                owner_person_id
            } else {
                tenant_person_id
            },
            on_behalf_of_person_id: if source == dues_ledger::DEBTOR_TENANT
                && target == dues_ledger::DEBTOR_OWNER
            {
                owner_person_id
            } else {
                None
            },
            payment_channel: PaymentChannel::InterLedger,
            amount: Decimal::ZERO,
            issued_at: now,
            value_date: None,
            on_behalf_of_owner: source == dues_ledger::DEBTOR_TENANT
                && target == dues_ledger::DEBTOR_OWNER,
            owner_name,
            on_behalf_of_tenant: false,
            tenant_name,
            channel_reference: None,
            description: None,
            external_reference: None,
            advance_debtor: source.to_string(),
        };
        let insufficient = |have: Decimal| {
            format!(
                "Yetersiz avans bakiyesi ({}). Mevcut: ₺{:.2}, Talep Edilen: ₺{:.2}",
                source, have, transfer_amount
            )
        };
        let note = req.note.clone().unwrap_or_else(|| {
            format!(
                "Avans bakiyesinden borca virman yapıldı ({} -> {})",
                source, target
            )
        });
        let target_person_id = if target == dues_ledger::DEBTOR_OWNER {
            owner_person_id
        } else {
            tenant_person_id
        };
        let allocate = |dues: &mut Vec<DuesLiability>| {
            let candidates: Vec<usize> = dues_ledger::open_dues_for(dues, |_| true, target)
                .into_iter()
                .filter(|&i| dues[i].debtor_type.as_str().eq_ignore_ascii_case(target))
                .collect();
            let candidates =
                dues_ledger::filter_candidates_by_payer(dues, &candidates, &[], target_person_id);
            dues_ledger::allocate_waterfall(dues, &candidates, transfer_amount)
        };

        let (receipt, settled, entry) = if let Some(ref pool) = self.state.pool {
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
                    "Transfer was not recorded: {}",
                    crate::db::describe_db_error(e.as_ref())
                ))
            };
            // Tenant guardrail: from here on PostgreSQL row-level security
            // hides every other site's rows (V21).
            crate::db::tx_bind_tenant(&tx, site_num)
                .await
                .map_err(|e| db_err(e.into()))?;
            if !crate::db::tx_lock_unit(&tx, unit_num, site_num)
                .await
                .map_err(db_err)?
            {
                return Err(PaymentError::NotFound(format!(
                    "Daire bulunamadı: {}",
                    unit_id
                )));
            }
            let credit = crate::db::tx_lock_advance(&tx, unit_num, source)
                .await
                .map_err(db_err)?;
            let reserved = crate::db::payment_ops_repository::tx_pending_exit_advance_reserved(
                &tx, site_num, unit_num, source,
            )
            .await
            .map_err(|error| db_err(Box::new(error)))?;
            let spendable = credit - reserved;
            if spendable < transfer_amount {
                return Err(PaymentError::Conflict(insufficient(spendable)));
            }
            let mut dues: Vec<DuesLiability> = crate::db::tx_load_open_dues(&tx, unit_num)
                .await
                .map_err(db_err)?
                .into_iter()
                .map(|d| calc.calculate_delay_penalty(d, today))
                .collect();
            let (lines, unused) = allocate(&mut dues);
            let cleared = transfer_amount - unused;
            if cleared <= Decimal::ZERO {
                return Err(PaymentError::Conflict(
                    "Mahsup edilecek açık borç bulunamadı".to_string(),
                ));
            }
            let seq = crate::db::tx_next_receipt_sequence(&tx, site_num, LEDGER_KIND_COLLECTION)
                .await
                .map_err(db_err)?;
            let mut c = ctx;
            c.amount = cleared;
            let mut receipt = build_receipt(&c, &dues, &lines, Decimal::ZERO, seq);
            receipt
                .legal_statutory_note
                .get_or_insert_with(|| VIRMAN_NOTE.to_string());
            crate::db::tx_insert_receipt(&tx, &mut receipt, site_num, unit_num)
                .await
                .map_err(db_err)?;
            let mut entry = build_entry(&c, &receipt);
            entry.description = Some(note.clone());
            entry.id = crate::db::tx_insert_entry(&tx, &entry, site_num, unit_num)
                .await
                .map_err(db_err)?;
            for line in &lines {
                crate::db::tx_settle_due(
                    &tx,
                    entry.id,
                    &dues[line.due_index],
                    line.settlement.principal,
                    line.settlement.penalty,
                )
                .await
                .map_err(db_err)?;
            }
            crate::db::tx_debit_advance(
                &tx,
                unit_num,
                source,
                "VIRMAN_DEBIT",
                cleared,
                Some(&receipt.receipt_number),
                Some(&note),
            )
            .await
            .map_err(db_err)?;
            tx.commit().await.map_err(|e| {
                PaymentError::Unavailable(format!("Transfer was not recorded: {}", e))
            })?;
            let touched: Vec<DuesLiability> =
                lines.iter().map(|l| dues[l.due_index].clone()).collect();
            (receipt, touched, entry)
        } else {
            let inner = self.state.inner.read().await;
            let have = inner.available_advance_of(&unit.id, source);
            if have < transfer_amount {
                return Err(PaymentError::Conflict(insufficient(have)));
            }
            let mut dues: Vec<DuesLiability> = inner
                .dues
                .iter()
                .filter(|d| d.status.is_collectable() && crate::auth::same_id(&d.unit_id, &unit.id))
                .cloned()
                .map(|d| calc.calculate_delay_penalty(d, today))
                .collect();
            let seq = next_memory_sequence(&inner, &site_id, LEDGER_KIND_COLLECTION);
            let rid = inner
                .payment_receipts
                .iter()
                .map(|r| r.id)
                .max()
                .unwrap_or(0)
                + 1;
            let eid = inner
                .payment_entries
                .iter()
                .map(|e| e.id)
                .max()
                .unwrap_or(0)
                + 1;
            let issuer = Issuer::of(&inner, &site_id);
            drop(inner);
            let (lines, unused) = allocate(&mut dues);
            let cleared = transfer_amount - unused;
            if cleared <= Decimal::ZERO {
                return Err(PaymentError::Conflict(
                    "Mahsup edilecek açık borç bulunamadı".to_string(),
                ));
            }
            let mut c = ctx;
            c.amount = cleared;
            let mut receipt = build_receipt(&c, &dues, &lines, Decimal::ZERO, seq);
            receipt.id = rid;
            receipt
                .legal_statutory_note
                .get_or_insert_with(|| VIRMAN_NOTE.to_string());
            issuer.apply(&mut receipt);
            let mut entry = build_entry(&c, &receipt);
            entry.id = eid;
            entry.description = Some(note.clone());
            let touched: Vec<DuesLiability> =
                lines.iter().map(|l| dues[l.due_index].clone()).collect();
            (receipt, touched, entry)
        };

        let mut inner = self.state.inner.write().await;
        for d in &settled {
            if let Some(m) = inner
                .dues
                .iter_mut()
                .find(|x| crate::auth::same_id(&x.id, &d.id))
            {
                let key = m.unit_id.clone();
                *m = d.clone();
                m.unit_id = key;
            }
        }
        inner.adjust_advance(&unit.id, source, -receipt.total_amount);
        let remaining_advance = inner.advance_of(&unit.id, source).max(Decimal::ZERO);
        inner.payment_receipts.push(receipt.clone());
        inner.payment_entries.push(entry);

        Ok(InterLedgerTransferResponse {
            success: true,
            message: format!(
                "₺{:.2} tutarındaki avans bakiyesi başarıyla borca mahsup edildi.",
                receipt.total_amount
            ),
            receipt_number: receipt.receipt_number.clone(),
            transferred_amount: receipt.total_amount,
            remaining_advance_balance: remaining_advance,
            cleared_capital_due_amount: receipt.allocated_principal + receipt.allocated_penalty,
            verification_hash: receipt.verification_hash,
        })
    }

    /// Reverses a settled payment (SPEC-006 R2): issues an `IAD-YYYY-NNNNNN`
    /// reversal receipt, appends a contra entry (`REVERSAL`, linked by
    /// `reverses_entry_id`, with the reason and the operator), restores the paid
    /// amounts of every liability the payment settled, debits the advance it
    /// credited as `REFUND`, and moves the original entry SETTLED -> REVERSED.
    /// Nothing is updated in place except the liability state and the original's
    /// status (the ledger is append-only). One receipt is reversed at most once;
    /// asking again returns the existing reversal.
    ///
    /// A virman (`INTER_LEDGER`) receipt is reversed the same way, except that the
    /// advance it spent is credited back to the source debtor (`VIRMAN_REVERSAL`)
    /// instead of an advance being refunded (SPEC-007 R1).
    pub async fn reverse_payment(
        &self,
        req: ReversePaymentRequest,
        ctx: &crate::authorization::AuthzContext,
    ) -> PaymentResult<ReversePaymentResponse> {
        let mut response = self.reverse_in_ledger(req, ctx).await?;
        self.fill_unit_label(&mut response.reversal_receipt).await;
        Ok(response)
    }

    async fn reverse_in_ledger(
        &self,
        req: ReversePaymentRequest,
        ctx: &crate::authorization::AuthzContext,
    ) -> PaymentResult<ReversePaymentResponse> {
        let site_id = req
            .site_id
            .clone()
            .filter(|s| !s.trim().is_empty())
            .ok_or_else(|| PaymentError::Invalid("site_id is required".to_string()))?;
        let reason = req.reason.trim().to_string();
        if reason.chars().count() < 3 {
            return Err(PaymentError::Invalid(
                "A reversal reason of at least 3 characters is required".to_string(),
            ));
        }
        ctx.require(crate::models::Permission::PaymentReverse, &site_id)
            .map_err(|e| PaymentError::Forbidden(e.to_string()))?;
        let actor = ctx.claims.sub.trim();
        if actor.is_empty() {
            return Err(PaymentError::Invalid(
                "The operator reversing the payment must be known".to_string(),
            ));
        }
        let identifier = req.receipt.trim().to_string();
        let now = self.state.clock.now();
        let today = {
            let inner = self.state.inner.read().await;
            crate::services::finance_common::site_today_at(&inner, &site_id, now)
        };

        let existing_reversal = |inner: &crate::state::AppStateInner, original: &PaymentReceipt| {
            inner
                .payment_receipts
                .iter()
                .find(|r| r.reverses_receipt_id == Some(original.id))
                .cloned()
        };

        let (original, reversal, lines, contra) = if let Some(ref pool) = self.state.pool {
            let site_num =
                crate::db::require_id("site", &site_id).map_err(PaymentError::Invalid)?;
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
                    "Reversal was not recorded: {}",
                    crate::db::describe_db_error(e.as_ref())
                ))
            };
            // Tenant guardrail: from here on PostgreSQL row-level security
            // hides every other site's rows (V21).
            crate::db::tx_bind_tenant(&tx, site_num)
                .await
                .map_err(|e| db_err(e.into()))?;
            let target = crate::db::tx_lock_entry_of_receipt(&tx, site_num, &identifier)
                .await
                .map_err(db_err)?
                .ok_or_else(|| {
                    PaymentError::NotFound(format!("Makbuz bulunamadı: {}", identifier))
                })?;
            let original = target.receipt.clone();
            if original.receipt_type != LEDGER_KIND_COLLECTION
                || target.entry_type != LEDGER_KIND_COLLECTION
            {
                return Err(PaymentError::Conflict(format!(
                    "{} is a reversal receipt and cannot be reversed",
                    original.receipt_number
                )));
            }
            if target.settlement_status == SettlementStatus::Reversed {
                drop(tx);
                let rev = {
                    let inner = self.state.inner.read().await;
                    existing_reversal(&inner, &original)
                };
                return Ok(reversal_response(
                    rev.ok_or_else(|| {
                        PaymentError::NotFound("Reversal receipt not found".to_string())
                    })?,
                    &original,
                ));
            }
            check_reversible(&original, target.settlement_status)?;
            if !crate::db::tx_lock_unit(&tx, target.unit_id, site_num)
                .await
                .map_err(db_err)?
            {
                return Err(PaymentError::NotFound("Daire bulunamadı".to_string()));
            }
            let allocations = crate::db::tx_load_entry_allocations(&tx, target.entry_id)
                .await
                .map_err(db_err)?;
            let lines: Vec<(String, Decimal, Decimal)> = allocations
                .iter()
                .map(|(d, p, pen)| (d.id.clone(), *p, *pen))
                .collect();
            for (due_id, principal, penalty) in &lines {
                let due_num = crate::db::require_id("dues liability", due_id)
                    .map_err(PaymentError::Invalid)?;
                crate::db::tx_unsettle_due(&tx, due_num, *principal, *penalty, today)
                    .await
                    .map_err(db_err)?;
            }
            let seq = crate::db::tx_next_receipt_sequence(&tx, site_num, LEDGER_KIND_REVERSAL)
                .await
                .map_err(db_err)?;
            let mut reversal = build_reversal_receipt(&original, seq, &reason, now);
            if original.allocated_advance > Decimal::ZERO {
                let debtor = advance_debtor_of(&original);
                let have = crate::db::tx_lock_advance(&tx, target.unit_id, &debtor)
                    .await
                    .map_err(db_err)?;
                let reserved = crate::db::payment_ops_repository::tx_pending_exit_advance_reserved(
                    &tx,
                    site_num,
                    target.unit_id,
                    &debtor,
                )
                .await
                .map_err(|error| db_err(Box::new(error)))?;
                let spendable = have - reserved;
                if spendable < original.allocated_advance {
                    return Err(PaymentError::Conflict(format!(
                        "The ₺{:.2} advance credited by {} has already been used (₺{:.2} left); reverse the later offsets first",
                        original.allocated_advance, original.receipt_number, spendable
                    )));
                }
                crate::db::tx_debit_advance(
                    &tx,
                    target.unit_id,
                    &debtor,
                    "REFUND",
                    original.allocated_advance,
                    Some(&reversal.receipt_number),
                    Some(&format!(
                        "Reversal of {}: {}",
                        original.receipt_number, reason
                    )),
                )
                .await
                .map_err(db_err)?;
            }
            if is_virman(&original) {
                crate::db::tx_credit_advance(
                    &tx,
                    target.unit_id,
                    original.payer_role.as_str(),
                    "VIRMAN_REVERSAL",
                    original.total_amount,
                    Some(&reversal.receipt_number),
                    Some(&format!(
                        "Reversal of virman {}: {}",
                        original.receipt_number, reason
                    )),
                )
                .await
                .map_err(db_err)?;
            }
            crate::db::tx_insert_receipt(&tx, &mut reversal, site_num, target.unit_id)
                .await
                .map_err(db_err)?;
            let mut contra =
                build_contra_entry(&original, &reversal, target.entry_id, &reason, actor);
            contra.id = crate::db::tx_insert_entry(&tx, &contra, site_num, target.unit_id)
                .await
                .map_err(db_err)?;
            crate::db::tx_mark_entry_reversed(&tx, target.entry_id)
                .await
                .map_err(db_err)?;
            tx.commit().await.map_err(|e| {
                PaymentError::Unavailable(format!("Reversal was not recorded: {}", e))
            })?;
            (original, reversal, lines, contra)
        } else {
            let inner = self.state.inner.read().await;
            let original = inner
                .payment_receipts
                .iter()
                .find(|r| {
                    crate::auth::same_id(&r.site_id, &site_id)
                        && (r.receipt_number == identifier
                            || identifier.parse::<i64>().ok() == Some(r.id))
                })
                .cloned()
                .ok_or_else(|| {
                    PaymentError::NotFound(format!("Makbuz bulunamadı: {}", identifier))
                })?;
            if original.receipt_type != LEDGER_KIND_COLLECTION {
                return Err(PaymentError::Conflict(format!(
                    "{} is a reversal receipt and cannot be reversed",
                    original.receipt_number
                )));
            }
            let entry = inner
                .payment_entries
                .iter()
                .find(|e| e.receipt_id == Some(original.id))
                .cloned()
                .ok_or_else(|| {
                    PaymentError::NotFound(format!(
                        "{} has no ledger entry",
                        original.receipt_number
                    ))
                })?;
            if entry.settlement_status == SettlementStatus::Reversed {
                let rev = existing_reversal(&inner, &original).ok_or_else(|| {
                    PaymentError::NotFound("Reversal receipt not found".to_string())
                })?;
                return Ok(reversal_response(rev, &original));
            }
            check_reversible(&original, entry.settlement_status)?;
            if original.allocated_advance > Decimal::ZERO {
                let have =
                    inner.available_advance_of(&original.unit_id, &advance_debtor_of(&original));
                if have < original.allocated_advance {
                    return Err(PaymentError::Conflict(format!(
                        "The ₺{:.2} advance credited by {} has already been used (₺{:.2} left); reverse the later offsets first",
                        original.allocated_advance, original.receipt_number, have
                    )));
                }
            }
            let lines: Vec<(String, Decimal, Decimal)> = original
                .allocation_breakdown
                .iter()
                .filter_map(|b| {
                    b.due_id
                        .clone()
                        .map(|id| (id, b.principal_paid, b.penalty_paid))
                })
                .collect();
            for (due_id, principal, penalty) in &lines {
                let due = inner
                    .dues
                    .iter()
                    .find(|d| crate::auth::same_id(&d.id, due_id))
                    .ok_or_else(|| {
                        PaymentError::NotFound(format!("dues liability {} not found", due_id))
                    })?;
                if due.paid_principal < *principal || due.paid_penalty < *penalty {
                    return Err(PaymentError::Conflict(format!(
                        "dues liability {} cannot be un-allocated (already reduced)",
                        due_id
                    )));
                }
            }
            let seq = next_memory_sequence(&inner, &site_id, LEDGER_KIND_REVERSAL);
            let mut reversal = build_reversal_receipt(&original, seq, &reason, now);
            reversal.id = inner
                .payment_receipts
                .iter()
                .map(|r| r.id)
                .max()
                .unwrap_or(0)
                + 1;
            Issuer::of(&inner, &site_id).apply(&mut reversal);
            let mut contra = build_contra_entry(&original, &reversal, entry.id, &reason, actor);
            contra.id = inner
                .payment_entries
                .iter()
                .map(|e| e.id)
                .max()
                .unwrap_or(0)
                + 1;
            (original, reversal, lines, contra)
        };

        // Apply the committed reversal to the in-memory view.
        let mut inner = self.state.inner.write().await;
        for (due_id, principal, penalty) in &lines {
            if let Some(d) = inner
                .dues
                .iter_mut()
                .find(|d| crate::auth::same_id(&d.id, due_id))
            {
                dues_ledger::unsettle(d, *principal, *penalty, today);
            }
        }
        if original.allocated_advance > Decimal::ZERO {
            inner.adjust_advance(
                &original.unit_id,
                &advance_debtor_of(&original),
                -original.allocated_advance,
            );
        }
        if is_virman(&original) {
            inner.adjust_advance(
                &original.unit_id,
                original.payer_role.as_str(),
                original.total_amount,
            );
        }
        if let Some(e) = inner
            .payment_entries
            .iter_mut()
            .find(|e| e.receipt_id == Some(original.id))
        {
            e.settlement_status = SettlementStatus::Reversed;
        }
        inner.payment_entries.push(contra);
        inner.payment_receipts.push(reversal.clone());
        Ok(reversal_response(reversal, &original))
    }
}
