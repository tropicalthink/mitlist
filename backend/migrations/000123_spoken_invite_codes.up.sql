-- Spoken invite codes (D-79): besides its long code, an invite answers a
-- 4-character code a person can say across the room, which works for 48
-- hours (or until the invite itself ends, if sooner). A spoken code is unique
-- among the codes that still work; one that has been dead for a week is
-- handed out again (GroupRepository.CreateInvite clears it first). The table
-- is small and the new column empty, so the index is built here.
ALTER TABLE group_invites
    ADD COLUMN IF NOT EXISTS spoken_code TEXT,
    ADD COLUMN IF NOT EXISTS spoken_expires_at TIMESTAMPTZ;

CREATE UNIQUE INDEX IF NOT EXISTS idx_group_invites_spoken_code
    ON group_invites (spoken_code) WHERE spoken_code IS NOT NULL;
