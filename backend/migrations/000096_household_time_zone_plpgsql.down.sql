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
