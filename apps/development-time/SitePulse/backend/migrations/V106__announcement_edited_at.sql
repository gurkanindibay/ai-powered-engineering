-- #1875: managers and residents can tell that a published announcement changed.
ALTER TABLE notifications
    ADD COLUMN IF NOT EXISTS edited_at TIMESTAMPTZ;
