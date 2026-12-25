//! Resident account statement (hesap ekstresi) with debt aging, SPEC-007 R2.
//!
//! Each debtor (owner, tenant) sees only their own liabilities, advance and
//! receipts; site staff see both. Figures are as of today: the KMK 20 penalty is
//! accrued to date, amounts are what is still unpaid.

use chrono::NaiveDate;
use rust_decimal::Decimal;

use crate::models::{
    IndependentUnit, PaymentReceipt, ResidentStatement, Role, StatementCorrection, StatementDebtor,
    StatementOpenItem, StatementReceipt, CORRECTION_REISSUE, CORRECTION_SPLIT_REISSUE,
    LEDGER_KIND_COLLECTION, REQUEST_APPROVED,
};
use crate::services::dues_ledger::{self, DEBTOR_OWNER, DEBTOR_TENANT};
use crate::services::finance_common::period_status_of;
use crate::services::resident_statement_timeline::period_timeline;
use crate::state::AppStateInner;

/// TBK 147/1: periodic payments are time-barred after five years.
const LIMITATION_DAYS: i64 = 5 * 365;

/// The persons liable for the liability `due_id`, including its joint owners.
fn due_liable_persons(inner: &AppStateInner, due_id: &str) -> Vec<i64> {
    let mut persons: Vec<i64> = Vec::new();
    if let Some(due) = inner
        .dues
        .iter()
        .find(|due| crate::auth::same_id(&due.id, due_id))
        .and_then(|due| due.liable_person_id)
    {
        persons.push(due);
    }
    for (joint_due_id, owners) in &inner.joint_liability_owners {
        if !crate::auth::same_id(joint_due_id, due_id) {
            continue;
        }
        for owner in owners {
            if !persons.contains(&owner.person_id) {
                persons.push(owner.person_id);
            }
        }
    }
    persons
}

/// Every person a correction concerns: the liability it corrected, the
/// liabilities it replaced and the person each replacement share belongs to.
/// A correction that cannot be attributed to any person belongs to nobody.
fn correction_persons(
    inner: &AppStateInner,
    correction: &crate::models::AccrualCorrection,
) -> Vec<i64> {
    let mut persons = due_liable_persons(inner, &correction.due_id);
    let mut extra: Vec<i64> = Vec::new();
    if let Some(due_id) = &correction.replacement_due_id {
        extra.extend(due_liable_persons(inner, due_id));
    }
    for due_id in &correction.replacement_due_ids {
        extra.extend(due_liable_persons(inner, due_id));
    }
    for share in &correction.replacement_shares {
        extra.extend(share.liable_person_id);
    }
    for person in extra {
        if !persons.contains(&person) {
            persons.push(person);
        }
    }
    persons
}

/// The roles a person still owes on `unit` under a collectable charge, in a
/// fixed order (owner before tenant) so a person liable in both roles always
/// resolves to the same role.
fn owed_roles(inner: &AppStateInner, unit: &IndependentUnit, person_id: i64) -> Vec<&'static str> {
    let owes = |role: crate::models::DebtorType| {
        inner.dues.iter().any(|due| {
            crate::auth::same_id(&due.unit_id, &unit.id)
                && due.status.is_collectable()
                && due.liable_person_id == Some(person_id)
                && due.debtor_type == role
        }) || inner
            .held_advances_for(&unit.id, Some(person_id), None)
            .iter()
            .any(|(_, held_role, _)| held_role == role.as_str())
    };
    // A joint owner owes alongside the charge's own debtor, and their share is
    // reported under the owner section, so joint liability always names `OWNER`.
    let is_joint_owner = inner.dues.iter().any(|due| {
        crate::auth::same_id(&due.unit_id, &unit.id)
            && due.status.is_collectable()
            && inner
                .joint_liability_owners
                .get(&due.id)
                .is_some_and(|owners| owners.iter().any(|owner| owner.person_id == person_id))
    });
    let mut roles: Vec<&'static str> = Vec::new();
    if owes(crate::models::DebtorType::Owner) || is_joint_owner {
        roles.push(DEBTOR_OWNER);
    }
    if owes(crate::models::DebtorType::Tenant) {
        roles.push(DEBTOR_TENANT);
    }
    roles
}

