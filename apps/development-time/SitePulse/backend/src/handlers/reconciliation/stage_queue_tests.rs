use super::*;
use chrono::NaiveDate;
use rust_decimal::Decimal;

fn sample_match(
    match_id: &str,
    txn_id: &str,
    site_id: &str,
    amount: &str,
    date: &str,
    status: ReconciliationStatus,
) -> Result<ReconciliationMatch, Box<dyn std::error::Error>> {
    Ok(ReconciliationMatch {
        match_id: match_id.to_string(),
        site_id: site_id.to_string(),
        transaction: BankTransactionItem {
            transaction_id: txn_id.to_string(),
            date: NaiveDate::parse_from_str(date, "%Y-%m-%d")?,
            amount: amount.parse::<Decimal>()?,
            currency: "TRY".to_string(),
            description: "Dues transfer".to_string(),
            sender_name: None,
            sender_iban: None,
            reference_no: None,
        },
        matched_unit_id: None,
        matched_block: None,
        matched_unit_number: None,
        matched_resident_name: None,
        confidence_score: 0,
        matched_due_id: None,
        outstanding_balance: None,
        amount_matches_balance: false,
        assigned_unit_id: None,
        assigned_debtor_role: None,
        status,
        status_code: status.as_str().to_string(),
        notes: None,
    })
}

fn site_scope(site_id: &str) -> crate::tenancy::TenantScope {
    crate::tenancy::TenantScope::site(site_id)
}

#[tokio::test]
async fn stage_keeps_rows_sharing_generated_transaction_id_from_different_batches(
) -> Result<(), Box<dyn std::error::Error>> {
    let state = AppState::new();
    let scope = site_scope("site-1");

    let (status1, Json(staged1)) = stage_reconciliation_queue(
        State(state.clone()),
        scope.clone(),
        Json(StageReconciliationQueueRequest {
            site_id: "site-1".to_string(),
            matches: vec![sample_match(
                "m-nov-1",
                "FILE-ROW-1",
                "site-1",
                "1500.00",
                "2026-11-10",
                ReconciliationStatus::Unmatched,
            )?],
        }),
    )
    .await
    .map_err(|(_, msg)| msg)?;
    assert_eq!(status1, StatusCode::CREATED);
    assert_eq!(staged1.len(), 1);

    let (status2, Json(staged2)) = stage_reconciliation_queue(
        State(state.clone()),
        scope,
        Json(StageReconciliationQueueRequest {
            site_id: "site-1".to_string(),
            matches: vec![sample_match(
                "m-dec-1",
                "FILE-ROW-1",
                "site-1",
                "1800.00",
                "2026-12-10",
                ReconciliationStatus::Unmatched,
            )?],
        }),
    )
    .await
    .map_err(|(_, msg)| msg)?;
    assert_eq!(status2, StatusCode::CREATED);
    assert_eq!(staged2.len(), 1);

    let inner = state.inner.read().await;
    assert_eq!(inner.reconciliation_queue.len(), 2);
    assert!(inner
        .reconciliation_queue
        .iter()
        .any(|m| m.match_id == "m-nov-1"));
    assert!(inner
        .reconciliation_queue
        .iter()
        .any(|m| m.match_id == "m-dec-1"));
    Ok(())
}

#[tokio::test]
async fn stage_downgrades_approved_and_rejected_and_preserves_unmatched(
) -> Result<(), Box<dyn std::error::Error>> {
    let state = AppState::new();
    let (_, Json(staged)) = stage_reconciliation_queue(
        State(state.clone()),
        site_scope("site-1"),
        Json(StageReconciliationQueueRequest {
            site_id: "site-1".to_string(),
            matches: vec![
                sample_match(
                    "m-approved",
                    "TXN-1",
                    "other-site",
                    "100.00",
                    "2026-11-01",
                    ReconciliationStatus::Approved,
                )?,
                sample_match(
                    "m-rejected",
                    "TXN-2",
                    "other-site",
                    "200.00",
                    "2026-11-02",
                    ReconciliationStatus::Rejected,
                )?,
                sample_match(
                    "m-unmatched",
                    "TXN-3",
                    "other-site",
                    "250.00",
                    "2026-11-03",
                    ReconciliationStatus::Unmatched,
                )?,
                sample_match(
                    "m-already",
                    "TXN-4",
                    "other-site",
                    "300.00",
                    "2026-11-04",
                    ReconciliationStatus::AlreadyProcessed,
                )?,
            ],
        }),
    )
    .await
    .map_err(|(_, msg)| msg)?;

    assert_eq!(staged.len(), 4);
    assert!(staged.iter().all(|m| m.site_id == "site-1"));
    assert_eq!(staged[0].status, ReconciliationStatus::PendingApproval);
    assert_eq!(staged[1].status, ReconciliationStatus::PendingApproval);
    assert_eq!(staged[2].status, ReconciliationStatus::Unmatched);
    assert_eq!(staged[3].status, ReconciliationStatus::AlreadyProcessed);
    Ok(())
}

