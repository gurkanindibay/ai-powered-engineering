-- STORY-07-12: the journal books an expense or its payment on `booked_on`, the first
-- open-period date, so a document dated in a closed month cannot drop out of the books.
-- NULL keeps the document date for rows written before this column existed.
ALTER TABLE expense_invoices ADD COLUMN IF NOT EXISTS booked_on DATE;
ALTER TABLE expense_payments ADD COLUMN IF NOT EXISTS booked_on DATE;