/// The debtor a signed-in resident is on `unit`, or `None` for site staff.
pub fn caller_debtor_role(
    inner: &AppStateInner,
    claims: &crate::auth::Claims,
    unit: &IndependentUnit,
    viewer_person_id: Option<i64>,
) -> Option<&'static str> {
    if claims.is_site_staff() {
        return None;
    }
    // Units reference parties as `person-<id>`; a durable person id beats the login id.
    if let Some(person_ref) = viewer_person_id.map(|id| format!("person-{id}")) {
        if unit.tenant_user_id.as_deref() == Some(person_ref.as_str()) {
            return Some(DEBTOR_TENANT);
        }
        if unit.owner_user_id.as_deref() == Some(person_ref.as_str()) {
            return Some(DEBTOR_OWNER);
        }
    }
    if unit
        .tenant_user_id
        .as_deref()
        .map(|t| crate::auth::same_id(t, &claims.sub))
        .unwrap_or(false)
    {
        return Some(DEBTOR_TENANT);
    }
    if unit
        .owner_user_id
        .as_deref()
        .map(|o| crate::auth::same_id(o, &claims.sub))
        .unwrap_or(false)
    {
        return Some(DEBTOR_OWNER);
    }
    // A predecessor whose only remaining tie to the unit is an unpaid charge
    // keeps the role that charge was accrued under, even after the unit changed
    // hands or stands vacant. `owed_roles` is ordered, so one person owing in
    // both roles always resolves to the same one.
    if let Some(person_id) = viewer_person_id {
        if let Some(role) = owed_roles(inner, unit, person_id).first() {
            return Some(role);
        }
    }
    // A household member: the tenant household when the unit is let, else the owner's.
    match claims.role {
        Role::HomeResident if unit.tenant_user_id.is_some() => Some(DEBTOR_TENANT),
        _ => Some(DEBTOR_OWNER),
    }
}

/// The flats of `site_id` the resident owns, rents or still owes on, each with
/// what they owe there. Empty for site staff and for a single flat.
pub fn viewer_units(
    inner: &AppStateInner,
    claims: &crate::auth::Claims,
    site_id: &str,
    viewer_person_id: Option<i64>,
    today: NaiveDate,
) -> Vec<crate::models::MyUnitDto> {
    let Some(person_id) = viewer_person_id else {
        return Vec::new();
    };
    if claims.is_site_staff() {
        return Vec::new();
    }
    let person_ref = format!("person-{person_id}");
    let is_viewer = |holder: &Option<String>| {
        holder.as_deref().is_some_and(|id| {
            id == person_ref
                || crate::auth::find_account(&inner.users, id)
                    .is_some_and(|u| u.person_id == Some(person_id))
        })
    };
    let mut units: Vec<crate::models::MyUnitDto> = inner
        .units
        .iter()
        .filter(|unit| crate::auth::same_id(&unit.site_id, site_id))
        .filter(|unit| {
            is_viewer(&unit.owner_user_id)
                || is_viewer(&unit.tenant_user_id)
                || inner.dues.iter().any(|due| {
                    due.status.is_collectable()
                        && due.liable_person_id == Some(person_id)
                        && crate::auth::same_id(&due.unit_id, &unit.id)
                })
        })
        .map(|unit| {
            let viewer = caller_debtor_role(inner, claims, unit, viewer_person_id);
            crate::models::MyUnitDto {
                unit_id: unit.id.clone(),
                block: inner.block_label(&unit.block_id),
                unit_number: unit.unit_number,
                outstanding: DebtScope::for_viewer(inner, unit, viewer, viewer_person_id, today)
                    .map_or(Decimal::ZERO, |scope| scope.outstanding()),
                virtual_iban: unit.virtual_iban.clone(),
            }
        })
        .collect();
    if units.len() < 2 {
        return Vec::new();
    }
    units.sort_by(|a, b| (&a.block, a.unit_number).cmp(&(&b.block, b.unit_number)));
    units
}

