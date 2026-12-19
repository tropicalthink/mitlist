-- "That was me" (plans/071, D-83): someone who came back says a lost guest
-- was them; a housemate confirms (or, in a household of only the two, 24
-- hours pass with no sign of the guest) and the guest's part of the
-- household becomes theirs.
--
-- One open claim per guest and household. An ended claim keeps how it ended:
-- merged, refused (a housemate or the guest said no; nobody may claim that
-- guest for 30 days), withdrawn (by the claimer), returned (the guest was
-- seen again) or lapsed (nobody answered in 14 days).
CREATE TABLE IF NOT EXISTS member_claims (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    group_id    UUID NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
    guest_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    claimer_id  UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    ended_at    TIMESTAMPTZ,
    outcome     TEXT CHECK (outcome IN ('merged', 'refused', 'withdrawn', 'returned', 'lapsed')),
    ended_by    UUID REFERENCES users(id) ON DELETE SET NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_member_claims_open
    ON member_claims (group_id, guest_id) WHERE ended_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_member_claims_open_age
    ON member_claims (created_at) WHERE ended_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_member_claims_guest
    ON member_claims (group_id, guest_id, ended_at DESC);

-- A merged membership: who the guest turned out to be. Its left_at is when.
ALTER TABLE group_memberships
    ADD COLUMN IF NOT EXISTS merged_into UUID REFERENCES users(id) ON DELETE SET NULL;
