-- A planned meal can be leftovers or eating out, not only a recipe (D-57).
-- kind 'recipe' needs a recipe; 'leftovers' may name the recipe it reuses;
-- 'out' has none. note is a short line a person adds ("at Mira's").
ALTER TABLE meal_plans ALTER COLUMN recipe_id DROP NOT NULL;
ALTER TABLE meal_plans ADD COLUMN kind TEXT NOT NULL DEFAULT 'recipe';
ALTER TABLE meal_plans ADD COLUMN note TEXT;
ALTER TABLE meal_plans ADD CONSTRAINT meal_plans_kind_check
    CHECK (kind IN ('recipe', 'leftovers', 'out'));
ALTER TABLE meal_plans ADD CONSTRAINT meal_plans_kind_recipe_check
    CHECK ((kind = 'recipe' AND recipe_id IS NOT NULL)
        OR kind = 'leftovers'
        OR (kind = 'out' AND recipe_id IS NULL));
ALTER TABLE meal_plans ADD CONSTRAINT meal_plans_note_length_check
    CHECK (note IS NULL OR char_length(note) <= 200);
