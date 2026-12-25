-- #1853: a payment plan waits for a second person before it is in force.
ALTER TABLE payment_plans ALTER COLUMN approved_by DROP NOT NULL;
ALTER TABLE payment_plans ADD COLUMN IF NOT EXISTS decision_note TEXT;
ALTER TABLE payment_plans DROP CONSTRAINT IF EXISTS chk_payment_plan_status;
ALTER TABLE payment_plans ADD CONSTRAINT chk_payment_plan_status
    CHECK (status IN ('PENDING', 'ACTIVE', 'COMPLETED', 'BROKEN', 'CANCELLED', 'REJECTED'));
ALTER TABLE payment_plans ADD CONSTRAINT chk_payment_plan_approved
    CHECK (status IN ('PENDING', 'CANCELLED') OR approved_by IS NOT NULL);

-- #1861: one waiting virman request per unit account. Extra waiting copies are
-- refused first, keeping the oldest.
UPDATE virman_requests r
SET status = 'REJECTED',
    decided_at = now(),
    decision_note = 'Aynı hesap için bekleyen başka bir talep var'
WHERE r.status = 'PENDING'
  AND EXISTS (
      SELECT 1 FROM virman_requests o
      WHERE o.site_id = r.site_id AND o.unit_id = r.unit_id
        AND o.source_debtor = r.source_debtor AND o.status = 'PENDING' AND o.id < r.id
  );
CREATE UNIQUE INDEX IF NOT EXISTS uq_virman_request_pending
    ON virman_requests (site_id, unit_id, source_debtor)
    WHERE status = 'PENDING';
