-- #1667: the manager moves a resident's fault report through its status and can
-- leave a note that the resident reads.
ALTER TABLE resident_issue_reports
    ADD COLUMN IF NOT EXISTS status_note TEXT,
    ADD COLUMN IF NOT EXISTS status_updated_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS status_updated_by TEXT;
