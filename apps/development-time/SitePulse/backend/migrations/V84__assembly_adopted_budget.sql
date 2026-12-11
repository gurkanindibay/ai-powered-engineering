-- TM-11: the assembly names the month its budget applies from, so the budget it
-- replaces stays the legal basis of the earlier months.
ALTER TABLE operating_budgets ADD COLUMN IF NOT EXISTS effective_from DATE;
ALTER TABLE operating_budgets ADD COLUMN IF NOT EXISTS superseded_from DATE;
-- TM-5: the adopted budget and dues are part of the assembly record.
ALTER TABLE fiscal_year_assembly_decisions
    ADD COLUMN IF NOT EXISTS adopted_budget JSONB
    CHECK (adopted_budget IS NULL OR jsonb_typeof(adopted_budget) = 'object');
