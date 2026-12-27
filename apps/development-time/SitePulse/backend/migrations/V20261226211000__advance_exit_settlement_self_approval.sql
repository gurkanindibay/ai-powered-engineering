-- SM-5: allow sole-manager self-approval with step-up on advance exit settlements,
-- while preserving four-eyes on every other decision.
ALTER TABLE advance_exit_settlements
    ADD COLUMN IF NOT EXISTS self_approved BOOLEAN NOT NULL DEFAULT false;

ALTER TABLE advance_exit_settlements
    DROP CONSTRAINT IF EXISTS chk_advance_exit_four_eyes;

ALTER TABLE advance_exit_settlements
    ADD CONSTRAINT chk_advance_exit_four_eyes
        CHECK (
            (NOT self_approved OR status = 'APPROVED')
            AND (status <> 'APPROVED' OR decided_by <> requested_by OR self_approved)
        );
