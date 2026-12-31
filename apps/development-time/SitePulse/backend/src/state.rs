use chrono::{DateTime, NaiveDate, Utc};
use rust_decimal::Decimal;
use std::collections::HashMap;
use std::sync::Arc;
use tokio::sync::RwLock;

use crate::models::{
    AllocationBasis, AuthProvider, BankStatementFormat, CapitalProjectCategory,
    CapitalProjectStatus, DebtStatus, DebtorType, DisbursementMethod, DuesLiability, ExpenseType,
    HomeownerPaymentRecord, IndependentUnit, PendingRegistrationResponse, PlanType,
    ReconciliationMatch, RegistrationStatus, Role, Site, SiteBankAccount, SiteStatus,
    UnitInviteLinkResponse, UnitMemberDto, User,
};
use crate::services::VirtualIbanService;

/// Gmail SMTP credentials; Debug never exposes the app password.
#[derive(Clone)]
pub struct GmailCredentials {
    pub address: String,
    pub app_password: String,
}

impl std::fmt::Debug for GmailCredentials {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("GmailCredentials { .. }")
    }
}

/// Runtime configuration injected into [`AppState`], defaulting to environment
/// variables via [`AppSettings::from_env`] and overridable in tests without
/// mutating process-wide environment variables.
#[derive(Debug, Clone)]
pub struct AppSettings {
    pub production: bool,
    pub dev_routes_enabled: bool,
    pub public_api_docs_enabled: bool,
    pub bank_webhook_secret: Option<String>,
    pub allow_mock_google_tokens: bool,
    pub google_client_id: Option<String>,
    pub notification_sender: String,
    pub notification_webhook_url: Option<String>,
    pub notification_webhook_token: Option<String>,
    pub gmail_credentials: Option<GmailCredentials>,
    pub cors_origins: Vec<String>,
    /// Public address of the Flutter app, without a trailing slash. Links sent to
    /// people (activation, login) are built from it in one place.
    pub public_app_url: String,
}

impl AppSettings {
    pub fn is_production(&self) -> bool {
        self.production
    }

    /// The app's hash route, e.g. `https://app.example/#/login`.
    pub fn app_link(&self, path: &str) -> String {
        format!("{}/#/{}", self.public_app_url, path.trim_start_matches('/'))
    }

    /// A single-use app link, e.g. `https://app.example/#/activate?token=...`.
    pub fn app_link_with_token(&self, path: &str, token: &str) -> String {
        format!("{}?token={}", self.app_link(path), token)
    }

    pub fn from_env() -> Self {
        let production = crate::config::is_production();
        let dev_routes_setting = std::env::var("SITEPULSE_ENABLE_DEV_ROUTES").ok();
        let dev_routes_enabled =
            development_routes_enabled(production, dev_routes_setting.as_deref());
        let public_api_docs_enabled =
            !production || std::env::var("SITEPULSE_ENABLE_API_DOCS").is_ok_and(|v| v == "true");
        let bank_webhook_secret = std::env::var("SITEPULSE_BANK_WEBHOOK_SECRET")
            .ok()
            .filter(|s| !s.is_empty());
        let allow_mock_google_tokens = !production
            && std::env::var("SITEPULSE_ALLOW_MOCK_GOOGLE_TOKENS")
                .map(|v| v == "true")
                .unwrap_or(false);
        let google_client_id = std::env::var("GOOGLE_CLIENT_ID")
            .ok()
            .filter(|s| !s.is_empty());
        let notification_sender =
            std::env::var("SITEPULSE_NOTIFICATION_SENDER").unwrap_or_else(|_| "LOG".into());
        let notification_webhook_url = std::env::var("SITEPULSE_NOTIFICATION_WEBHOOK_URL")
            .ok()
            .filter(|s| !s.is_empty());
        let notification_webhook_token = std::env::var("SITEPULSE_NOTIFICATION_WEBHOOK_TOKEN")
            .ok()
            .filter(|s| !s.is_empty());
        let gmail_credentials = std::env::var("SITEPULSE_GMAIL_ADDRESS")
            .ok()
            .zip(std::env::var("SITEPULSE_GMAIL_APP_PASSWORD").ok())
            .map(|(address, app_password)| GmailCredentials {
                address,
                app_password,
            });
        // The base URL is also used for API callbacks; split-origin deployments
        // must set PUBLIC_APP_URL to the web origin explicitly.
        let public_app_url = resolve_public_app_url(
            std::env::var("SITEPULSE_PUBLIC_APP_URL").ok().as_deref(),
            std::env::var("SITEPULSE_PUBLIC_BASE_URL").ok().as_deref(),
        );
        let cors_origins = std::env::var("SITEPULSE_CORS_ORIGINS")
            .unwrap_or_default()
            .split(',')
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .collect();
        Self {
            production,
            dev_routes_enabled,
            public_api_docs_enabled,
            bank_webhook_secret,
            allow_mock_google_tokens,
            google_client_id,
            notification_sender,
            notification_webhook_url,
            notification_webhook_token,
            gmail_credentials,
            cors_origins,
            public_app_url,
        }
    }
}

/// Enables development-only routes only when explicitly requested outside production.
fn development_routes_enabled(production: bool, configured: Option<&str>) -> bool {
    !production && configured == Some("true")
}

impl Default for AppSettings {
    fn default() -> Self {
        Self::from_env()
    }
}

#[derive(Clone)]
pub struct AppState {
    pub security: Arc<tokio::sync::Mutex<crate::security::MemorySecurity>>,
    pub registration_submit_lock: Arc<tokio::sync::Mutex<()>>,
    /// Serializes SaaS site updates with their persisted mirrors.
    pub saas_update_lock: Arc<tokio::sync::Mutex<()>>,
    /// Serializes this process's ledger commits and their in-memory mirrors.
    pub ledger_write_lock: Arc<tokio::sync::Mutex<()>>,
    pub inner: Arc<RwLock<AppStateInner>>,
    pub pool: Option<deadpool_postgres::Pool>,
    pub clock: Arc<dyn crate::domain::clock::Clock>,
    pub settings: AppSettings,
    #[cfg(feature = "e2e")]
    pub e2e_clock: Option<Arc<crate::e2e_clock::E2eClock>>,
}

