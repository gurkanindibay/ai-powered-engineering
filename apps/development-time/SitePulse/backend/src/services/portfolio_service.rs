//! Management-company portfolio and fee invoicing, SPEC-009 R13 (verify the
//! e-document duties with a mali müşavir).
//!
//! A professional management company runs several sites. Its members (site
//! managers) and SaaS admins see one summary row per site. The company's
//! monthly fee per site is invoiced through the `EInvoiceIntegrator` port:
//! e-Fatura when the buyer has a VKN, otherwise e-Arşiv (a site is generally
//! not a taxpayer).

use chrono::{Datelike, NaiveDate, Utc};
use rust_decimal::{Decimal, RoundingStrategy};

use crate::domain::tax_id::TaxId;
use crate::finance_book::col;
use crate::models::*;
use crate::services::dues_ledger;
use crate::services::finance_common::*;
use crate::services::finance_store::FinanceStore;
use crate::state::{AppState, AppStateInner};

/// Default VAT on management services (verify the current rate).
pub const DEFAULT_VAT_PERCENT: i64 = 20;

/// Upper bound of the users `GET /saas/company-options` returns.
pub const MAX_COMPANY_OPTION_USERS: i64 = 500;

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[error("{0}")]
pub struct IntegratorError(pub String);

/// A GİB-authorised e-invoice integrator (özel entegratör).
pub trait EInvoiceIntegrator: Send + Sync {
    fn name(&self) -> &'static str;
    /// Issues the document and returns its ETTN (UUID).
    fn issue(&self, invoice: &FeeInvoice) -> Result<String, IntegratorError>;
}

pub struct SandboxIntegrator;

impl EInvoiceIntegrator for SandboxIntegrator {
    fn name(&self) -> &'static str {
        "SANDBOX"
    }
    fn issue(&self, _invoice: &FeeInvoice) -> Result<String, IntegratorError> {
        Ok(uuid::Uuid::new_v4().to_string())
    }
}

pub fn configured_integrator() -> Result<Box<dyn EInvoiceIntegrator>, IntegratorError> {
    let name = std::env::var("SITEPULSE_EINVOICE_INTEGRATOR").unwrap_or_else(|_| "SANDBOX".into());
    match name.trim().to_ascii_uppercase().as_str() {
        "SANDBOX" if !crate::config::is_production() => Ok(Box::new(SandboxIntegrator)),
        "SANDBOX" => Err(IntegratorError(
            "No e-invoice integrator is configured for production".into(),
        )),
        other => Err(IntegratorError(format!(
            "e-invoice integrator '{}' is not integrated in this build",
            other
        ))),
    }
}

fn month_bounds(today: NaiveDate) -> (NaiveDate, NaiveDate) {
    let start = NaiveDate::from_ymd_opt(today.year(), today.month(), 1).unwrap_or(today);
    (start, today)
}

fn site_row(inner: &AppStateInner, link: &ManagementCompanySite) -> PortfolioSiteRow {
    let site_id = link.site_id.as_str();
    let today = site_today(inner, site_id);
    let (start, end) = month_bounds(today);
    let dues: Vec<&DuesLiability> = site_dues(inner, site_id)
        .filter(|d| d.status != DebtStatus::Cancelled)
        .collect();
    let month: Vec<&&DuesLiability> = dues
        .iter()
        .filter(|d| d.due_date >= start && d.due_date <= end)
        .collect();
    let due_sum: Decimal = month.iter().map(|d| d.principal_amount).sum();
    let paid_sum: Decimal = month.iter().map(|d| d.paid_principal).sum();
    let overdue_units = dues
        .iter()
        .filter(|d| is_open(d) && d.fee_due_date() < today)
        .map(|d| d.unit_id.as_str())
        .collect::<std::collections::BTreeSet<_>>()
        .len();
    PortfolioSiteRow {
        site_id: site_id.to_string(),
        site_name: site_name(inner, site_id),
        units: site_units(inner, site_id).count(),
        open_receivables: dues
            .iter()
            .filter(|d| is_open(d))
            .map(|d| dues_ledger::outstanding(d))
            .sum(),
        overdue_items: dues
            .iter()
            .filter(|d| is_open(d) && d.fee_due_date() < today)
            .count(),
        overdue_units,
        collection_rate_this_month: crate::domain::collection_metrics::collection_rate(
            due_sum, paid_sum,
        ),
        open_cases: inner
            .finance
            .cases
            .iter()
            .filter(|c| crate::auth::same_id(&c.site_id, site_id) && c.closed_at.is_none())
            .count(),
        pending_expense_approvals: inner
            .finance
            .expenses
            .iter()
            .filter(|e| crate::auth::same_id(&e.site_id, site_id) && e.status == EXPENSE_PENDING)
            .count(),
        monthly_fee: link.monthly_fee,
        vat_rate: link.vat_rate,
    }
}

