-- The household feed tells what happened (plans/069).
--
-- A deleted expense leaves a record: the feed keeps its "added" line and
-- says who deleted it and what it was. Its edits stay too: expense_edits no
-- longer cascades from expenses (the feed reads the description from here
-- once the expense is gone). Written in the delete's transaction.
CREATE TABLE expense_deletions (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    expense_id         UUID NOT NULL,
    group_id           UUID NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
    description        TEXT NOT NULL,
    amount             BIGINT NOT NULL,
    currency           TEXT NOT NULL,
    payer_id           UUID REFERENCES users(id) ON DELETE SET NULL,
    expense_created_at TIMESTAMPTZ NOT NULL,
    deleted_by         UUID REFERENCES users(id) ON DELETE SET NULL,
    deleted_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_expense_deletions_group_deleted ON expense_deletions (group_id, deleted_at DESC, id);
CREATE INDEX idx_expense_deletions_group_created ON expense_deletions (group_id, expense_created_at DESC, id);
CREATE INDEX idx_expense_deletions_expense ON expense_deletions (expense_id);

ALTER TABLE expense_edits DROP CONSTRAINT IF EXISTS expense_edits_expense_id_fkey;

-- A chore turn skipped, moved to another day or handed to someone else:
-- who did it and what changed. The turn itself is updated in place, so
-- nothing else remembers it.
CREATE TABLE chore_turn_changes (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    group_id        UUID NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
    chore_id        UUID NOT NULL REFERENCES chores(id) ON DELETE CASCADE,
    kind            TEXT NOT NULL CHECK (kind IN ('skipped', 'rescheduled', 'handed_on')),
    changed_by      UUID REFERENCES users(id) ON DELETE SET NULL,
    assignee_before UUID REFERENCES users(id) ON DELETE SET NULL,
    assignee_after  UUID REFERENCES users(id) ON DELETE SET NULL,
    due_after       TIMESTAMPTZ,
    changed_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_chore_turn_changes_group_time ON chore_turn_changes (group_id, changed_at DESC, id);

-- Who ticked an item off and when; an untick clears both. Read by the feed
-- (its index is built concurrently in 000120).
ALTER TABLE list_items
    ADD COLUMN checked_at TIMESTAMPTZ,
    ADD COLUMN checked_by UUID REFERENCES users(id) ON DELETE SET NULL;
