-- #2114: corrections an occupancy change raised on its own carry a flag instead of
-- being recognised by the English text of their reason.
ALTER TABLE accrual_corrections
    ADD COLUMN IF NOT EXISTS occupancy_origin BOOLEAN NOT NULL DEFAULT FALSE;

-- The backfill spans every tenant, so it opts into platform access (forced RLS).
DO $$
BEGIN
    PERFORM set_config('app.platform', 'on', true);
    UPDATE accrual_corrections
    SET occupancy_origin = TRUE
    WHERE reason LIKE 'Occupancy changed during open period%'
       OR reason LIKE 'Responsibility transfer for closed period%';
    PERFORM set_config('app.platform', '', true);
END
$$;