#[derive(Clone)]
pub struct AppStateInner {
    /// Temporary-password expiry by user id, for the in-memory store (#1590).
    pub temporary_password_expiry: HashMap<String, chrono::DateTime<Utc>>,
    pub sites: Vec<Site>,
    pub users: Vec<User>,
    pub units: Vec<IndependentUnit>,
    pub dues: Vec<DuesLiability>,
    pub pending_registrations: Vec<PendingRegistrationResponse>,
    pub unit_members: HashMap<String, Vec<UnitMemberDto>>,
    pub site_invite_tokens: HashMap<String, crate::models::SiteInviteTokenRecord>,
    pub unit_invite_tokens: HashMap<String, UnitInviteLinkResponse>,
    pub reconciliation_queue: Vec<ReconciliationMatch>,
    pub site_bank_accounts: Vec<SiteBankAccount>,
    /// Advance (avans) balance per unit, split by debtor like `advance_balances`.
    pub advance_balances: HashMap<String, crate::models::UnitAdvance>,
    /// Advance that outlives the role that paid it, keyed by (unit, person, debtor),
    /// mirroring `person_advance_holds`.
    pub person_advance_holds: HashMap<(String, String, String), Decimal>,
    /// Amounts reserved by pending exit-settlement requests, by unit and source debtor.
    pub pending_exit_advance_reservations: HashMap<(String, String), Decimal>,
    /// Idempotency keys: (site id, key) -> receipt id. Mirrors `payment_idempotency_keys`.
    pub payment_idempotency: HashMap<(String, String), i64>,
    pub homeowner_payments: Vec<HomeownerPaymentRecord>,
    pub remembered_sender_ibans: HashMap<String, String>,
    pub sender_iban_metadata: HashMap<String, (Option<String>, Option<String>)>,
    pub unit_primary_contacts: HashMap<String, crate::models::PrimaryResponsibleContact>,
    pub unit_payer_names: HashMap<String, Vec<String>>,
    pub house_types: Vec<crate::models::HouseTypeTariff>,
    pub dues_periods: Vec<crate::models::DuesPeriod>,
    pub fiscal_years: Vec<crate::models::FiscalYearRecord>,
    /// Opening balances of sites that joined mid-year (SPEC-010).
    pub openings: Vec<crate::models::SiteOpening>,
    pub fiscal_year_snapshots: Vec<crate::models::FiscalYearSnapshot>,
    pub fiscal_year_audit_reports: Vec<crate::models::FiscalYearAuditReport>,
    pub fiscal_year_assembly_decisions: Vec<crate::models::FiscalYearAssemblyDecision>,
    pub audit_board_unanimity_sites: std::collections::HashSet<String>,
    pub dues_period_snapshots: Vec<crate::models::DuesPeriodSnapshot>,
    pub dues_period_reviews: Vec<crate::models::DuesPeriodReviewRecord>,
    pub dues_period_review_votes: Vec<crate::models::DuesPeriodReviewVote>,
    pub auditor_review_intervals: std::collections::HashMap<String, u8>,
    pub dues_period_reopen_requests: Vec<crate::models::DuesPeriodReopenRequest>,
    pub blocks: Vec<crate::models::BlockDto>,
    pub kuveyt_turk_client_id: Option<String>,
    pub kuveyt_turk_client_secret: Option<String>,
    pub auto_scheduler_enabled: bool,
    pub unit_occupancies: HashMap<String, Vec<crate::models::OccupancyHistoryItem>>,
    pub payment_receipts: Vec<crate::models::PaymentReceipt>,
    pub payment_entries: Vec<crate::models::PaymentEntry>,
    pub capital_projects: Vec<crate::models::CapitalProject>,
    /// Capital project of each accrued capital due, by due id.
    pub capital_due_links: std::collections::HashMap<String, String>,
    pub capital_installments: Vec<crate::models::CapitalProjectInstallment>,
    pub capital_disbursements: Vec<crate::models::CapitalContractorDisbursement>,
    /// İşletme projesi per site and fiscal year (SPEC-007 R5), with lines and shares.
    pub operating_budgets: Vec<crate::models::OperatingBudget>,
    /// Yeniden değerleme oranı per year, the interim budget cap.
    pub revaluation_rates: HashMap<i32, crate::models::RevaluationRate>,
    /// Sites that never accrue operational dues without a budget in force.
    pub budget_required_sites: Vec<String>,
    /// Dues liability id -> operating budget id (its legal basis).
    pub dues_budget_basis: HashMap<String, String>,
    /// Tenant liabilities mapped to the titled owners who are jointly liable
    /// for each ownership interval under KMK m.22/1.
    pub joint_liability_owners: HashMap<String, Vec<crate::models::JointLiabilityOwner>>,
    /// Supplementary charge id -> the key (`2026-10`) of the month it refers to. A charge posted in
    /// another period than the month it bills (a back-dated start date, STORY-07-13) has an
    /// entry; every other liability bills its own `period`.
    pub dues_source_period: HashMap<String, String>,
    /// Dues liability id -> UTC timestamp when the liability was created/accrued.
    pub dues_created_at: HashMap<String, DateTime<Utc>>,
    /// Accrual day, due day, grace period and catch-up limit per site (STORY-07-10); a site
    /// without an entry uses the defaults.
    pub site_accrual_schedules: HashMap<String, crate::domain::accrual_schedule::AccrualSchedule>,
    /// Simple or standard mode per site (#1001); a site without an entry follows
    /// its accountant.
    pub site_modes: HashMap<String, crate::models::SiteModeState>,
    /// Card payment intents through the licensed provider (SPEC-007 R4).
    pub payment_intents: Vec<crate::models::PaymentIntent>,
    /// SPEC-009 aggregates (KVKK, notifications, autopay, expenses, collections, ...).
    pub finance: crate::finance_book::FinanceBook,
    /// Activation and email-confirmation tokens by SHA-256 digest (no-database mode).
    pub account_activations:
        HashMap<String, crate::services::account_activation_service::MemoryActivation>,
    /// Multi-site role assignments (mirroring `user_site_roles`, RL-1).
    pub user_site_roles: Vec<crate::models::UserSiteRoleRecord>,
    /// Elected manager and auditor terms (mirroring `management_terms`, TM-1).
    /// Used only without PostgreSQL, which is otherwise read on every check.
    pub management_terms: Vec<crate::models::ManagementTermRecord>,
    /// Handovers of management terms (mirroring `management_handovers`, TM-6).
    /// Used only without PostgreSQL.
    pub management_handovers: Vec<crate::models::ManagementHandover>,
    /// Configured term length in years per site (TM-12); absent means one.
    pub management_term_years: HashMap<String, u8>,
    pub assembly_schedule_settings: HashMap<String, crate::models::AssemblyScheduleSettings>,
    /// Current data processing agreements of accountants (RL-4).
    pub accountant_data_agreements: Vec<crate::models::AccountantDataAgreement>,
    /// Time-limited, per-case accountant contact grants (mirroring `accountant_contact_grants`, RL-4).
    pub accountant_contact_grants: Vec<crate::models::AccountantContactGrant>,
}

impl Default for AppStateInner {
    fn default() -> Self {
        Self::new()
    }
}

impl AppStateInner {
    pub fn new() -> Self {
        let mut inner = Self::blank();
        inner.seed_system_lookups();
        if crate::config::should_seed_test_fixtures() {
            inner.seed_test_fixtures();
        }
        inner
    }

