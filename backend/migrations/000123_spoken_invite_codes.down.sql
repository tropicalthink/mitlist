DROP INDEX IF EXISTS idx_group_invites_spoken_code;
ALTER TABLE group_invites
    DROP COLUMN IF EXISTS spoken_expires_at,
    DROP COLUMN IF EXISTS spoken_code;
