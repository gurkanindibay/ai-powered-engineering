-- V99: unit floor area (m2), heating allocation key, Isinma/Yakit budget category (issue #1632).
CREATE TABLE IF NOT EXISTS unit_floor_areas (
    id BIGSERIAL PRIMARY KEY,
    site_id BIGINT NOT NULL REFERENCES sites(id) ON DELETE CASCADE,
    unit_id BIGINT NOT NULL REFERENCES units(id) ON DELETE CASCADE,
    floor_area_m2 NUMERIC(8,2) NOT NULL CHECK (floor_area_m2 > 0),
    CONSTRAINT uq_unit_floor_area UNIQUE (unit_id)
);
SELECT sp_enable_tenant_rls('unit_floor_areas', 'site_id = sp_tenant_site()');

-- Periods created before this migration were split by the reading's area weight (land share).
ALTER TABLE heat_cost_periods ADD COLUMN IF NOT EXISTS allocation_key VARCHAR(12) NOT NULL DEFAULT 'LAND_SHARE';
ALTER TABLE heat_cost_periods DROP CONSTRAINT IF EXISTS chk_heat_cost_periods_key;
SELECT sp_add_constraint('heat_cost_periods', 'chk_heat_cost_periods_key',
    $c$CHECK (allocation_key IN ('AREA_M2', 'LAND_SHARE', 'EQUAL'))$c$);

ALTER TABLE operating_budget_lines DROP CONSTRAINT IF EXISTS chk_operating_budget_lines_key;
SELECT sp_add_constraint('operating_budget_lines', 'chk_operating_budget_lines_key',
    $c$CHECK (allocation_key IN ('LAND_SHARE', 'EQUAL', 'HOUSE_TYPE', 'METER', 'CUSTOM', 'AREA_M2'))$c$);
ALTER TABLE operating_budget_lines DROP CONSTRAINT IF EXISTS chk_operating_budget_lines_category;
SELECT sp_add_constraint('operating_budget_lines', 'chk_operating_budget_lines_category',
    $c$CHECK (category IN ('PERSONNEL', 'CLEANING', 'ENERGY', 'HEATING', 'WATER', 'MAINTENANCE', 'INSURANCE',
                        'MANAGEMENT_FEE', 'SECURITY', 'GARDENING', 'RESERVE', 'OTHER'))$c$);
