//! The site's people, as people rather than units (person module F1, U3, U4, F8).
//!
//! A directory with search, role and activation filters and paging; one person's
//! profile with every unit they own, rent or live in, over time; and a CSV export
//! of the directory. Every query is limited to the caller's site.

use crate::db::Storage;
pub use crate::models::{
    DirectoryPage, DirectoryQuery, LoginState, PersonDirectoryError, PersonProfile, PersonSummary,
    PersonUnit,
};
use crate::state::AppState;

/// Largest page the directory returns.
pub const MAX_PAGE_SIZE: i64 = 100;

struct Filters {
    q: String,
    role: String,
    login: String,
    page: i64,
    page_size: i64,
}

fn filters(query: &DirectoryQuery) -> Result<Filters, PersonDirectoryError> {
    let role = query.role.clone().unwrap_or_default().to_uppercase();
    if !matches!(role.as_str(), "" | "HOME_OWNER" | "HOME_RESIDENT") {
        return Err(PersonDirectoryError::InvalidFilter("role".into()));
    }
    let login = query.login.clone().unwrap_or_default().to_uppercase();
    if !matches!(login.as_str(), "" | "NONE" | "PENDING" | "ACTIVE") {
        return Err(PersonDirectoryError::InvalidFilter("login".into()));
    }
    Ok(Filters {
        q: query.q.clone().unwrap_or_default().trim().to_lowercase(),
        role,
        login,
        page: query.page.unwrap_or(1).max(1),
        page_size: query.page_size.unwrap_or(25).clamp(1, MAX_PAGE_SIZE),
    })
}

pub struct PersonDirectoryService {
    state: AppState,
    store: Storage,
}

impl PersonDirectoryService {
    pub fn new(state: AppState) -> Self {
        let store = Storage::from_pool(state.db_pool());
        Self { state, store }
    }

    /// A page of the site's people.
    ///
    /// # Errors
    /// An unknown filter value or a storage failure.
    pub async fn directory(
        &self,
        site_id: &str,
        query: &DirectoryQuery,
    ) -> Result<DirectoryPage, PersonDirectoryError> {
        let f = filters(query)?;
        let site = crate::db::parse_id_to_i64(site_id)
            .ok_or_else(|| PersonDirectoryError::InvalidFilter("site".into()))?;
        match &self.store {
            Storage::Postgres(pool) => {
                crate::db::person_directory_repository::fetch_directory_page(
                    pool,
                    site,
                    &f.q,
                    &f.role,
                    &f.login,
                    f.page,
                    f.page_size,
                )
                .await
            }
            Storage::Memory => Ok(self.directory_in_memory(site_id, &f).await),
        }
    }

    async fn directory_in_memory(&self, site_id: &str, f: &Filters) -> DirectoryPage {
        let inner = self.state.inner.read().await;
        let mut items: Vec<PersonSummary> = inner
            .users
            .iter()
            .filter(|u| crate::auth::same_id(&u.site_id, site_id))
            .filter(|u| {
                matches!(
                    u.role,
                    crate::models::Role::HomeOwner | crate::models::Role::HomeResident
                )
            })
            .map(|u| PersonSummary {
                person_id: u.person_id.unwrap_or_default(),
                full_name: u.full_name.clone(),
                email: u.email.clone(),
                phone: u.phone.clone(),
                role: u.role.as_str().to_string(),
                owned_units: inner
                    .units
                    .iter()
                    .filter(|x| x.owner_user_id.as_deref() == Some(&u.id))
                    .count() as i64,
                occupied_units: inner
                    .units
                    .iter()
                    .filter(|x| x.tenant_user_id.as_deref() == Some(&u.id))
                    .count() as i64,
                login: if u.password_hash.is_some() || u.google_sub.is_some() {
                    LoginState::Active
                } else {
                    LoginState::Pending
                },
            })
            .filter(|p| {
                f.q.is_empty()
                    || p.full_name.to_lowercase().contains(&f.q)
                    || crate::domain::email::NormalizedEmail::normalize(&p.email).contains(&f.q)
            })
            .filter(|p| f.role.is_empty() || p.role == f.role)
            .filter(|p| {
                f.login.is_empty()
                    || serde_json::to_value(p.login)
                        .ok()
                        .and_then(|v| v.as_str().map(str::to_string))
                        == Some(f.login.clone())
            })
            .collect();
        items.sort_by_key(|p| p.full_name.to_lowercase());
        let total = items.len() as i64;
        let start = usize::try_from((f.page - 1) * f.page_size).unwrap_or(usize::MAX);
        let items = items
            .into_iter()
            .skip(start)
            .take(usize::try_from(f.page_size).unwrap_or(0))
            .collect();
        DirectoryPage {
            items,
            total,
            page: f.page,
            page_size: f.page_size,
        }
    }

