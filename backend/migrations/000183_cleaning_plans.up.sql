-- The cleaning plan (plans/076): everyone has an area for the week, then all
-- swap. An area is a chore of the plan (chores.plan_id), one that was taken
-- out or whose plan was stopped is inactive; a chore that goes into the plan
-- rests until it stops (rests_in). The open week is a turn per area (week_on,
-- shared_with), the weeks to come are worked out from the order of people.
-- The new columns are empty, so their foreign keys are added NOT VALID.
SET lock_timeout = '60s';
CREATE TABLE IF NOT EXISTS cleaning_plans (
    id UUID PRIMARY KEY,
    group_id UUID NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
    every_weeks SMALLINT NOT NULL DEFAULT 1 CHECK (every_weeks IN (1, 2, 4)),
    share BOOLEAN NOT NULL DEFAULT FALSE,
    everyone BOOLEAN NOT NULL DEFAULT TRUE,
    people UUID[] NOT NULL,
    next_no INTEGER NOT NULL DEFAULT 1,
    week_on DATE NOT NULL,
    swaps_on DATE NOT NULL,
    created_by UUID REFERENCES users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    stopped_at TIMESTAMPTZ
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_cleaning_plans_running ON cleaning_plans (group_id) WHERE stopped_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_cleaning_plans_group ON cleaning_plans (group_id);
CREATE TABLE IF NOT EXISTS cleaning_swaps (
    id UUID PRIMARY KEY,
    plan_id UUID NOT NULL REFERENCES cleaning_plans(id) ON DELETE CASCADE,
    week_on DATE NOT NULL,
    a UUID NOT NULL,
    b UUID NOT NULL,
    created_by UUID REFERENCES users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_cleaning_swaps_plan ON cleaning_swaps (plan_id, week_on);
ALTER TABLE chores ADD COLUMN IF NOT EXISTS plan_id UUID;
ALTER TABLE chores ADD COLUMN IF NOT EXISTS plan_position INTEGER;
ALTER TABLE chores ADD COLUMN IF NOT EXISTS rests_in UUID;
ALTER TABLE chores DROP CONSTRAINT IF EXISTS chores_plan_id_fkey;
ALTER TABLE chores ADD CONSTRAINT chores_plan_id_fkey
    FOREIGN KEY (plan_id) REFERENCES cleaning_plans(id) ON DELETE CASCADE NOT VALID;
ALTER TABLE chores DROP CONSTRAINT IF EXISTS chores_rests_in_fkey;
ALTER TABLE chores ADD CONSTRAINT chores_rests_in_fkey
    FOREIGN KEY (rests_in) REFERENCES cleaning_plans(id) ON DELETE SET NULL NOT VALID;
ALTER TABLE chore_assignments ADD COLUMN IF NOT EXISTS week_on DATE;
ALTER TABLE chore_assignments ADD COLUMN IF NOT EXISTS shared_with UUID[];
