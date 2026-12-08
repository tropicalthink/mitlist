-- A pending sign-up or guest conversion is a claim on an address, and the
-- claim carries what the claimant chose. The account is made (or the guest
-- upgraded) only when the emailed code comes back, from the claim that code
-- belongs to, so two people claiming one address can never apply each
-- other's password. user_id is now only set for a guest upgrading itself
-- (and, once used, for the account the proof produced).
ALTER TABLE email_verification_tokens
    ALTER COLUMN user_id DROP NOT NULL,
    ADD COLUMN email TEXT,
    ADD COLUMN password_hash TEXT,
    ADD COLUMN first_name TEXT NOT NULL DEFAULT '',
    ADD COLUMN last_name TEXT NOT NULL DEFAULT '';

-- Codes already mailed keep working: each takes the address and password
-- from the unproven row it was issued for. A pending sign-up's row is left
-- holding the address until a claim on it is proven.
UPDATE email_verification_tokens t
SET email = u.email,
    password_hash = u.password_hash,
    first_name = u.first_name,
    last_name = u.last_name,
    user_id = CASE WHEN u.is_guest THEN u.id END
FROM users u
WHERE t.user_id = u.id
  AND t.used_at IS NULL
  AND NOT u.is_verified
  AND u.deleted_at IS NULL;

DELETE FROM email_verification_tokens WHERE used_at IS NULL AND email IS NULL;

CREATE INDEX idx_email_verification_tokens_email_pending
    ON email_verification_tokens (email, created_at DESC)
    WHERE used_at IS NULL;