/// The unit's receipts `viewer` may read: every one for site staff, and for a
/// resident those they paid, those paid on their behalf, and those no person is
/// named on that fall to them (a relative's bank transfer, for instance).
pub fn visible_receipts<'a>(
    inner: &'a AppStateInner,
    unit: &'a IndependentUnit,
    viewer: Option<&'a str>,
    viewer_person_id: Option<i64>,
) -> impl Iterator<Item = &'a PaymentReceipt> + 'a {
    inner
        .payment_receipts
        .iter()
        .filter(move |r| crate::auth::same_id(&r.unit_id, &unit.id))
        .filter(move |r| {
            let Some(role) = viewer else { return true };
            let Some(person_id) = viewer_person_id else {
                return false;
            };
            if r.payer_person_id.is_some() || r.on_behalf_of_person_id.is_some() {
                return r.payer_person_id == Some(person_id)
                    || r.on_behalf_of_person_id == Some(person_id);
            }
            unnamed_receipt_falls_to(inner, unit, r, role, person_id)
        })
}

/// The persons whose own debt `due_id` is. An owner jointly liable for a
/// tenant charge (KMK 22) is not one: the tenant's payment of it stays private.
fn due_debtors(inner: &AppStateInner, due_id: &str) -> Vec<i64> {
    let tenant_charge = inner.dues.iter().find(|due| {
        crate::auth::same_id(&due.id, due_id) && due.debtor_type.as_str() == DEBTOR_TENANT
    });
    match tenant_charge {
        Some(due) => due.liable_person_id.into_iter().collect(),
        None => due_liable_persons(inner, due_id),
    }
}

/// A receipt naming no person belongs to whoever owed what it settled. When
/// nothing names them either (an advance, or unattributed charges), it belongs
/// to the current holder of the paying role, from the day their tenure began,
/// so a successor never reads a predecessor's payment.
fn unnamed_receipt_falls_to(
    inner: &AppStateInner,
    unit: &IndependentUnit,
    receipt: &PaymentReceipt,
    role: &str,
    person_id: i64,
) -> bool {
    let liable: Vec<i64> = receipt
        .allocation_breakdown
        .iter()
        .filter_map(|line| line.due_id.as_deref())
        .flat_map(|due_id| due_debtors(inner, due_id))
        .collect();
    if !liable.is_empty() {
        return liable.contains(&person_id);
    }
    if receipt.payer_role.as_str() != role {
        return false;
    }
    let holder = if role == DEBTOR_TENANT {
        unit.tenant_user_id.as_deref()
    } else {
        unit.owner_user_id.as_deref()
    };
    let holder_person = holder.and_then(|id| {
        inner
            .users
            .iter()
            .find(|u| u.id == id)
            .and_then(|u| u.person_id)
            .or_else(|| id.strip_prefix("person-").and_then(|p| p.parse().ok()))
    });
    if holder_person != Some(person_id) {
        return false;
    }
    let issued_on =
        crate::services::finance_common::site_today_at(inner, &unit.site_id, receipt.issued_at);
    !inner
        .unit_occupancies
        .get(&unit.id)
        .into_iter()
        .flatten()
        .any(|o| {
            o.is_active
                && o.person_id == person_id
                && o.role.as_str() == role
                && NaiveDate::parse_from_str(&o.start_date, "%Y-%m-%d")
                    .is_ok_and(|start| start > issued_on)
        })
}

