DROP FUNCTION IF EXISTS household_time_zone(uuid);
ALTER TABLE groups DROP COLUMN IF EXISTS time_zone;
ALTER TABLE users DROP COLUMN IF EXISTS time_zone;
