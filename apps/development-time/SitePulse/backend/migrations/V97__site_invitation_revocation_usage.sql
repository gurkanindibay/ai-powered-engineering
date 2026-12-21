-- V97: revocation and usage metadata for site invitation tokens (issue #1315).
-- Site links are reusable until expiry (EPIC-04), so usage is counted rather than consumed.
-- NULL revoked_at means the link has not been revoked.
ALTER TABLE invitation_tokens ADD COLUMN IF NOT EXISTS revoked_at TIMESTAMP WITH TIME ZONE;
ALTER TABLE invitation_tokens ADD COLUMN IF NOT EXISTS last_used_at TIMESTAMP WITH TIME ZONE;
ALTER TABLE invitation_tokens ADD COLUMN IF NOT EXISTS use_count INTEGER NOT NULL DEFAULT 0;
