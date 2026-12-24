-- V98: a site manager's temporary password expires 72 hours after issue (issue #1590).
-- NULL means no expiry. Temporary passwords issued before this migration have no
-- recorded issue time, so they get 72 hours from the moment the migration runs.
ALTER TABLE users ADD COLUMN IF NOT EXISTS temporary_password_expires_at TIMESTAMP WITH TIME ZONE;
UPDATE users
   SET temporary_password_expires_at = now() + INTERVAL '72 hours'
 WHERE role = 'SITE_MANAGER'
   AND must_change_password
   AND password_hash IS NOT NULL
   AND temporary_password_expires_at IS NULL;
