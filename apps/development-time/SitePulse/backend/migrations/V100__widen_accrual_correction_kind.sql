-- #1663: V70 allowed RESPONSIBILITY_TRANSFER (23 characters) but left the column at 15.
ALTER TABLE accrual_corrections ALTER COLUMN kind TYPE VARCHAR(30);
