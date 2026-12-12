-- RL-5: the open monthly review round of a billing period.
-- Each element is {"user_id": "<id>", "target_status": "REVIEWED|FINDING_RAISED|FINDING_RESOLVED", "note": "<text|null>"}.
-- A round is cleared when its outcome is applied or the month is reopened/reclosed;
-- every vote also stays in the audit trail as a DUES_PERIOD_REVIEW_VOTED event.
ALTER TABLE dues_periods
    ADD COLUMN IF NOT EXISTS review_votes JSONB NOT NULL DEFAULT '[]'::jsonb;
