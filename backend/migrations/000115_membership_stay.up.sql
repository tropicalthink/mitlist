-- Temporary members (D-62): the day a guest or subletter leaves. They are a
-- member through that day; once it is over in the household's time zone the
-- membership ends the way leaving does (jobs.MemberStays).
ALTER TABLE group_memberships ADD COLUMN leaves_on DATE;

-- The leave day the settle-up reminder went out for, so each day is reminded
-- once and a moved day is reminded again.
ALTER TABLE group_memberships ADD COLUMN leave_reminded_on DATE;

CREATE INDEX idx_group_memberships_leaves_on ON group_memberships (leaves_on)
    WHERE leaves_on IS NOT NULL AND left_at IS NULL;
