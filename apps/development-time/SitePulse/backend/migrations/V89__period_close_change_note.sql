ALTER TABLE dues_period_snapshots
    ADD COLUMN IF NOT EXISTS change_note TEXT;
