use super::*;

pub async fn parse_bank_statement(
    State(state): State<AppState>,
    scope: crate::tenancy::TenantScope,
    Json(mut payload): Json<ParseBankStatementRequest>,
) -> Result<(StatusCode, Json<ParseBankStatementResponse>), (StatusCode, String)> {
    scope.pin(&mut payload.site_id)?;
    // Automatically derive permissible format from the site's active bank account
    let bank_service = SiteBankAccountService::new(state.clone());
    let active_account = bank_service
        .get_active_account(&payload.site_id)
        .await
        .map_err(|error| {
            (
                StatusCode::SERVICE_UNAVAILABLE,
                crate::error::sanitized("Bank account could not be read", &error),
            )
        })?;

    let effective_format = match active_account {
        Some(ref account) => {
            let bank_fmt = match account.statement_format.as_str() {
                "EXCEL" => BankStatementFormat::Excel,
                "CSV" => BankStatementFormat::Csv,
                "MT940" => BankStatementFormat::Mt940,
                _ => BankStatementFormat::Auto,
            };

            // If caller specified an explicit format, verify it matches the active bank's permissible format
            if let Some(req_fmt) = payload.format {
                if req_fmt != BankStatementFormat::Auto && req_fmt != bank_fmt {
                    return Err((
                        StatusCode::BAD_REQUEST,
                        format!(
                            "Invalid file format: Site '{}' bank '{}' requires {} statement files. {:?} is not allowed.",
                            payload.site_id, account.bank_name, account.statement_format, req_fmt
                        ),
                    ));
                }
            }

            // Validate file content structure against bank's format
            let trimmed = payload.content.trim();
            let is_mt940 = trimmed.starts_with(":20:")
                || (trimmed.contains(":61:") && trimmed.contains(":86:"));
            if bank_fmt == BankStatementFormat::Mt940 && !is_mt940 {
                return Err((
                    StatusCode::BAD_REQUEST,
                    format!(
                        "File format mismatch: Bank '{}' requires SWIFT MT940 format (with :20:, :61:, :86: tags), but uploaded file is tabular/CSV.",
                        account.bank_name
                    ),
                ));
            } else if (bank_fmt == BankStatementFormat::Excel
                || bank_fmt == BankStatementFormat::Csv)
                && is_mt940
            {
                return Err((
                    StatusCode::BAD_REQUEST,
                    format!(
                        "File format mismatch: Bank '{}' requires {} format, but uploaded file appears to be SWIFT MT940.",
                        account.bank_name, account.statement_format
                    ),
                ));
            }

            Some(bank_fmt)
        }
        None => payload.format,
    };

    let parser = crate::services::BankStatementParser::new();
    let recon_service = crate::services::ReconciliationService::new();

    let today = {
        let inner = state.inner.read().await;
        crate::services::finance_common::site_today_at(&inner, &payload.site_id, state.now())
    };
    let report = parser
        .parse_statement_report(&payload.content, effective_format, today)
        .map_err(|e| (StatusCode::BAD_REQUEST, e.to_string()))?;
    let txns = report.transactions;
    let mut inner = state.inner.write().await;

    // Filter units, users, and dues for the requested site_id
    let site_units: Vec<IndependentUnit> = inner
        .units
        .iter()
        .filter(|u| u.site_id == payload.site_id)
        .cloned()
        .collect();

    let site_blocks: Vec<crate::models::BlockDto> = inner
        .blocks
        .iter()
        .filter(|b| crate::auth::same_id(&b.site_id, &payload.site_id))
        .cloned()
        .collect();

    let site_users: Vec<User> = inner
        .users
        .iter()
        .filter(|u| u.site_id == payload.site_id)
        .cloned()
        .collect();

    let site_dues: Vec<DuesLiability> = inner
        .dues
        .iter()
        .filter(|d| site_units.iter().any(|u| u.id == d.unit_id))
        .cloned()
        .collect();

    let mut matches = recon_service.reconcile_transactions_with_site_and_blocks(
        Some(&payload.site_id),
        &txns,
        &site_units,
        &site_blocks,
        &site_users,
        &site_dues,
        today,
    );

    let already_approved_refs: std::collections::HashSet<String> = inner
        .reconciliation_queue
        .iter()
        .filter(|m| {
            crate::auth::same_id(&m.site_id, &payload.site_id)
                && m.status == ReconciliationStatus::Approved
        })
        .flat_map(|m| {
            let mut refs = Vec::new();
            let tid = m.transaction.transaction_id.trim();
            if !tid.is_empty() && !super::is_legacy_mt940_id(tid) {
                refs.push(tid.to_string());
            }
            if let Some(r) = &m.transaction.reference_no {
                let r_trimmed = r.trim();
                if !r_trimmed.is_empty() {
                    refs.push(r_trimmed.to_string());
                }
            }
            refs
        })
        .collect();
    let already_approved_legacy_mt940: std::collections::HashSet<_> = inner
        .reconciliation_queue
        .iter()
        .filter(|m| {
            crate::auth::same_id(&m.site_id, &payload.site_id)
                && m.status == ReconciliationStatus::Approved
                && super::is_legacy_mt940_id(m.transaction.transaction_id.trim())
        })
        .map(|m| super::legacy_mt940_line_key(&m.transaction))
        .collect();

    for m in &mut matches {
        let tid = m.transaction.transaction_id.trim();
        let ref_no = m.transaction.reference_no.as_deref().unwrap_or("").trim();
        let matches_ref = (!tid.is_empty()
            && !super::is_legacy_mt940_id(tid)
            && already_approved_refs.contains(tid))
            || (!ref_no.is_empty() && already_approved_refs.contains(ref_no));
        let matches_legacy = (tid.starts_with("AUTO-") || super::is_legacy_mt940_id(tid))
            && already_approved_legacy_mt940
                .contains(&super::legacy_mt940_line_key(&m.transaction));
        if matches_ref || matches_legacy {
            m.status = ReconciliationStatus::AlreadyProcessed;
            m.status_code = ReconciliationStatus::AlreadyProcessed.as_str().to_string();
            m.notes = Some(
                "Bu dairenin aidatı daha önce zaten yüklenmiş / ödenmiştir. Mükerrer tahsilat önlendi."
                    .to_string(),
            );
        }
    }

    // Append to reconciliation queue in state
    for m in &matches {
        inner.reconciliation_queue.push(m.clone());
    }
    drop(inner);

    if let Some(ref pool) = state.pool {
        let site_bank_id = active_account
            .as_ref()
            .and_then(|a| crate::domain::parse_id_to_i64(&a.id));
        for m in &matches {
            crate::services::ReconciliationService::save_match_for_site(
                pool,
                m,
                &payload.site_id,
                site_bank_id,
            )
            .await
            .map_err(|e| {
                (
                    StatusCode::SERVICE_UNAVAILABLE,
                    crate::error::sanitized("Database write failed", &e),
                )
            })?;
        }
    }

    let matched_count = matches
        .iter()
        .filter(|m| m.status == ReconciliationStatus::PendingApproval)
        .count();
    let already_processed_count = matches
        .iter()
        .filter(|m| m.status == ReconciliationStatus::AlreadyProcessed)
        .count();
    let unmatched_count = matches
        .iter()
        .filter(|m| m.status == ReconciliationStatus::Unmatched)
        .count();

    Ok((
        StatusCode::OK,
        Json(ParseBankStatementResponse {
            site_id: payload.site_id,
            total_transactions: matches.len(),
            matched_count,
            unmatched_count,
            already_processed_count,
            matches,
            skipped_entries: report.skipped,
        }),
    ))
}
