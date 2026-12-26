-- #1885: capital installment labels carry the project title (up to 180 characters)
-- plus ": Taksit N/M", so VARCHAR(50) rejects them during accrual. V103 widened
-- accrual_corrections.period to TEXT; widen dues_liabilities.period to match and
-- recreate the views that depend on it.

DROP VIEW IF EXISTS v_dues_effective_status;
DROP VIEW IF EXISTS v_duplicated_fact_drift;

ALTER TABLE dues_liabilities ALTER COLUMN period TYPE TEXT;

CREATE OR REPLACE VIEW v_dues_effective_status AS
SELECT d.id, d.unit_id, d.period, d.status AS stored_status,
       CASE
           WHEN d.status = 'CANCELLED' THEN 'CANCELLED'
           WHEN d.paid_principal >= d.principal_amount AND d.paid_penalty >= d.delay_penalty THEN 'PAID'
           WHEN d.due_date < CURRENT_DATE THEN 'OVERDUE'
           WHEN d.paid_amount > 0 THEN 'PARTIALLY_PAID'
           ELSE 'PENDING'
       END AS effective_status,
       (d.principal_amount - d.paid_principal) AS outstanding_principal,
       (d.delay_penalty - d.paid_penalty) AS outstanding_penalty
FROM dues_liabilities d;

CREATE OR REPLACE VIEW v_duplicated_fact_drift AS
SELECT 'units.owner_person_id' AS fact, u.id::text AS subject,
       u.owner_person_id::text AS legacy_value, o.person_id::text AS source_value
FROM units u
JOIN LATERAL (SELECT person_id FROM unit_ownerships x WHERE x.unit_id = u.id AND x.is_active
              ORDER BY share_percentage DESC, start_date DESC, id DESC LIMIT 1) o ON TRUE
WHERE u.owner_person_id IS DISTINCT FROM o.person_id
UNION ALL
SELECT 'users.site_id/role', us.id::text, us.site_id::text || '/' || us.role, r.site_id::text || '/' || r.role
FROM users us JOIN user_site_roles r ON r.user_id = us.id
WHERE us.site_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM user_site_roles r2 WHERE r2.user_id = us.id AND r2.site_id = us.site_id AND r2.role = us.role)
UNION ALL
SELECT 'dues_liabilities.period/dues_period_id', d.id::text, d.period, p.period_name
FROM dues_liabilities d JOIN dues_periods p ON p.id = d.dues_period_id
WHERE d.period <> p.period_name
UNION ALL
-- O-11: allocation_breakdown / allocated_* are the issued document's snapshot;
-- collection receipts are checked against their allocation rows. A reversal
-- receipt has none of its own (it is checked against its original above).
SELECT 'payment_receipts.allocated_*/payment_allocations', r.id::text,
       (r.allocated_principal + r.allocated_penalty)::text, COALESCE(SUM(pa.principal_amount + pa.penalty_amount), 0)::text
FROM payment_receipts r
JOIN payment_entries e ON e.receipt_id = r.id
LEFT JOIN payment_allocations pa ON pa.payment_entry_id = e.id
WHERE r.receipt_type = 'COLLECTION'
GROUP BY r.id
HAVING (r.allocated_principal + r.allocated_penalty) <> COALESCE(SUM(pa.principal_amount + pa.penalty_amount), 0);
