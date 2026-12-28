//! Four-eyes payout or inter-debtor transfer of an exiting resident's advance.

use rust_decimal::Decimal;

use crate::db::advance_exit_settlement_repository as repo;
use crate::models::{
    AdvanceExitSettlement, CreateAdvanceExitSettlementRequest, DecideAdvanceExitSettlementRequest,
};
use crate::services::finance_common::{
    conflict, invalid, money, opt_text, Caller, FinanceError, FinanceResult,
};
use crate::state::AppState;

const OWNER: &str = "OWNER";
const TENANT: &str = "TENANT";
const APPROVED: &str = "APPROVED";

fn map_repo_err(err: repo::ExitSettlementDbError) -> FinanceError {
    match err {
        repo::ExitSettlementDbError::Invalid(m) => invalid(m),
        repo::ExitSettlementDbError::Forbidden(m) => FinanceError::Forbidden(m),
        repo::ExitSettlementDbError::StepUp(m) => FinanceError::StepUp(m),
        repo::ExitSettlementDbError::NotFound(m) => crate::services::finance_common::not_found(m),
        repo::ExitSettlementDbError::Conflict(m) => conflict(m),
        repo::ExitSettlementDbError::Unavailable(m) => FinanceError::Unavailable(m),
    }
}

pub struct AdvanceExitSettlementService {
    state: AppState,
}

impl AdvanceExitSettlementService {
    pub fn new(state: &AppState) -> Self {
        Self {
            state: state.clone(),
        }
    }

    pub async fn create(
        &self,
        caller: &Caller,
        unit_id: &str,
        req: CreateAdvanceExitSettlementRequest,
    ) -> FinanceResult<AdvanceExitSettlement> {
        let ValidatedRequest {
            request_key,
            kind,
            source,
            target,
            amount,
            beneficiary_name,
            beneficiary_person_id,
            note,
        } = validate_request(&req)?;
        let site = parse_id("site", &caller.site_id)?;
        let unit = parse_id("unit", unit_id)?;
        let beneficiary_person = beneficiary_person_id
            .as_deref()
            .map(|id| parse_id("person", id))
            .transpose()?
            .ok_or_else(|| invalid("beneficiary_person_id is required for an exit settlement"))?;
        let pool = self.db_pool()?;
        let (settlement, created) = repo::create_settlement_in_db(
            pool,
            site,
            unit,
            beneficiary_person,
            &request_key,
            kind.as_str(),
            source,
            target,
            amount,
            &beneficiary_name,
            &note,
            &caller.actor(),
        )
        .await
        .map_err(map_repo_err)?;
        if created {
            self.state.inner.write().await.reserve_exit_advance(
                &settlement.unit_id,
                source,
                settlement.amount,
            );
        }
        Ok(settlement)
    }

    fn db_pool(&self) -> FinanceResult<&deadpool_postgres::Pool> {
        self.state
            .pool
            .as_ref()
            .ok_or_else(|| FinanceError::Unavailable("Database unavailable".into()))
    }

    pub async fn list(&self, caller: &Caller) -> FinanceResult<Vec<AdvanceExitSettlement>> {
        let site = parse_id("site", &caller.site_id)?;
        let pool = self.db_pool()?;
        repo::list_settlements_in_db(pool, site)
            .await
            .map_err(map_repo_err)
    }

    /// Lists settlements for `caller`'s site and reports whether `caller` is
    /// currently eligible to self-approve a pending request they submitted (SM-5).
    pub async fn list_with_self_approval(
        &self,
        caller: &Caller,
    ) -> FinanceResult<(Vec<AdvanceExitSettlement>, bool)> {
        let site = parse_id("site", &caller.site_id)?;
        let pool = self.db_pool()?;
        let settlements = repo::list_settlements_in_db(pool, site)
            .await
            .map_err(map_repo_err)?;
        let actor = caller.actor();
        let has_own_pending = settlements.iter().any(|row| {
            row.status == "PENDING"
                && sitepulse_domain::domain::self_approval::same_actor(&row.requested_by, &actor)
        });
        let can_self_approve =
            if has_own_pending && crate::db::parse_id_to_i64(&caller.user_id).is_some() {
                crate::db::payment_reassignment_repository::self_approval_allowed(
                    pool,
                    site,
                    &caller.user_id,
                    caller.role,
                    self.state.clock.now(),
                )
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?
            } else {
                false
            };
        Ok((settlements, can_self_approve))
    }

