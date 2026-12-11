-- TM-13: a management-plan month overrides the statutory assembly month.
ALTER TABLE sites ADD COLUMN IF NOT EXISTS assembly_plan_month SMALLINT
    CHECK (assembly_plan_month BETWEEN 1 AND 12);
ALTER TABLE sites ADD COLUMN IF NOT EXISTS assembly_plan_article TEXT;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'sites'::regclass AND conname = 'assembly_plan_month_article_pair') THEN
        ALTER TABLE sites ADD CONSTRAINT assembly_plan_month_article_pair
            CHECK ((assembly_plan_month IS NULL AND assembly_plan_article IS NULL)
                OR (assembly_plan_month IS NOT NULL AND assembly_plan_article IS NOT NULL
                    AND length(btrim(assembly_plan_article)) > 0));
    END IF;
END $$;