#[tokio::test]
async fn stage_skips_empty_and_duplicate_match_ids_and_enforces_tenant_pin(
) -> Result<(), Box<dyn std::error::Error>> {
    let state = AppState::new();
    let mismatch = stage_reconciliation_queue(
        State(state.clone()),
        site_scope("site-1"),
        Json(StageReconciliationQueueRequest {
            site_id: "site-2".to_string(),
            matches: vec![],
        }),
    )
    .await;
    assert!(mismatch.is_err());

    let (_, Json(first)) = stage_reconciliation_queue(
        State(state.clone()),
        site_scope("site-1"),
        Json(StageReconciliationQueueRequest {
            site_id: "site-1".to_string(),
            matches: vec![
                sample_match(
                    "   ",
                    "TXN-EMPTY",
                    "site-1",
                    "50.00",
                    "2026-11-01",
                    ReconciliationStatus::Unmatched,
                )?,
                sample_match(
                    "m-dup",
                    "TXN-DUP",
                    "site-1",
                    "150.00",
                    "2026-11-01",
                    ReconciliationStatus::Unmatched,
                )?,
                sample_match(
                    "m-dup",
                    "TXN-DUP-2",
                    "site-1",
                    "150.00",
                    "2026-11-02",
                    ReconciliationStatus::Unmatched,
                )?,
            ],
        }),
    )
    .await
    .map_err(|(_, msg)| msg)?;
    assert_eq!(first.len(), 1);
    assert_eq!(first[0].match_id, "m-dup");

    // A match_id already stored under another site must also be skipped globally.
    let (_, Json(cross_site)) = stage_reconciliation_queue(
        State(state.clone()),
        site_scope("site-2"),
        Json(StageReconciliationQueueRequest {
            site_id: "site-2".to_string(),
            matches: vec![sample_match(
                "m-dup",
                "TXN-OTHER-SITE",
                "site-2",
                "200.00",
                "2026-11-03",
                ReconciliationStatus::Unmatched,
            )?],
        }),
    )
    .await
    .map_err(|(_, msg)| msg)?;
    assert!(cross_site.is_empty());
    Ok(())
}

#[tokio::test]
async fn stage_skips_a_bank_line_already_in_the_queue_whatever_its_status(
) -> Result<(), Box<dyn std::error::Error>> {
    let state = AppState::new();
    let line = |match_id: &str, date: &str, status| {
        sample_match(match_id, "A004", "site-1", "250.00", date, status)
    };
    state.inner.write().await.reconciliation_queue.push(line(
        "m-old",
        "2026-11-10",
        ReconciliationStatus::Rejected,
    )?);

    let (_, Json(staged)) = stage_reconciliation_queue(
        State(state.clone()),
        site_scope("site-1"),
        Json(StageReconciliationQueueRequest {
            site_id: "site-1".to_string(),
            matches: vec![
                line("m-again", "2026-11-10", ReconciliationStatus::Unmatched)?,
                line("m-later", "2026-12-10", ReconciliationStatus::Unmatched)?,
            ],
        }),
    )
    .await
    .map_err(|(_, msg)| msg)?;

    let ids: Vec<&str> = staged.iter().map(|m| m.match_id.as_str()).collect();
    assert_eq!(ids, ["m-later"]);
    Ok(())
}
