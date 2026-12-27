use super::*;
use crate::services::reconciliation_store::ReconciliationStore;

pub async fn process_bank_incoming_webhook(
    state: AppState,
    payload: BankIncomingWebhookRequest,
) -> Result<(StatusCode, Json<BankIncomingWebhookResponse>), (StatusCode, String)> {
    process_bank_incoming_webhook_scoped(state, payload, None).await
}

/// `account_scope`: the receiving site bank account when known; the payment's
/// idempotency key is then `BANK:<account>:<transaction_id>`, so two accounts
/// reusing a transaction id never share a receipt (O-3).
pub(crate) async fn process_bank_incoming_webhook_scoped(
    state: AppState,
    payload: BankIncomingWebhookRequest,
    account_scope: Option<i64>,
) -> Result<(StatusCode, Json<BankIncomingWebhookResponse>), (StatusCode, String)> {
    let clean_viban = payload.virtual_iban.replace(' ', "").to_uppercase();
    let store = crate::services::reconciliation_store::reconciliation_store(&state);
    let configured_bank_account = store
        .get_active_bank_account_site(&clean_viban)
        .await
        .map_err(|error| {
            (
                StatusCode::SERVICE_UNAVAILABLE,
                crate::error::sanitized("Receiving bank account could not be read", &error),
            )
        })?;
    let remembered_sender_mapping = if let Some(sender_iban) = payload.sender_iban.as_deref() {
        let clean_sender = sender_iban.replace(' ', "").to_uppercase();
        store
            .get_sender_iban_mapping(&clean_sender)
            .await
            .map_err(|error| {
                (
                    StatusCode::SERVICE_UNAVAILABLE,
                    crate::error::sanitized("Remembered sender IBAN could not be read", &error),
                )
            })?
    } else {
        None
    };
    let inner = state.inner.read().await;

    // Any earlier delivery of this transaction id (matched or not) to the same
    // site is a duplicate (transaction ids are unique per bank, not globally).
    let destination_site = inner
        .units
        .iter()
        .find(|u| {
            u.virtual_iban
                .as_ref()
                .map(|v| v.replace(' ', "").to_uppercase() == clean_viban)
                .unwrap_or(false)
        })
        .map(|u| u.site_id.clone())
        .or_else(|| {
            configured_bank_account
                .as_ref()
                .map(|(site_id, _)| site_id.clone())
        });
    let same_delivery = |m: &ReconciliationMatch| {
        m.transaction.transaction_id == payload.transaction_id
            && destination_site
                .as_deref()
                .map(|s| crate::auth::same_id(s, &m.site_id))
                .unwrap_or(true)
    };
    if inner.reconciliation_queue.iter().any(same_delivery) {
        let unit = inner
            .reconciliation_queue
            .iter()
            .find(|m| same_delivery(m))
            .and_then(|m| m.matched_unit_id.clone())
            .and_then(|uid| inner.units.iter().find(|u| u.id == uid).cloned());
        let mut resp = duplicate_webhook_response(payload.transaction_id);
        if let Some(u) = unit {
            resp.advance_payment = inner.advance_total(&u.id);
            resp.matched_unit_id = u.id;
            resp.matched_block = u.block_id;
            resp.matched_unit_number = u.unit_number;
        }
        return Ok((StatusCode::OK, Json(resp)));
    }

    // 1. Match unit by Virtual IBAN or Remembered Sender IBAN or Regular IBAN + Description / Sender Roster
    let in_dest = |u: &crate::models::IndependentUnit| {
        destination_site
            .as_deref()
            .map(|s| crate::auth::same_id(s, &u.site_id))
            .unwrap_or(false)
    };
    let mut is_virtual_iban = false;
    let mut match_mechanism = "Virtual IBAN";
    let mut unit_index = inner.units.iter().position(|u| {
        u.virtual_iban
            .as_ref()
            .map(|v| v.replace(' ', "").to_uppercase() == clean_viban)
            .unwrap_or(false)
    });

    if unit_index.is_some() {
        is_virtual_iban = true;
        match_mechanism = "Virtual IBAN";
    } else {
        // Priority 1: Check if sender_iban was previously remembered/authorized by site manager for a unit
        if let Some((saved_unit_id, mapped_site_id)) = remembered_sender_mapping.as_ref() {
            let belongs_to_destination = destination_site
                .as_deref()
                .map(|site_id| crate::auth::same_id(site_id, mapped_site_id))
                .unwrap_or(true);
            if belongs_to_destination {
                unit_index = inner.units.iter().position(|u| u.id == *saved_unit_id);
                if unit_index.is_some() {
                    match_mechanism = "Remembered Sender IBAN (Yönetici Tarafından Eşleştirilmiş Gönderici IBAN'ı)";
                }
            }
        }

        // Priority 2: Check if payment was sent to Site's Regular/Main Account IBAN,
        // or check narrative / description for block and flat
        if unit_index.is_none() {
            let desc = payload.description.as_deref().unwrap_or("");
            if let (Some((ref blk, unit_no)), Some(dest)) = (
                ReconciliationService::extract_block_and_flat(desc),
                destination_site.as_deref(),
            ) {
                // Scope candidates to the receiving site; block names repeat across sites.
                let site_units: Vec<_> = inner
                    .units
                    .iter()
                    .filter(|u| crate::auth::same_id(&u.site_id, dest))
                    .cloned()
                    .collect();
                let site_blocks: Vec<_> = inner
                    .blocks
                    .iter()
                    .filter(|b| crate::auth::same_id(&b.site_id, dest))
                    .cloned()
                    .collect();
                let matched_id = ReconciliationService::find_unit_by_block_and_flat(
                    &site_units,
                    &site_blocks,
                    blk,
                    unit_no,
                )
                .map(|u| u.id.clone());
                unit_index = matched_id
                    .as_deref()
                    .and_then(|id| inner.units.iter().position(|u| u.id == id));
                if unit_index.is_some() {
                    match_mechanism = "Regular IBAN & Narrative Matching (Açıklama Ayrıştırması)";
                }
            }
        }

        // Priority 3: Check sender name against registered unit payer names or resident roster
        if unit_index.is_none() {
            if let Some(ref sender) = payload.sender_name {
                let sender_lower = sender.to_lowercase();
                for (u_id, names) in &inner.unit_payer_names {
                    if names.iter().any(|n| {
                        let nl = n.to_lowercase();
                        sender_lower.contains(&nl) || nl.contains(&sender_lower)
                    }) {
                        unit_index = inner.units.iter().position(|u| u.id == *u_id && in_dest(u));
                        if unit_index.is_some() {
                            match_mechanism = "Regular IBAN & Registered Payer Name Matching (Kayıtlı Gönderen İsim Eşleşmesi)";
                            break;
                        }
                    }
                }

                if unit_index.is_none() {
                    for user in &inner.users {
                        if user.full_name.to_lowercase().contains(&sender_lower)
                            || sender_lower.contains(&user.full_name.to_lowercase())
                        {
                            unit_index = inner.units.iter().position(|u| {
                                u.owner_user_id.as_deref() == Some(&user.id) && in_dest(u)
                            });
                            if unit_index.is_some() {
                                match_mechanism =
                                    "Regular IBAN & Sender Name Matching (Gönderen İsim Eşleşmesi)";
                                break;
                            }
                        }
                    }
                }
            }
        }
    }

    let unit = match unit_index {
        Some(idx) => inner.units[idx].clone(),
        None => {
            // The unmatched transfer belongs to the site whose account received it;
            // an IBAN that is no site's account is rejected (never filed under site 1).
            let (bank_site_id, bank_account_id) = configured_bank_account
                .clone()
                .map(|(site_id, account_id)| (site_id, crate::domain::parse_id_to_i64(&account_id)))
                .ok_or_else(|| {
                    (
                        StatusCode::UNPROCESSABLE_ENTITY,
                        format!(
                            "Destination IBAN {} is not a site account or a unit's virtual IBAN",
                            payload.virtual_iban
                        ),
                    )
                })?;

            let txn_desc = payload.description.clone().unwrap_or_else(|| {
                format!("Site Ana Hesabı FAST Transferi: {}", payload.virtual_iban)
            });
            let match_seq = inner.reconciliation_queue.len() + 1;
            let receipt_seq = inner.reconciliation_queue.len() + 1;
            let match_id = format!("MATCH-{}", match_seq);
            let receipt_id = format!("DKN-UNM-{}", receipt_seq);

            let unmatched = ReconciliationMatch {
                match_id: match_id.clone(),
                site_id: bank_site_id.clone(),
                transaction: BankTransactionItem {
                    transaction_id: payload.transaction_id.clone(),
                    date: crate::services::finance_common::site_today(&inner, &bank_site_id),
                    amount: payload.amount,
                    currency: payload.currency.clone().unwrap_or_else(|| "TRY".to_string()),
                    description: txn_desc,
                    sender_name: payload.sender_name.clone(),
                    sender_iban: payload.sender_iban.clone(),
                    reference_no: Some(payload.transaction_id.clone()),
                },
                matched_unit_id: None,
                matched_block: None,
                matched_unit_number: None,
                matched_resident_name: None,
                confidence_score: 0,
                matched_due_id: None,
                outstanding_balance: None,
                amount_matches_balance: false,
                status: ReconciliationStatus::Unmatched,
                status_code: ReconciliationStatus::Unmatched.as_str().to_string(),
                notes: Some("Açıklama boş veya daire tespit edilemedi. Yönetici manuel eşleştirmesi bekliyor.".to_string()),
                assigned_unit_id: None,
                assigned_debtor_role: None,
            };
            // The transaction id is already claimed, so the unmatched transfer must be
            // durable: it waits in the reconciliation queue for manual matching.
            // The global lock is released for the write and re-taken for memory.
            drop(inner);
            if let Some(ref pool) = state.pool {
                crate::services::ReconciliationService::save_match_for_site(
                    pool,
                    &unmatched,
                    &unmatched.site_id,
                    bank_account_id.or(account_scope),
                )
                .await
                .map_err(|e| {
                    (
                        StatusCode::SERVICE_UNAVAILABLE,
                        crate::error::sanitized("Database write failed", &e),
                    )
                })?;
            }
            state
                .inner
                .write()
                .await
                .reconciliation_queue
                .push(unmatched);

            return Ok((
                StatusCode::OK,
                Json(BankIncomingWebhookResponse {
                    status: "UNMATCHED".to_string(),
                    transaction_id: payload.transaction_id,
                    matched_unit_id: "UNMATCHED".to_string(),
                    matched_block: "-".to_string(),
                    matched_unit_number: 0,
                    cleared_due_period: None,
                    cleared_amount: Decimal::ZERO,
                    remaining_debt: Decimal::ZERO,
                    advance_payment: Decimal::ZERO,
                    receipt_id,
                    message: "Para transferi site banka hesabına ulaştı fakat daire ile otomatik eşleştirilemedi. İşlem, Site Yöneticisinin manuel eşleştirmesi için EŞLEŞMEYENLER havuzuna eklendi.".to_string(),
                }),
            ));
        }
    };

    // A unit-level transfer with no payer identity must not guess between debtors.
    if is_virtual_iban
        && open_debtor_types(&inner, &unit.id).len() > 1
        && !payer_identified(&inner, &unit, payload.sender_name.as_deref())
    {
        let match_id = format!("{}{}", DEBTOR_REVIEW_PREFIX, payload.transaction_id);
        let receipt_id = format!("DKN-UNM-{}", inner.reconciliation_queue.len() + 1);
        let txn_desc = payload
            .description
            .clone()
            .unwrap_or_else(|| format!("Sanal IBAN FAST Transferi: {}", payload.virtual_iban));
        let held = ReconciliationMatch {
            match_id,
            site_id: unit.site_id.clone(),
            transaction: BankTransactionItem {
                transaction_id: payload.transaction_id.clone(),
                date: crate::services::finance_common::site_today(&inner, &unit.site_id),
                amount: payload.amount,
                currency: payload
                    .currency
                    .clone()
                    .unwrap_or_else(|| "TRY".to_string()),
                description: txn_desc,
                sender_name: payload.sender_name.clone(),
                sender_iban: payload.sender_iban.clone(),
                reference_no: Some(payload.transaction_id.clone()),
            },
            matched_unit_id: Some(unit.id.clone()),
            matched_block: Some(unit.block_id.clone()),
            matched_unit_number: Some(unit.unit_number),
            matched_resident_name: None,
            confidence_score: 0,
            matched_due_id: None,
            outstanding_balance: None,
            amount_matches_balance: false,
            status: ReconciliationStatus::Unmatched,
            status_code: ReconciliationStatus::Unmatched.as_str().to_string(),
            notes: Some(SEVERAL_OPEN_DEBTORS_REASON.to_string()),
            assigned_unit_id: None,
            assigned_debtor_role: None,
        };
        drop(inner);
        if let Some(p) = state.db_pool() {
            crate::services::ReconciliationService::save_match_for_site(
                p,
                &held,
                &held.site_id,
                account_scope,
            )
            .await
            .map_err(|e| {
                (
                    StatusCode::SERVICE_UNAVAILABLE,
                    crate::error::sanitized("Database write failed", &e),
                )
            })?;
        }
        state.inner.write().await.reconciliation_queue.push(held);
        return Ok((
            StatusCode::OK,
            Json(BankIncomingWebhookResponse {
                status: "UNMATCHED".to_string(),
                transaction_id: payload.transaction_id,
                matched_unit_id: unit.id,
                matched_block: unit.block_id,
                matched_unit_number: unit.unit_number,
                cleared_due_period: None,
                cleared_amount: Decimal::ZERO,
                remaining_debt: Decimal::ZERO,
                advance_payment: Decimal::ZERO,
                receipt_id,
                message: SEVERAL_OPEN_DEBTORS_REASON.to_string(),
            }),
        ));
    }

    // 2. Settle through the canonical ingestion path (SPEC-005 R1): TAH- receipt,
    // allocation rows, penalty-first waterfall, idempotent on the bank transaction.
    let (payer_role, payer_name) = resolve_payer(&inner, &unit, payload.sender_name.as_deref());
    let matched_resident_name = unit
        .owner_user_id
        .as_ref()
        .and_then(|uid| inner.users.iter().find(|u| &u.id == uid))
        .map(|u| u.full_name.clone());

    let txn_desc = payload.description.clone().unwrap_or_else(|| {
        if is_virtual_iban {
            format!("Sanal IBAN FAST Transferi: {}", payload.virtual_iban)
        } else {
            format!("Site Ana Hesabı FAST Transferi: {}", payload.virtual_iban)
        }
    });
    if payer_role == DebtorType::Tenant
        && crate::services::PaymentTrackingService::is_capital_expenditure_intent(&txn_desc)
    {
        let review_match = ReconciliationMatch {
            match_id: format!("CAPITAL-REVIEW:{}", payload.transaction_id),
            site_id: unit.site_id.clone(),
            transaction: BankTransactionItem {
                transaction_id: payload.transaction_id.clone(),
                date: crate::services::finance_common::site_today(&inner, &unit.site_id),
                amount: payload.amount,
                currency: payload.currency.clone().unwrap_or_else(|| "TRY".to_string()),
                description: txn_desc,
                sender_name: payload.sender_name.clone(),
                sender_iban: payload.sender_iban.clone(),
                reference_no: Some(payload.transaction_id.clone()),
            },
            matched_unit_id: Some(unit.id.clone()),
            matched_block: Some(unit.block_id.clone()),
            matched_unit_number: Some(unit.unit_number),
            matched_resident_name,
            confidence_score: 100,
            matched_due_id: None,
            outstanding_balance: None,
            amount_matches_balance: false,
            status: ReconciliationStatus::PendingApproval,
            status_code: ReconciliationStatus::PendingApproval.as_str().to_string(),
            notes: Some("Açıklamada demirbaş niyeti var. Malik borcuna işlem için yöneticinin açık onayı bekleniyor.".to_string()),
            assigned_unit_id: None,
            assigned_debtor_role: None,
        };
        drop(inner);
        if let Some(ref pool) = state.pool {
            crate::services::ReconciliationService::save_match_for_site(
                pool,
                &review_match,
                &review_match.site_id,
                account_scope,
            )
            .await
            .map_err(|e| {
                (
                    StatusCode::SERVICE_UNAVAILABLE,
                    crate::error::sanitized("Database write failed", &e),
                )
            })?;
        }
        state
            .inner
            .write()
            .await
            .reconciliation_queue
            .push(review_match);
        return Ok((
            StatusCode::ACCEPTED,
            Json(BankIncomingWebhookResponse {
                status: "PENDING_REVIEW".to_string(),
                transaction_id: payload.transaction_id,
                matched_unit_id: unit.id,
                matched_block: unit.block_id,
                matched_unit_number: unit.unit_number,
                cleared_due_period: None,
                cleared_amount: Decimal::ZERO,
                remaining_debt: Decimal::ZERO,
                advance_payment: Decimal::ZERO,
                receipt_id: String::new(),
                message: "Capital payment intent needs manager review before allocation."
                    .to_string(),
            }),
        ));
    }
    // A transfer to the flat's own virtual IBAN from somebody who is not on the
    // unit still settles the current debtor's charges instead of sitting as
    // advance while the flat stays overdue (#1774).
    let payer_person_id = (is_virtual_iban
        && !payer_identified(&inner, &unit, payload.sender_name.as_deref())
        && resolve_payer_with_assignment(&inner, &unit, payload.sender_name.as_deref(), None)
            .is_ok_and(|(_, _, person)| person.is_none()))
    .then(|| debtor_on_record(&inner, &unit, payer_role))
    .flatten();
    drop(inner);

    let txn_desc = payload.description.clone().unwrap_or_else(|| {
        if is_virtual_iban {
            format!("Sanal IBAN FAST Transferi: {}", payload.virtual_iban)
        } else {
            format!("Site Ana Hesabı FAST Transferi: {}", payload.virtual_iban)
        }
    });
    let named_period = crate::services::dues_ledger::transfer_period_designation(&txn_desc)
        .map(|designation| designation.periods.join(", "));
    let receipt = crate::services::PaymentTrackingService::new(state.clone())
        .record_and_allocate_payment(crate::models::RecordManualPaymentRequest {
            site_id: Some(unit.site_id.clone()),
            unit_id: unit.id.clone(),
            amount: payload.amount,
            payer_name,
            payer_role,
            payer_person_id,
            payment_channel: if is_virtual_iban {
                PaymentChannel::VirtualIban
            } else {
                PaymentChannel::BankTransfer
            },
            description: Some(txn_desc.clone()),
            payment_date: None,
            value_date: payload.value_date,
            idempotency_key: Some(match account_scope {
                Some(account) => format!("BANK:{}:{}", account, payload.transaction_id),
                None => format!("BANK:{}", payload.transaction_id),
            }),
            designation: None,
            settles_owner_capital_dues: false,
            settles_tenant_joint_liability: false,
            external_reference: Some(payload.transaction_id.clone()),
            designate_from_description: true,
            settles_unmatched_entry_id: None,
        })
        .await
        .map_err(payment_error_status)?;

    let mut inner = state.inner.write().await;
    let cleared_amount = receipt.allocated_principal + receipt.allocated_penalty;
    let cleared_period = receipt
        .allocation_breakdown
        .first()
        .map(|b| b.period.clone());
    let surplus = receipt.allocated_advance;
    let total_advance = inner.advance_total(&unit.id);
    let remaining_debt: Decimal = inner
        .dues
        .iter()
        .filter(|d| d.unit_id == unit.id && d.status.is_collectable())
        .map(|d| d.total_amount)
        .sum();

    let unit_block_desc = inner.block_label(&unit.block_id);

    let allocations_still_open = receipt.allocation_breakdown.iter().any(|line| {
        line.due_id.as_ref().is_some_and(|id| {
            inner
                .dues
                .iter()
                .any(|due| crate::auth::same_id(&due.id, id) && due.status.is_collectable())
        })
    });
    let message = if let Some(ref period) = cleared_period {
        if surplus > Decimal::ZERO {
            format!(
                "₺{} dues settlement cleared for {} (Unit {} D:{}). Surplus of ₺{} credited as advance payment (Avans Bakiye: ₺{}). Receipt {}.",
                cleared_amount, period, unit_block_desc, unit.unit_number, surplus, total_advance, receipt.receipt_number
            )
        } else {
            format!(
                "₺{} dues settlement successfully cleared and matched to unit {} D:{} via {}. Receipt {}.",
                cleared_amount, unit_block_desc, unit.unit_number, match_mechanism, receipt.receipt_number
            )
        }
    } else if let Some(period) = named_period.as_deref() {
        format!(
            "No eligible dues for {}. Full payment of ₺{} credited as advance payment. Receipt {}.",
            period, payload.amount, receipt.receipt_number
        )
    } else {
        format!(
            "No outstanding dues for unit {} D:{}. Full payment of ₺{} credited as advance payment (Avans Bakiye: ₺{}) via {}. Receipt {}.",
            unit_block_desc, unit.unit_number, payload.amount, total_advance, match_mechanism, receipt.receipt_number
        )
    };

    let notes = if let Some(ref period) = cleared_period {
        if allocations_still_open {
            format!(
                "{} aidatına ödeme işlendi • Borç bakiyesi devam ediyor",
                period
            )
        } else if surplus > Decimal::ZERO {
            let surplus_str = format!("{:.2}", surplus).replace('.', ",");
            format!(
                "{} aidatı ödendi • ₺{} avans bakiyenize aktarıldı",
                period, surplus_str
            )
        } else {
            format!("{} aidat borcu kapatıldı", period)
        }
    } else if let Some(period) = named_period.as_deref() {
        format!(
            "{} {}",
            period,
            crate::handlers::NAMED_PERIOD_ADVANCE_NOTE_SUFFIX
        )
    } else {
        "Aktif borç bulunmuyor • Avans bakiyenize aktarıldı".to_string()
    };

    let match_seq = inner.reconciliation_queue.len() + 1;
    let today = crate::services::finance_common::site_today(&inner, &unit.site_id);
    inner.reconciliation_queue.push(ReconciliationMatch {
        match_id: format!("MATCH-{}", match_seq),
        site_id: unit.site_id.clone(),
        transaction: BankTransactionItem {
            transaction_id: payload.transaction_id.clone(),
            date: today,
            amount: payload.amount,
            currency: payload.currency.unwrap_or_else(|| "TRY".to_string()),
            description: txn_desc,
            sender_name: payload.sender_name,
            sender_iban: payload.sender_iban,
            reference_no: Some(receipt.receipt_number.clone()),
        },
        matched_unit_id: Some(unit.id.clone()),
        matched_block: Some(unit.block_id.clone()),
        matched_unit_number: Some(unit.unit_number),
        matched_resident_name,
        confidence_score: 100,
        matched_due_id: receipt
            .allocation_breakdown
            .first()
            .and_then(|b| b.due_id.clone()),
        outstanding_balance: Some(cleared_amount),
        amount_matches_balance: surplus == Decimal::ZERO,
        status: ReconciliationStatus::Approved,
        status_code: ReconciliationStatus::Approved.as_str().to_string(),
        notes: Some(notes),
        assigned_unit_id: None,
        assigned_debtor_role: None,
    });

    Ok((
        StatusCode::OK,
        Json(BankIncomingWebhookResponse {
            status: "CLEARED".to_string(),
            transaction_id: payload.transaction_id,
            matched_unit_id: unit.id,
            matched_block: unit.block_id.clone(),
            matched_unit_number: unit.unit_number,
            cleared_due_period: cleared_period,
            cleared_amount,
            remaining_debt,
            advance_payment: total_advance,
            receipt_id: receipt.receipt_number,
            message,
        }),
    ))
}
