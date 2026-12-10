DROP INDEX IF EXISTS idx_email_verification_tokens_email_pending;
DELETE FROM email_verification_tokens WHERE user_id IS NULL;
ALTER TABLE email_verification_tokens
    DROP COLUMN IF EXISTS last_name,
    DROP COLUMN IF EXISTS first_name,
    DROP COLUMN IF EXISTS password_hash,
    DROP COLUMN IF EXISTS email,
    ALTER COLUMN user_id SET NOT NULL;
