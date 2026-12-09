-- LC-1–LC-3: represent the approved month lifecycle and reopen request states.
ALTER TABLE dues_periods DROP CONSTRAINT IF EXISTS chk_dues_periods_status;
-- Earlier migrations normalize these legacy values, but repeat the cleanup at
-- this boundary so an older or partially migrated database cannot block startup.
UPDATE dues_periods SET status = 'OPEN' WHERE status IN ('ACTIVE', 'ACCRUED');
ALTER TABLE dues_periods ADD CONSTRAINT chk_dues_periods_status
    CHECK (status IN ('DRAFT', 'OPEN', 'CLOSED', 'REOPENED', 'LOCKED'));

ALTER TABLE dues_periods ADD COLUMN IF NOT EXISTS review_status TEXT NOT NULL DEFAULT 'AWAITING_REVIEW';
ALTER TABLE dues_periods DROP CONSTRAINT IF EXISTS chk_dues_period_review_status;
ALTER TABLE dues_periods ADD CONSTRAINT chk_dues_period_review_status
    CHECK (review_status IN ('AWAITING_REVIEW', 'REVIEWED', 'FINDING_RAISED', 'FINDING_RESOLVED'));

ALTER TABLE dues_period_reopen_requests DROP CONSTRAINT IF EXISTS dues_period_reopen_requests_status_check;
ALTER TABLE dues_period_reopen_requests ADD CONSTRAINT dues_period_reopen_requests_status_check
    CHECK (status IN ('PENDING', 'APPROVED', 'REJECTED', 'WITHDRAWN'));
ALTER TABLE dues_period_reopen_requests DROP CONSTRAINT IF EXISTS dues_period_reopen_requests_reason_check;
ALTER TABLE dues_period_reopen_requests ADD CONSTRAINT dues_period_reopen_requests_reason_check
    CHECK (length(trim(reason)) >= 20) NOT VALID;
