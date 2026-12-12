DROP INDEX IF EXISTS idx_group_memberships_leaves_on;
ALTER TABLE group_memberships DROP COLUMN IF EXISTS leave_reminded_on;
ALTER TABLE group_memberships DROP COLUMN IF EXISTS leaves_on;
