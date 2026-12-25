//! The SPEC-009 persistence port.
//!
//! Services call `FinanceStore` and never look at the pool themselves. With
//! PostgreSQL a change is written first and applied to memory only after it
//! committed (so a failed write leaves both unchanged); without a database the
//! store assigns ids from the in-memory collection.

use crate::db::announcement_repository::AnnouncementChange;
use crate::models::ResidentIssueReport;
use deadpool_postgres::Pool;

use crate::db::finance_records::{self as rec, Record};
use crate::db::{self, require_id, tenant_guard, unit_repository, DbResult};
use crate::finance_book::FinanceBook;
use crate::models::{CompanyMember, CompanyMemberCandidate};
use crate::state::{AppState, AppStateInner};

/// Selects the collection of a record type inside the book.
pub type Collection<T> = fn(&mut FinanceBook) -> &mut Vec<T>;

#[derive(Clone)]
pub struct FinanceStore {
    state: AppState,
}

fn next_memory_id<T: Record>(items: &[T]) -> i64 {
    items.iter().map(Record::id).max().unwrap_or(0) + 1
}

impl FinanceStore {
    pub fn new(state: &AppState) -> Self {
        Self {
            state: state.clone(),
        }
    }

    pub fn state(&self) -> &AppState {
        &self.state
    }

    fn pool(&self) -> Option<&Pool> {
        self.state.db_pool()
    }

    pub fn has_database(&self) -> bool {
        self.pool().is_some()
    }

    /// Returns the canonical active unit inventory when PostgreSQL is enabled.
    pub async fn unit_inventory(
        &self,
        site_id: &str,
    ) -> DbResult<Option<Vec<unit_repository::InventoryUnit>>> {
        match self.pool() {
            Some(pool) => Ok(Some(
                unit_repository::site_unit_inventory_from_db(pool, site_id).await?,
            )),
            None => Ok(None),
        }
    }

    /// Reads the in-memory state under a read lock (never held across `.await`).
    pub async fn read<R>(&self, f: impl FnOnce(&AppStateInner) -> R) -> R {
        let inner = self.state.inner.read().await;
        f(&inner)
    }

    /// Inserts a new record and returns it with its id.
    pub async fn insert<T: Record>(&self, mut record: T, collection: Collection<T>) -> DbResult<T> {
        match self.pool() {
            Some(pool) => {
                // tenant-guard: platform — FinanceStore callers pin site_id; Record covers both tenant and platform tables.
                let mut client = pool.get().await?;
                let tx = tenant_guard::begin_platform_tx(&mut client).await?;
                let id = rec::insert(&*tx, &record).await?;
                tx.commit().await?;
                record.set_id(id);
                let mut inner = self.state.inner.write().await;
                collection(&mut inner.finance).push(record.clone());
            }
            None => {
                let mut inner = self.state.inner.write().await;
                let items = collection(&mut inner.finance);
                record.set_id(next_memory_id(items));
                items.push(record.clone());
            }
        }
        Ok(record)
    }

    /// Inserts a parent and its children in one transaction; `link` sets the
    /// parent id on each child.
    pub async fn insert_with_children<P: Record, C: Record>(
        &self,
        mut parent: P,
        parents: Collection<P>,
        mut children: Vec<C>,
        kids: Collection<C>,
        link: fn(&mut C, i64),
    ) -> DbResult<(P, Vec<C>)> {
        match self.pool() {
            Some(pool) => {
                // tenant-guard: platform — FinanceStore callers pin site_id; Record covers both tenant and platform tables.
                let mut client = pool.get().await?;
                let tx = client.transaction().await?;
                tenant_guard::tx_bind_platform(&tx).await?;
                let id = rec::insert(&*tx, &parent).await?;
                parent.set_id(id);
                for child in children.iter_mut() {
                    link(child, id);
                    let cid = rec::insert(&*tx, child).await?;
                    child.set_id(cid);
                }
                tx.commit().await?;
                let mut inner = self.state.inner.write().await;
                parents(&mut inner.finance).push(parent.clone());
                kids(&mut inner.finance).extend(children.iter().cloned());
            }
            None => {
                let mut inner = self.state.inner.write().await;
                let book = &mut inner.finance;
                let id = next_memory_id(parents(book));
                parent.set_id(id);
                parents(book).push(parent.clone());
                let base_id = next_memory_id(kids(book));
                for (offset, child) in children.iter_mut().enumerate() {
                    link(child, id);
                    child.set_id(base_id + offset as i64);
                }

                kids(book).extend(children.iter().cloned());
            }
        }
        Ok((parent, children))
    }

