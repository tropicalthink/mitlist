-- Household activity reads (the Home feed, the weekly summary) take the newest
-- rows of one household from each source. Each source gets an index that
-- reaches them directly, so their cost follows the household's size, not the
-- platform's.

-- A chore completion carries its household: reaching it through the
-- assignment and the chore meant reading every assignment of every chore in
-- the household to find the latest few. A chore never changes household.
ALTER TABLE chore_completions ADD COLUMN group_id UUID REFERENCES groups(id) ON DELETE CASCADE;
UPDATE chore_completions cc
SET group_id = ch.group_id
FROM chore_assignments ca
JOIN chores ch ON ch.id = ca.chore_id
WHERE ca.id = cc.assignment_id;
ALTER TABLE chore_completions ALTER COLUMN group_id SET NOT NULL;
CREATE INDEX idx_chore_completions_group_completed ON chore_completions (group_id, completed_at DESC, id);

CREATE INDEX idx_list_items_list_created ON list_items (list_id, created_at DESC, id);
CREATE INDEX idx_expenses_group_created ON expenses (group_id, created_at DESC, id);
CREATE INDEX idx_meal_plans_group_created ON meal_plans (group_id, created_at DESC, id);

-- A chore's latest finished turn (GET /chores/current) in one index probe.
CREATE INDEX idx_chore_assignments_latest_done
    ON chore_assignments (chore_id, completed_at DESC NULLS LAST, assigned_at DESC, id DESC)
    WHERE status <> 'pending';
