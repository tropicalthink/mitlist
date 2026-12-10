DROP INDEX IF EXISTS idx_chore_assignments_latest_done;
DROP INDEX IF EXISTS idx_meal_plans_group_created;
DROP INDEX IF EXISTS idx_expenses_group_created;
DROP INDEX IF EXISTS idx_list_items_list_created;
DROP INDEX IF EXISTS idx_chore_completions_group_completed;
ALTER TABLE chore_completions DROP COLUMN IF EXISTS group_id;
