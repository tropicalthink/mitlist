-- Every expense edit is household news (D-22): who changed which expense,
-- which fields, and the amount before and after. Read by the activity feed
-- from (group_id, edited_at), like every other source of the feed.
CREATE TABLE expense_edits (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    expense_id      UUID NOT NULL REFERENCES expenses(id) ON DELETE CASCADE,
    group_id        UUID NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
    edited_by       UUID REFERENCES users(id) ON DELETE SET NULL,
    edited_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    changed         TEXT[] NOT NULL,
    amount_before   BIGINT NOT NULL,
    amount_after    BIGINT NOT NULL,
    currency_before TEXT NOT NULL,
    currency_after  TEXT NOT NULL
);

CREATE INDEX idx_expense_edits_group_time ON expense_edits (group_id, edited_at DESC, id);
