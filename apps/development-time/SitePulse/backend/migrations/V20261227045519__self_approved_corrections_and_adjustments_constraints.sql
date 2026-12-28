-- V87 added `self_approved` to accrual_corrections and ledger_adjustments
-- for SM-5 sole-manager approvals, but left V38/V20's four-eyes CHECK
-- constraints rejecting same-actor approvals even when `self_approved = true`.
-- Align both tables with the SM-5 rule (and V111's payment_reassignments pattern):
-- an APPROVED decision from the requester is allowed only when `self_approved`
-- is true, and `self_approved` can only be true on an APPROVED decision.

ALTER TABLE accrual_corrections
    DROP CONSTRAINT IF EXISTS chk_correction_four_eyes;

ALTER TABLE accrual_corrections
    ADD CONSTRAINT chk_correction_four_eyes
        CHECK (status <> 'APPROVED' OR (decided_by IS NOT NULL AND decided_by <> requested_by) OR self_approved);

ALTER TABLE accrual_corrections
    DROP CONSTRAINT IF EXISTS chk_correction_self_approved;

ALTER TABLE accrual_corrections
    ADD CONSTRAINT chk_correction_self_approved
        CHECK (NOT self_approved OR (status = 'APPROVED' AND decided_by IS NOT NULL));

ALTER TABLE ledger_adjustments
    DROP CONSTRAINT IF EXISTS chk_adjustment_four_eyes;

ALTER TABLE ledger_adjustments
    ADD CONSTRAINT chk_adjustment_four_eyes
        CHECK (status <> 'APPROVED' OR (decided_by IS NOT NULL AND decided_by <> requested_by) OR self_approved);

ALTER TABLE ledger_adjustments
    DROP CONSTRAINT IF EXISTS chk_adjustment_self_approved;

ALTER TABLE ledger_adjustments
    ADD CONSTRAINT chk_adjustment_self_approved
        CHECK (NOT self_approved OR (status = 'APPROVED' AND decided_by IS NOT NULL));