    /// An empty state with no seeded lookups (no password hashing, no fixtures).
    pub fn blank() -> Self {
        AppStateInner {
            temporary_password_expiry: HashMap::new(),
            sites: Vec::new(),
            users: Vec::new(),
            units: Vec::new(),
            dues: Vec::new(),
            pending_registrations: Vec::new(),
            unit_members: HashMap::new(),
            site_invite_tokens: HashMap::new(),
            unit_invite_tokens: HashMap::new(),
            reconciliation_queue: Vec::new(),
            site_bank_accounts: Vec::new(),
            advance_balances: HashMap::new(),
            person_advance_holds: HashMap::new(),
            pending_exit_advance_reservations: HashMap::new(),
            payment_idempotency: HashMap::new(),
            homeowner_payments: Vec::new(),
            remembered_sender_ibans: HashMap::new(),
            sender_iban_metadata: HashMap::new(),
            unit_primary_contacts: HashMap::new(),
            unit_payer_names: HashMap::new(),
            house_types: Vec::new(),
            dues_periods: Vec::new(),
            fiscal_years: Vec::new(),
            openings: Vec::new(),
            fiscal_year_snapshots: Vec::new(),
            fiscal_year_audit_reports: Vec::new(),
            fiscal_year_assembly_decisions: Vec::new(),
            audit_board_unanimity_sites: std::collections::HashSet::new(),
            dues_period_snapshots: Vec::new(),
            dues_period_reviews: Vec::new(),
            dues_period_review_votes: Vec::new(),
            auditor_review_intervals: std::collections::HashMap::new(),
            dues_period_reopen_requests: Vec::new(),
            blocks: Vec::new(),
            kuveyt_turk_client_id: std::env::var("KT_CLIENT_ID").ok(),
            kuveyt_turk_client_secret: std::env::var("KT_CLIENT_SECRET").ok(),
            auto_scheduler_enabled: crate::config::auto_scheduler_enabled(),
            unit_occupancies: HashMap::new(),
            payment_receipts: Vec::new(),
            payment_entries: Vec::new(),
            capital_projects: Vec::new(),
            capital_due_links: Default::default(),
            capital_installments: Vec::new(),
            capital_disbursements: Vec::new(),
            operating_budgets: Vec::new(),
            revaluation_rates: HashMap::new(),
            budget_required_sites: Vec::new(),
            dues_budget_basis: HashMap::new(),
            joint_liability_owners: HashMap::new(),
            dues_source_period: HashMap::new(),
            dues_created_at: HashMap::new(),
            site_accrual_schedules: HashMap::new(),
            site_modes: HashMap::new(),
            management_terms: Vec::new(),
            management_handovers: Vec::new(),
            management_term_years: HashMap::new(),
            assembly_schedule_settings: HashMap::new(),
            payment_intents: Vec::new(),
            account_activations: HashMap::new(),
            user_site_roles: Vec::new(),
            accountant_data_agreements: Vec::new(),
            accountant_contact_grants: Vec::new(),
            finance: crate::finance_book::FinanceBook::default(),
        }
    }

    /// Essential system lookups and root administrator identity required for platform operation.
    /// Production-safe: contains ZERO mock sites, ZERO flats, and ZERO debts.
    pub fn seed_system_lookups(&mut self) {
        // Mirrors the V18 seed (the figure must be verified before production use).
        self.revaluation_rates.entry(2026).or_insert_with(|| crate::models::RevaluationRate {
            year: 2026,
            rate: rust_decimal::Decimal::new(254900, 4),
            source: Some("VUK mükerrer 298: yeniden değerleme oranı (verify against the published communiqué)".to_string()),
        });
        if !self
            .users
            .iter()
            .any(|u| u.id == "usr-saas-root" || u.id == "usr-saas-admin-1")
        {
            self.users.push(User {
                id: "usr-saas-admin-1".to_string(),
                site_id: "site-1".to_string(),
                full_name: "SaaS Platform Admin".to_string(),
                email: "admin@sitepulse.io".to_string(),
                phone: "+90 532 999 0000".to_string(),
                password_hash: seed_password_hash(&crate::auth::bootstrap_admin_password()),
                role: Role::SaasAdmin,
                must_change_password: true,
                auth_provider: AuthProvider::Local,
                google_sub: None,
                avatar_url: None,
                created_at: Utc::now(),
                person_id: Some(1),
            });
        }

        if self.house_types.is_empty() {
            let defaults = vec![
                ("1+1", "1000.00", "1 Oda 1 Salon"),
                ("2+1", "1400.00", "2 Oda 1 Salon"),
                ("3+1", "1800.00", "3 Oda 1 Salon"),
                ("4+1", "2200.00", "4 Oda 1 Salon"),
                ("Dublex", "2500.00", "Çatı Dubleks / Bahçe Katı"),
            ];
            for (name, amount, desc) in defaults {
                self.house_types.push(crate::models::HouseTypeTariff {
                    id: format!("ht-{}", name.to_lowercase().replace('+', "_")),
                    site_id: "site-1".to_string(),
                    type_name: name.to_string(),
                    dues_amount: Decimal::from_str_exact(amount).unwrap(),
                    description: Some(desc.to_string()),
                });
            }
        }

        if self.blocks.is_empty() {
            let default_blocks = ["A Blok", "B Blok"];
            for (idx, bname) in default_blocks.iter().enumerate() {
                self.blocks.push(crate::models::BlockDto {
                    id: (idx + 1).to_string(),
                    site_id: "site-1".to_string(),
                    block_name: bname.to_string(),
                    total_floors: 10,
                });
                self.blocks.push(crate::models::BlockDto {
                    id: format!("1-{}", idx + 1),
                    site_id: "1".to_string(),
                    block_name: bname.to_string(),
                    total_floors: 10,
                });
            }
        }
    }

