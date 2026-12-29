//! Resident self-service requests, SPEC-009 R5: a virman request (move the
//! caller's own advance to the other ledger of the unit) and a dispute on a
//! liability (pauses dunning until staff decide).

use chrono::Utc;
use rust_decimal::Decimal;

use crate::finance_book::col;
use crate::models::*;
use crate::services::dues_ledger::{DEBTOR_OWNER, DEBTOR_TENANT};
use crate::services::finance_common::*;
use crate::services::finance_store::FinanceStore;
use crate::state::AppState;

/// Status of a freshly filed issue report.
pub const ISSUE_REPORT_OPEN: &str = "OPEN";
/// Statuses the management can give a report (the database CHECK matches).
pub const ISSUE_REPORT_STATUSES: [&str; 3] = [ISSUE_REPORT_OPEN, "IN_PROGRESS", "RESOLVED"];

/// Categories the resident issue-report dialog offers. Must stay in sync with
/// `kIssueReportCategories` in the Flutter community dialogs; the service
/// refuses anything else (no DB CHECK constraint, to avoid migration churn).
pub const ISSUE_REPORT_CATEGORIES: [&str; 5] =
    ["Asansör", "Tesisat / Su", "Aydınlatma", "Otopark", "Diğer"];

/// The 409 message for a second pending transfer on one account (the service
/// check and the `uq_virman_request_pending` index both answer with it).
pub const VIRMAN_PENDING_MESSAGE: &str =
    "A transfer request for this account is already waiting for a decision";

const VIRMAN_PENDING_INDEX: &str = "uq_virman_request_pending";

fn is_pending_virman_violation(error: &(dyn std::error::Error + 'static)) -> bool {
    error
        .downcast_ref::<tokio_postgres::Error>()
        .and_then(tokio_postgres::Error::as_db_error)
        .is_some_and(|db| {
            db.code() == &tokio_postgres::error::SqlState::UNIQUE_VIOLATION
                && db.constraint() == Some(VIRMAN_PENDING_INDEX)
        })
}

fn other_debtor(source: &str) -> &'static str {
    if source == DEBTOR_OWNER {
        DEBTOR_TENANT
    } else {
        DEBTOR_OWNER
    }
}

/// Whether the section's advance can be moved: the other account owes something
/// and no request for this account is waiting (#1861).
pub(crate) fn can_request_virman(
    inner: &crate::state::AppStateInner,
    unit_id: &str,
    section: &StatementDebtor,
) -> bool {
    section.advance_balance > Decimal::ZERO
        && inner.dues.iter().any(|d| {
            crate::auth::same_id(&d.unit_id, unit_id)
                && d.debtor_type.as_str() != section.debtor_type
                && is_open(d)
        })
        && !inner.finance.virman_requests.iter().any(|r| {
            r.status == REQUEST_PENDING
                && r.source_debtor == section.debtor_type
                && crate::auth::same_id(&r.unit_id, unit_id)
        })
}

fn is_current_resident_of(
    inner: &crate::state::AppStateInner,
    unit: &IndependentUnit,
    caller: &Caller,
) -> bool {
    if caller.is_staff() {
        return true;
    }
    let person_ref = crate::auth::find_account(&inner.users, &caller.user_id)
        .and_then(|u| u.person_id)
        .map(|pid| format!("person-{pid}"));
    let matches_holder = |holder: Option<&str>| {
        holder.is_some_and(|h| {
            crate::auth::same_id(h, &caller.user_id)
                || person_ref.as_deref().is_some_and(|p| h == p)
        })
    };
    matches_holder(unit.owner_user_id.as_deref())
        || matches_holder(unit.tenant_user_id.as_deref())
        || inner.unit_members.get(&unit.id).is_some_and(|members| {
            members
                .iter()
                .any(|m| m.email.eq_ignore_ascii_case(&caller.email))
        })
}

pub struct ResidentRequestService {
    state: AppState,
    store: FinanceStore,
}

impl ResidentRequestService {
    pub fn new(state: &AppState) -> Self {
        Self {
            state: state.clone(),
            store: FinanceStore::new(state),
        }
    }

