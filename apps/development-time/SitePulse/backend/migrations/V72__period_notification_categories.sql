ALTER TABLE notifications
    ALTER COLUMN category TYPE VARCHAR(50);

ALTER TABLE notifications
    DROP CONSTRAINT IF EXISTS chk_notification_category;

ALTER TABLE notifications
    ADD CONSTRAINT chk_notification_category CHECK (
        category IN (
            'DEBT_REMINDER', 'DEBT_NOTICE', 'PAYMENT', 'AUTOPAY', 'PLAN',
            'BUDGET', 'COLLECTION', 'SYSTEM', 'ANNOUNCEMENT',
            'PERIOD_CLOSE_DEADLINE', 'PERIOD_AUTO_CLOSE_FAILED',
            'PERIOD_CLOSED_STATEMENT', 'PERIOD_RECLOSED_REVISED_STATEMENT',
            'PERIOD_FINDING_RAISED', 'PERIOD_REOPEN_REQUESTED',
            'PERIOD_REOPEN_APPROVED', 'PERIOD_REOPEN_REJECTED',
            'YEAR_END_PACK_READY', 'FISCAL_YEAR_CLOSING_STARTED',
            'FISCAL_YEAR_CLOSED', 'FISCAL_YEAR_AUDITED',
            'FISCAL_YEAR_LOCKED', 'FISCAL_YEAR_REOPENED',
            'FISCAL_YEAR_ASSEMBLY_REJECTED', 'KMK22_TENANT_OVERDUE_NOTICE'
        )
    );

ALTER TABLE notifications
    DROP CONSTRAINT IF EXISTS chk_notification_debt_personal;

ALTER TABLE notifications
    ADD CONSTRAINT chk_notification_debt_personal CHECK (
        status = 'BLOCKED'
        OR category NOT IN (
            'DEBT_REMINDER', 'DEBT_NOTICE', 'COLLECTION',
            'PERIOD_CLOSED_STATEMENT', 'PERIOD_RECLOSED_REVISED_STATEMENT',
            'KMK22_TENANT_OVERDUE_NOTICE'
        )
        OR channel IN ('EMAIL', 'SMS', 'PUSH', 'WHATSAPP', 'LETTER')
    );
