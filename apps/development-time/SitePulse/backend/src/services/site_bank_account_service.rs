use chrono::Utc;

use crate::models::{
    BankAccountConfigResponse, BankStatementFormat, ConfigureBankAccountRequest, SiteBankAccount,
    SupportedBank, SupportedBankEntry,
};
use crate::state::AppState;

/// Errors produced while configuring a site bank account.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum BankAccountError {
    #[error("{0}")]
    Invalid(String),
    /// Invalid input with a stable code clients can branch on.
    #[error("{1}")]
    Refused(&'static str, String),
    #[error("{0}")]
    Unavailable(String),
}

/// Whether the site held the account at the end of `day` in its `timezone`.
/// `created_at` is when the account was entered in SitePulse.
pub(crate) fn held_on(account: &SiteBankAccount, day: chrono::NaiveDate, timezone: &str) -> bool {
    let local = |at| crate::scheduler::site_local_date(timezone, at);
    local(account.created_at) <= day && (account.is_active || local(account.updated_at) > day)
}

/// Service responsible for reading and updating the active bank account for a site.
/// Invariant: at most one active `SiteBankAccount` exists per site and `account_type`
/// (operational and capital reserve).
pub struct SiteBankAccountService {
    state: AppState,
}

impl SiteBankAccountService {
    pub fn new(state: AppState) -> Self {
        Self { state }
    }

    /// Returns the currently active bank account for the given site, or `None` if not yet
    /// configured.
    pub async fn get_active_account(
        &self,
        site_id: &str,
    ) -> Result<Option<BankAccountConfigResponse>, BankAccountError> {
        if let Some(ref pool) = self.state.pool {
            return crate::db::get_active_site_bank_account(pool, site_id)
                .await
                .map(|account| account.map(|account| Self::to_response(&account)))
                .map_err(|error| BankAccountError::Unavailable(error.to_string()));
        }

        let inner = self.state.inner.read().await;
        Ok(inner
            .site_bank_accounts
            .iter()
            .find(|a| a.site_id == site_id && a.is_active)
            .map(Self::to_response))
    }

    /// Every active account of the site.
    pub async fn active_accounts(
        &self,
        site_id: &str,
    ) -> Result<Vec<SiteBankAccount>, BankAccountError> {
        let mut accounts = self.all_accounts(site_id).await?;
        accounts.retain(|a| a.is_active);
        Ok(accounts)
    }

    /// The accounts the site held at the end of `day` in its `timezone` (YC3).
    /// A replaced account still answers for the days before its replacement.
    pub async fn accounts_held_on(
        &self,
        site_id: &str,
        day: chrono::NaiveDate,
        timezone: &str,
    ) -> Result<Vec<SiteBankAccount>, BankAccountError> {
        let mut accounts = self.all_accounts(site_id).await?;
        accounts.retain(|a| held_on(a, day, timezone));
        Ok(accounts)
    }

    /// Every account of the site, replaced ones included, from PostgreSQL when
    /// there is one: the in-memory list is not loaded for a database-backed state.
    pub(crate) async fn all_accounts(
        &self,
        site_id: &str,
    ) -> Result<Vec<SiteBankAccount>, BankAccountError> {
        if let Some(ref pool) = self.state.pool {
            return crate::db::list_site_bank_accounts(pool, site_id)
                .await
                .map_err(|error| BankAccountError::Unavailable(error.to_string()));
        }
        let inner = self.state.inner.read().await;
        Ok(inner
            .site_bank_accounts
            .iter()
            .filter(|a| crate::auth::same_id(&a.site_id, site_id))
            .cloned()
            .collect())
    }