/// The in-memory form of the active site-manager query: login accounts only
/// (not `person-<id>` shadow rows), of no site or an active one.
fn memory_site_managers(inner: &AppStateInner) -> Vec<CompanyMemberCandidate> {
    let mut users: Vec<&User> = inner
        .users
        .iter()
        .filter(|u| u.role == Role::SiteManager && !u.id.starts_with("person-"))
        .filter(|u| {
            u.site_id.is_empty()
                || inner.sites.iter().any(|s| {
                    s.status == SiteStatus::Active && crate::auth::same_id(&s.id, &u.site_id)
                })
        })
        .collect();
    users.sort_by(|a, b| (&a.full_name, &a.id).cmp(&(&b.full_name, &b.id)));
    let cap = usize::try_from(MAX_COMPANY_OPTION_USERS).unwrap_or(usize::MAX);
    users
        .into_iter()
        .take(cap)
        .map(|u| CompanyMemberCandidate {
            id: u.id.clone(),
            full_name: u.full_name.clone(),
            email: u.email.clone(),
        })
        .collect()
}

fn check_fee(monthly_fee: Decimal, vat_rate: Decimal) -> FinanceResult<()> {
    if monthly_fee < Decimal::ZERO || monthly_fee.scale() > 2 {
        return Err(invalid(
            "monthly_fee must be zero or positive with at most 2 decimals",
        ));
    }
    if vat_rate < Decimal::ZERO || vat_rate > Decimal::ONE_HUNDRED {
        return Err(invalid("vat_rate is a percentage"));
    }
    Ok(())
}

pub struct PortfolioService {
    store: FinanceStore,
}

impl PortfolioService {
    pub fn new(state: &AppState) -> Self {
        Self {
            store: FinanceStore::new(state),
        }
    }

    pub async fn create_company(
        &self,
        req: CreateCompanyRequest,
    ) -> FinanceResult<ManagementCompany> {
        let company = self.validated(0, req).await?;
        Ok(self.store.insert(company, col::companies).await?)
    }

    /// Checks the form fields; `id` is the company being edited, 0 for a new one.
    async fn validated(
        &self,
        id: i64,
        req: CreateCompanyRequest,
    ) -> FinanceResult<ManagementCompany> {
        let tax = TaxId::parse(&req.tax_id).map_err(|e| invalid(e.to_string()))?;
        let exists = self
            .store
            .read(|inner| {
                inner
                    .finance
                    .companies
                    .iter()
                    .any(|c| c.id != id && c.tax_id == tax.as_str())
            })
            .await;
        if exists {
            return Err(conflict(format!(
                "A company with tax id {} exists",
                tax.as_str()
            )));
        }
        Ok(ManagementCompany {
            id,
            name: non_empty(&req.name, 2, "name")?,
            tax_id: tax.as_str().to_string(),
            tax_office: non_empty(&req.tax_office, 2, "tax_office")?,
            address: opt_text(&req.address),
            created_at: Utc::now(),
        })
    }

    pub async fn update_company(
        &self,
        id: i64,
        req: CreateCompanyRequest,
    ) -> FinanceResult<ManagementCompany> {
        let current = self.company(id).await?;
        let mut company = self.validated(id, req).await?;
        company.created_at = current.created_at;
        Ok(self.store.update(company, col::companies).await?)
    }

    /// Removes a company with its site bindings and members. Companies with
    /// issued fee invoices are kept: the invoices are legal documents.
    pub async fn delete_company(&self, id: i64) -> FinanceResult<()> {
        self.company(id).await?;
        let invoiced = self
            .store
            .read(|inner| {
                inner
                    .finance
                    .fee_invoices
                    .iter()
                    .any(|i| i.company_id == id)
            })
            .await;
        if invoiced {
            return Err(conflict("A company with fee invoices cannot be deleted"));
        }
        Ok(self.store.delete_company(id).await?)
    }

    async fn link(&self, company_id: i64, site_id: &str) -> FinanceResult<ManagementCompanySite> {
        self.store
            .read(|inner| {
                inner
                    .finance
                    .company_sites
                    .iter()
                    .find(|l| {
                        l.company_id == company_id && crate::auth::same_id(&l.site_id, site_id)
                    })
                    .cloned()
            })
            .await
            .ok_or_else(|| not_found(format!("Site {} is not bound to this company", site_id)))
    }

