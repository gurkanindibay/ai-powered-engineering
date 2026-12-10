ALTER TABLE dues_period_snapshots
    ADD COLUMN IF NOT EXISTS accepted_warnings JSONB NOT NULL DEFAULT '[]'::jsonb;