    /// Isolated development/test fixtures (Begonya Sitesi, test units, test debts).
    /// Used only in test suites or when SITEPULSE_SEED_TEST_DATA=true.
    pub fn seed_test_fixtures(&mut self) {
        // Seed Begonya Sitesi
        if !self.sites.iter().any(|s| s.id == "site-1") {
            self.sites.push(Site {
                id: "site-1".to_string(),
                name: "Begonya Sitesi".to_string(),
                city: "İstanbul".to_string(),
                address: "Ataşehir, Begonya Sok. No:14, İstanbul".to_string(),
                slug: "begonya-sitesi".to_string(),
                status: SiteStatus::Active,
                plan_type: PlanType::Premium,
                license_end_date: NaiveDate::from_ymd_opt(2027, 9, 1).unwrap(),
                timezone: crate::models::default_site_timezone(),
                proration_enabled: false,
                auto_close_enabled: false,
                auto_close_day: 10,
                max_open_periods: 2,
                fiscal_year_start_month: 1,
                fiscal_year_start_effective_on: None,
                tax_id: None,
                tax_office: None,
            });
        }

        if !self.sites.iter().any(|s| s.id == "site-2") {
            self.sites.push(Site {
                id: "site-2".to_string(),
                name: "Kardelen Rezidans".to_string(),
                city: "Ankara".to_string(),
                address: "Çankaya, Kardelen Cad. No:8, Ankara".to_string(),
                slug: "kardelen-rezidans".to_string(),
                status: SiteStatus::Active,
                plan_type: PlanType::Standard,
                license_end_date: NaiveDate::from_ymd_opt(2027, 10, 15).unwrap(),
                timezone: crate::models::default_site_timezone(),
                proration_enabled: false,
                auto_close_enabled: false,
                auto_close_day: 10,
                max_open_periods: 2,
                fiscal_year_start_month: 1,
                fiscal_year_start_effective_on: None,
                tax_id: None,
                tax_office: None,
            });
        }

        // Seed Users
        // 1. Site Manager (Mehmet Demir)
        if !self.users.iter().any(|u| u.id == "usr-site-manager-1") {
            self.users.push(User {
                id: "usr-site-manager-1".to_string(),
                site_id: "site-1".to_string(),
                full_name: "Mehmet Demir".to_string(),
                email: "mehmet.demir@begonya.com".to_string(),
                phone: "+90 532 100 2030".to_string(),
                password_hash: seed_password_hash("mehmet123"),
                role: Role::SiteManager,
                must_change_password: false,
                auth_provider: AuthProvider::Local,
                google_sub: None,
                avatar_url: None,
                created_at: Utc::now(),
                person_id: Some(1),
            });
        }

        // 2. Home Owner (Ahmet Yılmaz)
        if !self.users.iter().any(|u| u.id == "usr-home-owner-1") {
            self.users.push(User {
                id: "usr-home-owner-1".to_string(),
                site_id: "site-1".to_string(),
                full_name: "Ahmet Yılmaz".to_string(),
                email: "ahmet.yilmaz@begonya.com".to_string(),
                phone: "+90 532 111 22 33".to_string(),
                password_hash: seed_password_hash("ahmet123"),
                role: Role::HomeOwner,
                must_change_password: false,
                auth_provider: AuthProvider::Local,
                google_sub: None,
                avatar_url: None,
                created_at: Utc::now(),
                person_id: Some(1),
            });
        }

        // Seed Unit A Blok D:14 (id: d-14)
        if !self.units.iter().any(|u| u.id == "d-14") {
            let seeded_virtual_iban = VirtualIbanService::generate_virtual_iban(
                VirtualIbanService::KUVEYT_TURK_BANK_CODE,
                "site-1",
                "A",
                14,
            )
            .ok();
            self.units.push(IndependentUnit {
                id: "d-14".to_string(),
                site_id: "site-1".to_string(),
                block_id: "A".to_string(),
                unit_number: 14,
                floor: 4,
                land_share: 24,
                owner_user_id: Some("usr-home-owner-1".to_string()),
                tenant_user_id: None,
                virtual_iban: seeded_virtual_iban,
                house_type: Some("3+1".to_string()),
                monthly_tariff_override: None,
                created_on: None,
            });
        }

        // Seed initial matching criteria for unit d-14 (Ahmet Yılmaz)
        self.unit_payer_names.insert(
            "d-14".to_string(),
            vec!["Ahmet Yılmaz".to_string(), "Zeynep Kaya".to_string()],
        );
        self.remembered_sender_ibans
            .insert("TR120006200000000000000001".to_string(), "d-14".to_string());
        self.sender_iban_metadata.insert(
            "TR120006200000000000000001".to_string(),
            (
                Some("Garanti BBVA - Maaş Hesabı".to_string()),
                Some("Garanti BBVA".to_string()),
            ),
        );

        let initial_history = vec![
            crate::models::OccupancyHistoryItem {
                id: 1,
                unit_id: 14,
                person_id: 1,
                person_name: "Ahmet Yılmaz".to_string(),
                person_phone: Some("+90 532 111 22 33".to_string()),
                person_email: Some("ahmet.yilmaz@begonya.com".to_string()),
                role: DebtorType::Owner,
                start_date: "2025-01-01".to_string(),
                end_date: Some("2026-01-01".to_string()),
                is_active: false,
                exit_balance: Decimal::ZERO,
                notes: Some("Ev sahibi taşındı, kiraya verildi".to_string()),
                created_at: Utc::now(),
            },
            crate::models::OccupancyHistoryItem {
                id: 2,
                unit_id: 14,
                person_id: 2,
                person_name: "Zeynep Kaya".to_string(),
                person_phone: Some("+90 542 333 44 55".to_string()),
                person_email: Some("zeynep@example.com".to_string()),
                role: DebtorType::Tenant,
                start_date: "2026-01-01".to_string(),
                end_date: None,
                is_active: true,
                exit_balance: Decimal::ZERO,
                notes: Some("Aktif kiracı (Zeynep Kaya)".to_string()),
                created_at: Utc::now(),
            },
        ];
        self.unit_occupancies
            .insert("d-14".to_string(), initial_history.clone());
        self.unit_occupancies
            .insert("14".to_string(), initial_history);

        // Seed September 2026 Dues only when actively executing cargo test suites
        let is_running_test = cfg!(test) || crate::config::is_running_fixture_test_binary();

        if is_running_test && !self.dues.iter().any(|d| d.id == "b-101") {
            self.dues.push(DuesLiability {
                id: "b-101".to_string(),
                unit_id: "d-14".to_string(),
                period: "Eylül 2026".to_string(),
                principal_amount: Decimal::from_str_exact("1400.00").unwrap(),
                delay_penalty: Decimal::ZERO,
                total_amount: Decimal::from_str_exact("1400.00").unwrap(),
                due_date: NaiveDate::from_ymd_opt(2026, 9, 15).unwrap(),
                status: DebtStatus::Pending,
                paid_principal: Decimal::ZERO,
                paid_penalty: Decimal::ZERO,
                debtor_type: DebtorType::Tenant,
                expense_type: ExpenseType::OperationalDues,
                penalty_accrued_through: None,
                grace_days: 0,
                effective_due_date: None,
                liable_person_id: None,
            });
        }

        // Seed pending registration
        if !self
            .pending_registrations
            .iter()
            .any(|r| r.request_id == "req-seed-01")
        {
            self.pending_registrations
                .push(PendingRegistrationResponse {
                    request_id: "req-seed-01".to_string(),
                    site_id: "site-1".to_string(),
                    block: "A Blok".to_string(),
                    unit_no: 14,
                    floor: 4,
                    full_name: "Kerem Yılmaz".to_string(),
                    email: "kerem.yilmaz@gmail.com".to_string(),
                    phone: "+90 533 111 22 33".to_string(),
                    is_resident: true,
                    status: RegistrationStatus::Pending,
                    submitted_at: Utc::now(),
                });
        }

        // Seed household member
        self.unit_members.insert(
            "d-14".to_string(),
            vec![UnitMemberDto {
                resident_id: "usr-ahmet-14".to_string(),
                full_name: "Ahmet Yılmaz".to_string(),
                relationship: "Kat Maliki (Ev Sahibi)".to_string(),
                phone: "+90 532 111 22 33".to_string(),
                email: "ahmet.yilmaz@begonya.com".to_string(),
                is_owner: true,
                occupancy_id: Some(1),
                person_id: None,
                resident_user_id: None,
            }],
        );

        // Seed Bank Account for Begonya Sitesi (site-1)
        if !self
            .site_bank_accounts
            .iter()
            .any(|b| b.id == "sba-site-1-kt")
        {
            self.site_bank_accounts.push(SiteBankAccount {
                id: "sba-site-1-kt".to_string(),
                site_id: "site-1".to_string(),
                bank_code: "KUVEYT_TURK".to_string(),
                bank_name: "Kuveyt Türk Katılım Bankası".to_string(),
                iban: "TR620020500009863791600001".to_string(),
                account_holder: "Begonya Sitesi Yönetimi".to_string(),
                statement_format: BankStatementFormat::Excel,
                is_active: true,
                configured_by: Some("usr-site-manager-1".to_string()),
                created_at: Utc::now(),
                updated_at: Utc::now(),
            });
        }
    }

