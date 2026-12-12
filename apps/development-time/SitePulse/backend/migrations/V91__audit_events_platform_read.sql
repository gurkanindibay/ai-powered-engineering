-- V91: let the startup platform read load the audit trail (issue #1158).
--
-- V19 gave audit_events its own select policy: a tenant request needs
-- AUDIT_LOG_READ or AUDIT_LOG_EXPORT in its audit context for its own site.
-- Unlike every tenant table, that policy had no sp_platform() branch, so the
-- startup load (sync::load_snapshot_from_db through begin_platform_read,
-- app.platform = 'on') read zero audit events under a non-owner runtime role.
-- Every state item derived from the audit trail therefore started empty after a
-- restart; the year-end pack silently printed no monthly findings.
--
-- Row-level security policies are permissive and OR-ed, so a separate platform
-- policy leaves the tenant read rule untouched and grants a platform-wide read
-- only inside the explicit platform transaction, never to ordinary requests.
CREATE POLICY audit_events_platform_select ON audit_events
    FOR SELECT USING (sp_platform());
