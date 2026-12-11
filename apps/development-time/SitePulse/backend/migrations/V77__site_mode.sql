-- Site mode (#1001, STORY-07-23): simple or standard.
-- `accountant_present` is what the mode last followed, so a manual switch stands
-- until the site gains or loses its accountant. `auto_close_chosen` records that
-- somebody saved the close policy; until then simple mode closes automatically.
ALTER TABLE sites
    ADD COLUMN IF NOT EXISTS site_mode VARCHAR(10) NOT NULL DEFAULT 'SIMPLE'
        CONSTRAINT sites_site_mode_check CHECK (site_mode IN ('SIMPLE', 'STANDARD')),
    ADD COLUMN IF NOT EXISTS accountant_present BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS auto_close_chosen BOOLEAN NOT NULL DEFAULT FALSE;

UPDATE sites s SET site_mode = 'STANDARD', accountant_present = TRUE
 WHERE EXISTS (
        SELECT 1 FROM user_site_roles r
        JOIN users u ON u.id = r.user_id AND u.is_active
        JOIN accountant_data_agreements a
          ON a.site_id = r.site_id AND a.accountant_user_id = r.user_id AND a.revoked_at IS NULL
        WHERE r.site_id = s.id AND r.role = 'ACCOUNTANT');

UPDATE sites SET auto_close_chosen = TRUE WHERE auto_close_enabled;