    /// Backward compatibility alias for seed_test_fixtures
    #[allow(dead_code)]
    /// Display name of a block: units loaded from PostgreSQL carry the numeric
    /// block id, fixtures carry a letter; both resolve through `blocks`.
    /// Always ends in "Blok" (e.g. "A Blok").
    pub fn block_label(&self, block_id: &str) -> String {
        let name = self
            .blocks
            .iter()
            .find(|b| crate::auth::same_id(&b.id, block_id))
            .map(|b| b.block_name.clone())
            .unwrap_or_else(|| block_id.to_string());
        crate::domain::block_title(&name)
    }

    /// "A Blok D:14" for a unit.
    pub fn unit_label(&self, block_id: &str, unit_number: i32) -> String {
        format!("{} D:{}", self.block_label(block_id), unit_number)
    }

    /// Total advance of a unit (owner + tenant buckets).
    pub fn advance_total(&self, unit_id: &str) -> Decimal {
        self.advance_balances
            .get(unit_id)
            .map(|a| a.total())
            .unwrap_or(Decimal::ZERO)
    }

    /// Advance of one debtor (`OWNER` / `TENANT`) of a unit.
    pub fn advance_of(&self, unit_id: &str, debtor_type: &str) -> Decimal {
        self.advance_balances
            .get(unit_id)
            .map(|a| a.of(debtor_type))
            .unwrap_or(Decimal::ZERO)
    }

    /// Advance remaining for a new in-memory spend after pending exit requests.
    pub fn available_advance_of(&self, unit_id: &str, debtor_type: &str) -> Decimal {
        let reserved = self
            .pending_exit_advance_reservations
            .get(&(unit_id.to_string(), debtor_type.to_string()))
            .copied()
            .unwrap_or(Decimal::ZERO);
        (self.advance_of(unit_id, debtor_type) - reserved).max(Decimal::ZERO)
    }

    pub fn reserve_exit_advance(&mut self, unit_id: &str, debtor_type: &str, amount: Decimal) {
        *self
            .pending_exit_advance_reservations
            .entry((unit_id.to_string(), debtor_type.to_string()))
            .or_default() += amount;
    }

    pub fn release_exit_advance_reservation(
        &mut self,
        unit_id: &str,
        debtor_type: &str,
        amount: Decimal,
    ) {
        let key = (unit_id.to_string(), debtor_type.to_string());
        if let Some(reserved) = self.pending_exit_advance_reservations.get_mut(&key) {
            *reserved = (*reserved - amount).max(Decimal::ZERO);
            if reserved.is_zero() {
                self.pending_exit_advance_reservations.remove(&key);
            }
        }
    }

    /// Adds `delta` (may be negative) to one debtor's advance of a unit.
    pub fn adjust_advance(&mut self, unit_id: &str, debtor_type: &str, delta: Decimal) {
        let entry = self
            .advance_balances
            .entry(unit_id.to_string())
            .or_default();
        *entry.bucket_mut(debtor_type) += delta;
    }

    /// Advance of a unit held for one person: money that outlived the role that
    /// paid it and never passed to the role's next holder.
    pub fn held_advance_of(&self, unit_id: &str, person_id: &str, debtor_type: &str) -> Decimal {
        self.person_advance_holds
            .get(&(
                unit_id.to_string(),
                person_id.to_string(),
                debtor_type.to_string(),
            ))
            .copied()
            .unwrap_or(Decimal::ZERO)
    }

    /// Whether `person_id` paid on the unit, was paid for, or was paid a refund
    /// from it: the history a former resident keeps reading (#2114). A pending or
    /// rejected payout gives no access.
    pub fn has_paid_history(&self, unit_id: &str, person_id: i64) -> bool {
        self.payment_receipts.iter().any(|receipt| {
            crate::auth::same_id(&receipt.unit_id, unit_id)
                && (receipt.payer_person_id == Some(person_id)
                    || receipt.on_behalf_of_person_id == Some(person_id))
        }) || self.finance.exit_payouts.iter().any(|payout| {
            payout.kind == "PAYOUT"
                && payout.status == crate::models::REQUEST_APPROVED
                && crate::auth::same_id(&payout.unit_id, unit_id)
                && payout.beneficiary_person_id.as_deref() == Some(person_id.to_string().as_str())
        })
    }

    /// Positive advance holds for a unit, optionally scoped to a person and role.
    /// Returns durable person ids so callers do not reimplement the string-key lookup.
    pub fn held_advances_for(
        &self,
        unit_id: &str,
        person_id: Option<i64>,
        debtor_type: Option<&str>,
    ) -> Vec<(i64, String, Decimal)> {
        self.person_advance_holds
            .iter()
            .filter(|((held_unit, held_person, held_role), balance)| {
                crate::auth::same_id(held_unit, unit_id)
                    && person_id.is_none_or(|pid| held_person == &pid.to_string())
                    && debtor_type.is_none_or(|role| held_role == role)
                    && **balance > Decimal::ZERO
            })
            .filter_map(|((_, held_person, held_role), balance)| {
                held_person
                    .parse::<i64>()
                    .ok()
                    .map(|person| (person, held_role.clone(), *balance))
            })
            .collect()
    }