/// Whether a resident may read an advance offset on `due_id`: the liability is
/// theirs, or it names nobody and was accrued under their role.
pub fn may_view_liability(
    inner: &AppStateInner,
    due_id: &str,
    viewer: Option<&str>,
    viewer_person_id: Option<i64>,
) -> bool {
    let Some(role) = viewer else { return true };
    let persons = due_debtors(inner, due_id);
    if persons.is_empty() {
        return inner
            .dues
            .iter()
            .any(|d| crate::auth::same_id(&d.id, due_id) && d.debtor_type.as_str() == role);
    }
    viewer_person_id.is_some_and(|pid| persons.contains(&pid))
}

/// The liabilities and advance a resident may see on a unit outside the
/// statement itself, taken from the statement's own debtor sections so both
/// always agree. A jointly liable tenant charge (KMK 22) is not the owner's
/// primary debt and is left to the statement, which lists it separately.
pub struct DebtScope {
    viewer_person_id: Option<i64>,
    sections: Vec<StatementDebtor>,
}

impl DebtScope {
    /// `None` for site staff, who see the whole unit.
    pub fn for_viewer(
        inner: &AppStateInner,
        unit: &IndependentUnit,
        viewer: Option<&str>,
        viewer_person_id: Option<i64>,
        today: NaiveDate,
    ) -> Option<Self> {
        viewer?;
        Some(Self {
            viewer_person_id,
            sections: debtor_sections(
                inner,
                unit,
                viewer,
                viewer_person_id,
                crate::authorization::StatementAccess::Current,
                today,
            ),
        })
    }

    /// What the viewer owes on the unit, late fees included.
    pub fn outstanding(&self) -> Decimal {
        self.sections.iter().map(|s| s.total_outstanding).sum()
    }

    pub fn includes(&self, due: &crate::models::DuesLiability) -> bool {
        let is_own =
            due.liable_person_id.is_some() && due.liable_person_id == self.viewer_person_id;
        is_own
            || self.sections.iter().any(|section| {
                section.debtor_type == due.debtor_type.as_str()
                    && match due.liable_person_id {
                        Some(person) => section.liable_person_id == Some(person),
                        None => !section.is_former,
                    }
            })
    }

    /// Open tenant charges the viewer is jointly liable for (KMK 22); never
    /// part of their own debt total.
    pub fn jointly_liable_total(&self) -> Decimal {
        self.sections.iter().map(|s| s.jointly_liable_total).sum()
    }

    pub fn advance(&self) -> Decimal {
        self.sections.iter().map(|s| s.advance_balance).sum()
    }
}

pub fn build_statement(
    inner: &AppStateInner,
    unit: &IndependentUnit,
    viewer: Option<&str>,
    today: NaiveDate,
) -> ResidentStatement {
    let viewer_person_id = viewer.and_then(|debtor| {
        let user_id = if debtor == DEBTOR_TENANT {
            unit.tenant_user_id.as_ref()
        } else {
            unit.owner_user_id.as_ref()
        }?;
        inner
            .users
            .iter()
            .find(|user| &user.id == user_id)
            .and_then(|user| user.person_id)
            .or_else(|| {
                user_id
                    .strip_prefix("person-")
                    .and_then(|p| p.parse::<i64>().ok())
            })
    });
    build_statement_for_person(inner, unit, viewer, viewer_person_id, today)
}

