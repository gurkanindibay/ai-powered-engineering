-- #1736: a capital project can be edited and cancelled.
ALTER TABLE capital_projects
    ADD COLUMN IF NOT EXISTS decision_reference TEXT,
    ADD COLUMN IF NOT EXISTS cancel_reason TEXT,
    ADD COLUMN IF NOT EXISTS cancelled_at TIMESTAMP WITH TIME ZONE;