    pub async fn update_site(
        &self,
        company_id: i64,
        site_id: &str,
        req: UpdateCompanySiteRequest,
    ) -> FinanceResult<ManagementCompanySite> {
        let mut link = self.link(company_id, site_id).await?;
        link.vat_rate = req.vat_rate.unwrap_or(link.vat_rate);
        link.monthly_fee = req.monthly_fee;
        check_fee(link.monthly_fee, link.vat_rate)?;
        Ok(self.store.update(link, col::company_sites).await?)
    }

    pub async fn detach_site(&self, company_id: i64, site_id: &str) -> FinanceResult<()> {
        let link = self.link(company_id, site_id).await?;
        Ok(self.store.delete(&[link.id], col::company_sites).await?)
    }

    pub async fn companies(&self) -> Vec<ManagementCompany> {
        self.store
            .read(|inner| inner.finance.companies.clone())
            .await
    }

    /// What the company forms offer. `users` holds active site managers only,
    /// ordered by name and capped at [`MAX_COMPANY_OPTION_USERS`].
    pub async fn options(&self) -> FinanceResult<CompanyOptions> {
        let stored = self
            .store
            .active_site_managers(MAX_COMPANY_OPTION_USERS)
            .await?;
        Ok(self
            .store
            .read(|inner| CompanyOptions {
                users: stored.unwrap_or_else(|| memory_site_managers(inner)),
                bound_site_ids: inner
                    .finance
                    .company_sites
                    .iter()
                    .map(|l| l.site_id.clone())
                    .collect(),
            })
            .await)
    }

    async fn company(&self, id: i64) -> FinanceResult<ManagementCompany> {
        self.store
            .read(|inner| inner.finance.companies.iter().find(|c| c.id == id).cloned())
            .await
            .ok_or_else(|| not_found(format!("Company {} not found", id)))
    }

    pub async fn attach_site(
        &self,
        company_id: i64,
        req: AttachSiteRequest,
    ) -> FinanceResult<ManagementCompanySite> {
        self.company(company_id).await?;
        let vat = req
            .vat_rate
            .unwrap_or_else(|| Decimal::from(DEFAULT_VAT_PERCENT));
        check_fee(req.monthly_fee, vat)?;
        let (site, taken) = self
            .store
            .read(|inner| {
                let site = inner
                    .sites
                    .iter()
                    .find(|s| crate::auth::same_id(&s.id, &req.site_id))
                    .map(|s| s.id.clone());
                let taken = inner
                    .finance
                    .company_sites
                    .iter()
                    .any(|l| crate::auth::same_id(&l.site_id, &req.site_id));
                (site, taken)
            })
            .await;
        let site = site.ok_or_else(|| not_found(format!("Site {} not found", req.site_id)))?;
        if taken {
            return Err(conflict("The site is already managed by a company"));
        }
        let link = ManagementCompanySite {
            id: 0,
            company_id,
            site_id: site,
            monthly_fee: req.monthly_fee,
            vat_rate: vat,
            active: true,
        };
        Ok(self.store.insert(link, col::company_sites).await?)
    }

    pub async fn add_member(
        &self,
        company_id: i64,
        req: AddMemberRequest,
    ) -> FinanceResult<ManagementCompanyMember> {
        self.company(company_id).await?;
        let user = non_empty(&req.user_ref, 1, "user_ref")?;
        let exists =
            self.store
                .read(|inner| {
                    inner.finance.company_members.iter().any(|m| {
                        m.company_id == company_id && crate::auth::same_id(&m.user_ref, &user)
                    })
                })
                .await;
        if exists {
            return Err(conflict("The user is already a member"));
        }
        let member = ManagementCompanyMember {
            id: 0,
            company_id,
            user_ref: user,
        };
        Ok(self.store.insert(member, col::company_members).await?)
    }

    /// Every member of the company, including accounts that have since been
    /// deactivated, so that their access can still be seen and removed.
    pub async fn members(&self, company_id: i64) -> FinanceResult<Vec<CompanyMember>> {
        self.company(company_id).await?;
        if let Some(members) = self.store.company_members(company_id).await? {
            return Ok(members);
        }
        Ok(self
            .store
            .read(|inner| {
                inner
                    .finance
                    .company_members
                    .iter()
                    .filter(|m| m.company_id == company_id)
                    .map(|m| {
                        let user = inner
                            .users
                            .iter()
                            .find(|u| crate::auth::same_id(&u.id, &m.user_ref));
                        CompanyMember {
                            membership_id: m.id,
                            user_ref: m.user_ref.clone(),
                            full_name: user.map(|u| u.full_name.clone()).unwrap_or_default(),
                            email: user.map(|u| u.email.clone()).unwrap_or_default(),
                        }
                    })
                    .collect()
            })
            .await)
    }