    /// Configures (or replaces) the active bank account for the site.
    ///
    /// Rules:
    /// 1. Validate that the provided `bank_code` maps to a known `SupportedBank`.
    /// 2. Validate that the IBAN starts with "TR" and is 26 characters long.
    /// 3. Deactivate any existing active account for this site.
    /// 4. Create a new active `SiteBankAccount` with the format automatically derived from the bank.
    pub async fn configure_account(
        &self,
        site_id: &str,
        req: ConfigureBankAccountRequest,
    ) -> Result<BankAccountConfigResponse, BankAccountError> {
        // --- Validate bank code ---
        let bank = SupportedBank::from_code(&req.bank_code).ok_or_else(|| {
            BankAccountError::Invalid(format!(
                "Unknown bank code '{}'. See /api/v1/site-admin/banks for supported banks.",
                req.bank_code
            ))
        })?;

        // --- Validate IBAN ---
        // Structure and MOD-97 check digits, via the shared value object.
        let iban = crate::domain::TrIban::parse(&req.iban).map_err(|e| match e {
            crate::domain::IbanError::Checksum => {
                BankAccountError::Refused("IBAN_CHECK_DIGITS", e.to_string())
            }
            _ => BankAccountError::Invalid(e.to_string()),
        })?;
        if iban.bank_code() != bank.eft_code() {
            return Err(BankAccountError::Refused(
                "IBAN_BANK_MISMATCH",
                format!(
                    "Invalid IBAN. IBAN bank code {} does not belong to {} (expected {}).",
                    iban.bank_code(),
                    bank.display_name(),
                    bank.eft_code()
                ),
            ));
        }
        let iban_clean = iban.into_string();
        if req.account_holder.trim().is_empty() {
            return Err(BankAccountError::Invalid(
                "Account holder name is required.".to_string(),
            ));
        }

        let format: BankStatementFormat = bank.statement_format();
        let format_str = match format {
            BankStatementFormat::Excel => "EXCEL",
            BankStatementFormat::Csv => "CSV",
            BankStatementFormat::Mt940 => "MT940",
            BankStatementFormat::Auto => "AUTO",
        };

        let now = Utc::now();
        let new_id = if let Some(ref pool) = self.state.pool {
            let site_id_num =
                crate::db::require_id("entity", site_id).map_err(BankAccountError::Invalid)?;
            let config_by_num = req
                .configured_by
                .as_deref()
                .and_then(crate::domain::parse_id_to_i64);
            let db_id = crate::db::bank_account_repository::replace_active_site_bank_account(
                pool,
                site_id_num,
                bank.as_code(),
                bank.display_name(),
                &iban_clean,
                req.account_holder.trim(),
                format_str,
                config_by_num,
                now,
            )
            .await
            .map_err(|e| BankAccountError::Unavailable(e.to_string()))?;
            db_id.to_string()
        } else {
            let inner = self.state.inner.read().await;
            let max_id = inner
                .site_bank_accounts
                .iter()
                .filter_map(|b| crate::db::parse_id_to_i64(&b.id))
                .max()
                .unwrap_or(0);
            (max_id + 1).to_string()
        };

        let new_account = SiteBankAccount {
            id: new_id,
            site_id: site_id.to_string(),
            bank_code: bank.as_code().to_string(),
            bank_name: bank.display_name().to_string(),
            iban: iban_clean,
            account_holder: req.account_holder.trim().to_string(),
            statement_format: format,
            is_active: true,
            configured_by: req.configured_by,
            created_at: now,
            updated_at: now,
        };

        let response = Self::to_response(&new_account);

        if self.state.pool.is_none() {
            let mut inner = self.state.inner.write().await;
            // Deactivate any existing active account for this site.
            for existing in inner.site_bank_accounts.iter_mut() {
                if existing.site_id == site_id && existing.is_active {
                    existing.is_active = false;
                    existing.updated_at = now;
                }
            }
            inner.site_bank_accounts.push(new_account.clone());
        }

        Ok(response)
    }

    /// Returns the catalogue of all supported banks with their auto-set formats.
    /// Used to populate the bank selector dropdown in the UI.
    pub fn list_supported_banks() -> Vec<SupportedBankEntry> {
        const ALL_BANKS: &[SupportedBank] = &[
            SupportedBank::KuveytTurk,
            SupportedBank::IsBankasi,
            SupportedBank::ZiraatBankasi,
            SupportedBank::GarantiBbva,
            SupportedBank::AkBank,
            SupportedBank::YapiKredi,
            SupportedBank::Halkbank,
            SupportedBank::Vakifbank,
            SupportedBank::DenizBank,
            SupportedBank::QnbFinansbank,
        ];

        ALL_BANKS
            .iter()
            .map(|b| SupportedBankEntry {
                code: b.as_code().to_string(),
                display_name: b.display_name().to_string(),
                statement_format: b.statement_format(),
            })
            .collect()
    }

    // --- Private helpers ---

    fn to_response(a: &SiteBankAccount) -> BankAccountConfigResponse {
        BankAccountConfigResponse {
            id: a.id.clone(),
            site_id: a.site_id.clone(),
            bank_code: a.bank_code.clone(),
            bank_name: a.bank_name.clone(),
            iban: a.iban.clone(),
            account_holder: a.account_holder.clone(),
            statement_format: a.statement_format,
            is_active: a.is_active,
            configured_by: a.configured_by.clone(),
            updated_at: a.updated_at,
        }
    }
}
