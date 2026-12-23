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

/// Folded words of a name or of a bank's sender text.
fn name_words(text: &str) -> Vec<String> {
    crate::domain::fold_turkish(text)
        .split(|c: char| !c.is_alphanumeric())
        .filter(|word| !word.is_empty())
        .map(str::to_string)
        .collect()
}

/// Whether a payer text names the person: one holds all words of the other, in
/// order, as banks add words to a sender ("AHMET YILMAZ FAST").
fn names_person(payer: &str, person: &str) -> bool {
    let (payer, person) = (name_words(payer), name_words(person));
    let (short, long) = if payer.len() <= person.len() {
        (payer, person)
    } else {
        (person, payer)
    };
    !short.is_empty() && long.windows(short.len()).any(|words| words == short)
}

/// The debtor's name when the named payer is the unit's other party (an owner
/// paying the tenant's liability, or the reverse). Matched by name only: a payer
/// who is neither party gets `None`, so no debtor is named. An exact name of the
/// other party wins over a debtor's name it merely contains.
pub(super) fn third_party_debtor<'a>(
    payer_name: &str,
    debtor_role: DebtorType,
    owner_name: Option<&'a str>,
    tenant_name: Option<&'a str>,
) -> Option<&'a str> {
    let (debtor, other) = match debtor_role {
        DebtorType::Tenant => (tenant_name, owner_name),
        DebtorType::Owner => (owner_name, tenant_name),
    };
    let (debtor, other) = (debtor?, other?);
    let is_exactly = |name: &str| name_words(payer_name) == name_words(name);
    let pays_for_debtor = !is_exactly(debtor)
        && (is_exactly(other)
            || (names_person(payer_name, other) && !names_person(payer_name, debtor)));
    pays_for_debtor.then_some(debtor)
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
    (!names_person(&ctx.payer_name, debtor)).then(|| debtor.clone())
}

#[cfg(test)]
mod tests {
    use super::*;

    // covers: SC-09-04-15
    #[test]
    fn an_owner_sender_with_extra_bank_words_is_still_the_owner() {
        let (owner, tenant) = (Some("Ahmet Yılmaz"), Some("Oya Çelik"));
        let debtor = |payer| third_party_debtor(payer, DebtorType::Tenant, owner, tenant);

        assert_eq!(debtor("AHMET YILMAZ FAST"), tenant);
        assert_eq!(debtor("FAST OYA ÇELİK"), None);
        assert_eq!(debtor("Ahmet Yılmazer"), None);
        assert_eq!(debtor("Sevgi Şahin"), None);
    }

    #[test]
    fn an_exact_name_wins_over_a_contained_one() {
        let (owner, tenant) = (Some("Ali Kaya"), Some("Ali Kaya Demir"));

        assert_eq!(
            third_party_debtor("ALİ KAYA", DebtorType::Tenant, owner, tenant),
            tenant
        );
        assert_eq!(
            third_party_debtor("ALİ KAYA DEMİR", DebtorType::Tenant, owner, tenant),
            None
        );
    }
}