    /// Replaces a stored record (matched by id).
    pub async fn update<T: Record>(&self, record: T, collection: Collection<T>) -> DbResult<T> {
        if let Some(p) = self.pool() {
            // tenant-guard: platform — FinanceStore callers pin site_id; Record covers both tenant and platform tables.
            let mut client = p.get().await?;
            let tx = tenant_guard::begin_platform_tx(&mut client).await?;
            rec::update(&*tx, &record).await?;
            tx.commit().await?;
        }
        let mut inner = self.state.inner.write().await;
        let items = collection(&mut inner.finance);
        match items.iter_mut().find(|r| r.id() == record.id()) {
            Some(slot) => *slot = record.clone(),
            None => return Err(format!("{} {} is not loaded", T::TABLE, record.id()).into()),
        }
        Ok(record)
    }

    /// Changes a published announcement and writes its audit event in the same
    /// transaction. `false` means it is no longer published; nothing changed.
    pub async fn change_announcement(
        &self,
        site_id: &str,
        id: i64,
        change: AnnouncementChange,
        actor_id: &str,
        action: &str,
        changes: serde_json::Value,
    ) -> DbResult<bool> {
        // One change at a time, so the cache is updated in commit order.
        static ORDER: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());
        let _order = ORDER.lock().await;
        if let Some(pool) = self.pool() {
            let written = crate::db::announcement_repository::update_with_audit(
                pool, site_id, id, &change, actor_id, action, &changes,
            )
            .await?;
            if !written {
                return Ok(false);
            }
        }
        let mut inner = self.state.inner.write().await;
        let Some(slot) = inner
            .finance
            .notifications
            .iter_mut()
            .find(|n| n.id == id && n.withdrawn_at.is_none())
        else {
            // With a database the commit above decides; the cache may lag it.
            return Ok(self.pool().is_some());
        };
        match change {
            AnnouncementChange::Edit { title, body, at } => {
                slot.subject = title;
                slot.body = body;
                slot.edited_at = Some(at);
            }
            AnnouncementChange::Withdraw { at, by } => {
                slot.withdrawn_at = Some(at);
                slot.withdrawn_by = Some(by);
            }
        }
        Ok(true)
    }

    /// Saves a fault report's new status and writes its audit event with it.
    pub async fn change_issue_report_status(
        &self,
        report: ResidentIssueReport,
        actor_id: &str,
        changes: serde_json::Value,
    ) -> DbResult<ResidentIssueReport> {
        crate::db::issue_report_repository::update_status_with_audit(
            self.pool(),
            &report,
            actor_id,
            &changes,
        )
        .await?;
        let mut inner = self.state.inner.write().await;
        let slot = inner
            .finance
            .issue_reports
            .iter_mut()
            .find(|r| r.id == report.id);
        match slot {
            Some(slot) => *slot = report.clone(),
            None => return Err(format!("issue report {} is not loaded", report.id).into()),
        }
        Ok(report)
    }

    /// Inserts a record with no id yet, or updates one that has an id.
    pub async fn upsert<T: Record>(&self, record: T, collection: Collection<T>) -> DbResult<T> {
        if record.id() > 0 {
            self.update(record, collection).await
        } else {
            self.insert(record, collection).await
        }
    }

    /// Deletes records by id.
    pub async fn delete<T: Record>(&self, ids: &[i64], collection: Collection<T>) -> DbResult<()> {
        if let Some(p) = self.pool() {
            // tenant-guard: platform — FinanceStore callers pin site_id; Record covers both tenant and platform tables.
            let mut client = p.get().await?;
            let tx = tenant_guard::begin_platform_tx(&mut client).await?;
            for id in ids {
                rec::delete::<T>(&*tx, *id).await?;
            }
            tx.commit().await?;
        }
        let mut inner = self.state.inner.write().await;
        collection(&mut inner.finance).retain(|r| !ids.contains(&r.id()));
        Ok(())
    }

    /// Deletes a management company, its site bindings and members in one
    /// transaction.
    pub async fn delete_company(&self, company_id: i64) -> DbResult<()> {
        if let Some(p) = self.pool() {
            // tenant-guard: platform — companies span several sites.
            let mut client = p.get().await?;
            let tx = tenant_guard::begin_platform_tx(&mut client).await?;
            rec::delete_management_company(&*tx, company_id).await?;
            tx.commit().await?;
        }
        let mut inner = self.state.inner.write().await;
        let book = &mut inner.finance;
        book.company_sites.retain(|l| l.company_id != company_id);
        book.company_members.retain(|m| m.company_id != company_id);
        book.companies.retain(|c| c.id != company_id);
        Ok(())
    }

    /// Active site managers from the database (`None` without one).
    pub async fn active_site_managers(
        &self,
        limit: i64,
    ) -> DbResult<Option<Vec<CompanyMemberCandidate>>> {
        let Some(p) = self.pool() else {
            return Ok(None);
        };
        // tenant-guard: platform — the company form spans every site.
        let mut client = p.get().await?;
        let tx = tenant_guard::begin_platform_read(&mut client).await?;
        let users = rec::active_site_managers(&*tx, limit).await?;
        tx.commit().await?;
        Ok(Some(users))
    }

    /// A company's members from the database (`None` without one).
    pub async fn company_members(&self, company_id: i64) -> DbResult<Option<Vec<CompanyMember>>> {
        let Some(p) = self.pool() else {
            return Ok(None);
        };
        // tenant-guard: platform — companies span several sites.
        let mut client = p.get().await?;
        let tx = tenant_guard::begin_platform_read(&mut client).await?;
        let members = rec::company_members(&*tx, company_id).await?;
        tx.commit().await?;
        Ok(Some(members))
    }

    /// Lowers what a liability owes (approved waiver or write-off) in the
    /// database and in memory.
    pub async fn apply_due_adjustment(
        &self,
        due_id: &str,
        principal: rust_decimal::Decimal,
        penalty: rust_decimal::Decimal,
    ) -> DbResult<()> {
        if let Some(p) = self.pool() {
            // tenant-guard: platform — FinanceStore callers pin site_id; Record covers both tenant and platform tables.
            let mut client = p.get().await?;
            let tx = tenant_guard::begin_platform_tx(&mut client).await?;
            rec::apply_due_adjustment(&*tx, due_id, principal, penalty).await?;
            tx.commit().await?;
        }
        let mut inner = self.state.inner.write().await;
        let due = inner
            .dues
            .iter_mut()
            .find(|d| d.id == due_id)
            .ok_or_else(|| format!("Liability {} is not loaded", due_id))?;
        due.principal_amount = principal;
        due.delay_penalty = penalty;
        crate::domain::dues_ledger::refresh(due);
        if due.total_amount > rust_decimal::Decimal::ZERO
            && due.status == crate::models::DebtStatus::Paid
        {
            due.status = crate::models::DebtStatus::Overdue;
        }
        Ok(())
    }

    pub async fn set_budget_transition(
        &self,
        site_id: &str,
        until: Option<chrono::NaiveDate>,
    ) -> DbResult<()> {
        if let Some(p) = self.pool() {
            // tenant-guard: platform — FinanceStore callers pin site_id; Record covers both tenant and platform tables.
            let mut client = p.get().await?;
            let tx = tenant_guard::begin_platform_tx(&mut client).await?;
            rec::set_site_budget_transition(&*tx, site_id, until).await?;
            tx.commit().await?;
        }
        let mut inner = self.state.inner.write().await;
        let key = inner
            .sites
            .iter()
            .find(|s| crate::domain::same_id(&s.id, site_id))
            .map(|s| s.id.clone())
            .unwrap_or_else(|| site_id.to_string());
        match until {
            Some(d) => {
                inner.finance.budget_transitions.insert(key, d);
            }
            None => {
                inner.finance.budget_transitions.remove(&key);
            }
        }
        Ok(())
    }

    /// Units whose owner or tenant has this national id (none without a database:
    /// national ids are never held in memory).
    pub async fn units_by_national_id(
        &self,
        site_id: &str,
        national_id: &str,
    ) -> DbResult<Vec<String>> {
        match self.pool() {
            Some(pool) => {
                let site = require_id("site", site_id)?;
                let mut client = pool.get().await?;
                let tx = tenant_guard::begin_tenant_read(&mut client, site).await?;
                let units = rec::units_by_national_id(&*tx, site_id, national_id).await?;
                tx.commit().await?;
                Ok(units)
            }
            None => Ok(Vec::new()),
        }
    }

    /// Persists supplementary charges (STORY-07-13). `None` without a database (memory only);
    /// otherwise the new id of each charge, `None` where an identical charge exists.
    pub async fn persist_supplementary(
        &self,
        site_id: &str,
        charges: &[db::dues_repository::SupplementaryInsert<'_>],
    ) -> DbResult<Option<Vec<Option<String>>>> {
        let Some(pool) = self.pool() else {
            return Ok(None);
        };
        let ids = db::insert_supplementary_dues(pool, site_id, charges).await?;
        Ok(Some(
            ids.into_iter()
                .map(|id| id.map(|id| id.to_string()))
                .collect(),
        ))
    }

    /// Inserts a new liability (heat share and similar accruals). Returns `None`
    /// when the unit already has one for this period and expense type.
    pub async fn insert_due(
        &self,
        mut due: crate::models::DuesLiability,
    ) -> DbResult<Option<crate::models::DuesLiability>> {
        let due_site_id = self
            .state
            .inner
            .read()
            .await
            .units
            .iter()
            .find(|unit| crate::domain::same_id(&unit.id, &due.unit_id))
            .map(|unit| unit.site_id.clone())
            .ok_or_else(|| format!("Unit {} not found", due.unit_id))?;
        match self.pool() {
            Some(pool) => match db::insert_accrued_due(pool, &due, &due_site_id).await? {
                Some(id) => due.id = id.to_string(),
                None => return Ok(None),
            },
            None => {
                let inner = self.state.inner.read().await;
                if inner.dues.iter().any(|d| {
                    crate::domain::same_id(&d.unit_id, &due.unit_id)
                        && d.period == due.period
                        && d.expense_type == due.expense_type
                }) {
                    return Ok(None);
                }
                due.id = format!("due-{}", uuid::Uuid::new_v4().simple());
            }
        }
        let joint_owners = if due.debtor_type == crate::models::DebtorType::Tenant {
            match self.pool() {
                Some(pool) => db::load_joint_liability_owners(pool, &due.id, &due_site_id).await?,
                None => {
                    let inner = self.state.inner.read().await;
                    inner
                        .units
                        .iter()
                        .find(|unit| crate::domain::same_id(&unit.id, &due.unit_id))
                        .and_then(|unit| {
                            unit.owner_user_id
                            .as_ref()
                            .and_then(|id| inner.users.iter().find(|user| &user.id == id))
                            .and_then(|owner| owner.person_id)
                            .map(|person_id| {
                                let period = crate::domain::billing_period::BillingPeriod::parse(
                                    &due.period,
                                )
                                .unwrap_or_else(|_| {
                                    crate::domain::billing_period::BillingPeriod::of_date(
                                        due.due_date,
                                    )
                                });
                                vec![crate::models::JointLiabilityOwner {
                                    person_id,
                                    tenant_person_id: unit
                                        .tenant_user_id
                                        .as_ref()
                                        .and_then(|id| {
                                            inner.users.iter().find(|user| &user.id == id)
                                        })
                                        .and_then(|tenant| tenant.person_id),
                                    start_date: period.first_day(),
                                    end_date: Some(period.last_day()),
                                }]
                            })
                        })
                        .unwrap_or_default()
                }
            }
        } else {
            Vec::new()
        };
        let mut inner = self.state.inner.write().await;
        if !joint_owners.is_empty() {
            inner
                .joint_liability_owners
                .insert(due.id.clone(), joint_owners);
        }
        inner.dues.push(due.clone());
        Ok(Some(due))
    }

    /// Units of a site that have a tenant (the occupant pays operational costs).
    pub async fn tenanted_units(
        &self,
        site_id: &str,
    ) -> DbResult<std::collections::HashSet<String>> {
        match self.pool() {
            Some(pool) => db::tenanted_unit_ids(pool, site_id).await,
            None => Ok(self
                .state
                .inner
                .read()
                .await
                .units
                .iter()
                .filter(|u| {
                    crate::domain::same_id(&u.site_id, site_id) && u.tenant_user_id.is_some()
                })
                .map(|u| u.id.clone())
                .collect()),
        }
    }

    /// Units with a titled owner.
    pub async fn owned_units(&self, site_id: &str) -> DbResult<std::collections::HashSet<String>> {
        match self.pool() {
            Some(pool) => db::owned_unit_ids(pool, site_id).await,
            None => Ok(self
                .state
                .inner
                .read()
                .await
                .units
                .iter()
                .filter(|u| {
                    crate::domain::same_id(&u.site_id, site_id) && u.owner_user_id.is_some()
                })
                .map(|u| u.id.clone())
                .collect()),
        }
    }

    pub async fn set_budget_decision(&self, budget_id: &str, decision_id: i64) -> DbResult<()> {
        if let Some(p) = self.pool() {
            // tenant-guard: platform — FinanceStore callers pin site_id; Record covers both tenant and platform tables.
            let mut client = p.get().await?;
            let tx = tenant_guard::begin_platform_tx(&mut client).await?;
            rec::set_budget_decision(&*tx, budget_id, decision_id).await?;
            tx.commit().await?;
        }
        self.state
            .inner
            .write()
            .await
            .finance
            .budget_decisions
            .insert(budget_id.to_string(), decision_id);
        Ok(())
    }

    pub async fn set_intent_options(
        &self,
        intent_id: &str,
        installments: i32,
        save_card: bool,
    ) -> DbResult<()> {
        if let Some(p) = self.pool() {
            // tenant-guard: platform — FinanceStore callers pin site_id; Record covers both tenant and platform tables.
            let mut client = p.get().await?;
            let tx = tenant_guard::begin_platform_tx(&mut client).await?;
            rec::set_intent_options(&*tx, intent_id, installments, save_card).await?;
            tx.commit().await?;
        }
        self.state
            .inner
            .write()
            .await
            .finance
            .intent_options
            .insert(intent_id.to_string(), (installments, save_card));
        Ok(())
    }
}