    /// Advance of a unit held for any person.
    pub fn held_advance_total(&self, unit_id: &str) -> Decimal {
        self.person_advance_holds
            .iter()
            .filter(|((unit, _, _), _)| unit == unit_id)
            .map(|(_, balance)| *balance)
            .sum()
    }

    /// Whether the person still owns (`OWNER`) or rents (`TENANT`) the unit; the
    /// in-memory twin of `db::tx_person_holds_role`.
    pub fn person_holds_unit_role(&self, unit_id: &str, person_id: i64, debtor_type: &str) -> bool {
        let is_owner = debtor_type.eq_ignore_ascii_case("OWNER");
        let occupies = self.unit_occupancies.get(unit_id).is_some_and(|history| {
            history.iter().any(|item| {
                item.is_active
                    && item.person_id == person_id
                    && item.role.as_str().eq_ignore_ascii_case(debtor_type)
            })
        });
        let user_id = self
            .units
            .iter()
            .find(|unit| crate::auth::same_id(&unit.id, unit_id))
            .and_then(|unit| {
                if is_owner {
                    unit.owner_user_id.as_ref()
                } else {
                    unit.tenant_user_id.as_ref()
                }
            });
        occupies
            || user_id.is_some_and(|uid| {
                self.users
                    .iter()
                    .find(|user| &user.id == uid)
                    .and_then(|user| user.person_id)
                    .or_else(|| uid.strip_prefix("person-").and_then(|id| id.parse().ok()))
                    == Some(person_id)
            })
    }

    /// Holds `delta` (may be negative) for one person against `person_advance_holds`.
    pub fn hold_advance(
        &mut self,
        unit_id: &str,
        person_id: &str,
        debtor_type: &str,
        delta: Decimal,
    ) {
        let key = (
            unit_id.to_string(),
            person_id.to_string(),
            debtor_type.to_string(),
        );
        let entry = self.person_advance_holds.entry(key.clone()).or_default();
        *entry += delta;
        if entry.is_zero() {
            self.person_advance_holds.remove(&key);
        }
    }

    /// Moves a unit's role advance to a hold for the person leaving that role,
    /// so the next holder of the role never inherits it.
    pub fn hold_role_advance(&mut self, unit_id: &str, person_id: &str, debtor_type: &str) {
        let balance = self.advance_of(unit_id, debtor_type);
        if balance > Decimal::ZERO {
            self.adjust_advance(unit_id, debtor_type, -balance);
            self.hold_advance(unit_id, person_id, debtor_type, balance);
        }
    }

    pub fn seed(&mut self) {
        self.seed_test_fixtures();
    }

    /// Completely wipes all user, site, flat, dues, and transaction data, restoring system to clean slate
    pub fn clear_all_data(&mut self) {
        self.sites.clear();
        self.users.clear();
        self.units.clear();
        self.dues.clear();
        self.pending_registrations.clear();
        self.unit_members.clear();
        self.unit_primary_contacts.clear();
        self.site_invite_tokens.clear();
        self.unit_invite_tokens.clear();
        self.reconciliation_queue.clear();
        self.site_bank_accounts.clear();
        self.advance_balances.clear();
        self.person_advance_holds.clear();
        self.pending_exit_advance_reservations.clear();
        self.payment_idempotency.clear();
        self.homeowner_payments.clear();
        self.remembered_sender_ibans.clear();
        self.sender_iban_metadata.clear();
        self.unit_payer_names.clear();
        self.house_types.clear();
        self.blocks.clear();
        self.payment_receipts.clear();
        self.payment_entries.clear();
        self.operating_budgets.clear();
        self.dues_budget_basis.clear();
        self.dues_source_period.clear();
        self.dues_created_at.clear();
        self.site_accrual_schedules.clear();
        self.site_modes.clear();
        self.payment_intents.clear();
        self.finance = crate::finance_book::FinanceBook::default();
        self.auto_scheduler_enabled = crate::config::auto_scheduler_enabled();
        self.seed_system_lookups();
    }

    pub fn reset_all_payments_and_balances(&mut self) {
        self.auto_scheduler_enabled = crate::config::auto_scheduler_enabled();
        self.advance_balances.clear();
        self.person_advance_holds.clear();
        self.pending_exit_advance_reservations.clear();
        self.payment_idempotency.clear();
        self.homeowner_payments.clear();
        self.reconciliation_queue.clear();
        self.payment_receipts.clear();
        self.payment_entries.clear();
        self.operating_budgets.clear();
        self.dues_budget_basis.clear();
        self.dues_source_period.clear();
        self.dues_created_at.clear();
        self.site_accrual_schedules.clear();
        self.site_modes.clear();
        self.payment_intents.clear();
        self.finance = crate::finance_book::FinanceBook::default();

        // 100% clean slate: ₺0.00 debt
        self.dues.clear();

        // Reset remembered sender IBANs and payer names
        self.remembered_sender_ibans.clear();
        self.sender_iban_metadata.clear();
        self.unit_payer_names.clear();
    }

