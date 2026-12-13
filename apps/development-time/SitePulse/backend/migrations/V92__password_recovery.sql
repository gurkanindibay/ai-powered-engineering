ALTER TABLE account_activations DROP CONSTRAINT IF EXISTS account_activations_purpose_check;
ALTER TABLE account_activations ADD CONSTRAINT account_activations_purpose_check CHECK (purpose IN ('ACTIVATE', 'EMAIL_CHANGE', 'PASSWORD_RESET'));
ALTER TABLE account_activations ADD COLUMN recovery_email TEXT;

-- Invalidate previously delivered links on every login email change, including
-- administrative paths. The user row is locked before recovery rows.
CREATE FUNCTION sp_invalidate_recovery_on_email_change() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE account_activations SET used_at = now()
    WHERE user_id = NEW.id AND purpose = 'PASSWORD_RESET' AND used_at IS NULL;
    RETURN NEW;
END;
$$;
CREATE TRIGGER invalidate_recovery_on_email_change
AFTER UPDATE OF email ON users
FOR EACH ROW WHEN (OLD.email IS DISTINCT FROM NEW.email)
EXECUTE FUNCTION sp_invalidate_recovery_on_email_change();
