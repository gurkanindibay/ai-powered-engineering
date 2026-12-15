use super::*;

impl PaymentTrackingService {
    /// Query multi-channel payment stream with rich multi-criteria filters
    /// A database error is returned, never replaced by an empty list: an empty
    /// payment stream would read as "no money received".
    pub async fn get_payment_stream(
        &self,
        filter: PaymentStreamFilter,
    ) -> Result<PaymentStreamResponse, LedgerReadError> {
        let target_site = filter.site_id.unwrap_or_default();

        let all_entries = if let Some(p) = self.state.db_pool() {
            crate::db::fetch_payment_entries_from_db(p, Some(&target_site))
                .await
                .map_err(|e| LedgerReadError::Unavailable(format!("payment stream: {}", e)))?
        } else {
            let inner = self.state.inner.read().await;
            let mut entries = inner.payment_entries.clone();
            if entries.is_empty() {
                // Synthesize from existing homeowner payments and mock entries in memory mode
                for hp in &inner.homeowner_payments {
                    let unit_label = inner.unit_label(&hp.block_id, hp.unit_number);
                    let settlement_status = match hp.status {
                        PaymentMatchStatus::MatchedDebt
                        | PaymentMatchStatus::MatchedAdvance
                        | PaymentMatchStatus::PartiallyMatched => SettlementStatus::Settled,
                        PaymentMatchStatus::Pending => SettlementStatus::Unmatched,
                    };
                    entries.push(PaymentEntry {
                        id: crate::db::parse_id_to_i64(&hp.id).unwrap_or(0),
                        site_id: target_site.clone(),
                        unit_id: hp.unit_id.clone(),
                        unit_label: Some(unit_label),
                        payer_name: hp
                            .homeowner_name
                            .clone()
                            .unwrap_or_else(|| "Bilinmeyen Sakin".to_string()),
                        payer_role: DebtorType::Owner,
                        receipt_id: None,
                        receipt_number: hp
                            .reference_code
                            .clone()
                            .or_else(|| Some(format!("REC-{}", hp.id))),
                        settled_periods: Vec::new(),
                        amount: hp.amount,
                        payment_channel: hp.payment_method,
                        settlement_status,
                        description: hp.note.clone(),
                        external_reference: hp.reference_code.clone(),
                        payment_date: hp.created_at,
                        value_date: None,
                        created_at: hp.created_at,
                        entry_type: LEDGER_KIND_COLLECTION.to_string(),
                        reverses_entry_id: None,
                        reversal_reason: None,
                        recorded_by: None,
                    });
                }
            }
            entries
        };

        // Apply filters
        let inner = self.state.inner.read().await;
        let search_term = filter.search.as_ref().map(|s| s.to_lowercase());
        let mut filtered: Vec<PaymentEntry> = all_entries
            .into_iter()
            .filter(|e| {
                if !target_site.is_empty() && e.site_id != target_site && target_site != "all" {
                    return false;
                }
                if let Some(ch) = filter.channel {
                    if e.payment_channel != ch {
                        return false;
                    }
                }
                if let Some(role) = filter.payer_role {
                    if e.payer_role != role {
                        return false;
                    }
                }
                if let Some(status) = filter.settlement_status {
                    if e.settlement_status != status {
                        return false;
                    }
                }
                if let Some(ref uid) = filter.unit_id {
                    if !uid.is_empty() && &e.unit_id != uid {
                        return false;
                    }
                }
                let entry_date =
                    crate::services::finance_common::local_date(&inner, &e.site_id, e.payment_date);
                if let Some(start) = filter.start_date {
                    if entry_date < start {
                        return false;
                    }
                }
                if let Some(end) = filter.end_date {
                    if entry_date > end {
                        return false;
                    }
                }
                if let Some(ref kw) = search_term {
                    let matches_name = e.payer_name.to_lowercase().contains(kw);
                    let matches_unit = e
                        .unit_label
                        .as_ref()
                        .map(|l| l.to_lowercase().contains(kw))
                        .unwrap_or(false);
                    let matches_desc = e
                        .description
                        .as_ref()
                        .map(|d| d.to_lowercase().contains(kw))
                        .unwrap_or(false);
                    let matches_rcp = e
                        .receipt_number
                        .as_ref()
                        .map(|r| r.to_lowercase().contains(kw))
                        .unwrap_or(false);
                    let matches_ref = e
                        .external_reference
                        .as_ref()
                        .map(|r| r.to_lowercase().contains(kw))
                        .unwrap_or(false);
                    if !(matches_name || matches_unit || matches_desc || matches_rcp || matches_ref)
                    {
                        return false;
                    }
                }
                true
            })
            .collect();

        for entry in &mut filtered {
            if self.state.db_pool().is_none() {
                if let Some(receipt) = inner.payment_receipts.iter().find(|receipt| {
                    Some(receipt.id) == entry.receipt_id && receipt.site_id == entry.site_id
                }) {
                    if entry.settled_periods.is_empty() {
                        entry.settled_periods = receipt
                            .allocation_breakdown
                            .iter()
                            .map(|item| item.period.clone())
                            .filter(|period| !period.is_empty())
                            .collect();
                        let mut seen = std::collections::HashSet::new();
                        entry
                            .settled_periods
                            .retain(|period| seen.insert(period.clone()));
                    }
                }
            }
        }
        filtered.sort_by(|a, b| {
            b.payment_date
                .cmp(&a.payment_date)
                .then_with(|| b.id.cmp(&a.id))
        });

        let total_count = filtered.len();
        // A reversed payment and its contra entry (both REVERSED) cancel out.
        let total_volume: Decimal = filtered
            .iter()
            .filter(|e| e.settlement_status != SettlementStatus::Reversed)
            .map(|e| e.amount)
            .sum();
        let settled_volume: Decimal = filtered
            .iter()
            .filter(|e| e.settlement_status == SettlementStatus::Settled)
            .map(|e| e.amount)
            .sum();
        let unmatched_volume: Decimal = filtered
            .iter()
            .filter(|e| e.settlement_status == SettlementStatus::Unmatched)
            .map(|e| e.amount)
            .sum();

        let paged_entries = if let (Some(page), Some(page_size)) = (filter.page, filter.page_size) {
            let skip = page.saturating_sub(1) * page_size;
            filtered.into_iter().skip(skip).take(page_size).collect()
        } else if let Some(limit) = filter.limit {
            let offset = filter.offset.unwrap_or(0);
            filtered.into_iter().skip(offset).take(limit).collect()
        } else {
            filtered
        };

        Ok(PaymentStreamResponse {
            entries: paged_entries,
            total_volume,
            settled_volume,
            unmatched_volume,
            total_count,
        })
    }

