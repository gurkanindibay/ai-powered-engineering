-- Prevent concurrent case- or whitespace-variant duplicate house type names per site.
CREATE UNIQUE INDEX IF NOT EXISTS uq_house_types_site_name_normalized
    ON house_types (site_id, LOWER(TRIM(type_name)));