    pub fn accrue_test_due(&mut self) {
        if !self.units.iter().any(|u| u.id == "d-14") {
            let seeded_virtual_iban = VirtualIbanService::generate_virtual_iban(
                VirtualIbanService::KUVEYT_TURK_BANK_CODE,
                "site-1",
                "A",
                14,
            )
            .ok();
            self.units.push(IndependentUnit {
                id: "d-14".to_string(),
                site_id: "site-1".to_string(),
                block_id: "A".to_string(),
                unit_number: 14,
                floor: 4,
                land_share: 24,
                owner_user_id: Some("usr-home-owner-1".to_string()),
                tenant_user_id: None,
                virtual_iban: seeded_virtual_iban,
                house_type: Some("3+1".to_string()),
                monthly_tariff_override: None,
                created_on: None,
            });
        }
        if !self
            .dues
            .iter()
            .any(|d| d.unit_id == "d-14" && d.period == "Eylül 2026")
        {
            self.dues.push(DuesLiability {
                id: "b-101".to_string(),
                unit_id: "d-14".to_string(),
                period: "Eylül 2026".to_string(),
                principal_amount: Decimal::from_str_exact("1400.00").unwrap(),
                delay_penalty: Decimal::ZERO,
                total_amount: Decimal::from_str_exact("1400.00").unwrap(),
                due_date: NaiveDate::from_ymd_opt(2026, 9, 15).unwrap(),
                status: DebtStatus::Pending,
                paid_principal: Decimal::ZERO,
                paid_penalty: Decimal::ZERO,
                debtor_type: DebtorType::Tenant,
                expense_type: ExpenseType::OperationalDues,
                penalty_accrued_through: None,
                grace_days: 0,
                effective_due_date: None,
                liable_person_id: None,
            });
        }

        if !self.capital_projects.iter().any(|p| p.id == "cproj-1") {
            self.capital_projects.push(crate::models::CapitalProject {
                id: "cproj-1".to_string(),
                site_id: "site-1".to_string(),
                title: "A & B Blok Asansör Revizyonu ve Yeşil Etiket".to_string(),
                category: CapitalProjectCategory::Elevator,
                description: Some(
                    "TSE standartlarına uyum, motor yenileme ve kabin modernizasyonu".to_string(),
                ),
                total_budget: Decimal::from_str_exact("360000.00").unwrap(),
                allocation_basis: AllocationBasis::ByLandShare,
                target_start_date: NaiveDate::from_ymd_opt(2026, 10, 1).unwrap(),
                target_completion_date: Some(NaiveDate::from_ymd_opt(2027, 1, 15).unwrap()),
                contractor_name: Some("Otis Asansör San. ve Tic. A.Ş.".to_string()),
                contractor_tax_no: Some("6480029182".to_string()),
                contractor_iban: Some("TR120006200000000000000099".to_string()),
                contract_amount: Some(Decimal::from_str_exact("360000.00").unwrap()),
                status: CapitalProjectStatus::Active,
                collected_amount: Decimal::from_str_exact("120000.00").unwrap(),
                disbursed_amount: Decimal::from_str_exact("60000.00").unwrap(),
                remaining_fund_balance: Decimal::from_str_exact("60000.00").unwrap(),
                total_units_count: 12,
                installments_count: 3,
                created_at: Some(Utc::now()),
                created_by: None,
                decision_reference: None,
                cancel_reason: None,
            });

            self.capital_installments
                .push(crate::models::CapitalProjectInstallment {
                    id: "cinst-1".to_string(),
                    project_id: "cproj-1".to_string(),
                    installment_number: 1,
                    total_installments: 3,
                    due_date: NaiveDate::from_ymd_opt(2026, 10, 31).unwrap(),
                    installment_budget: Decimal::from_str_exact("120000.00").unwrap(),
                    percentage: Decimal::from_str_exact("33.33").unwrap(),
                    is_accrued: true,
                    accrued_at: Some(Utc::now()),
                    created_at: Some(Utc::now()),
                });
            self.capital_installments
                .push(crate::models::CapitalProjectInstallment {
                    id: "cinst-2".to_string(),
                    project_id: "cproj-1".to_string(),
                    installment_number: 2,
                    total_installments: 3,
                    due_date: NaiveDate::from_ymd_opt(2026, 11, 30).unwrap(),
                    installment_budget: Decimal::from_str_exact("120000.00").unwrap(),
                    percentage: Decimal::from_str_exact("33.33").unwrap(),
                    is_accrued: false,
                    accrued_at: None,
                    created_at: Some(Utc::now()),
                });
            self.capital_installments
                .push(crate::models::CapitalProjectInstallment {
                    id: "cinst-3".to_string(),
                    project_id: "cproj-1".to_string(),
                    installment_number: 3,
                    total_installments: 3,
                    due_date: NaiveDate::from_ymd_opt(2026, 12, 31).unwrap(),
                    installment_budget: Decimal::from_str_exact("120000.00").unwrap(),
                    percentage: Decimal::from_str_exact("33.34").unwrap(),
                    is_accrued: false,
                    accrued_at: None,
                    created_at: Some(Utc::now()),
                });

            self.capital_disbursements
                .push(crate::models::CapitalContractorDisbursement {
                    id: "cdis-1".to_string(),
                    project_id: "cproj-1".to_string(),
                    milestone_name: "1. Hakediş: Malzeme Temini ve Sözleşme Avansı (%50)"
                        .to_string(),
                    invoice_number: Some("OTIS-2026-00441".to_string()),
                    amount: Decimal::from_str_exact("60000.00").unwrap(),
                    disbursement_date: NaiveDate::from_ymd_opt(2026, 10, 15).unwrap(),
                    recipient_name: "Otis Asansör San. ve Tic. A.Ş.".to_string(),
                    recipient_iban: "TR120006200000000000000099".to_string(),
                    payment_reference: Some("OTIS-HAKEDIS-1".to_string()),
                    disbursement_method: DisbursementMethod::BankTransfer,
                    notes: Some("Sözleşme gereği peşin avans ödendi".to_string()),
                    created_at: Some(Utc::now()),
                    authorized_by: None,
                });
        }
    }
}

impl Default for AppState {
    fn default() -> Self {
        Self::new()
    }
}

impl AppState {
    pub fn db_pool(&self) -> Option<&deadpool_postgres::Pool> {
        self.pool.as_ref()
    }

    pub fn from_parts(inner: AppStateInner, pool: Option<deadpool_postgres::Pool>) -> Self {
        Self {
            security: Arc::default(),
            registration_submit_lock: Arc::default(),
            saas_update_lock: Arc::default(),
            ledger_write_lock: Arc::default(),
            inner: Arc::new(RwLock::new(inner)),
            pool,
            // The process clock, so the E2E fixture date reaches the services too.
            clock: Arc::new(crate::e2e_clock::PROCESS_CLOCK),
            settings: AppSettings::from_env(),
            #[cfg(feature = "e2e")]
            e2e_clock: None,
        }
    }

    #[allow(dead_code)]
    pub fn new() -> Self {
        Self::from_parts(AppStateInner::new(), None)
    }

    pub fn with_pool(pool: Option<deadpool_postgres::Pool>) -> Self {
        let mut inner = AppStateInner::new();
        // Server with database pool starts clean and loads strictly from PostgreSQL
        inner.clear_all_data();
        if pool.is_some() {
            // When connected to PostgreSQL, no lookups or users are held/mocked in memory.
            inner.users.clear();
            inner.house_types.clear();
            inner.blocks.clear();
        }
        #[cfg_attr(not(feature = "e2e"), allow(unused_mut))]
        let mut state = Self::from_parts(inner, pool);
        #[cfg(feature = "e2e")]
        {
            state.e2e_clock = crate::e2e_clock::validate_e2e_configuration()
                .ok()
                .filter(|enabled| *enabled)
                .map(|_| {
                    Arc::new(crate::e2e_clock::E2eClock::new(
                        Utc::now()
                            .with_timezone(&crate::domain::clock::DEFAULT_TIMEZONE)
                            .date_naive(),
                    ))
                });
        }
        state
    }

    /// Overrides the clock used by this state (used in tests for deterministic time).
    pub fn with_clock(mut self, clock: Arc<dyn crate::domain::clock::Clock>) -> Self {
        self.clock = clock;
        self
    }

    /// Overrides the runtime settings used by this state (used in tests without env mutation).
    pub fn with_settings(mut self, settings: AppSettings) -> Self {
        self.settings = settings;
        self
    }

    /// Returns the current UTC instant from the injected clock.
    pub fn now(&self) -> chrono::DateTime<Utc> {
        self.clock.now()
    }

