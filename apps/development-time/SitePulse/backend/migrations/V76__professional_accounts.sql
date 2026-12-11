-- Accountant and auditor accounts (#1056): profile switching, data processing
-- agreements (RL-4) and the rule that a manager never audits their own site.

-- One account may hold several (site, role) profiles; a session names the one in use.
ALTER TABLE auth_sessions ADD COLUMN IF NOT EXISTS active_role VARCHAR(30);

-- Professional access is defined by user_site_roles rows alone, so that removing
-- the row removes the access even when it is also the account's stored role.
INSERT INTO user_site_roles (user_id, site_id, role)
SELECT id, site_id, role FROM users
 WHERE role IN ('AUDITOR', 'ACCOUNTANT') AND site_id IS NOT NULL
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION sp_add_professional_role_row() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.role IN ('AUDITOR', 'ACCOUNTANT') AND NEW.site_id IS NOT NULL THEN
        INSERT INTO user_site_roles (user_id, site_id, role)
        VALUES (NEW.id, NEW.site_id, NEW.role)
        ON CONFLICT DO NOTHING;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_users_professional_role_row ON users;
CREATE TRIGGER trg_users_professional_role_row
AFTER INSERT OR UPDATE OF role, site_id ON users
FOR EACH ROW EXECUTE FUNCTION sp_add_professional_role_row();

-- The same person is never both manager and auditor of one site.
CREATE OR REPLACE FUNCTION sp_forbid_self_audit() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    holder BIGINT;
    other_role TEXT;
BEGIN
    IF NEW.role NOT IN ('SITE_MANAGER', 'AUDITOR') OR NEW.site_id IS NULL THEN
        RETURN NEW;
    END IF;
    IF TG_TABLE_NAME = 'users' THEN
        holder := NEW.id;
    ELSE
        holder := NEW.user_id;
    END IF;
    other_role := CASE NEW.role WHEN 'AUDITOR' THEN 'SITE_MANAGER' ELSE 'AUDITOR' END;
    PERFORM pg_advisory_xact_lock(hashtextextended('self-audit:' || holder::TEXT, 0));
    IF EXISTS (SELECT 1 FROM user_site_roles
                WHERE user_id = holder AND site_id = NEW.site_id AND role = other_role)
       OR (TG_TABLE_NAME <> 'users' AND EXISTS (
               SELECT 1 FROM users
                WHERE id = holder AND site_id = NEW.site_id AND role = other_role)) THEN
        RAISE EXCEPTION 'A site manager cannot also be the auditor of the same site'
            USING ERRCODE = '23514', CONSTRAINT = 'chk_no_self_audit';
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_users_forbid_self_audit ON users;
CREATE TRIGGER trg_users_forbid_self_audit
BEFORE INSERT OR UPDATE OF role, site_id ON users
FOR EACH ROW EXECUTE FUNCTION sp_forbid_self_audit();

DROP TRIGGER IF EXISTS trg_user_site_roles_forbid_self_audit ON user_site_roles;
CREATE TRIGGER trg_user_site_roles_forbid_self_audit
BEFORE INSERT OR UPDATE ON user_site_roles
FOR EACH ROW EXECUTE FUNCTION sp_forbid_self_audit();

CREATE TABLE IF NOT EXISTS accountant_data_agreements (
    id BIGSERIAL PRIMARY KEY,
    site_id BIGINT NOT NULL REFERENCES sites(id) ON DELETE CASCADE,
    accountant_user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    signed_on DATE NOT NULL,
    reference TEXT NOT NULL,
    recorded_by TEXT NOT NULL,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    revoked_at TIMESTAMPTZ,
    revoked_by TEXT,
    CONSTRAINT chk_accountant_data_agreements_reference CHECK (btrim(reference) <> '')
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_accountant_data_agreements_current
    ON accountant_data_agreements (site_id, accountant_user_id) WHERE revoked_at IS NULL;

SELECT sp_enable_tenant_rls('accountant_data_agreements', 'site_id = sp_tenant_site()');

-- The audit trigger accepts the session's active profile as the actor's role,
-- and lets people move or end their own sessions across their own sites.
CREATE OR REPLACE FUNCTION sp_audit_domain_change() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    before_value JSONB := CASE WHEN TG_OP = 'INSERT' THEN '{}'::jsonb ELSE to_jsonb(OLD) END;
    after_value JSONB := CASE WHEN TG_OP = 'DELETE' THEN '{}'::jsonb ELSE to_jsonb(NEW) END;
    value JSONB;
    context JSONB;
    tenant BIGINT;
    unit BIGINT;
    event_action TEXT;
BEGIN
    value := CASE WHEN TG_OP = 'DELETE' THEN before_value ELSE after_value END;
    context := COALESCE(NULLIF(current_setting('sitepulse.audit_context', true), ''), '{}')::jsonb;
    tenant := NULLIF(value->>'site_id','')::bigint;
    unit := NULLIF(value->>'unit_id','')::bigint;
    IF TG_TABLE_NAME = 'sites' THEN tenant := (value->>'id')::bigint; END IF;
    IF TG_TABLE_NAME = 'units' THEN unit := (value->>'id')::bigint; END IF;
    IF unit IS NULL AND value->>'occupancy_id' IS NOT NULL THEN
        SELECT unit_id INTO unit FROM unit_occupancies WHERE id=(value->>'occupancy_id')::bigint;
    END IF;
    IF unit IS NULL AND value->>'payment_entry_id' IS NOT NULL THEN
        SELECT site_id,unit_id INTO tenant,unit FROM payment_entries WHERE id=(value->>'payment_entry_id')::bigint;
    END IF;
    IF tenant IS NULL AND value->>'project_id' IS NOT NULL THEN
        SELECT site_id INTO tenant FROM capital_projects WHERE id=(value->>'project_id')::bigint;
    END IF;
    IF tenant IS NULL AND value->>'budget_id' IS NOT NULL THEN
        SELECT site_id INTO tenant FROM operating_budgets WHERE id=(value->>'budget_id')::bigint;
    END IF;
    IF tenant IS NULL AND unit IS NOT NULL THEN
        SELECT site_id INTO tenant FROM units WHERE id = unit;
    END IF;
    IF context->>'actor_kind'='SERVICE' AND context->>'actor_id'='bank-webhook'
       AND TG_TABLE_NAME NOT IN ('payment_entries','payment_receipts','payment_allocations','advance_ledger_entries','dues_liabilities','reconciliation_queue','processed_bank_webhooks','unit_sender_ibans','unit_payer_names') THEN
        RAISE EXCEPTION 'Webhook identity cannot perform this action' USING ERRCODE='42501';
    END IF;
    IF context->>'actor_kind'='SERVICE' AND context->>'actor_id'='payment-provider'
       AND TG_TABLE_NAME NOT IN ('payment_intents','payment_entries','payment_receipts','payment_allocations','advance_ledger_entries','dues_liabilities','reconciliation_queue','processed_bank_webhooks','unit_sender_ibans','unit_payer_names') THEN
        RAISE EXCEPTION 'Provider identity cannot perform this action' USING ERRCODE='42501';
    END IF;
    IF context->>'actor_kind'='SERVICE' AND context->>'actor_id'='dues-scheduler'
       AND TG_TABLE_NAME NOT IN ('dues_liabilities','dues_periods','advance_ledger_entries') THEN
        RAISE EXCEPTION 'Scheduler identity cannot perform this action' USING ERRCODE='42501';
    END IF;
    IF context->>'actor_kind' = 'USER' AND TG_TABLE_NAME <> 'auth_sessions' THEN
        PERFORM actor.id FROM users actor JOIN auth_sessions session ON session.user_id=actor.id
        WHERE actor.id::text=context->>'actor_id' AND actor.is_active
          AND (actor.role=context->>'actor_role' OR session.active_role=context->>'actor_role')
          AND session.id=context->>'session_id'
          AND session.revoked_at IS NULL AND session.expires_at>clock_timestamp()
          AND (actor.auth_version=session.auth_version OR
               (TG_TABLE_NAME='users' AND before_value->>'id'=context->>'actor_id'
                AND (before_value->>'auth_version')::bigint=session.auth_version))
        FOR SHARE OF actor,session;
        IF NOT FOUND THEN RAISE EXCEPTION 'Session no longer authorized' USING ERRCODE='42501'; END IF;
        IF unit IS NOT NULL AND context->>'actor_role' IN ('HOME_OWNER','HOME_RESIDENT') THEN
            PERFORM u.id FROM units u JOIN users actor ON actor.id::text=context->>'actor_id'
            WHERE u.id=unit AND (u.owner_person_id=actor.person_id OR
                (TG_TABLE_NAME NOT IN ('occupancy_members','invitation_tokens') AND
                  (u.tenant_person_id=actor.person_id OR EXISTS(
                    SELECT 1 FROM occupancy_members m JOIN unit_occupancies o ON o.id=m.occupancy_id
                    WHERE o.unit_id=u.id AND o.is_active AND o.end_date IS NULL AND m.person_id=actor.person_id))))
            FOR SHARE OF u;
            IF NOT FOUND THEN RAISE EXCEPTION 'Unit relationship no longer authorized' USING ERRCODE='42501'; END IF;
        END IF;
        IF tenant IS NOT NULL AND context->>'platform' IS DISTINCT FROM 'true' AND context->>'development' IS DISTINCT FROM 'true' THEN
            PERFORM id FROM sites WHERE id=tenant AND status IN ('ACTIVE','TRIAL') AND deleted_at IS NULL FOR SHARE;
            IF NOT FOUND THEN RAISE EXCEPTION 'Site no longer active' USING ERRCODE='42501'; END IF;
            IF context->>'actor_role'='SAAS_ADMIN' THEN
                PERFORM id FROM support_grants WHERE id=context->>'support_grant_id'
                  AND operator_user_id::text=context->>'actor_id' AND site_id=tenant
                  AND approved_by IS NOT NULL AND approved_by<>operator_user_id
                  AND revoked_at IS NULL AND expires_at>clock_timestamp() FOR SHARE;
                IF NOT FOUND THEN RAISE EXCEPTION 'Support grant no longer authorized' USING ERRCODE='42501'; END IF;
            END IF;
        END IF;
    END IF;
    IF context->>'actor_kind' = 'USER' AND tenant IS NOT NULL
       AND context->>'site_id' IS DISTINCT FROM tenant::text
       AND NOT (context->>'platform' = 'true' AND TG_TABLE_NAME IN ('sites','users','user_site_roles','auth_sessions','support_grants','accountant_data_agreements','blocks','persons','account_activations'))
       AND NOT (TG_TABLE_NAME = 'auth_sessions' AND value->>'user_id' = context->>'actor_id')
       AND context->>'development' IS DISTINCT FROM 'true' THEN
        RAISE EXCEPTION 'Resource outside authorized tenant' USING ERRCODE = '42501';
    END IF;
    event_action := CASE
        WHEN TG_TABLE_NAME='pending_registrations' AND after_value->>'status'='APPROVED' THEN 'REGISTRATION_APPROVED'
        WHEN TG_TABLE_NAME='pending_registrations' AND after_value->>'status'='REJECTED' THEN 'REGISTRATION_REJECTED'
        WHEN TG_TABLE_NAME='users' AND TG_OP='UPDATE' AND before_value->>'password_hash' IS DISTINCT FROM after_value->>'password_hash'
            THEN CASE WHEN value->>'id'=context->>'actor_id' THEN 'AUTH_PASSWORD_CHANGED' ELSE 'AUTH_PASSWORD_RESET_BY_ADMIN' END
        WHEN TG_TABLE_NAME='users' AND TG_OP='UPDATE' AND before_value->>'role' IS DISTINCT FROM after_value->>'role' THEN 'ROLE_GRANTED'
        WHEN TG_TABLE_NAME='auth_sessions' AND after_value->>'revoked_at' IS NOT NULL THEN 'AUTH_SESSION_REVOKED'
        WHEN TG_TABLE_NAME='auth_sessions' AND TG_OP='INSERT' THEN 'AUTH_SESSION_CREATED'
        WHEN TG_TABLE_NAME='payment_receipts' AND after_value->>'receipt_type'='REVERSAL' THEN 'PAYMENT_REVERSED'
        WHEN TG_TABLE_NAME='payment_receipts' AND after_value->>'payment_channel'='INTER_LEDGER' THEN 'LEDGER_TRANSFER'
        WHEN TG_TABLE_NAME='payment_receipts' AND after_value->>'payment_channel' LIKE 'MANUAL_%' THEN 'PAYMENT_RECORDED_MANUAL'
        WHEN TG_TABLE_NAME='payment_receipts' THEN 'PAYMENT_RECORDED'
        WHEN TG_TABLE_NAME='site_bank_accounts' THEN 'BANK_ACCOUNT_CHANGED'
        WHEN TG_TABLE_NAME='sites' AND TG_OP='INSERT' THEN 'SITE_CREATED'
        WHEN TG_TABLE_NAME='sites' AND after_value->>'status'='SUSPENDED' THEN 'SITE_SUSPENDED'
        WHEN TG_TABLE_NAME='support_grants' AND TG_OP='INSERT' THEN 'SUPPORT_GRANT_CREATED'
        WHEN TG_TABLE_NAME='support_grants' AND after_value->>'revoked_at' IS NOT NULL THEN 'SUPPORT_GRANT_REVOKED'
        WHEN TG_TABLE_NAME='support_grants' THEN 'SUPPORT_GRANT_APPROVED'
        WHEN TG_TABLE_NAME='units' AND TG_OP='UPDATE' AND before_value->>'owner_person_id' IS DISTINCT FROM after_value->>'owner_person_id' THEN 'UNIT_OWNERSHIP_TRANSFERRED'
        WHEN TG_TABLE_NAME='unit_occupancies' AND TG_OP='INSERT' THEN 'UNIT_MOVE_IN'
        WHEN TG_TABLE_NAME='unit_occupancies' AND after_value->>'end_date' IS NOT NULL THEN 'UNIT_MOVE_OUT'
        ELSE TG_TABLE_NAME || '.' || TG_OP END;
    INSERT INTO audit_events(request_id,actor_kind,actor_id,actor_role,session_reference,support_grant_id,source_ip,user_agent,
        site_id,unit_id,action,resource_type,resource_id,outcome,changes)
    VALUES (COALESCE(context->>'request_id','database'), COALESCE(context->>'actor_kind','SERVICE'),
        COALESCE(context->>'actor_id',current_user),context->>'actor_role',context->>'session_id',context->>'support_grant_id',NULLIF(context->>'source_ip','')::inet,left(context->>'user_agent',256),
        CASE WHEN context->>'platform'='true' THEN NULL ELSE tenant END,unit,event_action,TG_TABLE_NAME,
        COALESCE(value->>'id',value->>'request_id'), 'SUCCESS',
        jsonb_build_object('before',sp_audit_projection(before_value),'after',sp_audit_projection(after_value)));
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS audit_domain_change ON accountant_data_agreements;
CREATE TRIGGER audit_domain_change AFTER INSERT OR UPDATE OR DELETE ON accountant_data_agreements
    FOR EACH ROW EXECUTE FUNCTION sp_audit_domain_change();

-- A reopen decision reads the site's auditor and accountant roster under the
-- lock taken in V62, so changes to the role rows and agreements take it too.
CREATE OR REPLACE FUNCTION sp_lock_professional_roster()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    roster_site_id BIGINT;
BEGIN
    IF TG_OP = 'DELETE' THEN
        roster_site_id := OLD.site_id;
    ELSE
        roster_site_id := NEW.site_id;
    END IF;
    IF roster_site_id IS NOT NULL THEN
        PERFORM pg_advisory_xact_lock(
            hashtextextended('site-manager-roster:' || roster_site_id::TEXT, 0)
        );
    END IF;
    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_user_site_roles_roster_lock ON user_site_roles;
CREATE TRIGGER trg_user_site_roles_roster_lock
BEFORE INSERT OR UPDATE OR DELETE ON user_site_roles
FOR EACH ROW EXECUTE FUNCTION sp_lock_professional_roster();

DROP TRIGGER IF EXISTS trg_accountant_agreements_roster_lock ON accountant_data_agreements;
CREATE TRIGGER trg_accountant_agreements_roster_lock
BEFORE INSERT OR UPDATE OR DELETE ON accountant_data_agreements
FOR EACH ROW EXECUTE FUNCTION sp_lock_professional_roster();