fn create_statement_debtor(
    debtor_type: &str,
    name: String,
    liable_person_id: Option<i64>,
    is_former: bool,
    advance_balance: Decimal,
    items: Vec<StatementOpenItem>,
    jointly_liable_open_items: Vec<StatementOpenItem>,
) -> StatementDebtor {
    let mut row = StatementDebtor {
        debtor_type: debtor_type.to_string(),
        name,
        liable_person_id,
        is_former,
        current_due: Decimal::ZERO,
        overdue_1_30_days: Decimal::ZERO,
        overdue_31_60_days: Decimal::ZERO,
        overdue_61_90_days: Decimal::ZERO,
        overdue_90_plus_days: Decimal::ZERO,
        principal_outstanding: Decimal::ZERO,
        penalty_outstanding: Decimal::ZERO,
        total_outstanding: Decimal::ZERO,
        advance_balance,
        held_advance_balance: Decimal::ZERO,
        open_items: Vec::new(),
        jointly_liable_total: jointly_liable_open_items
            .iter()
            .map(|item| item.total_outstanding)
            .sum(),
        jointly_liable_open_items,
        timeline: Vec::new(),
    };
    for i in &items {
        let bucket = match i.days_overdue {
            0 => &mut row.current_due,
            1..=30 => &mut row.overdue_1_30_days,
            31..=60 => &mut row.overdue_31_60_days,
            61..=90 => &mut row.overdue_61_90_days,
            _ => &mut row.overdue_90_plus_days,
        };
        *bucket += i.principal_outstanding;
        row.principal_outstanding += i.principal_outstanding;
        row.penalty_outstanding += i.penalty_outstanding;
        row.total_outstanding += i.total_outstanding;
    }
    row.open_items = items;
    row
}

/// One person's view of a unit's financial position.
///
/// `debtors` holds one section per liable person. A tenant charge with joint
/// owners therefore appears in the current owner's `jointly_liable_open_items`
/// and again in each former joint owner's section. That is intentional: the
/// sections are per debtor, so anything summing the unit's position must use
/// `total_outstanding` (as `unit_position` and `live_open_rows` do) and never
/// add `jointly_liable_total` to it, which would count the charge twice.
pub fn build_statement_for_person(
    inner: &AppStateInner,
    unit: &IndependentUnit,
    viewer: Option<&str>,
    viewer_person_id: Option<i64>,
    today: NaiveDate,
) -> ResidentStatement {
    build_statement_for_access(
        inner,
        unit,
        viewer,
        viewer_person_id,
        crate::authorization::StatementAccess::Current,
        today,
    )
}

