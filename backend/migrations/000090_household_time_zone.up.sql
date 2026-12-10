-- A household's time zone: the calendar its chores fall due in, its recurring
-- expenses land on and its weekly summary counts days in. groups.time_zone is
-- the zone chosen at creation (the creator's device zone) or in household
-- settings; users.time_zone is the zone the person's app last reported.
-- Households made before this have no zone of their own: they take the zone
-- most of their members' apps report, else UTC, until an admin picks one.
ALTER TABLE users ADD COLUMN time_zone TEXT;
ALTER TABLE groups ADD COLUMN time_zone TEXT;

CREATE OR REPLACE FUNCTION household_time_zone(gid uuid) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT COALESCE(
        (SELECT g.time_zone FROM groups g WHERE g.id = gid),
        (SELECT u.time_zone
           FROM group_memberships m
           JOIN users u ON u.id = m.user_id
          WHERE m.group_id = gid AND m.left_at IS NULL AND u.time_zone IS NOT NULL
          GROUP BY u.time_zone
          ORDER BY count(*) DESC, min(m.joined_at)
          LIMIT 1),
        'UTC')
$$;