    /// One person of the site, with every unit relation over time.
    ///
    /// # Errors
    /// [`PersonDirectoryError::NotFound`] for a person of another site or none.
    pub async fn profile(
        &self,
        site_id: &str,
        person_id: i64,
    ) -> Result<PersonProfile, PersonDirectoryError> {
        let site = crate::domain::parse_id_to_i64(site_id).ok_or(PersonDirectoryError::NotFound)?;
        let Storage::Postgres(pool) = &self.store else {
            return Err(PersonDirectoryError::NotFound);
        };
        crate::db::person_directory_repository::fetch_person_profile(pool, site, person_id).await
    }

    /// Record an export in the audit log (who, which site, how many rows).
    ///
    /// # Errors
    /// A storage failure; the export is then not handed out.
    pub async fn record_export(
        &self,
        ctx: &crate::authorization::AuthzContext,
        site_id: &str,
        rows: usize,
    ) -> Result<(), PersonDirectoryError> {
        let Storage::Postgres(pool) = &self.store else {
            return Ok(());
        };
        let site = crate::domain::parse_id_to_i64(site_id);
        let rows = i64::try_from(rows).unwrap_or(i64::MAX);
        crate::db::person_directory_repository::insert_directory_export_audit(
            pool,
            &ctx.request_id,
            &ctx.claims.sub,
            ctx.claims.role.as_str(),
            site,
            rows,
        )
        .await
    }

    /// The whole filtered directory as CSV (UTF-8 with BOM, so spreadsheet tools read
    /// Turkish characters). Cells that a spreadsheet would run as a formula are escaped.
    ///
    /// # Errors
    /// An unknown filter value or a storage failure.
    pub async fn export_csv(
        &self,
        site_id: &str,
        query: &DirectoryQuery,
    ) -> Result<(String, usize), PersonDirectoryError> {
        let mut all = DirectoryQuery {
            page: Some(1),
            page_size: Some(MAX_PAGE_SIZE),
            ..query.clone()
        };
        let mut rows: Vec<PersonSummary> = Vec::new();
        loop {
            let page = self.directory(site_id, &all).await?;
            let done = page.items.len() < usize::try_from(page.page_size).unwrap_or(0);
            rows.extend(page.items);
            if done || rows.len() as i64 >= page.total {
                break;
            }
            all.page = Some(page.page + 1);
        }
        let mut out = String::from(
            "\u{feff}person_id,full_name,email,phone,role,owned_units,occupied_units,login\n",
        );
        for p in &rows {
            let login = match p.login {
                LoginState::None => "NONE",
                LoginState::Pending => "PENDING",
                LoginState::Active => "ACTIVE",
            };
            out.push_str(&format!(
                "{},{},{},{},{},{},{},{}\n",
                p.person_id,
                csv_cell(&p.full_name),
                csv_cell(&p.email),
                csv_cell(&p.phone),
                p.role,
                p.owned_units,
                p.occupied_units,
                login
            ));
        }
        Ok((out, rows.len()))
    }
}

/// Quote a CSV cell and neutralize spreadsheet formula injection (`=`, `+`, `-`, `@`).
pub fn csv_cell(value: &str) -> String {
    let guarded = if value.starts_with(['=', '+', '-', '@', '\t', '\r']) {
        format!("'{value}")
    } else {
        value.to_string()
    };
    format!("\"{}\"", guarded.replace('"', "\"\""))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn csv_cells_are_quoted_and_formulas_neutralized() {
        assert_eq!(csv_cell("Ali \"Kaya\""), "\"Ali \"\"Kaya\"\"\"");
        assert_eq!(csv_cell("=HYPERLINK(1)"), "\"'=HYPERLINK(1)\"");
        assert_eq!(csv_cell("+90 532"), "\"'+90 532\"");
    }

    #[test]
    fn filters_are_validated_and_paging_is_bounded() {
        let bad = DirectoryQuery {
            role: Some("ADMIN".into()),
            ..Default::default()
        };
        assert!(filters(&bad).is_err());
        let big = DirectoryQuery {
            page: Some(0),
            page_size: Some(10_000),
            ..Default::default()
        };
        let f = filters(&big).expect("valid");
        assert_eq!((f.page, f.page_size), (1, MAX_PAGE_SIZE));
    }
}
