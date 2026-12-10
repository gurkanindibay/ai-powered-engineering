-- Period close 16 (#994): allow RESPONSIBILITY_TRANSFER in accrual_corrections.
ALTER TABLE accrual_corrections DROP CONSTRAINT IF EXISTS accrual_corrections_kind_check;
ALTER TABLE accrual_corrections
    ADD CONSTRAINT accrual_corrections_kind_check
    CHECK (kind IN ('CANCEL', 'REISSUE', 'SPLIT_REISSUE', 'CREDIT_NOTE', 'RESPONSIBILITY_TRANSFER'));
