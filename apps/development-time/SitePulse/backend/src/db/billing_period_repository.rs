//! Persistence operations for billing period snapshots and reopen approvals.

use deadpool_postgres::Pool;
use sitepulse_domain::domain::reopen_approval::{
    authorize_reopen_approval, ReopenApprovalContext, ReopenApprover,
};

use crate::{
    db::{base::require_id, tenant_guard::tx_bind_tenant},
    domain::finance_error::{conflict, FinanceError, FinanceResult},
    models::{DuesPeriodReopenRequest, DuesPeriodSnapshot, RequestPeriodReopen},
};

/// Authenticated actor identity passed from services into the billing period repository.
#[derive(Debug, Clone, Copy)]
pub struct BillingActor<'a> {
    pub actor_kind: &'a str,
    pub site_id: &'a str,
    pub user_id: &'a str,
    pub role_str: &'a str,
    pub actor_display: &'a str,
}

#[derive(Clone)]
pub enum BillingPeriodRepository {
    Memory,
    Postgres(Pool),
}

/// The outcome a manager records on a pending reopen request.
pub struct ReopenDecision<'a> {
    pub approve: bool,
    /// The requester decided their own request as the site's sole manager.
    pub self_approved: bool,
    pub stepped_up: bool,
    pub decided_at: chrono::DateTime<chrono::Utc>,
    /// The site's calendar date, which decides who is in office (TM-2).
    pub today: chrono::NaiveDate,
    pub decision_note: Option<&'a str>,
}

/// One board review call (RL-5): the member's vote and the board it is counted against.
pub struct BoardReviewRequest<'a> {
    pub period_id: &'a str,
    pub expected_status: sitepulse_domain::domain::PeriodReviewStatus,
    pub caller_vote: sitepulse_domain::domain::PeriodBoardVote,
    pub board_size: usize,
    pub unanimity: bool,
    pub voted_at: chrono::DateTime<chrono::Utc>,
    pub request_id: &'a str,
}

/// The authoritative outcome of one board review call (RL-5).
pub struct BoardReviewOutcome {
    pub review_status: sitepulse_domain::domain::PeriodReviewStatus,
    /// The open round after the call; empty when `applied` is set.
    pub votes: Vec<sitepulse_domain::domain::PeriodBoardVote>,
    pub applied: Option<sitepulse_domain::domain::AppliedBoardReview>,
}

/// Serializes every transaction that can change a site's open/closed period set.
/// Accrual, close, reopen approval and auditor review use the same transaction-scoped
/// lock before validating lifecycle state or changing period status/review status.
pub async fn lock_site_period_lifecycle(
    tx: &deadpool_postgres::Transaction<'_>,
    site_id: i64,
) -> Result<(), tokio_postgres::Error> {
    tx.query_one(
        "SELECT pg_advisory_xact_lock(7708, hashtext($1::bigint::text))",
        &[&site_id],
    )
    .await?;
    Ok(())
}

impl BillingPeriodRepository {
    pub async fn close_blocked_in_transaction(
        tx: &deadpool_postgres::Transaction<'_>,
        caller: BillingActor<'_>,
        period_id: &str,
        checks: &[&str],
        request_id: &str,
    ) -> FinanceResult<()> {
        let site =
            require_id("site", caller.site_id).map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let checks =
            serde_json::to_value(checks).map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx.execute(
            "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) VALUES ($1,$2,$3,$4,$5,'DUES_PERIOD_CLOSE_BLOCKED','dues_period',$6,'DENIED',jsonb_build_object('checks',$7::jsonb))",
            &[&request_id, &caller.actor_kind, &caller.user_id, &caller.role_str, &site, &period_id, &checks],
        ).await.map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        Ok(())
    }

    pub fn for_pool(pool: Option<&Pool>) -> Self {
        pool.cloned().map_or(Self::Memory, Self::Postgres)
    }