    /// Calculate debt aging report grouped by brackets: current, 1-30, 31-60, 60+ days
    /// With PostgreSQL the report comes from the database only; an error is
    /// returned rather than silently falling back to the in-memory copy.
    pub async fn get_debt_aging_report(
        &self,
        site_id: &str,
    ) -> Result<DebtAgingReport, LedgerReadError> {
        self.get_debt_aging_report_at(site_id, self.state.clock.now())
            .await
    }

    /// Calculates the debt-aging report as of an explicit instant.
    pub async fn get_debt_aging_report_at(
        &self,
        site_id: &str,
        now: chrono::DateTime<Utc>,
    ) -> Result<DebtAgingReport, LedgerReadError> {
        crate::services::dues_store::dues_store(&self.state)
            .debt_aging_report_at(site_id, now)
            .await
    }

    /// Backdating window for manual payments, in days
    /// (`SITEPULSE_PAYMENT_BACKDATE_DAYS`, default 90).
    pub fn backdate_window_days() -> i64 {
        std::env::var("SITEPULSE_PAYMENT_BACKDATE_DAYS")
            .ok()
            .and_then(|v| v.trim().parse::<i64>().ok())
            .filter(|d| *d >= 0)
            .unwrap_or(90)
    }

    /// Reason a manually entered payment date is rejected: in the future
    /// (beyond a small clock-skew allowance) or older than `window_days`.
    pub fn payment_date_violation(
        payment_date: chrono::DateTime<Utc>,
        now: chrono::DateTime<Utc>,
        window_days: i64,
    ) -> Option<String> {
        if payment_date > now + chrono::Duration::minutes(5) {
            return Some("Ödeme tarihi gelecekte olamaz".to_string());
        }
        if payment_date < now - chrono::Duration::days(window_days) {
            return Some(format!(
                "Ödeme tarihi en fazla {window_days} gün geriye alınabilir"
            ));
        }
        None
    }
}
