-- Accountant role (RL-1), multi-site assignments, and audited per-case contact grants (RL-4).

ALTER TABLE users DROP CONSTRAINT IF EXISTS chk_users_role;
SELECT sp_add_constraint('users', 'chk_users_role',
    $c$CHECK (role IN ('SAAS_ADMIN', 'SITE_MANAGER', 'HOME_OWNER', 'HOME_RESIDENT', 'AUDITOR', 'ACCOUNTANT'))$c$);

ALTER TABLE persons DROP CONSTRAINT IF EXISTS chk_persons_person_type;
SELECT sp_add_constraint('persons', 'chk_persons_person_type',
    $c$CHECK (person_type IN ('HOME_OWNER', 'HOME_RESIDENT', 'SITE_MANAGER', 'SAAS_ADMIN', 'AUDITOR', 'ACCOUNTANT'))$c$);

ALTER TABLE user_site_roles DROP CONSTRAINT IF EXISTS chk_user_site_roles_role;
SELECT sp_add_constraint('user_site_roles', 'chk_user_site_roles_role',
    $c$CHECK (role IN ('SAAS_ADMIN', 'SITE_MANAGER', 'HOME_OWNER', 'HOME_RESIDENT', 'AUDITOR', 'ACCOUNTANT'))$c$);

CREATE TABLE IF NOT EXISTS accountant_contact_grants (
    id BIGSERIAL PRIMARY KEY,
    site_id BIGINT NOT NULL REFERENCES sites(id) ON DELETE CASCADE,
    accountant_user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    collection_case_id BIGINT NOT NULL REFERENCES collection_cases(id) ON DELETE CASCADE,
    granted_by TEXT NOT NULL,
    reason TEXT NOT NULL DEFAULT '',
    valid_from TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ,
    revoked_by TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT chk_accountant_contact_grants_window CHECK (expires_at > valid_from)
);

CREATE INDEX IF NOT EXISTS idx_accountant_contact_grants_lookup
    ON accountant_contact_grants (site_id, accountant_user_id, collection_case_id, expires_at);

SELECT sp_enable_tenant_rls('accountant_contact_grants', 'site_id = sp_tenant_site()');
