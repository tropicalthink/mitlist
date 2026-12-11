-- Rows an older schema cannot hold (no recipe) or would read as a recipe to
-- cook (leftovers of one) go; every other row keeps its recipe.
DELETE FROM meal_plans WHERE kind <> 'recipe';
ALTER TABLE meal_plans DROP CONSTRAINT meal_plans_note_length_check;
ALTER TABLE meal_plans DROP CONSTRAINT meal_plans_kind_recipe_check;
ALTER TABLE meal_plans DROP CONSTRAINT meal_plans_kind_check;
ALTER TABLE meal_plans DROP COLUMN note;
ALTER TABLE meal_plans DROP COLUMN kind;
ALTER TABLE meal_plans ALTER COLUMN recipe_id SET NOT NULL;
