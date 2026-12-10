DROP INDEX IF EXISTS idx_splits_group_user;
DROP TRIGGER IF EXISTS splits_group_id ON splits;
DROP FUNCTION IF EXISTS splits_set_group_id();
ALTER TABLE splits DROP COLUMN IF EXISTS group_id;
