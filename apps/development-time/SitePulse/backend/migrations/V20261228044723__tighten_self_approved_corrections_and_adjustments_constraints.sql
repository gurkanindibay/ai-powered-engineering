-- Tighten chk_correction_self_approved and chk_adjustment_self_approved to
-- also require decided_by = requested_by (matching V111 payment_reassignments),
-- preventing a two-person approval from being marked self_approved = true.
--
-- Note on chk_correction_four_eyes / chk_adjustment_four_eyes (updated in
-- V20261227045519): both constraints guard only status = 'APPROVED', matching
-- V111, so same-actor rejection (status = 'REJECTED' with decided_by = requested_by)
-- is now allowed by the schema and guarded only in the service layer
-- (authorize_four_eyes_decision).

ALTER TABLE accrual_corrections
    DROP CONSTRAINT IF EXISTS chk_correction_self_approved;

ALTER TABLE accrual_corrections
    ADD CONSTRAINT chk_correction_self_approved
        CHECK (NOT self_approved OR (status = 'APPROVED' AND decided_by IS NOT NULL AND decided_by = requested_by));

ALTER TABLE ledger_adjustments
    DROP CONSTRAINT IF EXISTS chk_adjustment_self_approved;

ALTER TABLE ledger_adjustments
    ADD CONSTRAINT chk_adjustment_self_approved
        CHECK (NOT self_approved OR (status = 'APPROVED' AND decided_by IS NOT NULL AND decided_by = requested_by));
