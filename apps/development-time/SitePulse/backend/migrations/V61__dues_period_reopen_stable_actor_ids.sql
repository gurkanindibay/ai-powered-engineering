-- Keep requester and decider identity independent from changeable display email.
ALTER TABLE dues_period_reopen_requests
    ADD COLUMN requested_by_user_id TEXT,
    ADD COLUMN decided_by_user_id TEXT;

-- Existing actor strings use `user:<stable id> <email>`; recover the immutable
-- account identifier so pending requests keep their four-eyes protection.
UPDATE dues_period_reopen_requests
   SET requested_by_user_id = substring(requested_by FROM '^user:([^[:space:]]+)')
 WHERE requested_by_user_id IS NULL;

UPDATE dues_period_reopen_requests
   SET decided_by_user_id = substring(decided_by FROM '^user:([^[:space:]]+)')
 WHERE decided_by IS NOT NULL AND decided_by_user_id IS NULL;

ALTER TABLE dues_period_reopen_requests
    DROP CONSTRAINT chk_dues_period_reopen_four_eyes;

ALTER TABLE dues_period_reopen_requests
    ADD CONSTRAINT chk_dues_period_reopen_four_eyes CHECK (
        (decided_by IS NULL OR decided_by <> requested_by OR self_approved)
        AND (
            decided_by_user_id IS NULL
            OR requested_by_user_id IS NULL
            OR decided_by_user_id <> requested_by_user_id
            OR self_approved
        )
    );