    pub async fn create_virman_request(
        &self,
        caller: &Caller,
        unit_id: &str,
        req: CreateVirmanRequest,
    ) -> FinanceResult<VirmanRequest> {
        money(req.amount, "amount")?;
        let (unit, available) = self
            .store
            .read(|inner| {
                let unit = find_unit(inner, &caller.site_id, unit_id)?;
                let own = resident_debtor(caller, &unit);
                let source = match (own, parse_debtor(req.source_debtor.as_deref())?) {
                    (Some(own), asked) if req.source_debtor.is_some() && asked != own => {
                        return Err(FinanceError::Forbidden(format!(
                            "You can only move your own ({}) advance",
                            own
                        )))
                    }
                    (Some(own), _) => own,
                    (None, asked) => asked,
                };
                let available = inner.available_advance_of(&unit.id, source);
                let target = other_debtor(source);
                if !inner.dues.iter().any(|d| {
                    crate::auth::same_id(&d.unit_id, &unit.id)
                        && d.debtor_type.as_str() == target
                        && is_open(d)
                }) {
                    return Err(conflict(
                        "The other account has no open debt to offset; a transfer is not possible",
                    ));
                }
                if inner.finance.virman_requests.iter().any(|r| {
                    r.status == REQUEST_PENDING
                        && r.source_debtor == source
                        && crate::auth::same_id(&r.unit_id, &unit.id)
                }) {
                    return Err(conflict(VIRMAN_PENDING_MESSAGE));
                }
                Ok((unit, (source, available)))
            })
            .await?;
        let (source, balance) = available;
        if balance < req.amount {
            return Err(conflict(format!(
                "The {} advance is ₺{:.2}; ₺{:.2} cannot be moved",
                source, balance, req.amount
            )));
        }
        let target = other_debtor(source);
        let request = VirmanRequest {
            id: 0,
            site_id: caller.site_id.clone(),
            unit_id: unit.id.clone(),
            source_debtor: source.to_string(),
            target_debtor: target.to_string(),
            amount: req.amount,
            note: opt_text(&req.note),
            requested_by: caller.actor(),
            status: REQUEST_PENDING.to_string(),
            decided_by: None,
            decided_at: None,
            decision_note: None,
            receipt_number: None,
            created_at: Utc::now(),
        };
        match self.store.insert(request, col::virman_requests).await {
            Ok(saved) => Ok(saved),
            // A concurrent request won the race past the in-memory check; the
            // partial unique index refuses the second one with the same 409.
            Err(error) if is_pending_virman_violation(error.as_ref()) => {
                Err(conflict(VIRMAN_PENDING_MESSAGE))
            }
            Err(error) => Err(error.into()),
        }
    }

    pub async fn virman_requests(
        &self,
        caller: &Caller,
        unit_id: Option<&str>,
    ) -> Vec<VirmanRequestView> {
        self.store
            .read(|inner| {
                let caller_prefix = format!("user:{} ", caller.user_id);
                inner
                    .finance
                    .virman_requests
                    .iter()
                    .filter(|r| crate::auth::same_id(&r.site_id, &caller.site_id))
                    .filter(|r| unit_id.is_none_or(|u| crate::auth::same_id(&r.unit_id, u)))
                    .filter(|r| {
                        if caller.is_staff() {
                            return true;
                        }
                        if r.requested_by.starts_with(&caller_prefix) {
                            return true;
                        }
                        inner
                            .units
                            .iter()
                            .find(|u| crate::auth::same_id(&u.id, &r.unit_id))
                            .is_some_and(|unit| {
                                is_current_resident_of(inner, unit, caller)
                                    && resident_debtor(caller, unit)
                                        .is_some_and(|own| r.source_debtor == own)
                            })
                    })
                    .map(|r| VirmanRequestView {
                        unit_label: label_of(inner, &r.unit_id),
                        requester_name: inner
                            .users
                            .iter()
                            .find(|u| r.requested_by.starts_with(&format!("user:{} ", u.id)))
                            .map(|u| u.full_name.clone()),
                        request: r.clone(),
                    })
                    .collect()
            })
            .await
    }

    /// Staff decision; an approval runs the inter-ledger transfer and stores its receipt.
    pub async fn decide_virman(
        &self,
        caller: &Caller,
        request_id: i64,
        decision: DecideRequest,
    ) -> FinanceResult<VirmanRequest> {
        let mut request = self
            .store
            .read(|inner| {
                inner
                    .finance
                    .virman_requests
                    .iter()
                    .find(|r| {
                        r.id == request_id && crate::auth::same_id(&r.site_id, &caller.site_id)
                    })
                    .cloned()
            })
            .await
            .ok_or_else(|| not_found(format!("Virman request {} not found", request_id)))?;
        if request.status != REQUEST_PENDING {
            return Err(conflict(format!(
                "Virman request {} is already {}",
                request.id, request.status
            )));
        }
        if decision.approve {
            let response = crate::services::PaymentTrackingService::new(self.state.clone())
                .inter_ledger_transfer(InterLedgerTransferRequest {
                    site_id: Some(caller.site_id.clone()),
                    unit_id: request.unit_id.clone(),
                    amount: request.amount,
                    note: Some(format!(
                        "Sakin talebi #{}{}",
                        request.id,
                        request
                            .note
                            .as_deref()
                            .map(|n| format!(": {}", n))
                            .unwrap_or_default()
                    )),
                    operator_user_id: Some(caller.user_id.clone()),
                    source_debtor: Some(request.source_debtor.clone()),
                    target_debtor: Some(request.target_debtor.clone()),
                })
                .await
                .map_err(|e| FinanceError::Conflict(e.to_string()))?;
            if response.transferred_amount <= Decimal::ZERO {
                return Err(conflict(
                    "The target ledger has no open debt to settle; nothing was transferred",
                ));
            }
            request.status = REQUEST_APPROVED.to_string();
            request.receipt_number = Some(response.receipt_number);
        } else {
            // The resident is shown why the request was refused (#1861).
            non_empty(decision.note.as_deref().unwrap_or_default(), 3, "note")?;
            request.status = REQUEST_REJECTED.to_string();
        }
        request.decided_by = Some(caller.actor());
        request.decided_at = Some(Utc::now());
        request.decision_note = opt_text(&decision.note);
        Ok(self.store.update(request, col::virman_requests).await?)
    }

