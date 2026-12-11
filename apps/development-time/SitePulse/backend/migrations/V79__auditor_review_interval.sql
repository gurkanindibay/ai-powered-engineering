ALTER TABLE sites ADD COLUMN auditor_review_interval_months SMALLINT NOT NULL DEFAULT 3
    CHECK (auditor_review_interval_months BETWEEN 1 AND 12);
