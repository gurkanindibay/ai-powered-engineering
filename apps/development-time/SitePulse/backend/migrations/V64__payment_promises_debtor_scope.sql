-- A collection promise belongs to one debtor's open balance on a unit.
ALTER TABLE payment_promises
    ADD COLUMN debtor_type TEXT NOT NULL DEFAULT 'OWNER'
    CHECK (debtor_type IN ('OWNER', 'TENANT'));

CREATE INDEX idx_payment_promises_site_unit_debtor
    ON payment_promises (site_id, unit_id, debtor_type);
