-- STORY-11-15: a promise to pay recorded against a unit in the collections workspace.
-- The promise is a note for the collector: it does not change the debt and it does not pause
-- dunning. A newer promise for the unit replaces the earlier one as the one shown.
CREATE TABLE IF NOT EXISTS payment_promises (
    id BIGSERIAL PRIMARY KEY,
    site_id BIGINT NOT NULL REFERENCES sites(id) ON DELETE CASCADE,
    unit_id BIGINT NOT NULL REFERENCES units(id) ON DELETE CASCADE,
    promised_amount NUMERIC(15,2) NOT NULL CHECK (promised_amount > 0),
    promised_on DATE NOT NULL,
    note TEXT,
    created_by TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_payment_promises_site_unit ON payment_promises (site_id, unit_id);

SELECT sp_enable_tenant_rls('payment_promises', 'site_id = sp_tenant_site()');
