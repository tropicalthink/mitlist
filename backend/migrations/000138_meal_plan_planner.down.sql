SET lock_timeout = '60s';
ALTER TABLE meal_plans DROP COLUMN IF EXISTS created_by;
