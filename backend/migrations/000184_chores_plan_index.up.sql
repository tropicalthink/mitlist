-- A plan's areas (000183), and what its deletion with the household has to
-- look for. In a file of its own, so that chores can be changed meanwhile.
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_chores_plan ON chores (plan_id) WHERE plan_id IS NOT NULL;
