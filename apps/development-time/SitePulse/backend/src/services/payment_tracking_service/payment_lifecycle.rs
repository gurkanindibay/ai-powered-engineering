use super::*;

impl PaymentTrackingService {
    /// Writes today's debt aging report of every site to `debt_aging_snapshots`
    /// (O-8, regulatory report F17). Re-running on the same day replaces that
    /// day's rows. Returns the number of unit/debtor rows written.
    pub async fn snapshot_debt_aging(&self, site_filter: Option<&str>) -> PaymentResult<usize> {
        self.snapshot_debt_aging_at(site_filter, self.state.clock.now())
            .await
            .map_err(|error| PaymentError::Unavailable(error.to_string()))
    }

    /// Writes aging snapshots as of an explicit instant.
    pub async fn snapshot_debt_aging_at(
        &self,
        site_filter: Option<&str>,
        now: chrono::DateTime<Utc>,
    ) -> Result<usize, LedgerReadError> {
        let site_ids: Vec<String> = {
            let inner = self.state.inner.read().await;
            inner
                .sites
                .iter()
                .filter(|s| {
                    site_filter
                        .map(|f| crate::auth::same_id(f, &s.id))
                        .unwrap_or(true)
                })
                .map(|s| s.id.clone())
                .collect()
        };
        let mut written = 0;
        for site in site_ids {
            let report = self.get_debt_aging_report_at(&site, now).await?;
            written += match self.state.pool {
                Some(ref pool) => crate::db::save_debt_aging_snapshot(pool, &site, &report)
                    .await
                    .map_err(|error| LedgerReadError::Unavailable(error.to_string()))?,
                None => report.brackets.len(),
            };
        }
        Ok(written)
    }

    /// Retrieve digital receipt by ID or receipt number, with its unit label.
    pub async fn get_receipt(
        &self,
        site_id: &str,
        identifier: &str,
    ) -> PaymentResult<PaymentReceipt> {
        let mut receipt = self.find_receipt(site_id, identifier).await?;
        self.fill_unit_label(&mut receipt).await;
        Ok(receipt)
    }

    /// Stored receipts carry no block and door label; every receipt returned to
    /// a client gets it here.
    pub(super) async fn fill_unit_label(&self, receipt: &mut PaymentReceipt) {
        let inner = self.state.inner.read().await;
        receipt.unit_label = inner
            .units
            .iter()
            .find(|u| crate::auth::same_id(&u.id, &receipt.unit_id))
            .map(|u| inner.unit_label(&u.block_id, u.unit_number));
    }

    async fn find_receipt(&self, site_id: &str, identifier: &str) -> PaymentResult<PaymentReceipt> {
        let inner = self.state.inner.read().await;

        let num_id = identifier.parse::<i64>().ok();

        let receipt = inner
            .payment_receipts
            .iter()
            .find(|r| {
                if !site_id.is_empty() && r.site_id != site_id && site_id != "all" {
                    return false;
                }
                r.receipt_number == identifier || num_id.map(|n| r.id == n).unwrap_or(false)
            })
            .cloned();
        drop(inner);

        if let Some(r) = receipt {
            return Ok(r);
        }

        if let Some(ref pool) = self.state.pool {
            let site_num = if site_id.is_empty() || site_id == "all" {
                0
            } else {
                crate::db::require_id("site", site_id).map_err(PaymentError::Invalid)?
            };
            if let Some(r) = crate::db::find_payment_receipt(pool, site_num, identifier)
                .await
                .map_err(|e| PaymentError::Unavailable(e.to_string()))?
            {
                return Ok(r);
            }
        }

        Err(PaymentError::NotFound(format!(
            "Makbuz bulunamadı: {}",
            identifier
        )))
    }

