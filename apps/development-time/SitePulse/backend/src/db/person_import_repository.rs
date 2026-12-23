//! Person import persistence: what the site already holds, and the commit audit.

use deadpool_postgres::Pool;

use crate::domain::PersonKeys;

/// What the site already holds that an import row can collide with.
pub struct ImportSiteFacts {
    pub blocks: Vec<String>,
    pub units: Vec<ImportUnit>,
    pub login_emails: Vec<String>,
    pub people: Vec<(String, PersonKeys)>,
}

/// A unit the site already has, with the people currently on it.
pub struct ImportUnit {
    pub block: String,
    pub unit_no: i32,
    /// Nobody owns or rents it, so an import row may attach people to it.
    pub vacant: bool,
    pub owner_name: Option<String>,
    pub owner_email: Option<String>,
    pub tenant_email: Option<String>,
}

pub async fn fetch_import_site_facts(
    pool: &Pool,
    site: i64,
    emails: &[String],
) -> Result<ImportSiteFacts, super::base::RepositoryError> {
    let mut conn = pool.get().await?;
    let client = super::tenant_guard::begin_tenant_read(&mut conn, site).await?;
    let blocks = client
        .query("SELECT block_name FROM blocks WHERE site_id = $1", &[&site])
        .await?
        .iter()
        .map(|r| r.get(0))
        .collect();
    let units = client
        .query(
            "SELECT b.block_name, u.unit_number, o.full_name, o.email, t.email, \
                    u.owner_person_id IS NULL AND u.tenant_person_id IS NULL \
             FROM units u JOIN blocks b ON b.id = u.block_id \
             LEFT JOIN persons o ON o.id = u.owner_person_id AND o.site_id = u.site_id AND o.deleted_at IS NULL \
             LEFT JOIN persons t ON t.id = u.tenant_person_id AND t.site_id = u.site_id AND t.deleted_at IS NULL \
             WHERE u.site_id = $1 AND u.deleted_at IS NULL",
            &[&site],
        )
        .await?
        .iter()
        .map(|r| ImportUnit {
            block: r.get(0),
            unit_no: r.get(1),
            owner_name: r.get(2),
            owner_email: r.get(3),
            tenant_email: r.get(4),
            vacant: r.get(5),
        })
        .collect();
    // person-scope: identity — login emails are unique across the platform, as registration requires.
    let login_emails = client
        .query(
            "SELECT lower(email) FROM users WHERE is_active AND lower(email) = ANY($1)",
            &[&emails],
        )
        .await?
        .iter()
        .map(|r| r.get(0))
        .collect();
    let people = client
        .query(
            "SELECT full_name, COALESCE(email, ''), COALESCE(phone, '') FROM persons WHERE site_id = $1 AND deleted_at IS NULL",
            &[&site],
        )
        .await?
        .iter()
        .map(|r| {
            (
                r.get::<_, String>(0),
                PersonKeys::of(r.get(0), r.get(1), r.get(2), None),
            )
        })
        .collect();
    client.commit().await?;
    Ok(ImportSiteFacts {
        blocks,
        units,
        login_emails,
        people,
    })
}

pub async fn record_person_import_audit(
    pool: &Pool,
    request_id: &str,
    actor_id: &str,
    actor_role: &str,
    site: Option<i64>,
    rows: i64,
    created: i64,
) -> Result<(), super::base::RepositoryError> {
    let client = pool.get().await?;
    client
        .execute(
            "INSERT INTO audit_events(request_id,actor_kind,actor_id,actor_role,site_id,action,resource_type,outcome,changes) \
             VALUES ($1,'USER',$2,$3,$4,'PERSON_IMPORT_COMMITTED','persons','SUCCESS', \
                     jsonb_build_object('rows',$5::bigint,'created',$6::bigint))",
            &[&request_id, &actor_id, &actor_role, &site, &rows, &created],
        )
        .await?;
    Ok(())
}
