-- Deleting an account, or retiring a locked guest, used to leave its
-- household memberships active: the tombstone stayed on the roster, counted
-- toward the member limit, kept chore turns, and a household whose only admin
-- it was could no longer be renamed, managed or deleted. End those
-- memberships as of the deletion, then give every household left without an
-- admin to its longest-standing remaining member, as leaving does now.
--
-- Removal and leaving also used to leave the person's chore turns and rotation
-- places behind. The last three statements are the ones leaving now runs
-- (passOnFormerMembersChoreTurns in group_repo.go), over every household.
UPDATE group_memberships gm
SET left_at = u.deleted_at
FROM users u
WHERE u.id = gm.user_id AND u.deleted_at IS NOT NULL AND gm.left_at IS NULL;

UPDATE group_memberships gm SET role = 'admin'
FROM (
    SELECT DISTINCT ON (group_id) id, group_id
    FROM group_memberships
    WHERE left_at IS NULL
    ORDER BY group_id, joined_at, user_id
) heir
WHERE gm.id = heir.id
  AND NOT EXISTS (
    SELECT 1 FROM group_memberships a
    WHERE a.group_id = heir.group_id AND a.left_at IS NULL AND a.role = 'admin'
  );

WITH pruned AS (
	SELECT s.id,
	       COALESCE(array_agg(o.uid ORDER BY o.pos) FILTER (WHERE gm.user_id IS NOT NULL), '{}') AS kept,
	       count(*) FILTER (WHERE gm.user_id IS NOT NULL AND o.pos <= s.current_index) AS before
	FROM chore_rotation_states s
	JOIN chores c ON c.id = s.chore_id
	CROSS JOIN LATERAL unnest(s.member_order) WITH ORDINALITY AS o(uid, pos)
	LEFT JOIN group_memberships gm
	       ON gm.group_id = c.group_id AND gm.user_id = o.uid AND gm.left_at IS NULL
	GROUP BY s.id
	HAVING bool_or(gm.user_id IS NULL)
)
UPDATE chore_rotation_states s
SET member_order = p.kept,
    current_index = CASE WHEN cardinality(p.kept) = 0 THEN 0 ELSE p.before % cardinality(p.kept) END
FROM pruned p
WHERE s.id = p.id;

WITH turn AS (
	SELECT a.id AS assignment_id, s.id AS state_id, s.member_order[s.current_index + 1] AS heir
	FROM chore_assignments a
	JOIN chores c ON c.id = a.chore_id
	JOIN chore_rotation_states s ON s.chore_id = c.id
	WHERE a.status = 'pending'
	  AND c.assignment_type <> 'no-assignment' AND cardinality(s.member_order) > 0
	  AND NOT EXISTS (
		SELECT 1 FROM group_memberships gm
		WHERE gm.group_id = c.group_id AND gm.user_id = a.user_id AND gm.left_at IS NULL
	  )
), handed AS (
	UPDATE chore_assignments a
	SET user_id = t.heir, assigned_at = now(), reminder_sent_at = NULL, reminder_claimed_at = NULL
	FROM turn t
	WHERE a.id = t.assignment_id
	RETURNING t.state_id
)
UPDATE chore_rotation_states s
SET current_index = (s.current_index + 1) % cardinality(s.member_order)
FROM handed h
WHERE s.id = h.state_id;

DELETE FROM chore_assignments a
USING chores c
WHERE a.chore_id = c.id AND a.status = 'pending'
  AND NOT EXISTS (
	SELECT 1 FROM group_memberships gm
	WHERE gm.group_id = c.group_id AND gm.user_id = a.user_id AND gm.left_at IS NULL
  );