    /// Decides a pending exit settlement without step-up authentication.
    pub async fn decide(
        &self,
        caller: &Caller,
        settlement_id: i64,
        decision: DecideAdvanceExitSettlementRequest,
    ) -> FinanceResult<AdvanceExitSettlement> {
        self.decide_with_step_up(caller, settlement_id, decision, false)
            .await
    }

    /// Decides a pending exit settlement, allowing SM-5 sole-manager
    /// self-approval when `stepped_up` is true. Rejecting (`approve: false`)
    /// is also permitted for the requester without step-up to withdraw a
    /// pending settlement and release its advance reservation.
    pub async fn decide_with_step_up(
        &self,
        caller: &Caller,
        settlement_id: i64,
        decision: DecideAdvanceExitSettlementRequest,
        stepped_up: bool,
    ) -> FinanceResult<AdvanceExitSettlement> {
        if settlement_id <= 0 {
            return Err(invalid("settlement id must be positive"));
        }
        let reference = decision
            .payment_reference
            .as_deref()
            .map(str::trim)
            .filter(|v| !v.is_empty())
            .map(str::to_string);
        let decision_note = opt_text(&decision.note);
        let site = parse_id("site", &caller.site_id)?;
        let pool = self.db_pool()?;
        let approve = decision.approve;
        let ref_for_check = reference.as_deref();
        let actor_str = caller.actor();
        let decided = repo::decide_settlement_in_db(
            pool,
            site,
            settlement_id,
            approve,
            ref_for_check,
            decision_note,
            repo::ExitSettlementDecisionActor {
                actor: &actor_str,
                user_id: &caller.user_id,
                role: caller.role,
                stepped_up,
                now: self.state.clock.now(),
            },
            |settlement| {
                if approve {
                    if settlement.kind == "PAYOUT" && ref_for_check.is_none() {
                        return Err(repo::ExitSettlementDbError::Invalid(
                            "payment_reference is required to approve a payout".into(),
                        ));
                    }
                    if settlement.kind == "TRANSFER" && ref_for_check.is_some() {
                        return Err(repo::ExitSettlementDbError::Invalid(
                            "payment_reference is only valid for a payout".into(),
                        ));
                    }
                } else if ref_for_check.is_some() {
                    return Err(repo::ExitSettlementDbError::Invalid(
                        "payment_reference is only valid when approving a payout".into(),
                    ));
                }
                Ok(())
            },
        )
        .await
        .map_err(map_repo_err)?;
        let mut inner = self.state.inner.write().await;
        inner.release_exit_advance_reservation(
            &decided.unit_id,
            &decided.source_debtor,
            decided.amount,
        );
        if decided.status == APPROVED {
            let beneficiary = decided
                .beneficiary_person_id
                .as_deref()
                .and_then(crate::db::parse_id_to_i64);
            let mut remaining = decided.amount;
            if let Some(person) = beneficiary {
                let person_id = person.to_string();
                let held =
                    inner.held_advance_of(&decided.unit_id, &person_id, &decided.source_debtor);
                let from_hold = held.min(remaining);
                if from_hold > Decimal::ZERO {
                    inner.hold_advance(
                        &decided.unit_id,
                        &person_id,
                        &decided.source_debtor,
                        -from_hold,
                    );
                    remaining -= from_hold;
                }
            }
            if remaining > Decimal::ZERO {
                inner.adjust_advance(&decided.unit_id, &decided.source_debtor, -remaining);
            }
            if let Some(target) = decided.target_debtor.as_deref() {
                inner.adjust_advance(&decided.unit_id, target, decided.amount);
            }
            if decided.kind == "PAYOUT" {
                inner.finance.exit_payouts.push(decided.clone());
            }
        }
        Ok(decided)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum SettlementKind {
    Payout,
    Transfer,
}

impl SettlementKind {
    const fn as_str(self) -> &'static str {
        match self {
            Self::Payout => "PAYOUT",
            Self::Transfer => "TRANSFER",
        }
    }
}

fn parse_kind(raw: &str) -> FinanceResult<SettlementKind> {
    match raw.trim().to_ascii_uppercase().as_str() {
        "PAYOUT" => Ok(SettlementKind::Payout),
        "TRANSFER" => Ok(SettlementKind::Transfer),
        _ => Err(invalid("kind must be PAYOUT or TRANSFER")),
    }
}

fn parse_debtor(raw: &str) -> FinanceResult<&'static str> {
    match raw.trim().to_ascii_uppercase().as_str() {
        OWNER => Ok(OWNER),
        TENANT => Ok(TENANT),
        _ => Err(invalid("debtor must be OWNER or TENANT")),
    }
}

