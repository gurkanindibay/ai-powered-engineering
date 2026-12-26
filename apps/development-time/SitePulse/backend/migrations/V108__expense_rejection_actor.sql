-- Who rejected an expense invoice and when (#1831).
ALTER TABLE expense_invoices ADD COLUMN IF NOT EXISTS rejected_by VARCHAR(400);
ALTER TABLE expense_invoices ADD COLUMN IF NOT EXISTS rejected_at TIMESTAMPTZ;
