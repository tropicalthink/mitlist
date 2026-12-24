SET lock_timeout = '2s';
ALTER TABLE meal_plans DROP COLUMN IF EXISTS created_by;
