//! Persistence of site accountants and auditors (#1056): PostgreSQL, or the
//! read model alone when the service runs without a database.

use chrono::{NaiveDate, Utc};
use deadpool_postgres::Pool;

use crate::{
    authorization::same_site,
    db::professional_repository::{
        self as repo, Invitation, InviteOutcome, NewActivation, ResendOutcome,
    },
    models::{
        AccountantDataAgreement, AuthProvider, DataAgreement, ProfessionalAccount, Role,
        SiteStatus, User, UserSiteRoleRecord,
    },
    services::{
        account_activation_service::{
            issue_in_memory, prepare_issued_token, ActivationPurpose, IssuedToken,
        },
        professional_service::{
            conflict, not_found, storage, ProfessionalError, SiteActor, ALREADY_ACTIVE,
            NOT_INVITABLE, OWN_ACCOUNT, SELF_AUDIT,
        },
    },
    state::{AppState, AppStateInner},
};

type Result<T> = std::result::Result<T, ProfessionalError>;

/// A role as it was given; `token` is the activation link still to be sent.
pub(crate) struct Granted {
    pub user_id: String,
    pub name: String,
    pub token: Option<IssuedToken>,
}

/// An invitation whose fields were already validated.
pub(crate) struct NewHolder<'a> {
    pub site: i64,
    pub email: &'a str,
    pub name: &'a str,
    pub role: Role,
    pub agreement: Option<DataAgreement>,
}

pub(crate) enum ProfessionalStore {
    Postgres { pool: Pool, state: AppState },
    Memory(AppState),
}

impl ProfessionalStore {
    pub fn new(state: &AppState) -> Self {
        match state.db_pool() {
            Some(pool) => Self::Postgres {
                pool: pool.clone(),
                state: state.clone(),
            },
            None => Self::Memory(state.clone()),
        }
    }

    pub async fn site_is_active(&self, site_id: &str, id: i64) -> Result<bool> {
        match self {
            Self::Postgres { pool, .. } => crate::db::site_is_active(pool, &id.to_string())
                .await
                .map_err(|e| ProfessionalError::Unavailable(e.to_string())),
            Self::Memory(state) => Ok(state
                .inner
                .read()
                .await
                .sites
                .iter()
                .any(|s| same_site(&s.id, site_id) && s.status == SiteStatus::Active)),
        }
    }

    pub async fn list(&self, site_id: &str, site: i64) -> Result<Vec<ProfessionalAccount>> {
        match self {
            Self::Postgres { pool, .. } => repo::list(pool, site).await.map_err(storage),
            Self::Memory(state) => Ok(list_in_memory(&*state.inner.read().await, site_id)),
        }
    }

    pub async fn grant(&self, actor: &SiteActor, holder: NewHolder<'_>) -> Result<Granted> {
        match self {
            Self::Postgres { pool, state } => {
                let (token, digest) = prepare_issued_token();
                let invitation = Invitation {
                    activation: NewActivation {
                        digest: &digest,
                        expires_at: token.expires_at,
                    },
                    site: holder.site,
                    caller_user_id: crate::db::parse_id_to_i64(&actor.user_id).unwrap_or(0),
                    email: holder.email,
                    full_name: holder.name,
                    role: holder.role,
                    agreement: holder
                        .agreement
                        .as_ref()
                        .map(|a| (a.signed_on, a.reference.as_str())),
                    recorded_by: &actor.label,
                };
                match repo::invite(pool, &invitation).await.map_err(storage)? {
                    InviteOutcome::Refused => Err(conflict(NOT_INVITABLE)),
                    InviteOutcome::OwnAccount => Err(conflict(OWN_ACCOUNT)),
                    InviteOutcome::Granted {
                        user_id,
                        name,
                        pending,
                    } => {
                        let user_id = user_id.to_string();
                        let mut inner = state.inner.write().await;
                        remember_user(&mut inner, &user_id, &holder, &name);
                        grant_in_memory(
                            &mut inner,
                            &user_id,
                            holder.site,
                            holder.role,
                            holder.agreement.as_ref(),
                        );
                        Ok(Granted {
                            user_id,
                            name,
                            token: pending.then_some(token),
                        })
                    }
                }
            }
            Self::Memory(state) => {
                let mut inner = state.inner.write().await;
                invite_in_memory(&mut inner, actor, &holder)
            }
        }
    }

