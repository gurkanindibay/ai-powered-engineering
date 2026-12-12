-- YC3: a reconciliation run may name the site bank account whose statement
-- closing balance it records, so the year close can check every account.
ALTER TABLE bank_reconciliation_runs
    ADD COLUMN IF NOT EXISTS site_bank_account_id BIGINT REFERENCES site_bank_accounts(id) ON DELETE SET NULL;
