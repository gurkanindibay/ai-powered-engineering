-- Align chk_dues_periods_status with the Rust DuesPeriodStatus enum (DRAFT, OPEN, CLOSED).
-- V43 also allowed ACTIVE and ACCRUED, which the enum cannot deserialise (ACTIVE is only a
-- read alias). Normalise any such rows first, then tighten the constraint.
UPDATE dues_periods SET status = 'OPEN' WHERE status IN ('ACTIVE', 'ACCRUED');
ALTER TABLE dues_periods DROP CONSTRAINT IF EXISTS chk_dues_periods_status;
ALTER TABLE dues_periods ADD CONSTRAINT chk_dues_periods_status
    CHECK (status IN ('DRAFT', 'OPEN', 'CLOSED'));
