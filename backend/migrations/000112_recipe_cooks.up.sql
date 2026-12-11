-- What the household actually cooked (plans/064, D-57): one row per time a
-- recipe was cooked, recorded when cook mode finishes or a past planned
-- meal is marked cooked. Feeds "Cooked 4 times", "Most cooked" and the
-- meal suggestions. The id is the app's own, so an outbox replay of the
-- same cook converges on one row; a planned meal is cooked at most once.
-- user_id is who cooked; a deleted account keeps its tombstone row, and a
-- hard-deleted user leaves the cook without a name.
CREATE TABLE recipe_cooks (
    id           UUID PRIMARY KEY,
    group_id     UUID NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
    recipe_id    UUID NOT NULL REFERENCES recipes(id) ON DELETE CASCADE,
    user_id      UUID REFERENCES users(id) ON DELETE SET NULL,
    cooked_at    TIMESTAMPTZ NOT NULL,
    servings     INTEGER CHECK (servings IS NULL OR servings BETWEEN 1 AND 1000),
    meal_plan_id UUID REFERENCES meal_plans(id) ON DELETE SET NULL,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- A household's cooks of one recipe (counts and "last cooked"), and its
-- cooks by time (suggestions read the recent ones).
CREATE INDEX idx_recipe_cooks_group_recipe ON recipe_cooks (group_id, recipe_id, cooked_at DESC);
CREATE INDEX idx_recipe_cooks_group_time ON recipe_cooks (group_id, cooked_at DESC);
CREATE UNIQUE INDEX idx_recipe_cooks_meal_plan ON recipe_cooks (meal_plan_id) WHERE meal_plan_id IS NOT NULL;
CREATE INDEX idx_recipe_cooks_recipe ON recipe_cooks (recipe_id);