/// The debtor sections of a statement, without its receipts and corrections,
/// for readers that only need to know who owes what.
fn debtor_sections(
    inner: &AppStateInner,
    unit: &IndependentUnit,
    viewer: Option<&str>,
    viewer_person_id: Option<i64>,
    access: crate::authorization::StatementAccess,
    today: NaiveDate,
) -> Vec<StatementDebtor> {
    let calc = crate::services::DuesCalculationService::new();
    let name_of = |uid: &Option<String>| {
        uid.as_ref()
            .and_then(|id| inner.users.iter().find(|u| &u.id == id))
            .map(|u| u.full_name.clone())
    };
    let name_of_person = |pid: i64| -> Option<String> {
        inner
            .users
            .iter()
            .find(|u| u.person_id == Some(pid) || u.id == format!("person-{pid}"))
            .map(|u| u.full_name.clone())
            .or_else(|| {
                inner
                    .unit_occupancies
                    .values()
                    .flat_map(|items| items.iter())
                    .find(|occ| occ.person_id == pid)
                    .map(|occ| occ.person_name.clone())
            })
    };
    // A person's exposure to the unit's tenant charges as a joint owner. It is
    // resolved per person, never suppressed by the viewer's primary role: a
    // former owner who now rents the same unit owes in both roles and must see
    // each obligation in its own section. Scoping the response to the caller's
    // sections is the final retain below.
    let joint_items_for_owner = |owner_pid: i64| -> Vec<StatementOpenItem> {
        let mut joint_items: Vec<StatementOpenItem> = inner
            .dues
            .iter()
            .filter(|due| {
                crate::auth::same_id(&due.unit_id, &unit.id)
                    && due.status.is_collectable()
                    && due.debtor_type.as_str() == DEBTOR_TENANT
                    && inner
                        .joint_liability_owners
                        .get(&due.id)
                        .is_some_and(|owners| {
                            owners.iter().any(|owner| owner.person_id == owner_pid)
                        })
            })
            .map(|stored| {
                let due = calc.calculate_delay_penalty(stored.clone(), today);
                let principal = dues_ledger::outstanding_principal(&due);
                let penalty = dues_ledger::outstanding_penalty(&due);
                let effective_due_date = due.fee_due_date();
                let days_overdue = (today - effective_due_date).num_days().max(0);
                StatementOpenItem {
                    due_id: due.id.clone(),
                    period: due.period.clone(),
                    period_status: period_status_of(inner, &unit.site_id, &due.period),
                    expense_type: due.expense_type.as_str().to_string(),
                    due_date: due.due_date,
                    effective_due_date,
                    charge_created_late: effective_due_date != due.due_date,
                    days_overdue,
                    principal_outstanding: principal,
                    penalty_outstanding: penalty,
                    total_outstanding: principal + penalty,
                    operating_budget_id: inner.dues_budget_basis.get(&due.id).cloned(),
                    limitation_warning: days_overdue > LIMITATION_DAYS,
                }
            })
            .filter(|item| item.total_outstanding > Decimal::ZERO)
            .collect();
        joint_items.sort_by_key(|item| item.due_date);
        joint_items
    };

    // Roles the viewer may read. A signed-in resident reads their own role, and a
    // former owner or tenant whose only remaining tie to the unit is a charge
    // they still owe keeps the role that charge was accrued under, so their own
    // historical section is built while every other role stays out of reach.
    let viewer_roles = viewer.map(|role| {
        let mut roles = vec![role];
        if let Some(pid) = viewer_person_id {
            for accrued_role in owed_roles(inner, unit, pid) {
                if !roles.contains(&accrued_role) {
                    roles.push(accrued_role);
                }
            }
        }
        roles
    });

    let mut debtors = Vec::new();
    for debtor in [DEBTOR_OWNER, DEBTOR_TENANT] {
        if viewer_roles
            .as_ref()
            .is_some_and(|roles| !roles.contains(&debtor))
        {
            continue;
        }

        let current_user_id = if debtor == DEBTOR_TENANT {
            unit.tenant_user_id.as_ref()
        } else {
            unit.owner_user_id.as_ref()
        };
        let current_person_id = current_user_id.and_then(|id| {
            inner
                .users
                .iter()
                .find(|u| &u.id == id)
                .and_then(|u| u.person_id)
                .or_else(|| {
                    id.strip_prefix("person-")
                        .and_then(|p| p.parse::<i64>().ok())
                })
        });
        // A holder without a login has no user row; their occupancy history still names them.
        let current_holder_name = current_person_id
            .and_then(name_of_person)
            .or_else(|| name_of(&current_user_id.cloned()));

        // Collect all open items for this role, grouped by liable person.
        let mut items_by_person: std::collections::BTreeMap<Option<i64>, Vec<StatementOpenItem>> =
            std::collections::BTreeMap::new();
        for stored in inner.dues.iter().filter(|d| {
            crate::auth::same_id(&d.unit_id, &unit.id)
                && d.status.is_collectable()
                && d.debtor_type.as_str() == debtor
        }) {
            let d = calc.calculate_delay_penalty(stored.clone(), today);
            let principal = dues_ledger::outstanding_principal(&d);
            let penalty = dues_ledger::outstanding_penalty(&d);
            let effective_due_date = d.fee_due_date();
            let days_overdue = (today - effective_due_date).num_days().max(0);
            let item = StatementOpenItem {
                due_id: d.id.clone(),
                period: d.period.clone(),
                period_status: period_status_of(inner, &unit.site_id, &d.period),
                expense_type: d.expense_type.as_str().to_string(),
                due_date: d.due_date,
                effective_due_date,
                charge_created_late: effective_due_date != d.due_date,
                days_overdue,
                principal_outstanding: principal,
                penalty_outstanding: penalty,
                total_outstanding: principal + penalty,
                operating_budget_id: inner.dues_budget_basis.get(&d.id).cloned(),
                limitation_warning: (today - d.due_date).num_days() > LIMITATION_DAYS,
            };
            if item.total_outstanding > Decimal::ZERO {
                items_by_person
                    .entry(stored.liable_person_id)
                    .or_default()
                    .push(item);
            }
        }

        // A section for every joint owner of the unit's tenant dues keeps their
        // joint obligations reachable; the final retain scopes to the caller.
        if debtor == DEBTOR_OWNER {
            for due in inner.dues.iter().filter(|d| {
                crate::auth::same_id(&d.unit_id, &unit.id)
                    && d.status.is_collectable()
                    && d.debtor_type.as_str() == DEBTOR_TENANT
            }) {
                if let Some(owners) = inner.joint_liability_owners.get(&due.id) {
                    for owner in owners {
                        if Some(owner.person_id) != current_person_id {
                            items_by_person.entry(Some(owner.person_id)).or_default();
                        }
                    }
                }
            }
        }

        // A held advance keeps a former person's section reachable after a move-out.
        for (pid, _, _) in inner.held_advances_for(&unit.id, None, Some(debtor)) {
            if Some(pid) != current_person_id {
                items_by_person.entry(Some(pid)).or_default();
            }
        }

        // Items for current role holder: unattributed items (None) and items stamped with current_person_id.
        let mut current_items = Vec::new();
        if let Some(items) = items_by_person.remove(&None) {
            current_items.extend(items);
        }
        if let Some(cur_pid) = current_person_id {
            if let Some(items) = items_by_person.remove(&Some(cur_pid)) {
                current_items.extend(items);
            }
        }
        current_items.sort_by_key(|i| i.due_date);

        let advance = inner.available_advance_of(&unit.id, debtor);
        let default_role_name = if debtor == DEBTOR_TENANT {
            "Kiracı"
        } else {
            "Kat Maliki"
        };

        // Determine if current role holder entry should be emitted.
        let should_emit_current = if debtor == DEBTOR_TENANT {
            current_holder_name.is_some() || !current_items.is_empty() || !advance.is_zero()
        } else {
            true
        };

        if should_emit_current {
            let current_name = current_holder_name.unwrap_or_else(|| default_role_name.to_string());
            let current_joint = if debtor == DEBTOR_OWNER {
                current_person_id
                    .map(joint_items_for_owner)
                    .unwrap_or_default()
            } else {
                Vec::new()
            };
            debtors.push(create_statement_debtor(
                debtor,
                current_name,
                current_person_id,
                false,
                advance,
                current_items,
                current_joint,
            ));
        }

        // Now process former debtors (each remaining entry in items_by_person is Some(pid))
        let mut former_entries = Vec::new();
        for (pid_opt, mut former_items) in items_by_person {
            let Some(pid) = pid_opt else { continue };
            former_items.sort_by_key(|i| i.due_date);
            let former_joint = if debtor == DEBTOR_OWNER {
                joint_items_for_owner(pid)
            } else {
                Vec::new()
            };
            let held_advance = inner.held_advance_of(&unit.id, &pid.to_string(), debtor);
            if former_items.is_empty() && former_joint.is_empty() && held_advance.is_zero() {
                continue;
            }
            let earliest_date = former_items
                .first()
                .map(|i| i.due_date)
                .into_iter()
                .chain(former_joint.first().map(|i| i.due_date))
                .min();
            let name = name_of_person(pid).unwrap_or_else(|| default_role_name.to_string());
            let row = create_statement_debtor(
                debtor,
                name,
                Some(pid),
                true,
                Decimal::ZERO,
                former_items,
                former_joint,
            );
            let mut row = row;
            row.held_advance_balance = held_advance;
            former_entries.push((earliest_date, row));
        }
        former_entries.sort_by_key(|(date, _)| *date);
        for (_, row) in former_entries {
            debtors.push(row);
        }
    }

    // A resident sees only their own sections. A predecessor with outstanding
    // items still sees their own (now former) section, never the current
    // holder's. Only a current relationship may fall back to the current
    // holder's section of the household role: a historical grant whose charge
    // no longer produces an open section yields an empty statement, so it can
    // never hand back somebody else's name, items or advance balance. Site
    // staff keep every section.
    if let Some(role) = viewer {
        match viewer_person_id {
            Some(pid) if debtors.iter().any(|d| d.liable_person_id == Some(pid)) => {
                debtors.retain(|d| d.liable_person_id == Some(pid));
            }
            _ if access == crate::authorization::StatementAccess::Current => {
                debtors.retain(|d| !d.is_former && d.debtor_type == role);
            }
            _ => debtors.clear(),
        }
    }

    for section in &mut debtors {
        section.timeline = period_timeline(inner, unit, section, today);
    }
    debtors
}

