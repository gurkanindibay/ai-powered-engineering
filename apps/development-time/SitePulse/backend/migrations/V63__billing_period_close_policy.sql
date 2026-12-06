-- S3: optional per-site billing period close policy. Automatic closing is opt-in.
ALTER TABLE sites ADD COLUMN IF NOT EXISTS auto_close_enabled BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE sites ADD COLUMN IF NOT EXISTS auto_close_day SMALLINT NOT NULL DEFAULT 10
    CHECK (auto_close_day BETWEEN 4 AND 28);
ALTER TABLE sites ADD COLUMN IF NOT EXISTS max_open_periods SMALLINT NOT NULL DEFAULT 2
    CHECK (max_open_periods BETWEEN 1 AND 24);
