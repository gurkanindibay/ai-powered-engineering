-- #1646: a manager can withdraw a published announcement. The row is kept as the
-- record of what was sent; residents no longer see it.
ALTER TABLE notifications
    ADD COLUMN IF NOT EXISTS withdrawn_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS withdrawn_by TEXT;
