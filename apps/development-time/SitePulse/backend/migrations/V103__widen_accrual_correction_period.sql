-- #1857: the period is copied from the corrected due (up to 50 characters; capital
-- installments carry the project title), but the column stopped at 20.
ALTER TABLE accrual_corrections ALTER COLUMN period TYPE TEXT;