/// Builds the statement under the guard's access decision.
///
/// [`crate::authorization::StatementAccess::Current`] covers a current owner,
/// tenant or household member, so a caller with no attributed section may fall
/// back to the current holder's section of their household role. A
/// [`crate::authorization::StatementAccess::Historical`] grant is limited to the
/// caller's own sections: if the charge the grant was based on no longer
/// produces an open item, the statement is empty rather than somebody else's.
pub fn build_statement_for_access(
    inner: &AppStateInner,
    unit: &IndependentUnit,
    viewer: Option<&str>,
    viewer_person_id: Option<i64>,
    access: crate::authorization::StatementAccess,
    today: NaiveDate,
) -> ResidentStatement {
    let debtors = debtor_sections(inner, unit, viewer, viewer_person_id, access, today);

    let mut receipts: Vec<StatementReceipt> =
        visible_receipts(inner, unit, viewer, viewer_person_id)
            .map(|r| StatementReceipt {
                receipt_number: r.receipt_number.clone(),
                receipt_type: r.receipt_type.clone(),
                issued_at: r.issued_at,
                payer_role: r.payer_role.as_str().to_string(),
                payment_channel: r.payment_channel.as_str().to_string(),
                total_amount: r.total_amount,
                reversed: r.receipt_type == LEDGER_KIND_COLLECTION
                    && inner
                        .payment_receipts
                        .iter()
                        .any(|x| x.reverses_receipt_id == Some(r.id)),
            })
            .collect();
    receipts.sort_by_key(|r| std::cmp::Reverse(r.issued_at));
    receipts.truncate(50);

    // A resident reads only the corrections that concern them, resolved through
    // the liability each correction touched (or replaced) rather than through
    // the debtor role: after a sale or a move-out the role is shared with the
    // current holder. A correction that cannot be attributed to a person is
    // omitted for a resident, and site staff keep every one.
    let mut corrections: Vec<StatementCorrection> = inner
        .finance
        .corrections
        .iter()
        .filter(|c| c.status == REQUEST_APPROVED && crate::auth::same_id(&c.unit_id, &unit.id))
        .filter(|c| match (viewer, viewer_person_id) {
            (None, _) => true,
            (Some(_), Some(person_id)) => correction_persons(inner, c).contains(&person_id),
            (Some(_), None) => false,
        })
        .map(|c| StatementCorrection {
            correction_id: c.id,
            period: c.period.clone(),
            kind: c.kind.clone(),
            original_amount: c.principal_before.unwrap_or(c.amount),
            credited_amount: if c.kind == CORRECTION_REISSUE || c.kind == CORRECTION_SPLIT_REISSUE {
                c.principal_before.unwrap_or_default()
            } else {
                c.amount
            },
            reason: c.reason.clone(),
            decided_at: c.decided_at,
        })
        .collect();
    corrections.sort_by_key(|c| std::cmp::Reverse(c.correction_id));

    ResidentStatement {
        corrections,
        unit_id: unit.id.clone(),
        unit_label: inner.unit_label(&unit.block_id, unit.unit_number),
        as_of: today,
        debtors,
        receipts,
    }
}