    /// Removes one membership of this company by its own id.
    pub async fn remove_member(&self, company_id: i64, membership_id: i64) -> FinanceResult<()> {
        let found = self
            .store
            .read(|inner| {
                inner
                    .finance
                    .company_members
                    .iter()
                    .any(|m| m.id == membership_id && m.company_id == company_id)
            })
            .await;
        if !found {
            return Err(not_found("The user is not a member of this company"));
        }
        Ok(self
            .store
            .delete(&[membership_id], col::company_members)
            .await?)
    }

    /// SaaS admins see every company; anyone else must be a member.
    pub async fn summary(
        &self,
        caller: &Caller,
        company_id: i64,
    ) -> FinanceResult<PortfolioSummary> {
        let company = self.company(company_id).await?;
        self.store
            .read(|inner| {
                let member = inner.finance.company_members.iter().any(|m| {
                    m.company_id == company_id && crate::auth::same_id(&m.user_ref, &caller.user_id)
                });
                if caller.role != Role::SaasAdmin && !member {
                    return Err(FinanceError::Forbidden(
                        "You are not a member of this company".into(),
                    ));
                }
                let sites: Vec<PortfolioSiteRow> = inner
                    .finance
                    .company_sites
                    .iter()
                    .filter(|l| l.company_id == company_id && l.active)
                    .map(|l| site_row(inner, l))
                    .collect();
                Ok(PortfolioSummary {
                    total_receivables: sites.iter().map(|s| s.open_receivables).sum(),
                    total_monthly_fees: sites.iter().map(|s| s.monthly_fee).sum(),
                    company,
                    sites,
                })
            })
            .await
    }

    /// Issues one fee invoice per active site for `YYYY-MM`, once.
    pub async fn issue_invoices(
        &self,
        company_id: i64,
        req: IssueFeeInvoicesRequest,
    ) -> FinanceResult<Vec<FeeInvoice>> {
        let period = req.period.trim().to_string();
        let valid = period.len() == 7
            && NaiveDate::parse_from_str(&format!("{}-01", period), "%Y-%m-%d").is_ok();
        if !valid {
            return Err(invalid("period must be YYYY-MM"));
        }
        self.company(company_id).await?;
        let integrator = configured_integrator().map_err(|e| FinanceError::Unavailable(e.0))?;
        let todo: Vec<(ManagementCompanySite, Option<String>)> = self
            .store
            .read(|inner| {
                inner
                    .finance
                    .company_sites
                    .iter()
                    .filter(|l| {
                        l.company_id == company_id && l.active && l.monthly_fee > Decimal::ZERO
                    })
                    .filter(|l| {
                        !inner.finance.fee_invoices.iter().any(|f| {
                            f.company_id == company_id
                                && f.site_id == l.site_id
                                && f.period == period
                                && f.status == "ISSUED"
                        })
                    })
                    .map(|l| {
                        let tax = inner
                            .sites
                            .iter()
                            .find(|s| crate::auth::same_id(&s.id, &l.site_id))
                            .and_then(|s| s.tax_id.clone());
                        (l.clone(), tax)
                    })
                    .collect()
            })
            .await;
        let mut out = Vec::new();
        for (link, buyer_tax) in todo {
            let vat = (link.monthly_fee * link.vat_rate / Decimal::ONE_HUNDRED)
                .round_dp_with_strategy(2, RoundingStrategy::MidpointNearestEven);
            let e_fatura = buyer_tax
                .as_deref()
                .and_then(|t| TaxId::parse(t).ok())
                .is_some_and(|t| t.is_legal_entity());
            let mut invoice = FeeInvoice {
                id: 0,
                company_id,
                site_id: link.site_id.clone(),
                period: period.clone(),
                net_amount: link.monthly_fee,
                vat_amount: vat,
                total_amount: link.monthly_fee + vat,
                document_type: if e_fatura { "E_FATURA" } else { "E_ARSIV" }.to_string(),
                status: if req.preview { "PREVIEW" } else { "ISSUED" }.into(),
                integrator: integrator.name().to_string(),
                integrator_uuid: String::new(),
                issued_at: Utc::now(),
            };
            if req.preview {
                out.push(invoice);
                continue;
            }
            invoice.integrator_uuid = integrator
                .issue(&invoice)
                .map_err(|e| FinanceError::Unavailable(e.0))?;
            out.push(self.store.insert(invoice, col::fee_invoices).await?);
        }
        Ok(out)
    }

    pub async fn invoices(&self, company_id: i64) -> Vec<FeeInvoice> {
        self.store
            .read(|inner| {
                inner
                    .finance
                    .fee_invoices
                    .iter()
                    .filter(|f| f.company_id == company_id)
                    .cloned()
                    .collect()
            })
            .await
    }
}
