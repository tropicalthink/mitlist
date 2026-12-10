-- household_time_zone in PL/pgSQL: a SQL function whose body holds
-- subqueries is never inlined, so every statement that called it parsed and
-- planned that body again (about 0.3 ms on each group read). PL/pgSQL keeps
-- its plans for the connection. Same answer: the household's own zone, else
-- the one most of its members' apps report, else UTC.
CREATE OR REPLACE FUNCTION household_time_zone(gid uuid) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    zone text;
BEGIN
    SELECT g.time_zone INTO zone FROM groups g WHERE g.id = gid;
    IF zone IS NULL THEN
        SELECT u.time_zone INTO zone
          FROM group_memberships m
          JOIN users u ON u.id = m.user_id
         WHERE m.group_id = gid AND m.left_at IS NULL AND u.time_zone IS NOT NULL
         GROUP BY u.time_zone
         ORDER BY count(*) DESC, min(m.joined_at)
         LIMIT 1;
    END IF;
    RETURN COALESCE(zone, 'UTC');
END
$$;
