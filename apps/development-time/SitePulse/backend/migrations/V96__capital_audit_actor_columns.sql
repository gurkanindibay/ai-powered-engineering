-- V96: capital expenditure audit actor columns (issue #1321, EPIC-10:103, 135).
--
-- created_by records the authenticated user who created a capital project and
-- authorized_by the user who authorized a contractor disbursement. Rows written
-- before this migration have no recorded actor, so both columns stay nullable.
ALTER TABLE capital_projects
    ADD COLUMN IF NOT EXISTS created_by BIGINT REFERENCES users(id);
ALTER TABLE capital_contractor_disbursements
    ADD COLUMN IF NOT EXISTS authorized_by BIGINT REFERENCES users(id);
