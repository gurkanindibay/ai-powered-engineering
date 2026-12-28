-- add site city
ALTER TABLE sites
    ADD COLUMN IF NOT EXISTS city VARCHAR(100) NOT NULL DEFAULT '';

UPDATE sites
SET city = TRIM(REGEXP_REPLACE(address, '^.*,\s*', ''))
WHERE city = ''
  AND address IS NOT NULL
  AND POSITION(',' IN address) > 0;
