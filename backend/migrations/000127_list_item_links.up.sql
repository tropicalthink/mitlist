-- Threads (plans/072, law 8): a list line can say what it is for, so a
-- moment can travel between features along a stored link instead of a
-- guessed one. for_meal_plan_id is the dinner a line was put on the list for
-- ("Shop for this week", a recipe added from the plan); for_chore_id is the
-- chore whose supplies it is. Deleting the meal or the chore leaves the line
-- and drops the link. The foreign keys are added NOT VALID: the columns are
-- new and empty, so there is nothing to check, and a validating scan would
-- hold list_items locked meanwhile. Their indexes are 000128 and 000129.
SET lock_timeout = '60s';
ALTER TABLE list_items ADD COLUMN IF NOT EXISTS for_meal_plan_id UUID;
ALTER TABLE list_items ADD COLUMN IF NOT EXISTS for_chore_id UUID;
ALTER TABLE list_items DROP CONSTRAINT IF EXISTS list_items_for_meal_plan_id_fkey;
ALTER TABLE list_items ADD CONSTRAINT list_items_for_meal_plan_id_fkey
    FOREIGN KEY (for_meal_plan_id) REFERENCES meal_plans(id) ON DELETE SET NULL NOT VALID;
ALTER TABLE list_items DROP CONSTRAINT IF EXISTS list_items_for_chore_id_fkey;
ALTER TABLE list_items ADD CONSTRAINT list_items_for_chore_id_fkey
    FOREIGN KEY (for_chore_id) REFERENCES chores(id) ON DELETE SET NULL NOT VALID;