    pub async fn create_dispute(
        &self,
        caller: &Caller,
        unit_id: &str,
        req: CreateDisputeRequest,
    ) -> FinanceResult<LedgerDispute> {
        let reason = non_empty(&req.reason, 5, "reason")?;
        let (unit, due) = self
            .store
            .read(|inner| {
                let unit = find_unit(inner, &caller.site_id, unit_id)?;
                let due = find_due(inner, &caller.site_id, &req.due_id)?.clone();
                if !crate::auth::same_id(&due.unit_id, &unit.id) {
                    return Err(not_found(format!(
                        "Liability {} is not on this unit",
                        req.due_id
                    )));
                }
                if !caller.is_staff() {
                    let caller_pid = crate::auth::find_account(&inner.users, &caller.user_id)
                        .and_then(|u| u.person_id);
                    let current = is_current_resident_of(inner, &unit, caller);
                    if !current {
                        if !due.status.is_collectable()
                            || caller_pid.is_none()
                            || due.liable_person_id != caller_pid
                        {
                            return Err(FinanceError::Forbidden(
                                "You can only dispute your own liabilities".into(),
                            ));
                        }
                    } else if let Some(own) = resident_debtor(caller, &unit) {
                        if due.debtor_type.as_str() != own
                            || (due.liable_person_id.is_some()
                                && caller_pid.is_some()
                                && due.liable_person_id != caller_pid)
                        {
                            return Err(FinanceError::Forbidden(
                                "You can only dispute your own liabilities".into(),
                            ));
                        }
                    }
                }
                if inner
                    .finance
                    .disputes
                    .iter()
                    .any(|d| d.due_id == due.id && d.status == DISPUTE_OPEN)
                {
                    return Err(conflict("This liability already has an open dispute"));
                }
                Ok((unit, due))
            })
            .await?;
        let dispute = LedgerDispute {
            id: 0,
            site_id: caller.site_id.clone(),
            unit_id: unit.id.clone(),
            due_id: due.id.clone(),
            debtor_type: due.debtor_type.as_str().to_string(),
            reason,
            raised_by: caller.actor(),
            status: DISPUTE_OPEN.to_string(),
            resolution_note: None,
            resolved_by: None,
            resolved_at: None,
            created_at: Utc::now(),
        };
        Ok(self.store.insert(dispute, col::disputes).await?)
    }

    pub async fn disputes(&self, caller: &Caller, unit_id: Option<&str>) -> Vec<LedgerDispute> {
        self.store
            .read(|inner| {
                let caller_pid = crate::auth::find_account(&inner.users, &caller.user_id)
                    .and_then(|u| u.person_id);
                let caller_prefix = format!("user:{} ", caller.user_id);
                inner
                    .finance
                    .disputes
                    .iter()
                    .filter(|d| crate::auth::same_id(&d.site_id, &caller.site_id))
                    .filter(|d| unit_id.is_none_or(|u| crate::auth::same_id(&d.unit_id, u)))
                    // A resident sees only the disputes of their own liabilities.
                    .filter(|d| {
                        if caller.is_staff() {
                            return true;
                        }
                        let due = inner
                            .dues
                            .iter()
                            .find(|due| crate::auth::same_id(&due.id, &d.due_id));
                        if let Some(due_pid) = due.and_then(|item| item.liable_person_id) {
                            return caller_pid == Some(due_pid);
                        }
                        if d.raised_by.starts_with(&caller_prefix) {
                            return true;
                        }
                        inner
                            .units
                            .iter()
                            .find(|u| crate::auth::same_id(&u.id, &d.unit_id))
                            .filter(|unit| is_current_resident_of(inner, unit, caller))
                            .and_then(|unit| resident_debtor(caller, unit))
                            .is_some_and(|own| d.debtor_type == own)
                    })
                    .cloned()
                    .collect()
            })
            .await
    }