    /// Transfer property title deed ownership (ev satışı) with debt freeze & handover
    pub async fn transfer_ownership(
        &self,
        req: TransferOwnershipRequest,
    ) -> PaymentResult<TransferOwnershipResponse> {
        let site_id = req.site_id.unwrap_or_default();
        let unit_id = req.unit_id.clone();
        let now = self.state.clock.now();
        let mut inner = self.state.inner.write().await;
        // Dates are the site's local dates (an Istanbul evening is already tomorrow in UTC).
        let today = crate::services::finance_common::local_date(&inner, &site_id, now);
        let transfer_date = req.transfer_date.unwrap_or(today);

        // Find unit
        let mut unit_idx = inner
            .units
            .iter()
            .position(|u| u.id == unit_id)
            .ok_or_else(|| PaymentError::NotFound(format!("Daire bulunamadı: {}", unit_id)))?;
        if !crate::auth::same_id(&inner.units[unit_idx].site_id, &site_id) {
            return Err(PaymentError::Forbidden(
                "Daire belirtilen siteye ait değil.".to_string(),
            ));
        }
        if let Err(err) = crate::services::finance_common::reject_closed_month_occupancy_or_sale(
            &inner,
            &site_id,
            transfer_date,
            &unit_id,
        ) {
            return Err(match err {
                crate::services::finance_common::FinanceError::Conflict(msg) => {
                    PaymentError::Conflict(msg)
                }
                other => PaymentError::Invalid(other.to_string()),
            });
        }

        let old_owner_user_id = inner.units[unit_idx].owner_user_id.clone();
        let old_owner_name = old_owner_user_id
            .as_ref()
            .and_then(|oid| {
                inner
                    .users
                    .iter()
                    .find(|u| &u.id == oid)
                    .map(|u| u.full_name.clone())
            })
            .unwrap_or_else(|| "Eski Kat Maliki".to_string());

        // Calculate exit balance for old owner (all unpaid debts as of transfer date)
        let old_owner_exit_balance: Decimal = inner
            .dues
            .iter()
            .filter(|d| d.unit_id == unit_id && d.status.is_collectable())
            .map(|d| d.total_amount)
            .sum();

        // Register new owner user
        let max_u = inner
            .users
            .iter()
            .filter_map(|u| crate::db::parse_id_to_i64(&u.id))
            .max()
            .unwrap_or(0);
        let new_user_id = (max_u + 1).to_string();
        let new_owner_email = req
            .new_owner_email
            .clone()
            .unwrap_or_else(|| format!("owner.{}@sitepulse.local", new_user_id));

        let new_user = User {
            id: new_user_id.clone(),
            site_id: site_id.clone(),
            full_name: req.new_owner_name.clone(),
            email: new_owner_email.clone(),
            phone: req.new_owner_phone.clone().unwrap_or_default(),
            password_hash: Some("ARGON2_TEMP_HASH".to_string()),
            role: Role::HomeOwner,
            must_change_password: true,
            auth_provider: AuthProvider::Local,
            google_sub: None,
            avatar_url: None,
            created_at: now,
            person_id: None,
        };

        // Archive old owner in unit_occupancies
        let notes = format!(
            "Mülk satışı / Tapu devri. Eski malik: {}, Çıkış bakiyesi: ₺{}. Yeni malik: {}. {}",
            old_owner_name,
            crate::money_format::format_try(old_owner_exit_balance),
            req.new_owner_name,
            req.notes.as_deref().unwrap_or_default()
        );

        let unit_num_i64 =
            crate::db::require_id("entity", &unit_id).map_err(PaymentError::Invalid)?;
        // Resolve the previous owner's person id from the account itself; an
        // unknown owner is recorded as 0 (never as someone else's person id).
        let old_person_id = old_owner_user_id
            .as_deref()
            .and_then(|uid| {
                inner
                    .users
                    .iter()
                    .find(|u| u.id == uid)
                    .and_then(|u| u.person_id)
                    .or_else(|| uid.strip_prefix("person-").and_then(|n| n.parse().ok()))
            })
            .unwrap_or(0);
        let old_owner_start_date = old_owner_user_id
            .as_deref()
            .and_then(|uid| inner.users.iter().find(|u| u.id == uid))
            .map(|user| {
                crate::services::finance_common::local_date(&inner, &site_id, user.created_at)
            })
            .unwrap_or_else(|| NaiveDate::from_ymd_opt(2020, 1, 1).unwrap_or(transfer_date))
            .min(transfer_date);

        let history_item = OccupancyHistoryItem {
            id: now.timestamp_millis(),
            unit_id: unit_num_i64,
            person_id: old_person_id,
            person_name: old_owner_name.clone(),
            person_phone: None,
            person_email: None,
            role: DebtorType::Owner,
            start_date: old_owner_start_date.to_string(),
            end_date: Some(transfer_date.to_string()),
            is_active: false,
            exit_balance: old_owner_exit_balance,
            notes: Some(notes.clone()),
            created_at: now,
        };

        // PostgreSQL is the source of truth: a refused transfer changes nothing,
        // in the database or in memory.
        let mut old_owner_exit_balance = old_owner_exit_balance;
        let mut buyer_person_id = req.new_owner_person_id;
        if let Some(pool) = self.state.pool.clone() {
            let unit_index_id = inner.units[unit_idx].id.clone();
            drop(inner);
            let outcome = crate::db::transfer_unit_ownership_db(
                &pool,
                &crate::db::TitleTransfer {
                    unit_id: &unit_id,
                    site_id: &site_id,
                    new_user: &new_user,
                    buyer_person_id: req.new_owner_person_id,
                    new_owner_moves_in: req.new_owner_moves_in,
                    transfer_date,
                    today,
                    notes: req.notes.as_deref(),
                },
            )
            .await
            .map_err(|e| PaymentError::Invalid(e.to_string()))?;
            if let Some(balance) = outcome.exit_balance {
                old_owner_exit_balance = balance;
            }
            buyer_person_id = Some(outcome.buyer_person_id);
            inner = self.state.inner.write().await;
            unit_idx = inner
                .units
                .iter()
                .position(|u| u.id == unit_index_id)
                .ok_or_else(|| PaymentError::NotFound(format!("Daire bulunamadı: {}", unit_id)))?;
            // PostgreSQL already moved the seller's advance to each hold; mirror it.
            for (person, amount) in &outcome.held_advance {
                inner.adjust_advance(&unit_id, "OWNER", -*amount);
                inner.hold_advance(&unit_id, &person.to_string(), "OWNER", *amount);
            }
        } else {
            if transfer_date > today {
                return Err(PaymentError::Invalid(
                    crate::domain::unit_state::TransitionError::FutureDate {
                        date: transfer_date,
                    }
                    .to_string(),
                ));
            }
            // The same rule without a database: the money leaves the unit's role
            // bucket and stays with the seller who paid it.
            let seller_advance = inner.advance_of(&unit_id, "OWNER");
            if seller_advance > Decimal::ZERO {
                let Some(seller) = (old_person_id > 0).then_some(old_person_id) else {
                    return Err(PaymentError::Conflict(
                        "The unit has an owner advance but no owner on record to hold it"
                            .to_string(),
                    ));
                };
                inner.adjust_advance(&unit_id, "OWNER", -seller_advance);
                inner.hold_advance(&unit_id, &seller.to_string(), "OWNER", seller_advance);
            }
        }

        let assigned_person_id = buyer_person_id.unwrap_or_else(|| {
            inner
                .users
                .iter()
                .filter_map(|u| u.person_id)
                .max()
                .unwrap_or(100)
                + 1
        });
        let new_user = User {
            id: format!("person-{}", assigned_person_id),
            person_id: Some(assigned_person_id),
            ..new_user
        };

        let history_item = OccupancyHistoryItem {
            exit_balance: old_owner_exit_balance,
            ..history_item
        };
        inner.users.push(new_user.clone());
        {
            let entries = inner.unit_occupancies.entry(unit_id.clone()).or_default();
            // The database ends the seller's session on the transfer date and opens the
            // buyer's; memory mirrors it, so accrual splits the sold month by day.
            let mut closed = false;
            for entry in entries
                .iter_mut()
                .filter(|entry| entry.is_active && entry.role == DebtorType::Owner)
            {
                entry.end_date = Some(transfer_date.to_string());
                entry.is_active = false;
                entry.exit_balance = old_owner_exit_balance;
                closed = true;
            }
            if !closed {
                entries.push(history_item);
            }
            if req.new_owner_moves_in {
                entries.push(OccupancyHistoryItem {
                    id: now.timestamp_millis() + 1,
                    unit_id: unit_num_i64,
                    person_id: assigned_person_id,
                    person_name: req.new_owner_name.clone(),
                    person_phone: None,
                    person_email: None,
                    role: DebtorType::Owner,
                    start_date: transfer_date.to_string(),
                    end_date: None,
                    is_active: true,
                    exit_balance: Decimal::ZERO,
                    notes: None,
                    created_at: now,
                });
            }
        }

        // Update unit owner
        inner.units[unit_idx].owner_user_id = Some(format!("person-{}", assigned_person_id));
        if req.new_owner_moves_in {
            inner.units[unit_idx].tenant_user_id = None;
        }
        drop(inner);

        Ok(TransferOwnershipResponse {
            success: true,
            correction_requests: Vec::new(),
            seller_pays_override: None,
            warnings: Vec::new(),
            message: format!(
                "Mülk tapu devri başarıyla tamamlandı. Yeni malik ({}) kaydedildi. Eski malik bakiye dökümü arşivlendi.",
                req.new_owner_name
            ),
            unit_id,
            old_owner_name,
            old_owner_exit_balance,
            new_owner_name: req.new_owner_name,
            transferred_at: now,
        })
    }
}
