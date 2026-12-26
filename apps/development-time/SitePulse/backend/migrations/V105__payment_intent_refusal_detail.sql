-- #1894 review: why the ledger refused a captured card payment, for site staff.
-- The payer sees only the fixed failure_reason.
ALTER TABLE payment_intents ADD COLUMN IF NOT EXISTS refusal_detail TEXT;
