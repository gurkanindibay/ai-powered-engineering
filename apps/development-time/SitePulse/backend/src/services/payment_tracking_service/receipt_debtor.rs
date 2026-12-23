//! Whose debt a receipt names when somebody else paid it.

use super::*;

/// Names of the people who have occupied the unit, by person id.
pub(super) async fn unit_people(
    state: &AppState,
    unit_id: &str,
) -> std::collections::HashMap<i64, String> {
    state
        .inner
        .read()
        .await
        .unit_occupancies
        .get(unit_id)
        .into_iter()
        .flatten()
        .map(|o| (o.person_id, o.person_name.clone()))
        .collect()
}

/// The debtor's name when the named payer is the unit's other party (an owner
/// paying the tenant's liability, or the reverse). Matched by name only: a payer
/// who is neither party gets `None`, so no debtor is named.
pub(super) fn third_party_debtor<'a>(
    payer_name: &str,
    debtor_role: DebtorType,
    owner_name: Option<&'a str>,
    tenant_name: Option<&'a str>,
) -> Option<&'a str> {
    let payer = crate::domain::fold_turkish(payer_name.trim());
    let is_payer = |name: &str| crate::domain::fold_turkish(name.trim()) == payer;
    let (debtor, other) = match debtor_role {
        DebtorType::Tenant => (tenant_name, owner_name),
        DebtorType::Owner => (owner_name, tenant_name),
    };
    let debtor = debtor?;
    (other.is_some_and(is_payer) && !is_payer(debtor)).then_some(debtor)
}

/// Whose debt a bank transfer settled when the sender is neither party of the
/// unit: the liable person of the settled liabilities, else the debtor on record.
pub(super) fn unrelated_payer_debtor(
    ctx: &ReceiptContext,
    dues: &[DuesLiability],
    lines: &[dues_ledger::AllocationLine],
) -> Option<String> {
    if !matches!(
        ctx.payment_channel,
        PaymentChannel::BankStatement | PaymentChannel::BankTransfer | PaymentChannel::VirtualIban
    ) {
        return None;
    }
    let mut liable: Vec<i64> = lines
        .iter()
        .filter_map(|l| dues[l.due_index].liable_person_id)
        .collect();
    liable.sort_unstable();
    liable.dedup();
    let on_record = match ctx.payer_role {
        DebtorType::Tenant => ctx.tenant_name.as_ref(),
        DebtorType::Owner => ctx.owner_name.as_ref(),
    };
    let debtor = match liable.as_slice() {
        [person] => ctx.unit_people.get(person).or(on_record),
        _ => on_record,
    }?;
    let payer = crate::domain::fold_turkish(ctx.payer_name.trim());
    let folded = crate::domain::fold_turkish(debtor.trim());
    (!payer.contains(&folded) && !folded.contains(&payer)).then(|| debtor.clone())
}
