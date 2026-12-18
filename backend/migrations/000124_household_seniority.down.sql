DROP TABLE IF EXISTS household_changes;
ALTER TABLE expenses DROP COLUMN IF EXISTS created_by;
ALTER TABLE group_memberships
    DROP COLUMN IF EXISTS removed_by,
    DROP COLUMN IF EXISTS leave_contested_at,
    DROP COLUMN IF EXISTS leave_requested_at,
    DROP COLUMN IF EXISTS leave_requested_by;
