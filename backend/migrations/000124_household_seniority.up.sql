-- A household without an admin (plans/070, D-82): who moved in first
-- decides. The role column stays, read by no check; the server sends a role
-- computed from move-in order to older apps. A later migration drops it.

-- "Moved out" (a housemate says someone no longer lives here): a leaves_on
-- someone else set, seven days ahead, which the person can cancel with
-- "I still live here". A cancel starts 30 days in which nobody can ask about
-- them again (leave_contested_at).
-- A removal keeps who removed them (removed_by, with left_at the time) for the
-- 24-hour Undo and the feed.
ALTER TABLE group_memberships
    ADD COLUMN IF NOT EXISTS leave_requested_by UUID REFERENCES users(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS leave_requested_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS leave_contested_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS removed_by UUID REFERENCES users(id) ON DELETE SET NULL;

-- Who added an expense, when it was not its payer: they may delete it too.
-- NULL for expenses made before this column (their payer and the people in
-- them still may).
ALTER TABLE expenses
    ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES users(id) ON DELETE SET NULL;

-- The household's own changes for the feed: a member removed or let back in,
-- a "Moved out" asked, answered or taken back, the household renamed, a
-- section changed. Small: a few rows a month per household.
CREATE TABLE IF NOT EXISTS household_changes (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    group_id        UUID NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
    kind            TEXT NOT NULL,
    actor_id        UUID REFERENCES users(id) ON DELETE SET NULL,
    target_user_id  UUID REFERENCES users(id) ON DELETE SET NULL,
    title           TEXT NOT NULL DEFAULT '',
    detail          TEXT,
    due_on          DATE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_household_changes_group_time
    ON household_changes (group_id, created_at DESC, id);
