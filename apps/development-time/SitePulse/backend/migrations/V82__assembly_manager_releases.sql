-- TM-5: each manager's release vote is part of the assembly record.
ALTER TABLE fiscal_year_assembly_decisions
    ADD COLUMN IF NOT EXISTS manager_releases JSONB NOT NULL DEFAULT '[]'::jsonb
    CHECK (jsonb_typeof(manager_releases) = 'array');
