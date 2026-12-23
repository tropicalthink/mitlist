-- Who planned a meal: the household's feed says "You planned Lasagne". Until
-- now it could only name the cook, who is somebody else or, mostly, nobody
-- ("Member planned Lasagne"). A deleted account drops it. The foreign key is
-- added NOT VALID: the column is new and empty.
--
-- While this waits for a table, everyone who opens their meals waits behind
-- it. So it waits two seconds at most; the server tries again (MigrateUp).
SET lock_timeout = '2s';
ALTER TABLE meal_plans ADD COLUMN IF NOT EXISTS created_by UUID;
ALTER TABLE meal_plans DROP CONSTRAINT IF EXISTS meal_plans_created_by_fkey;
ALTER TABLE meal_plans ADD CONSTRAINT meal_plans_created_by_fkey
    FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE SET NULL NOT VALID;