fn parse_id(kind: &str, raw: &str) -> FinanceResult<i64> {
    crate::db::require_id(kind, raw).map_err(invalid)
}

struct ValidatedRequest {
    request_key: String,
    kind: SettlementKind,
    source: &'static str,
    target: Option<&'static str>,
    amount: Decimal,
    beneficiary_name: String,
    beneficiary_person_id: Option<String>,
    note: Option<String>,
}

fn validate_request(req: &CreateAdvanceExitSettlementRequest) -> FinanceResult<ValidatedRequest> {
    let request_key = req.request_key.trim();
    if request_key.is_empty() || request_key.chars().count() > 100 {
        return Err(invalid("request_key must contain 1 to 100 characters"));
    }
    let amount = money(req.amount, "amount")?;
    let kind = parse_kind(&req.kind)?;
    let source = parse_debtor(&req.source_debtor)?;
    let beneficiary_name = req.beneficiary_name.trim();
    if beneficiary_name.is_empty() || beneficiary_name.chars().count() > 200 {
        return Err(invalid("beneficiary_name must contain 1 to 200 characters"));
    }
    let beneficiary_person_id = req
        .beneficiary_person_id
        .as_deref()
        .map(str::trim)
        .filter(|id| !id.is_empty())
        .map(str::to_string);
    if beneficiary_person_id.is_none() {
        return Err(invalid(
            "beneficiary_person_id is required for an exit settlement",
        ));
    }
    let target = match (
        kind,
        req.target_debtor
            .as_deref()
            .map(str::trim)
            .filter(|v| !v.is_empty()),
    ) {
        (SettlementKind::Payout, None) => None,
        (SettlementKind::Payout, Some(_)) => {
            return Err(invalid("target_debtor is only valid for a transfer"));
        }
        (SettlementKind::Transfer, Some(raw)) => {
            let target = parse_debtor(raw)?;
            if source == target {
                return Err(invalid("source_debtor and target_debtor must differ"));
            }
            Some(target)
        }
        (SettlementKind::Transfer, None) => {
            return Err(invalid("target_debtor is required for a transfer"));
        }
    };
    Ok(ValidatedRequest {
        request_key: request_key.to_string(),
        kind,
        source,
        target,
        amount,
        beneficiary_name: beneficiary_name.to_string(),
        beneficiary_person_id,
        note: opt_text(&req.note),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn request(
        kind: &str,
        source: &str,
        target: Option<&str>,
        amount: Decimal,
    ) -> CreateAdvanceExitSettlementRequest {
        CreateAdvanceExitSettlementRequest {
            request_key: "unit-test-key".to_string(),
            kind: kind.to_string(),
            source_debtor: source.to_string(),
            target_debtor: target.map(str::to_string),
            amount,
            beneficiary_name: "Departing Resident".to_string(),
            beneficiary_person_id: Some("1".to_string()),
            note: None,
        }
    }

    #[test]
    fn settlement_kind_and_debtor_inputs_are_normalized() {
        assert_eq!(parse_kind("payout"), Ok(SettlementKind::Payout));
        assert_eq!(parse_kind("Transfer"), Ok(SettlementKind::Transfer));
        assert_eq!(parse_debtor("tenant"), Ok(TENANT));
        assert_eq!(parse_debtor("OWNER"), Ok(OWNER));
    }

    #[test]
    fn invalid_kind_and_debtor_are_rejected() {
        assert!(parse_kind("REFUND").is_err());
        assert!(parse_debtor("RESIDENT").is_err());
    }

    #[test]
    fn request_rejects_unknown_kind_or_source() {
        assert!(validate_request(&request("REFUND", OWNER, None, Decimal::new(100, 0))).is_err());
        assert!(
            validate_request(&request("PAYOUT", "RESIDENT", None, Decimal::new(100, 0))).is_err()
        );
    }

    #[test]
    fn request_requires_departing_beneficiary_identity() {
        let mut req = request("PAYOUT", TENANT, None, Decimal::new(100, 2));
        req.beneficiary_person_id = None;
        assert!(validate_request(&req).is_err());
    }

    #[test]
    fn payout_forbids_target_and_transfer_requires_distinct_target() {
        assert!(validate_request(&request(
            "PAYOUT",
            TENANT,
            Some(OWNER),
            Decimal::new(100, 0)
        ))
        .is_err());
        assert!(
            validate_request(&request("TRANSFER", TENANT, None, Decimal::new(100, 0))).is_err()
        );
        assert!(validate_request(&request(
            "TRANSFER",
            TENANT,
            Some(TENANT),
            Decimal::new(100, 0)
        ))
        .is_err());
        assert!(validate_request(&request(
            "TRANSFER",
            TENANT,
            Some(OWNER),
            Decimal::new(100, 0)
        ))
        .is_ok());
    }

    #[test]
    fn request_requires_positive_amount_with_at_most_two_decimal_places() {
        assert!(validate_request(&request("PAYOUT", TENANT, None, Decimal::ZERO)).is_err());
        assert!(validate_request(&request("PAYOUT", TENANT, None, Decimal::new(-1, 0))).is_err());
        assert!(validate_request(&request("PAYOUT", TENANT, None, Decimal::new(1001, 3))).is_err());
        assert!(validate_request(&request("PAYOUT", TENANT, None, Decimal::new(1001, 2))).is_ok());
    }

    #[test]
    fn request_requires_a_bounded_beneficiary_name() {
        let mut req = request("PAYOUT", TENANT, None, Decimal::new(100, 0));
        req.beneficiary_name = "   ".to_string();
        assert!(validate_request(&req).is_err());
        req.beneficiary_name = "x".repeat(201);
        assert!(validate_request(&req).is_err());
    }

    #[test]
    fn request_requires_a_bounded_idempotency_key() {
        let mut req = request("PAYOUT", TENANT, None, Decimal::new(100, 0));
        req.request_key = "  ".to_string();
        assert!(validate_request(&req).is_err());
        req.request_key = "k".repeat(101);
        assert!(validate_request(&req).is_err());
    }

    #[test]
    fn same_person_cannot_satisfy_the_four_eyes_check() {
        use crate::services::finance_common::same_actor;
        let requester = "user:42 <first@example.test>";
        let same_person = "user:42 <updated@example.test>";
        let checker = "user:43 <checker@example.test>";
        assert!(same_actor(requester, same_person));
        assert!(!same_actor(requester, checker));
    }

    #[test]
    fn step_up_repo_error_maps_to_finance_step_up() {
        let mapped = map_repo_err(repo::ExitSettlementDbError::StepUp(
            "Recent password verification is required for sole-manager self-approval".to_string(),
        ));
        assert!(matches!(mapped, FinanceError::StepUp(_)));
    }
}
