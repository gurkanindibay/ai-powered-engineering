-- Dues period statuses were constrained by V14 and the constraint was re-added by V43.
-- V58 normalised legacy ACTIVE/ACCRUED values and restricted the vocabulary to
-- DRAFT, OPEN, and CLOSED. Keep new rows consistent with that vocabulary and the
-- application's normal period lifecycle.
ALTER TABLE dues_periods ALTER COLUMN status SET DEFAULT 'OPEN';
