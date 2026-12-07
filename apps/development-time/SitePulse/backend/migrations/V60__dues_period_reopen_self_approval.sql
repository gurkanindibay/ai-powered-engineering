-- A reopen request may be decided by its requester only when the requester is
-- the site's sole manager. The service verifies that rule; the database keeps
-- the four-eyes guarantee for every other decision and records the exception.
ALTER TABLE dues_period_reopen_requests
    ADD COLUMN self_approved BOOLEAN NOT NULL DEFAULT false;

ALTER TABLE dues_period_reopen_requests
    DROP CONSTRAINT chk_dues_period_reopen_four_eyes;

ALTER TABLE dues_period_reopen_requests
    ADD CONSTRAINT chk_dues_period_reopen_four_eyes
        CHECK (decided_by IS NULL OR decided_by <> requested_by OR self_approved);
