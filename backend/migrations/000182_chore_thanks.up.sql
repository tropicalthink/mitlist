-- Who said thanks for a done turn: once each, and gone with the turn.
SET lock_timeout = '60s';
CREATE TABLE IF NOT EXISTS chore_thanks (
    assignment_id UUID NOT NULL REFERENCES chore_assignments(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    group_id UUID NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (assignment_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_chore_thanks_group_created ON chore_thanks (group_id, created_at);
