-- V93: index the bounded date-range filter of GET /api/v1/audit/events (issue #1287).
--
-- Date ranges filter on occurred_at within one tenant. V19 indexed only
-- (site_id, event_id DESC) and (actor_id, event_id DESC), so a date range had to
-- scan the whole tenant partition of the index.
CREATE INDEX audit_events_site_occurred ON audit_events(site_id, occurred_at DESC);