    /// A new activation link for a holder who never set a password: name, e-mail, token.
    pub async fn reissue(
        &self,
        site_id: &str,
        site: i64,
        user_id: &str,
        role: Role,
    ) -> Result<(String, String, IssuedToken)> {
        match self {
            Self::Postgres { pool, .. } => {
                let user = crate::db::parse_id_to_i64(user_id).ok_or_else(not_found)?;
                let (token, digest) = prepare_issued_token();
                let activation = NewActivation {
                    digest: &digest,
                    expires_at: token.expires_at,
                };
                match repo::resend(pool, site, user, role, &activation)
                    .await
                    .map_err(storage)?
                {
                    ResendOutcome::Issued { name, email } => Ok((name, email, token)),
                    ResendOutcome::NotFound => Err(not_found()),
                    ResendOutcome::AlreadyActive => Err(conflict(ALREADY_ACTIVE)),
                }
            }
            Self::Memory(state) => {
                let mut inner = state.inner.write().await;
                let holder = list_in_memory(&inner, site_id)
                    .into_iter()
                    .find(|p| p.role == role && crate::auth::same_id(&p.user_id, user_id))
                    .ok_or_else(not_found)?;
                if holder.activated {
                    return Err(conflict(ALREADY_ACTIVE));
                }
                let token = issue_in_memory(
                    &mut inner,
                    &holder.user_id,
                    ActivationPurpose::Activate,
                    None,
                );
                Ok((holder.full_name, holder.email, token))
            }
        }
    }

    pub async fn revoke(
        &self,
        actor: &SiteActor,
        site: i64,
        user_id: &str,
        role: Role,
    ) -> Result<()> {
        match self {
            Self::Postgres { pool, state } => {
                let user = crate::db::parse_id_to_i64(user_id).ok_or_else(not_found)?;
                if !repo::remove(pool, site, user, role, &actor.label)
                    .await
                    .map_err(storage)?
                {
                    return Err(not_found());
                }
                let mut inner = state.inner.write().await;
                remove_in_memory(&mut inner, user_id, &actor.site_id, role);
            }
            Self::Memory(state) => {
                let stored_role = {
                    let mut inner = state.inner.write().await;
                    if !remove_in_memory(&mut inner, user_id, &actor.site_id, role) {
                        return Err(not_found());
                    }
                    inner
                        .users
                        .iter()
                        .find(|u| crate::auth::same_id(&u.id, user_id))
                        .map(|u| u.role)
                };
                let mut store = state.security.lock().await;
                // Only the sessions acting in the removed role end.
                for session in store.sessions.values_mut().filter(|s| {
                    crate::auth::same_id(&s.user_id, user_id)
                        && same_site(&s.site_id, &actor.site_id)
                        && s.active_role.or(stored_role) == Some(role)
                }) {
                    session.revoked = true;
                }
            }
        }
        Ok(())
    }

    pub async fn record_agreement(
        &self,
        actor: &SiteActor,
        site: i64,
        user_id: &str,
        agreement: &DataAgreement,
    ) -> Result<()> {
        let state = match self {
            Self::Postgres { pool, state } => {
                let user = crate::db::parse_id_to_i64(user_id).ok_or_else(not_found)?;
                if !repo::record_agreement(
                    pool,
                    site,
                    user,
                    agreement.signed_on,
                    &agreement.reference,
                    &actor.label,
                )
                .await
                .map_err(storage)?
                {
                    return Err(not_found());
                }
                state
            }
            Self::Memory(state) => {
                let holds = list_in_memory(&*state.inner.read().await, &actor.site_id)
                    .iter()
                    .any(|p| {
                        p.role == Role::Accountant && crate::auth::same_id(&p.user_id, user_id)
                    });
                if !holds {
                    return Err(not_found());
                }
                state
            }
        };
        let mut inner = state.inner.write().await;
        grant_in_memory(&mut inner, user_id, site, Role::Accountant, Some(agreement));
        Ok(())
    }
}

fn list_in_memory(inner: &AppStateInner, site_id: &str) -> Vec<ProfessionalAccount> {
    let mut accounts: Vec<ProfessionalAccount> = Vec::new();
    for user in &inner.users {
        for role in [Role::Accountant, Role::Auditor] {
            let holds = (user.role == role && same_site(&user.site_id, site_id))
                || inner.user_site_roles.iter().any(|r| {
                    r.role == role
                        && same_site(&r.site_id, site_id)
                        && crate::auth::same_id(&r.user_id, &user.id)
                });
            if !holds {
                continue;
            }
            let agreement: Option<(NaiveDate, String)> = inner
                .accountant_data_agreements
                .iter()
                .find(|a| {
                    role == Role::Accountant
                        && same_site(&a.site_id, site_id)
                        && crate::auth::same_id(&a.user_id, &user.id)
                })
                .map(|a| (a.signed_on, a.reference.clone()));
            accounts.push(ProfessionalAccount::new(
                user.id.clone(),
                user.full_name.clone(),
                user.email.clone(),
                role,
                user.password_hash.is_some() || user.google_sub.is_some(),
                agreement,
            ));
        }
    }
    accounts.sort_by(|a, b| (a.role.as_str(), &a.full_name).cmp(&(b.role.as_str(), &b.full_name)));
    accounts
}

