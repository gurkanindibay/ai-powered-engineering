-- SM-5: record sole-manager self-approval on corrections and ledger adjustments.

ALTER TABLE ledger_adjustments
    ADD COLUMN IF NOT EXISTS self_approved BOOLEAN NOT NULL DEFAULT false;

ALTER TABLE accrual_corrections
    ADD COLUMN IF NOT EXISTS self_approved BOOLEAN NOT NULL DEFAULT false;
