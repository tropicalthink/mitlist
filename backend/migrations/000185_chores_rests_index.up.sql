-- The chores that rest while a plan runs (000183).
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_chores_rests_in ON chores (rests_in) WHERE rests_in IS NOT NULL;