/// Adds a user created by the database to the read model.
fn remember_user(inner: &mut AppStateInner, user_id: &str, holder: &NewHolder<'_>, name: &str) {
    if inner
        .users
        .iter()
        .any(|u| crate::auth::same_id(&u.id, user_id))
    {
        return;
    }
    inner.users.push(new_user(user_id, holder, name));
}

fn new_user(user_id: &str, holder: &NewHolder<'_>, name: &str) -> User {
    User {
        id: user_id.to_string(),
        site_id: holder.site.to_string(),
        full_name: name.to_string(),
        email: holder.email.to_string(),
        phone: String::new(),
        password_hash: None,
        role: holder.role,
        must_change_password: false,
        auth_provider: AuthProvider::Local,
        google_sub: None,
        avatar_url: None,
        created_at: Utc::now(),
        person_id: None,
    }
}

fn grant_in_memory(
    inner: &mut AppStateInner,
    user_id: &str,
    site: i64,
    role: Role,
    agreement: Option<&DataAgreement>,
) {
    let site_id = site.to_string();
    if !inner.user_site_roles.iter().any(|r| {
        r.role == role
            && same_site(&r.site_id, &site_id)
            && crate::auth::same_id(&r.user_id, user_id)
    }) {
        inner.user_site_roles.push(UserSiteRoleRecord {
            user_id: user_id.to_string(),
            site_id: site_id.clone(),
            role,
        });
    }
    if let Some(agreement) = agreement {
        inner.accountant_data_agreements.retain(|a| {
            !(same_site(&a.site_id, &site_id) && crate::auth::same_id(&a.user_id, user_id))
        });
        inner
            .accountant_data_agreements
            .push(AccountantDataAgreement {
                user_id: user_id.to_string(),
                site_id,
                signed_on: agreement.signed_on,
                reference: agreement.reference.clone(),
            });
    }
}

fn invite_in_memory(
    inner: &mut AppStateInner,
    actor: &SiteActor,
    holder: &NewHolder<'_>,
) -> Result<Granted> {
    let NewHolder {
        site, email, role, ..
    } = *holder;
    let existing = inner
        .users
        .iter()
        .find(|u| crate::domain::email::same_email(&u.email, email))
        .cloned();
    let user = match existing {
        Some(user) => {
            if user.role == Role::SaasAdmin {
                return Err(conflict(NOT_INVITABLE));
            }
            if crate::auth::same_id(&user.id, &actor.user_id) {
                return Err(conflict(OWN_ACCOUNT));
            }
            let manages =
                user.role == Role::SiteManager && same_site(&user.site_id, &actor.site_id);
            if role == Role::Auditor && manages {
                return Err(conflict(SELF_AUDIT));
            }
            user
        }
        None => {
            let next = inner
                .users
                .iter()
                .filter_map(|u| crate::db::parse_id_to_i64(&u.id))
                .max()
                .unwrap_or(0)
                + 1;
            let user = new_user(&next.to_string(), holder, holder.name);
            inner.users.push(user.clone());
            user
        }
    };
    grant_in_memory(inner, &user.id, site, role, holder.agreement.as_ref());
    let token = (user.password_hash.is_none() && user.google_sub.is_none())
        .then(|| issue_in_memory(inner, &user.id, ActivationPurpose::Activate, None));
    Ok(Granted {
        user_id: user.id,
        name: user.full_name,
        token,
    })
}

fn remove_in_memory(inner: &mut AppStateInner, user_id: &str, site_id: &str, role: Role) -> bool {
    let rows = inner.user_site_roles.len();
    inner.user_site_roles.retain(|r| {
        !(r.role == role
            && same_site(&r.site_id, site_id)
            && crate::auth::same_id(&r.user_id, user_id))
    });
    let mut removed = inner.user_site_roles.len() < rows;
    // The stored role is a profile too: clearing its site ends that access.
    for user in inner.users.iter_mut().filter(|u| {
        u.role == role && same_site(&u.site_id, site_id) && crate::auth::same_id(&u.id, user_id)
    }) {
        user.site_id = String::new();
        removed = true;
    }
    if role == Role::Accountant {
        inner.accountant_data_agreements.retain(|a| {
            !(same_site(&a.site_id, site_id) && crate::auth::same_id(&a.user_id, user_id))
        });
    }
    removed
}
