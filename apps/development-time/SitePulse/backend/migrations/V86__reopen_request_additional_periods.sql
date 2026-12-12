-- RO-1 / RC-7 (issue 1108): one reopen request may cover a month and every later
-- closed month. The row stays anchored on the earliest month (period_id); the later
-- months are listed here and are reopened by the same approval.
ALTER TABLE dues_period_reopen_requests
    ADD COLUMN IF NOT EXISTS additional_period_ids BIGINT[] NOT NULL DEFAULT '{}';