    pub async fn resolve_dispute(
        &self,
        caller: &Caller,
        dispute_id: i64,
        req: ResolveDisputeRequest,
    ) -> FinanceResult<LedgerDispute> {
        let note = non_empty(&req.note, 3, "note")?;
        let mut dispute = self
            .store
            .read(|inner| {
                inner
                    .finance
                    .disputes
                    .iter()
                    .find(|d| {
                        d.id == dispute_id && crate::auth::same_id(&d.site_id, &caller.site_id)
                    })
                    .cloned()
            })
            .await
            .ok_or_else(|| not_found(format!("Dispute {} not found", dispute_id)))?;
        if dispute.status != DISPUTE_OPEN {
            return Err(conflict(format!(
                "Dispute {} is already {}",
                dispute.id, dispute.status
            )));
        }
        dispute.status = if req.accept {
            DISPUTE_ACCEPTED
        } else {
            DISPUTE_REJECTED
        }
        .to_string();
        dispute.resolution_note = Some(note);
        dispute.resolved_by = Some(caller.actor());
        dispute.resolved_at = Some(Utc::now());
        Ok(self.store.update(dispute, col::disputes).await?)
    }

    /// STORY-01-04: a resident files an issue or maintenance report for a unit.
    pub async fn create_issue_report(
        &self,
        caller: &Caller,
        unit_id: &str,
        req: CreateIssueReportRequest,
    ) -> FinanceResult<IssueReportReceipt> {
        let category = non_empty(&req.category, 2, "category")?;
        if category.chars().count() > 32 {
            return Err(invalid("category must be at most 32 characters"));
        }
        if !ISSUE_REPORT_CATEGORIES.contains(&category.as_str()) {
            return Err(invalid(format!(
                "category must be one of: {}",
                ISSUE_REPORT_CATEGORIES.join(", ")
            )));
        }
        let description = non_empty(&req.description, 5, "description")?;
        if description.chars().count() > 2_000 {
            return Err(invalid("description must be at most 2000 characters"));
        }
        let unit = self
            .store
            .read(|inner| find_unit(inner, &caller.site_id, unit_id))
            .await?;
        let report = ResidentIssueReport {
            id: 0,
            site_id: caller.site_id.clone(),
            unit_id: unit.id.clone(),
            category,
            description,
            reported_by: caller.actor(),
            status: ISSUE_REPORT_OPEN.to_string(),
            created_at: Utc::now(),
            status_note: None,
            status_updated_at: None,
            status_updated_by: None,
        };
        let stored = self.store.insert(report, col::issue_reports).await?;
        Ok(IssueReportReceipt {
            reference: format!("TLP-{}", stored.id),
            report: stored,
        })
    }

    /// The management sets a report's status; an empty note clears the old one.
    pub async fn update_issue_report(
        &self,
        caller: &Caller,
        id: i64,
        req: UpdateIssueReportRequest,
    ) -> FinanceResult<ResidentIssueReport> {
        if !ISSUE_REPORT_STATUSES.contains(&req.status.as_str()) {
            return Err(invalid(format!(
                "status must be one of: {}",
                ISSUE_REPORT_STATUSES.join(", ")
            )));
        }
        let note = req
            .note
            .map(|n| n.trim().to_string())
            .filter(|n| !n.is_empty());
        if note.as_ref().is_some_and(|n| n.chars().count() > 2_000) {
            return Err(invalid("note must be at most 2000 characters"));
        }
        let mut report = self
            .store
            .read(|inner| {
                inner
                    .finance
                    .issue_reports
                    .iter()
                    .find(|r| r.id == id && crate::auth::same_id(&r.site_id, &caller.site_id))
                    .cloned()
            })
            .await
            .ok_or_else(|| FinanceError::NotFound("issue report".into()))?;
        let changes = serde_json::json!({
            "previous_status": report.status,
            "status": req.status,
            "previous_note": report.status_note,
            "note": note,
        });
        report.status = req.status;
        report.status_note = note;
        report.status_updated_at = Some(Utc::now());
        report.status_updated_by = Some(caller.actor());
        Ok(self
            .store
            .change_issue_report_status(report, &caller.actor(), changes)
            .await?)
    }

    /// Reports of one unit (residents) or of the whole site (staff, `unit_id` None).
    pub async fn issue_reports(
        &self,
        caller: &Caller,
        unit_id: Option<&str>,
    ) -> Vec<ResidentIssueReport> {
        self.store
            .read(|inner| {
                let mut rows: Vec<ResidentIssueReport> = inner
                    .finance
                    .issue_reports
                    .iter()
                    .filter(|r| crate::auth::same_id(&r.site_id, &caller.site_id))
                    .filter(|r| unit_id.is_none_or(|u| crate::auth::same_id(&r.unit_id, u)))
                    .cloned()
                    .collect();
                rows.sort_by_key(|r| std::cmp::Reverse((r.created_at, r.id)));
                rows
            })
            .await
    }
}