    /// Returns today's calendar date in `timezone` from the injected clock.
    pub fn today_in(&self, timezone: &str) -> NaiveDate {
        self.clock.today_in(timezone)
    }

    /// Creates an in-memory state with an enabled E2E clock for deterministic tests.
    #[cfg(feature = "e2e")]
    pub fn with_e2e_test_clock(date: NaiveDate) -> Self {
        let mut state = Self::new();
        state.e2e_clock = Some(Arc::new(crate::e2e_clock::E2eClock::new(date)));
        state
    }

    /// Rebuilds the in-memory read model from PostgreSQL without holding the
    /// global lock during I/O: a fresh state is loaded first and swapped in
    /// atomically. Settings that do not live in the database (Kuveyt Türk
    /// credentials) are carried over. A no-op without a database.
    pub async fn reload_from_db(&self) -> Result<(), String> {
        let Some(pool) = self.pool.as_ref() else {
            return Ok(());
        };
        let mut fresh = AppStateInner::blank();
        fresh.clear_all_data();
        // Database-backed states use PostgreSQL as the sole source of tariffs.
        // `clear_all_data` reseeds development lookups, so remove those defaults
        // before replacing the state from the database snapshot.
        fresh.house_types.clear();
        crate::services::state_sync::load_all_from_db(pool, &mut fresh)
            .await
            .map_err(|e| format!("Reloading state from PostgreSQL failed: {}", e))?;
        let mut inner = self.inner.write().await;
        fresh.kuveyt_turk_client_id = inner.kuveyt_turk_client_id.take();
        fresh.kuveyt_turk_client_secret = inner.kuveyt_turk_client_secret.take();
        *inner = fresh;
        Ok(())
    }

    #[allow(dead_code)]
    pub fn new_empty() -> Self {
        let mut inner = AppStateInner::new();
        inner.clear_all_data();
        Self::from_parts(inner, None)
    }

    #[allow(dead_code)]
    pub fn new_with_test_fixtures() -> Self {
        let mut inner = AppStateInner::new();
        inner.seed_test_fixtures();
        Self::from_parts(inner, None)
    }
}

/// Development fixture accounts fail closed if password initialization fails.
pub fn seed_password_hash(password: &str) -> Option<String> {
    match crate::auth::hash_password(password) {
        Ok(hash) => Some(hash),
        Err(error) => {
            tracing::error!(%error,"Fixture account password unavailable");
            None
        }
    }
}

fn resolve_public_app_url(app: Option<&str>, base: Option<&str>) -> String {
    [app, base]
        .into_iter()
        .flatten()
        .map(|url| url.trim().trim_end_matches('/'))
        .find(|url| !url.is_empty())
        .unwrap_or("http://localhost:9090")
        .to_owned()
}

#[cfg(test)]
mod public_app_url_tests {
    use super::resolve_public_app_url;

    #[test]
    fn uses_nonempty_app_then_base_then_local_default() {
        assert_eq!(
            resolve_public_app_url(Some(" https://web/ "), Some("https://api")),
            "https://web"
        );
        assert_eq!(
            resolve_public_app_url(Some("  "), Some(" https://shared/ ")),
            "https://shared"
        );
        assert_eq!(
            resolve_public_app_url(None, Some(" / ")),
            "http://localhost:9090"
        );
    }
}

#[cfg(test)]
mod fixture_detection_tests {
    use super::AppStateInner;
    use rust_decimal::Decimal;

    #[test]
    fn when_test_binary_uses_either_cargo_layout_then_fixtures_are_seeded() {
        // Same file name in target/debug/deps/ (classic) and target/debug/build/<pkg>/<hash>/out/ (Cargo 1.100+).
        assert!(crate::config::is_fixture_test_binary(
            "integration_tests-2c11bc1fa6fc1e5c"
        ));
        assert!(crate::config::is_fixture_test_binary(
            "integration_tests-376014e7de84e0fc"
        ));
        assert!(crate::config::is_fixture_test_binary(
            "sitepulse_backend-0123456789abcdef"
        ));
    }

    #[test]
    fn when_binary_is_the_server_or_another_suite_then_fixtures_are_not_seeded() {
        assert!(!crate::config::is_fixture_test_binary("sitepulse-backend"));
        assert!(!crate::config::is_fixture_test_binary(
            "payments_phase3_tests-0123456789abcdef"
        ));
        assert!(!crate::config::is_fixture_test_binary(""));
    }

    #[test]
    fn a_held_advance_belongs_to_the_person_and_leaves_the_role_bucket() {
        let mut state = AppStateInner::blank();
        state.adjust_advance("14", "OWNER", Decimal::new(50000, 2));
        assert_eq!(state.advance_total("14"), Decimal::new(50000, 2));

        state.adjust_advance("14", "OWNER", Decimal::new(-50000, 2));
        state.hold_advance("14", "7", "OWNER", Decimal::new(50000, 2));

        assert_eq!(state.advance_total("14"), Decimal::ZERO);
        assert_eq!(
            state.held_advance_of("14", "7", "OWNER"),
            Decimal::new(50000, 2)
        );
        assert_eq!(
            state.held_advances_for("14", Some(7), Some("OWNER")),
            vec![(7, "OWNER".to_string(), Decimal::new(50000, 2))]
        );
        assert_eq!(state.held_advance_total("14"), Decimal::new(50000, 2));
        assert_eq!(state.held_advance_of("14", "8", "OWNER"), Decimal::ZERO);

        state.hold_advance("14", "7", "OWNER", Decimal::new(-50000, 2));
        assert_eq!(state.held_advance_total("14"), Decimal::ZERO);
        assert!(state.person_advance_holds.is_empty());
    }

    #[test]
    fn pending_exit_reservations_reduce_only_spendable_advance() {
        let mut state = AppStateInner::blank();
        state.adjust_advance("14", "TENANT", Decimal::new(80000, 2));
        state.reserve_exit_advance("14", "TENANT", Decimal::new(30000, 2));

        assert_eq!(state.advance_of("14", "TENANT"), Decimal::new(80000, 2));
        assert_eq!(
            state.available_advance_of("14", "TENANT"),
            Decimal::new(50000, 2)
        );

        state.release_exit_advance_reservation("14", "TENANT", Decimal::new(30000, 2));
        assert_eq!(
            state.available_advance_of("14", "TENANT"),
            Decimal::new(80000, 2)
        );
    }
}

#[cfg(test)]
mod development_route_setting_tests {
    use super::development_routes_enabled;

    #[test]
    fn development_routes_require_explicit_opt_in_outside_production() {
        assert!(development_routes_enabled(false, Some("true")));
        assert!(!development_routes_enabled(true, Some("true")));
        assert!(!development_routes_enabled(false, Some("false")));
        assert!(!development_routes_enabled(false, None));
    }
}
