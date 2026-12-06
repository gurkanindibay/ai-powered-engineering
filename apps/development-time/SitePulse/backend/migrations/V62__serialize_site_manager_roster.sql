-- Serialize manager membership changes with self-approval decisions.
CREATE OR REPLACE FUNCTION sp_lock_site_manager_roster()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    old_site_id BIGINT;
    new_site_id BIGINT;
    roster_site_id BIGINT;
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.role = 'SITE_MANAGER' AND NEW.is_active AND NEW.site_id IS NOT NULL THEN
            new_site_id := NEW.site_id;
        END IF;
    ELSIF TG_OP = 'DELETE' THEN
        IF OLD.role = 'SITE_MANAGER' AND OLD.is_active AND OLD.site_id IS NOT NULL THEN
            old_site_id := OLD.site_id;
        END IF;
    ELSE
        IF OLD.role = 'SITE_MANAGER' AND OLD.is_active AND OLD.site_id IS NOT NULL THEN
            old_site_id := OLD.site_id;
        END IF;
        IF NEW.role = 'SITE_MANAGER' AND NEW.is_active AND NEW.site_id IS NOT NULL THEN
            new_site_id := NEW.site_id;
        END IF;
    END IF;

    FOR roster_site_id IN
        SELECT DISTINCT site_id
          FROM unnest(ARRAY[old_site_id, new_site_id]) AS sites(site_id)
         WHERE site_id IS NOT NULL
         ORDER BY site_id
    LOOP
        PERFORM pg_advisory_xact_lock(
            hashtextextended('site-manager-roster:' || roster_site_id::TEXT, 0)
        );
    END LOOP;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_users_site_manager_roster_insert
BEFORE INSERT ON users
FOR EACH ROW EXECUTE FUNCTION sp_lock_site_manager_roster();

CREATE TRIGGER trg_users_site_manager_roster_update
BEFORE UPDATE OF site_id, role, is_active ON users
FOR EACH ROW EXECUTE FUNCTION sp_lock_site_manager_roster();

CREATE TRIGGER trg_users_site_manager_roster_delete
BEFORE DELETE ON users
FOR EACH ROW EXECUTE FUNCTION sp_lock_site_manager_roster();
