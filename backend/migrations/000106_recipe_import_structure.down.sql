ALTER TABLE recipes DROP COLUMN IF EXISTS total_time;

ALTER TABLE recipe_ingredients
    DROP COLUMN IF EXISTS section,
    DROP COLUMN IF EXISTS note;
