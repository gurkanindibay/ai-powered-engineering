-- V95: persist the manager's reason when a self-service registration is rejected (issue #1320).
-- NULL means no reason was given (the reason is optional, bounded to 500 characters).
ALTER TABLE pending_registrations ADD COLUMN IF NOT EXISTS rejection_reason VARCHAR(500);
