-- What a recipe import reads beyond an ingredient's name and amount
-- (plans/062): the note after the name ("finely chopped"), the group
-- heading the line sits under ("For the sauce"), and the recipe's total
-- time, which many pages give without a prep and cook split. Empty and 0
-- mean the source had none. Constant defaults: no table rewrite.
ALTER TABLE recipe_ingredients
    ADD COLUMN IF NOT EXISTS note TEXT NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS section TEXT NOT NULL DEFAULT '';

ALTER TABLE recipes
    ADD COLUMN IF NOT EXISTS total_time INTEGER NOT NULL DEFAULT 0;
