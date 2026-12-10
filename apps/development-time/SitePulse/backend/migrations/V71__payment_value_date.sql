ALTER TABLE payment_receipts
    ADD COLUMN IF NOT EXISTS value_date DATE;

ALTER TABLE payment_entries
    ADD COLUMN IF NOT EXISTS value_date DATE;
