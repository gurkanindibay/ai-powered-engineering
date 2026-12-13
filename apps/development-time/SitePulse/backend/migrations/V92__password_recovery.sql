ALTER TABLE account_activations DROP CONSTRAINT IF EXISTS account_activations_purpose_check;
ALTER TABLE account_activations ADD CONSTRAINT account_activations_purpose_check CHECK (purpose IN ('ACTIVATE', 'EMAIL_CHANGE', 'PASSWORD_RESET'));
ALTER TABLE account_activations ADD COLUMN recovery_email TEXT;
