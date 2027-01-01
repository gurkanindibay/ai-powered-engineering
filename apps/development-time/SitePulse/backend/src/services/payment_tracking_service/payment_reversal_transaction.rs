//! Reversal writes shared by standalone reversals and atomic reassignments.
use super::*;

pub(super) struct ReversalEffects {
    pub original: PaymentReceipt,
    pub reversal: PaymentReceipt,
    pub lines: Vec<(String, Decimal, Decimal)>,
    pub contra: PaymentEntry,
}

pub(super) struct ReversalInput<'a> {
    pub site_num: i64,
    pub identifier: &'a str,
    pub reason: &'a str,
    pub actor: &'a str,
    pub now: DateTime<Utc>,
    pub today: NaiveDate,
    /// When reassigning, lock both units before touching receipt counters.
    pub target_unit: Option<i64>,
}

pub(super) async fn tx_reverse_payment(
    tx: &deadpool_postgres::Transaction<'_>,
    input: ReversalInput<'_>,
) -> PaymentResult<(PaymentReceipt, Option<ReversalEffects>)> {
    let ReversalInput {
        site_num,
        identifier,
        reason,
        actor,
        now,
        today,
        target_unit,
    } = input;
    let db_err = |e: Box<dyn std::error::Error + Send + Sync>| {
        PaymentError::Unavailable(format!(
            "Reversal was not recorded: {}",
            crate::db::describe_db_error(e.as_ref())
        ))
    };
    let target = crate::db::tx_lock_entry_of_receipt(tx, site_num, identifier)
        .await
        .map_err(db_err)?
        .ok_or_else(|| PaymentError::NotFound(format!("Makbuz bulunamadı: {}", identifier)))?;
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
        return Ok((original, None));
    }
    check_reversible(&original, target.settlement_status)?;
    if target_unit.is_some() && is_virman(&original) {
        return Err(PaymentError::Conflict(
            super::payment_reassignment::VIRMAN_REASSIGNMENT_REFUSAL.to_string(),
        ));
    }
    let mut units = vec![target.unit_id];
    if let Some(unit) = target_unit {
        units.push(unit);
    }
    units.sort_unstable();
    units.dedup();
    for unit in units {
        if !crate::db::tx_lock_unit(tx, unit, site_num)
            .await
            .map_err(db_err)?
        {
            return Err(PaymentError::NotFound("Daire bulunamadı".to_string()));
        }
    }
    let allocations = crate::db::tx_load_entry_allocations(tx, target.entry_id)
        .await
        .map_err(db_err)?;
    let lines: Vec<(String, Decimal, Decimal)> = allocations
        .iter()
        .map(|(d, p, pen)| (d.id.clone(), *p, *pen))
        .collect();
    for (due_id, principal, penalty) in &lines {
        let due_num =
            crate::db::require_id("dues liability", due_id).map_err(PaymentError::Invalid)?;
        crate::db::tx_unsettle_due(tx, due_num, *principal, *penalty, today)
            .await
            .map_err(db_err)?;
    }
    let seq = crate::db::tx_next_receipt_sequence(tx, site_num, LEDGER_KIND_REVERSAL)
        .await
        .map_err(db_err)?;
    let mut reversal = build_reversal_receipt(&original, seq, reason, now);
    if original.allocated_advance > Decimal::ZERO {
        let debtor = advance_debtor_of(&original);
        let have = crate::db::tx_lock_advance(tx, target.unit_id, &debtor)
            .await
            .map_err(db_err)?;
        let reserved = crate::db::payment_ops_repository::tx_pending_exit_advance_reserved(
            tx,
            site_num,
            target.unit_id,
            &debtor,
        )
        .await
        .map_err(|error| db_err(Box::new(error)))?;
        let spendable = have - reserved;
        if target_unit.is_some() {
            super::payment_reassignment::check_reassignable_advance(&original, spendable)?;
        }
        if spendable < original.allocated_advance {
            return Err(PaymentError::Conflict(format!(
                        "The ₺{:.2} advance credited by {} has already been used (₺{:.2} left); reverse the later offsets first",
                        original.allocated_advance, original.receipt_number, spendable
                    )));
        }
        crate::db::tx_debit_advance(
            tx,
            target.unit_id,
            &debtor,
            "REFUND",
            original.allocated_advance,
            Some(&reversal.receipt_number),
            Some(&format!("{} iptali: {}", original.receipt_number, reason)),
        )
        .await
        .map_err(db_err)?;
    }
    if is_virman(&original) {
        crate::db::tx_credit_advance(
            tx,
            target.unit_id,
            original.payer_role.as_str(),
            "VIRMAN_REVERSAL",
            original.total_amount,
            Some(&reversal.receipt_number),
            Some(&format!(
                "{} virman iptali: {}",
                original.receipt_number, reason
            )),
        )
        .await
        .map_err(db_err)?;
        // Money of a payer who has left the role goes back to their hold (#2254).
        if let Some(payer) = original.payer_person_id {
            let role = original.payer_role.as_str();
            if !crate::db::tx_person_holds_role(tx, target.unit_id, payer, role)
                .await
                .map_err(db_err)?
            {
                crate::db::tx_hold_advance_for_person(
                    tx,
                    target.unit_id,
                    payer,
                    role,
                    original.total_amount,
                    &reversal.receipt_number,
                    &format!("{} virman iptali: {}", original.receipt_number, reason),
                )
                .await
                .map_err(db_err)?;
            }
        }
    }
    crate::db::tx_insert_receipt(tx, &mut reversal, site_num, target.unit_id)
        .await
        .map_err(db_err)?;
    let mut contra = build_contra_entry(&original, &reversal, target.entry_id, reason, actor);
    contra.id = crate::db::tx_insert_entry(tx, &contra, site_num, target.unit_id)
        .await
        .map_err(db_err)?;
    crate::db::tx_mark_entry_reversed(tx, target.entry_id)
        .await
        .map_err(db_err)?;
    Ok((
        original.clone(),
        Some(ReversalEffects {
            original,
            reversal,
            lines,
            contra,
        }),
    ))
}

pub(super) fn apply_reversal(
    inner: &mut crate::state::AppStateInner,
    effects: &ReversalEffects,
    today: NaiveDate,
) {
    for (due_id, principal, penalty) in &effects.lines {
        if let Some(d) = inner
            .dues
            .iter_mut()
            .find(|d| crate::auth::same_id(&d.id, due_id))
        {
            dues_ledger::unsettle(d, *principal, *penalty, today);
        }
    }
    if effects.original.allocated_advance > Decimal::ZERO {
        inner.adjust_advance(
            &effects.original.unit_id,
            &advance_debtor_of(&effects.original),
            -effects.original.allocated_advance,
        );
    }
    if is_virman(&effects.original) {
        let original = &effects.original;
        let role = original.payer_role.as_str();
        match original
            .payer_person_id
            .filter(|&payer| !inner.person_holds_unit_role(&original.unit_id, payer, role))
        {
            Some(payer) => inner.hold_advance(
                &original.unit_id,
                &payer.to_string(),
                role,
                original.total_amount,
            ),
            None => inner.adjust_advance(&original.unit_id, role, original.total_amount),
        }
    }
    if let Some(e) = inner
        .payment_entries
        .iter_mut()
        .find(|e| e.receipt_id == Some(effects.original.id))
    {
        e.settlement_status = SettlementStatus::Reversed;
    }
    inner.payment_entries.push(effects.contra.clone());
    inner.payment_receipts.push(effects.reversal.clone());
}