    pub async fn close(
        &self,
        caller: BillingActor<'_>,
        snapshot: &DuesPeriodSnapshot,
        request_id: &str,
    ) -> FinanceResult<()> {
        let Self::Postgres(pool) = self else {
            return Ok(());
        };
        let site =
            require_id("site", caller.site_id).map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let id = require_id("billing period", &snapshot.period_id)
            .map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let mut client = pool
            .get()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let tx = client
            .transaction()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx_bind_tenant(&tx, site)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        lock_site_period_lifecycle(&tx, site)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let earlier_open: bool = tx
            .query_one(
                "SELECT EXISTS (SELECT 1 FROM dues_periods WHERE site_id=$1 AND status IN ('OPEN','REOPENED') AND period_key < $2)",
                &[&site, &snapshot.period_key],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?
            .get(0);
        if earlier_open {
            return Err(conflict(
                sitepulse_domain::domain::PeriodRefusalCode::Rc9
                    .format_conflict("Close earlier billing periods first"),
            ));
        }
        let row = tx
            .query_opt(
                "UPDATE dues_periods SET status='CLOSED',review_status=CASE WHEN status='REOPENED' THEN 'AWAITING_REVIEW' ELSE review_status END,review_votes=CASE WHEN status='REOPENED' THEN '[]'::jsonb ELSE review_votes END WHERE id=$1 AND site_id=$2 AND status IN ('OPEN','REOPENED') RETURNING id",
                &[&id, &site],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        if row.is_none() {
            return Err(conflict("The period is no longer open"));
        }
        let per_unit = json(snapshot.per_unit.as_slice())?;
        let trial_balance = json(&snapshot.trial_balance)?;
        let account_report = json(&snapshot.account_report)?;
        let journal_entries = json(snapshot.journal_entries.as_slice())?;
        let accepted_warnings = json(snapshot.accepted_warnings.as_slice())?;
        tx.execute(
            "INSERT INTO dues_period_snapshots (site_id,period_id,period_key,accrued,collected,outstanding,corrections,per_unit,trial_balance,account_report,journal_entries,snapshot_version,closed_by,closed_at,accepted_warnings,change_note) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16)",
            &[&site,&id,&snapshot.period_key,&snapshot.accrued,&snapshot.collected,&snapshot.outstanding,&snapshot.corrections,&per_unit,&trial_balance,&account_report,&journal_entries,&snapshot.snapshot_version,&snapshot.closed_by,&snapshot.closed_at,&accepted_warnings,&snapshot.change_note],
        )
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx.execute(
            "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) VALUES ($1,$2,$3,$4,$5,'DUES_PERIOD_CLOSED','dues_period',$6,'SUCCESS',jsonb_build_object('period_key',$7::text,'snapshot_version',$8::int))",
            &[&request_id,&caller.actor_kind,&caller.user_id,&caller.role_str,&site,&snapshot.period_id,&snapshot.period_key,&snapshot.snapshot_version],
        )
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx.commit()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        Ok(())
    }

    /// Records one board member's monthly review vote and, when the round reaches
    /// its outcome, applies it, all in one lifecycle-locked transaction (RL-5).
    ///
    /// The round is read from `dues_periods.review_votes`, never from the caller's
    /// snapshot, so two members voting at once cannot overwrite each other; a stale
    /// call is refused before it writes a vote or an audit event.
    pub async fn board_review(
        &self,
        caller: BillingActor<'_>,
        request: BoardReviewRequest<'_>,
    ) -> FinanceResult<Option<BoardReviewOutcome>> {
        let BoardReviewRequest {
            period_id,
            expected_status,
            caller_vote,
            board_size,
            unanimity,
            voted_at,
            request_id,
        } = request;
        let Self::Postgres(pool) = self else {
            return Ok(None);
        };
        let site =
            require_id("site", caller.site_id).map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let period = require_id("billing period", period_id)
            .map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let mut client = pool
            .get()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let tx = client
            .transaction()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx_bind_tenant(&tx, site)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        lock_site_period_lifecycle(&tx, site)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let row = tx
            .query_opt(
                "SELECT status, review_status, review_votes FROM dues_periods WHERE id=$1 AND site_id=$2 FOR UPDATE",
                &[&period, &site],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let Some(row) = row else {
            return Err(conflict("Only a closed period can be reviewed"));
        };
        let status: String = row.get(0);
        if status != "CLOSED" {
            return Err(conflict("Only a closed period can be reviewed"));
        }
        let current = sitepulse_domain::domain::PeriodReviewStatus::parse(&row.get::<_, String>(1))
            .ok_or_else(|| conflict("The stored review status is unknown"))?;
        if current != expected_status {
            return Err(conflict(
                "The period review changed before the update completed",
            ));
        }
        let stored: tokio_postgres::types::Json<serde_json::Value> = row.get(2);
        let round = round_votes(&stored.0);
        let target = caller_vote.target;
        let note = caller_vote.note.clone();
        let plan = sitepulse_domain::domain::plan_board_review(
            current,
            board_size,
            unanimity,
            &round,
            caller_vote,
        )
        .map_err(|_| conflict("The review status transition is not allowed"))?;
        let changed = match &plan.applied {
            Some(applied) => tx
                .execute(
                    "UPDATE dues_periods SET review_status=$3,review_votes='[]'::jsonb WHERE id=$1 AND site_id=$2 AND status='CLOSED' AND review_status=$4",
                    &[&period, &site, &applied.status.as_str(), &current.as_str()],
                )
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?,
            None => {
                let votes = json(&round_votes_json(&plan.votes))?;
                tx.execute(
                    "UPDATE dues_periods SET review_votes=$3::jsonb WHERE id=$1 AND site_id=$2 AND status='CLOSED' AND review_status=$4",
                    &[&period, &site, &votes, &current.as_str()],
                )
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?
            }
        };
        if changed != 1 {
            return Err(conflict(
                "The period review changed before the update completed",
            ));
        }
        tx.execute(
            "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) VALUES ($1,'USER',$2,$3,$4,'DUES_PERIOD_REVIEW_VOTED','dues_period',$5,'SUCCESS',jsonb_build_object('target_status',$6::text,'note',$7::text,'voted_at',$8::timestamptz))",
            &[&request_id, &caller.user_id, &caller.role_str, &site, &period_id, &target.as_str(), &note, &voted_at],
        )
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        if let Some(applied) = &plan.applied {
            let votes = json(&round_votes_json(&plan.votes))?;
            tx.execute(
                "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) VALUES ($1,'USER',$2,$3,$4,'DUES_PERIOD_REVIEWED','dues_period',$5,'SUCCESS',jsonb_build_object('review_status',$6::text,'comment',$7::text,'reviewed_at',$8::timestamptz,'votes',$9::jsonb))",
                &[&request_id, &caller.user_id, &caller.role_str, &site, &period_id, &applied.status.as_str(), &applied.note, &voted_at, &votes],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        }
        tx.commit()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        Ok(Some(BoardReviewOutcome {
            review_status: plan
                .applied
                .as_ref()
                .map_or(current, |applied| applied.status),
            votes: if plan.applied.is_some() {
                Vec::new()
            } else {
                plan.votes
            },
            applied: plan.applied,
        }))
    }

    /// Persists a snapshot while the caller holds this transaction's site lifecycle lock.
    pub async fn close_in_transaction(
        tx: &deadpool_postgres::Transaction<'_>,
        caller: BillingActor<'_>,
        snapshot: &DuesPeriodSnapshot,
        request_id: &str,
    ) -> FinanceResult<()> {
        let site =
            require_id("site", caller.site_id).map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let id = require_id("billing period", &snapshot.period_id)
            .map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let earlier_open: bool = tx.query_one(
            "SELECT EXISTS (SELECT 1 FROM dues_periods WHERE site_id=$1 AND status IN ('OPEN','REOPENED') AND period_key < $2)",
            &[&site, &snapshot.period_key],
        ).await.map_err(|e| FinanceError::Unavailable(e.to_string()))?.get(0);
        if earlier_open {
            return Err(conflict(
                sitepulse_domain::domain::PeriodRefusalCode::Rc9
                    .format_conflict("Close earlier billing periods first"),
            ));
        }
        let row = tx.query_opt(
            "UPDATE dues_periods SET status='CLOSED',review_status=CASE WHEN status='REOPENED' THEN 'AWAITING_REVIEW' ELSE review_status END,review_votes=CASE WHEN status='REOPENED' THEN '[]'::jsonb ELSE review_votes END WHERE id=$1 AND site_id=$2 AND status IN ('OPEN','REOPENED') RETURNING id",
            &[&id, &site],
        ).await.map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        if row.is_none() {
            return Err(conflict("The period is no longer open"));
        }
        let per_unit = json(snapshot.per_unit.as_slice())?;
        let trial_balance = json(&snapshot.trial_balance)?;
        let account_report = json(&snapshot.account_report)?;
        let journal_entries = json(snapshot.journal_entries.as_slice())?;
        let accepted_warnings = json(snapshot.accepted_warnings.as_slice())?;
        tx.execute("INSERT INTO dues_period_snapshots (site_id,period_id,period_key,snapshot_version,accrued,collected,outstanding,corrections,per_unit,trial_balance,account_report,journal_entries,closed_by,closed_at,accepted_warnings,change_note) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16)", &[&site,&id,&snapshot.period_key,&snapshot.snapshot_version,&snapshot.accrued,&snapshot.collected,&snapshot.outstanding,&snapshot.corrections,&per_unit,&trial_balance,&account_report,&journal_entries,&snapshot.closed_by,&snapshot.closed_at,&accepted_warnings,&snapshot.change_note]).await.map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx.execute("INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) VALUES ($1,$2,$3,$4,$5,'DUES_PERIOD_CLOSED','dues_period',$6,'SUCCESS',jsonb_build_object('period_key',$7::text,'snapshot_version',$8::int))", &[&request_id,&caller.actor_kind,&caller.user_id,&caller.role_str,&site,&snapshot.period_id,&snapshot.period_key,&snapshot.snapshot_version]).await.map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        Ok(())
    }

    pub async fn request_reopen(
        &self,
        caller: BillingActor<'_>,
        period_id: &str,
        request: &RequestPeriodReopen,
        additional_period_ids: &[String],
        requested_at: chrono::DateTime<chrono::Utc>,
        audit_request_id: &str,
    ) -> FinanceResult<Option<String>> {
        let Self::Postgres(pool) = self else {
            return Ok(None);
        };
        let site =
            require_id("site", caller.site_id).map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let period = require_id("billing period", period_id)
            .map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let additional = additional_period_ids
            .iter()
            .map(|id| require_id("billing period", id))
            .collect::<Result<Vec<i64>, _>>()
            .map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let mut client = pool
            .get()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let tx = client
            .transaction()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx_bind_tenant(&tx, site)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        lock_site_period_lifecycle(&tx, site)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let row = tx
            .query_opt(
                "SELECT status FROM dues_periods WHERE id=$1 AND site_id=$2 FOR UPDATE",
                &[&period, &site],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?
            .ok_or_else(|| FinanceError::NotFound("Billing period was not found".to_string()))?;
        let status: String = row.get(0);
        if status != "CLOSED" {
            return Err(conflict("Only a closed period can be reopened"));
        }
        let locked_year: bool = tx.query_one(
            "SELECT EXISTS (SELECT 1 FROM fiscal_years fy JOIN dues_periods p ON p.site_id=fy.site_id AND to_date(p.period_key || '-01','YYYY-MM-DD') BETWEEN fy.start_date AND fy.end_date WHERE p.id=$1 AND p.site_id=$2 AND fy.status='LOCKED')",
            &[&period, &site],
        ).await.map_err(|e| FinanceError::Unavailable(e.to_string()))?.get(0);
        if locked_year {
            return Err(conflict("RC-8: A locked fiscal year cannot be reopened"));
        }
        let pending: bool = tx
            .query_one(
                "SELECT EXISTS (SELECT 1 FROM dues_period_reopen_requests WHERE site_id=$1 AND status='PENDING')",
                &[&site],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?
            .get(0);
        if pending {
            return Err(conflict("A reopen request is already pending"));
        }
        // Approval refuses while a later month is closed, so such a request
        // could never be granted; refuse it up front instead of parking it.
        let later_closed: bool = tx
            .query_one(
                "SELECT EXISTS (SELECT 1 FROM dues_periods target JOIN dues_periods later ON later.site_id=target.site_id AND later.period_key > target.period_key WHERE target.id=$1 AND target.site_id=$2 AND later.status IN ('CLOSED','LOCKED','REOPENED') AND later.id <> ALL($3::bigint[]))",
                &[&period, &site, &additional],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?
            .get(0);
        if later_closed {
            return Err(conflict(
                sitepulse_domain::domain::PeriodRefusalCode::Rc7
                    .format_conflict("Reopen later billing periods first"),
            ));
        }
        let row = tx
            .query_one(
                "INSERT INTO dues_period_reopen_requests (site_id,period_id,reason,requested_by,requested_by_user_id,requested_at,status,additional_period_ids) VALUES ($1,$2,$3,$4,$5,$6,'PENDING',$7) RETURNING id",
                &[&site,&period,&request.reason,&caller.actor_display,&caller.user_id,&requested_at,&additional],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let id: i64 = row.get(0);
        tx.execute(
            "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) VALUES ($1,'USER',$2,$3,$4,'DUES_PERIOD_REOPEN_REQUESTED','dues_period',$5,'SUCCESS',jsonb_build_object('reason',$6::text))",
            &[&audit_request_id,&caller.user_id,&caller.role_str,&site,&period_id,&request.reason],
        )
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx.commit()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        Ok(Some(id.to_string()))
    }

    pub async fn decide_reopen(
        &self,
        caller: BillingActor<'_>,
        request: &DuesPeriodReopenRequest,
        decision: ReopenDecision<'_>,
        audit_request_id: &str,
    ) -> FinanceResult<()> {
        let ReopenDecision {
            approve,
            self_approved,
            stepped_up,
            decided_at,
            today,
            decision_note,
        } = decision;
        let Self::Postgres(pool) = self else {
            return Ok(());
        };
        let site =
            require_id("site", caller.site_id).map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let id = require_id("reopen request", &request.id)
            .map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let period = require_id("billing period", &request.period_id)
            .map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let approved_additional = request
            .additional_period_ids
            .iter()
            .map(|id| require_id("billing period", id))
            .collect::<Result<Vec<i64>, _>>()
            .map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let mut client = pool
            .get()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let tx = client
            .transaction()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx_bind_tenant(&tx, site)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        lock_site_period_lifecycle(&tx, site)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        {
            tx.query_one(
                "WITH roster_lock AS MATERIALIZED (\
                         SELECT pg_advisory_xact_lock(\
                             hashtextextended('site-manager-roster:' || $1::bigint::text, 0)\
                         )\
                     )\
                     SELECT true FROM roster_lock",
                &[&site],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            let caller_id = require_id("user", caller.user_id)
                .map_err(|e| FinanceError::Invalid(e.to_string()))?;
            // Auditors and accountants hold the role through role rows, and an
            // accountant only once the data processing agreement is recorded.
            let roster = tx
                .query_one(
                    // person-scope: site — role holders of the site in $1, ids and roles only
                    "WITH assigned AS (
                         SELECT id AS user_id, role FROM users
                          WHERE site_id = $1 AND is_active
                            AND role NOT IN ('AUDITOR', 'ACCOUNTANT')
                         UNION
                         SELECT r.user_id, r.role
                           FROM user_site_roles r
                           JOIN users u ON u.id = r.user_id AND u.is_active
                          WHERE r.site_id = $1
                            AND (r.role = 'AUDITOR' OR (r.role = 'ACCOUNTANT' AND EXISTS (
                                    SELECT 1 FROM accountant_data_agreements a
                                     WHERE a.site_id = r.site_id
                                       AND a.accountant_user_id = r.user_id
                                       AND a.revoked_at IS NULL)))
                     ),
                     holders AS (
                         SELECT user_id, role FROM assigned s
                          WHERE NOT EXISTS (SELECT 1 FROM management_terms g
                                             WHERE g.site_id = $1 AND g.role = s.role)
                         UNION
                         SELECT t.user_id, t.role FROM management_terms t
                           JOIN users u ON u.id = t.user_id AND u.is_active
                          WHERE t.site_id = $1 AND t.starts_on <= $4
                            AND (t.ends_before IS NULL OR t.ends_before > $4)
                     )
                     SELECT count(*) FILTER (WHERE role = 'SITE_MANAGER')::BIGINT,
                            count(*) FILTER (WHERE role = 'AUDITOR')::BIGINT,
                            count(*) FILTER (WHERE role = 'ACCOUNTANT')::BIGINT,
                            count(*) FILTER (WHERE user_id = $2 AND role = $3)::BIGINT
                       FROM holders",
                    &[&site, &caller_id, &caller.role_str, &today],
                )
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            let active_managers: i64 = roster.get(0);
            let auditors: i64 = roster.get(1);
            let accountants: i64 = roster.get(2);
            let caller_memberships: i64 = roster.get(3);
            if caller_memberships != 1 {
                return Err(FinanceError::Forbidden("Permission denied".to_string()));
            }
            let approver = match caller.role_str {
                "AUDITOR" => ReopenApprover::Auditor,
                "SITE_MANAGER" => ReopenApprover::Manager,
                _ => ReopenApprover::Other,
            };
            authorize_reopen_approval(ReopenApprovalContext {
                approver,
                has_auditor: auditors > 0,
                has_accountant: accountants > 0,
                active_managers: usize::try_from(active_managers).unwrap_or(usize::MAX),
                is_requester: self_approved && approve,
                stepped_up,
            })
            .map_err(|error| FinanceError::Forbidden(error.to_string()))?;
        }
        if approve {
            let later_closed: bool = tx
                .query_one(
                    "SELECT EXISTS (SELECT 1 FROM dues_periods target JOIN dues_periods later ON later.site_id=target.site_id AND later.period_key > target.period_key WHERE target.id=$1 AND target.site_id=$2 AND later.status IN ('CLOSED','LOCKED','REOPENED') AND later.id <> ALL($3::bigint[]))",
                    &[&period, &site, &approved_additional],
                )
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?
                .get(0);
            if later_closed {
                return Err(conflict(
                    sitepulse_domain::domain::PeriodRefusalCode::Rc7
                        .format_conflict("Reopen later billing periods first"),
                ));
            }
        }
        let status = if approve { "APPROVED" } else { "REJECTED" };
        let row = tx
            .query_opt(
                "UPDATE dues_period_reopen_requests
                    SET status=$3,decided_by=$4,decided_by_user_id=$5,decided_at=$6,
                        decision_note=$7,self_approved=$8
                  WHERE id=$1 AND site_id=$2 AND status='PENDING'
                    AND (($8 AND (requested_by_user_id=$5 OR
                                  (requested_by_user_id IS NULL AND requested_by=$4)))
                      OR (NOT $8 AND
                          ((requested_by_user_id IS NOT NULL AND requested_by_user_id<>$5)
                           OR (requested_by_user_id IS NULL AND requested_by<>$4))))
                  RETURNING id",
                &[
                    &id,
                    &site,
                    &status,
                    &caller.actor_display,
                    &caller.user_id,
                    &decided_at,
                    &decision_note,
                    &self_approved,
                ],
            )
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        if row.is_none() {
            return Err(conflict("The reopen request is no longer pending"));
        }
        if approve {
            let fiscal_year = tx
                .query_opt(
                    "SELECT fy.id,fy.status FROM fiscal_years fy JOIN dues_periods p ON p.site_id=fy.site_id \
                     AND to_date(p.period_key || '-01','YYYY-MM-DD') BETWEEN fy.start_date AND fy.end_date \
                     WHERE p.id=$1 AND p.site_id=$2 FOR UPDATE OF fy",
                    &[&period, &site],
                )
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            if let Some(year_row) = fiscal_year {
                let fiscal_year_id: i64 = year_row.get(0);
                let year_status: String = year_row.get(1);
                let current_state = sitepulse_domain::domain::FiscalYearState::parse(&year_status)
                    .ok_or_else(|| FinanceError::Unavailable("Unknown fiscal year state".into()))?;
                if current_state == sitepulse_domain::domain::FiscalYearState::Locked {
                    return Err(conflict(
                        sitepulse_domain::domain::PeriodRefusalCode::Rc8
                            .format_conflict("A locked fiscal year cannot be reopened"),
                    ));
                }
                if matches!(
                    current_state,
                    sitepulse_domain::domain::FiscalYearState::Closed
                        | sitepulse_domain::domain::FiscalYearState::Audited
                ) {
                    let next_state = current_state
                        .transition(sitepulse_domain::domain::FiscalYearTransition::Y5Reopen)
                        .map_err(|_| conflict("The fiscal year cannot be reopened"))?;
                    let next_status = next_state.as_str();
                    let updated = tx.execute(
                        "UPDATE fiscal_years SET status=$3, \
                         snapshot_voided=TRUE, \
                         audit_signature_voided=TRUE, rejection_flag=FALSE, updated_at=CURRENT_TIMESTAMP WHERE id=$1 AND site_id=$2 AND status=$4",
                        &[&fiscal_year_id, &site, &next_status, &year_status],
                    )
                    .await
                    .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
                    if updated != 1 {
                        return Err(conflict("The fiscal year changed during reopen approval"));
                    }
                    tx.execute(
                        "UPDATE fiscal_year_snapshots \
                         SET content = jsonb_set(content, '{snapshot_status}', '\"VOIDED\"'::jsonb) \
                         WHERE site_id=$1 AND fiscal_year_id=$2 \
                         AND COALESCE(content->>'snapshot_status', 'DRAFT') != 'VOIDED'",
                        &[&site, &fiscal_year_id],
                    )
                    .await
                    .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
                    tx.execute(
                        "UPDATE fiscal_year_audit_reports SET status='VOIDED', updated_at=CURRENT_TIMESTAMP \
                         WHERE site_id=$1 AND fiscal_year_id=$2 AND status!='VOIDED'",
                        &[&site, &fiscal_year_id],
                    )
                    .await
                    .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
                    tx.execute(
                        "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) \
                         VALUES ($1,'USER',$2,$3,$4,'FISCAL_YEAR_REOPENED','fiscal_year',$5,'SUCCESS',jsonb_build_object('period_id',$6::text,'previous_status',$7::text))",
                        &[&audit_request_id, &caller.user_id, &caller.role_str, &site, &fiscal_year_id.to_string(), &request.period_id, &year_status],
                    )
                    .await
                    .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
                }
            }
            let changed = tx
                .execute(
                    "UPDATE dues_periods SET status='REOPENED',review_votes='[]'::jsonb WHERE id=$1 AND site_id=$2 AND status='CLOSED'",
                    &[&period, &site],
                )
                .await
                .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
            if changed != 1 {
                return Err(conflict("The period is no longer closed"));
            }
            if !approved_additional.is_empty() {
                let expected = i64::try_from(approved_additional.len()).unwrap_or(i64::MAX);
                let changed_more = tx
                    .execute(
                        "UPDATE dues_periods SET status='REOPENED',review_votes='[]'::jsonb WHERE id = ANY($1::bigint[]) AND site_id=$2 AND status='CLOSED'",
                        &[&approved_additional, &site],
                    )
                    .await
                    .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
                if i64::try_from(changed_more).unwrap_or(-1) != expected {
                    return Err(conflict("A later period is no longer closed"));
                }
            }
        }
        let action = if approve {
            "DUES_PERIOD_REOPENED"
        } else {
            "DUES_PERIOD_REOPEN_DECIDED"
        };
        tx.execute(
            "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) VALUES ($1,'USER',$2,$3,$4,$9,'dues_period_reopen_request',$5,'SUCCESS',jsonb_build_object('approved',$6::boolean,'period_id',$7::text,'self_approved',$8::boolean))",
            &[&audit_request_id,&caller.user_id,&caller.role_str,&site,&request.id,&approve,&request.period_id,&self_approved,&action],
        )
        .await
        .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx.commit()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        Ok(())
    }

    pub async fn withdraw_reopen(
        &self,
        caller: BillingActor<'_>,
        request: &DuesPeriodReopenRequest,
        withdrawn_at: chrono::DateTime<chrono::Utc>,
        audit_request_id: &str,
    ) -> FinanceResult<()> {
        let Self::Postgres(pool) = self else {
            return Ok(());
        };
        let site =
            require_id("site", caller.site_id).map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let id = require_id("reopen request", &request.id)
            .map_err(|e| FinanceError::Invalid(e.to_string()))?;
        let mut client = pool
            .get()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let tx = client
            .transaction()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx_bind_tenant(&tx, site)
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        let changed = tx.execute(
            "UPDATE dues_period_reopen_requests SET status='WITHDRAWN',decided_by=$3,decided_by_user_id=$4,decided_at=$5 WHERE id=$1 AND site_id=$2 AND status='PENDING' AND ((requested_by_user_id IS NOT NULL AND requested_by_user_id=$4) OR (requested_by_user_id IS NULL AND requested_by=$3))",
            &[&id, &site, &caller.actor_display, &caller.user_id, &withdrawn_at],
        ).await.map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        if changed != 1 {
            return Err(conflict(
                "Only the requester can withdraw a pending reopen request",
            ));
        }
        tx.execute(
            "INSERT INTO audit_events (request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,resource_id,outcome,changes) VALUES ($1,'USER',$2,$3,$4,'DUES_PERIOD_REOPEN_WITHDRAWN','dues_period_reopen_request',$5,'SUCCESS',jsonb_build_object('period_id',$6::text))",
            &[&audit_request_id, &caller.user_id, &caller.role_str, &site, &request.id, &request.period_id],
        ).await.map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        tx.commit()
            .await
            .map_err(|e| FinanceError::Unavailable(e.to_string()))?;
        Ok(())
    }
}

/// The JSON array a monthly review round is stored as (RL-5), on the period row
/// and on the applied review event.
fn round_votes_json(round: &[sitepulse_domain::domain::PeriodBoardVote]) -> serde_json::Value {
    serde_json::Value::Array(
        round
            .iter()
            .map(|vote| {
                serde_json::json!({
                    "user_id": vote.user_id,
                    "target_status": vote.target.as_str(),
                    "note": vote.note,
                })
            })
            .collect(),
    )
}

/// Reads the open round stored on a period row; unknown entries are skipped.
fn round_votes(json: &serde_json::Value) -> Vec<sitepulse_domain::domain::PeriodBoardVote> {
    json.as_array()
        .map(|votes| {
            votes
                .iter()
                .filter_map(|vote| {
                    let user_id = vote.get("user_id")?.as_str()?;
                    let target = vote
                        .get("target_status")
                        .and_then(|value| value.as_str())
                        .and_then(sitepulse_domain::domain::PeriodReviewStatus::parse)?;
                    Some(sitepulse_domain::domain::PeriodBoardVote {
                        user_id: user_id.to_string(),
                        target,
                        note: vote
                            .get("note")
                            .and_then(|value| value.as_str())
                            .map(ToString::to_string),
                    })
                })
                .collect()
        })
        .unwrap_or_default()
}

fn json<T: serde::Serialize + ?Sized>(
    value: &T,
) -> FinanceResult<tokio_postgres::types::Json<serde_json::Value>> {
    serde_json::to_value(value)
        .map(tokio_postgres::types::Json)
        .map_err(|e| FinanceError::Unavailable(e.to_string()))
}
