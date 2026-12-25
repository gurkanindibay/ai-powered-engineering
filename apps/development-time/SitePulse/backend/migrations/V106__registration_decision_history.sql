-- V106: keep who decided a self-registration request and when (issue #1749).
-- NULL for requests decided before this migration.
ALTER TABLE pending_registrations ADD COLUMN IF NOT EXISTS decided_by BIGINT;
ALTER TABLE pending_registrations ADD COLUMN IF NOT EXISTS decided_at TIMESTAMPTZ;
